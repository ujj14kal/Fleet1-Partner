import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/partner_repository.dart';
import '../models/many.dart';
import '../models/package.dart';
import '../models/shipment.dart';
import 'scan_queue.dart';
import 'scan_session.dart';
import '../errors/error_report.dart';

/// Scans the labels of a whole pickup, in any order. The server knows which
/// shipment a label belongs to, so this never loads hundreds of lists.
class RoundSession extends ChangeNotifier {
  /// Scans of a pickup wait in the queue under this name.
  static const place = 'pickup';

  final PartnerRepository repository;
  final ScanQueue queue;
  PickupRound round;

  /// Counted by the server since [round] was read.
  final Set<String> _new = {};

  /// Every label this phone has scanned here.
  final Set<String> _seen = {};
  ScanFeedback? last;
  bool _disposed = false;
  late final StreamSubscription<(QueuedScan, ScanResult)> _results;

  RoundSession({
    required this.repository,
    required this.queue,
    required this.round,
  }) {
    _results = queue.results.listen(_onResult);
    queue.addListener(_notify);
  }

  int get total => round.packages;
  List<QueuedScan> get _waiting => queue.waitingFor(place, ScanStage.pickup);
  List<QueuedScan> get refused => queue.refusedFor(place, ScanStage.pickup);
  int get waiting => _waiting.length;
  int get confirmed => (round.scanned + _new.length).clamp(0, total);
  int get counted => (confirmed + waiting).clamp(0, total);
  bool get isComplete => total > 0 && confirmed >= total;

  void _onResult((QueuedScan, ScanResult) event) {
    final (scan, result) = event;
    if (scan.shipmentId != place) return;
    _seen.add(result.packageCode);
    if (!result.alreadyScanned) {
      _new.add(result.packageCode);
    } else if (last?.packageCode == result.packageCode) {
      last = _twice(result.packageCode);
    }
    // All sent: read the true count once, not after every label.
    if (queue.waitingCount == 0) unawaited(refresh());
    _notify();
  }

  Future<void> refresh() async {
    final counted = {..._new};
    try {
      final now = (await repository.pickupRounds())
          .where((r) => r.id == round.id)
          .firstOrNull;
      if (now == null || _disposed) return;
      round = now;
      _new.removeAll(counted);
      _notify();
    } catch (e, s) {
      noteError(e, stack: s, what: 'pickup_rounds');
      // The count on the phone stays.
    }
  }

  static ScanFeedback _twice(String code) =>
      ScanFeedback(ScanOutcome.duplicate, '$code is already scanned');

  Future<ScanFeedback> scan(String text) async {
    final label = PackageQr.tryParse(text);
    return _show(
      label == null
          ? const ScanFeedback(
              ScanOutcome.notALabel,
              'Not a FLEET1 package label',
            )
          : await _add(label.packageCode, label.raw),
    );
  }

  /// A damaged label: the package code and the code printed under the QR.
  Future<ScanFeedback> scanTyped(String package, String code) async {
    final packageCode = package.trim().toUpperCase();
    final token = PackageQr.tokenFrom(code);
    return _show(
      !PackageQr.isPackageCode(packageCode)
          ? const ScanFeedback(
              ScanOutcome.notALabel,
              'Type the whole package code, like SHP-240101-001.',
            )
          : token == null
          ? const ScanFeedback(
              ScanOutcome.notALabel,
              'Type the 8 letters and numbers printed under the QR. They '
              'never include 0, 1, I or O.',
            )
          // The server does not use the number of packages.
          : await _add(packageCode, PackageQr.build(packageCode, 1, token)),
    );
  }

  Future<ScanFeedback> _add(String code, String qr) async {
    if (_seen.contains(code) || _waiting.any((s) => s.packageCode == code)) {
      return _twice(code);
    }
    // Shown at once; an answer may still change it.
    last = ScanFeedback(ScanOutcome.accepted, '$code scanned', code);
    await queue.add(
      qr: qr,
      shipmentId: place,
      packageCode: code,
      stage: ScanStage.pickup,
    );
    return last!;
  }

  ScanFeedback _show(ScanFeedback feedback) {
    last = feedback;
    _notify();
    return feedback;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _results.cancel();
    queue.removeListener(_notify);
    super.dispose();
  }
}
