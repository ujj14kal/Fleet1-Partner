import 'package:fleet1_driver/core/state/app_scope.dart';
import 'package:fleet1_driver/shared/widgets/fresh_when_seen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

class _Probe extends StatefulWidget {
  final VoidCallback log;
  const _Probe(this.log);
  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> with FreshWhenSeen {
  @override
  void refresh() => widget.log();
  @override
  Widget build(BuildContext context) => const SizedBox();
}

void main() {
  testWidgets('only the screen in front loads again', (t) async {
    final app = AppServices(instantRepository());
    var front = 0, hidden = 0;
    Widget tabs(int open) => AppScope(
      services: app,
      child: Column(
        children: [
          TickerMode(enabled: open == 0, child: _Probe(() => front++)),
          TickerMode(enabled: open == 1, child: _Probe(() => hidden++)),
        ],
      ),
    );
    await t.pumpWidget(tabs(0));
    expect((front, hidden), (0, 0));
    for (var i = 0; i < 3; i++) {
      app.resumed.value++;
    }
    await t.pump();
    expect((front, hidden), (3, 0));
    await t.pumpWidget(tabs(1));
    await t.pump();
    expect((front, hidden), (3, 1), reason: 'once for three times');
    await t.pumpWidget(tabs(0));
    await t.pump();
    expect((front, hidden), (3, 1), reason: 'nothing new to look for');
  });
}
