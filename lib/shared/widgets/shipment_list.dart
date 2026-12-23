import 'package:flutter/material.dart';

import '../../core/data/partner_repository.dart';
import '../../core/models/shipment.dart';
import '../../core/state/app_scope.dart';
import '../../core/state/paged_list.dart';
import 'paged_list_view.dart';
import 'partner_widgets.dart';

/// Shipments the signed-in person may see, by group, one page at a time. The
/// server decides which ones those are.
class ShipmentList extends StatefulWidget {
  final List<ShipmentGroup> groups;
  final ShipmentGroup initial;
  final bool searchable;
  final Widget? header;
  final void Function(Shipment) onOpen;

  /// When true, active shipments are split into "Today" and "Coming up".
  final bool todayFirst;

  const ShipmentList({
    super.key,
    required this.groups,
    required this.initial,
    required this.onOpen,
    this.searchable = false,
    this.header,
    this.todayFirst = false,
  });

  @override
  State<ShipmentList> createState() => _ShipmentListState();
}

class _ShipmentListState extends State<ShipmentList> {
  late final _app = AppScope.of(context);
  late ShipmentGroup _group = widget.initial;
  String _search = '';
  late final PagedList<Shipment> _list = PagedList(
    fetch: (after) => _app.repository.listShipments(
      group: _group,
      search: _search,
      after: after,
    ),
    cursorOf: (s) => Cursor(s.createdAt, s.id),
  );

  @override
  void initState() {
    super.initState();
    _app.shipments.addListener(_onChanged);
    _app.resumed.addListener(_list.refresh);
    _list.refresh();
  }

  @override
  void dispose() {
    _app.shipments.removeListener(_onChanged);
    _app.resumed.removeListener(_list.refresh);
    _list.dispose();
    super.dispose();
  }

  void _onChanged() {
    final s = _app.shipments.lastChanged;
    if (s != null) _list.replace(s, belongs: s.isInGroup(_group));
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final grouped = widget.todayFirst && _group == ShipmentGroup.active;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.searchable) ...[
                SearchField(
                  hint: 'Search code, city or truck',
                  onChanged: (text) {
                    // The server searches from 3 characters.
                    final search = text.length < 3 ? '' : text;
                    if (search == _search) return;
                    setState(() => _search = search);
                    _list.restart();
                  },
                ),
                const SizedBox(height: 8),
              ],
              Wrap(
                spacing: 8,
                children: [
                  for (final g in widget.groups)
                    ChoiceChip(
                      label: Text(g.label),
                      selected: g == _group,
                      onSelected: (_) {
                        if (g == _group) return;
                        setState(() => _group = g);
                        _list.restart();
                      },
                    ),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: PagedListView<Shipment>(
            key: ValueKey(_group),
            list: _list,
            header: widget.header,
            emptyIcon: Icons.inbox_rounded,
            emptyTitle: _search.isEmpty
                ? 'Nothing here yet'
                : 'No shipment matches "$_search"',
            arrange: !grouped
                ? null
                : (all) => [
                    ...all.where((s) => s.isDueBy(now)),
                    ...all.where((s) => !s.isDueBy(now)),
                  ],
            groupTitle: !grouped
                ? null
                : (previous, s) => previous?.isDueBy(now) == s.isDueBy(now)
                      ? null
                      : s.isDueBy(now)
                      ? 'Today'
                      : 'Coming up',
            itemBuilder: (context, s) =>
                ShipmentCard(shipment: s, onTap: () => widget.onOpen(s)),
          ),
        ),
      ],
    );
  }
}
