import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../core/data/partner_exception.dart';
import '../../core/models/account.dart';
import '../../core/models/fleet.dart';
import '../../core/models/shipment.dart';
import '../../core/state/app_scope.dart';
import '../../core/state/send_action.dart';
import '../../core/theme/inter.dart';
import '../../shared/actions.dart';
import '../../shared/widgets/partner_widgets.dart';
import 'status_sheet.dart';

/// One shipment, for both roles. Only the actions at the bottom differ.
class ShipmentScreen extends StatefulWidget {
  final String id;
  const ShipmentScreen({super.key, required this.id});

  @override
  State<ShipmentScreen> createState() => _ShipmentScreenState();
}

class _ShipmentScreenState extends State<ShipmentScreen> {
  late final _app = AppScope.of(context);
  late final PartnerRole _role = _app.session.account!.role;
  late Shipment? _shipment = _app.shipments[widget.id];
  final _pickup = SendAction();
  TruckPosition? _position;
  Object? _error;
  int _loads = 0;
  int _waiting = 0;

  @override
  void initState() {
    super.initState();
    _app.scans.addListener(_onQueue);
    _app.resumed.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    _app.scans.removeListener(_onQueue);
    _app.resumed.removeListener(_load);
    _pickup.dispose();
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
      final position = s.status.isOnTruck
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
    if (result != null && mounted) _use(result);
  }

  Future<void> _changeStatus(Shipment s, ShipmentStatus to) async {
    final result = await showStatusSheet(context, s, to);
    if (!mounted) return;
    result == null ? await _load() : _use(result);
  }

