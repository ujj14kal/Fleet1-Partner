import 'package:flutter/material.dart';

import '../../core/data/partner_exception.dart';
import '../../core/data/partner_repository.dart';
import '../../core/models/shipment.dart';
import '../../core/state/app_scope.dart';
import '../../core/state/send_action.dart';
import '../../design/design.dart';
import '../../shared/widgets/partner_widgets.dart';
import '../../shared/widgets/pick_one.dart';

/// Asks why nobody took the goods and tells the server. Returns the shipment,
/// which stays with the driver, or null when closed.
Future<Shipment?> reportFailedDelivery(BuildContext context, Shipment s) =>
    _report(
      context,
      question: 'Why could you not deliver?',
      title: 'Could not deliver',
      after:
          'Keep the goods with you. The customer and FLEET1 are told, and you '
          'can try again.',
      reasons: FailedDelivery.values,
      name: (r) => r.label,
      needsNote: (r) => r == FailedDelivery.other,
      send: (repository, reason, note, key) => repository.reportFailedDelivery(
        shipmentId: s.id,
        reason: reason,
        note: note,
        key: key,
      ),
    );

/// The same for a pickup without goods. The trip stays planned.
Future<Shipment?> reportFailedPickup(BuildContext context, Shipment s) =>
    _report(
      context,
      question: 'Why could you not pick up?',
      title: 'Could not pick up',
      after:
          'The customer, your manager and FLEET1 are told. The trip stays '
          'yours, and you can try again.',
      reasons: FailedPickup.values,
      name: (r) => r.label,
      needsNote: (r) => r == FailedPickup.other,
      send: (repository, reason, note, key) => repository.reportFailedPickup(
        shipmentId: s.id,
        reason: reason,
        note: note,
        key: key,
      ),
    );

Future<Shipment?> _report<T extends Object>(
  BuildContext context, {
  required String question,
  required String title,
  required String after,
  required List<T> reasons,
  required String Function(T) name,
  required bool Function(T) needsNote,
  required Future<Shipment> Function(
    PartnerRepository repository,
    T reason,
    String note,
    String key,
  )
  send,
}) async {
  final root = Navigator.of(context, rootNavigator: true).context;
  final repository = AppScope.of(context).repository;
  final reason = await pickOne(
    root,
    title: question,
    items: reasons,
    name: name,
  );
  if (reason == null || !root.mounted) return null;
  return showF1Sheet<Shipment>(
    root,
    title: title,
    builder: (_) => _FailedSheet(
      text: '${name(reason)}. $after',
      needsNote: needsNote(reason),
      send: (note, key) => send(repository, reason, note, key),
    ),
  );
}

class _FailedSheet extends StatefulWidget {
  final String text;
  final bool needsNote;
  final Future<Shipment> Function(String note, String key) send;
  const _FailedSheet({
    required this.text,
    required this.needsNote,
    required this.send,
  });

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
    if (widget.needsNote && note.isEmpty) {
      return setState(() => _error = 'Write what happened.');
    }
    setState(() => _error = null);
    try {
      final result = await _send.run(note, (key) => widget.send(note, key));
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
      Text(widget.text, style: F1Text.body),
      F1Field(
        label: widget.needsNote ? 'What happened?' : 'Note (optional)',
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
