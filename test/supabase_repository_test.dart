import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:fleet1_driver/core/errors/error_report.dart';
import 'package:fleet1_driver/core/errors/reports.dart';
import 'package:fleet1_driver/core/data/partner_exception.dart';
import 'package:fleet1_driver/core/data/partner_repository.dart';
import 'package:fleet1_driver/core/data/supabase_partner_repository.dart';
import 'package:fleet1_driver/core/models/fleet.dart';
import 'package:fleet1_driver/core/models/many.dart';
import 'package:fleet1_driver/core/models/shipment.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Checks the requests against section 5 of the contract. Nothing leaves the
/// computer: the web client is a stand-in.
void main() {
  final requests = <http.Request>[];
  late FutureOr<http.Response> Function(http.Request) answer;

  http.Response json(Object? body, [int status = 200]) => http.Response(
    jsonEncode(body),
    status,
    headers: {'content-type': 'application/json'},
  );

  const row = {
    'id': 's1',
    'shipment_code': 'SHP-1',
    'status': 'assigned',
    'quantity': 3,
    'created_at': '2026-01-02T03:04:05.123456+00:00',
  };

  SupabasePartnerRepository build({Duration? timeout}) {
    final client = SupabaseClient(
      'http://localhost',
      'test-key',
      httpClient: MockClient((r) async {
        requests.add(r);
        final reply = await answer(r);
        return http.Response.bytes(
          reply.bodyBytes,
          reply.statusCode,
          headers: reply.headers,
          request: r,
        );
      }),
    );
    addTearDown(client.dispose);
    return SupabasePartnerRepository(
      client,
      timeout: timeout ?? const Duration(seconds: 15),
    );
  }

  setUp(() {
    requests.clear();
    answer = (_) => json(row);
  });

  void expectRpc(String name, Map<String, dynamic> body) {
    expect(requests.single.url.path, '/rest/v1/rpc/$name');
    expect(jsonDecode(requests.single.body), body);
  }

  test('one truck for many: what waits, the load, the assignment', () async {
    answer = (_) => json({
      'count': 500,
      'weight': 2950.5,
      'pickups': [
        {
          'city': 'Surat',
          'count': 500,
          'weight': 2950.5,
          'cities': [
            {'city': 'Jaipur', 'count': 200, 'weight': 1180},
          ],
        },
      ],
    });
    final repo = build();
    final work = await repo.truckWork();
    expect((work.count, work.pickups.single.to.single.count), (500, 200));
    expect(requests.single.url.path, endsWith('/list_truck_work'));

    requests.clear();
    answer = (_) => json({
      'available': 200,
      'count': 150,
      'weight': 900,
      'ahead_count': 2,
      'ahead_weight': 8200,
      'capacity_kg': 9000,
      'needs_rc': false,
      'most': 130,
    });
    const filter = WorkFilter(pickupCity: 'Surat', receiverCity: 'Jaipur');
    final load = await repo.previewLoad(filter, count: 150, truckId: 't1');
    expect((load.isTooHeavy, load.most), (true, 130));
    expectRpc('preview_truck_load', {
      'p_filter': {'pickup_city': 'Surat', 'receiver_city': 'Jaipur'},
      'p_count': 150,
      'p_truck_id': 't1',
    });

    requests.clear();
    answer = (_) =>
        json({'done': 130, 'weight': 780, 'truck_number': 'XX 1', 'left': 370});
    final done = await repo.assignTruckToMany(
      const WorkFilter(),
      count: 130,
      truckId: 't1',
      driverId: 'd1',
      key: 'k',
    );
    expect((done.done, done.left, done.truckNumber), (130, 370, 'XX 1'));
    expectRpc('assign_truck_to_many', {
      'p_filter': <String, dynamic>{},
      'p_count': 130,
      'p_truck_id': 't1',
      'p_driver_id': 'd1',
      'p_key': 'k',
    });
  });

  test('a pickup of many: read, and one step for all', () async {
    answer = (_) => json([
      {
        'id': 's1',
        'truck_number': 'XX 1',
        'pickup_contact_name': 'Sample Industries',
        'pickup_contact_phone': '0000000002',
        'pickup_address': 'Plot 12',
        'pickup_city': 'Surat',
        'pickup_pincode': null,
        'weight': 1200,
        'waiting': 0,
        'ready': 0,
        'loaded': 200,
        // The server adds up nothing: null.
        'packages': null,
        'scanned': null,
        'started': true,
        'reached': true,
      },
    ]);
    final repo = build();
    final round = (await repo.pickupRounds()).single;
    expect((round.shipments, round.packages, round.isFollowed), (200, 0, true));
    expect(requests.single.url.path, endsWith('/list_pickup_rounds'));

    requests.clear();
    answer = (_) => json({'done': 200});
    expect(
      await repo.updatePickupRound(
        roundId: 's1',
        step: RoundStep.onTheWay,
        key: 'k',
      ),
      200,
    );
    expectRpc('update_pickup_round', {
      'p_shipment_id': 's1',
      'p_step': 'on_the_way',
      'p_key': 'k',
    });
  });

  test('the trip to the pickup is told to the server', () async {
    answer = (_) =>
        json({...row, 'pickup_started_at': '2026-01-02T03:04:05+00:00'});
    final s = await build().updatePickupTrip(
      shipmentId: 's1',
      reached: false,
      key: 'k',
    );
    expect(
      [s.isGoingToPickup, s.isFollowed, s.isAtPickup],
      [true, true, false],
    );
    expectRpc('update_pickup_trip', {
      'p_shipment_id': 's1',
      'p_step': 'start',
      'p_key': 'k',
    });
  });

  test(
    'the last stretch and a failed attempt are told to the server',
    () async {
      answer = (_) =>
          json({...row, 'out_for_delivery_at': '2026-01-02T03:04:05+00:00'});
      final s = await build().startFinalStretch(shipmentId: 's1', key: 'k');
      expect(s.outForDeliveryAt, isNotNull);
      expectRpc('start_final_stretch', {'p_shipment_id': 's1', 'p_key': 'k'});
      requests.clear();
      await build().reportFailedDelivery(
        shipmentId: 's1',
        reason: FailedDelivery.noAnswer,
        note: '',
        key: 'k2',
      );
      expectRpc('report_failed_delivery', {
        'p_shipment_id': 's1',
        'p_reason': 'no_answer',
        'p_note': null,
        'p_key': 'k2',
      });
    },
  );

  test('list_shipments asks for one page after the cursor', () async {
    answer = (_) => json([row]);
    final page = await build().listShipments(
      group: ShipmentGroup.active,
      after: Cursor(DateTime.utc(2026, 1, 2), 's0'),
    );
    expect(page.single.code, 'SHP-1');
    expectRpc('list_shipments', {
      'p_group': 'active',
      'p_search': null,
      'p_before': '2026-01-02T00:00:00.000Z',
      'p_before_id': 's0',
      'p_limit': 20,
    });
  });

  test('start and stop location sharing', () async {
    answer = (_) => json({'token': 'abc'});
    expect(await build().startLocationSharing('s1'), 'abc');
    expectRpc('start_location_sharing', {'p_shipment_id': 's1'});
    requests.clear();
    answer = (_) => json(null);
    await build().stopLocationSharing();
    expect(requests.single.url.path, endsWith('/rpc/stop_location_sharing'));
  });

  test('assign_truck', () async {
    await build().assignTruck(
      shipmentId: 's1',
      truckId: 't1',
      driverId: 'd1',
      key: 'k',
    );
    expectRpc('assign_truck', {
      'p_shipment_id': 's1',
      'p_truck_id': 't1',
      'p_driver_id': 'd1',
      'p_key': 'k',
    });
  });

  test('change_load and report_failed_pickup', () async {
    await build().changeLoad(
      shipmentId: 's1',
      truckId: 't2',
      driverId: 'd2',
      key: 'k',
    );
    expectRpc('change_load', {
      'p_shipment_id': 's1',
      'p_truck_id': 't2',
      'p_driver_id': 'd2',
      'p_key': 'k',
    });
    requests.clear();
    await build().reportFailedPickup(
      shipmentId: 's1',
      reason: FailedPickup.notReady,
      note: 'Come at 5',
      key: 'k2',
    );
    expectRpc('report_failed_pickup', {
      'p_shipment_id': 's1',
      'p_reason': 'not_ready',
      'p_note': 'Come at 5',
      'p_key': 'k2',
    });
  });

  test('update_shipment_status', () async {
    await build().updateStatus(
      shipmentId: 's1',
      status: ShipmentStatus.toReceiver,
      city: 'Delhi',
      note: '',
      key: 'k',
    );
    expectRpc('update_shipment_status', {
      'p_shipment_id': 's1',
      'p_status': 'in_transit_to_receiver',
      'p_note': null,
      'p_city': 'Delhi',
      'p_key': 'k',
    });
  });

  test('scan_package', () async {
    answer = (_) => json({
      'package_code': 'SHP-1-001',
      'number': 1,
      'scanned': 1,
      'total': 3,
      'already_scanned': false,
    });
    final result = await build().scanPackage(
      qr: 'FLEET1|SHP-1-001|3|T',
      stage: ScanStage.pickup,
      key: 'k',
    );
    expect((result.scanned, result.total), (1, 3));
    expectRpc('scan_package', {
      'p_qr': 'FLEET1|SHP-1-001|3|T',
      'p_stage': 'pickup',
      'p_key': 'k',
    });
  });

  test('request_delivery_otp returns only when it expires', () async {
    answer = (_) => json({'expires_at': '2026-01-01T10:00:00Z'});
    expect(
      await build().requestDeliveryOtp(shipmentId: 's1', key: 'k'),
      DateTime.utc(2026, 1, 1, 10),
    );
    expectRpc('request_delivery_otp', {'p_shipment_id': 's1', 'p_key': 'k'});
  });

  test('complete_delivery', () async {
    await build().completeDelivery(
      shipmentId: 's1',
      otp: '111111',
      receivedBy: 'R',
      remarks: '',
      photoPath: 'p.jpg',
      key: 'k',
    );
    expectRpc('complete_delivery', {
      'p_shipment_id': 's1',
      'p_otp': '111111',
      'p_received_by': 'R',
      'p_remarks': null,
      'p_photo_path': 'p.jpg',
      'p_key': 'k',
    });
  });

  test('a repeated photo upload counts as uploaded', () async {
    answer = (_) => json({
      'statusCode': '409',
      'error': 'Duplicate',
      'message': 'The resource already exists',
    }, 400);
    expect(
      await build().uploadDeliveryPhoto(
        shipmentId: 's1',
        jpeg: Uint8List(1),
        key: 'k',
      ),
      's1/k.jpg',
    );
  });

  test('packages arrive without label texts', () async {
    answer = (_) => json([
      {
        'id': 'p1',
        'number': 1,
        'total': 3,
        'package_code': 'SHP-1-001',
        'qr_data': null,
        'picked_up_at': '2026-01-02T03:04:05+00:00',
        'delivered_at': null,
      },
    ]);
    final package = (await build().listPackages('s1')).single;
    expect(package.code, 'SHP-1-001');
    expect(package.isScanned(ScanStage.pickup), isTrue);
  });

  test('a shipment handed to this transporter needs a truck', () async {
    answer = (_) => json({
      ...row,
      'status': 'handed_to_transporter',
      'truck_id': null,
      'driver_id': null,
      'package_counts': {'total': 3, 'picked_up': 3, 'delivered': 0},
      'history': [],
      'proof': null,
    });
    final s = await build().getShipment('s1');
    expect(s.needsTruck, isTrue);
    expect(s.pickedUpCount, 3);
  });

  test('list_fleet_page', () async {
    answer = (_) => json({
      'rows': [
        {
          'id': 't1',
          'truck_number': 'XX 1',
          'truck_type': 'open_22ft',
          'capacity_kg': 12000,
          'gps_device_id': null,
          'is_active': true,
          'active_trips': 2,
        },
      ],
      'counts': {'all': 9, 'free': 4, 'busy': 3, 'unused': 2},
    });
    final page = await build().listTrucks(use: FleetUse.busy, search: 'xx');
    expect(page.rows.single.activeTrips, 2);
    expect(
      [for (final use in FleetUse.values) page.counts![use]],
      [9, 4, 3, 2],
    );
    expect(requests.single.url.path, '/rest/v1/rpc/list_fleet_page');
    expect(jsonDecode(requests.single.body), {
      'p_what': 'trucks',
      'p_use': 'busy',
      'p_search': 'xx',
      'p_active': false,
      'p_after': null,
      'p_limit': 20,
    });
    answer = (_) => json({
      'rows': [
        {'id': 'd1', 'full_name': 'D', 'phone': null, 'active_trips': 0},
      ],
      'counts': null,
    });
    final next = await build().listDrivers(after: 'd0');
    expect((next.rows.single.name, next.counts), ('D', null));
    expect(jsonDecode(requests.last.body), containsPair('p_after', 'd0'));
  });

  test('save_truck and set_truck_active', () async {
    answer = (_) => json({'id': 't1', 'truck_number': 'XX 1'});
    await build().saveTruck(
      id: null,
      number: 'XX 1',
      type: 'open_22ft',
      axles: 2,
      grossKg: 18500,
      unladenKg: 6500,
      key: 'k',
    );
    // gps_device_id may only be set by FLEET1 staff, so it is never sent.
    expectRpc('save_truck', {
      'p_id': null,
      'p_truck': {
        'truck_number': 'XX 1',
        'truck_type': 'open_22ft',
        'axle_count': 2,
        'gross_weight_kg': 18500,
        'unladen_weight_kg': 6500,
      },
      'p_key': 'k',
    });
    requests.clear();
    answer = (_) =>
        json({'id': 't1', 'truck_type': 'other', 'type_other': 'Milk van'});
    final other = await build().saveTruck(
      id: 't1',
      number: 'XX 1',
      type: 'other',
      typeOther: 'Milk van',
      axles: 2,
      grossKg: 18500,
      unladenKg: 6500,
      key: 'k',
    );
    expect(other.typeLabel, 'Milk van');
    expect(
      (jsonDecode(requests.single.body) as Map)['p_truck'],
      containsPair('type_other', 'Milk van'),
    );
    requests.clear();
    await build().setTruckActive(truckId: 't1', active: false, key: 'k');
    expectRpc('set_truck_active', {
      'p_id': 't1',
      'p_active': false,
      'p_key': 'k',
    });
  });

  test('invite_member always invites a driver', () async {
    answer = (_) => json({'user_id': 'u1', 'role': 'driver'});
    Future<void> invite() =>
        build().inviteDriver(email: 'd@example.test', fullName: 'D', key: 'k');
    await invite();
    expect(requests.single.url.path, '/functions/v1/invite_member');
    expect(jsonDecode(requests.single.body), {
      'email': 'd@example.test',
      'full_name': 'D',
      'role': 'driver',
      'key': 'k',
    });
    answer = (_) => json({
      'code': 'P0001',
      'message': 'INVALID_INPUT',
      'details': 'This person is already in your team.',
    }, 400);
    await expectLater(
      invite(),
      throwsA(
        isA<PartnerException>()
            .having((e) => e.code, 'code', ErrorCode.invalidInput)
            .having((e) => e.message, 'message', contains('already in')),
      ),
    );
    answer = (_) => json({'message': 'FAILED', 'details': 'x'}, 503);
    await expectLater(
      invite(),
      throwsA(
        isA<PartnerException>().having((e) => e.canRetry, 'canRetry', isTrue),
      ),
    );
  });

  test("a driver's login number", () async {
    answer = (_) => json([
      {
        'user_id': 'd1',
        'email': '',
        'login_phone': '+919876543210',
        'login_phone_rests': true,
      },
    ]);
    final login = await build().driverLogin('d1');
    expect(
      (login.phone, login.phoneRests, login.email),
      ('9876543210', true, ''),
    );
    expect(requests.single.url.path, '/rest/v1/rpc/list_members');
    requests.clear();
    answer = (_) => json({'user_id': 'd1'});
    final repo = build();
    await repo.setDriverPhone(driverId: 'd1', phone: '9876500000', key: 'k');
    expectRpc('set_member_phone', {
      'p_user_id': 'd1',
      'p_phone': '9876500000',
      'p_key': 'k',
    });
    await repo.inviteDriver(
      email: '',
      phone: '9876543210',
      fullName: 'D',
      key: 'k',
    );
    expect(jsonDecode(requests.last.body), containsPair('phone', '9876543210'));
  });

  test('reads the contract error codes', () async {
    answer = (_) => json({
      'message': 'WRONG_CODE',
      'details': 'Two attempts left',
      'code': 'P0001',
    }, 400);
    await expectLater(
      build().getShipment('s1'),
      throwsA(
        isA<PartnerException>()
            .having((e) => e.code, 'code', ErrorCode.wrongCode)
            .having((e) => e.message, 'message', 'Two attempts left'),
      ),
    );
  });

  test('a busy server is asked again, with the same key', () async {
    final repo = build();
    http.Response busy() =>
        json({'code': 'PGRST003', 'message': 'Timed out acquiring'}, 504);
    Future<void> assign() => repo.assignTruck(
      shipmentId: 's1',
      truckId: 't1',
      driverId: 'd1',
      key: 'key-1',
    );
    Future<int> tries(Future<void> Function() call) async {
      requests.clear();
      await expectLater(call(), throwsA(isA<PartnerException>()));
      return requests.length;
    }

    var calls = 0;
    answer = (_) => ++calls < 3 ? busy() : json(row);
    await assign();
    expect(requests.map((r) => (jsonDecode(r.body) as Map)['p_key']), [
      'key-1',
      'key-1',
      'key-1',
    ]);

    // It gives up in the end.
    answer = (_) => busy();
    expect(await tries(assign), 3);
    // No key, or a scan, which waits in the scan queue.
    expect(await tries(repo.stopLocationSharing), 1);
    expect(
      await tries(
        () => repo.scanPackage(qr: 'q', stage: ScanStage.pickup, key: 'k'),
      ),
      1,
    );
    // A refusal is final.
    answer = (_) => json({'code': 'P0001', 'message': 'NOT_ALLOWED'}, 400);
    expect(await tries(assign), 1);
  });

  test('gives up after the time limit and allows a retry', () async {
    final never = Completer<http.Response>();
    answer = (_) => never.future;
    await expectLater(
      build(timeout: const Duration(milliseconds: 20)).dashboardSummary(),
      throwsA(
        isA<PartnerException>().having((e) => e.canRetry, 'canRetry', isTrue),
      ),
    );
  });

  test('a dropped connection can be retried', () async {
    answer = (_) => throw http.ClientException('Connection closed');
    await expectLater(
      build().assignTruck(
        shipmentId: 's',
        truckId: 't',
        driverId: 'd',
        key: 'k',
      ),
      throwsA(
        isA<PartnerException>().having((e) => e.code, 'c', ErrorCode.network),
      ),
    );
  });

  test('FLEET1 hears once what failed, and refusals are counted', () async {
    final heard = errorReporter = ErrorReporter(
      app: 'test',
      url: '',
      key: '',
      version: '',
      refusal: refusalOf,
    );
    addTearDown(() => errorReporter = null);
    final repo = build(timeout: const Duration(milliseconds: 50));
    const id = '0b9f2c3a-1111-4222-8333-444455556666';
    answer = (_) => json({'code': 'PGRST003', 'message': 'no room'}, 504);
    await expectLater(repo.getShipment(id), throwsA(anything));
    expect(requests, hasLength(3));
    expect(
      heard.waiting.single,
      allOf(
        containsPair('what', 'get_shipment'),
        containsPair('code', 'PGRST003'),
        containsPair('booking', id),
        containsPair('times', 1),
        containsPair('expected', false),
      ),
    );
    answer = (_) =>
        json({'code': 'P0001', 'message': 'NOT_ALLOWED', 'details': 'x'}, 400);
    await expectLater(repo.dashboardSummary(), throwsA(anything));
    expect(heard.waiting.last, containsPair('code', 'NOT_ALLOWED'));
    expect(heard.waiting.last, containsPair('expected', true));
    answer = (_) => Completer<http.Response>().future;
    await expectLater(repo.dashboardSummary(), throwsA(anything));
    expect(heard.waiting.last, containsPair('code', 'TIMEOUT'));
    expect(heard.waiting, hasLength(3));

    // An answer the app cannot read.
    answer = (_) => json({'id': 5});
    try {
      await repo.getShipment(id);
      fail('This is no shipment');
    } on TypeError catch (e) {
      expect(messageOf(e), ErrorReporter.plain);
      expect(heard.waiting.last, containsPair('kind', 'crash'));
    }
  });

  test('the server\'s own words about a login are not shown', () async {
    final repo = build();
    answer = (_) => json({'error_code': 'odd', 'msg': 'pq: relation x'}, 422);
    await expectLater(
      repo.signIn('a@b.test', 'x'),
      throwsA(
        isA<PartnerException>().having(
          (e) => e.message,
          'message',
          'Signing in did not work. Please try again.',
        ),
      ),
    );
  });
}
