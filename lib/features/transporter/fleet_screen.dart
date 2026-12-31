import 'package:flutter/material.dart';

import '../../core/data/partner_exception.dart';
import '../../core/data/partner_repository.dart';
import '../../core/models/fleet.dart';
import '../../core/models/weight_limits.dart';
import '../../core/state/app_scope.dart';
import '../../core/state/paged_list.dart';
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
    body: TruckList(
      title: 'Fleet',
      header: F1Button.go(
        'Add truck',
        onPressed: () => _open(context, const TruckScreen()),
      ),
      onTap: (t) => _open(context, TruckScreen(truck: t)),
    ),
  );
}

class DriversScreen extends StatelessWidget {
  const DriversScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    body: DriverList(
      title: 'Drivers',
      header: F1Button.go(
        'Add driver',
        onPressed: () => _open(context, const InviteDriverScreen()),
      ),
      onTap: AppScope.of(context).repository.hasPhoneLogin
          ? (d) => _loginNumber(context, d)
          : null,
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
  final Widget? header;
  final String? selectedId;
  final ValueChanged<Truck>? onSelect, onTap;
  const TruckList({
    super.key,
    this.title,
    this.header,
    this.selectedId,
    this.onSelect,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) => _FleetList<Truck>(
    title: title,
    header: header,
    hint: 'Search truck number',
    emptyIcon: F1Icons.fullTruck,
    emptyTitle: 'No trucks found',
    fetch: (repository, use, search, after) => repository.listTrucks(
      use: use,
      search: search,
      active: onSelect != null,
      after: after,
    ),
    idOf: (t) => t.id,
    filters: [
      FleetUse.all,
      FleetUse.free,
      FleetUse.busy,
      if (onSelect == null) FleetUse.unused,
    ],
    row: (t) => _FleetRow(
      picture: TruckPicture(t.type),
      plate: t.number,
      title: truckTypeLabel(t.type),
      text: [
        !t.hasRcWeights
            ? 'RC weights missing'
            : t.rcChecked
            ? 'carries ${kg(t.capacityKg!)}'
            : 'FLEET1 is checking the RC',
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
  final Widget? header;
  final String? selectedId;
  final ValueChanged<Driver>? onSelect, onTap;
  const DriverList({
    super.key,
    this.title,
    this.header,
    this.selectedId,
    this.onSelect,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) => _FleetList<Driver>(
    title: title,
    header: header,
    hint: 'Search driver name',
    emptyIcon: F1Icons.driver,
    emptyTitle: 'No drivers found',
    fetch: (repository, use, search, after) =>
        repository.listDrivers(use: use, search: search, after: after),
    idOf: (d) => d.id,
    filters: const [FleetUse.all, FleetUse.free, FleetUse.busy],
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
  final Widget? header;
  final String hint, emptyTitle;
  final F1Icons emptyIcon;
  final Future<FleetPage<T>> Function(
    PartnerRepository,
    FleetUse,
    String search,
    String? after,
  )
  fetch;
  final String Function(T) idOf;
  final List<FleetUse> filters;
  final Widget Function(T) row;
  const _FleetList({
    required this.title,
    required this.header,
    required this.hint,
    required this.emptyIcon,
    required this.emptyTitle,
    required this.fetch,
    required this.idOf,
    required this.filters,
    required this.row,
  });

  @override
  State<_FleetList<T>> createState() => _FleetListState<T>();
}

class _FleetListState<T> extends State<_FleetList<T>> {
  late final _app = AppScope.of(context);
  FleetUse _use = FleetUse.all;
  String _search = '';
  FleetCounts? _counts;

  late final PagedList<T> _list = PagedList(
    fetch: (after) async {
      final page = await widget.fetch(
        _app.repository,
        _use,
        _search,
        after?.id,
      );
      if (mounted && page.counts != null) {
        setState(() => _counts = page.counts);
      }
      return page.rows;
    },
    // The server finds the place of a row by its id alone.
    cursorOf: (row) => Cursor(DateTime(0), widget.idOf(row)),
  );

  @override
  void initState() {
    super.initState();
    // Again whenever this phone changes the fleet.
    _app.fleetVersion.addListener(_list.refresh);
    _list.refresh();
  }

  @override
  void dispose() {
    _app.fleetVersion.removeListener(_list.refresh);
    _list.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final navy = widget.title != null;
    final tools = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: F1Space.gutter),
          child: SearchField(
            hint: widget.hint,
            onChanged: (text) {
              if (text == _search) return;
              _search = text;
              _list.restart();
            },
          ),
        ),
        F1Chips<FleetUse>(
          chips: [
            for (final use in widget.filters)
              (value: use, label: use.label, count: _counts?[use]),
          ],
          selected: _use,
          onNavy: navy,
          onSelected: (use) {
            if (use == _use) return;
            setState(() => _use = use);
            _list.restart();
          },
        ),
      ],
    );
    return Column(
      children: [
        if (navy) F1Header.bar(title: widget.title!, child: tools),
        Expanded(
          child: PagedListView<T>(
            list: _list,
            // Scrolls away with the list, which needs the room between two bars.
            above: navy ? null : _Kept(child: tools),
            header: widget.header == null
                ? null
                : Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: widget.header,
                  ),
            emptyIcon: widget.emptyIcon,
            emptyTitle: widget.emptyTitle,
            emptyText: 'Try another filter or search.',
            itemBuilder: (_, item) => widget.row(item),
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
