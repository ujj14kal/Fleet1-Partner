import 'dart:convert';
import 'dart:math';

/// One place the phone was at, as `send_truck_positions` takes it.
class TrackPoint {
  final double latitude, longitude;
  final double? speedKmh, heading;
  final DateTime at;

  /// How far off the phone thinks it may be, in metres. Not sent.
  final double accuracy;

  const TrackPoint({
    required this.latitude,
    required this.longitude,
    required this.at,
    this.speedKmh,
    this.heading,
    this.accuracy = 0,
  });

  /// The same place at another time, standing still.
  TrackPoint stillAt(DateTime time) => TrackPoint(
    latitude: latitude,
    longitude: longitude,
    speedKmh: 0,
    at: time,
    accuracy: accuracy,
  );

  double metresTo(TrackPoint other) {
    const earth = 6371000.0, rad = pi / 180;
    final dLat = (other.latitude - latitude) * rad;
    final dLng = (other.longitude - longitude) * rad;
    final a =
        pow(sin(dLat / 2), 2) +
        cos(latitude * rad) * cos(other.latitude * rad) * pow(sin(dLng / 2), 2);
    return 2 * earth * asin(min(1, sqrt(a)));
  }

  Map<String, dynamic> toJson() => {
    'latitude': double.parse(latitude.toStringAsFixed(6)),
    'longitude': double.parse(longitude.toStringAsFixed(6)),
    if (speedKmh != null)
      'speed_kmh': double.parse(speedKmh!.toStringAsFixed(1)),
    if (heading != null) 'heading': heading!.round() % 360,
    'recorded_at': at.toUtc().toIso8601String(),
  };

  /// Null for a line that was cut off, for example by a flat battery.
  static TrackPoint? tryParse(String line) {
    try {
      final j = jsonDecode(line) as Map<String, dynamic>;
      return TrackPoint(
        latitude: (j['latitude'] as num).toDouble(),
        longitude: (j['longitude'] as num).toDouble(),
        speedKmh: (j['speed_kmh'] as num?)?.toDouble(),
        heading: (j['heading'] as num?)?.toDouble(),
        at: DateTime.parse(j['recorded_at'] as String),
      );
    } catch (_) {
      return null;
    }
  }
}
