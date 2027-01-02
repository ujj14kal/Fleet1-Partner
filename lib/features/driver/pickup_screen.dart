import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/data/partner_exception.dart';
import '../../core/errors/error_report.dart';
import '../../core/models/many.dart';
import '../../core/models/shipment.dart';
import '../../core/models/weight_limits.dart';
import '../../core/state/app_scope.dart';
import '../../core/state/round_session.dart';
import '../../core/state/scan_queue.dart';
import '../../core/state/scan_session.dart';
import '../../core/state/send_action.dart';
import '../../design/design.dart';
import '../../shared/actions.dart';
import '../../shared/widgets/pages.dart';
import '../../shared/widgets/partner_widgets.dart';
import 'location_card.dart';
import 'scan_feel.dart';
import 'scan_screen.dart';

/// On the list of jobs: pickups with more than one shipment. Nothing while
/// there are none.
class PickupRoundCards extends StatefulWidget {
  const PickupRoundCards({super.key});

  @override
  State<PickupRoundCards> createState() => _PickupRoundCardsState();
}

class _PickupRoundCardsState extends State<PickupRoundCards> {
  late final _app = AppScope.of(context);
  List<PickupRound> _rounds = const [];

  @override
  void initState() {
    super.initState();
    _app.resumed.addListener(_load);
    _app.shipments.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    _app.resumed.removeListener(_load);
    _app.shipments.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final all = await _app.repository.pickupRounds();
      if (mounted) {
        setState(() => _rounds = [...all.where((r) => r.shipments > 1)]);
      }
    } catch (e, s) {
      noteError(e, stack: s, what: 'pickup_rounds');
      // The list below says what is wrong with the network.
    }
  }

  @override
  Widget build(BuildContext context) => Pages(
    items: _rounds,
    size: kBookings,
    padding: const EdgeInsets.only(bottom: 12),
    builder: (rounds) => Column(
      children: [
        for (final r in rounds)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: AppCard(
              onTap: () => context.push('/d/pickup?first=${r.id}'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    spacing: 12,
                    children: [
                      const F1Icon(F1Icons.pickup, color: F1Colors.navy),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Pickup in ${r.city}', style: F1Text.name),
                            Text(
                              '${shipmentsText(r.shipments)} together · '
                              '${kg(r.weightKg)}',
                              style: F1Text.sub,
                            ),
                          ],
                        ),
                      ),
                      const F1Icon(
                        F1Icons.chevron,
                        size: 18,
                        color: F1Colors.ink3,
                      ),
                    ],
                  ),
                  if (r.scanned > 0) ...[
                    const SizedBox(height: 12),
                    ExcludeSemantics(child: F1Meter(r.scanned / r.packages)),
                    const SizedBox(height: 4),
                    Text(
                      '${r.scanned} of ${packagesText(r.packages)} scanned',
                      style: F1Text.sub,
                    ),
                  ],
                ],
              ),
            ),
          ),
      ],
    ),
  );
}

/// Every place where the driver loads, with one button for all its shipments.
class PickupScreen extends StatefulWidget {
  /// This pickup is shown first.
  final String? first;
  const PickupScreen({super.key, this.first});

  @override
  State<PickupScreen> createState() => _PickupScreenState();
}

class _PickupScreenState extends State<PickupScreen> {
  late final _app = AppScope.of(context);
  final _send = SendAction();
  List<PickupRound>? _rounds;

  /// One shipment of each followed pickup, for sharing the location.
  Map<String, Shipment> _followed = {};
  Object? _error;
  int _loads = 0;

  @override
  void initState() {
    super.initState();
    _app.resumed.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    _app.resumed.removeListener(_load);
    _send.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final load = ++_loads;
    try {
      final rounds = await _app.repository.pickupRounds();
      final followed = await Future.wait([
        for (final r in rounds)
          if (r.isFollowed && _app.location.available)
            _app.repository.getShipment(r.id),
      ]);
      if (!mounted || load != _loads) return;
      setState(() {
        _rounds = [
          ...rounds.where((r) => r.id == widget.first),
          ...rounds.where((r) => r.id != widget.first),
        ];
        _followed = {for (final s in followed) s.id: s};
        _error = null;
      });
    } catch (e) {
      if (mounted && load == _loads) setState(() => _error = e);
    }
  }

