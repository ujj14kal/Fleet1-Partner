import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:path_provider/path_provider.dart';

import '../config/app_config.dart';
import '../config/supabase_config.dart';
import 'location_share.dart';
import 'phone_location.dart';
import 'point_sender.dart';
import 'track_queue.dart';
import 'trip_tracker.dart';
import '../errors/error_report.dart';
import '../errors/reports.dart';
import '../errors/start_safely.dart';

/// Runs the [TripTracker] while the app is open, in the background or closed.
/// It follows the saved [LocationShare]. Replaced in tests.
abstract interface class LocationHost {
  /// Called with news from the trip.
  set onStatus(void Function(TrackStatus status) listener);

  /// Called after the server ended the trip and the host stopped itself.
  set onEnded(void Function() listener);

  Future<bool> get isRunning;

  /// Starts, or reads the changed share when already running. The app must be
  /// on the screen. False when the phone refused.
  Future<bool> start(LocationShare share);
  Future<void> stop();

  /// Throws away points that were not sent.
  Future<void> forgetPoints();
}

/// The right host for this phone, or null where sharing is not supported.
LocationHost? phoneLocationHost() => kIsWeb
    ? null
    : Platform.isAndroid
    ? AndroidLocationHost()
    : Platform.isIOS
    ? IphoneLocationHost()
    : null;

Future<TrackQueue> _openQueue() async {
  final folder = await getApplicationSupportDirectory();
  return TrackQueue(File('${folder.path}/waiting_locations.jsonl'));
}

/// Sample trips have no server: points are used up and go nowhere.
Future<SendAnswer> _sampleSend(String _, List<Object> _) async =>
    const SendAnswer(SendOutcome.taken);

Future<TripTracker> _newTracker(
  LocationShare share, {
  required void Function(String token) onEnded,
  required void Function(TrackStatus status) onStatus,
}) async => TripTracker(
  token: share.token,
  queue: await _openQueue(),
  source: PhoneLocation(),
  send: AppConfig.useSampleData
      ? _sampleSend
      : PointSender(SupabaseConfig.url, SupabaseConfig.anonKey).call,
  onEnded: onEnded,
  onStatus: onStatus,
);

const _tick = Duration(seconds: 15);

// ── Android ─────────────────────────────────────────────────

/// A foreground service of type `location`: Android lets it use the location
/// with the screen off and after the app is swiped away, because it was started
/// from the open app and its notification stays on.
class AndroidLocationHost implements LocationHost {
  void Function(TrackStatus)? _onStatus;
  void Function()? _onEnded;

  AndroidLocationHost() {
    FlutterForegroundTask.initCommunicationPort();
    FlutterForegroundTask.addTaskDataCallback((data) {
      if (data == _ended) {
        _onEnded?.call();
      } else if (data is Map) {
        _onStatus?.call(TrackStatus.fromJson(data));
      }
    });
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'trip_location',
        channelName: 'Location during a trip',
        channelDescription:
            'Stays on while the customer can see where the truck is.',
        onlyAlertOnce: true,
      ),
      iosNotificationOptions: const IOSNotificationOptions(),
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.repeat(_tick.inMilliseconds),
        // Android does not allow these starts without "all the time".
        autoRunOnBoot: false,
        allowAutoRestart: false,
        stopWithTask: false,
      ),
    );
  }

  static const _ended = 'ended', _changed = 'changed';

  @override
  set onStatus(void Function(TrackStatus) listener) => _onStatus = listener;
  @override
  set onEnded(void Function() listener) => _onEnded = listener;

  @override
  Future<bool> get isRunning => FlutterForegroundTask.isRunningService;

  @override
  Future<bool> start(LocationShare share) async {
    if (await isRunning) {
      FlutterForegroundTask.sendDataToTask(_changed);
      return true;
    }
    final result = await FlutterForegroundTask.startService(
      serviceId: 4101,
      serviceTypes: [ForegroundServiceTypes.location],
      notificationTitle: share.title,
      notificationText: _notificationText(null),
      notificationIcon: const NotificationIcon(
        metaDataName: 'in.fleet1.notification_icon',
      ),
      callback: tripServiceMain,
    );
    if (result is ServiceRequestFailure) {
      noteError(result.error, what: 'start_location_service');
    }
    return result is ServiceRequestSuccess;
  }

  @override
  Future<void> stop() async => FlutterForegroundTask.stopService();

  @override
  Future<void> forgetPoints() async => (await _openQueue()).clear();
}

