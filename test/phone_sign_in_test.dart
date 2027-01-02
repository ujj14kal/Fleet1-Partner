import 'dart:convert';

import 'package:fleet1_driver/core/auth/number_proof.dart';
import 'package:fleet1_driver/core/data/supabase_partner_repository.dart';
import 'package:fleet1_driver/core/state/app_scope.dart';
import 'package:fleet1_driver/core/state/session.dart';
import 'package:fleet1_driver/design/design.dart';
import 'package:fleet1_driver/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class FakeProof implements NumberProof {
  final sent = <String>[];

  @override
  Future<void> send(String phone, void Function(String code) onRead) async =>
      sent.add(phone);
  @override
  Future<String> check(String code) async =>
      code == '123456' ? 'proof' : throw LoginProblem.wrongCode;
  @override
  Future<void> forget() async {}
}

/// The whole way from the number to the jobs page. Only the web and the SMS
/// company are stand-ins.
void main() {
  final asked = <(String, Object?)>[];
  late FakeProof proof;
  late String role;

  String part(Object value) =>
      base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
  final later = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600;
  final user = {
    'id': 'u1',
    'aud': 'authenticated',
    'email': 'k@a.phone.invalid',
    'created_at': '2026-01-01T00:00:00Z',
    'app_metadata': <String, Object>{},
    'user_metadata': <String, Object>{},
  };

  Object? reply(http.Request r) {
    final body = r.body.isEmpty ? null : jsonDecode(r.body);
    asked.add((r.url.path, body));
    return switch (r.url.path) {
      '/functions/v1/phone_login' =>
        (body as Map)['action'] == 'start'
            ? {'send': body['phone'] == '9876543210'}
            : {'token_hash': 'hash'},
      '/auth/v1/verify' => {
        'access_token': '${part({'alg': 'HS256'})}.${part({'exp': later})}.x',
        'refresh_token': 'r',
        'token_type': 'bearer',
        'expires_in': 3600,
        'user': user,
      },
      '/rest/v1/organisation_members' => [
        {
          'role': role,
          'organisations': {
            'name': 'Sample Transport',
            'kind': role == 'driver' ? 'transporter' : 'industry',
          },
        },
      ],
      '/rest/v1/rpc/my_terms' => {'version': '2027-01-02', 'agreed': true},
      '/rest/v1/profiles' => {'full_name': 'Ravi Das', 'phone': '9876543210'},
      _ => <Object>[],
    };
  }

  Future<AppServices> open(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    double letters = 1,
  }) async {
    asked.clear();
    SharedPreferences.setMockInitialValues({});
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = letters;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    proof = FakeProof();
    final client = SupabaseClient(
      'http://localhost',
      'test-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient(
        (r) async => http.Response(
          jsonEncode(reply(r)),
          200,
          headers: {'content-type': 'application/json'},
          request: r,
        ),
      ),
    );
    final services = AppServices(
      SupabasePartnerRepository(client, proof: proof),
    );
    await tester.pumpWidget(PartnerApp(services: services));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1300));
    await tester.ensureVisible(find.text('Get started'));
    await tester.pump();
    await tester.tap(find.text('Get started'));
    await tester.pumpAndSettle();
    return services;
  }

  /// Supabase reads answers in another isolate, which needs real time.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 15; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text));
    await tester.pump();
    await tester.tap(find.text(text));
    await settle(tester);
  }

  Future<void> number(WidgetTester tester, String digits) async {
    await tester.enterText(find.byType(TextField), digits);
    await tap(tester, 'Get code by SMS');
  }

  Future<void> code(WidgetTester tester, String digits) async {
    await tester.enterText(
      find.descendant(
        of: find.byType(CodeEntry),
        matching: find.byType(TextField),
      ),
      digits,
    );
    await settle(tester);
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  }

  testWidgets('the form is spread over the whole height', (tester) async {
    role = 'driver';
    for (final (size, letters) in const [
      (Size(320, 568), 1.0),
      (Size(360, 640), 1.6),
      (Size(390, 844), 1.0),
      (Size(411, 914), 1.0),
    ]) {
      await open(tester, size: size, letters: letters);
      final help = find.textContaining('Need help?');
      for (final way in ['Email', 'Mobile number']) {
        await tester.tap(find.text(way).first);
        await tester.pumpAndSettle();
        if (size.height > 800) {
          final gap = size.height - tester.getBottomLeft(help).dy;
          expect(gap, inInclusiveRange(16, 48), reason: '$way on $size');
        }
      }
      // The keyboard: the page scrolls, and help can still be reached.
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      await tester.ensureVisible(help);
      await tester.pumpAndSettle();
      expect(
        tester.getBottomLeft(help).dy,
        lessThanOrEqualTo(size.height - 300),
      );
      await close(tester);
      tester.view.resetViewInsets();
    }
  });

  testWidgets('a driver signs in with a number and the code', (tester) async {
    role = 'driver';
    final app = await open(tester);
    await number(tester, '12345');
    expect(find.text('Enter a 10-digit mobile number.'), findsOneWidget);
    await number(tester, '9876543210');
    expect(proof.sent, ['+919876543210']);
    await code(tester, '000000');
    expect(find.text('That code is not correct.'), findsOneWidget);
    await code(tester, '123456');
    expect(app.session.status, SessionStatus.signedIn);
    expect(app.session.account!.isDriver, isTrue);
    expect(find.text('Enter the code'), findsNothing);
    expect(asked.map((a) => a.$2), contains(containsPair('proof', 'proof')));
    expect(
      asked.where((a) => a.$1 == '/auth/v1/verify').single.$2,
      allOf(
        containsPair('token_hash', 'hash'),
        containsPair('type', 'magiclink'),
      ),
    );
    await close(tester);
  });

  testWidgets('an unknown number gets no SMS and hears nothing special', (
    tester,
  ) async {
    role = 'driver';
    await open(tester);
    await number(tester, '9000000001');
    expect(find.text('Enter the code'), findsOneWidget);
    expect(proof.sent, isEmpty);
    await code(tester, '123456');
    expect(find.text('That code is not correct.'), findsOneWidget);
    await close(tester);
  });

  testWidgets("a customer's login stays out of this app", (tester) async {
    role = 'owner';
    final app = await open(tester);
    await number(tester, '9876543210');
    await code(tester, '123456');
    expect(app.session.status, SessionStatus.signedOut);
    expect(find.byType(CodeEntry), findsOneWidget);
    await close(tester);
  });

  for (final letters in [1.0, 2.0]) {
    testWidgets('pages fit a small phone, letters x$letters', (tester) async {
      role = 'driver';
      await open(tester, size: const Size(320, 568), letters: letters);
      await number(tester, '9876543210');
      expect(find.text('Enter the code'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tap(tester, 'Change number');
      await tap(tester, 'Email');
      expect(find.text('First login or forgot password?'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await close(tester);
    });
  }
}
