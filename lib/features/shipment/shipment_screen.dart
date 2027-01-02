import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/data/partner_exception.dart';
import '../../core/models/account.dart';
import '../../core/models/fleet.dart';
import '../../core/models/shipment.dart';
import '../../core/models/weight_limits.dart';
import '../../core/state/app_scope.dart';
import '../../core/state/send_action.dart';
import '../../design/design.dart';
import '../../shared/actions.dart';
import '../../shared/widgets/fresh_when_seen.dart';
import '../../shared/widgets/partner_widgets.dart';
import '../driver/failed_delivery.dart';
import '../driver/location_card.dart';
import '../support/support_screens.dart';
import 'status_sheet.dart';

/// One shipment, for both roles. Only the actions at the bottom differ.
class ShipmentScreen extends StatefulWidget {
  final String id;
  const ShipmentScreen({super.key, required this.id});

  @override
  State<ShipmentScreen> createState() => _ShipmentScreenState();
}

class _ShipmentScreenState extends State<ShipmentScreen>
    with FreshWhenSeen<ShipmentScreen> {
  @override
  void refresh() => _load();

  late final _app = AppScope.of(context);
  late final PartnerRole _role = _app.session.account!.role;
  late Shipment? _shipment = _app.shipments[widget.id];
  final _pickup = SendAction(), _step = SendAction();
  TruckPosition? _position;
  Object? _error;
  int _loads = 0;
  int _waiting = 0;

  @override
  void initState() {
    super.initState();
    _app.scans.addListener(_onQueue);
    _load();
  }

  @override
  void dispose() {
    _app.scans.removeListener(_onQueue);
    _pickup.dispose();
    _step.dispose();
    super.dispose();
  }

  /// Waiting scans that finish sending change what the driver can do next.
  void _onQueue() {
    final waiting = [
      for (final stage in ScanStage.values)
        ..._app.scans.waitingFor(widget.id, stage),
    ].length;
    final finished = _waiting > 0 && waiting == 0;
    setState(() => _waiting = waiting);
    if (finished) _load();
  }

  Future<void> _load() async {
    final load = ++_loads;
    try {
      final s = await _app.repository.getShipment(widget.id);
      if (!mounted || load != _loads) return;
      _app.shipments.changed(s);
      setState(() {
        _shipment = s;
        _error = null;
      });
      final position = s.isFollowed
          ? await _app.repository.truckPosition(s.id)
          : null;
      if (mounted && load == _loads) setState(() => _position = position);
    } catch (e) {
      if (mounted && load == _loads) setState(() => _error = e);
    }
  }

  void _use(Shipment s) {
    _app.shipments.changed(s);
    setState(() => _shipment = s);
    _load();
  }

  Future<void> _go(String path) async {
    final prefix = _role == PartnerRole.driver ? '/d' : '/t';
    await context.push('$prefix/shipment/${widget.id}/$path');
    if (!mounted) return;
    setState(() => _shipment = _app.shipments[widget.id] ?? _shipment);
    await _load();
  }

  Future<void> _confirmPickup(Shipment s) async {
    final result = await attempt(
      context,
      () => _pickup.run(
        s.id,
        (key) => _app.repository.updateStatus(
          shipmentId: s.id,
          status: ShipmentStatus.pickedUp,
          city: s.pickup.city,
          note: '',
          key: key,
        ),
      ),
      onStale: _load,
    );
    if (result == null || !mounted) return;
    _use(result);
    await shareLocation(context, result);
  }

  /// Tells everyone that the truck sets off, then opens the road to the pickup.
  Future<void> _goToPickup(Shipment s) async {
    // A tap by mistake tells the customer of a later trip that the truck comes.
    if (!s.isDueBy(DateTime.now())) {
      final ok = await confirm(
        context,
        title: 'Start before the pickup date?',
        text:
            'This pickup is planned for ${formatDate(s.pickupDate!)}. If you '
            'start now, the customer is told that the truck is coming.',
        action: 'Start now',
      );
      if (!ok || !mounted) return;
    }
    final result = await _pickupTrip(s, reached: false);
    if (result == null || !mounted) return;
    if (!await shareLocation(context, result) || !mounted) return;
    await navigateTo(context, s.pickup);
  }

  Future<Shipment?> _pickupTrip(Shipment s, {required bool reached}) async {
    final result = await attempt(
      context,
      () => _step.run(
        '${s.id}|$reached',
        (key) => _app.repository.updatePickupTrip(
          shipmentId: s.id,
          reached: reached,
          key: key,
        ),
      ),
      onStale: _load,
    );
    if (result != null && mounted) _use(result);
    return result;
  }

  /// The goods are loaded: starts the trip and opens the road to the receiver.
  Future<void> _goToDestination(Shipment s) async {
    final result = await attempt(
      context,
      () => _step.run(
        '${s.id}|destination',
        (key) => _app.repository.updateStatus(
          shipmentId: s.id,
          status: ShipmentStatus.toReceiver,
          city: s.pickup.city,
          note: '',
          key: key,
        ),
      ),
      onStale: _load,
    );
    if (result == null || !mounted) return;
    _use(result);
    if (!await shareLocation(context, result) || !mounted) return;
    await navigateTo(context, s.receiver);
  }

  /// The customer hears that the goods come soon.
  Future<void> _startFinalStretch(Shipment s) async {
    final result = await attempt(
      context,
      () => _step.run(
        '${s.id}|final stretch|${s.history.length}',
        (key) => _app.repository.startFinalStretch(shipmentId: s.id, key: key),
      ),
      onStale: _load,
    );
    if (result != null && mounted) _use(result);
  }

  Future<void> _reportFailed(Shipment s) async {
    final report = s.status == ShipmentStatus.assigned
        ? reportFailedPickup
        : reportFailedDelivery;
    final result = await report(context, s);
    if (!mounted) return;
    result == null ? await _load() : _use(result);
  }

  Future<void> _changeStatus(Shipment s, ShipmentStatus to) async {
    final result = await showStatusSheet(context, s, to);
    if (!mounted) return;
    if (result == null) return _load();
    _use(result);
    if (_role == PartnerRole.driver) await shareLocation(context, result);
  }

  @override
  Widget build(BuildContext context) {
    final s = _shipment;
    return PartnerPage(
      title: 'Shipment details',
      bottom: s == null ? null : _actionBar(s),
      body: s == null
          ? _error == null
                ? const SingleChildScrollView(
                    padding: EdgeInsets.all(F1Space.gutter),
                    child: LoadingCards(heights: [220, 140, 140]),
                  )
                : LoadFailed(_error!, onRetry: _load)
          : RefreshIndicator(
              color: F1Colors.navy,
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
                children: _sections(s),
              ),
            ),
    );
  }

  List<Widget> _sections(Shipment s) {
    const gap = SizedBox(height: 12);
    final (road, _) = badgeOf(s);
    return [
      if (_error != null) ...[
        Notice(
          'Showing the last loaded details. ${messageOf(_error!)}',
          kind: NoticeKind.warning,
          actionLabel: 'Retry',
          onAction: _load,
        ),
        gap,
      ],
      F1Panel(
        padding: EdgeInsets.zero,
        zones: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                Row(
                  spacing: 12,
                  children: [
                    Expanded(child: Text(s.code, style: F1Text.name)),
                    F1AtMost(share: .5, child: ShipmentBadge(s)),
                  ],
                ),
                F1Steps(road, width: null, height: 6),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: _Path(from: s.pickup.city, to: s.receiver.city),
          ),
          F1Specs([
            ('Goods', s.goods),
            ('Packages', '${s.packages}'),
            if (s.weightKg != null) ('Weight', kg(s.weightKg!)),
          ]),
        ],
      ),
      gap,
      if (s.isFollowed) ...[
        _role == PartnerRole.driver && _app.location.available
            ? LocationCard(shipment: s)
            : _gps(),
        gap,
      ],
      if (s.status == ShipmentStatus.atHub) ...[
        const Notice(
          'At the hub. FLEET1 operations will choose the next transporter.',
        ),
        gap,
      ],
      if (s.needsTruck)
        const Notice('No truck or driver chosen yet.', kind: NoticeKind.warning)
      else
        _TruckCard(shipment: s, callable: _role == PartnerRole.manager),
      const SizedBox(height: 8),
      const F1ListHead('Pickup'),
      _PlaceCard(place: s.pickup),
      const SizedBox(height: 8),
      const F1ListHead('Delivery'),
      _PlaceCard(place: s.receiver),
      const SizedBox(height: 8),
      const F1ListHead('Packages'),
      Facts([
        ('Packing', '${s.packages} × ${s.packaging}'),
        if (s.pickupDate != null) ('Pickup date', formatDate(s.pickupDate!)),
        ('Scanned at pickup', '${s.pickedUpCount} of ${s.packages}'),
        ('Scanned at delivery', '${s.deliveredCount} of ${s.packages}'),
      ]),
      if (s.proof != null) ...[
        const SizedBox(height: 8),
        const F1ListHead('Delivery proof'),
        Facts([
          ('Received by', s.proof!.receivedBy),
          ('Packages delivered', '${s.proof!.packagesDelivered}'),
          if (s.proof!.remarks?.isNotEmpty == true)
            ('Remarks', s.proof!.remarks!),
        ]),
      ],
      if (s.history.isNotEmpty) ...[
        const SizedBox(height: 8),
        const F1ListHead('Track history'),
        F1Panel(
          zones: [
            F1Timeline([
              for (final (i, h) in s.history.indexed)
                (
                  time: formatTime(h.at),
                  date: formatDay(h.at),
                  title: h.status.label,
                  body: [
                    if (h.city?.isNotEmpty == true) h.city!,
                    if (h.note?.isNotEmpty == true) h.note!,
                  ].join(' · ').nullIfEmpty,
                  when: i == s.history.length - 1 && !s.status.isClosed
                      ? F1When.now
                      : F1When.done,
                ),
            ]),
          ],
        ),
      ],
      const SizedBox(height: 12),
      F1Button(
        'Report an issue',
        kind: F1ButtonKind.ghost,
        onPressed: () => reportShipmentIssue(
          context,
          _role == PartnerRole.driver ? '/d' : '/t',
          id: s.id,
          code: s.code,
          status: s.status.id,
        ),
      ),
    ];
  }

  /// The truck's GPS device, or the driver's phone, as the server heard it.
  Widget _gps() {
    final p = _position;
    if (p == null) {
      return const Notice('Truck location: no report yet.');
    }
    final age = DateTime.now().difference(p.recordedAt);
    final ago = age.inMinutes < 1
        ? 'just now'
        : age.inHours < 1
        ? '${age.inMinutes} min ago'
        : '${age.inHours} h ago';
    return age.inMinutes >= 30
        ? Notice(
            'Truck location is quiet. Last report $ago.',
            kind: NoticeKind.warning,
          )
        : Notice(
            'Truck location is reporting. Last report $ago.',
            kind: NoticeKind.success,
          );
  }

  Widget? _actionBar(Shipment s) {
    final buttons = _role == PartnerRole.driver
        ? _driverActions(s)
        : _managerActions(s);
    if (buttons.isEmpty) return null;
    return F1ActionBar(
      action: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: buttons,
      ),
    );
  }

  List<Widget> _managerActions(Shipment s) => [
    if (s.needsTruck)
      F1Button.go('Choose truck and driver', onPressed: () => _go('assign'))
    else if (s.status.canAssignTruck)
      F1Button(
        'Change truck or driver',
        kind: F1ButtonKind.ghost,
        onPressed: () => _go('assign'),
      ),
    // The server refuses to move goods that have no truck and driver.
    if (!s.needsTruck) ..._statusButtons(s),
    if (s.status.isOnTruck)
      F1Link('Breakdown? Change truck or driver', onTap: () => _go('assign')),
  ];

  List<Widget> _driverActions(Shipment s) => switch (s.status) {
    ShipmentStatus.assigned when !_isAtPickup(s) => [
      s.pickupStartedAt == null
          ? _stepButton('Go to pickup', () => _goToPickup(s))
          : _stepButton(
              'I have reached the pickup',
              () => _pickupTrip(s, reached: true),
            ),
      s.pickupStartedAt == null
          ? F1Button(
              'I am already at the pickup',
              kind: F1ButtonKind.ghost,
              onPressed: () => _pickupTrip(s, reached: true),
            )
          : F1Button(
              'Open the map to the pickup',
              kind: F1ButtonKind.ghost,
              onPressed: () => navigateTo(context, s.pickup),
            ),
      if (s.pickupStartedAt != null)
        F1Link('Could not pick up', onTap: () => _reportFailed(s)),
    ],
    ShipmentStatus.assigned => [
      ..._scanThen(
        s,
        ScanStage.pickup,
        ListenableBuilder(
          listenable: _pickup,
          builder: (_, _) => F1Button(
            'Confirm pickup',
            loading: _pickup.sending,
            onPressed: () => _confirmPickup(s),
          ),
        ),
      ),
      F1Link('Could not pick up', onTap: () => _reportFailed(s)),
    ],
    ShipmentStatus.pickedUp => [
      _stepButton(
        stepLabel(ShipmentStatus.toReceiver),
        () => _goToDestination(s),
      ),
      F1Button(
        stepLabel(ShipmentStatus.toTransporter),
        kind: F1ButtonKind.ghost,
        onPressed: () => _changeStatus(s, ShipmentStatus.toTransporter),
      ),
    ],
    ShipmentStatus.toReceiver => [
      ..._scanThen(
        s,
        ScanStage.delivery,
        F1Button.go('Complete delivery', onPressed: () => _go('deliver')),
      ),
      if (s.outForDeliveryAt == null && s.deliveredCount == 0)
        ListenableBuilder(
          listenable: _step,
          builder: (_, _) => F1Button(
            'Out for delivery',
            kind: F1ButtonKind.ghost,
            loading: _step.sending,
            onPressed: () => _startFinalStretch(s),
          ),
        ),
      if (s.deliveredCount == 0)
        F1Button(
          'Open the map to the destination',
          kind: F1ButtonKind.ghost,
          onPressed: () => navigateTo(context, s.receiver),
        ),
      F1Link('Could not deliver', onTap: () => _reportFailed(s)),
    ],
    _ => _statusButtons(s),
  };

  bool _isAtPickup(Shipment s) =>
      s.isAtPickup || _app.scans.waitingFor(s.id, ScanStage.pickup).isNotEmpty;

  Widget _stepButton(String label, VoidCallback onPressed) => ListenableBuilder(
    listenable: _step,
    builder: (_, _) =>
        F1Button(label, loading: _step.sending, onPressed: onPressed),
  );

  /// Scanning first; the next step appears once the server has every scan.
  List<Widget> _scanThen(Shipment s, ScanStage stage, Widget next) {
    final done = s.scannedCount(stage);
    final waiting = _app.scans.waitingFor(s.id, stage).length;
    return [
      if (waiting > 0)
        Notice(
          '$waiting scan${waiting == 1 ? '' : 's'} waiting to send',
          kind: NoticeKind.warning,
          actionLabel: 'Send now',
          onAction: _app.scans.flush,
        ),
      if (done >= s.packages)
        next
      else
        F1Button.go(
          'Scan packages at ${stage.label.toLowerCase()} '
          '($done of ${s.packages})',
          onPressed: () => _go('scan/${stage.id}'),
        ),
    ];
  }

  List<Widget> _statusButtons(Shipment s) => [
    for (final (i, to) in s.status.nextFor(_role).indexed)
      i == 0
          ? F1Button.go(stepLabel(to), onPressed: () => _changeStatus(s, to))
          : F1Button(
              stepLabel(to),
              kind: F1ButtonKind.ghost,
              onPressed: () => _changeStatus(s, to),
            ),
  ];
}

