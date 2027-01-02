import 'dart:async';

import 'package:fleet1_driver/core/data/partner_exception.dart';
import 'package:fleet1_driver/core/data/sample_partner_repository.dart';
import 'package:fleet1_driver/core/location/location_access.dart';
import 'package:fleet1_driver/core/location/location_host.dart';
import 'package:fleet1_driver/core/location/location_share.dart';
import 'package:fleet1_driver/core/location/trip_tracker.dart';
import 'package:fleet1_driver/core/models/shipment.dart';
import 'package:fleet1_driver/core/state/app_scope.dart';
import 'package:fleet1_driver/features/driver/scan_screen.dart';
import 'package:fleet1_driver/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers.dart';

class FakeHost implements LocationHost {
  LocationShare? running;
  int starts = 0, forgotten = 0;
  bool refuses = false;
  late void Function(TrackStatus) tell;
  late void Function() end;

  @override
  set onStatus(void Function(TrackStatus) listener) => tell = listener;
  @override
  set onEnded(void Function() listener) => end = listener;
  @override
  Future<bool> get isRunning async => running != null;
  @override
  Future<bool> start(LocationShare share) async {
    if (refuses) return false;
    if (running == null) starts++;
    running = share;
    return true;
  }

  @override
  Future<void> stop() async => running = null;
  @override
  Future<void> forgetPoints() async => forgotten++;
}

class FakeAccess implements LocationAccess {
  AccessProblem? now = AccessProblem.notAllowed;
  AccessProblem? afterAsking;
  int asked = 0;
  final List<AccessProblem> settings = [];
  bool saves = false;
  int battery = 0;
  final switchedNow = StreamController<void>.broadcast();

  @override
  Stream<void> get switched => switchedNow.stream;

  @override
  Future<AccessProblem?> check() async => now;
  @override
  Future<AccessProblem?> request() async {
    asked++;
    return now = afterAsking;
  }

  @override
  Future<void> openSettings(AccessProblem problem) async =>
      settings.add(problem);
  @override
  Future<bool> batterySaves() async => saves;
  @override
  Future<void> allowBattery() async {
    battery++;
    saves = false;
  }
}

