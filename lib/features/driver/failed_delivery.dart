import 'package:flutter/material.dart';

import '../../core/data/partner_exception.dart';
import '../../core/models/shipment.dart';
import '../../core/state/app_scope.dart';
import '../../core/state/send_action.dart';
import '../../design/design.dart';
import '../../shared/widgets/partner_widgets.dart';
import '../../shared/widgets/pick_one.dart';

/// Asks why nobody took the goods and tells the server. Returns the shipment,
/// which stays with the driver, or null when closed.
Future<Shipment?> reportFailedDelivery(BuildContext context, Shipment s) async {
  final root = Navigator.of(context, rootNavigator: true).context;
  final reason = await pickOne(
    root,
    title: 'Why could you not deliver?',
    items: FailedDelivery.values,
    name: (r) => r.label,
  );
  if (reason == null || !root.mounted) return null;
  return showF1Sheet<Shipment>(
    root,
    title: 'Could not deliver',
    builder: (_) => _FailedSheet(shipment: s, reason: reason),
  );
}

class _FailedSheet extends StatefulWidget {
  final Shipment shipment;
  final FailedDelivery reason;
  const _FailedSheet({required this.shipment, required this.reason});

  @override
  State<_FailedSheet> createState() => _FailedSheetState();
}

class _FailedSheetState extends State<_FailedSheet> {
  final _send = SendAction();
  final _note = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _send.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final note = _note.text.trim();
    if (widget.reason == FailedDelivery.other && note.isEmpty) {
      return setState(() => _error = 'Write what happened.');
    }
    setState(() => _error = null);
    final repository = AppScope.of(context).repository;
    try {
      final result = await _send.run(
        note,
        (key) => repository.reportFailedDelivery(
          shipmentId: widget.shipment.id,
          reason: widget.reason,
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
      Text(
        '${widget.reason.label}. Keep the goods with you. The customer and '
        'FLEET1 are told, and you can try again.',
        style: F1Text.body,
      ),
      F1Field(
        label: widget.reason == FailedDelivery.other
            ? 'What happened?'
            : 'Note (optional)',
        controller: _note,
        maxLength: 300,
        maxLines: 3,
        minLines: 1,
        textCapitalization: TextCapitalization.sentences,
      ),
      if (_error != null) Notice(_error!, kind: NoticeKind.error),
      ListenableBuilder(
        listenable: _send,
        builder: (_, _) =>
            F1Button('Send', loading: _send.sending, onPressed: _submit),
      ),
    ],
  );
}
