import 'dart:async';
import 'dart:math';

import 'point_sender.dart';
import 'track_point.dart';
import 'track_queue.dart';

/// How often the phone is asked where it is.
enum Pace {
  moving(Duration(seconds: 10)),
  still(Duration(seconds: 30));

  final Duration every;
  const Pace(this.every);
}

/// Why no points come in although the trip is on.
enum LocationTrouble { off, notAllowed }

/// Where points come from: the phone, or a list in tests. Errors on the stream
/// that are a [LocationTrouble] are shown to the driver; after any error the
/// phone is asked again.
abstract interface class LocationSource {
  /// False when the phone must not be asked again for another pace.
  bool get paced;
  Stream<TrackPoint> listen(Pace pace);
}

/// What the driver sees about the sharing.
class TrackStatus {
  final LocationTrouble? trouble;
  final int waiting;
  final DateTime? sentAt;
  const TrackStatus({this.trouble, this.waiting = 0, this.sentAt});

  Map<String, dynamic> toJson() => {
    'trouble': trouble?.name,
    'waiting': waiting,
    'sent_at': sentAt?.millisecondsSinceEpoch,
  };

  factory TrackStatus.fromJson(Map<dynamic, dynamic> j) => TrackStatus(
    trouble: LocationTrouble.values.asNameMap()[j['trouble']],
    waiting: j['waiting'] as int? ?? 0,
    sentAt: j['sent_at'] == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(j['sent_at'] as int),
  );
}

/// Follows the phone during one trip: keeps useful points, sends them in order,
/// slows down when the truck stands. It knows nothing of Android or iPhone.
/// Someone must call [tick] every 15 seconds or so.
class TripTracker {
  final TrackQueue queue;
  final LocationSource source;
  final SendPoints send;

  /// The server ended the trip for [token].
  final void Function(String token) onEnded;
  final void Function(TrackStatus status) onStatus;
  final DateTime Function() _now;
  final Random _random;

  TripTracker({
    required this.token,
    required this.queue,
    required this.source,
    required this.send,
    required this.onEnded,
    required this.onStatus,
    DateTime Function()? now,
    Random? random,
  }) : _now = now ?? DateTime.now,
       _random = random ?? Random();

  /// May change during the trip, when the driver loads another shipment.
  String token;

  static const batch = 200;
  static const _maxError = 100.0; // metres
  static const _movedBy = 50.0; // metres
  static const _movingSpeed = 7.0; // km/h
  static const _stillAfter = Duration(minutes: 2);
  static const _stillReport = Duration(minutes: 3);
  static const _movingReport = Duration(seconds: 9);
  static const _slowReport = Duration(seconds: 30);
  static const _firstRetry = Duration(seconds: 15);
  static const _longestRetry = Duration(seconds: 30);

  StreamSubscription<TrackPoint>? _listening;
  Pace pace = Pace.moving;
  LocationTrouble? _trouble;
  DateTime? _sentAt;
  DateTime? _heardAt; // the last time the phone said anything
  DateTime? _askedAt;
  bool _everHeard = false;
  bool _broken = false; // the phone stopped with an error
  TrackPoint? _anchor; // where the truck last clearly was
  TrackPoint? _kept;
  bool _sending = false, _stopped = false;
  DateTime? _retryAt;
  Duration _retry = _firstRetry;

  Future<void> start() async {
    await queue.open();
    if (_stopped) return;
    await _listen();
    unawaited(_flush());
  }

  Future<void> stop() async {
    _stopped = true;
    await _listening?.cancel();
    _listening = null;
  }

  Future<void> _listen() async {
    final old = _listening;
    _listening = null;
    await old?.cancel();
    if (_stopped) return;
    _askedAt = _now();
    _broken = false;
    _listening = source
        .listen(pace)
        .listen(_hear, onError: _hearError, cancelOnError: false);
  }

  void _hearError(Object error) {
    _broken = true;
    if (error is! LocationTrouble || error == _trouble) return;
    _trouble = error;
    _tell();
  }

  void _tell() {
    if (_stopped) return;
    onStatus(
      TrackStatus(trouble: _trouble, waiting: queue.length, sentAt: _sentAt),
    );
  }

  void _hear(TrackPoint p) {
    if (_stopped) return;
    _heardAt = _now();
    _everHeard = true;
    if (_trouble != null) {
      _trouble = null;
      _tell();
    }
    if (p.accuracy > _maxError) return;
    final last = _kept;
    if (last != null && !p.at.isAfter(last.at)) return;

    final anchor = _anchor;
    // A less exact point must be further away to count as movement.
    final moved =
        anchor == null ||
        anchor.metresTo(p) > (p.accuracy > _movedBy ? p.accuracy : _movedBy) ||
        (p.speedKmh ?? 0) >= _movingSpeed;
    if (moved) {
      _anchor = p;
      _setPace(Pace.moving);
    } else if (p.at.difference(anchor.at) >= _stillAfter) {
      _setPace(Pace.still);
    }

    // Standing: only a sign of life, always from the same spot. Slow, or with
    // many points waiting for network: one in 30 seconds.
    final gap = pace == Pace.still
        ? _stillReport
        : !moved || queue.length >= batch
        ? _slowReport
        : _movingReport;
    if (last != null && p.at.difference(last.at) < gap) return;
    final keep = pace == Pace.still ? _anchor!.stillAt(p.at) : p;
    _kept = keep;
    unawaited(queue.add(keep));
    unawaited(_flush());
  }

  void _setPace(Pace next) {
    if (pace == next) return;
    pace = next;
    if (source.paced) unawaited(_listen());
  }

  /// Looks after what does not happen by itself: sending again, and asking the
  /// phone again when it went quiet.
  void tick() {
    if (_stopped) return;
    final now = _now();
    final since = _heardAt != null && _heardAt!.isAfter(_askedAt ?? now)
        ? _heardAt!
        : _askedAt;
    final patience = _broken
        ? Duration.zero
        : _everHeard
        ? const Duration(minutes: 2)
        : const Duration(seconds: 20);
    if (since != null && now.difference(since) >= patience) {
      unawaited(_listen());
    }
    unawaited(_flush());
  }

  /// Sends everything that waits, oldest first, one request at a time.
  Future<void> _flush() async {
    if (_sending) return;
    _sending = true;
    try {
      while (!_stopped && queue.length > 0) {
        final now = _now();
        if (_retryAt != null && now.isBefore(_retryAt!)) return;
        final points = queue.first(batch), used = token;
        final answer = await send(used, points);
        if (_stopped) return;
        switch (answer.outcome) {
          case SendOutcome.taken || SendOutcome.refused:
            _retryAt = null;
            _retry = _firstRetry;
            if (answer.outcome == SendOutcome.taken) _sentAt = _now();
            await queue.remove(points);
            _tell();
          case SendOutcome.later:
            // Up to half as long again, so that phones which lost the server
            // together do not all come back together.
            _retryAt = _now().add(
              (answer.wait ?? _retry) * (1 + _random.nextDouble() / 2),
            );
            if (answer.wait == null) {
              _retry *= 2;
              if (_retry > _longestRetry) _retry = _longestRetry;
            }
            _tell();
            return;
          case SendOutcome.ended:
            // With a newer token in hand, only the old one has ended.
            if (used == token) return onEnded(used);
        }
      }
    } finally {
      _sending = false;
    }
  }
}
