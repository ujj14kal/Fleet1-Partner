import 'package:flutter/material.dart';

import '../../core/data/partner_exception.dart';
import '../../core/state/paged_list.dart';
import 'partner_widgets.dart';

/// Shows a [PagedList]: loading, empty, failed, and the next page on scroll.
class PagedListView<T> extends StatelessWidget {
  final PagedList<T> list;
  final Widget Function(BuildContext, T) itemBuilder;
  final IconData emptyIcon;
  final String emptyTitle;
  final Widget? header;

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
    this.header,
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
          ? CenterMessage(
              icon: Icons.cloud_off_rounded,
              title: 'Could not load',
              text: messageOf(list.error!),
              onRetry: list.refresh,
            )
          : !list.loadedOnce
          ? const Padding(
              padding: EdgeInsets.all(48),
              child: Center(child: CircularProgressIndicator()),
            )
          : CenterMessage(icon: emptyIcon, title: emptyTitle);
      return RefreshIndicator(
        onRefresh: list.refresh,
        child: ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.all(16),
          itemCount: items.length + 2,
          itemBuilder: (context, i) {
            if (i == 0) return _top(instead);
            if (i == items.length + 1) return _bottom();
            // Four rows before the end, so scrolling does not have to wait.
            if (i > items.length - 4) _loadNext();
            final item = items[i - 1];
            final title = groupTitle?.call(i == 1 ? null : items[i - 2], item);
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (title != null)
                    Padding(
                      padding: EdgeInsets.only(top: i == 1 ? 0 : 8),
                      child: SectionLabel(title),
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
      ?header,
      if (instead == null && list.error != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Notice(
            'Showing the last loaded list. ${messageOf(list.error!)}',
            kind: NoticeKind.warning,
            actionLabel: 'Retry',
            onAction: list.refresh,
          ),
        ),
      ?instead,
    ],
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
    return const Padding(
      padding: EdgeInsets.all(16),
      child: Center(child: CircularProgressIndicator()),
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
  Widget build(BuildContext context) => TextField(
    controller: _text,
    onChanged: _changed,
    textInputAction: TextInputAction.search,
    decoration: InputDecoration(
      hintText: widget.hint,
      hintMaxLines: 1,
      prefixIcon: const Icon(Icons.search_rounded),
      suffixIcon: ListenableBuilder(
        listenable: _text,
        builder: (_, _) => _text.text.isEmpty
            ? const SizedBox.shrink()
            : IconButton(
                tooltip: 'Clear search',
                icon: const Icon(Icons.close_rounded),
                onPressed: _clear,
              ),
      ),
    ),
  );
}
