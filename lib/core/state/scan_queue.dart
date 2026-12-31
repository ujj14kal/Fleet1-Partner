import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/partner_exception.dart';
import '../data/partner_repository.dart';
import '../models/package.dart';
import '../models/shipment.dart';
import '../utils/idempotency.dart';
import '../errors/error_report.dart';

/// One scan that the server has not answered yet.
class QueuedScan {
  final String key, qr, shipmentId, packageCode;
  final ScanStage stage;
  final int attempts;

  /// Why the server refused it; null while waiting.
  final String? refusal;

  const QueuedScan({
    required this.key,
    required this.qr,
    required this.shipmentId,
    required this.packageCode,
    required this.stage,
    this.attempts = 0,
    this.refusal,
  });

  QueuedScan copyWith({int? attempts, String? refusal}) => QueuedScan(
    key: key,
    qr: qr,
    shipmentId: shipmentId,
    packageCode: packageCode,
    stage: stage,
    attempts: attempts ?? this.attempts,
    refusal: refusal ?? this.refusal,
  );

  Map<String, dynamic> toJson() => {
    'key': key,
    'qr': qr,
    'shipment_id': shipmentId,
    'package_code': packageCode,
    'stage': stage.id,
    'attempts': attempts,
    'refusal': refusal,
  };

  factory QueuedScan.fromJson(Map<String, dynamic> j) => QueuedScan(
    key: j['key'] as String,
    qr: j['qr'] as String,
    shipmentId: j['shipment_id'] as String,
    packageCode: j['package_code'] as String,
    stage: ScanStage.parse(j['stage'] as String?),
    attempts: j['attempts'] as int? ?? 0,
    refusal: j['refusal'] as String?,
  );
}

/// Keeps scans on the phone until the server accepts them, and sends them one by
/// one in the order they were made. Each scan keeps its key, so sending twice
/// after a dropped connection counts once.
class ScanQueue extends ChangeNotifier {
  final PartnerRepository _repository;
  ScanQueue(this._repository);

  static const _firstRetry = Duration(seconds: 5);
  static const _longestRetry = Duration(minutes: 1);

  /// Unclear server errors allowed before a scan is handed back to the driver,
  /// so one bad scan cannot hold up the rest for ever.
  static const _maxUnclear = 5;

  List<QueuedScan> _waiting = [];
  List<QueuedScan> _refused = [];
  String? _userId;
  bool _sending = false;
  Timer? _retry;
  Duration _nextRetry = _firstRetry;
  final _random = Random();
  final _results = StreamController<(QueuedScan, ScanResult)>.broadcast();
  final _refusals = StreamController<QueuedScan>.broadcast();

  int get waitingCount => _waiting.length;
  bool get sending => _sending;

  /// Answers from the server, as they arrive.
  Stream<(QueuedScan, ScanResult)> get results => _results.stream;

  /// Scans the server has just refused.
  Stream<QueuedScan> get refusals => _refusals.stream;

  List<QueuedScan> waitingFor(String shipmentId, ScanStage stage) => [
    for (final s in _waiting)
      if (s.shipmentId == shipmentId && s.stage == stage) s,
  ];

  List<QueuedScan> refusedFor(String shipmentId, ScanStage stage) => [
    for (final s in _refused)
      if (s.shipmentId == shipmentId && s.stage == stage) s,
  ];

  /// Loads the scans this person left on the phone. Another person's scans stay
  /// stored under their own name.
  Future<void> open(String userId) async {
    close();
    final prefs = await SharedPreferences.getInstance();
    _userId = userId;
    final saved = prefs.getString(_storageKey(userId));
    if (saved != null) {
      try {
        final all = [
          for (final j in jsonDecode(saved) as List)
            QueuedScan.fromJson(Map<String, dynamic>.from(j as Map)),
        ];
        _waiting = all.where((s) => s.refusal == null).toList();
        _refused = all.where((s) => s.refusal != null).toList();
      } catch (e, s) {
        noteError(e, stack: s, what: 'read_waiting_scans');
        // Unreadable storage must not stop the driver from working.
      }
    }
    notifyListeners();
    unawaited(flush());
  }