  @override
  Widget build(BuildContext context) {
    final s = _shipment;
    return Scaffold(
      appBar: AppBar(title: Text(s?.code ?? 'Shipment')),
      body: s == null
          ? _error == null
                ? const Center(child: CircularProgressIndicator())
                : CenterMessage(
                    icon: Icons.cloud_off_rounded,
                    title: 'Could not load',
                    text: messageOf(_error!),
                    onRetry: _load,
                  )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: _sections(s),
              ),
            ),
      bottomNavigationBar: s == null ? null : _actionBar(s),
    );
  }

  List<Widget> _sections(Shipment s) {
    const gap = SizedBox(height: 20);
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
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 8,
        children: [
          Text(
            s.route,
            style: inter(fontSize: 20, fontWeight: FontWeight.w800),
          ),
          StatusBadge.of(s),
        ],
      ),
      gap,
      if (s.status.isOnTruck) ...[_gps(), gap],
      if (s.status == ShipmentStatus.atHub) ...[
        const Notice(
          'At the hub. FLEET1 operations will choose the next transporter.',
        ),
        gap,
      ],
      const SectionLabel('Pickup'),
      _PlaceCard(place: s.pickup, note: s.instructions),
      gap,
      const SectionLabel('Delivery'),
      _PlaceCard(place: s.receiver),
      gap,
      const SectionLabel('Goods'),
      AppCard(
        child: Column(
          children: [
            InfoRow('Goods', s.goods),
            InfoRow('Packages', '${s.packages} × ${s.packaging}'),
            if (s.weightKg != null)
              InfoRow('Total weight', '${s.weightKg!.round()} kg'),
            if (s.pickupDate != null)
              InfoRow('Pickup date', formatDate(s.pickupDate!)),
            InfoRow('Scanned at pickup', '${s.pickedUpCount} of ${s.packages}'),
            InfoRow(
              'Scanned at delivery',
              '${s.deliveredCount} of ${s.packages}',
            ),
          ],
        ),
      ),
      gap,
      const SectionLabel('Truck and driver'),
      s.needsTruck
          ? const Notice(
              'No truck or driver chosen yet.',
              kind: NoticeKind.warning,
            )
          : AppCard(
              child: Column(
                children: [
                  InfoRow('Truck', s.truckNumber ?? 'Not chosen'),
                  InfoRow('Driver', s.driverName ?? 'Chosen'),
                  if (_role == PartnerRole.manager && s.driverPhone != null)
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        icon: const Icon(Icons.call_rounded, size: 18),
                        label: const Text('Call driver'),
                        onPressed: () => callPhone(context, s.driverPhone!),
                      ),
                    ),
                ],
              ),
            ),
      if (s.proof != null) ...[
        gap,
        const SectionLabel('Delivery proof'),
        AppCard(
          child: Column(
            children: [
              InfoRow('Received by', s.proof!.receivedBy),
              InfoRow('Packages delivered', '${s.proof!.packagesDelivered}'),
              if (s.proof!.remarks?.isNotEmpty == true)
                InfoRow('Remarks', s.proof!.remarks!),
            ],
          ),
        ),
      ],
      if (s.history.isNotEmpty) ...[
        gap,
        const SectionLabel('History'),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final h in s.history.reversed)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Icon(
                          Icons.circle,
                          size: 10,
                          color: statusColor(h.status),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              h.status.label,
                              style: inter(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              [
                                formatDateTime(h.at),
                                if (h.city?.isNotEmpty == true) h.city!,
                                if (h.note?.isNotEmpty == true) h.note!,
                              ].join(' · '),
                              style: inter(
                                fontSize: 13,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    ];
  }

  /// The truck's own GPS device, reported by the server.
  Widget _gps() {
    final p = _position;
    if (p == null) {
      return const Notice('Truck GPS: no report from the device yet.');
    }
    final age = DateTime.now().difference(p.recordedAt);
    final ago = age.inMinutes < 1
        ? 'just now'
        : age.inHours < 1
        ? '${age.inMinutes} min ago'
        : '${age.inHours} h ago';
    return age.inMinutes >= 30
        ? Notice(
            'Truck GPS device is quiet. Last report $ago.',
            kind: NoticeKind.warning,
          )
        : Notice(
            'Truck GPS is reporting. Last report $ago.',
            kind: NoticeKind.success,
          );
  }

  Widget? _actionBar(Shipment s) {
    final buttons = _role == PartnerRole.driver
        ? _driverActions(s)
        : _managerActions(s);
    if (buttons.isEmpty) return null;
    return Material(
      color: AppColors.white,
      child: SafeArea(
        minimum: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, b) in buttons.indexed) ...[
              if (i > 0) const SizedBox(height: 10),
              b,
            ],
          ],
        ),
      ),
    );
  }

  List<Widget> _managerActions(Shipment s) => [
    if (s.needsTruck)
      PrimaryButton(
        label: 'Choose truck and driver',
        icon: Icons.local_shipping_rounded,
        onPressed: () => _go('assign'),
      )
    else if (s.status.canAssignTruck)
      OutlinedButton(
        onPressed: () => _go('assign'),
        child: const Text('Change truck or driver'),
      ),
    // The server refuses to move goods that have no truck and driver.
    if (!s.needsTruck) ..._statusButtons(s),
  ];

  List<Widget> _driverActions(Shipment s) => switch (s.status) {
    ShipmentStatus.assigned => _scanThen(
      s,
      ScanStage.pickup,
      ListenableBuilder(
        listenable: _pickup,
        builder: (_, _) => PrimaryButton(
          label: 'Confirm pickup',
          icon: Icons.check_rounded,
          loading: _pickup.sending,
          onPressed: () => _confirmPickup(s),
        ),
      ),
    ),
    ShipmentStatus.toReceiver => _scanThen(
      s,
      ScanStage.delivery,
      PrimaryButton(
        label: 'Complete delivery',
        icon: Icons.verified_rounded,
        onPressed: () => _go('deliver'),
      ),
    ),
    _ => _statusButtons(s),
  };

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
        PrimaryButton(
          label:
              'Scan packages at ${stage.label.toLowerCase()} '
              '($done of ${s.packages})',
          icon: Icons.qr_code_scanner_rounded,
          onPressed: () => _go('scan/${stage.id}'),
        ),
    ];
  }

  List<Widget> _statusButtons(Shipment s) => [
    for (final (i, to) in s.status.nextFor(_role).indexed)
      i == 0
          ? PrimaryButton(
              label: stepLabel(to),
              onPressed: () => _changeStatus(s, to),
            )
          : OutlinedButton(
              onPressed: () => _changeStatus(s, to),
              child: Text(stepLabel(to)),
            ),
  ];
}

class _PlaceCard extends StatelessWidget {
  final Place place;
  final String? note;
  const _PlaceCard({required this.place, this.note});

  @override
  Widget build(BuildContext context) => AppCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          place.name,
          style: inter(fontSize: 15, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          place.fullAddress,
          style: inter(
            fontSize: 14,
            height: 1.4,
            color: AppColors.textSecondary,
          ),
        ),
        if (note?.isNotEmpty == true) ...[
          const SizedBox(height: 6),
          Text(note!, style: inter(fontSize: 13, height: 1.4)),
        ],
        const SizedBox(height: 12),
        Row(
          children: [
            if (place.phone.isNotEmpty) ...[
              Expanded(
                child: _PlaceButton(
                  icon: Icons.call_rounded,
                  label: 'Call',
                  onPressed: () => callPhone(context, place.phone),
                ),
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: _PlaceButton(
                icon: Icons.directions_rounded,
                label: 'Navigate',
                onPressed: () => navigateTo(context, place),
              ),
            ),
          ],
        ),
      ],
    ),
  );
}

class _PlaceButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  const _PlaceButton({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    icon: Icon(icon, size: 18),
    label: Text(label),
    onPressed: onPressed,
    style: OutlinedButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      textStyle: inter(fontSize: 14, fontWeight: FontWeight.w600),
    ),
  );
}
