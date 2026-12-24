import 'package:flutter/material.dart';

import '../../core/data/partner_exception.dart';
import '../../core/data/partner_repository.dart';
import '../../core/models/fleet.dart';
import '../../core/models/weight_limits.dart';
import '../../core/state/app_scope.dart';
import '../../core/utils/idempotency.dart';
import '../../design/design.dart';
import '../../shared/actions.dart';
import '../../shared/widgets/paged_list_view.dart';
import '../../shared/widgets/partner_widgets.dart';
import '../auth/login_number.dart';
import 'invite_driver_screen.dart';
import 'truck_picture.dart';
import 'truck_screen.dart';

void _open(BuildContext context, Widget screen) => Navigator.of(
  context,
  rootNavigator: true,
).push(MaterialPageRoute<void>(builder: (_) => screen));

class FleetScreen extends StatelessWidget {
  const FleetScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    body: FleetLoader(
      builder: (_, state) => TruckList(
        title: 'Fleet',
        state: state,
        header: F1Button.go(
          'Add truck',
          onPressed: () => _open(context, const TruckScreen()),
        ),
        onTap: (t) => _open(context, TruckScreen(truck: t)),
      ),
    ),
  );
}

class DriversScreen extends StatelessWidget {
  const DriversScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    body: FleetLoader(
      builder: (_, state) => DriverList(
        title: 'Drivers',
        state: state,
        header: F1Button.go(
          'Add driver',
          onPressed: () => _open(context, const InviteDriverScreen()),
        ),
        onTap: AppScope.of(context).repository.hasPhoneLogin
            ? (d) => _loginNumber(context, d)
            : null,
      ),
    ),
  );

  Future<void> _loginNumber(BuildContext context, Driver driver) async {
    final app = AppScope.of(context);
    final saved = await showF1Sheet<bool>(
      // Over the tabs, so that the keyboard has room.
      Navigator.of(context, rootNavigator: true).context,
      title: driver.name,
      builder: (_) => _DriverLoginSheet(app.repository, driver.id),
    );
    if (saved != true) return;
    app.fleetVersion.value++;
    if (context.mounted) showMessage(context, 'Login number saved.');
  }
}

/// The number a driver signs in with, once the server has told it.
class _DriverLoginSheet extends StatefulWidget {
  final PartnerRepository repository;
  final String driverId;
  const _DriverLoginSheet(this.repository, this.driverId);

  @override
  State<_DriverLoginSheet> createState() => _DriverLoginSheetState();
}

class _DriverLoginSheetState extends State<_DriverLoginSheet> {
  late Future<DriverLogin> _login = _load();

  Future<DriverLogin> _load() => widget.repository.driverLogin(widget.driverId);

