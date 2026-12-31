import 'package:flutter/material.dart';

import '../../core/data/partner_repository.dart';
import '../../core/models/shipment.dart';
import '../../core/state/app_scope.dart';
import '../../core/state/paged_list.dart';
import '../../design/design.dart';
import 'fresh_when_seen.dart';
import 'paged_list_view.dart';
import 'pages.dart';
import 'partner_widgets.dart';

/// Shipments the signed-in person may see, by group, one page at a time. The
/// server decides which ones those are.
class ShipmentList extends StatefulWidget {
  final String title;
  final List<ShipmentGroup> groups;
  final ShipmentGroup initial;
  final Widget? header;
  final void Function(Shipment) onOpen;

  /// When true, active shipments are split into "Today" and "Coming up".
  final bool todayFirst;

  const ShipmentList({
    super.key,
    required this.title,
    required this.groups,
    required this.initial,
    required this.onOpen,
    this.header,
    this.todayFirst = false,
  });

  @override
  State<ShipmentList> createState() => _ShipmentListState();
}

class _ShipmentListState extends State<ShipmentList>
    with FreshWhenSeen<ShipmentList> {
  @override
  void refresh() => _list.refresh();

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
    _list.refresh();
  }

  @override
  void dispose() {
    _app.shipments.removeListener(_onChanged);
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
        F1Header.bar(
          title: widget.title,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: F1Space.gutter),
                child: SearchField(
                  hint: 'Code, city or number plate',
                  onChanged: (text) {
                    // The server searches from 3 characters.
                    final search = text.length < 3 ? '' : text;
                    if (search == _search) return;
                    setState(() => _search = search);
                    _list.restart();
                  },
                ),
              ),
              F1Chips<ShipmentGroup>(
                chips: [
                  for (final g in widget.groups)
                    (value: g, label: g.label, count: null),
                ],
                selected: _group,
                onSelected: (g) {
                  if (g == _group) return;
                  setState(() => _group = g);
                  _list.restart();
                },
              ),
            ],
          ),
        ),
        Expanded(
          child: PagedListView<Shipment>(
            key: ValueKey(_group),
            list: _list,
            size: kBookings,
            header: widget.header,
            emptyIcon: F1Icons.shipments,
            emptyTitle: _search.isEmpty
                ? 'Nothing here yet'
                : 'No shipment matches "$_search"',
            emptyText: _search.isEmpty
                ? 'Shipments show here as soon as there are some.'
                : 'Try the code, a city or the number plate.',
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
