import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/models/fleet.dart';
import '../../core/models/weight_limits.dart';
import '../../core/state/app_scope.dart';
import '../../core/state/send_action.dart';
import '../../design/design.dart';
import '../../shared/actions.dart';
import '../../shared/widgets/partner_widgets.dart';
import 'fleet_screen.dart';

/// The manager chooses a truck and a driver, then sends both in one request.
class AssignScreen extends StatefulWidget {
  final String shipmentId;
  const AssignScreen({super.key, required this.shipmentId});

  @override
  State<AssignScreen> createState() => _AssignScreenState();
}

class _AssignScreenState extends State<AssignScreen> {
  final _assign = SendAction();
  Truck? _truck;
  Driver? _driver;

  /// 0 shows the trucks, 1 the drivers.
  int _step = 0;

  @override
  void dispose() {
    _assign.dispose();
    super.dispose();
  }

  static String _unfinished(int n) =>
      '$n unfinished shipment${n == 1 ? '' : 's'}.';

  Future<void> _submit() async {
    final app = AppScope.of(context);
    final truck = _truck!, driver = _driver!;
    // This shipment's own truck and driver do not count as other work.
    final now = app.shipments[widget.shipmentId];
    final onRoad = now?.status.isOnTruck ?? false;
    if (onRoad) {
      final ok = await confirm(
        context,
        title: 'Change on the road?',
        text:
            'Everything now on ${now?.truckNumber ?? 'the truck'} goes on with '
            '${truck.number} and ${driver.name}. The customers are told.\n\n'
            'If the goods have an e-way bill, update the truck number in it '
            'before the truck moves.',
        action: 'Yes, change',
      );
      if (!ok || !mounted) return;
    }
    final truckTrips = truck.activeTrips - (now?.truckId == truck.id ? 1 : 0);
    final driverTrips =
        driver.activeTrips - (now?.driverId == driver.id ? 1 : 0);
    if (!onRoad && (truckTrips > 0 || driverTrips > 0)) {
      final ok = await confirm(
        context,
        title: 'Already has shipments',
        text: [
          if (truckTrips > 0) '${truck.number}: ${_unfinished(truckTrips)}',
          if (driverTrips > 0) '${driver.name}: ${_unfinished(driverTrips)}',
          'Part loads may share a truck. Assign this one too?',
        ].join('\n\n'),
        action: 'Assign anyway',
      );
      if (!ok || !mounted) return;
    }
    final result = await attempt(
      context,
      () => _assign.run(
        '${widget.shipmentId}|${truck.id}|${driver.id}',
        (key) =>
            (onRoad ? app.repository.changeLoad : app.repository.assignTruck)(
              shipmentId: widget.shipmentId,
              truckId: truck.id,
              driverId: driver.id,
              key: key,
            ),
      ),
      onStale: () async {
        if (mounted) context.pop();
      },
    );
    if (result == null || !mounted) return;
    app.shipments.changed(result);
    app.fleetVersion.value++;
    showMessage(context, '${truck.number} and ${driver.name} assigned');
    context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final weight = AppScope.of(context).shipments[widget.shipmentId]?.weightKg;
    final truck = _truck;
    final tooHeavy = truck == null || weight == null
        ? null
        : overweightReason(truck, weight);
    final refusal = truck != null && !truck.hasRcWeights
        ? missingRcText(truck)
        : tooHeavy;
    return PartnerPage(
      title: 'Choose truck and driver',
      header: Padding(
        padding: const EdgeInsets.symmetric(horizontal: F1Space.gutter),
        child: F1Segments(
          labels: [_truck?.number ?? '1. Truck', _driver?.name ?? '2. Driver'],
          index: _step,
          onChanged: (i) => setState(() => _step = i),
        ),
      ),
      body: IndexedStack(
        index: _step,
        children: [
          TruckList(
            selectedId: _truck?.id,
            onSelect: (t) => setState(() {
              _truck = t;
              if (_driver == null) _step = 1;
            }),
          ),
          DriverList(
            selectedId: _driver?.id,
            onSelect: (d) => setState(() {
              _driver = d;
              if (_truck == null) _step = 0;
            }),
          ),
        ],
      ),
      bottom: F1ActionBar(
        action: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            if (refusal != null)
              Notice(
                refusal,
                kind: NoticeKind.error,
                actionLabel: tooHeavy == null ? null : weightRuleLabel,
                onAction: tooHeavy == null
                    ? null
                    : () => openWeightRule(context),
              )
            else if (truck != null && _driver != null)
              const Notice(carrierRisk, kind: NoticeKind.warning),
            ListenableBuilder(
              listenable: _assign,
              builder: (_, _) => F1Button(
                _truck == null
                    ? 'Choose a truck'
                    : refusal != null
                    ? 'Choose another truck'
                    : _driver == null
                    ? 'Choose a driver'
                    : 'Assign to this shipment',
                loading: _assign.sending,
                onPressed: _truck == null || _driver == null || refusal != null
                    ? null
                    : _submit,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
