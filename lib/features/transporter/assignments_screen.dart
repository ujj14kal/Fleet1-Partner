import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/models/shipment.dart';
import '../../shared/widgets/shipment_list.dart';

class AssignmentsScreen extends StatelessWidget {
  const AssignmentsScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    body: ShipmentList(
      title: 'Assigned',
      groups: const [
        ShipmentGroup.active,
        ShipmentGroup.delivered,
        ShipmentGroup.cancelled,
        ShipmentGroup.all,
      ],
      initial: ShipmentGroup.active,
      onOpen: (s) => context.push('/t/shipment/${s.id}'),
    ),
  );
}
