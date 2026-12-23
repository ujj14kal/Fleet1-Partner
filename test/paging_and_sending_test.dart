import 'dart:async';

import 'package:fleet1_driver/core/data/partner_exception.dart';
import 'package:fleet1_driver/core/data/partner_repository.dart';
import 'package:fleet1_driver/core/models/shipment.dart';
import 'package:fleet1_driver/core/state/paged_list.dart';
import 'package:fleet1_driver/core/state/send_action.dart';
import 'package:fleet1_driver/core/utils/idempotency.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  PagedList<Shipment> listOf(
    PartnerRepository repo, [
    ShipmentGroup group = ShipmentGroup.all,
  ]) => PagedList(
    fetch: (after) => repo.listShipments(group: group, after: after),
    cursorOf: (s) => Cursor(s.createdAt, s.id),
  );

  test('loads 20 rows at a time, once each, newest first', () async {
    final repo = instantRepository();
    await repo.signIn(managerEmail, '');
    final list = listOf(repo);
    await list.refresh();
    expect(list.items, hasLength(20));
    expect(repo.calls, 1);
    await list.loadMore();
    expect(list.items, hasLength(40));
    await list.loadMore();
    expect(list.items, hasLength(57));
    expect(list.hasMore, isFalse);
    await list.loadMore();
    expect(repo.calls, 3);
    expect({for (final s in list.items) s.id}, hasLength(57));
    for (var i = 1; i < list.items.length; i++) {
      expect(
        list.items[i].createdAt.isAfter(list.items[i - 1].createdAt),
        isFalse,
      );
    }
  });

  test('a driver is sent only their own shipments', () async {
    final repo = instantRepository();
    final me = await repo.signIn(driverEmail, '');
    final list = listOf(repo);
    await list.refresh();
    await list.loadMore();
    expect(list.items, isNotEmpty);
    expect(list.items.every((s) => s.driverId == me.userId), isTrue);
  });

  test('keeps the rows on screen when a refresh or next page fails', () async {
    final repo = instantRepository();
    await repo.signIn(managerEmail, '');
    final list = listOf(repo);
    await list.refresh();
    repo.offline = true;
    await list.refresh();
    expect(list.items, hasLength(20));
    expect(list.error, isNotNull);
    await list.loadMore();
    expect(list.items, hasLength(20));
    expect(list.moreError, isNotNull);
    repo.offline = false;
    await list.loadMore();
    expect(list.items, hasLength(40));
  });

  test('an old answer never replaces a newer filter', () async {
    final slow = Completer<List<int>>();
    var calls = 0;
    final list = PagedList<int>(
      fetch: (_) => calls++ == 0 ? slow.future : Future.value([2]),
      cursorOf: (i) => Cursor(DateTime(2026), '$i'),
    );
    final first = list.refresh();
    await list.restart();
    slow.complete([1]);
    await first;
    expect(list.items, [2]);
  });

  group('sending', () {
    const lost = PartnerException(ErrorCode.network);

    test('a second tap while sending does nothing', () async {
      final action = SendAction();
      final gate = Completer<String>();
      var sends = 0;
      Future<String> send(String key) {
        sends++;
        return gate.future;
      }

      final first = action.run('a', send);
      expect(action.sending, isTrue);
      expect(await action.run('a', send), isNull);
      gate.complete('done');
      expect(await first, 'done');
      expect((sends, action.sending), (1, false));
    });

    test('retry keeps the key; new details or an answer change it', () async {
      final action = SendAction();
      final keys = <String>[];
      Future<void> send(String request, [Object? error]) async {
        try {
          await action.run(request, (key) async {
            keys.add(key);
            if (error != null) throw error;
            return true;
          });
        } on PartnerException {
          // Expected.
        }
      }

      await send('a', lost);
      await send('a', lost);
      expect(keys[1], keys[0]);
      await send('b', lost);
      expect(keys[2], isNot(keys[1]));
      await send('b', const PartnerException(ErrorCode.wrongCode));
      expect(keys[3], keys[2]);
      await send('b');
      expect(keys[4], isNot(keys[3]));
      await send('b');
      expect(keys[5], isNot(keys[4]));
    });

    test('keys are version 4 UUIDs', () {
      expect(
        newKey(),
        matches(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        ),
      );
      expect(newKey(), isNot(newKey()));
    });
  });
}