String _notificationText(LocationTrouble? trouble) => switch (trouble) {
  null => 'Stops by itself after delivery.',
  LocationTrouble.off => 'Location is switched off. Switch it on to continue.',
  LocationTrouble.notAllowed => 'Location is not allowed. Open the app.',
};

/// Where the service begins. It has its own memory, apart from the app's.
@pragma('vm:entry-point')
void tripServiceMain() {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  listenForErrors();
  startTripReports();
  FlutterForegroundTask.setTaskHandler(_TripService());
}

class _TripService extends TaskHandler {
  TripTracker? _tracker;
  LocationTrouble? _shown;

  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    final share = await LocationShare.load();
    if (share == null) {
      await FlutterForegroundTask.stopService();
      return;
    }
    tripReportsOf(share.userId);
    _tracker = await _newTracker(share, onEnded: _end, onStatus: _tell);
    await _tracker!.start();
  }

  void _tell(TrackStatus status) {
    FlutterForegroundTask.sendDataToMain(status.toJson());
    if (status.trouble == _shown) return;
    _shown = status.trouble;
    FlutterForegroundTask.updateService(
      notificationText: _notificationText(_shown),
    );
  }

  Future<void> _end(String token) async {
    final share = await LocationShare.load();
    // The driver may have started again a moment ago.
    if (share != null && share.token != token) return _use(share);
    await _tracker?.stop();
    await _tracker?.queue.clear();
    await LocationShare.forget();
    FlutterForegroundTask.sendDataToMain(AndroidLocationHost._ended);
    await FlutterForegroundTask.stopService();
  }

  void _use(LocationShare share) {
    _tracker?.token = share.token;
    FlutterForegroundTask.updateService(notificationTitle: share.title);
  }

  @override
  void onReceiveData(Object data) {
    if (data != AndroidLocationHost._changed) return;
    LocationShare.load().then((share) {
      if (share != null) _use(share);
    });
  }

  @override
  void onRepeatEvent(DateTime timestamp) => _tracker?.tick();

  @override
  void onNotificationPressed() => FlutterForegroundTask.launchApp();

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async =>
      _tracker?.stop();
}

// ── iPhone ──────────────────────────────────────────────────

/// On an iPhone the app itself keeps running in the background while it uses
/// the location. Swiping it away ends it, until the app is opened again.
class IphoneLocationHost implements LocationHost {
  void Function(TrackStatus)? _onStatus;
  void Function()? _onEnded;
  TripTracker? _tracker;
  Timer? _timer;

  @override
  set onStatus(void Function(TrackStatus) listener) => _onStatus = listener;
  @override
  set onEnded(void Function() listener) => _onEnded = listener;

  @override
  Future<bool> get isRunning async => _tracker != null;

  @override
  Future<bool> start(LocationShare share) async {
    if (_tracker != null) {
      _tracker!.token = share.token;
      return true;
    }
    final tracker = _tracker = await _newTracker(
      share,
      onStatus: (s) => _onStatus?.call(s),
      onEnded: (_) async {
        await stop();
        await forgetPoints();
        await LocationShare.forget();
        _onEnded?.call();
      },
    );
    await tracker.start();
    _timer = Timer.periodic(_tick, (_) => tracker.tick());
    return true;
  }

  @override
  Future<void> stop() async {
    _timer?.cancel();
    final tracker = _tracker;
    _tracker = null;
    await tracker?.stop();
  }

  @override
  Future<void> forgetPoints() async => (await _openQueue()).clear();
}