  Future<void> _step(PickupRound r, RoundStep step) async {
    final n = step == RoundStep.onTheWay
        ? r.loaded
        : step == RoundStep.pickedUp
        ? r.ready
        : r.waiting;
    final date = r.pickupDate;
    if (step == RoundStep.start &&
        date != null &&
        date.isAfter(DateTime.now())) {
      final ok = await confirm(
        context,
        title: 'Start before the pickup date?',
        text:
            'This pickup is planned for ${formatDate(date)}. If you start now, '
            'the customer is told that the truck is coming.',
        action: 'Start now',
      );
      if (!ok || !mounted) return;
    }
    if (step == RoundStep.pickedUp || step == RoundStep.onTheWay) {
      final ok = await confirm(
        context,
        title: step == RoundStep.pickedUp
            ? 'Picked up ${shipmentsText(n)}?'
            : '${shipmentsText(n)} on the way?',
        text: [
          if (step == RoundStep.pickedUp) loadingRisk,
          if (step == RoundStep.pickedUp && n < r.waiting)
            '${shipmentsText(r.waiting - n)} are not fully scanned and stay '
                'here.'
          else
            'The customer sees it at once.',
        ].join('\n\n'),
        action: 'Yes',
      );
      if (!ok || !mounted) return;
    }
    final done = await attempt(
      context,
      () => _send.run(
        '${r.id}|${step.id}|$n',
        (key) => _app.repository.updatePickupRound(
          roundId: r.id,
          step: step,
          key: key,
        ),
      ),
      onStale: _load,
    );
    if (done == null || !mounted) return;
    _app.resumed.value++; // the lists behind this page, and this page
    if (step == RoundStep.reached) return;
    try {
      final one = await _app.repository.getShipment(r.id);
      if (!mounted) return;
      if (!await shareLocation(context, one, wholeTruck: true) || !mounted) {
        return;
      }
      if (step == RoundStep.start) await navigateTo(context, one.pickup);
    } on PartnerException catch (e) {
      if (mounted) showMessage(context, e.message);
    }
  }

  Future<void> _scan(PickupRound r) async {
    await Navigator.of(
      context,
      rootNavigator: true,
    ).push(MaterialPageRoute<void>(builder: (_) => RoundScanScreen(round: r)));
    if (mounted) _app.resumed.value++;
  }

  @override
  Widget build(BuildContext context) {
    final rounds = _rounds;
    return PartnerPage(
      title: 'Pickups',
      body: RefreshIndicator(
        color: F1Colors.navy,
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          children: [
            const SampleNotice(),
            if (_error != null && rounds == null)
              LoadFailed(_error!, onRetry: _load)
            else if (rounds == null)
              const LoadingCards(heights: [280])
            else if (rounds.isEmpty)
              const F1Empty(
                icon: F1Icons.pickup,
                title: 'Nothing to pick up',
                body: 'Your shipments are under Jobs.',
              )
            else
              Pages(
                items: rounds,
                size: kBookings,
                padding: EdgeInsets.zero,
                builder: (rounds) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final r in rounds)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: _card(r),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _card(PickupRound r) {
    final scanning = r.waiting > 0 && r.isThere;
    return ListenableBuilder(
      listenable: _send,
      builder: (context, _) => AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 12,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Pickup in ${r.city}', style: F1Text.name),
                      Text(
                        [
                          r.contactName,
                          r.address,
                          r.pincode,
                        ].where((t) => t.isNotEmpty).join(', '),
                        style: F1Text.sub,
                      ),
                    ],
                  ),
                ),
                if (r.contactPhone?.isNotEmpty ?? false)
                  F1IconButton(
                    F1Icons.phone,
                    label: 'Call ${r.contactName}',
                    filled: F1Colors.navyTint,
                    onTap: () => callPhone(context, r.contactPhone!),
                  ),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (r.truckNumber.isNotEmpty) F1Plate(r.truckNumber),
                Text(
                  '${shipmentsText(r.shipments)} · ${kg(r.weightKg)}',
                  style: F1Text.sub,
                ),
              ],
            ),
            if (r.waiting > 0) ...[
              ExcludeSemantics(
                child: F1Meter(
                  r.packages == 0 ? 0 : r.scanned / r.packages,
                  color: F1Colors.greenInk,
                ),
              ),
              Text(
                '${r.scanned} of ${packagesText(r.packages)} scanned · '
                '${r.ready} of ${shipmentsText(r.waiting)} complete',
                style: F1Text.sub,
              ),
            ],
            if (r.loaded > 0)
              Text(
                '${shipmentsText(r.loaded)} picked up, not on the way yet',
                style: F1Text.sub,
              ),
            if (_followed[r.id] case final one?)
              LocationCard(shipment: one, wholeTruck: true),
            if (r.waiting > 0 && !r.started && !r.isThere)
              _button('Go to the pickup', r, RoundStep.start)
            else if (r.waiting > 0 && !r.isThere)
              _button('I have reached the pickup', r, RoundStep.reached),
            if (scanning && r.scanned < r.packages)
              F1Button.go('Scan packages', onPressed: () => _scan(r)),
            if (scanning && r.ready > 0)
              _button(
                'Confirm pickup of ${r.ready}',
                r,
                RoundStep.pickedUp,
                second: r.scanned < r.packages,
              ),
            if (r.loaded > 0)
              _button(
                'Start the trip with ${r.loaded}',
                r,
                RoundStep.onTheWay,
                second: r.waiting > 0,
              ),
          ],
        ),
      ),
    );
  }

  Widget _button(
    String label,
    PickupRound r,
    RoundStep step, {
    bool second = false,
  }) => F1Button(
    label,
    kind: second ? F1ButtonKind.ghost : F1ButtonKind.main,
    onPressed: _send.sending ? null : () => _step(r, step),
  );
}

