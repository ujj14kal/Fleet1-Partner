import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/data/partner_exception.dart';
import '../../core/models/package.dart';
import '../../core/models/shipment.dart';
import '../../core/state/app_scope.dart';
import '../../core/state/scan_queue.dart';
import '../../core/state/scan_session.dart';
import '../../design/design.dart';
import '../../shared/widgets/partner_widgets.dart';
import '../../shared/widgets/shipment_loader.dart';
import 'scan_camera.dart';
import 'scan_feel.dart';

class ScanScreen extends StatelessWidget {
  final String shipmentId;
  final ScanStage stage;
  const ScanScreen({super.key, required this.shipmentId, required this.stage});

  /// Widget tests have no camera.
  @visibleForTesting
  static bool cameraEnabled = true;

  static Widget camera(ValueChanged<String> onCode) => cameraEnabled
      ? ScanCamera(onCode: onCode)
      : const ColoredBox(color: F1Colors.ink, child: SizedBox.expand());

  @override
  Widget build(BuildContext context) => ShipmentLoader(
    id: shipmentId,
    builder: (_, shipment) => _ScanView(shipment: shipment, stage: stage),
  );
}

class _ScanView extends StatefulWidget {
  final Shipment shipment;
  final ScanStage stage;
  const _ScanView({required this.shipment, required this.stage});

  @override
  State<_ScanView> createState() => _ScanViewState();
}

class _ScanViewState extends State<_ScanView> {
  late final _app = AppScope.of(context);
  late final _session = ScanSession(
    repository: _app.repository,
    queue: _app.scans,
    cache: _app.shipments,
    shipment: widget.shipment,
    stage: widget.stage,
  );
  final _number = TextEditingController();
  final _code = TextEditingController();
  final _scroll = ScrollController();
  ScanFeedback? _last;
  late final StreamSubscription<QueuedScan> _refusals;

  @override
  void initState() {
    super.initState();
    _session.load();
    _refusals = _app.scans.refusals.listen((s) {
      if (s.shipmentId == widget.shipment.id && s.stage == widget.stage) {
        unawaited(ScanFeel.of(accepted: false));
      }
    });
  }