void main() {
  late SamplePartnerRepository repo;
  late FakeHost host;
  late FakeAccess access;
  late AppServices services;

  AppServices build() =>
      AppServices(repo, locationHost: host, locationAccess: access);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ScanScreen.cameraEnabled = false;
    repo = instantRepository();
    host = FakeHost();
    access = FakeAccess();
    services = build();
  });

  /// The same phone, app opened again. The login is still there.
  Future<void> reopen() async {
    services = build();
    await services.session.restore();
  }

  group('without screens', () {
    late Shipment trip;
    setUp(() async {
      access.now = null;
      await services.session.signIn(driverEmail, 'x');
      trip = await repo.getShipment(arriving);
      await services.location.start(trip);
    });

    Shipment changed(ShipmentStatus status, {String? driver}) => Shipment(
      id: trip.id,
      code: trip.code,
      goods: trip.goods,
      packaging: trip.packaging,
      status: status,
      packages: trip.packages,
      pickup: trip.pickup,
      receiver: trip.receiver,
      createdAt: trip.createdAt,
      truckId: trip.truckId,
      driverId: driver ?? trip.driverId,
    );
    Future<void> see(Shipment s) async {
      services.shipments.changed(s);
      await pumpEventQueue();
    }

    test('for a whole truck it goes on until the server ends it', () async {
      await services.location.start(trip, wholeTruck: true);
      expect(services.location.isOnFor('another', trip.truckId), isTrue);
      expect(services.location.isOnFor('another', 'other-truck'), isFalse);
      // One of hundreds is delivered: the others still need the location.
      await see(changed(ShipmentStatus.delivered));
      expect(host.running, isNotNull);
      await reopen();
      expect(services.location.isOnFor('another', trip.truckId), isTrue);
      host.end();
      expect(services.location.isOnFor('another', trip.truckId), isFalse);
    });

    test('is saved, with the shipment in the notification', () async {
      expect(host.running!.title, 'Sharing your location for ${trip.code}');
      expect((await LocationShare.load())!.token, host.running!.token);
      expect(services.location.isOnFor(trip.id), isTrue);
    });

    test('delivered, cancelled, at a hub or another driver: stops', () async {
      for (final end in [
        changed(ShipmentStatus.delivered),
        changed(ShipmentStatus.cancelled),
        changed(ShipmentStatus.atHub),
        changed(ShipmentStatus.toReceiver, driver: 'someone-else'),
      ]) {
        await services.location.start(trip);
        expect(host.running, isNotNull);
        await see(changed(ShipmentStatus.toReceiver));
        expect(host.running, isNotNull, reason: 'still on the way');
        await see(end);
        expect(host.running, isNull, reason: end.status.id);
        expect(await LocationShare.load(), isNull);
        expect(services.location.isOnFor(trip.id), isFalse);
      }
    });

    test('two shipments on one truck: stops after the last', () async {
      final token = host.running!.token;
      final second = Shipment.fromJson({
        'id': 'second',
        'shipment_code': 'SHP-2',
        'status': 'picked_up',
        'truck_id': trip.truckId,
        'driver_id': trip.driverId,
        'created_at': '2026-12-23T00:00:00Z',
      });
      await services.location.start(second);
      expect(host.running!.title, 'Sharing your location for 2 shipments');
      expect(host.running!.token, token);
      await see(changed(ShipmentStatus.delivered));
      expect(host.running!.title, 'Sharing your location for SHP-2');
    });

    test('another truck: old points are never sent for the new one', () async {
      final before = host.forgotten, token = host.running!.token;
      await services.location.start(
        Shipment.fromJson({
          'id': arriving,
          'shipment_code': 'SHP-3',
          'status': 'picked_up',
          'truck_id': 'other-truck',
          'driver_id': trip.driverId,
          'created_at': '2026-12-23T00:00:00Z',
        }),
      );
      expect(host.forgotten, before + 1);
      expect(host.running!.token, isNot(token));
      expect(host.running!.shipments, {arriving: 'SHP-3'});
    });

    test('sign out stops it and leaves nothing behind', () async {
      await services.session.signOut();
      expect(host.running, isNull);
      expect(await LocationShare.load(), isNull);
      repo.offline = true;
      await services.session.signIn(driverEmail, 'x');
      expect(host.running, isNull);
    });

    test('app closed: goes on. Force stop or restart: starts again', () async {
      await reopen();
      expect(host.starts, 1, reason: 'the service was still running');
      host.running = null;
      await reopen();
      expect(host.running!.shipments.keys, [trip.id]);
    });

    test('ended by the server while the app was closed: stays off', () async {
      await LocationShare.forget();
      host.running = null;
      await services.location.resume();
      expect(host.running, isNull);
      expect(services.location.isOnFor(trip.id), isFalse);
    });

    test('another person signs in on this phone', () async {
      await services.session.signIn(managerEmail, 'x');
      expect(host.running, isNull);
      expect(await LocationShare.load(), isNull);
    });

    test(
      'permission taken away: says so, and goes on when it is back',
      () async {
        host.running = null;
        access.now = AccessProblem.notAllowed;
        await services.location.resume();
        expect(services.location.problem, AccessProblem.notAllowed);
        expect(host.running, isNull);
        access.now = null;
        await services.location.resume();
        expect(services.location.problem, isNull);
        expect(host.running, isNotNull);
      },
    );

    test('the phone or server refuses to start', () async {
      await services.session.signOut();
      await services.session.signIn(driverEmail, 'x');
      repo.offline = true;
      await expectLater(
        services.location.start(trip),
        throwsA(isA<PartnerException>()),
      );
      expect(await LocationShare.load(), isNull);
      repo.offline = false;
      host.refuses = true;
      await expectLater(
        services.location.start(trip),
        throwsA(isA<PartnerException>()),
      );
    });
  });

  group('on screen', () {
    Future<void> tapText(WidgetTester tester, String text) async {
      await tester.ensureVisible(find.text(text));
      await tester.pumpAndSettle();
      await tester.tap(find.text(text));
      await tester.pumpAndSettle();
    }

    /// Opens the job whose packages are all scanned and confirms the pickup.
    Future<void> pickUp(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await repo.signIn(driverEmail, 'x');
      await scanAll(repo, smallPickup, ScanStage.pickup);
      final s = await repo.getShipment(smallPickup);
      await tester.pumpWidget(PartnerApp(services: services));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('${s.code} ·'));
      await tester.pumpAndSettle();
      await tapText(tester, 'Confirm pickup');
    }

    testWidgets('explains first, then the phone asks, then it runs', (t) async {
      await pickUp(t);
      expect(find.text('Share your location on this trip?'), findsOneWidget);
      expect(find.textContaining('app is closed'), findsOneWidget);
      expect(access.asked, 0);
      await tapText(t, 'Continue');
      expect(access.asked, 1);
      expect(host.running!.shipments.keys, [smallPickup]);
      expect(
        find.textContaining('is shared with the customer'),
        findsOneWidget,
      );

      host.tell(const TrackStatus(waiting: 9));
      await t.pumpAndSettle();
      expect(find.textContaining('No network.'), findsOneWidget);
      host.tell(const TrackStatus(trouble: LocationTrouble.off));
      await t.pumpAndSettle();
      expect(find.textContaining('switched off on this phone'), findsOneWidget);
      host.end();
      await t.pumpAndSettle();
      expect(find.text('Turn on'), findsOneWidget);
    });

    testWidgets('refused: the trip goes on, a red card stays', (t) async {
      access.afterAsking = AccessProblem.notAllowed;
      await pickUp(t);
      await tapText(t, 'Go back');
      expect(access.asked, 0);
      expect(
        (await repo.getShipment(smallPickup)).status,
        ShipmentStatus.pickedUp,
      );
      await tapText(t, 'Turn on');
      await tapText(t, 'Continue');
      expect(access.asked, 1);
      expect(host.running, isNull);
      expect(find.textContaining('cannot see the truck'), findsOneWidget);
      expect(find.text('Start to destination'), findsOneWidget);
    });

    testWidgets('location off: starts on the way back from settings', (
      t,
    ) async {
      access.now = AccessProblem.off;
      await pickUp(t);
      expect(find.text('Location is switched off'), findsOneWidget);
      await tapText(t, 'Switch on');
      expect(access.settings, [AccessProblem.off]);
      expect(host.running, isNull);
      access.now = null;
      await services.location.resume();
      await t.pumpAndSettle();
      expect(host.running, isNotNull);
    });

    testWidgets('starts on the way to the pickup, once', (t) async {
      access.now = null;
      await repo.signIn(driverEmail, 'x');
      final s = await repo.updatePickupTrip(
        shipmentId: smallPickup,
        reached: false,
        key: 'go',
      );
      await services.session.signIn(driverEmail, 'x');
      await services.location.start(s);
      await services.location.saw(s);
      expect(host.running!.shipments.keys, [smallPickup]);
    });

    testWidgets('battery saving: asked at once, and the warning goes', (
      t,
    ) async {
      access
        ..now = null
        ..saves = true;
      await pickUp(t);
      expect(find.text('Keep sharing with the screen off'), findsOneWidget);
      await tapText(t, 'Go back');
      expect(host.running, isNotNull);
      expect(find.textContaining('may stop the sharing'), findsOneWidget);
      // Not asked again and again.
      await services.location.resume();
      await t.pump(const Duration(seconds: 2));
      await t.pumpAndSettle();
      expect(find.text('Keep sharing with the screen off'), findsNothing);
      await tapText(t, 'Change');
      await tapText(t, 'Open settings');
      expect(access.battery, 1);
      expect(find.textContaining('may stop the sharing'), findsNothing);
    });

    testWidgets('battery allowed in the settings: the warning goes', (t) async {
      access
        ..now = null
        ..saves = true;
      await pickUp(t);
      await tapText(t, 'Go back');
      access.saves = false;
      await services.location.resume();
      await t.pumpAndSettle();
      expect(find.textContaining('may stop the sharing'), findsNothing);
      await t.pump(const Duration(seconds: 2));
    });

    testWidgets('switched off on the way: the app asks by itself', (t) async {
      access.now = null;
      await pickUp(t);
      access.now = AccessProblem.off;
      host.tell(const TrackStatus(trouble: LocationTrouble.off));
      await t.pump(const Duration(seconds: 2));
      await t.pumpAndSettle();
      expect(find.text('Location is switched off'), findsOneWidget);
      expect(find.textContaining('switched off on this phone'), findsOneWidget);
      access.now = null; // the phone switches it on
      await tapText(t, 'Switch on');
      expect(access.settings, [AccessProblem.off]);
      expect(find.textContaining('switched off on this phone'), findsNothing);
    });

    testWidgets('refused twice on the way: the settings are opened', (t) async {
      access.now = null;
      await pickUp(t);
      access.now = AccessProblem.notAllowed;
      access.afterAsking = AccessProblem.blocked; // the phone shows nothing
      host.tell(const TrackStatus(trouble: LocationTrouble.notAllowed));
      await t.pump(const Duration(seconds: 2));
      await t.pumpAndSettle();
      await tapText(t, 'Continue');
      expect(find.text('Location is not allowed'), findsOneWidget);
      access.now = null; // allowed there
      await tapText(t, 'Open settings');
      expect(access.settings, [AccessProblem.blocked]);
      expect(find.textContaining('is not allowed'), findsNothing);
    });

    testWidgets('switched on in the notification bar: question and warning go, '
        'and the next time it asks again', (t) async {
      services = build(); // so that it listens on the clock of this test
      access.now = null;
      await pickUp(t);
      for (var time = 0; time < 2; time++) {
        // The phone still gives the old answer when it tells of the change.
        access.switchedNow.add(null);
        await t.pump();
        access.now = AccessProblem.off;
        await t.pump(const Duration(seconds: 2));
        await t.pump(const Duration(seconds: 2));
        await t.pumpAndSettle();
        expect(find.text('Location is switched off'), findsOneWidget);
        access.now = null;
        access.switchedNow.add(null);
        await t.pumpAndSettle();
        expect(find.text('Location is switched off'), findsNothing);
        expect(find.textContaining('switched off on this phone'), findsNothing);
        expect(find.text('Confirm pickup'), findsNothing);
        await t.pump(const Duration(seconds: 3));
      }
      expect(access.settings, isEmpty);
    });

    testWidgets('refused, then on: gone with the next report', (t) async {
      access.now = null;
      await pickUp(t);
      access.now = AccessProblem.off;
      await services.location.resume();
      await t.pump(const Duration(seconds: 2));
      await t.pumpAndSettle();
      await tapText(t, 'Go back');
      expect(find.textContaining('switched off on this phone'), findsOneWidget);
      access.now = null;
      host.tell(const TrackStatus());
      await t.pumpAndSettle();
      expect(find.textContaining('switched off on this phone'), findsNothing);
    });

    testWidgets('allowed already: no questions', (t) async {
      access.now = null;
      await pickUp(t);
      expect(find.text('Go back'), findsNothing);
      expect(host.running, isNotNull);
    });
  });
}
