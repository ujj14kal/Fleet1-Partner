import 'package:fleet1_driver/core/data/sample_partner_repository.dart';
import 'package:fleet1_driver/core/models/package.dart';
import 'package:fleet1_driver/core/models/shipment.dart';
import 'package:fleet1_driver/core/state/scan_queue.dart';
import 'package:fleet1_driver/core/state/scan_session.dart';
import 'package:fleet1_driver/core/state/shipment_cache.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const driver = 'sample-driver-001';
  late SamplePartnerRepository repo;
  late ScanQueue queue;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    repo = instantRepository();
    await repo.signIn(driverEmail, '');
    queue = ScanQueue(repo);
    await queue.open(driver);
  });
  tearDown(() => queue.dispose());

  Future<ScanSession> open(String id, {bool load = true}) async {
    final session = ScanSession(
      repository: repo,
      queue: queue,
      cache: ShipmentCache(),
      shipment: await repo.getShipment(id),
      stage: ScanStage.pickup,
    );
    if (load) await session.load();
    addTearDown(session.dispose);
    return session;
  }

  test('reads only well-formed FLEET1 labels', () {
    final qr = PackageQr.tryParse('FLEET1|SHP-240203-001|3|ABC')!;
    expect(PackageQr.shipmentCodeOf(qr.packageCode), 'SHP-240203');
    for (final bad in [
      '',
      'https://example.com',
      'FLEET1|SHP-240203-001|3|',
      'FLEET1|SHP-240203-001|0|ABC',
      'OTHER|SHP-240203-001|3|ABC',
    ]) {
      expect(PackageQr.tryParse(bad), isNull, reason: bad);
    }
  });

  test('counts from what is already scanned: 12 of 60, then 13', () async {
    final session = await open(largePickup);
    expect((session.counted, session.total), (12, 60));
    final result = await session.scan(
      repo.labelOf(session.remaining.first.code),
    );
    await pumpEventQueue();
    expect(result.outcome, ScanOutcome.accepted);
    expect((session.confirmed, session.waiting), (13, 0));
  });

  test('says when a package was already scanned', () async {
    final session = await open(smallPickup);
    final qr = repo.labelOf(session.packages!.first.code);
    expect((await session.scan(qr)).outcome, ScanOutcome.accepted);
    expect((await session.scan(qr)).outcome, ScanOutcome.duplicate);
    await pumpEventQueue();
    expect((await session.scan(qr)).outcome, ScanOutcome.duplicate);
    expect(session.counted, 1);
  });

  test('refuses another shipment and names it', () async {
    final session = await open(smallPickup);
    final other = (await repo.listPackages(largePickup)).last;
    final result = await session.scan(repo.labelOf(other.code));
    expect(result.outcome, ScanOutcome.wrongShipment);
    expect(result.message, contains('SHP-240204'));
    expect(queue.waitingCount, 0);
    expect(session.counted, 0);
  });

  test('a damaged label is typed: number and printed code', () async {
    final session = await open(smallPickup);
    final one = printedCode(repo, 'SHP-240203-001');
    final two = printedCode(repo, 'SHP-240203-002');
    // Case, spaces and the dash do not matter.
    expect((await session.scanTyped('1', one)).ok, isTrue);
    final loose = ' ${two.toLowerCase().replaceAll('-', ' ')} ';
    expect((await session.scanTyped(' shp-240203-002 ', loose)).ok, isTrue);
    await pumpEventQueue();
    expect(session.confirmed, 2);
    expect((await session.scanTyped('1', one)).outcome, ScanOutcome.duplicate);
  });

  test('typing mistakes are explained before anything is sent', () async {
    final session = await open(smallPickup);
    final calls = repo.calls;
    for (final (number, code) in [
      ('', 'ABCD-EFGH'),
      ('9', 'ABCD-EFGH'),
      ('0', 'ABCD-EFGH'),
      ('1', ''),
      ('1', 'ABCD-EFG'),
      ('1', 'ABCD-EFG0'),
    ]) {
      expect(
        (await session.scanTyped(number, code)).outcome,
        ScanOutcome.notALabel,
        reason: '$number / $code',
      );
    }
    expect(
      (await session.scanTyped('SHP-240204-020', 'ABCD-EFGH')).outcome,
      ScanOutcome.wrongShipment,
    );
    expect((queue.waitingCount, repo.calls), (0, calls));
  });

  test('typed labels wait offline and need no package list', () async {
    final session = await open(smallPickup, load: false);
    repo.offline = true;
    final code = printedCode(repo, 'SHP-240203-003');
    expect((await session.scanTyped('3', code)).ok, isTrue);
    await pumpEventQueue();
    expect((session.waiting, session.confirmed), (1, 0));
    repo.offline = false;
    await queue.flush();
    await pumpEventQueue();
    expect((session.waiting, session.confirmed), (0, 1));
  });

  test('a wrong code is refused, then blocked for 15 minutes', () async {
    var now = DateTime(2026, 1, 1, 10);
    repo = SamplePartnerRepository(delay: Duration.zero, now: () => now);
    await repo.signIn(driverEmail, '');
    queue.dispose();
    queue = ScanQueue(repo);
    await queue.open(driver);
    final session = await open(smallPickup);
    String refusal() =>
        queue.refusedFor(smallPickup, ScanStage.pickup).single.refusal!;
    Future<void> type(String code) async {
      await session.scanTyped('1', code);
      await pumpEventQueue();
    }

    for (var i = 0; i < 5; i++) {
      await type('ABCD-EFGH');
      expect(
        refusal(),
        contains(i < 4 ? '${4 - i} tries left' : 'blocked for 15 minutes'),
      );
      expect(session.counted, 0);
    }
    final right = printedCode(repo, 'SHP-240203-001');
    await type(right);
    expect(refusal(), contains('Try again in 15 minutes'));
    now = now.add(const Duration(minutes: 15));
    await type(right);
    expect(queue.refusedFor(smallPickup, ScanStage.pickup), isEmpty);
    expect(session.confirmed, 1);
  });

  test('offline scans wait, survive a restart and go in order', () async {
    final session = await open(smallPickup);
    repo.offline = true;
    for (final p in session.packages!) {
      expect((await session.scan(repo.labelOf(p.code))).ok, isTrue);
    }
    await pumpEventQueue();
    expect((session.counted, session.waiting), (3, 3));
    expect(session.isComplete, isFalse);

    // The app is closed and opened again.
    final restarted = ScanQueue(repo);
    addTearDown(restarted.dispose);
    final sent = <String>[];
    restarted.results.listen((r) => sent.add(r.$1.packageCode));
    await restarted.open(driver);
    await pumpEventQueue();
    expect(restarted.waitingCount, 3);

    repo.offline = false;
    await restarted.flush();
    await pumpEventQueue();
    expect(restarted.waitingCount, 0);
    expect(sent, session.packages!.map((p) => p.code));
    expect((await repo.getShipment(smallPickup)).pickedUpCount, 3);
  });

  test('a lost answer is sent again with the same key', () async {
    final session = await open(smallPickup);
    repo.loseNextReply = true;
    await session.scan(repo.labelOf('SHP-240203-001'));
    await pumpEventQueue();
    expect(queue.waitingCount, 1);
    ScanResult? answer;
    queue.results.listen((r) => answer = r.$2);
    await queue.flush();
    await pumpEventQueue();
    // The stored first answer, not "already scanned".
    expect(answer!.alreadyScanned, isFalse);
    expect(session.confirmed, 1);
  });

  test(
    'a scan the server refuses is shown and does not block others',
    () async {
      final session = await open(smallPickup, load: false);
      await session.scan('FLEET1|SHP-240203-001|3|FORGED');
      await session.scan(repo.labelOf('SHP-240203-002'));
      await pumpEventQueue();
      expect(queue.waitingCount, 0);
      expect(queue.refusedFor(smallPickup, ScanStage.pickup), hasLength(1));
      expect(session.confirmed, 1);
    },
  );

  test('one person never sends scans left by another', () async {
    final session = await open(smallPickup);
    repo.offline = true;
    await session.scan(repo.labelOf('SHP-240203-001'));
    await pumpEventQueue();
    repo.offline = false;
    await queue.open('someone-else');
    await pumpEventQueue();
    expect(queue.waitingCount, 0);
    expect((await repo.getShipment(smallPickup)).pickedUpCount, 0);
    await queue.open(driver);
    await pumpEventQueue();
    expect((await repo.getShipment(smallPickup)).pickedUpCount, 1);
  });
}
