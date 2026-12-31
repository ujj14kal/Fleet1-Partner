import 'dart:typed_data';

import 'package:fleet1_driver/core/data/partner_exception.dart';
import 'package:fleet1_driver/core/data/sample_partner_repository.dart';
import 'package:fleet1_driver/core/models/account.dart';
import 'package:fleet1_driver/core/models/fleet.dart';
import 'package:fleet1_driver/core/models/many.dart';
import 'package:fleet1_driver/core/models/shipment.dart';
import 'package:fleet1_driver/core/models/weight_limits.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

Matcher failsWith(ErrorCode code) =>
    throwsA(isA<PartnerException>().having((e) => e.code, 'code', code));

void main() {
  late SamplePartnerRepository repo;
  setUp(() => repo = instantRepository());

  group('status rules', () {
    test('delivered is never offered as a plain status change', () {
      for (final role in PartnerRole.values) {
        for (final status in ShipmentStatus.values) {
          expect(
            status.nextFor(role),
            isNot(contains(ShipmentStatus.delivered)),
          );
          expect(
            status.nextFor(role),
            isNot(contains(ShipmentStatus.cancelled)),
          );
        }
      }
    });

    test('only the driver can confirm pickup', () {
      expect(ShipmentStatus.assigned.nextFor(PartnerRole.manager), isEmpty);
      expect(ShipmentStatus.assigned.nextFor(PartnerRole.driver), [
        ShipmentStatus.pickedUp,
      ]);
    });

    test('nobody here can choose the next transporter at a hub', () async {
      for (final role in PartnerRole.values) {
        expect(ShipmentStatus.toTransporter.nextFor(role), [
          ShipmentStatus.atHub,
        ]);
        expect(ShipmentStatus.atHub.nextFor(role), isEmpty);
        expect(ShipmentStatus.handedOver.nextFor(role), [
          ShipmentStatus.toReceiver,
        ]);
      }
      await repo.signIn(managerEmail, '');
      await expectLater(
        repo.updateStatus(
          shipmentId: atHub,
          status: ShipmentStatus.handedOver,
          city: 'Indore',
          note: '',
          key: 'h',
        ),
        failsWith(ErrorCode.notAllowed),
      );
    });
  });

  group('assignment', () {
    Future<Shipment> assign(String key, {String truck = 'sample-truck-003'}) =>
        repo.assignTruck(
          shipmentId: needsTruck,
          truckId: truck,
          driverId: 'sample-driver-001',
          key: key,
        );

    test('the chosen driver sees the shipment afterwards', () async {
      await repo.signIn(driverEmail, '');
      await expectLater(
        repo.getShipment(needsTruck),
        failsWith(ErrorCode.notFound),
      );
      await repo.signIn(managerEmail, '');
      expect((await repo.getShipment(needsTruck)).needsTruck, isTrue);
      expect((await assign('k1')).needsTruck, isFalse);
      await repo.signIn(driverEmail, '');
      expect((await repo.getShipment(needsTruck)).truckId, 'sample-truck-003');
    });

    test('same key repeats the answer, changed request is refused', () async {
      await repo.signIn(managerEmail, '');
      final first = await assign('k1');
      final history = first.history.length;
      expect((await assign('k1')).history.length, history);
      expect((await repo.getShipment(needsTruck)).history.length, history);
      await expectLater(
        assign('k1', truck: 'sample-truck-004'),
        failsWith(ErrorCode.keyReused),
      );
    });

    test('a truck is not given more than its RC allows', () async {
      await repo.signIn(managerEmail, '');
      // 11,000 kg on a truck that may carry 750 kg.
      await expectLater(
        assign('k9', truck: 'sample-truck-002'),
        throwsA(
          isA<PartnerException>()
              .having((e) => e.code, 'code', ErrorCode.overWeight)
              .having((e) => e.message, 'why', contains('10,250 kg over')),
        ),
      );
      expect((await repo.getShipment(needsTruck)).needsTruck, isTrue);
    });

    test('drivers cannot assign, and it stops at pickup', () async {
      await repo.signIn(driverEmail, '');
      await expectLater(assign('k1'), failsWith(ErrorCode.notAllowed));
      await repo.signIn(managerEmail, '');
      await expectLater(
        repo.assignTruck(
          shipmentId: arriving,
          truckId: 'sample-truck-003',
          driverId: 'sample-driver-001',
          key: 'k2',
        ),
        failsWith(ErrorCode.invalidStatus),
      );
    });
  });

  group('fleet', () {
    setUp(() => repo.signIn(managerEmail, ''));
    Future<Truck> truck(String id) async =>
        (await repo.fleet()).trucks.firstWhere((t) => t.id == id);
    Future<Truck> save(
      String number, {
      String? id,
      String key = 'k',
      int gross = 7500,
    }) => repo.saveTruck(
      id: id,
      number: number,
      type: 'open_14ft',
      axles: 2,
      grossKg: gross,
      unladenKg: 3500,
      key: key,
    );

    test('counts unfinished shipments of each truck and driver', () async {
      final before = await truck('sample-truck-001');
      expect(before.activeTrips, 4);
      expect((await repo.fleet()).drivers.first.activeTrips, 4);
      await repo.assignTruck(
        shipmentId: handedToUs,
        truckId: 'sample-truck-001',
        driverId: 'sample-driver-020',
        key: 'a',
      );
      expect((await truck('sample-truck-001')).activeTrips, 5);
    });

    test('the RC total must be within the government limit', () async {
      expect((await save('XX 00 ZZ 0007', gross: 18500)).capacityKg, 15000);
      await expectLater(
        save('XX 00 ZZ 0008', gross: 18501, key: 'k8'),
        failsWith(ErrorCode.overWeight),
      );
      await expectLater(
        save('XX 00 ZZ 0008', gross: 3500, key: 'k9'),
        failsWith(ErrorCode.invalidInput),
      );
    });

    test('no load before FLEET1 has checked the RC', () async {
      expect((await truck('sample-truck-001')).rcChecked, isTrue);
      final added = await save('XX 00 ZZ 0010', key: 'rc');
      expect(added.rcChecked, isFalse);
      await expectLater(
        repo.assignTruck(
          shipmentId: handedToUs,
          truckId: added.id,
          driverId: 'sample-driver-020',
          key: 'rc1',
        ),
        failsWith(ErrorCode.invalidInput),
      );
      final load = await repo.previewLoad(
        const WorkFilter(),
        count: 1,
        truckId: added.id,
      );
      expect((load.rcWaiting, load.most, load.isTooHeavy), (true, null, false));
      expect(rcProblem(added), contains('has not checked the RC'));
      // Other weights on a checked truck: it waits again.
      final changed = await save(
        'XX 00 AA 0001',
        id: 'sample-truck-001',
        key: 'rc2',
      );
      expect(changed.rcChecked, isFalse);
    });

    test('the check is read from the server, old or new', () {
      final row = {'id': 't', 'truck_number': 'XX 1'};
      expect(Truck.fromJson(row).rcChecked, isTrue);
      expect(
        Truck.fromJson({...row, 'rc_checked_at': null}).rcChecked,
        isFalse,
      );
      expect(
        Truck.fromJson({
          ...row,
          'rc_checked_at': '2026-12-31T16:01:01Z',
        }).rcChecked,
        isTrue,
      );
    });

    test('adding twice with one key makes one truck', () async {
      final count = (await repo.fleet()).trucks.length;
      final first = await save('XX 00 ZZ 0001');
      expect((await save('XX 00 ZZ 0001')).id, first.id);
      expect((await repo.fleet()).trucks, hasLength(count + 1));
      await expectLater(
        save('xx00zz0001', key: 'other'),
        failsWith(ErrorCode.invalidInput),
      );
      final changed = await save('XX 00 ZZ 0002', id: first.id, key: 'edit');
      expect((changed.id, changed.number), (first.id, 'XX 00 ZZ 0002'));
      expect((await repo.fleet()).trucks, hasLength(count + 1));
    });

    test('a busy truck stays in use; a free one can be stopped', () async {
      Future<Truck> stop(String id) =>
          repo.setTruckActive(truckId: id, active: false, key: id);
      await expectLater(
        stop('sample-truck-001'),
        failsWith(ErrorCode.invalidStatus),
      );
      expect((await stop('sample-truck-020')).isActive, isFalse);
      await expectLater(
        repo.assignTruck(
          shipmentId: needsTruck,
          truckId: 'sample-truck-020',
          driverId: 'sample-driver-001',
          key: 'a',
        ),
        failsWith(ErrorCode.notFound),
      );
    });

    test('drivers cannot read or change the fleet', () async {
      await repo.signIn(driverEmail, '');
      await expectLater(repo.fleet(), failsWith(ErrorCode.notAllowed));
      await expectLater(save('XX 1'), failsWith(ErrorCode.notAllowed));
      await expectLater(
        repo.inviteDriver(email: 'a@example.test', fullName: 'A', key: 'i'),
        failsWith(ErrorCode.notAllowed),
      );
    });
  });

  group('delivery', () {
    setUp(() => repo.signIn(driverEmail, ''));

    Future<Shipment> complete({
      String otp = SamplePartnerRepository.testOtp,
      required String key,
    }) => repo.completeDelivery(
      shipmentId: arriving,
      otp: otp,
      receivedBy: 'Receiver',
      remarks: '',
      photoPath: 'photo.jpg',
      key: key,
    );

    test('pickup needs every package scanned', () async {
      Future<Shipment> pickUp(String key) => repo.updateStatus(
        shipmentId: smallPickup,
        status: ShipmentStatus.pickedUp,
        city: 'Gurugram',
        note: '',
        key: key,
      );
      await expectLater(pickUp('a'), failsWith(ErrorCode.invalidStatus));
      await scanAll(repo, smallPickup, ScanStage.pickup);
      expect((await pickUp('b')).status, ShipmentStatus.pickedUp);
    });

    test('needs all scans, a sent code and the right code', () async {
      await expectLater(complete(key: '1'), failsWith(ErrorCode.invalidStatus));
      await scanAll(repo, arriving, ScanStage.delivery);
      await expectLater(complete(key: '2'), failsWith(ErrorCode.wrongCode));
      await repo.requestDeliveryOtp(shipmentId: arriving, key: 'otp');
      await expectLater(
        complete(otp: '000000', key: '3'),
        failsWith(ErrorCode.wrongCode),
      );
      final done = await complete(key: '4');
      expect(done.status, ShipmentStatus.delivered);
      expect(done.proof!.packagesDelivered, 4);
      await expectLater(complete(key: '5'), failsWith(ErrorCode.invalidStatus));
    });

    test('stops after five wrong codes', () async {
      await scanAll(repo, arriving, ScanStage.delivery);
      await repo.requestDeliveryOtp(shipmentId: arriving, key: 'otp');
      for (var i = 0; i < 5; i++) {
        await expectLater(
          complete(otp: '000000', key: 'w$i'),
          failsWith(ErrorCode.wrongCode),
        );
      }
      await expectLater(
        complete(key: 'right'),
        failsWith(ErrorCode.tooManyAttempts),
      );
      await repo.requestDeliveryOtp(shipmentId: arriving, key: 'new otp');
      final done = await complete(key: 'after new code');
      expect(done.status, ShipmentStatus.delivered);
    });

    test('a manager cannot complete, scan or upload for the driver', () async {
      await repo.signIn(managerEmail, '');
      await expectLater(complete(key: 'm'), failsWith(ErrorCode.notAllowed));
      final p = (await repo.listPackages(arriving)).first;
      await expectLater(
        repo.scanPackage(
          qr: repo.labelOf(p.code),
          stage: ScanStage.delivery,
          key: 's',
        ),
        failsWith(ErrorCode.notAllowed),
      );
      await expectLater(
        repo.uploadDeliveryPhoto(
          shipmentId: arriving,
          jpeg: Uint8List(1),
          key: 'u',
        ),
        failsWith(ErrorCode.notAllowed),
      );
    });

    test(
      'delivered cannot be set as a status',
      () => expectLater(
        repo.updateStatus(
          shipmentId: arriving,
          status: ShipmentStatus.delivered,
          city: '',
          note: '',
          key: 'x',
        ),
        failsWith(ErrorCode.notAllowed),
      ),
    );

    test(
      "another driver's shipment is not visible",
      () => expectLater(
        repo.getShipment(someoneElses),
        failsWith(ErrorCode.notFound),
      ),
    );
  });
}