extension on String {
  String? get nullIfEmpty => isEmpty ? null : this;
}

/// The two cities, one under the other, joined by a line.
class _Path extends StatelessWidget {
  final String from, to;
  const _Path({required this.from, required this.to});

  @override
  Widget build(BuildContext context) {
    Widget stop(String city, String what) => Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      spacing: 12,
      children: [
        Expanded(
          child: Text(city, style: F1Text.title.copyWith(height: 26 / 22)),
        ),
        F1AtMost(share: .35, child: Text(what, style: F1Text.sub)),
      ],
    );
    // To the middle of the first and the last line of text.
    final inset = MediaQuery.textScalerOf(context).scale(13) - 5;
    return Stack(
      children: [
        Positioned(
          left: 0,
          top: inset,
          bottom: inset,
          width: 10,
          child: const F1RouteLine(),
        ),
        Padding(
          padding: const EdgeInsets.only(left: 26),
          child: Column(
            spacing: 16,
            children: [stop(from, 'Pickup'), stop(to, 'Delivery')],
          ),
        ),
      ],
    );
  }
}

/// Who carries it, with a button to call the driver.
class _TruckCard extends StatelessWidget {
  final Shipment shipment;
  final bool callable;
  const _TruckCard({required this.shipment, required this.callable});

  @override
  Widget build(BuildContext context) {
    final s = shipment;
    final name = s.driverName ?? 'Driver chosen';
    return AppCard(
      padding: const EdgeInsets.all(12),
      child: Row(
        spacing: 12,
        children: [
          F1Avatar(name, size: 44, navy: true),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                Text(name, style: F1Text.name),
                s.truckNumber == null
                    ? Text('Truck not chosen', style: F1Text.sub)
                    : F1Plate(s.truckNumber!),
              ],
            ),
          ),
          if (callable && s.driverPhone != null)
            F1IconButton(
              F1Icons.phone,
              label: 'Call driver',
              filled: F1Colors.navyTint,
              onTap: () => callPhone(context, s.driverPhone!),
            ),
        ],
      ),
    );
  }
}

class _PlaceCard extends StatelessWidget {
  final Place place;
  const _PlaceCard({required this.place});

  @override
  Widget build(BuildContext context) {
    final navigate = F1Button(
      'Navigate',
      kind: F1ButtonKind.soft,
      small: true,
      onPressed: () => navigateTo(context, place),
    );
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(place.name, style: F1Text.name),
          const SizedBox(height: 2),
          Text(
            place.fullAddress,
            style: F1Text.body.copyWith(color: F1Colors.ink2),
          ),
          if (place.details?.isNotEmpty == true) ...[
            const SizedBox(height: 8),
            Text(place.details!, style: F1Text.body),
          ],
          const SizedBox(height: 12),
          if (place.phone.isEmpty)
            navigate
          else
            ButtonPair(
              first: F1Button(
                'Call',
                kind: F1ButtonKind.soft,
                small: true,
                onPressed: () => callPhone(context, place.phone),
              ),
              second: navigate,
            ),
        ],
      ),
    );
  }
}
