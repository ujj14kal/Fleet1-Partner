import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';
import '../../core/data/partner_exception.dart';
import '../../core/models/fleet.dart';
import '../../core/models/weight_limits.dart';
import '../../core/state/app_scope.dart';
import '../../core/theme/inter.dart';
import '../../shared/actions.dart';
import '../../shared/widgets/paged_list_view.dart';
import '../../shared/widgets/partner_widgets.dart';
import 'invite_driver_screen.dart';
import 'truck_screen.dart';

class FleetScreen extends StatelessWidget {
  const FleetScreen({super.key});

  void _open(BuildContext context, Widget screen) => Navigator.of(
    context,
    rootNavigator: true,
  ).push(MaterialPageRoute<void>(builder: (_) => screen));

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 2,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Fleet'),
        bottom: const TabBar(
          labelColor: AppColors.primaryAmber,
          unselectedLabelColor: AppColors.white,
          indicatorColor: AppColors.primaryAmber,
          tabs: [
            Tab(text: 'Trucks'),
            Tab(text: 'Drivers'),
          ],
        ),
      ),
      body: FleetLoader(
        builder: (_, state) => TabBarView(
          children: [
            TruckList(
              state: state,
              header: OutlinedButton.icon(
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add truck'),
                onPressed: () => _open(context, const TruckScreen()),
              ),
              onTap: (t) => _open(context, TruckScreen(truck: t)),
            ),
            DriverList(
              state: state,
              header: OutlinedButton.icon(
                icon: const Icon(Icons.person_add_alt_1_rounded),
                label: const Text('Invite driver'),
                onPressed: () => _open(context, const InviteDriverScreen()),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class FleetState {
  final Fleet? fleet;
  final Object? error;
  final Future<void> Function() reload;
  const FleetState(this.fleet, this.error, this.reload);
}

/// Loads the fleet, and again whenever this phone changes it. A failed reload
/// keeps what is on screen.
class FleetLoader extends StatefulWidget {
  final Widget Function(BuildContext, FleetState) builder;
  const FleetLoader({super.key, required this.builder});

  @override
  State<FleetLoader> createState() => _FleetLoaderState();
}

class _FleetLoaderState extends State<FleetLoader> {
  late final _app = AppScope.of(context);
  Fleet? _fleet;
  Object? _error;
  int _loads = 0;

  @override
  void initState() {
    super.initState();
    _app.fleetVersion.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    _app.fleetVersion.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final load = ++_loads;
    try {
      final fleet = await _app.repository.fleet();
      if (!mounted || load != _loads) return;
      setState(() {
        _fleet = fleet;
        _error = null;
      });
    } catch (e) {
      if (mounted && load == _loads) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, FleetState(_fleet, _error, _load));
}

String tripsText(int trips) => switch (trips) {
  0 => 'Free',
  1 => '1 active trip',
  _ => '$trips active trips',
};

/// The company's trucks. With [onSelect] it is a picker of trucks in use.
class TruckList extends StatelessWidget {
  final FleetState state;
  final Widget? header;
  final String? selectedId;
  final ValueChanged<Truck>? onSelect, onTap;
  const TruckList({
    super.key,
    required this.state,
    this.header,
    this.selectedId,
    this.onSelect,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) => _FleetList<Truck>(
    state: state,
    header: header,
    hint: 'Search truck number',
    emptyIcon: Icons.local_shipping_outlined,
    emptyTitle: 'No trucks found',
    items: [
      ...?state.fleet?.trucks.where((t) => t.isActive),
      if (onSelect == null) ...?state.fleet?.trucks.where((t) => !t.isActive),
    ],
    nameOf: (t) => t.number,
    filters: {
      'All': (_) => true,
      'Free': (t) => t.isActive && t.activeTrips == 0,
      'On a trip': (t) => t.activeTrips > 0,
      if (onSelect == null) 'Not in use': (t) => !t.isActive,
    },
    row: (t) => _FleetRow(
      icon: Icons.local_shipping_rounded,
      title: t.number,
      text: [
        truckTypeLabel(t.type),
        t.hasRcWeights ? 'carries ${kg(t.capacityKg!)}' : 'RC weights missing',
        t.hasGps ? 'GPS fitted' : 'No GPS device',
      ].join(' · '),
      status: t.isActive ? tripsText(t.activeTrips) : 'Not in use',
      busy: t.activeTrips > 0,
      selected: onSelect == null ? null : t.id == selectedId,
      onTap: () => (onSelect ?? onTap)?.call(t),
      trailing: onSelect == null
          ? const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted)
          : null,
    ),
  );
}

/// The company's drivers. With [onSelect] it is a picker.
class DriverList extends StatelessWidget {
  final FleetState state;
  final Widget? header;
  final String? selectedId;
  final ValueChanged<Driver>? onSelect;
  const DriverList({
    super.key,
    required this.state,
    this.header,
    this.selectedId,
    this.onSelect,
  });

  @override
  Widget build(BuildContext context) => _FleetList<Driver>(
    state: state,
    header: header,
    hint: 'Search driver name',
    emptyIcon: Icons.badge_outlined,
    emptyTitle: 'No drivers found',
    items: [...?state.fleet?.drivers.where((d) => d.isActive)],
    nameOf: (d) => d.name,
    filters: {
      'All': (_) => true,
      'Free': (d) => d.activeTrips == 0,
      'On a trip': (d) => d.activeTrips > 0,
    },
    row: (d) => _FleetRow(
      icon: Icons.person_rounded,
      title: d.name,
      text: d.phone ?? 'No phone number',
      status: tripsText(d.activeTrips),
      busy: d.activeTrips > 0,
      selected: onSelect == null ? null : d.id == selectedId,
      onTap: onSelect == null ? null : () => onSelect!(d),
      trailing: onSelect == null && d.phone != null
          ? IconButton(
              tooltip: 'Call ${d.name}',
              icon: const Icon(Icons.call_rounded),
              onPressed: () => callPhone(context, d.phone!),
            )
          : null,
    ),
  );
}

class _FleetList<T> extends StatefulWidget {
  final FleetState state;
  final Widget? header;
  final String hint, emptyTitle;
  final IconData emptyIcon;
  final List<T> items;
  final String Function(T) nameOf;

  /// By label. The first one shows everything.
  final Map<String, bool Function(T)> filters;
  final Widget Function(T) row;
  const _FleetList({
    required this.state,
    required this.header,
    required this.hint,
    required this.emptyIcon,
    required this.emptyTitle,
    required this.items,
    required this.nameOf,
    required this.filters,
    required this.row,
  });

  @override
  State<_FleetList<T>> createState() => _FleetListState<T>();
}

class _FleetListState<T> extends State<_FleetList<T>>
    with AutomaticKeepAliveClientMixin {
  String _search = '';
  late String _filter = widget.filters.keys.first;

  @override
  bool get wantKeepAlive => true;

  /// "hr55ab1234" finds "HR 55 AB 1234".
  static String _plain(String text) =>
      text.toLowerCase().replaceAll(RegExp(r'[\s\-]'), '');

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final FleetState(:fleet, :error, :reload) = widget.state;
    final items = [
      for (final i in widget.items)
        if (widget.filters[_filter]!(i) &&
            _plain(widget.nameOf(i)).contains(_plain(_search)))
          i,
    ];
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: SearchField(
            hint: widget.hint,
            onChanged: (text) => setState(() => _search = text),
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: reload,
            child: ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.all(16),
              itemCount: items.length + 1,
              itemBuilder: (_, i) => Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: i > 0
                    ? widget.row(items[i - 1])
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Wrap(
                            spacing: 8,
                            children: [
                              for (final name in widget.filters.keys)
                                ChoiceChip(
                                  label: Text(name),
                                  selected: name == _filter,
                                  onSelected: (_) =>
                                      setState(() => _filter = name),
                                ),
                            ],
                          ),
                          if (widget.header != null) ...[
                            const SizedBox(height: 8),
                            widget.header!,
                          ],
                          if (fleet != null && error != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 12),
                              child: Notice(
                                'Showing the last loaded list. '
                                '${messageOf(error)}',
                                kind: NoticeKind.warning,
                                actionLabel: 'Retry',
                                onAction: reload,
                              ),
                            ),
                          if (fleet == null && error == null)
                            const Padding(
                              padding: EdgeInsets.all(48),
                              child: Center(child: CircularProgressIndicator()),
                            )
                          else if (fleet == null)
                            CenterMessage(
                              icon: Icons.cloud_off_rounded,
                              title: 'Could not load',
                              text: messageOf(error!),
                              onRetry: reload,
                            )
                          else if (items.isEmpty)
                            CenterMessage(
                              icon: widget.emptyIcon,
                              title: widget.emptyTitle,
                            ),
                        ],
                      ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _FleetRow extends StatelessWidget {
  final IconData icon;
  final String title, text, status;
  final bool busy;

  /// Null when the row is not a choice.
  final bool? selected;
  final VoidCallback? onTap;
  final Widget? trailing;
  const _FleetRow({
    required this.icon,
    required this.title,
    required this.text,
    required this.status,
    required this.busy,
    required this.selected,
    this.onTap,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    child: AppCard(
      onTap: onTap,
      child: Row(
        children: [
          Icon(icon, color: AppColors.primaryNavy),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: inter(fontSize: 15, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Text(
                  text,
                  style: inter(fontSize: 13, color: AppColors.textSecondary),
                ),
                const SizedBox(height: 6),
                StatusBadge(
                  label: status,
                  color: busy
                      ? const Color(0xFF92600A)
                      : AppColors.textSecondary,
                ),
              ],
            ),
          ),
          ?trailing,
          if (selected != null)
            Icon(
              selected! ? Icons.check_circle : Icons.circle_outlined,
              color: selected! ? AppColors.primaryNavy : AppColors.textMuted,
            ),
        ],
      ),
    ),
  );
}
