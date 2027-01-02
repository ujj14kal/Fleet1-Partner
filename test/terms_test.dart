import 'package:fleet1_driver/core/data/partner_exception.dart';
import 'package:fleet1_driver/core/data/sample_partner_repository.dart';
import 'package:fleet1_driver/core/models/account.dart';
import 'package:fleet1_driver/core/state/app_scope.dart';
import 'package:fleet1_driver/core/state/session.dart';
import 'package:fleet1_driver/design/design.dart';
import 'package:fleet1_driver/features/terms/terms_page.dart';
import 'package:fleet1_driver/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers.dart';

/// Nobody has agreed yet, and the first try finds no network.
class _New extends SamplePartnerRepository {
  _New() : super(delay: Duration.zero);
  final versions = <String>[];

  @override
  Future<Account> signIn(String email, String password) async =>
      (await super.signIn(
        email,
        password,
      )).withTerms(const Terms(version: '2027-03-01', agreed: false));

  @override
  Future<void> agreeToTerms(String version) async {
    versions.add(version);
    if (versions.length == 1) throw const PartnerException(ErrorCode.network);
    await super.agreeToTerms(version);
  }
}

void main() {
  for (final (email, mine, home) in [
    (managerEmail, 'You are responsible for the goods you carry', 'Fleet'),
    (
      driverEmail,
      'Your transport company is responsible for the goods',
      'Jobs',
    ),
  ]) {
    testWidgets('$email agrees before anything opens', (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final repo = _New();
      final services = AppServices(repo);
      await tester.pumpWidget(PartnerApp(services: services));
      await tester.pump(const Duration(milliseconds: 1500));
      await services.session.signIn(email, '');
      await tester.pumpAndSettle();

      Finder button(String label) =>
          find.byWidgetPredicate((w) => w is F1Button && w.label == label);
      Future<void> tap(Finder what) async {
        await tester.ensureVisible(what);
        await tester.pumpAndSettle();
        await tester.tap(what);
        await tester.pumpAndSettle();
      }

      expect(find.text(mine), findsOneWidget);
      expect(find.byType(F1TabBar), findsNothing);
      await tap(button('Agree and continue'));
      expect(repo.versions, isEmpty, reason: 'not before the tick');
      await tap(find.byType(F1Check));
      await tap(button('Agree and continue'));
      expect(find.byType(F1Notice), findsOneWidget);
      await tap(button('Agree and continue'));
      expect(repo.versions, ['2027-03-01', '2027-03-01']);
      expect(find.byType(F1TabBar), findsOneWidget);
      expect(find.text(home), findsWidgets);
    });
  }

  testWidgets('who does not agree is signed out', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final services = AppServices(_New());
    await tester.pumpWidget(PartnerApp(services: services));
    await tester.pump(const Duration(milliseconds: 1500));
    await services.session.signIn(managerEmail, '');
    await tester.pumpAndSettle();
    final leave = find.text('Do not agree, sign out');
    await tester.ensureVisible(leave);
    await tester.tap(leave);
    await tester.pumpAndSettle();
    expect(services.session.status, SessionStatus.signedOut);
  });
}
