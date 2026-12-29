import 'package:fleet1_driver/core/data/partner_exception.dart';
import 'package:fleet1_driver/core/data/sample_partner_repository.dart';
import 'package:fleet1_driver/core/models/account.dart';
import 'package:fleet1_driver/core/models/many.dart';
import 'package:fleet1_driver/core/router/app_router.dart';
import 'package:fleet1_driver/core/state/app_scope.dart';
import 'package:fleet1_driver/core/state/round_session.dart';
import 'package:fleet1_driver/core/state/scan_queue.dart';
import 'package:fleet1_driver/core/state/scan_session.dart';
import 'package:fleet1_driver/design/design.dart';
import 'package:fleet1_driver/features/driver/scan_screen.dart';
import 'package:fleet1_driver/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers.dart';

const surat = WorkFilter(pickupCity: 'Surat');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late SamplePartnerRepository repo;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ScanScreen.cameraEnabled = false;
    repo = instantRepository(many: true);
  });

  test('news about many shipments opens the page of that role', () {
    const manager = PartnerRole.manager, driver = PartnerRole.driver;
    expect(newsPage(manager, '/assign'), '/t/assign');
    expect(newsPage(driver, '/pickup'), '/d/pickup');
    expect(newsPage(driver, '/assign'), isNull);
    expect(newsPage(manager, '/pickup'), isNull);
    expect(newsPage(manager, '/assign/x'), isNull);
    expect(newsPage(driver, '/shipment/1'), '/d/shipment/1');
  });

  group('one truck for many', () {
    setUp(() => repo.signIn(managerEmail, ''));

    test('all or nothing, once for one key, within the legal weight', () async {
      final work = await repo.truckWork();
      expect(work.pickups.first.city, 'Surat');
      expect(work.pickups.first.count, 300);

      // 750 kg may go on this truck, 300 shipments weigh more.
      const small = 'sample-truck-002';
      final load = await repo.previewLoad(surat, count: 300, truckId: small);
      expect(load.isTooHeavy, isTrue);
      Future<ManyAssigned> send(int count, String key) =>
          repo.assignTruckToMany(
            surat,
            count: count,
            truckId: small,
            driverId: 'sample-driver-009',
            key: key,
          );
      await expectLater(
        send(300, 'a'),
        throwsA(
          isA<PartnerException>().having(
            (e) => e.code,
            'code',
            ErrorCode.overWeight,
          ),
        ),
      );
      expect((await repo.truckWork()).pickups.first.count, 300);

      final done = await send(load.most!, 'b');
      expect(done.done, load.most);
      expect((await send(load.most!, 'b')).done, load.most);
      expect((await repo.truckWork()).pickups.first.count, 300 - done.done);
      // The truck is full now.
      final next = await repo.previewLoad(surat, count: 1, truckId: small);
      expect((next.aheadCount, next.most), (load.most, 0));
    });
  });

  group('a pickup of 200 shipments', () {
    late ScanQueue queue;
    setUp(() async {
      final driver = await repo.signIn(driverEmail, '');
      queue = ScanQueue(repo);
      await queue.open(driver.userId);
      addTearDown(queue.dispose);
    });

    Future<PickupRound> round() async =>
        (await repo.pickupRounds()).firstWhere((r) => r.city == 'Surat');
    Future<RoundSession> open() async {
      final r = await round();
      final session = RoundSession(repository: repo, queue: queue, round: r);
      addTearDown(session.dispose);
      return session;
    }

    test('one step tells it for all of them', () async {
      final r = await round();
      expect((r.waiting, r.packages, r.started), (200, 210, false));
      expect(
        await repo.updatePickupRound(
          roundId: r.id,
          step: RoundStep.start,
          key: 'k',
        ),
        200,
      );
      expect((await round()).started, isTrue);
      await expectLater(
        repo.updatePickupRound(
          roundId: r.id,
          step: RoundStep.pickedUp,
          key: 'l',
        ),
        throwsA(isA<PartnerException>()),
      );
    });

    test('any label counts, the same one only once', () async {
      final session = await open();
      final labels = repo.labelsOfRound(session.round.id);
      expect((await session.scan(labels[150])).ok, isTrue);
      expect((await session.scan(labels[3])).ok, isTrue);
      await pumpEventQueue();
      expect((session.counted, session.waiting), (2, 0));
      final again = await session.scan(labels[3]);
      expect(again.outcome, ScanOutcome.duplicate);
      expect(session.counted, 2);
      expect((await session.scan('hello')).outcome, ScanOutcome.notALabel);
      // On another phone, or before the page was opened.
      final later = await open();
      await later.scan(labels[3]);
      await pumpEventQueue();
      expect(later.last!.outcome, ScanOutcome.duplicate);
      expect(later.counted, 2);
    });

    test('a damaged label is typed with its whole code', () async {
      final session = await open();
      final code = repo.labelsOfRound(session.round.id).first.split('|')[1];
      final wrong = await session.scanTyped('7', 'ABCD-EFGH');
      expect(wrong.outcome, ScanOutcome.notALabel);
      final typed = await session.scanTyped(code, printedCode(repo, code));
      await pumpEventQueue();
      expect((typed.ok, session.confirmed), (true, 1));
      // Not one of this driver's labels: the server says so.
      await session.scanTyped('SHP-999999-001', 'ABCD-EFGH');
      await pumpEventQueue();
      expect(session.refused.single.packageCode, 'SHP-999999-001');
    });

    test('210 scans without network are kept and sent later', () async {
      final session = await open();
      repo.offline = true;
      final watch = Stopwatch()..start();
      for (final label in repo.labelsOfRound(session.round.id)) {
        await session.scan(label);
      }
      final scanned = watch.elapsedMilliseconds;
      expect((session.counted, session.waiting), (210, 210));
      expect(session.isComplete, isFalse);

      // The app is closed and opened again.
      final reopened = ScanQueue(repo);
      addTearDown(reopened.dispose);
      await reopened.open('sample-driver-001');
      expect(reopened.waitingCount, 210);

      repo.offline = false;
      final calls = repo.calls;
      watch.reset();
      await queue.flush();
      await pumpEventQueue();
      // Printed for the report: the phone's own work, without any network.
      debugPrint(
        '210 labels: $scanned ms to scan, ${watch.elapsedMilliseconds} ms to send',
      );
      expect((session.waiting, session.isComplete), (0, true));
      // One call for each label and one to read the count again.
      expect(repo.calls - calls, 211);
      final r = await round();
      expect((r.ready, r.scanned), (200, 210));
      expect(
        await repo.updatePickupRound(
          roundId: r.id,
          step: RoundStep.pickedUp,
          key: 'p',
        ),
        200,
      );
      expect((await round()).loaded, 200);
    });
  });

  group('on the phone', () {
    late AppServices services;

    Future<void> open(WidgetTester t, String email, String page) async {
      t.view.physicalSize = const Size(1170, 2532);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      services = AppServices(repo);
      await services.session.signIn(email, '');
      await t.pumpWidget(PartnerApp(services: services));
      await t.pump(const Duration(milliseconds: 1300));
      await t.pumpAndSettle();
      GoRouter.of(t.element(find.byType(Navigator).first)).go(page);
      await t.pumpAndSettle();
    }

    Finder button(String label) =>
        find.byWidgetPredicate((w) => w is F1Button && w.label == label);
    Future<void> tap(WidgetTester t, Finder target) async {
      await t.ensureVisible(target);
      await t.pumpAndSettle();
      await t.tap(target);
      await t.pumpAndSettle();
    }

    testWidgets('the manager gives a truck as many as it may carry', (t) async {
      await open(t, managerEmail, '/t/home');
      await tap(t, find.text('One truck for many'));
      await tap(t, find.text('Surat'));
      expect(find.text('300 chosen'), findsOneWidget);
      await tap(t, button('Choose a truck'));
      await tap(t, find.text('XX 00 AA 0002'));
      await tap(t, find.text('Sample Driver 3'));
      expect(find.textContaining('can legally carry 750 kg'), findsOneWidget);
      expect(button('Take fewer or another truck'), findsOneWidget);
      final fits = (await repo.previewLoad(
        surat,
        count: 300,
        truckId: 'sample-truck-002',
      )).most!;
      await tap(t, find.text('Take $fits'));
      await tap(t, button('Assign $fits shipments'));
      expect(find.text('Assign $fits shipments?'), findsOneWidget);
      await tap(t, button('Assign'));
      expect(
        find.textContaining('$fits shipments on truck XX 00 AA 0002.'),
        findsOneWidget,
      );
      expect((await repo.truckWork()).pickups.first.count, 300 - fits);
    });

    testWidgets('the driver scans and picks up 200 shipments together', (
      t,
    ) async {
      await open(t, driverEmail, '/d/jobs');
      await tap(t, find.text('Pickup in Surat'));
      final card = find.ancestor(
        of: find.text('Pickup in Surat'),
        matching: find.byWidgetPredicate(
          (w) => w.runtimeType.toString() == 'AppCard',
        ),
      );
      Finder on(Finder what) => find.descendant(of: card, matching: what);
      await t.scrollUntilVisible(find.text('Pickup in Surat'), 300);
      final id = (await repo.pickupRounds())
          .firstWhere((r) => r.city == 'Surat')
          .id;
      await repo.updatePickupRound(
        roundId: id,
        step: RoundStep.start,
        key: 'k',
      );
      services.resumed.value++;
      await t.pumpAndSettle();
      await tap(t, on(button('I have reached the pickup')));
      await tap(t, on(button('Scan packages')));
      expect(find.text('0 of 210'), findsOneWidget);
      await tap(t, find.text('Scan all'));
      await t.pumpAndSettle();
      expect(find.text('210 of 210'), findsOneWidget);
      await tap(t, button('Continue'));
      await tap(t, on(button('Confirm pickup of 200')));
      await tap(t, button('Yes'));
      await tap(t, on(button('Start the trip with 200')));
      await tap(t, button('Yes'));
      expect(find.text('Pickup in Surat'), findsNothing);
    });

    testWidgets('large letters fit on a narrow phone', (t) async {
      t.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await open(t, managerEmail, '/t/assign');
      t.view.physicalSize = const Size(960, 1920);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });
  });
}
