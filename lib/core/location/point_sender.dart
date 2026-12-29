import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import 'track_point.dart';

enum SendOutcome {
  /// The server has the points.
  taken,

  /// No network, or the server is busy. Send the same points later.
  later,

  /// The server cannot read at least one of these points.
  refused,

  /// The goods are off this truck, or another phone took over.
  ended,
}

class SendAnswer {
  final SendOutcome outcome;

  /// How long the server asked to wait, with [SendOutcome.later].
  final Duration? wait;

  /// The server was reached but is not well: overloaded, restarting or too slow.
  final bool busy;
  const SendAnswer(this.outcome, [this.wait]) : busy = false;
  const SendAnswer.busy()
    : outcome = SendOutcome.later,
      wait = null,
      busy = true;
}

typedef SendPoints =
    Future<SendAnswer> Function(String token, List<TrackPoint> points);

/// Calls `send_truck_positions` with the trip's own token. The driver's login
/// is not used, so nothing here can disturb it or run out during a long trip.
class PointSender {
  final Uri _address;
  final String _key;
  final http.Client _client;

  PointSender(String url, this._key, {http.Client? client})
    : _address = Uri.parse('$url/rest/v1/rpc/send_truck_positions'),
      // One connection is kept open between points: less data and battery.
      _client =
          client ??
          IOClient(HttpClient()..idleTimeout = const Duration(seconds: 50));

  Future<SendAnswer> call(String token, List<TrackPoint> points) async {
    const later = SendAnswer(SendOutcome.later);
    try {
      final r = await _client
          .post(
            _address,
            headers: {'apikey': _key, 'content-type': 'application/json'},
            body: jsonEncode({'p_token': token, 'p_points': points}),
          )
          .timeout(const Duration(seconds: 15));
      if (r.statusCode == 400) return const SendAnswer(SendOutcome.refused);
      if (r.statusCode != 200) return const SendAnswer.busy();
      final j = jsonDecode(r.body) as Map<String, dynamic>;
      if (j['active'] != true) return const SendAnswer(SendOutcome.ended);
      final wait = j['wait_seconds'] as num?;
      return wait == null
          ? const SendAnswer(SendOutcome.taken)
          : SendAnswer(SendOutcome.later, Duration(seconds: wait.toInt()));
    } on TimeoutException {
      return const SendAnswer.busy();
    } catch (_) {
      return later;
    }
  }

  void close() => _client.close();
}