  Future<String?> _save(String? phone) async {
    try {
      await widget.repository.setDriverPhone(
        driverId: widget.driverId,
        phone: phone,
        key: newKey(),
      );
      return null;
    } on PartnerException catch (e) {
      return e.message;
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _login,
    builder: (_, answer) => switch (answer) {
      AsyncSnapshot(connectionState: != ConnectionState.done) =>
        const LoadingCards(),
      AsyncSnapshot(:final error?) => LoadFailed(
        error,
        onRetry: () => setState(() => _login = _load()),
      ),
      AsyncSnapshot(:final data) => LoginNumberForm(
        number: data!.phone,
        rests: data.phoneRests,
        canRemove: data.email.isNotEmpty,
        onSave: _save,
      ),
    },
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

  /// Home, Drivers and Fleet show the same list. When they need it at the same
  /// moment, the server is asked once.
  static final _shared =
      Expando<({DateTime at, int version, Future<Fleet> fleet})>();

  Future<Fleet> _ask({required bool fresh}) {
    final last = _shared[_app];
    final now = DateTime.now();
    if (!fresh &&
        last != null &&
        last.version == _app.fleetVersion.value &&
        now.difference(last.at) < const Duration(seconds: 10)) {
      return last.fleet;
    }
    final fleet = _app.repository.fleet();
    _shared[_app] = (at: now, version: _app.fleetVersion.value, fleet: fleet);
    // A failed answer is not shared with the next screen.
    fleet.then<void>((_) {}, onError: (_) => _shared[_app] = null);
    return fleet;
  }

  Future<void> _load({bool fresh = false}) async {
    final load = ++_loads;
    try {
      final fleet = await _ask(fresh: fresh);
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
  Widget build(BuildContext context) => widget.builder(
    context,
    FleetState(_fleet, _error, () => _load(fresh: true)),
  );
}

String tripsText(int trips) => switch (trips) {
  0 => 'Free',
  1 => '1 active trip',
  _ => '$trips active trips',
};

F1Status _use(int trips) => trips > 0 ? F1Status.pickedUp : F1Status.delivered;

/// The company's trucks. With [onSelect] it is a picker of trucks in use.
class TruckList extends StatelessWidget {
  /// In a navy bar over the search box. Null inside a page with its own bar.
  final String? title;
  final FleetState state;
  final Widget? header;
  final String? selectedId;
  final ValueChanged<Truck>? onSelect, onTap;
  const TruckList({
    super.key,
    this.title,
    required this.state,
    this.header,
    this.selectedId,
    this.onSelect,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) => _FleetList<Truck>(
    title: title,
    state: state,
    header: header,
    hint: 'Search truck number',
    emptyIcon: F1Icons.fullTruck,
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
      picture: TruckPicture(t.type),
      plate: t.number,
      title: truckTypeLabel(t.type),
      text: [
        t.hasRcWeights ? 'carries ${kg(t.capacityKg!)}' : 'RC weights missing',
        t.hasGps ? 'GPS fitted' : 'No GPS device',
      ].join(' · '),
      status: t.isActive ? _use(t.activeTrips) : F1Status.cancelled,
      statusLabel: t.isActive ? tripsText(t.activeTrips) : 'Not in use',
      selected: onSelect == null ? null : t.id == selectedId,
      onTap: () => (onSelect ?? onTap)?.call(t),
      trailing: onSelect == null
          ? const F1Icon(F1Icons.chevron, size: 18, color: F1Colors.ink3)
          : null,
    ),
  );
}

/// The company's drivers. With [onSelect] it is a picker.
class DriverList extends StatelessWidget {
  /// In a navy bar over the search box. Null inside a page with its own bar.
  final String? title;
  final FleetState state;
  final Widget? header;
  final String? selectedId;
  final ValueChanged<Driver>? onSelect, onTap;
  const DriverList({
    super.key,
    this.title,
    required this.state,
    this.header,
    this.selectedId,
    this.onSelect,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) => _FleetList<Driver>(
    title: title,
    state: state,
    header: header,
    hint: 'Search driver name',
    emptyIcon: F1Icons.driver,
    emptyTitle: 'No drivers found',
    items: [...?state.fleet?.drivers.where((d) => d.isActive)],
    nameOf: (d) => d.name,
    filters: {
      'All': (_) => true,
      'Free': (d) => d.activeTrips == 0,
      'On a trip': (d) => d.activeTrips > 0,
    },
    row: (d) => _FleetRow(
      picture: F1Avatar(d.name, size: 44, navy: true),
      title: d.name,
      text: d.phone ?? 'No phone number',
      status: _use(d.activeTrips),
      statusLabel: tripsText(d.activeTrips),
      selected: onSelect == null ? null : d.id == selectedId,
      onTap: switch (onSelect ?? onTap) {
        null => null,
        final tapped => () => tapped(d),
      },
      trailing: onSelect == null && d.phone != null
          ? F1IconButton(
              F1Icons.phone,
              label: 'Call ${d.name}',
              filled: F1Colors.navyTint,
              onTap: () => callPhone(context, d.phone!),
            )
          : null,
    ),
  );
}

class _FleetList<T> extends StatefulWidget {
  final String? title;
  final FleetState state;
  final Widget? header;
  final String hint, emptyTitle;
  final F1Icons emptyIcon;
  final List<T> items;
  final String Function(T) nameOf;

  /// By label. The first one shows everything.
  final Map<String, bool Function(T)> filters;
  final Widget Function(T) row;
  const _FleetList({
    required this.title,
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

class _FleetListState<T> extends State<_FleetList<T>> {
  String _search = '';
  late String _filter = widget.filters.keys.first;

  /// "hr55ab1234" finds "HR 55 AB 1234".
  static String _plain(String text) =>
      text.toLowerCase().replaceAll(RegExp(r'[\s\-]'), '');

  @override
  Widget build(BuildContext context) {
    final FleetState(:fleet, :error, :reload) = widget.state;
    final items = [
      for (final i in widget.items)
        if (widget.filters[_filter]!(i) &&
            _plain(widget.nameOf(i)).contains(_plain(_search)))
          i,
    ];
    final navy = widget.title != null;
    final tools = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: F1Space.gutter),
          child: SearchField(
            hint: widget.hint,
            onChanged: (text) => setState(() => _search = text),
          ),
        ),
        F1Chips<String>(
          chips: [
            for (final MapEntry(key: name, value: fits)
                in widget.filters.entries)
              (
                value: name,
                label: name,
                // The whole fleet is loaded, so these are the real totals.
                count: fleet == null ? null : widget.items.where(fits).length,
              ),
          ],
          selected: _filter,
          onNavy: navy,
          onSelected: (name) => setState(() => _filter = name),
        ),
      ],
    );
    final top = [
      // Scrolls away with the list, which needs the room between two bars.
      if (!navy) _Kept(child: tools),
      ?widget.header,
      if (fleet != null && error != null)
        Notice(
          'Showing the last loaded list. ${messageOf(error)}',
          kind: NoticeKind.warning,
          actionLabel: 'Retry',
          onAction: reload,
        ),
      if (fleet == null && error == null)
        const LoadingCards()
      else if (fleet == null)
        LoadFailed(error!, onRetry: reload)
      else if (items.isEmpty)
        F1Empty(
          icon: widget.emptyIcon,
          title: widget.emptyTitle,
          body: 'Try another filter or search.',
        ),
    ];
    return Column(
      children: [
        if (navy) F1Header.bar(title: widget.title!, child: tools),
        Expanded(
          child: RefreshIndicator(
            color: F1Colors.navy,
            onRefresh: reload,
            child: ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(0, 16, 0, 12),
              itemCount: top.length + items.length,
              itemBuilder: (_, i) => Padding(
                padding: i == 0 && !navy
                    ? const EdgeInsets.only(bottom: 16)
                    : const EdgeInsets.fromLTRB(20, 0, 20, 12),
                child: i < top.length
                    ? top[i]
                    : widget.row(items[i - top.length]),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Keeps the text in the search box while the box is scrolled out of sight.
class _Kept extends StatefulWidget {
  final Widget child;
  const _Kept({required this.child});

  @override
  State<_Kept> createState() => _KeptState();
}

class _KeptState extends State<_Kept> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

class _FleetRow extends StatelessWidget {
  final Widget picture;
  final String? plate;
  final String title, text, statusLabel;
  final F1Status status;

  /// Null when the row is not a choice.
  final bool? selected;
  final VoidCallback? onTap;
  final Widget? trailing;
  const _FleetRow({
    required this.picture,
    this.plate,
    required this.title,
    required this.text,
    required this.status,
    required this.statusLabel,
    required this.selected,
    this.onTap,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    child: AppCard(
      onTap: onTap,
      selected: selected ?? false,
      child: Row(
        spacing: 12,
        children: [
          picture,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (plate != null) ...[
                  F1Plate(plate!),
                  const SizedBox(height: 4),
                ],
                Text(title, style: F1Text.name),
                Text(text, style: F1Text.sub),
                const SizedBox(height: 6),
                F1Badge(status, label: statusLabel),
              ],
            ),
          ),
          ?trailing,
          if (selected != null) F1Radio(selected: selected!),
        ],
      ),
    ),
  );
}
