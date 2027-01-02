import 'package:flutter/foundation.dart';

import '../data/partner_exception.dart';
import '../data/partner_repository.dart';
import '../location/location_sharing.dart';
import '../../features/terms/terms_page.dart' show Terms;
import '../models/account.dart';
import 'scan_queue.dart';
import 'shipment_cache.dart';
import '../errors/error_report.dart';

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

  /// Signed in and agreed to the terms: now the app may ask for things.
  bool get ready => status == SessionStatus.signedIn && account!.terms.agreed;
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
    } catch (e, s) {
      // Never stay on the first page without a word.
      noteError(e, stack: s, what: 'start');
      account = null;
      status = SessionStatus.startFailed;
      notifyListeners();
    }
  }

  /// Names may have been changed by FLEET1 or on another phone. Nothing on the
  /// screen is lost, and without network the old names stay.
  Future<void> refresh() async {
    final before = account;
    if (before == null) return;
    final Account? now;
    try {
      now = await _repository.currentAccount();
    } on PartnerException {
      return;
    }
    if (now == null || account != before || now.userId != before.userId) return;
    if (now.role != before.role) return _use(now);
    if (now.name == before.name &&
        now.phone == before.phone &&
        now.terms.agreed == before.terms.agreed &&
        now.organisationName == before.organisationName) {
      return;
    }
    account = now;
    notifyListeners();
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

  /// Agrees to the terms that were on the screen.
  Future<void> agreeToTerms() async {
    final version = account!.terms.version;
    await _repository.agreeToTerms(version);
    account = account?.withTerms(Terms(version: version));
    notifyListeners();
  }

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
