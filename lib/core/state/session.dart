import 'package:flutter/foundation.dart';

import '../data/partner_exception.dart';
import '../data/partner_repository.dart';
import '../models/account.dart';
import 'scan_queue.dart';
import 'shipment_cache.dart';

enum SessionStatus { starting, startFailed, signedOut, signedIn }

/// Who is signed in. The router listens to this to choose the screens.
class Session extends ChangeNotifier {
  final PartnerRepository _repository;
  final ScanQueue _queue;
  final ShipmentCache _cache;
  Session(this._repository, this._queue, this._cache);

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

  Future<void> setPassword(String email, String code, String password) async =>
      _use(await _repository.setPassword(email, code, password));

  /// Scans still waiting stay on the phone for this person's next sign-in.
  Future<void> signOut() async {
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
    account = next;
    status = next == null ? SessionStatus.signedOut : SessionStatus.signedIn;
    notifyListeners();
  }
}