  @override
  void dispose() {
    _refusals.cancel();
    _session.dispose();
    _number.dispose();
    _code.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _scan(String text) async => _show(await _session.scan(text));

  void _show(ScanFeedback feedback) {
    unawaited(ScanFeel.of(accepted: feedback.ok));
    if (!mounted) return;
    setState(() => _last = feedback);
    // The answer is at the top, above the boxes for typing.
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Future<void> _addTyped() async {
    final feedback = await _session.scanTyped(_number.text, _code.text);
    // Mistakes stay in the boxes so they can be corrected.
    if (feedback.ok || feedback.outcome == ScanOutcome.duplicate) {
      _number.clear();
      _code.clear();
    }
    _show(feedback);
  }

  Future<void> _sampleScan(int count) async {
    for (final p in _session.remaining.take(count)) {
      await _scan(_app.sample!.labelOf(p.code));
    }
  }

  @override
  Widget build(BuildContext context) => PartnerPage(
    title: '${widget.stage.label} scan',
    subtitle: widget.shipment.code,
    body: ListenableBuilder(
      listenable: _session,
      builder: (context, _) => Column(
        children: [
          Expanded(flex: 2, child: ScanScreen.camera(_scan)),
          Expanded(
            flex: 3,
            child: ListView(
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
              children: _panel(),
            ),
          ),
        ],
      ),
    ),
  );

  List<Widget> _panel() {
    final s = _session;
    final refused = _app.scans.refusedFor(widget.shipment.id, widget.stage);
    final remaining = s.remaining;
    // Accepted on the phone, but since refused by the server.
    final last = refused.any((r) => r.packageCode == _last?.packageCode)
        ? null
        : _last;
    const gap = SizedBox(height: 14);
    return [
      Text(
        '${s.counted} of ${s.total}',
        style: F1Text.claim.copyWith(fontFeatures: F1Text.tabular),
      ),
      const SizedBox(height: 6),
      Semantics(
        label: 'Packages scanned',
        excludeSemantics: true,
        child: F1Meter(
          s.total == 0 ? 0 : (s.counted / s.total).clamp(0, 1),
          color: F1Colors.greenInk,
        ),
      ),
      gap,
      if (last != null) ...[
        Semantics(
          liveRegion: true,
          child: Notice(
            last.message,
            kind: switch (last.outcome) {
              ScanOutcome.accepted => NoticeKind.success,
              ScanOutcome.duplicate => NoticeKind.warning,
              _ => NoticeKind.error,
            },
          ),
        ),
        gap,
      ],
      if (s.waiting > 0) ...[
        Notice(
          '${s.waiting} waiting to send. They are saved on this phone.',
          kind: NoticeKind.warning,
          actionLabel: 'Send now',
          onAction: _app.scans.flush,
        ),
        gap,
      ],
      if (refused.isNotEmpty) ...[
        Notice(
          'Not accepted. Please scan or type again.\n'
          '${refused.map((r) => '${r.packageCode}: ${r.refusal}').join('\n')}',
          kind: NoticeKind.error,
          actionLabel: 'Clear',
          onAction: () =>
              _app.scans.dismissRefused(widget.shipment.id, widget.stage),
        ),
        gap,
      ],
      if (s.isComplete) ...[
        const Notice(
          'All packages are scanned and saved.',
          kind: NoticeKind.success,
        ),
        gap,
        F1Button.go(
          'Continue',
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ] else ...[
        Text('Label damaged? Type what is printed on it.', style: F1Text.label),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          spacing: 12,
          children: [
            Expanded(
              flex: 2,
              child: F1Field(
                label: 'Package',
                placeholder: '7',
                controller: _number,
                textInputAction: TextInputAction.next,
                textCapitalization: TextCapitalization.characters,
                autocorrect: false,
              ),
            ),
            Expanded(
              flex: 3,
              child: F1Field(
                label: 'Code under QR',
                placeholder: 'XXXX-XXXX',
                controller: _code,
                textInputAction: TextInputAction.done,
                textCapitalization: TextCapitalization.characters,
                autocorrect: false,
                onSubmitted: (_) => _addTyped(),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        F1Button('Add package', kind: F1ButtonKind.ghost, onPressed: _addTyped),
        gap,
        if (_app.sample != null && remaining.isNotEmpty) ...[
          _SampleScanTools(
            remaining: remaining.length,
            nextLabel: _app.sample!.labelOf(remaining.first.code),
            onScan: _sampleScan,
          ),
          gap,
        ],
        if (s.error != null)
          Notice(
            'The list of packages did not load. Camera scans still work. '
            '${messageOf(s.error!)}',
            kind: NoticeKind.warning,
            actionLabel: 'Retry',
            onAction: s.load,
          )
        else if (remaining.isNotEmpty)
          Text(
            'Still to scan: ${remaining.take(30).map((p) => p.number).join(', ')}'
            '${remaining.length > 30 ? ' and ${remaining.length - 30} more' : ''}',
            style: F1Text.sub,
          ),
      ],
    ];
  }
}

/// Stands in for real labels, which sample shipments do not have.
class _SampleScanTools extends StatelessWidget {
  final int remaining;
  final String nextLabel;
  final ValueChanged<int> onScan;
  const _SampleScanTools({
    required this.remaining,
    required this.nextLabel,
    required this.onScan,
  });

  String get _typed {
    final label = PackageQr.tryParse(nextLabel)!;
    final number = int.parse(label.packageCode.split('-').last);
    final code = label.token;
    return 'To try typing: package $number, '
        'Code ${code.substring(0, 4)}-${code.substring(4)}';
  }

  @override
  Widget build(BuildContext context) => AppCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Sample mode only: pretend to scan a label', style: F1Text.sub),
        const SizedBox(height: 4),
        Text(_typed, style: F1Text.sub),
        Wrap(
          spacing: 8,
          children: [
            F1Link('Scan next', onTap: () => onScan(1)),
            F1Link('Scan all $remaining', onTap: () => onScan(remaining)),
          ],
        ),
      ],
    ),
  );
}
