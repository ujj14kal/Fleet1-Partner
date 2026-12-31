import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:geolocator/geolocator.dart';

import '../phone/phone_settings.dart';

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

  /// Says something each time Location is switched on or off for the phone.
  Stream<void> get switched;

  /// Shows the phone's own questions, then checks again.
  Future<AccessProblem?> request();

  /// The phone's own question for [problem], or the place in the settings where
  /// it can be solved.
  Future<void> openSettings(AccessProblem problem);

  /// Whether the phone's battery saving may stop the sharing.
  Future<bool> batterySaves();

  /// The phone asks whether the app may go on in the background.
  Future<void> allowBattery();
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
  Stream<void> get switched => Geolocator.getServiceStatusStream();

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
    if (problem == AccessProblem.off) return _switchOn();
    Platform.isAndroid
        ? await PhoneSettings.turnOn(PhoneSetting.exactLocation)
        : await Geolocator.openAppSettings();
  }

  /// Asking for a position while Location is off makes Google's services offer
  /// to switch it on, right there. Phones without them get the settings page.
  Future<void> _switchOn() async {
    if (!Platform.isAndroid) {
      await Geolocator.openLocationSettings();
      return;
    }
    final clock = Stopwatch()..start();
    var ended = false;
    unawaited(
      Geolocator.getCurrentPosition(
            locationSettings: const LocationSettings(
              timeLimit: Duration(minutes: 1),
            ),
          )
          .then<void>((_) {}, onError: (Object _) {})
          .whenComplete(() => ended = true),
    );
    while (!ended && !await Geolocator.isLocationServiceEnabled()) {
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
    // Nobody reads and answers a question that fast: there was none.
    if (ended &&
        clock.elapsedMilliseconds < 700 &&
        !await Geolocator.isLocationServiceEnabled()) {
      await Geolocator.openLocationSettings();
    }
  }

  @override
  Future<bool> batterySaves() async =>
      Platform.isAndroid &&
      !await FlutterForegroundTask.isIgnoringBatteryOptimizations;

  @override
  Future<void> allowBattery() async {
    try {
      await FlutterForegroundTask.requestIgnoreBatteryOptimization();
    } on PlatformException {
      // A phone without that question.
      await Geolocator.openAppSettings();
    }
  }
}
