import 'dart:async';

import 'package:fleet1_driver/core/data/sample_partner_repository.dart';
import 'package:fleet1_driver/core/models/account.dart';
import 'package:fleet1_driver/core/models/shipment.dart';
import 'package:fleet1_driver/core/router/app_router.dart';
import 'package:fleet1_driver/core/state/app_scope.dart';
import 'package:fleet1_driver/core/state/session.dart';
import 'package:fleet1_driver/features/driver/scan_screen.dart';
import 'package:fleet1_driver/main.dart';
import 'package:fleet1_driver/shared/widgets/partner_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers.dart';

void main() {
  late SamplePartnerRepository repo;
  late AppServices services;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ScanScreen.cameraEnabled = false;
    repo = instantRepository();
    services = AppServices(repo);
  });

  Future<void> start(WidgetTester tester, [String? role]) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(PartnerApp(services: services));
    await tester.pumpAndSettle();
    if (role == null) return;
    await tester.tap(find.text(role));
    await tester.pumpAndSettle();
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    final target = find.text(text);
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  group('role routing', () {
    test('sends each role to its own screens only', () {
      const signedIn = SessionStatus.signedIn;
      const manager = PartnerRole.manager, driver = PartnerRole.driver;
      expect(redirectFor(SessionStatus.starting, null, '/t/home'), '/');
      expect(redirectFor(SessionStatus.signedOut, null, '/d/jobs'), '/login');
      expect(redirectFor(SessionStatus.signedOut, null, '/login'), isNull);
      expect(
        redirectFor(SessionStatus.signedOut, null, '/login/password'),
        isNull,
      );
      expect(redirectFor(signedIn, driver, '/login/password'), '/d/jobs');
      expect(redirectFor(signedIn, manager, '/login'), '/t/home');
      expect(redirectFor(signedIn, driver, '/login'), '/d/jobs');
      expect(redirectFor(signedIn, driver, '/t/shipment/1/assign'), '/d/jobs');
      expect(redirectFor(signedIn, manager, '/d/shipment/1'), '/t/home');
      expect(redirectFor(signedIn, driver, '/d/shipment/1'), isNull);
    });

    testWidgets('sample mode labels itself and opens both roles', (t) async {
      await start(t);
      expect(find.textContaining('Sample mode.'), findsOneWidget);
      await tapText(t, 'Try as transporter manager');
      expect(find.text('Need a truck'), findsOneWidget);
      expect(find.text('Fleet'), findsOneWidget);
      await tapText(t, 'Profile');
      await tapText(t, 'Sign out');
      await tapText(t, 'Try as driver');
      expect(find.text('My jobs'), findsOneWidget);
      expect(find.text('Fleet'), findsNothing);
      expect(find.text('TODAY'), findsOneWidget);
    });
  });

  testWidgets('manager assigns a truck and driver, then the driver sees it', (
    t,
  ) async {
    await start(t, 'Try as transporter manager');
    await tapText(t, 'Delhi → Mumbai');
    await tapText(t, 'Choose truck and driver');
    await tapText(t, 'XX 00 AA 0002');
    await tapText(t, 'Sample Driver 1');
    // This truck may carry 750 kg; the shipment is 11,000 kg.
    expect(find.textContaining('10,250 kg over'), findsOneWidget);
    expect(find.text('See the official government rule'), findsOneWidget);
    await tapText(t, 'Choose another truck');
    expect((await repo.getShipment(needsTruck)).truckId, isNull);
    await tapText(t, 'XX 00 AA 0002');
    await tapText(t, 'XX 00 AA 0003');
    // This driver has other work, so the manager is asked first.
    await tapText(t, 'Assign to this shipment');
    expect(find.textContaining('4 unfinished shipments'), findsOneWidget);
    await tapText(t, 'Go back');
    expect((await repo.getShipment(needsTruck)).driverId, isNull);
    await tapText(t, 'Assign to this shipment');
    await tapText(t, 'Assign anyway');
    expect(find.text('Change truck or driver'), findsOneWidget);
    final s = await repo.getShipment(needsTruck);
    expect((s.truckId, s.driverId), ('sample-truck-003', 'sample-driver-001'));
  });

  testWidgets('a free truck and driver are assigned without a question', (
    t,
  ) async {
    await start(t, 'Try as transporter manager');
    await tapText(t, 'Delhi → Mumbai');
    await tapText(t, 'Choose truck and driver');
    await t.enterText(find.byType(TextField), '0006');
    await t.pump(const Duration(seconds: 1));
    await t.pumpAndSettle();
    await tapText(t, 'XX 00 AA 0006');
    await tapText(t, 'Sample Driver 4');
    await tapText(t, 'Assign to this shipment');
    expect(find.text('Already has shipments'), findsNothing);
    expect((await repo.getShipment(needsTruck)).truckId, 'sample-truck-006');
  });

  testWidgets('at a hub the manager is told that operations decide', (t) async {
    await start(t, 'Try as transporter manager');
    final home = t.element(find.text('Need a truck'));
    unawaited(GoRouter.of(home).push('/t/shipment/$atHub'));
    await t.pumpAndSettle();
    expect(find.textContaining('operations will choose'), findsOneWidget);
    expect(find.textContaining('Hand over'), findsNothing);
    expect(find.byType(ElevatedButton), findsNothing);
  });

  testWidgets('manager adds, edits and stops a truck, invites a driver', (
    t,
  ) async {
    await start(t, 'Try as transporter manager');
    await tapText(t, 'Fleet');
    await tapText(t, 'Add truck');
    await t.enterText(
      find.widgetWithText(TextField, 'Truck number'),
      'xx 00 zz 0009',
    );
    await tapText(t, 'Truck type');
    await t.tap(find.text('Bolero 8ft').last);
    await t.pumpAndSettle();
    await tapText(t, 'Number of axles');
    await t.tap(find.textContaining('2 axles').last);
    await t.pumpAndSettle();
    Future<void> type(String label, String text) =>
        t.enterText(find.widgetWithText(TextField, label), text);
    await type('Total weight on the RC (kg)', '18501');
    await type('Empty weight on the RC (kg)', '1700');
    await t.pumpAndSettle();
    await t.tap(find.byType(ElevatedButton));
    await t.pumpAndSettle();
    expect(find.textContaining('at most 18,500 kg'), findsOneWidget);
    await type('Total weight on the RC (kg)', '2700');
    await t.pumpAndSettle();
    expect(find.textContaining('legally carry 1,000 kg'), findsOneWidget);
    await t.drag(find.byType(ListView), const Offset(0, -600));
    await t.pumpAndSettle();
    await t.tap(find.byType(ElevatedButton));
    await t.pumpAndSettle();
    expect(find.text('XX 00 ZZ 0009'), findsOneWidget);

    await tapText(t, 'XX 00 ZZ 0009');
    await tapText(t, 'Deactivate truck');
    await tapText(t, 'Deactivate');
    expect((await repo.fleet()).trucks.first.isActive, isFalse);

    // Busy trucks cannot be stopped.
    await tapText(t, 'XX 00 AA 0001');
    expect(find.textContaining('4 unfinished shipments'), findsOneWidget);
    await tapText(t, 'Deactivate truck');
    expect(find.text('Deactivate'), findsNothing);
    await t.pageBack();
    await t.pumpAndSettle();

    await tapText(t, 'Drivers');
    await tapText(t, 'Invite driver');
    await tapText(t, 'Send invitation');
    expect(find.text("Enter the driver's name."), findsOneWidget);
    await t.enterText(
      find.widgetWithText(TextField, "Driver's full name"),
      'New Driver',
    );
    await t.enterText(
      find.widgetWithText(TextField, 'Email address'),
      'new@example.test',
    );
    await tapText(t, 'Send invitation');
    expect(find.textContaining('no email was sent'), findsOneWidget);
  });

  testWidgets('driver scans at pickup and confirms it', (t) async {
    await start(t, 'Try as driver');
    await tapText(t, 'Gurugram → Jaipur');
    await tapText(t, 'Scan packages at pickup (0 of 3)');
    expect(find.text('0 of 3'), findsOneWidget);

    Future<void> type(String number, String code) async {
      await t.enterText(find.widgetWithText(TextField, 'Package'), number);
      await t.enterText(find.widgetWithText(TextField, 'Code under QR'), code);
      await tapText(t, 'Add package');
    }

    await type('1', 'ABCD-EFGH');
    expect(find.textContaining('Wrong code'), findsOneWidget);
    expect(find.text('SHP-240203-001 scanned'), findsNothing);
    expect(find.text('0 of 3'), findsOneWidget);
    final code = printedCode(repo, 'SHP-240203-001');
    await type('1', code);
    expect(find.textContaining('Wrong code'), findsNothing);
    expect(find.text('1 of 3'), findsOneWidget);
    await type('1', code);
    expect(find.textContaining('already scanned'), findsOneWidget);
    await type('SHP-240204-020', code);
    expect(find.textContaining('Wrong shipment'), findsOneWidget);
    expect(find.text('1 of 3'), findsOneWidget);

    await tapText(t, 'Scan all 2');
    await tapText(t, 'Continue');
    await tapText(t, 'Confirm pickup');
    expect(find.text('Start trip to receiver'), findsOneWidget);
    expect(
      (await repo.getShipment(smallPickup)).status,
      ShipmentStatus.pickedUp,
    );
  });

  testWidgets('offline scans are shown as waiting and block pickup', (t) async {
    await start(t, 'Try as driver');
    await tapText(t, 'Gurugram → Jaipur');
    await tapText(t, 'Scan packages at pickup (0 of 3)');
    repo.offline = true;
    await tapText(t, 'Scan all 3');
    expect(find.text('3 of 3'), findsOneWidget);
    expect(find.textContaining('3 waiting to send'), findsOneWidget);
    expect(find.text('Continue'), findsNothing);
    await t.pageBack();
    await t.pumpAndSettle();
    expect(find.text('Confirm pickup'), findsNothing);
    repo.offline = false;
    await tapText(t, 'Send now');
    expect(find.text('Confirm pickup'), findsOneWidget);
  });

  testWidgets('delivery is shown only after the server accepts it', (t) async {
    await start(t, 'Try as driver');
    await repo.requestDeliveryOtp(shipmentId: arriving, key: 'warm-up');
    await scanAll(repo, arriving, ScanStage.delivery);
    await tapText(t, 'Noida → Chandigarh');
    await tapText(t, 'Complete delivery');

    await tapText(t, 'Complete delivery');
    expect(find.text('Send the code to the receiver.'), findsOneWidget);
    await tapText(t, 'Send code to receiver');
    expect(find.textContaining('Sample mode: no message'), findsOneWidget);
    await t.enterText(find.widgetWithText(TextField, '6-digit code'), '123456');
    await t.runAsync(() async {
      await t.ensureVisible(find.text('Sample mode only: use a test picture'));
      await t.pump();
      await t.tap(find.text('Sample mode only: use a test picture'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await t.pumpAndSettle();

    // The server finishes the work but the answer is lost.
    repo.loseNextReply = true;
    await tapText(t, 'Complete delivery');
    expect(find.text('Delivered'), findsNothing);
    expect(find.textContaining('No connection'), findsOneWidget);

    await tapText(t, 'Complete delivery');
    expect(find.text('Delivered'), findsOneWidget);
    await tapText(t, 'Back to my jobs');
    expect(find.text('Noida → Chandigarh'), findsNothing);
  });

  testWidgets('scrolling loads the next page', (t) async {
    await start(t, 'Try as transporter manager');
    await tapText(t, 'Assignments');
    await tapText(t, 'Delivered');
    final before = repo.calls;
    final position = t
        .state<ScrollableState>(
          find.descendant(
            of: find.byType(ListView).last,
            matching: find.byType(Scrollable),
          ),
        )
        .position;
    expect(repo.calls, before);
    position.jumpTo(position.maxScrollExtent);
    await t.pumpAndSettle();
    expect(repo.calls, before + 1);
  });

  testWidgets('a driver searches jobs', (t) async {
    await start(t, 'Try as driver');
    final all = await repo.listShipments(group: ShipmentGroup.active);
    expect(all.length, greaterThan(1));
    await t.enterText(find.byType(TextField), all.last.code);
    await t.pump(const Duration(milliseconds: 500));
    await t.pumpAndSettle();
    expect(find.widgetWithText(AppCard, all.last.code), findsOneWidget);
    expect(find.text(all.first.code), findsNothing);
    await t.tap(find.byTooltip('Clear search'));
    await t.pumpAndSettle();
    expect(find.widgetWithText(AppCard, all.first.code), findsOneWidget);
  });

  testWidgets('a manager filters trucks', (t) async {
    await start(t, 'Try as transporter manager');
    await tapText(t, 'Fleet');
    final busy = (await repo.fleet()).trucks.where((x) => x.activeTrips > 0);
    await t.tap(find.widgetWithText(ChoiceChip, 'On a trip'));
    await t.pumpAndSettle();
    expect(find.text(busy.first.number), findsOneWidget);
    expect(find.text('Free'), findsOneWidget, reason: 'only the button');
    await t.tap(find.widgetWithText(ChoiceChip, 'Free'));
    await t.pumpAndSettle();
    expect(find.text(busy.first.number), findsNothing);
    await t.tap(find.widgetWithText(ChoiceChip, 'Not in use'));
    await t.pumpAndSettle();
    expect(find.text('No trucks found'), findsOneWidget);
  });
}
