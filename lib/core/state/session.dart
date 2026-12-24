import 'package:flutter/foundation.dart';

import '../data/partner_exception.dart';
import '../data/partner_repository.dart';
import '../location/location_sharing.dart';
import '../models/account.dart';
import 'scan_queue.dart';
import 'shipment_cache.dart';

enum SessionStatus { starting, startFailed, signedOut, signedIn }

/// Who is signed in. The router listens to this to choose the screens.
class Session extends ChangeNotifier {
  final PartnerRepository _repository;
  final ScanQueue _queue;
  final ShipmentCache _cache;
  final LocationSharing _location;

  /// Runs before signing out, while the server still knows the person.
  final Future<void> Function() _leaving;
  Session(
    this._repository,
    this._queue,
    this._cache,
    this._location, {
    Future<void> Function() leaving = _nothing,
  }) : _leaving = leaving;
  static Future<void> _nothing() async {}

  SessionStatus status = SessionStatus.starting;
  Account? account;

  /// Picks up an earlier sign-in, if there is one.
  Future<void> restore() async {
    status = SessionStatus.starting;
    notifyListeners();
    try {
      await _use(await _repository.currentAccount());
    } on PartnerException catch (e) {
      account = null;
      status = e.canRetry ? SessionStatus.startFailed : SessionStatus.signedOut;
      notifyListeners();
    }
  }

  Future<void> signIn(String email, String password) async =>
      _use(await _repository.signIn(email, password));

  Future<void> signInWithPhone(String code) async =>
      _use(await _repository.signInWithPhone(code));

  /// Does nothing when the person closed the list of accounts.
  Future<void> signInWithGoogle() async {
    final account = await _repository.signInWithGoogle();
    if (account != null) await _use(account);
  }

  Future<void> setPassword(String email, String code, String password) async =>
      _use(await _repository.setPassword(email, code, password));

  /// Scans still waiting stay on the phone for this person's next sign-in.
  Future<void> signOut() async {
    await _location.signOut();
    await _leaving();
    try {
      await _repository.signOut();
    } on PartnerException {
      // The phone forgets the login even if the server cannot be told.
    }
    await _use(null);
  }

  Future<void> _use(Account? next) async {
    _cache.clear();
    if (next != null && next.isDriver) {
      await _queue.open(next.userId);
    } else {
      _queue.close();
    }
    await _location.open(next);
    account = next;
    status = next == null ? SessionStatus.signedOut : SessionStatus.signedIn;
    notifyListeners();
  }
}