/// One camera for every label of a pickup, whichever shipment it is on.
class RoundScanScreen extends StatefulWidget {
  final PickupRound round;
  const RoundScanScreen({super.key, required this.round});

  @override
  State<RoundScanScreen> createState() => _RoundScanScreenState();
}

class _RoundScanScreenState extends State<RoundScanScreen> {
  late final _app = AppScope.of(context);
  late final _session = RoundSession(
    repository: _app.repository,
    queue: _app.scans,
    round: widget.round,
  );
  final _package = TextEditingController();
  final _code = TextEditingController();
  final _scroll = ScrollController();
  late final StreamSubscription<QueuedScan> _refusals;

  @override
  void initState() {
    super.initState();
    _refusals = _app.scans.refusals.listen((s) {
      if (s.shipmentId == RoundSession.place) {
        unawaited(ScanFeel.of(accepted: false));
      }
    });
  }

  @override
  void dispose() {
    _refusals.cancel();
    _session.dispose();
    _package.dispose();
    _code.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _scan(String text) async => _feel(await _session.scan(text));

  void _feel(ScanFeedback feedback) {
    unawaited(ScanFeel.of(accepted: feedback.ok));
    // The answer is at the top, above the boxes for typing.
    if (mounted && _scroll.hasClients) _scroll.jumpTo(0);
  }

  Future<void> _addTyped() async {
    final feedback = await _session.scanTyped(_package.text, _code.text);
    if (feedback.ok || feedback.outcome == ScanOutcome.duplicate) {
      _package.clear();
      _code.clear();
    }
    _feel(feedback);
  }

  Future<void> _sampleScan(int count) async {
    for (final label
        in _app.sample!.labelsOfRound(widget.round.id).take(count)) {
      await _scan(label);
    }
  }

  @override
  Widget build(BuildContext context) => PartnerPage(
    title: 'Pickup scan',
    subtitle: '${widget.round.city}, ${shipmentsText(widget.round.waiting)}',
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
    final refused = s.refused;
    final last = refused.any((r) => r.packageCode == s.last?.packageCode)
        ? null
        : s.last;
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
          s.total == 0 ? 0 : s.counted / s.total,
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
              _app.scans.dismissRefused(RoundSession.place, ScanStage.pickup),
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
        Text('Scan the labels in any order.', style: F1Text.sub),
        gap,
        if (_app.sample != null) ...[
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Sample mode only: pretend to scan a label',
                  style: F1Text.sub,
                ),
                Wrap(
                  spacing: 8,
                  children: [
                    F1Link('Scan next', onTap: () => _sampleScan(1)),
                    F1Link('Scan all', onTap: () => _sampleScan(s.total)),
                  ],
                ),
              ],
            ),
          ),
          gap,
        ],
        Text('Label damaged? Type what is printed on it.', style: F1Text.label),
        const SizedBox(height: 12),
        F1Field(
          label: 'Package code',
          placeholder: 'SHP-240101-001',
          controller: _package,
          textInputAction: TextInputAction.next,
          textCapitalization: TextCapitalization.characters,
          autocorrect: false,
        ),
        const SizedBox(height: 12),
        F1Field(
          label: 'Code under QR',
          placeholder: 'XXXX-XXXX',
          controller: _code,
          textInputAction: TextInputAction.done,
          textCapitalization: TextCapitalization.characters,
          autocorrect: false,
          onSubmitted: (_) => _addTyped(),
        ),
        const SizedBox(height: 12),
        F1Button('Add package', kind: F1ButtonKind.ghost, onPressed: _addTyped),
      ],
    ];
  }
}
