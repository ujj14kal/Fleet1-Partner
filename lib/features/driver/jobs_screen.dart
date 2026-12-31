import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/models/shipment.dart';
import '../../core/state/app_scope.dart';
import '../../shared/widgets/notifications_off.dart';
import '../../shared/widgets/partner_widgets.dart';
import '../../shared/widgets/shipment_list.dart';
import 'location_card.dart';
import 'pickup_screen.dart';
import 'waiting_scans.dart';

class JobsScreen extends StatelessWidget {
  const JobsScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    body: ShipmentList(
      title: 'My jobs',
      groups: const [
        ShipmentGroup.active,
        ShipmentGroup.delivered,
        ShipmentGroup.cancelled,
      ],
      initial: ShipmentGroup.active,
      header: Column(
        children: [
          const SampleNotice(),
          WaitingScans(queue: AppScope.of(context).scans),
          const LocationProblemNotice(),
          const NotificationsOffNotice(),
          const PickupRoundCards(),
        ],
      ),
      todayFirst: true,
      onOpen: (s) => context.push('/d/shipment/${s.id}'),
    ),
  );
}
