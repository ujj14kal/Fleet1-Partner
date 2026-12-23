import 'package:flutter/foundation.dart';

import '../data/partner_exception.dart';
import '../utils/idempotency.dart';

/// Runs one kind of write from a screen, one at a time.
///
/// While [sending] the button is locked. When no answer arrives, the key is kept
/// so pressing the button again with the same details repeats the same request
/// instead of making a second one. Changed details, or a clear answer from the
/// server, start a new key.
class SendAction extends ChangeNotifier {
  bool _sending = false;
  bool _disposed = false;
  String? _key;
  String? _request;

  bool get sending => _sending;

  /// Returns null, without calling [send], when a send is already running.
  /// [request] must describe every value being sent.
  Future<T?> run<T>(String request, Future<T> Function(String key) send) async {
    if (_sending) return null;
    if (_key == null || _request != request) {
      _key = newKey();
      _request = request;
    }
    _setSending(true);
    try {
      final result = await send(_key!);
      _key = null;
      return result;
    } on PartnerException catch (e) {
      if (!e.canRetry) _key = null;
      rethrow;
    } finally {
      _setSending(false);
    }
  }

  void _setSending(bool value) {
    _sending = value;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
