import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../core/data/partner_exception.dart';
import '../../core/models/fleet.dart';
import '../../core/models/many.dart';
import '../../core/models/weight_limits.dart';
import '../../core/state/app_scope.dart';
import '../../core/state/send_action.dart';
import '../../design/design.dart';
import '../../shared/actions.dart';
import '../../shared/widgets/pages.dart';
import '../../shared/widgets/partner_widgets.dart';
import 'fleet_screen.dart';

/// Most the server gives to one truck in one go.
const _most = 500;

/// One truck and driver for many shipments: which ones and how many, the truck,
/// the driver. The whole load is checked against the truck's legal limit.
class ManyAssignScreen extends StatefulWidget {
  const ManyAssignScreen({super.key});

  @override
  State<ManyAssignScreen> createState() => _ManyAssignScreenState();
}

class _ManyAssignScreenState extends State<ManyAssignScreen> {
  late final _app = AppScope.of(context);
  final _assign = SendAction();
  final _number = TextEditingController();
  final _scroll = ScrollController();
  TruckWork? _work;
  Object? _error;
  String? _pickup, _to;
  Truck? _truck;
  Driver? _driver;
  TruckLoad? _load;
  Object? _loadError;
  ManyAssigned? _done;

  /// 0 shows the shipments, 1 the trucks, 2 the drivers.
  int _step = 0;
  int _asks = 0;
  Timer? _typing;

  @override
  void initState() {
    super.initState();
    _app.resumed.addListener(_refresh);
    _refresh();
  }

  @override
  void dispose() {
    _app.resumed.removeListener(_refresh);
    _typing?.cancel();
    _assign.dispose();
    _number.dispose();
    _scroll.dispose();
    super.dispose();
  }

  WorkFilter get _filter => WorkFilter(pickupCity: _pickup, receiverCity: _to);
  int get _count => int.tryParse(_number.text) ?? 0;

  CityWork? _find(List<CityWork> all, String? city) =>
      all.where((c) => c.city == city).firstOrNull;

  /// Where the chosen pickup's shipments go. With one pickup city it is chosen
  /// by itself.
  List<CityWork> get _cities =>
      _find(_work?.pickups ?? const [], _pickup)?.to ?? const [];

  int get _available =>
      _find(_cities, _to)?.count ??
      _find(_work?.pickups ?? const [], _pickup)?.count ??
      _work?.count ??
      0;

