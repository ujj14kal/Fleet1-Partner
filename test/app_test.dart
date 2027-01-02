import 'dart:async';

import 'package:fleet1_driver/core/data/sample_partner_repository.dart';
import 'package:fleet1_driver/core/models/fleet.dart';
import 'package:fleet1_driver/core/models/account.dart';
import 'package:fleet1_driver/core/models/shipment.dart';
import 'package:fleet1_driver/core/router/app_router.dart';
import 'package:fleet1_driver/core/state/app_scope.dart';
import 'package:fleet1_driver/core/state/session.dart';
import 'package:fleet1_driver/design/design.dart';
import 'package:fleet1_driver/features/transporter/truck_type_screen.dart';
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

  Future<void> start(WidgetTester tester, [String? email]) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(PartnerApp(services: services));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1300));
    await tester.tap(find.text('Get started'));
    await tester.pumpAndSettle();
    if (email == null) return;
    await services.session.signIn(email, 'sample');
    await tester.pumpAndSettle();
  }

  Finder route(String from, String to) => find.byWidgetPredicate(
    (w) => w is F1Route && w.from == from && w.to == to,
  );

  Finder button(String label) =>
      find.byWidgetPredicate((w) => w is F1Button && w.label == label);

  Finder field(String label) =>
      find.byWidgetPredicate((w) => w is F1Field && w.label == label);

  Future<void> tapOn(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> tapText(WidgetTester tester, String text) =>
      tapOn(tester, find.text(text));

  /// Turns the pages of a list until [what] is on one.
  Future<void> seeNext(WidgetTester tester, Finder what) async {
    for (var i = 0; i < 20 && what.evaluate().isEmpty; i++) {
      await tester.scrollUntilVisible(
        find.text('See next'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tapText(tester, 'See next');
    }
    await tester.ensureVisible(what);
    await tester.pumpAndSettle();
  }

  Future<void> tapRoute(WidgetTester tester, String from, String to) =>
      tapOn(tester, route(from, to));

  Future<void> goBack(WidgetTester tester) =>
      tapOn(tester, find.bySemanticsLabel('Back').last);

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

    Future<void> signIn(WidgetTester t, String email) async {
      await t.enterText(find.byType(TextField).first, email);
      await t.enterText(find.byType(TextField).last, 'sample');
      await tapText(t, 'Sign in');
    }

    testWidgets('sample login decides the role and sign out skips intro', (
      t,
    ) async {
      await start(t);
      expect(find.textContaining('Sample mode.'), findsOneWidget);
      await signIn(t, managerEmail);
      expect(find.text('Need a truck'), findsOneWidget);
      expect(find.text('Fleet'), findsOneWidget);
      await tapText(t, 'Profile');
      await tapText(t, 'Sign out');
      expect(find.text('Get started'), findsNothing);
      await signIn(t, driverEmail);
      expect(find.text('My jobs'), findsOneWidget);
      expect(find.text('Fleet'), findsNothing);
      expect(find.text('Today'), findsOneWidget);
    });
  });

  testWidgets('manager assigns a truck and driver, then the driver sees it', (
    t,
  ) async {
    await start(t, managerEmail);
    await tapRoute(t, 'Delhi', 'Mumbai');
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
    await start(t, managerEmail);
    await tapRoute(t, 'Delhi', 'Mumbai');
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
    await start(t, managerEmail);
    final home = t.element(find.text('Need a truck'));
    unawaited(GoRouter.of(home).push('/t/shipment/$atHub'));
    await t.pumpAndSettle();
    expect(find.textContaining('operations will choose'), findsOneWidget);
    expect(find.textContaining('Hand over'), findsNothing);
    expect(find.byType(F1ActionBar), findsNothing);
  });

  testWidgets('a truck type is found by its wheels, or typed as Other', (
    t,
  ) async {
    await start(t, managerEmail);
    await tapText(t, 'Fleet');
    await tapText(t, 'Add truck');
    await t.enterText(field('Truck number'), 'xx 00 zz 0010');
    await tapOn(t, field('Truck type'));
    expect(find.text('Goods up to 600 kg'), findsOneWidget);
    // Only what is on the screen is built.
    expect(find.byType(TruckTypeCard).evaluate().length, lessThan(14));
    final search = find.byType(TextField).last;
    await t.enterText(search, '12 wheeler');
    await t.pumpAndSettle();
    expect(find.text('Total up to 35,000 kg'), findsWidgets);
    await tapText(t, 'Open truck, 12 wheeler');
    // Its axles are known, so they are filled in.
    expect(find.text('4 axles'), findsOneWidget);

    // The list again: a filter, then a name that is not in it.
    await tapText(t, 'Open truck, 12 wheeler');
    expect(find.text('Chosen now'), findsOneWidget);
    await tapText(t, 'Tipper');
    expect(find.text('Tipper, 6 wheeler'), findsOneWidget);
    expect(find.text('Tata Ace'), findsNothing);
    await t.enterText(search, 'milk van x');
    await t.pumpAndSettle();
    expect(find.text('No such truck in the list'), findsOneWidget);
    await tapText(t, 'Other');
    expect(find.text('milk van x'), findsWidgets);
    final name = field('What kind of truck is it?');
    await t.enterText(name, '12');
    await tapText(t, 'Use this type');
    expect(find.textContaining('Write the kind of truck, '), findsOneWidget);
    await t.enterText(name, ' Milk   van ');
    await tapText(t, 'Use this type');
    expect(find.text('Milk van'), findsOneWidget);
    expect(find.text('Weight from your RC'), findsOneWidget);

    await t.enterText(field('Total weight on the RC (kg)'), '30000');
    await t.enterText(field('Empty weight on the RC (kg)'), '9000');
    await t.drag(find.byType(ListView), const Offset(0, -600));
    await t.pumpAndSettle();
    await t.tap(find.byType(F1Button));
    await t.pumpAndSettle();
    final saved = (await repo.fleet()).trucks.firstWhere(
      (x) => x.number == 'XX 00 ZZ 0010',
    );
    expect(
      (saved.type, saved.typeOther, saved.axles),
      ('other', 'Milk van', 4),
    );
    expect(find.text('Milk van'), findsOneWidget);

    // Editing opens with the typed name, and another type takes it away.
    await tapText(t, 'XX 00 ZZ 0010');
    await tapText(t, 'Milk van');
    await t.enterText(search, 'chhota hathi');
    await t.pumpAndSettle();
    await tapText(t, 'Tata Ace');
    await t.pump(const Duration(seconds: 3));
    await tapOn(t, field('Number of axles'));
    await t.tap(find.textContaining('2 axles').last);
    await t.pumpAndSettle();
    await t.enterText(field('Total weight on the RC (kg)'), '1550');
    await t.enterText(field('Empty weight on the RC (kg)'), '950');
    await t.drag(find.byType(ListView), const Offset(0, -600));
    await t.pumpAndSettle();
    await tapText(t, 'Save changes');
    final now = (await repo.fleet()).trucks.firstWhere((x) => x.id == saved.id);
    expect(
      (now.type, now.typeOther, now.capacityKg),
      ('tata_ace_7ft', null, 600),
    );
  });

  testWidgets('manager adds, edits and stops a truck, invites a driver', (
    t,
  ) async {
    await start(t, managerEmail);
    await tapText(t, 'Fleet');
    await tapText(t, 'Add truck');
    await t.enterText(field('Truck number'), 'xx 00 zz 0009');
    await tapOn(t, field('Truck type'));
    await t.tap(find.text('Bolero'));
    await t.pumpAndSettle();
    await tapOn(t, field('Number of axles'));
    await t.tap(find.textContaining('2 axles').last);
    await t.pumpAndSettle();
    Future<void> type(String label, String text) =>
        t.enterText(field(label), text);
    await type('Total weight on the RC (kg)', '18501');
    await type('Empty weight on the RC (kg)', '1700');
    await t.pumpAndSettle();
    await t.tap(find.byType(F1Button));
    await t.pumpAndSettle();
    expect(find.textContaining('at most 18,500 kg'), findsOneWidget);
    await type('Total weight on the RC (kg)', '2700');
    await t.pumpAndSettle();
    expect(find.textContaining('legally carry 1,000 kg'), findsOneWidget);
    await t.drag(find.byType(ListView), const Offset(0, -600));
    await t.pumpAndSettle();
    await t.tap(find.byType(F1Button));
    await t.pumpAndSettle();
    expect(find.text('XX 00 ZZ 0009'), findsOneWidget);

    await tapText(t, 'XX 00 ZZ 0009');
    // The message that it was saved leaves by itself.
    await t.pump(const Duration(seconds: 3));
    await t.pumpAndSettle();
    await t.drag(find.byType(ListView), const Offset(0, -600));
    await t.pumpAndSettle();
    await tapText(t, 'Deactivate truck');
    await tapText(t, 'Deactivate');
    expect((await repo.fleet()).trucks.first.isActive, isFalse);

    // Busy trucks cannot be stopped.
    await seeNext(t, find.text('XX 00 AA 0001'));
    await tapText(t, 'XX 00 AA 0001');
    await t.drag(find.byType(ListView), const Offset(0, -600));
    await t.pumpAndSettle();
    expect(find.textContaining('4 unfinished shipments'), findsOneWidget);
    await tapText(t, 'Deactivate truck');
    expect(find.text('Deactivate'), findsNothing);
    await goBack(t);

    await tapText(t, 'Drivers');
    await tapText(t, 'Add driver');
    await tapOn(t, button('Add driver').last);
    expect(find.text("Enter the driver's name."), findsOneWidget);
    await t.enterText(field("Driver's full name"), 'New Driver');
    await tapOn(t, button('Add driver').last);
    expect(find.text("Enter the driver's mobile number."), findsOneWidget);
    await t.enterText(field('Mobile number'), '9876543211');
    await t.enterText(
      field('Email address (if they use one)'),
      'new@example.test',
    );
    await tapOn(t, button('Add driver').last);
    expect(find.textContaining('no email was sent'), findsOneWidget);

    await tapOn(t, button('Add driver'));
    await t.enterText(field("Driver's full name"), 'Number Only');
    await t.enterText(field('Mobile number'), '9876543210');
    await tapOn(t, button('Add driver').last);
    expect(
      find.text('Added. Tell Number Only to sign in with +91 98765 43210.'),
      findsOneWidget,
    );

    await t.pump(const Duration(seconds: 6)); // The message goes away.
    await tapText(t, 'Sample Driver 2');
    await t.enterText(field('Mobile number'), '9876543210');
    await tapOn(t, button('Save number'));
    expect(find.textContaining('already belongs to another'), findsOneWidget);
    await t.enterText(field('Mobile number'), '9876500000');
    await tapOn(t, button('Save number'));
    expect(find.text('Login number saved.'), findsOneWidget);
  });

  testWidgets('a manager changes the company name, never to nothing', (
    t,
  ) async {
    await start(t, managerEmail);
    await t.tap(find.text('Profile'));
    await t.pumpAndSettle();
    await tapText(t, 'Change company name');
    await t.enterText(field('Company name'), ' ');
    await tapOn(t, button('Save'));
    expect(find.text('Enter the name of your company.'), findsOneWidget);
    await t.enterText(field('Company name'), 'New Carrier');
    await tapOn(t, button('Save'));
    expect(find.text('New Carrier'), findsOneWidget);
  });

  testWidgets('driver scans at pickup and confirms it', (t) async {
    await start(t, driverEmail);
    await tapRoute(t, 'Gurugram', 'Jaipur');
    // The road to the pickup first, then the packages.
    expect(find.textContaining('Scan packages'), findsNothing);
    await tapText(t, 'Go to pickup');
    expect(find.text('Going to pickup'), findsWidgets);
    expect((await repo.getShipment(smallPickup)).isFollowed, isTrue);
    await tapText(t, 'I have reached the pickup');
    expect(find.text('At pickup'), findsWidgets);
    await tapText(t, 'Scan packages at pickup (0 of 3)');
    expect(find.text('0 of 3'), findsOneWidget);

    Future<void> type(String number, String code) async {
      await t.enterText(field('Package'), number);
      await t.enterText(field('Code under QR'), code);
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
    expect(
      (await repo.getShipment(smallPickup)).status,
      ShipmentStatus.pickedUp,
    );
    await tapText(t, 'Start to destination');
    expect(
      (await repo.getShipment(smallPickup)).status,
      ShipmentStatus.toReceiver,
    );
    expect(find.text('Open the map to the destination'), findsOneWidget);
  });

  testWidgets('a trip of a later day starts only after a question', (t) async {
    await start(t, driverEmail);
    final later = (await repo.listShipments(
      group: ShipmentGroup.active,
    )).firstWhere((s) => !s.isDueBy(DateTime.now()));
    await t.enterText(find.byType(TextField), later.code);
    await t.pump(const Duration(milliseconds: 500));
    await t.pumpAndSettle();
    await tapOn(t, find.textContaining('${later.code} ·'));
    await tapText(t, 'Go to pickup');
    expect(find.text('Start before the pickup date?'), findsOneWidget);
    await tapOn(t, button('Go back'));
    expect(find.text('Going to pickup'), findsNothing);
    await tapText(t, 'Go to pickup');
    await tapOn(t, button('Start now'));
    expect(find.text('Going to pickup'), findsWidgets);
  });

  testWidgets('offline scans are shown as waiting and block pickup', (t) async {
    await start(t, driverEmail);
    await tapRoute(t, 'Gurugram', 'Jaipur');
    await tapText(t, 'I am already at the pickup');
    await tapText(t, 'Scan packages at pickup (0 of 3)');
    repo.offline = true;
    await tapText(t, 'Scan all 3');
    expect(find.text('3 of 3'), findsOneWidget);
    expect(find.textContaining('3 waiting to send'), findsOneWidget);
    expect(find.text('Continue'), findsNothing);
    await goBack(t);
    expect(find.text('Confirm pickup'), findsNothing);
    repo.offline = false;
    await tapText(t, 'Send now');
    expect(find.text('Confirm pickup'), findsOneWidget);
  });

  testWidgets('the last stretch, a failed attempt and another try', (t) async {
    await start(t, driverEmail);
    await tapRoute(t, 'Noida', 'Chandigarh');
    await tapText(t, 'Out for delivery');
    expect((await repo.getShipment(arriving)).outForDeliveryAt, isNotNull);
    expect(button('Out for delivery'), findsNothing);

    await tapText(t, 'Could not deliver');
    await tapText(t, 'Another reason');
    await tapText(t, 'Send');
    expect(find.text('Write what happened.'), findsOneWidget);
    await t.enterText(field('What happened?'), 'The road is closed');
    await tapText(t, 'Send');
    final after = await repo.getShipment(arriving);
    expect(
      [after.status, after.outForDeliveryAt],
      [ShipmentStatus.toReceiver, null],
    );
    expect(after.history.last.note, contains('The road is closed'));
    // The driver can signal the next try.
    expect(button('Out for delivery'), findsOneWidget);
  });

  testWidgets('a pickup without goods is told, and stays planned', (t) async {
    await start(t, driverEmail);
    await tapRoute(t, 'Gurugram', 'Jaipur');
    expect(find.text('Could not pick up'), findsNothing);
    await tapText(t, 'I am already at the pickup');
    await tapText(t, 'Could not pick up');
    await tapText(t, 'The goods are not ready');
    await tapText(t, 'Send');
    final after = await repo.getShipment(smallPickup);
    expect(after.status, ShipmentStatus.assigned);
    expect(after.history.last.note, contains('not ready'));
  });

  testWidgets('a breakdown: the manager moves everything on the truck', (
    t,
  ) async {
    await start(t, managerEmail);
    final before = await repo.getShipment(arriving);
    await tapRoute(t, 'Noida', 'Chandigarh');
    await tapText(t, 'Breakdown? Change truck or driver');
    await t.enterText(find.byType(TextField), '0006');
    await t.pump(const Duration(seconds: 1));
    await t.pumpAndSettle();
    await tapText(t, 'XX 00 AA 0006');
    await tapText(t, 'Sample Driver 4');
    await tapText(t, 'Assign to this shipment');
    expect(find.text('Change on the road?'), findsOneWidget);
    expect(find.textContaining('e-way bill'), findsOneWidget);
    await tapText(t, 'Yes, change');
    final after = await repo.getShipment(arriving);
    expect(after.truckId, isNot(before.truckId));
    expect(
      [after.status, after.driverName],
      [before.status, 'Sample Driver 4'],
    );
    expect(after.history.last.note, contains('moved to truck'));
  });

  testWidgets('a failed attempt from the delivery form', (t) async {
    await start(t, driverEmail);
    await scanAll(repo, arriving, ScanStage.delivery);
    await tapRoute(t, 'Noida', 'Chandigarh');
    await tapOn(t, button('Complete delivery'));
    await tapText(t, 'Could not deliver');
    await tapText(t, 'Receiver refuses the goods');
    await tapText(t, 'Send');
    expect(find.text('Shipment details'), findsOneWidget);
    expect(
      (await repo.getShipment(arriving)).history.last.note,
      contains('refuses'),
    );
  });

  testWidgets('delivery is shown only after the server accepts it', (t) async {
    await start(t, driverEmail);
    await repo.requestDeliveryOtp(shipmentId: arriving, key: 'warm-up');
    await scanAll(repo, arriving, ScanStage.delivery);
    await tapRoute(t, 'Noida', 'Chandigarh');
    await tapOn(t, button('Complete delivery'));

    await tapOn(t, button('Complete delivery'));
    expect(find.text('Send the delivery code first.'), findsOneWidget);
    await tapText(t, 'Send delivery code');
    expect(find.textContaining('Sample mode: no message'), findsOneWidget);
    await t.enterText(field('6-digit code'), '123456');
    await t.runAsync(() async {
      await t.ensureVisible(find.text('Sample mode only: use a test picture'));
      await t.pump();
      await t.tap(find.text('Sample mode only: use a test picture'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await t.pumpAndSettle();

    // The server finishes the work but the answer is lost.
    repo.loseNextReply = true;
    await tapOn(t, button('Complete delivery'));
    expect(find.text('Delivered'), findsNothing);
    expect(find.textContaining('No connection'), findsOneWidget);

    await tapOn(t, button('Complete delivery'));
    expect(find.text('Delivered'), findsOneWidget);
    await tapText(t, 'Back to my jobs');
    expect(route('Noida', 'Chandigarh'), findsNothing);
  });

  testWidgets('three at a time, the next page of the server in time', (
    t,
  ) async {
    await start(t, managerEmail);
    await tapOn(t, find.text('Assigned').last);
    await tapText(t, 'Delivered');
    final before = repo.calls;
    expect(find.byType(ShipmentCard), findsNWidgets(3));
    for (var i = 0; i < 5; i++) {
      await tapText(t, 'See next');
      expect(find.byType(ShipmentCard), findsNWidgets(3));
    }
    expect(repo.calls, before + 1);
  });

  testWidgets('a driver searches jobs', (t) async {
    await start(t, driverEmail);
    final all = await repo.listShipments(group: ShipmentGroup.active);
    expect(all.length, greaterThan(1));
    await t.enterText(find.byType(TextField), all.last.code);
    await t.pump(const Duration(milliseconds: 500));
    await t.pumpAndSettle();
    expect(find.textContaining('${all.last.code} ·'), findsOneWidget);
    expect(find.textContaining(all.first.code), findsNothing);
    await t.tap(find.byTooltip('Clear search'));
    await t.pumpAndSettle();
    expect(find.textContaining('${all.first.code} ·'), findsOneWidget);
  });

  testWidgets('a manager filters trucks', (t) async {
    await start(t, managerEmail);
    await tapText(t, 'Fleet');
    final busy = (await repo.fleet()).trucks.where((x) => x.activeTrips > 0);
    await t.tap(find.widgetWithText(F1ChoicePill, 'On a trip'));
    await t.pumpAndSettle();
    expect(find.text(busy.first.number), findsOneWidget);
    expect(find.text('Free'), findsOneWidget, reason: 'only the button');
    await t.tap(find.widgetWithText(F1ChoicePill, 'Free'));
    await t.pumpAndSettle();
    expect(find.text(busy.first.number), findsNothing);
    await t.tap(find.widgetWithText(F1ChoicePill, 'Not in use'));
    await t.pumpAndSettle();
    expect(find.text('No trucks found'), findsOneWidget);
  });

  testWidgets('a large fleet comes page by page', (t) async {
    await start(t, managerEmail);
    final all = (await repo.fleet()).trucks;
    expect(all.length, greaterThan(20));
    await tapText(t, 'Fleet');
    await t.pumpAndSettle();
    final before = repo.calls;
    await seeNext(t, find.text(all.last.number));
    expect(repo.calls, before + 1, reason: 'one more page');
    // The search asks the server, not only the rows on screen.
    await t.enterText(
      find.byType(TextField),
      all.last.number.replaceAll(' ', '').toLowerCase(),
    );
    await t.pump(const Duration(milliseconds: 500));
    await t.pumpAndSettle();
    expect(find.text(all.last.number), findsOneWidget);
    expect(find.text(all.first.number), findsNothing);
    expect(repo.calls, before + 2);
  });

  test('sample pages hold every truck once', () async {
    await repo.signIn(managerEmail, '');
    final all = (await repo.fleet()).trucks;
    final first = await repo.listTrucks();
    final next = await repo.listTrucks(after: first.rows.last.id);
    expect(first.counts![FleetUse.all], all.length);
    expect(next.counts, isNull);
    expect(
      {
        for (final x in [...first.rows, ...next.rows]) x.id,
      },
      {for (final x in all) x.id},
    );
  });
}
