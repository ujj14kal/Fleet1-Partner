import 'dart:async';
import 'dart:io';

import 'package:geolocator/geolocator.dart';

import 'track_point.dart';
import 'trip_tracker.dart';

/// The phone's GPS.
class PhoneLocation implements LocationSource {
  /// Without an open screen, Google's location service can answer "off" when it
  /// only wants to suggest a better setting. Then Android's own is used.
  bool _plainAndroid = false;

  /// An iPhone in the background may refuse to start again, so it keeps running.
  @override
  bool get paced => Platform.isAndroid;

  @override
  Stream<TrackPoint> listen(Pace pace) =>
      Geolocator.getPositionStream(
        locationSettings: Platform.isAndroid
            ? AndroidSettings(
                accuracy: LocationAccuracy.high,
                intervalDuration: pace.every,
                forceLocationManager: _plainAndroid,
              )
            : AppleSettings(
                accuracy: LocationAccuracy.high,
                activityType: ActivityType.automotiveNavigation,
                showBackgroundLocationIndicator: true,
              ),
      ).transform(
        StreamTransformer.fromHandlers(
          handleData: (p, sink) => sink.add(_point(p)),
          handleError: (e, _, sink) async {
            if (e is PermissionDeniedException) {
              sink.addError(LocationTrouble.notAllowed);
            } else if (e is LocationServiceDisabledException &&
                !await Geolocator.isLocationServiceEnabled()) {
              sink.addError(LocationTrouble.off);
            } else {
              _plainAndroid = e is LocationServiceDisabledException;
              sink.addError(e);
            }
          },
        ),
      );

  static TrackPoint _point(Position p) => TrackPoint(
    latitude: p.latitude,
    longitude: p.longitude,
    accuracy: p.accuracy,
    speedKmh: p.speed < 0 ? null : p.speed * 3.6,
    // Standing still, the phone does not know which way the truck points.
    heading: p.speed < 1 || p.heading < 0 ? null : p.heading,
    at: p.timestamp,
  );
}
