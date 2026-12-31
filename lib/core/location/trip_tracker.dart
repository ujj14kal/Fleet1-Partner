import 'dart:async';
import 'dart:math';

import 'point_sender.dart';
import 'track_point.dart';
import 'track_queue.dart';
import '../errors/error_report.dart';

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
  final Future<void> Function(Duration) _pause;

  TripTracker({
    required this.token,
    required this.queue,
    required this.source,
    required this.send,
    required this.onEnded,
    required this.onStatus,
    DateTime Function()? now,
    Random? random,
    Future<void> Function(Duration)? pause,
  }) : _now = now ?? DateTime.now,
       _pause = pause ?? Future<void>.delayed,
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

  /// When the server itself is in trouble, so that a whole fleet that knocks
  /// again does not keep it down.
  static const _longestBusy = Duration(minutes: 4);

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
  int _size = batch; // points in the next request
  int _unreadable = 0; // single points refused since the last good answer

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
    // Switched off or not allowed is the driver's choice, and is only counted.
    final trouble = error is LocationTrouble;
    noteError(
      error,
      what: 'phone_location',
      code: trouble ? 'LOCATION_${error.name.toUpperCase()}' : null,
      expected: trouble ? true : null,
    );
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

  /// Up to half as long again, so that phones which lost the server together do
  /// not all come back together.
  void _waitLonger({required bool busy, Duration? asked}) {
    final longest = busy ? _longestBusy : _longestRetry;
    if (_retry > longest) _retry = longest;
    _retryAt = _now().add((asked ?? _retry) * (1 + _random.nextDouble() / 2));
    if (asked != null) return;
    _retry *= 2;
    if (_retry > longest) _retry = longest;
  }

  /// Sends everything that waits, oldest first, one request at a time.
  Future<void> _flush() async {
    if (_sending) return;
    _sending = true;
    try {
      while (!_stopped && queue.length > 0) {
        final now = _now();
        if (_retryAt != null && now.isBefore(_retryAt!)) return;
        final points = queue.first(_size), used = token;
        final answer = await send(used, points);
        if (_stopped) return;
        switch (answer.outcome) {
          case SendOutcome.taken:
            _retryAt = null;
            _retry = _firstRetry;
            _unreadable = 0;
            _size = min(batch, _size * 2);
            _sentAt = _now();
            await queue.remove(points);
            _tell();
            // A long wait without network is sent little by little: many trucks
            // may be back at the same moment.
            if (queue.length > 0 && points.length >= batch) {
              await _pause(
                const Duration(seconds: 1) * (1 + _random.nextDouble()),
              );
            }
          case SendOutcome.refused when points.length > 1:
            // One bad point must not cost the good ones: look for it in halves.
            _size = points.length ~/ 2;
          case SendOutcome.refused:
            await queue.remove(points);
            _tell();
            // Many in a row: something else is wrong, so do not hurry.
            if (++_unreadable >= 3) {
              _waitLonger(busy: true);
              return;
            }
          case SendOutcome.later:
            _waitLonger(busy: answer.busy, asked: answer.wait);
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
