import 'package:flutter/material.dart';

import '../../core/data/partner_exception.dart';
import '../../core/models/shipment.dart';
import '../../core/state/app_scope.dart';
import '../../core/state/send_action.dart';
import '../../design/design.dart';
import '../../shared/widgets/partner_widgets.dart';

/// The button text for moving a shipment to [to].
String stepLabel(ShipmentStatus to) => switch (to) {
  ShipmentStatus.pickedUp => 'Confirm pickup',
  ShipmentStatus.toReceiver => 'Start to destination',
  ShipmentStatus.toTransporter => 'Send through a hub',
  ShipmentStatus.atHub => 'Arrived at hub',
  _ => to.label,
};

/// Asks where it happened and sends the new status. Returns the changed
/// shipment, or null when closed without a change.
Future<Shipment?> showStatusSheet(
  BuildContext context,
  Shipment shipment,
  ShipmentStatus to,
) => showF1Sheet<Shipment>(
  Navigator.of(context, rootNavigator: true).context,
  title: stepLabel(to),
  builder: (_) => _StatusSheet(shipment: shipment, to: to),
);

class _StatusSheet extends StatefulWidget {
  final Shipment shipment;
  final ShipmentStatus to;
  const _StatusSheet({required this.shipment, required this.to});

  @override
  State<_StatusSheet> createState() => _StatusSheetState();
}

class _StatusSheetState extends State<_StatusSheet> {
  final _send = SendAction();
  final _note = TextEditingController();
  late final _city = TextEditingController(
    text: widget.shipment.status == ShipmentStatus.pickedUp
        ? widget.shipment.pickup.city
        : widget.shipment.history.lastOrNull?.city ?? '',
  );
  String? _error;

  @override
  void dispose() {
    _send.dispose();
    _note.dispose();
    _city.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final city = _city.text.trim(), note = _note.text.trim();
    if (city.isEmpty) return setState(() => _error = 'Enter the city.');
    setState(() => _error = null);
    final repository = AppScope.of(context).repository;
    try {
      final result = await _send.run(
        '$city|$note',
        (key) => repository.updateStatus(
          shipmentId: widget.shipment.id,
          status: widget.to,
          city: city,
          note: note,
          key: key,
        ),
      );
      if (result != null && mounted) Navigator.pop(context, result);
    } on PartnerException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 16,
    children: [
      if (widget.to == ShipmentStatus.pickedUp)
        const Notice(loadingRisk, kind: NoticeKind.warning),
      F1Field(
        label: 'City now',
        controller: _city,
        textCapitalization: TextCapitalization.words,
      ),
      F1Field(
        label: 'Note (optional)',
        controller: _note,
        maxLength: 300,
        maxLines: 2,
        minLines: 1,
        textCapitalization: TextCapitalization.sentences,
      ),
      if (_error != null) Notice(_error!, kind: NoticeKind.error),
      ListenableBuilder(
        listenable: _send,
        builder: (_, _) =>
            F1Button('Save', loading: _send.sending, onPressed: _submit),
      ),
    ],
  );
}
