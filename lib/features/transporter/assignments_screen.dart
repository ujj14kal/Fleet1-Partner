import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/models/shipment.dart';
import '../../shared/widgets/shipment_list.dart';

class AssignmentsScreen extends StatelessWidget {
  const AssignmentsScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Assignments')),
    body: ShipmentList(
      groups: const [
        ShipmentGroup.active,
        ShipmentGroup.delivered,
        ShipmentGroup.cancelled,
        ShipmentGroup.all,
      ],
      initial: ShipmentGroup.active,
      searchable: true,
      onOpen: (s) => context.push('/t/shipment/${s.id}'),
    ),
  );
}
