import 'package:flutter/material.dart';

import '../../core/data/partner_exception.dart';
import '../../core/state/paged_list.dart';
import '../../design/design.dart';
import 'pages.dart';
import 'partner_widgets.dart';

/// Shows a [PagedList], [size] rows at a time: loading, empty, failed, and
/// Back and See next. The server's next rows are fetched before they are needed.
class PagedListView<T> extends StatefulWidget {
  final PagedList<T> list;
  final Widget Function(BuildContext, T) itemBuilder;
  final F1Icons emptyIcon;
  final String emptyTitle, emptyText;
  final Widget? header;

  /// Rows shown at once.
  final int size;

  /// Over the whole width, on top of [header]: a search box in the list.
  final Widget? above;

  /// Optional heading shown above an item when it starts a new group.
  final String? Function(T? previous, T item)? groupTitle;

  /// Optional order for the loaded rows. Paging still follows the server's.
  final List<T> Function(List<T>)? arrange;

  const PagedListView({
    super.key,
    required this.list,
    required this.itemBuilder,
    required this.emptyIcon,
    required this.emptyTitle,
    required this.emptyText,
    this.header,
    this.above,
    this.groupTitle,
    this.arrange,
    this.size = kRows,
  });

  @override
  State<PagedListView<T>> createState() => _PagedListViewState<T>();
}

class _PagedListViewState<T> extends State<PagedListView<T>> {
  PagedList<T> get list => widget.list;
  int get _size => widget.size;
  int _page = 0;

  /// See next was pressed before the rows were here.
  bool _wanted = false;

  /// A whole page, or the last rows there are: never half a page that fills up
  /// later.
  bool get _hasNext =>
      list.items.length > (_page + 1) * _size &&
      (!list.hasMore || list.items.length >= (_page + 2) * _size);

  @override
  void initState() {
    super.initState();
    list.addListener(_changed);
    _ahead();
  }

  @override
  void didUpdateWidget(covariant PagedListView<T> old) {
    super.didUpdateWidget(old);
    if (old.list == list) return;
    old.list.removeListener(_changed);
    list.addListener(_changed);
    _page = 0;
    _wanted = false;
    _ahead();
  }

  @override
  void dispose() {
    list.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    final count = list.items.length;
    setState(() {
      // A new search or filter, or rows that left this list.
      if (_page * _size >= count) _page = count == 0 ? 0 : (count - 1) ~/ _size;
      if (count == 0) _wanted = false;
      if (_wanted && _hasNext) {
        _page++;
        _wanted = false;
      }
      if (!list.hasMore) _wanted = false;
    });
    _ahead();
  }

  /// Fetches the page after this one, so See next does not have to wait.
  void _ahead() {
    if (list.loading || list.items.length >= (_page + 2) * _size) return;
    // After an error, wait for the user to press the button.
    if (!list.hasMore || list.moreError != null || list.loadingMore) return;
    Future.microtask(() {
      if (mounted) list.loadMore();
    });
  }

  void _next() {
    setState(() => _hasNext ? _page++ : _wanted = true);
    if (_wanted) {
      list.loadMore();
    } else {
      _ahead();
    }
  }

  @override
  Widget build(BuildContext context) {
    final all = widget.arrange?.call(list.items) ?? list.items;
    final rows = all.skip(_page * _size).take(_size).toList();
    final Widget? instead = all.isNotEmpty
        ? null
        : list.error != null
        ? LoadFailed(list.error!, onRetry: list.refresh)
        : !list.loadedOnce
        ? const LoadingCards()
        : F1Empty(
            icon: widget.emptyIcon,
            title: widget.emptyTitle,
            body: widget.emptyText,
          );
    return RefreshIndicator(
      color: F1Colors.navy,
      onRefresh: list.refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.fromLTRB(0, widget.above == null ? 20 : 16, 0, 24),
        children: [
          _top(instead),
          for (final (i, item) in rows.indexed)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (widget.groupTitle?.call(i == 0 ? null : rows[i - 1], item)
                      case final title?)
                    Transform.translate(
                      // The heading is taller than its words.
                      offset: Offset(0, i == 0 ? -8 : 0),
                      child: F1ListHead(title),
                    ),
                  widget.itemBuilder(context, item),
                ],
              ),
            ),
          _side(_bottom()),
        ],
      ),
    );
  }

  Widget _top(Widget? instead) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (widget.above != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: widget.above,
        ),
      if (widget.header != null) _side(widget.header!),
      if (instead == null && list.error != null)
        _side(
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Notice(
              'Showing the last loaded list. ${messageOf(list.error!)}',
              kind: NoticeKind.warning,
              actionLabel: 'Retry',
              onAction: list.refresh,
            ),
          ),
        ),
      if (instead != null) _side(instead),
    ],
  );

  static Widget _side(Widget child) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 20),
    child: child,
  );

  Widget _bottom() {
    final here = list.items.length;
    if (here <= _size && !list.hasMore || here == 0) {
      return const SizedBox.shrink();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_wanted && list.moreError != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Notice(
              messageOf(list.moreError!),
              kind: NoticeKind.warning,
              actionLabel: 'Try again',
              onAction: list.loadMore,
            ),
          ),
        PageBar(
          text: pageText(_page, _size, here, more: list.hasMore),
          turning: _wanted && list.loadingMore,
          onBack: _page == 0
              ? null
              : () => setState(() {
                  _page--;
                  _wanted = false;
                }),
          onNext: _hasNext || list.hasMore ? _next : null,
        ),
      ],
    );
  }
}

/// Search box that waits for a pause in typing before asking the server.
class SearchField extends StatefulWidget {
  final String hint;
  final ValueChanged<String> onChanged;
  const SearchField({super.key, required this.hint, required this.onChanged});

  @override
  State<SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends State<SearchField> {
  final _text = TextEditingController();
  int _edit = 0;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _clear() {
    _edit++;
    _text.clear();
    widget.onChanged('');
  }

  Future<void> _changed(String text) async {
    final edit = ++_edit;
    await Future<void>.delayed(const Duration(milliseconds: 400));
    if (mounted && edit == _edit) widget.onChanged(text.trim());
  }

  @override
  Widget build(BuildContext context) => F1Search(
    placeholder: widget.hint,
    controller: _text,
    onChanged: _changed,
    trailing: ListenableBuilder(
      listenable: _text,
      builder: (_, _) => _text.text.isEmpty
          ? const SizedBox.shrink()
          : IconButton(
              tooltip: 'Clear search',
              icon: const F1Icon(F1Icons.close, color: F1Colors.ink2),
              onPressed: _clear,
            ),
    ),
  );
}
