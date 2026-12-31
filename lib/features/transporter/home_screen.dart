import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../core/data/partner_exception.dart';
import '../../core/models/fleet.dart';
import '../../core/models/many.dart';
import '../../core/models/shipment.dart';
import '../../core/state/app_scope.dart';
import '../../design/design.dart';
import '../../shared/widgets/fresh_when_seen.dart';
import '../../shared/widgets/notifications_off.dart';
import '../../shared/widgets/partner_widgets.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with FreshWhenSeen<HomeScreen> {
  @override
  void refresh() => _refresh();

  late final _app = AppScope.of(context);
  DashboardSummary? _summary;
  FleetCounts? _trucks;

  /// The newest active shipments, one page.
  List<Shipment> _active = [];
  Object? _error;
  int _load = 0;

  @override
  void initState() {
    super.initState();
    _app.shipments.addListener(_onChanged);
    _app.fleetVersion.addListener(_countTrucks);
    _refresh();
  }

  @override
  void dispose() {
    _app.shipments.removeListener(_onChanged);
    _app.fleetVersion.removeListener(_countTrucks);
    super.dispose();
  }

  /// Counts are asked for again only when a shipment really moved on.
  void _onChanged() {
    final s = _app.shipments.lastChanged;
    final shown = _active.where((r) => r.id == s?.id).firstOrNull;
    if (shown != null &&
        shown.status == s!.status &&
        shown.truckId == s.truckId &&
        shown.driverId == s.driverId) {
      return;
    }
    _refresh();
  }

  /// Only an extra at the end of the page: without an answer it stays as it was.
  Future<void> _countTrucks() async {
    try {
      final trucks = await _app.repository.truckCounts();
      if (mounted) setState(() => _trucks = trucks);
    } on PartnerException {
      return;
    }
  }

  Future<void> _refresh() async {
    final load = ++_load;
    _countTrucks();
    _app.session.refresh().then((_) {
      if (mounted) setState(() {});
    });
    try {
      final (summary, active) = await (
        _app.repository.dashboardSummary(),
        _app.repository.listShipments(group: ShipmentGroup.active),
      ).wait;
      if (!mounted || load != _load) return;
      setState(() {
        _summary = summary;
        _active = active;
        _error = null;
      });
    } on ParallelWaitError catch (e) {
      final (first, second) = e.errors as (AsyncError?, AsyncError?);
      if (!mounted || load != _load) return;
      setState(() => _error = (first ?? second)!.error);
    }
  }

  void _open(Shipment s) => context.push('/t/shipment/${s.id}');

  void _assign(Shipment s) {
    // The next page reads the weight from here.
    _app.shipments.remember(s);
    context.push('/t/shipment/${s.id}/assign');
  }

  static String get _greeting {
    final hour = DateTime.now().hour;
    return hour < 12
        ? 'Good morning'
        : hour < 17
        ? 'Good afternoon'
        : 'Good evening';
  }

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.light,
    child: Scaffold(
      backgroundColor: F1Colors.background,
      body: Column(
        children: [
          // Behind the status bar, also when the page is scrolled.
          Container(
            height: MediaQuery.paddingOf(context).top,
            color: F1Colors.navy,
          ),
          Expanded(
            child: MediaQuery.removePadding(
              context: context,
              removeTop: true,
              child: RefreshIndicator(
                color: F1Colors.navy,
                onRefresh: _refresh,
                child: ListView(
                  padding: EdgeInsets.zero,
                  children: [
                    _header(),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: _body(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _header() {
    final account = _app.session.account;
    final name = account?.name.split(' ').first ?? '';
    return F1Header(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: F1Space.gutter),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const F1Logo(),
                F1Avatar(
                  account?.name ?? '',
                  onTap: () => context.go('/t/profile'),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              name.isEmpty ? _greeting : '$_greeting, $name',
              style: F1Text.sub.copyWith(color: F1Colors.onNavy),
            ),
            Semantics(
              header: true,
              child: Text(
                account?.organisationName ?? '',
                style: F1Text.claim.copyWith(color: F1Colors.onNavy),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _body() {
    final s = _summary;
    const gap = SizedBox(height: 16);
    final waiting = [..._active.where((x) => x.needsTruck).take(3)];
    final running = [..._active.where((x) => !x.needsTruck).take(5)];
    return [
      const SampleNotice(),
      const NotificationsOffNotice(),
      if (_error != null) ...[
        Notice(
          messageOf(_error!),
          kind: NoticeKind.warning,
          actionLabel: 'Retry',
          onAction: _refresh,
        ),
        gap,
      ],
      if (s == null && _error == null)
        const LoadingCards(heights: [170, 90, 170]),
      if (s != null) ...[
        if (waiting.isNotEmpty) ...[
          F1ListHead(
            'Needs a truck',
            count: s.needsTruck,
            link: s.needsTruck > waiting.length ? 'See all' : null,
            onLink: () => context.go('/t/assignments'),
          ),
          if (s.needsTruck > 1) ...[
            AppCard(
              onTap: () => context.push('/t/assign'),
              child: Row(
                spacing: 12,
                children: [
                  const F1Icon(F1Icons.fullTruck, color: F1Colors.navy),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('One truck for many', style: F1Text.name),
                        Text(
                          '${shipmentsText(s.needsTruck)} without a truck',
                          style: F1Text.sub,
                        ),
                      ],
                    ),
                  ),
                  const F1Icon(F1Icons.chevron, size: 18, color: F1Colors.ink3),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          for (final x in waiting)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: ShipmentCard(
                shipment: x,
                onTap: () => _open(x),
                foot: F1Button.go(
                  'Choose truck and driver',
                  onPressed: () => _assign(x),
                ),
              ),
            ),
          const SizedBox(height: 4),
        ],
        const F1ListHead('Your loads'),
        _Counts([
          ('Need a truck', s.needsTruck),
          ('Active', s.active),
          ('In transit', s.inTransit),
          ('Delivered', s.delivered),
        ]),
        gap,
        F1ListHead(
          'Newest active',
          link: 'See all',
          onLink: () => context.go('/t/assignments'),
        ),
        if (running.isEmpty)
          F1Empty(
            icon: F1Icons.shipments,
            title: _active.isEmpty ? 'No active assignments' : 'None moving',
            body: _active.isEmpty
                ? 'FLEET1 operations will send shipments here.'
                : 'Choose a truck and driver to start.',
          ),
        for (final x in running)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: ShipmentCard(
              shipment: x,
              onTap: () => _open(x),
              middle: _MiniRoad(badgeOf(x).$1),
            ),
          ),
        if (_trucks case final trucks?) _FleetUse(trucks),
      ],
    ];
  }
}

/// Totals from the server, side by side. Two by two with large letters.
class _Counts extends StatelessWidget {
  final List<(String, int)> items;
  const _Counts(this.items);

  @override
  Widget build(BuildContext context) {
    final large = MediaQuery.textScalerOf(context).scale(12) > 15;
    Widget row(List<(String, int)> part) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (label, n) in part)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 14),
              child: MergeSemantics(
                child: Column(
                  children: [
                    Text(
                      '$n',
                      style: F1Text.title.copyWith(
                        fontFeatures: F1Text.tabular,
                      ),
                    ),
                    Text(
                      label,
                      textAlign: TextAlign.center,
                      style: F1Text.fine.copyWith(color: F1Colors.ink2),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
    return F1Panel(
      padding: EdgeInsets.zero,
      zones: large
          ? [row(items.sublist(0, 2)), row(items.sublist(2))]
          : [row(items)],
    );
  }
}

/// A lorry on a line, as far along as the shipment is.
class _MiniRoad extends StatelessWidget {
  final F1Status status;
  const _MiniRoad(this.status);

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(28, 8, 28, 4),
      child: SizedBox(
        height: 36,
        child: LayoutBuilder(
          builder: (context, box) {
            final at = box.maxWidth * status.stage.clamp(0, 4) / 4;
            Widget line(double width, Color color) => Positioned(
              left: 0,
              bottom: 0,
              width: width,
              height: 4,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: F1Radius.pill,
                ),
              ),
            );
            return Stack(
              clipBehavior: Clip.none,
              children: [
                line(box.maxWidth, F1Colors.line),
                line(at, F1Colors.amber),
                Positioned(left: at - 28, bottom: 1, child: const F1Rig()),
              ],
            );
          },
        ),
      ),
    ),
  );
}

/// "3 of 5 trucks on a trip", with a bar.
class _FleetUse extends StatelessWidget {
  final FleetCounts trucks;
  const _FleetUse(this.trucks);

  @override
  Widget build(BuildContext context) {
    final all = trucks[FleetUse.all], busy = trucks[FleetUse.busy];
    if (all == 0) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        F1ListHead(
          'Trucks in use',
          link: 'All trucks',
          onLink: () => context.go('/t/fleet'),
        ),
        AppCard(
          child: Column(
            spacing: 8,
            children: [
              Row(
                spacing: 12,
                children: [
                  Expanded(
                    child: Text(
                      '$busy of $all trucks on a trip',
                      style: F1Text.name,
                    ),
                  ),
                  F1AtMost(
                    share: .3,
                    child: Text('${all - busy} free', style: F1Text.sub),
                  ),
                ],
              ),
              ExcludeSemantics(child: F1Meter(busy / all)),
            ],
          ),
        ),
      ],
    );
  }
}
