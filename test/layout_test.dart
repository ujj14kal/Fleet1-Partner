import 'package:fleet1_driver/core/data/partner_repository.dart';
import 'package:fleet1_driver/core/data/sample_partner_repository.dart';
import 'package:fleet1_driver/core/models/account.dart';
import 'package:fleet1_driver/core/models/fleet.dart';
import 'package:fleet1_driver/core/models/shipment.dart';
import 'package:fleet1_driver/core/state/app_scope.dart';
import 'package:fleet1_driver/features/driver/scan_screen.dart';
import 'package:fleet1_driver/main.dart';
import 'package:fleet1_driver/core/theme/app_theme.dart';
import 'package:fleet1_driver/features/transporter/truck_screen.dart';
import 'package:fleet1_driver/features/transporter/truck_type_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers.dart';

const longName = 'Venkatanarasimharajuvaripeta Engineering Private Limited';
const longPlace = Place(
  name: longName,
  phone: '9000000001',
  address: 'Plot 1, $longName, Phase 2',
  city: 'Thiruvananthapuram Industrial Area',
  state: 'Kerala',
  pincode: '695001',
  details: 'Enter from gate 2. $longName.',
);

/// The sample data with very long names everywhere.
class LongNames extends SamplePartnerRepository {
  LongNames() : super(delay: Duration.zero);

  static Shipment _long(Shipment s) => Shipment(
    id: s.id,
    code: s.code,
    goods: 'Machined steel components in wooden crates with foam',
    packaging: 'Wooden Crate',
    status: s.status,
    packages: s.packages,
    weightKg: s.weightKg,
    pickup: longPlace,
    receiver: longPlace,
    pickupDate: s.pickupDate,
    createdAt: s.createdAt,
    truckId: s.truckId,
    truckNumber: s.truckNumber,
    driverId: s.driverId,
    driverName: s.driverName == null ? null : longName,
    driverPhone: s.driverPhone,
    history: s.history,
    pickedUpCount: s.pickedUpCount,
    deliveredCount: s.deliveredCount,
    proof: s.proof,
  );

  @override
  Future<List<Shipment>> listShipments({
    required ShipmentGroup group,
    String search = '',
    Cursor? after,
  }) async => [
    for (final s in await super.listShipments(
      group: group,
      search: search,
      after: after,
    ))
      _long(s),
  ];

  @override
  Future<Shipment> getShipment(String id) async =>
      _long(await super.getShipment(id));

  @override
  Future<({List<Truck> trucks, List<Driver> drivers})> fleet() async {
    final f = await super.fleet();
    return (
      trucks: [
        ...f.trucks,
        const Truck(
          id: 'long',
          number: 'XX 00 AAA 0000 TEMPORARY REGISTRATION',
          type: 'container_32ft',
          activeTrips: 12,
        ),
      ],
      drivers: [
        const Driver(id: 'long', name: longName, phone: '9000000001'),
        ...f.drivers,
      ],
    );
  }
}

/// Opens every screen on small, normal and large phones, with normal and large
/// letters. Flutter reports anything that does not fit.
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ScanScreen.cameraEnabled = false;
  });

  const manager = PartnerRole.manager, driver = PartnerRole.driver;
  final screens = <(PartnerRole?, String)>[
    (null, '/login'),
    (null, '/login/password'),
    (manager, '/t/home'),
    (manager, '/t/assignments'),
    (manager, '/t/drivers'),
    (manager, '/t/fleet'),
    (manager, '/t/profile'),
    (manager, '/t/support'),
    (manager, '/t/support/new'),
    (manager, '/t/shipment/$needsTruck'),
    (manager, '/t/shipment/$atHub'),
    (manager, '/t/shipment/$needsTruck/assign'),
    (driver, '/d/jobs'),
    (driver, '/d/profile'),
    (driver, '/d/support'),
    (driver, '/d/shipment/$largePickup'),
    (driver, '/d/shipment/$largePickup/scan/pickup'),
    (driver, '/d/shipment/$arriving/deliver'),
  ];

  for (final (width, height, letters) in [
    (320.0, 568.0, 1.0),
    (360.0, 740.0, 1.0),
    (360.0, 740.0, 1.6),
    (320.0, 568.0, 2.0),
    (412.0, 915.0, 1.3),
    (800.0, 1280.0, 1.0),
  ]) {
    for (final (role, path) in screens) {
      testWidgets('$path fits ${width.round()} wide, letters x$letters', (
        tester,
      ) async {
        tester.view.physicalSize = Size(width, height);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = letters;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearAllTestValues);

        final problems = <String>{};
        final old = FlutterError.onError;
        FlutterError.onError = (d) => problems.add(
          '${d.exceptionAsString().split('\n').first} '
          '${RegExp(r'(\w+\.dart:\d+)').firstMatch(d.toString())?.group(1)}',
        );
        final services = AppServices(LongNames());
        if (role != null) {
          await services.repository.signIn(
            role == manager ? managerEmail : driverEmail,
            'sample',
          );
        }
        await tester.pumpWidget(PartnerApp(services: services));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 1200));
        GoRouter.of(tester.element(find.byType(Navigator).first)).go(path);
        await tester.pumpAndSettle();

        final page = find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        );
        expect(page, findsWidgets);
        if (tester.getSize(page.first).height < height * 0.3) {
          problems.add('The page is only ${tester.getSize(page.first)}');
        }
        // Down the whole page, so that every part is drawn.
        for (var i = 0; i < 12; i++) {
          await tester.drag(
            page.first,
            Offset(0, -height * 0.5),
            warnIfMissed: false,
          );
          await tester.pumpAndSettle();
        }
        FlutterError.onError = old;
        expect(problems, isEmpty, reason: problems.join('\n'));
      });
    }

    for (final (name, screen) in <(String, Widget)>[
      (
        'the truck types',
        const TruckTypeScreen(now: (type: 'other_trailer', other: longName)),
      ),
      (
        'a truck',
        const TruckScreen(
          truck: Truck(
            id: 'x',
            number: 'XX 00 AA 0001',
            type: 'container_trailer_40ft',
            axles: 6,
            grossKg: 55000,
            unladenKg: 15000,
          ),
        ),
      ),
    ]) {
      testWidgets('$name fit ${width.round()} wide, letters x$letters', (
        tester,
      ) async {
        tester.view.physicalSize = Size(width, height);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = letters;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearAllTestValues);
        await tester.pumpWidget(
          AppScope(
            services: AppServices(LongNames()),
            child: MaterialApp(theme: AppTheme.lightTheme, home: screen),
          ),
        );
        await tester.pumpAndSettle();
        // To the end of the list, past every row.
        for (var i = 0; i < 90 && find.text('Other').evaluate().isEmpty; i++) {
          if (screen is TruckScreen && i == 8) break;
          await tester.drag(
            find.byType(ListView),
            Offset(0, -height * .5),
            warnIfMissed: false,
          );
          await tester.pumpAndSettle();
        }
        if (screen is TruckTypeScreen) {
          await tester.ensureVisible(find.text('Other'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Other'));
          await tester.pumpAndSettle();
          expect(find.text('Use this type'), findsOneWidget);
        }
      });
    }
  }
}
