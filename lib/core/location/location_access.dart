import 'dart:io';

import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:geolocator/geolocator.dart';

/// What stands between the app and the phone's location.
enum AccessProblem {
  /// Not asked yet, or refused once. The phone can ask.
  notAllowed,

  /// Refused for good. Only the phone's settings can change it.
  blocked,

  /// Only the rough area was allowed, which is no use on a map.
  roughOnly,

  /// Location is switched off for the whole phone.
  off,
}

/// Asks the phone about permissions. Replaced in tests.
abstract interface class LocationAccess {
  /// Null when the location can be used now. Shows nothing.
  Future<AccessProblem?> check();

  /// Shows the phone's own questions, then checks again.
  Future<AccessProblem?> request();

  /// The place in the settings where [problem] can be solved.
  Future<void> openSettings(AccessProblem problem);

  /// The app's page in the settings, which has the battery choice.
  Future<void> openBatterySettings();
}

/// "While using the app" is enough: sharing starts with the app open and a
/// notification stays on. "Allow all the time" is never asked for.
class PhoneLocationAccess implements LocationAccess {
  const PhoneLocationAccess();

  @override
  Future<AccessProblem?> check() async =>
      _problem(await Geolocator.checkPermission());

  Future<AccessProblem?> _problem(LocationPermission permission) async {
    if (permission == LocationPermission.deniedForever) {
      return AccessProblem.blocked;
    }
    if (permission != LocationPermission.whileInUse &&
        permission != LocationPermission.always) {
      return AccessProblem.notAllowed;
    }
    if (await Geolocator.getLocationAccuracy() ==
        LocationAccuracyStatus.reduced) {
      return AccessProblem.roughOnly;
    }
    return await Geolocator.isLocationServiceEnabled()
        ? null
        : AccessProblem.off;
  }

  @override
  Future<AccessProblem?> request() async {
    final problem = await _problem(await Geolocator.requestPermission());
    // Without this permission sharing still works; the driver only does not see
    // the notification in the list.
    if (Platform.isAndroid && problem == null) {
      final now = await FlutterForegroundTask.checkNotificationPermission();
      if (now == NotificationPermission.denied) {
        await FlutterForegroundTask.requestNotificationPermission();
      }
    }
    return problem;
  }

  @override
  Future<void> openSettings(AccessProblem problem) async {
    problem == AccessProblem.off
        ? await Geolocator.openLocationSettings()
        : await Geolocator.openAppSettings();
  }

  @override
  Future<void> openBatterySettings() => Geolocator.openAppSettings();
}
