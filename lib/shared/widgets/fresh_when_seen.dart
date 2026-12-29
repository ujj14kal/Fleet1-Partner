import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/state/app_scope.dart';

/// Loads a screen again when the person comes back to the app or a notification
/// arrives, but only while someone is looking at it. A hidden tab or a page under
/// another page asks the server for nothing; it catches up when it is seen.
mixin FreshWhenSeen<W extends StatefulWidget> on State<W> {
  late final _resumed = AppScope.of(context).resumed;
  bool _seen = false, _stale = false;

  void refresh();

  @override
  void initState() {
    super.initState();
    _resumed.addListener(_changed);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Flutter switches tickers off for hidden tabs and covered pages.
    _seen = TickerMode.valuesOf(context).enabled;
    // This runs while widgets are being built, so act just after that.
    if (_seen && _stale) scheduleMicrotask(_changed);
  }

  @override
  void dispose() {
    _resumed.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    _stale = !_seen;
    if (_seen) refresh();
  }
}
