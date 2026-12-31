import 'package:fleet1_driver/core/data/partner_exception.dart';
import 'package:fleet1_driver/core/data/partner_repository.dart';
import 'package:fleet1_driver/core/state/paged_list.dart';
import 'package:fleet1_driver/design/design.dart';
import 'package:fleet1_driver/shared/widgets/paged_list_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late bool offline;
  late int calls, count;
  late PagedList<int> list;

  setUp(() {
    offline = false;
    calls = 0;
    count = 45;
    // Twenty at a time, as the server does.
    list = PagedList<int>(
      fetch: (after) async {
        calls++;
        if (offline) throw const PartnerException(ErrorCode.network);
        final from = after == null ? 0 : int.parse(after.id) + 1;
        return [for (var i = from; i < count && i < from + 20; i++) i];
      },
      cursorOf: (i) => Cursor(DateTime(2026), '$i'),
    );
  });

  Future<void> show(WidgetTester t) async {
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PagedListView<int>(
            list: list,
            size: 3,
            emptyIcon: F1Icons.shipments,
            emptyTitle: 'Empty',
            emptyText: '',
            itemBuilder: (_, i) => Text('row $i'),
          ),
        ),
      ),
    );
    await list.refresh();
    await t.pumpAndSettle();
  }

  List<int> shown(WidgetTester t) => [
    for (final e in find.textContaining('row ').evaluate())
      int.parse((e.widget as Text).data!.substring(4)),
  ];

  Future<void> next(WidgetTester t, [int times = 1]) async {
    for (var i = 0; i < times; i++) {
      await t.tap(find.text('See next'));
      await t.pumpAndSettle();
    }
  }

  testWidgets('three at a time to the last row and back', (t) async {
    await show(t);
    expect(shown(t), [0, 1, 2]);
    expect(find.text('1–3 of 20+'), findsOneWidget);
    expect(find.text('Back'), findsNothing);
    await next(t, 4);
    expect(calls, 1);
    await next(t);
    expect(shown(t), [15, 16, 17]);
    expect(calls, 2);
    await next(t, 9);
    expect(shown(t), [42, 43, 44]);
    expect(find.text('43–45 of 45'), findsOneWidget);
    await next(t);
    expect(shown(t), [42, 43, 44], reason: 'nothing after the last page');
    await t.tap(find.text('Back'));
    await t.pumpAndSettle();
    expect(shown(t), [39, 40, 41]);
    await list.refresh();
    await t.pumpAndSettle();
    expect(shown(t), isNotEmpty);
    await list.restart();
    await t.pumpAndSettle();
    expect(shown(t), [0, 1, 2]);
  });

  testWidgets('a short list has no buttons', (t) async {
    count = 3;
    await show(t);
    expect(shown(t), [0, 1, 2]);
    expect(find.text('See next'), findsNothing);
  });

  testWidgets('no signal: the rows stay, and it can be tried again', (t) async {
    await show(t);
    offline = true;
    await next(t, 5);
    expect(shown(t), [15, 16, 17]);
    expect(find.text('Try again'), findsNothing);
    await next(t);
    expect(shown(t), [15, 16, 17]);
    expect(find.text('Try again'), findsOneWidget);
    offline = false;
    await t.tap(find.text('Try again'));
    await t.pumpAndSettle();
    expect(shown(t), [18, 19, 20]);
    expect(find.text('Try again'), findsNothing);
  });
}
