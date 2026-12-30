import 'package:flutter/material.dart';

import '../../core/data/partner_exception.dart';
import '../../core/state/paged_list.dart';
import '../../design/design.dart';
import 'partner_widgets.dart';

/// Shows a [PagedList]: loading, empty, failed, and the next page on scroll.
class PagedListView<T> extends StatelessWidget {
  final PagedList<T> list;
  final Widget Function(BuildContext, T) itemBuilder;
  final F1Icons emptyIcon;
  final String emptyTitle, emptyText;
  final Widget? header;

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
  });

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: list,
    builder: (context, _) {
      final items = arrange?.call(list.items) ?? list.items;
      final Widget? instead = items.isNotEmpty
          ? null
          : list.error != null
          ? LoadFailed(list.error!, onRetry: list.refresh)
          : !list.loadedOnce
          ? const LoadingCards()
          : F1Empty(icon: emptyIcon, title: emptyTitle, body: emptyText);
      return RefreshIndicator(
        color: F1Colors.navy,
        onRefresh: list.refresh,
        child: ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.fromLTRB(0, above == null ? 20 : 16, 0, 24),
          itemCount: items.length + 2,
          itemBuilder: (context, i) {
            if (i == 0) return _top(instead);
            if (i == items.length + 1) return _side(_bottom());
            // Four rows before the end, so scrolling does not have to wait.
            if (i > items.length - 4) _loadNext();
            final item = items[i - 1];
            final title = groupTitle?.call(i == 1 ? null : items[i - 2], item);
            return Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (title != null)
                    Transform.translate(
                      // The heading is taller than its words.
                      offset: Offset(0, i == 1 ? -8 : 0),
                      child: F1ListHead(title),
                    ),
                  itemBuilder(context, item),
                ],
              ),
            );
          },
        ),
      );
    },
  );

  Widget _top(Widget? instead) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (above != null)
        Padding(padding: const EdgeInsets.only(bottom: 16), child: above),
      if (header != null) _side(header!),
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

  void _loadNext() {
    // After an error, wait for the user to press the button.
    if (!list.hasMore || list.moreError != null || list.loadingMore) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => list.loadMore());
  }

  Widget _bottom() {
    if (list.moreError != null) {
      return Notice(
        messageOf(list.moreError!),
        kind: NoticeKind.warning,
        actionLabel: 'Load more',
        onAction: list.loadMore,
      );
    }
    if (!list.hasMore || list.items.isEmpty) return const SizedBox.shrink();
    _loadNext();
    return const LoadingCards(heights: [108]);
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
