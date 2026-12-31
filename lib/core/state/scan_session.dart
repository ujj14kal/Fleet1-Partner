import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/partner_repository.dart';
import '../models/package.dart';
import '../models/shipment.dart';
import 'scan_queue.dart';
import 'shipment_cache.dart';
import '../errors/error_report.dart';

enum ScanOutcome { accepted, duplicate, wrongShipment, notALabel }

class ScanFeedback {
  final ScanOutcome outcome;
  final String message;

  /// Set for accepted scans, which the server may still refuse.
  final String? packageCode;
  const ScanFeedback(this.outcome, this.message, [this.packageCode]);
  bool get ok => outcome == ScanOutcome.accepted;
}

/// Decides what each scan at one shipment and stage means, and counts them.
/// Works without a network: the queue does the sending.
class ScanSession extends ChangeNotifier {
  final PartnerRepository repository;
  final ScanQueue queue;
  final ShipmentCache cache;
  final Shipment shipment;
  final ScanStage stage;

  List<Package>? packages;
  Object? error;
  bool loading = false;
  final Set<String> _confirmed = {};
  int _serverCount;
  int _total;
  bool _disposed = false;
  late final StreamSubscription<(QueuedScan, ScanResult)> _results;

  ScanSession({
    required this.repository,
    required this.queue,
    required this.cache,
    required this.shipment,
    required this.stage,
  }) : _serverCount = shipment.scannedCount(stage),
       _total = shipment.packages {
    final known = cache.packagesOf(shipment.id);
    if (known != null) _usePackages(known);
    _results = queue.results.listen(_onResult);
    queue.addListener(_notify);
  }

  int get total => _total;
  int get waiting => queue.waitingFor(shipment.id, stage).length;

  /// Accepted by the server.
  int get confirmed => _serverCount;

  /// Scanned on this phone, including scans still waiting to be sent.
  int get counted =>
      (confirmed + _waitingCodes.difference(_confirmed).length).clamp(0, total);
  bool get isComplete => confirmed >= total;

  List<Package> get remaining {
    final waitingCodes = _waitingCodes;
    return [
      for (final p in packages ?? const <Package>[])
        if (!_confirmed.contains(p.code) && !waitingCodes.contains(p.code)) p,
    ];
  }

  Set<String> get _waitingCodes => {
    for (final s in queue.waitingFor(shipment.id, stage)) s.packageCode,
  };

  Future<void> load() async {
    loading = true;
    error = null;
    _notify();
    try {
      final list = await repository.listPackages(shipment.id);
      cache.rememberPackages(shipment.id, list);
      _usePackages(list);
    } catch (e, s) {
      noteError(e, stack: s, what: 'list_packages');
      error = e;
    }
    loading = false;
    _notify();
  }

  void _usePackages(List<Package> list) {
    packages = list;
    if (list.isEmpty) return;
    _confirmed.addAll(list.where((p) => p.isScanned(stage)).map((p) => p.code));
    _total = list.length;
    if (_confirmed.length > _serverCount) _serverCount = _confirmed.length;
  }

  void _onResult((QueuedScan, ScanResult) event) {
    final (scan, result) = event;
    if (scan.shipmentId != shipment.id || scan.stage != stage) return;
    _confirmed.add(result.packageCode);
    // A repeated answer may carry an older count.
    if (result.scanned > _serverCount) _serverCount = result.scanned;
    _total = result.total;
    _notify();
  }

  /// Handles the text the camera read.
  Future<ScanFeedback> scan(String text) async {
    final label = PackageQr.tryParse(text);
    if (label == null) {
      return const ScanFeedback(
        ScanOutcome.notALabel,
        'Not a FLEET1 package label',
      );
    }
    return _problemWith(label.packageCode) ??
        await _add(label.packageCode, label.raw);
  }

  /// For a damaged label: the package [number], or the whole package code, and
  /// the [code] printed under the QR. The server checks the code.
  Future<ScanFeedback> scanTyped(String number, String code) async {
    final input = number.trim().toUpperCase();
    final packageCode = RegExp(r'^\d{1,4}$').hasMatch(input)
        ? '${shipment.code}-${int.parse(input).toString().padLeft(3, '0')}'
        : input;
    if (!PackageQr.isPackageCode(packageCode)) {
      return const ScanFeedback(
        ScanOutcome.notALabel,
        'Type the package number first.',
      );
    }
    final problem = _problemWith(packageCode);
    if (problem != null) return problem;
    final token = PackageQr.tokenFrom(code);
    if (token == null) {
      return const ScanFeedback(
        ScanOutcome.notALabel,
        'Type the 8 letters and numbers printed under the QR. They never '
        'include 0, 1, I or O.',
      );
    }
    return _add(packageCode, PackageQr.build(packageCode, total, token));
  }

  /// Why this package cannot be scanned here, or null.
  ScanFeedback? _problemWith(String code) {
    final owner = PackageQr.shipmentCodeOf(code);
    if (owner != shipment.code) {
      return ScanFeedback(
        ScanOutcome.wrongShipment,
        'Wrong shipment. This package belongs to $owner, not '
        '${shipment.code}.',
      );
    }
    final number = int.parse(code.substring(owner.length + 1));
    if (number < 1 || number > total) {
      return ScanFeedback(
        ScanOutcome.notALabel,
        'This shipment has $total packages. There is no number $number.',
      );
    }
    return _confirmed.contains(code) || _waitingCodes.contains(code)
        ? ScanFeedback(ScanOutcome.duplicate, '$code is already scanned')
        : null;
  }

  Future<ScanFeedback> _add(String code, String qr) async {
    await queue.add(
      qr: qr,
      shipmentId: shipment.id,
      packageCode: code,
      stage: stage,
    );
    return ScanFeedback(ScanOutcome.accepted, '$code scanned', code);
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
