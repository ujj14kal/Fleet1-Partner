import 'dart:math';

import 'package:http/http.dart' show ClientException;
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

final _random = Random();

/// Tries again when the server was too busy to start the work or the network
/// dropped for a moment, so a short rush is a short wait and not an error.
/// Only for calls that may safely reach the server twice.
///
/// Each wait is longer than the last and partly random, so that phones refused
/// together do not all come back together. A call that ran out of time is not
/// repeated: that would only add work to a slow server.
Future<T> withRetries<T>(
  Future<T> Function() call, {
  List<Duration> waits = const [
    Duration(milliseconds: 400),
    Duration(milliseconds: 1200),
  ],
}) async {
  for (final wait in waits) {
    try {
      return await call();
    } catch (e) {
      if (!_isPassing(e)) rethrow;
      await Future<void>.delayed(wait * (0.5 + _random.nextDouble()));
    }
  }
  return call();
}

bool _isPassing(Object e) => switch (e) {
  // No free database connection, or a gateway that is busy for a moment.
  PostgrestException(:final code) => const {
    'PGRST000',
    'PGRST001',
    'PGRST002',
    'PGRST003',
    '53300',
    '502',
    '503',
    '504',
  }.contains(code),
  // Includes a lost connection on every platform.
  ClientException() => true,
  _ => false,
};
