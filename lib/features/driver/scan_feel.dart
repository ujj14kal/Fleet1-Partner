import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Tells the driver by feel whether a label was accepted: one short buzz for yes,
/// two longer ones for no.
abstract final class ScanFeel {
  /// Android's own touch feedback is silent when the phone has touch vibration
  /// off, so MainActivity runs the motor itself.
  @visibleForTesting
  static const channel = MethodChannel('fleet1/scan_feel');

  static Future<void> of({required bool accepted}) async {
    try {
      if (defaultTargetPlatform == TargetPlatform.android) {
        await channel.invokeMethod<void>(accepted ? 'accepted' : 'refused');
      } else {
        await (accepted
            ? HapticFeedback.mediumImpact()
            : HapticFeedback.vibrate());
      }
    } on PlatformException {
      // A phone that cannot vibrate still shows the answer.
    } on MissingPluginException {
      // The same.
    }
  }
}
