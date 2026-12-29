import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:fleet1_driver/core/data/partner_exception.dart';
import 'package:fleet1_driver/core/data/partner_repository.dart';
import 'package:fleet1_driver/core/data/supabase_partner_repository.dart';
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

  test('list_fleet', () async {
    answer = (_) => json({
      'trucks': [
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
      'drivers': [
        {'id': 'd1', 'full_name': 'D', 'phone': null, 'active_trips': 0},
      ],
    });
    final fleet = await build().fleet();
    expect(fleet.trucks.single.activeTrips, 2);
    expect(fleet.drivers.single.name, 'D');
    expect(requests.single.url.path, '/rest/v1/rpc/list_fleet');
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
}
