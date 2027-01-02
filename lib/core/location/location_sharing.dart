import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/partner_exception.dart';
import '../data/partner_repository.dart';
import '../models/account.dart';
import '../models/shipment.dart';
import 'location_access.dart';
import 'location_host.dart';
import 'location_share.dart';
import 'trip_tracker.dart';

/// Shares the driver's location from the way to the pickup until delivery. Screens ask it to
/// start; it stops by itself.
class LocationSharing extends ChangeNotifier {
  final PartnerRepository _repository;
  final LocationAccess access;
  final LocationHost? _host;

  LocationSharing(
    this._repository, {
    this.access = const PhoneLocationAccess(),
    LocationHost? host,
  }) : _host = host {
    host?.onStatus = (status) {
      if (_share == null) return;
      _status = status;
      notifyListeners();
      // The truck is heard again: what was wrong before may be solved.
      if (status.trouble == null && _problem != null) unawaited(resume());
    };
    host?.onEnded = _forget;
    // The switch can be used from the notification bar, over the open app.
    if (host != null) {
      _switched = access.switched.listen(
        (_) {
          resume();
          // At that very moment the phone may still give the old answer.
          _lookAgain?.cancel();
          _lookAgain = Timer(const Duration(seconds: 2), resume);
        },
        onError: (Object _) {}, // coming back to the app looks as well
      );
    }
  }

  StreamSubscription<void>? _switched;
  Timer? _lookAgain;

  @override
  void dispose() {
    _switched?.cancel();
    _lookAgain?.cancel();
    super.dispose();
  }

  LocationShare? _share;
  TrackStatus _status = const TrackStatus();
  AccessProblem? _problem;
  bool _batterySaves = false;
  DateTime? _askedAt, _askedBatteryAt;
  String? _userId;
  (Shipment, bool)? _wanted;

  /// Starting, stopping and coming back to the app happen one after another.
  Future<void>? _turn;
  Future<void> _inTurn(Future<void> Function() step) {
    final mine = _turn?.then((_) => step()) ?? step();
    _turn = mine.catchError((Object _) {});
    return mine;
  }

  /// False on a computer and in tests that are not about this.
  bool get available => _host != null;

  /// [truckId]: the truck of that shipment.
  bool isOnFor(String shipmentId, [String? truckId]) {
    final share = _share;
    if (share == null) return false;
    return share.shipments.containsKey(shipmentId) ||
        share.wholeTruck && truckId != null && share.truckId == truckId;
  }

  TrackStatus get status => _status;

  /// What keeps a trip that is on from being shared.
  AccessProblem? get problem =>
      _problem ??
      switch (_status.trouble) {
        null => null,
        LocationTrouble.off => AccessProblem.off,
        LocationTrouble.notAllowed => AccessProblem.notAllowed,
      };

  /// The phone's battery saving may stop the sharing.
  bool get batterySaves => _share != null && _batterySaves;

  /// True while a step of the trip already asks for what is missing.
  bool isAsking = false;

  /// Whether the app may ask by itself now. Not again for ten minutes, so that
  /// nobody who said no is asked at every turn. A problem that comes back
  /// after it was solved is a new one.
  bool mayAsk({bool battery = false}) {
    final before = battery ? _askedBatteryAt : _askedAt, now = DateTime.now();
    if (before != null && now.difference(before).inMinutes < 10) return false;
    battery ? _askedBatteryAt = now : _askedAt = now;
    return true;
  }

  /// Opens the place where battery saving can be switched off for this app.
  Future<void> allowBattery() async {
    await access.allowBattery();
    _batterySaves = await access.batterySaves();
    notifyListeners();
  }

  /// Called at sign-in, or with null at sign-out.
  Future<void> open(Account? account) async {
    if (_host != null) await _inTurn(() => _open(account));
  }

  Future<void> _open(Account? account) async {
    if (account == null || !account.isDriver) {
      _userId = null;
      _wanted = null;
      if (_share != null || await LocationShare.load() != null) await _stop();
      return;
    }
    _userId = account.userId;
    final saved = await LocationShare.load();
    if (saved == null) return;
    if (saved.userId != account.userId) return _stop();
    _share = saved;
    await _resume();
  }

