import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../core/data/partner_exception.dart';
import '../../core/models/fleet.dart';
import '../../core/models/shipment.dart';
import '../../core/state/app_scope.dart';
import '../../core/theme/inter.dart';
import '../../shared/widgets/partner_widgets.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final _app = AppScope.of(context);
  DashboardSummary? _summary;
  List<Shipment> _recent = [];
  Object? _error;
  int _load = 0;

  @override
  void initState() {
    super.initState();
    _app.shipments.addListener(_onChanged);
    _app.resumed.addListener(_refresh);
    _refresh();
  }

  @override
  void dispose() {
    _app.shipments.removeListener(_onChanged);
    _app.resumed.removeListener(_refresh);
    super.dispose();
  }

  /// Counts are asked for again only when a shipment really moved on.
  void _onChanged() {
    final s = _app.shipments.lastChanged;
    final shown = _recent.where((r) => r.id == s?.id).firstOrNull;
    if (shown != null &&
        shown.status == s!.status &&
        shown.truckId == s.truckId &&
        shown.driverId == s.driverId) {
      return;
    }
    _refresh();
  }

  Future<void> _refresh() async {
    final load = ++_load;
    try {
      final (summary, recent) = await (
        _app.repository.dashboardSummary(),
        _app.repository.listShipments(group: ShipmentGroup.active),
      ).wait;
      if (!mounted || load != _load) return;
      setState(() {
        _summary = summary;
        _recent = recent.take(5).toList();
        _error = null;
      });
    } on ParallelWaitError catch (e) {
      final (first, second) = e.errors as (AsyncError?, AsyncError?);
      if (!mounted || load != _load) return;
      setState(() => _error = (first ?? second)!.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final account = _app.session.account;
    final s = _summary;
    return Scaffold(
      appBar: AppBar(title: Text(account?.organisationName ?? '')),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              'Hello, ${account?.name.split(' ').first ?? ''}',
              style: inter(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: AppColors.primaryNavy,
              ),
            ),
            const SizedBox(height: 14),
            const SampleNotice(),
            if (_error != null) ...[
              Notice(
                messageOf(_error!),
                kind: NoticeKind.warning,
                actionLabel: 'Retry',
                onAction: _refresh,
              ),
              const SizedBox(height: 16),
            ],
            if (s == null && _error == null)
              const Padding(
                padding: EdgeInsets.all(48),
                child: Center(child: CircularProgressIndicator()),
              ),
            if (s != null) ...[
              _row(
                _Count('Need a truck', s.needsTruck, Icons.assignment_late),
                _Count('Active', s.active, Icons.inventory_2_rounded),
              ),
              const SizedBox(height: 12),
              _row(
                _Count('In transit', s.inTransit, Icons.local_shipping_rounded),
                _Count('Delivered', s.delivered, Icons.check_circle_rounded),
              ),
              const SizedBox(height: 24),
              Row(
                children: [
                  const Expanded(child: SectionLabel('Newest active')),
                  TextButton(
                    onPressed: () => context.go('/t/assignments'),
                    child: const Text('See all'),
                  ),
                ],
              ),
              if (_recent.isEmpty)
                const CenterMessage(
                  icon: Icons.inbox_rounded,
                  title: 'No active assignments',
                  text: 'FLEET1 operations will send shipments here.',
                ),
              for (final shipment in _recent)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: ShipmentCard(
                    shipment: shipment,
                    onTap: () => context.push('/t/shipment/${shipment.id}'),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _row(Widget a, Widget b) => IntrinsicHeight(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: a),
        const SizedBox(width: 12),
        Expanded(child: b),
      ],
    ),
  );
}

class _Count extends StatelessWidget {
  final String label;
  final int value;
  final IconData icon;
  const _Count(this.label, this.value, this.icon);

  @override
  Widget build(BuildContext context) => AppCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 22, color: AppColors.primaryNavy),
        const SizedBox(height: 10),
        Text('$value', style: inter(fontSize: 26, fontWeight: FontWeight.w800)),
        Text(label, style: inter(fontSize: 13, color: AppColors.textSecondary)),
      ],
    ),
  );
}