  void close() {
    _retry?.cancel();
    _userId = null;
    _waiting = [];
    _refused = [];
    _nextRetry = _firstRetry;
    notifyListeners();
  }

  /// Stores the scan on the phone, then tries to send it.
  Future<void> add({
    required String qr,
    required String shipmentId,
    required String packageCode,
    required ScanStage stage,
  }) async {
    _refused = _refused
        .where((s) => s.packageCode != packageCode || s.stage != stage)
        .toList();
    _waiting = [
      ..._waiting,
      QueuedScan(
        key: newKey(),
        qr: qr,
        shipmentId: shipmentId,
        packageCode: packageCode,
        stage: stage,
      ),
    ];
    notifyListeners();
    await _save();
    unawaited(flush());
  }

  Future<void> dismissRefused(String shipmentId, ScanStage stage) async {
    _refused = _refused
        .where((s) => s.shipmentId != shipmentId || s.stage != stage)
        .toList();
    notifyListeners();
    await _save();
  }

  /// Sends everything waiting. Stops at the first scan that gets no answer, so
  /// order is kept, and tries again later.
  Future<void> flush() async {
    if (_sending || _waiting.isEmpty) return;
    final user = _userId;
    _retry?.cancel();
    _sending = true;
    notifyListeners();
    var stopped = false;
    while (!stopped && _userId == user && _waiting.isNotEmpty) {
      final scan = _waiting.first;
      ScanResult? result;
      PartnerException? failure;
      try {
        result = await _repository.scanPackage(
          qr: scan.qr,
          stage: scan.stage,
          key: scan.key,
        );
      } on PartnerException catch (e) {
        failure = e;
      }
      if (_userId != user) break;
      if (failure?.code == ErrorCode.network) {
        stopped = true;
      } else if (failure?.code == ErrorCode.unknown &&
          scan.attempts + 1 < _maxUnclear) {
        _waiting = [
          scan.copyWith(attempts: scan.attempts + 1),
          ..._waiting.skip(1),
        ];
        stopped = true;
      } else {
        _waiting = _waiting.skip(1).toList();
        if (failure != null) {
          final refused = scan.copyWith(refusal: _refusalOf(failure));
          _refused = [..._refused, refused];
          _refusals.add(refused);
        }
        _nextRetry = _firstRetry;
      }
      await _save();
      if (result != null) _results.add((scan, result));
      notifyListeners();
    }
    _sending = false;
    if (_userId == null) return;
    if (_userId != user) return flush();
    if (_waiting.isNotEmpty) {
      // Up to half as long again, so that phones do not all come back together.
      _retry = Timer(_nextRetry * (1 + _random.nextDouble() / 2), flush);
      final doubled = _nextRetry * 2;
      _nextRetry = doubled > _longestRetry ? _longestRetry : doubled;
    }
    notifyListeners();
  }

  /// The server says how many tries or minutes are left.
  static String _refusalOf(PartnerException e) => switch (e.code) {
    ErrorCode.wrongCode => '${e.message} Check the code under the QR.',
    ErrorCode.tooManyAttempts =>
      e.detail ?? 'Too many wrong codes. Try this package in 15 minutes.',
    _ => e.message,
  };

  static String _storageKey(String userId) => 'scan_queue_v1_$userId';

  Future<void> _save() async {
    final user = _userId;
    if (user == null) return;
    final text = jsonEncode([
      for (final s in [..._waiting, ..._refused]) s.toJson(),
    ]);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_storageKey(user), text);
  }

  @override
  void dispose() {
    _retry?.cancel();
    _results.close();
    _refusals.close();
    super.dispose();
  }
}