  /// Called whenever the app is opened again. Starts what the phone stopped:
  /// after a restart, a "Force stop" or its battery saving.
  Future<void> resume() async {
    if (_host == null || _userId == null) return;
    final wanted = _wanted;
    _wanted = null;
    try {
      if (_share != null) {
        await _inTurn(_resume);
      } else if (wanted != null && await access.check() == null) {
        await start(wanted.$1, wholeTruck: wanted.$2);
      }
    } on PartnerException {
      // The card on the shipment still says it is off.
    }
  }

  /// The person went to the settings to allow it.
  void startAfterSettings(Shipment s, {bool wholeTruck = false}) =>
      _wanted = (s, wholeTruck);

  Future<void> _resume() async {
    final host = _host!;
    if (_share == null) return;
    final saved = await LocationShare.load();
    if (saved == null) return _forget(); // ended while the app was closed
    _share = saved;
    _problem = await access.check();
    // Solved: the warning goes now, not with the next report of the truck.
    if (_problem == null) {
      _askedAt = null;
      _status = TrackStatus(waiting: _status.waiting, sentAt: _status.sentAt);
    }
    _batterySaves = await access.batterySaves();
    if (_problem == null && !await host.isRunning) await host.start(saved);
    notifyListeners();
  }

  /// Starts for a shipment that is on the truck, or that it is driving to. The location must be allowed
  /// already. Throws [PartnerException] when the server cannot be reached or
  /// refuses. [wholeTruck]: for every shipment on that truck, until the server
  /// says that the last one is delivered.
  Future<void> start(Shipment s, {bool wholeTruck = false}) =>
      _inTurn(() => _start(s, wholeTruck));

  Future<void> _start(Shipment s, bool wholeTruck) async {
    final host = _host, userId = _userId;
    if (host == null || userId == null) return;

    final old = _share;
    if (old != null && old.truckId == s.truckId && await host.isRunning) {
      // The same truck is already followed. One more shipment is on it.
      _share = old.copyWith(
        shipments: {...old.shipments, s.id: s.code},
        wholeTruck: wholeTruck || old.wholeTruck,
      );
    } else {
      final token = await _repository.startLocationSharing(s.id);
      if (old == null || old.truckId != s.truckId) {
        if (old != null) await host.stop();
        await host.forgetPoints();
        _share = LocationShare.of(
          s,
          userId: userId,
          token: token,
          wholeTruck: wholeTruck,
        );
      } else {
        _share = old.copyWith(
          token: token,
          shipments: {...old.shipments, s.id: s.code},
          wholeTruck: wholeTruck || old.wholeTruck,
        );
      }
      _status = const TrackStatus();
    }
    _problem = null;
    await _share!.save();
    final started = await host.start(_share!);
    _batterySaves = await access.batterySaves();
    notifyListeners();
    if (!started) throw const PartnerException(ErrorCode.unknown);
  }

  /// Called with every fresh shipment. One that left the truck is no longer
  /// shared; after the last one the sharing stops.
  Future<void> saw(Shipment s) async {
    if (isOnFor(s.id)) await _inTurn(() => _saw(s));
  }

  Future<void> _saw(Shipment s) async {
    final share = _share;
    if (share == null || share.wholeTruck) return;
    if (!share.shipments.containsKey(s.id)) return;
    if (s.isFollowed && s.driverId == share.userId) return;
    final left = {...share.shipments}..remove(s.id);
    if (left.isEmpty) return _stop();
    _share = share.copyWith(shipments: left);
    await _share!.save();
    await _host!.start(_share!);
    notifyListeners();
  }

  /// Before the login is gone: the server is told while it still can be.
  Future<void> signOut() async {
    if (_share != null) await _inTurn(_signOut);
  }

  Future<void> _signOut() async {
    if (_share == null) return;
    try {
      await _repository.stopLocationSharing();
    } on PartnerException {
      // The phone stops anyway, and the server hears nothing more.
    }
    await _stop();
  }

  Future<void> _stop() async {
    await _host!.stop();
    await _host.forgetPoints();
    await LocationShare.forget();
    _forget();
  }

  void _forget() {
    _share = null;
    _status = const TrackStatus();
    _problem = null;
    notifyListeners();
  }
}
