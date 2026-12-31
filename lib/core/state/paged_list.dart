import 'package:flutter/foundation.dart';

import '../config/app_config.dart';
import '../data/partner_repository.dart';
import '../errors/error_report.dart';

/// A list loaded one page at a time. A failed refresh keeps the rows that are
/// already on screen.
class PagedList<T> extends ChangeNotifier {
  final Future<List<T>> Function(Cursor? after) fetch;
  final Cursor Function(T) cursorOf;
  PagedList({required this.fetch, required this.cursorOf});

  List<T> items = [];
  bool loading = false;
  bool loadingMore = false;
  bool hasMore = true;
  bool loadedOnce = false;
  Object? error;
  Object? moreError;
  int _generation = 0;
  bool _disposed = false;

  Future<void> refresh() async {
    final generation = ++_generation;
    loading = true;
    loadingMore = false;
    error = moreError = null;
    _notify();
    try {
      final page = await fetch(null);
      if (generation != _generation) return;
      items = page;
      hasMore = page.length >= AppConfig.pageSize;
      loadedOnce = true;
    } catch (e, s) {
      noteError(e, stack: s);
      if (generation != _generation) return;
      error = e;
    }
    loading = false;
    _notify();
  }

  /// Starts again with no rows, for a new filter or search.
  Future<void> restart() {
    items = [];
    loadedOnce = false;
    hasMore = true;
    return refresh();
  }

  Future<void> loadMore() async {
    if (loading || loadingMore || !hasMore || items.isEmpty) return;
    final generation = _generation;
    loadingMore = true;
    moreError = null;
    _notify();
    try {
      final page = await fetch(cursorOf(items.last));
      if (generation != _generation) return;
      final known = {for (final i in items) cursorOf(i).id};
      items = [...items, ...page.where((i) => known.add(cursorOf(i).id))];
      hasMore = page.length >= AppConfig.pageSize;
    } catch (e, s) {
      noteError(e, stack: s);
      if (generation != _generation) return;
      moreError = e;
    }
    loadingMore = false;
    _notify();
  }

  /// Puts a changed row in place without loading the list again, or drops it
  /// when it no longer [belongs].
  void replace(T changed, {bool belongs = true}) {
    final id = cursorOf(changed).id;
    final index = items.indexWhere((i) => cursorOf(i).id == id);
    if (index < 0) return;
    items = [...items];
    belongs ? items[index] = changed : items.removeAt(index);
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    super.dispose();
  }
}