  Future<void> _refresh() async {
    try {
      final work = await _app.repository.truckWork();
      if (!mounted) return;
      setState(() {
        final first = _work == null;
        _work = work;
        _error = null;
        final only = work.pickups.length == 1 ? work.pickups.first.city : null;
        final pickup = _find(work.pickups, _pickup)?.city ?? only;
        final to = _find(_find(work.pickups, pickup)?.to ?? const [], _to);
        final same = pickup == _pickup && to?.city == _to;
        _pickup = pickup;
        _to = to?.city;
        if (first || !same || _count > _available) _takeAll();
      });
      _ask();
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  void _takeAll() => _number.text = '${min(_most, _available)}';

  void _choose({String? pickup, String? to}) {
    setState(() {
      _pickup = pickup;
      _to = to;
      _takeAll();
    });
    _ask();
  }

  /// What the load weighs, and whether the truck may carry it.
  Future<void> _ask() async {
    final ask = ++_asks;
    _typing?.cancel();
    setState(() {
      _load = null;
      _loadError = null;
    });
    if (_count < 1) return;
    try {
      final load = await _app.repository.previewLoad(
        _filter,
        count: _count,
        truckId: _truck?.id,
      );
      if (mounted && ask == _asks) setState(() => _load = load);
    } catch (e) {
      if (mounted && ask == _asks) setState(() => _loadError = e);
    }
  }

  void _typed(String _) {
    _asks++; // an answer for the old number no longer counts
    _typing?.cancel();
    _typing = Timer(const Duration(milliseconds: 400), _ask);
    setState(() => _load = null);
  }

  Future<void> _submit() async {
    final truck = _truck!, driver = _driver!, load = _load!;
    final filter = _filter;
    final ok = await confirm(
      context,
      title: 'Assign ${shipmentsText(load.count)}?',
      text: [
        '${_pickup ?? 'All pickup cities'} to ${_to ?? 'all cities'}, '
            '${kg(load.weightKg)}.',
        '${truck.number} with ${driver.name}.',
        if (load.aheadCount > 0)
          '${shipmentsText(load.aheadCount)} (${kg(load.aheadKg)}) already '
              '${load.aheadCount == 1 ? 'waits' : 'wait'} for this truck.',
        if (driver.activeTrips > 0)
          '${driver.name} has ${driver.activeTrips} unfinished '
              'shipment${driver.activeTrips == 1 ? '' : 's'}.',
      ].join('\n\n'),
      action: 'Assign',
    );
    if (!ok || !mounted) return;
    final result = await attempt(
      context,
      () => _assign.run(
        '${filter.toJson()}|${load.count}|${truck.id}|${driver.id}',
        (key) => _app.repository.assignTruckToMany(
          filter,
          count: load.count,
          truckId: truck.id,
          driverId: driver.id,
          key: key,
        ),
      ),
      onStale: _refresh,
    );
    if (result == null || !mounted) return;
    _app.fleetVersion.value++;
    if (result.left == 0) {
      _app.resumed.value++;
      showMessage(
        context,
        '${shipmentsText(result.done)} on truck ${result.truckNumber}',
      );
      return context.pop();
    }
    setState(() {
      _done = result;
      _truck = null;
      _driver = null;
      _step = 0;
      _work = null;
      _to = null;
    });
    // Reloads this page, and the lists behind it.
    _app.resumed.value++;
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  @override
  Widget build(BuildContext context) => PartnerPage(
    title: 'One truck for many',
    header: Padding(
      padding: const EdgeInsets.symmetric(horizontal: F1Space.gutter),
      child: F1Segments(
        labels: [
          _count < 1 ? '1. Shipments' : '$_count chosen',
          _truck?.number ?? '2. Truck',
          _driver?.name ?? '3. Driver',
        ],
        index: _step,
        onChanged: (i) => setState(() => _step = i),
      ),
    ),
    body: IndexedStack(
      index: _step,
      children: [
        _shipments(),
        TruckList(
          selectedId: _truck?.id,
          onSelect: (t) {
            setState(() {
              _truck = t;
              if (_driver == null) _step = 2;
            });
            _ask();
          },
        ),
        DriverList(
          selectedId: _driver?.id,
          onSelect: (d) => setState(() {
            _driver = d;
            if (_truck == null) _step = 1;
          }),
        ),
      ],
    ),
    bottom: _work == null || _work!.count == 0
        ? null
        : F1ActionBar(action: _bar()),
  );

  Widget _shipments() {
    final work = _work;
    const gap = SizedBox(height: 16);
    return RefreshIndicator(
      color: F1Colors.navy,
      onRefresh: _refresh,
      child: ListView(
        controller: _scroll,
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        children: [
          const SampleNotice(),
          if (_done case final done?) ...[
            Notice(
              '${shipmentsText(done.done)} on truck ${done.truckNumber}. '
              '${done.left} still need a truck.',
              kind: NoticeKind.success,
            ),
            gap,
          ],
          if (_error != null)
            LoadFailed(_error!, onRetry: _refresh)
          else if (work == null)
            const LoadingCards()
          else if (work.count == 0)
            const F1Empty(
              icon: F1Icons.fullTruck,
              title: 'Every shipment has a truck',
              body: 'New shipments from FLEET1 show here.',
            )
          else ...[
            if (work.pickups.length > 1) ...[
              F1ListHead('Pickup city', count: work.pickups.length),
              _CityPick(
                all: 'All cities',
                total: work.count,
                weightKg: work.weightKg,
                cities: work.pickups,
                chosen: _pickup,
                onChosen: (c) => _choose(pickup: c),
              ),
              gap,
            ],
            if (_cities.length > 1) ...[
              F1ListHead('From $_pickup to', count: _cities.length),
              _CityPick(
                all: 'All cities',
                total: _find(work.pickups, _pickup)!.count,
                weightKg: _find(work.pickups, _pickup)!.weightKg,
                cities: _cities,
                chosen: _to,
                onChosen: (c) => _choose(pickup: _pickup, to: c),
              ),
              gap,
            ],
            const F1ListHead('How many'),
            F1Field(
              label: 'Shipments for this truck',
              hint: _available > _most
                  ? 'Up to $_most at a time, of $_available. Oldest first.'
                  : 'Of $_available. Oldest first.',
              error: _count > min(_most, _available)
                  ? 'Choose up to ${min(_most, _available)}.'
                  : null,
              controller: _number,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              maxLength: 4,
              onChanged: _typed,
            ),
          ],
        ],
      ),
    );
  }

  Widget _bar() {
    final load = _load, truck = _truck;
    final tooMany = _count > min(_most, _available);
    final heavy = load != null && load.isTooHeavy;
    final needsRc = load != null && (load.needsRc || load.rcWaiting);
    final fits = heavy ? load.most ?? 0 : 0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        if (_loadError != null)
          Notice(
            messageOf(_loadError!),
            kind: NoticeKind.warning,
            actionLabel: 'Retry',
            onAction: _ask,
          )
        else if (needsRc)
          Notice(
            load.needsRc ? missingRcText(truck!) : rcWaitingText(truck!),
            kind: NoticeKind.error,
          )
        else if (heavy)
          Notice(
            '${overweightReason(truck!, load.weightKg + load.aheadKg, what: load.aheadCount > 0 ? 'With the shipments already waiting for it, the load is' : 'The load is')}'
            '${fits > 0 ? ' The oldest $fits fit.' : ''}',
            kind: NoticeKind.error,
            actionLabel: fits > 0 ? 'Take $fits' : weightRuleLabel,
            onAction: fits > 0
                ? () {
                    _number.text = '$fits';
                    _ask();
                  }
                : () => openWeightRule(context),
          )
        else if (load != null && !tooMany)
          Text(
            [
              kg(load.weightKg),
              if (load.aheadCount > 0) '${kg(load.aheadKg)} already waiting',
              if (load.capacityKg != null)
                'truck may carry ${kg(load.capacityKg!)}',
            ].join(' · '),
            textAlign: TextAlign.center,
            style: F1Text.sub,
          ),
        ListenableBuilder(
          listenable: _assign,
          builder: (_, _) {
            final (label, action) = switch (null) {
              _ when _count < 1 || tooMany => ('Choose how many', null),
              _ when truck == null => (
                'Choose a truck',
                _step == 1 ? null : () => setState(() => _step = 1),
              ),
              _ when needsRc || heavy => (
                heavy && fits > 0
                    ? 'Take fewer or another truck'
                    : 'Choose another truck',
                null,
              ),
              _ when _driver == null => (
                'Choose a driver',
                _step == 2 ? null : () => setState(() => _step = 2),
              ),
              _ => (
                'Assign ${shipmentsText(_count)}',
                load == null ? null : _submit,
              ),
            };
            return F1Button(label, loading: _assign.sending, onPressed: action);
          },
        ),
      ],
    );
  }
}

/// All cities, or one of them, with what waits there.
class _CityPick extends StatefulWidget {
  final String all;
  final int total;
  final double weightKg;
  final List<CityWork> cities;
  final String? chosen;
  final ValueChanged<String?> onChosen;
  const _CityPick({
    required this.all,
    required this.total,
    required this.weightKg,
    required this.cities,
    required this.chosen,
    required this.onChosen,
  });

  @override
  State<_CityPick> createState() => _CityPickState();
}

class _CityPickState extends State<_CityPick> {
  String _search = '';

  Widget _row(String? city, String title, int count, double weightKg) =>
      Semantics(
        selected: city == widget.chosen,
        child: F1Row(
          title: title,
          sub: '${shipmentsText(count)} · ${kg(weightKg)}',
          trailing: F1Radio(selected: city == widget.chosen),
          onTap: () => widget.onChosen(city),
        ),
      );

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 12,
    children: [
      if (widget.cities.length > kRows)
        F1Search(
          placeholder: 'City',
          onChanged: (text) =>
              setState(() => _search = text.trim().toLowerCase()),
        ),
      Pages(
        items: [
          for (final c in widget.cities)
            if (c.city.toLowerCase().contains(_search)) c,
        ],
        of: _search,
        builder: (cities) => F1Panel(
          padding: EdgeInsets.zero,
          zones: [
            _row(null, widget.all, widget.total, widget.weightKg),
            for (final c in cities) _row(c.city, c.city, c.count, c.weightKg),
          ],
        ),
      ),
    ],
  );
}
