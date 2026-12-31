import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../core/errors/error_report.dart';
import '../../core/phone/phone_settings.dart';
import '../../design/design.dart';

/// Live camera that reports each QR once while it stays in view.
class ScanCamera extends StatefulWidget {
  final ValueChanged<String> onCode;
  const ScanCamera({super.key, required this.onCode});

  @override
  State<ScanCamera> createState() => _ScanCameraState();
}

class _ScanCameraState extends State<ScanCamera> with WidgetsBindingObserver {
  static const _sameCodePause = Duration(seconds: 2);
  static const _zoomStep = 0.2;

  final _controller = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
  );

  /// When each label was last in view.
  final Map<String, DateTime> _seen = {};

  /// From 0 (all the way out) to 1 (as close as the camera goes).
  double _zoom = 0;
  double _zoomAtPinch = 0;

  /// The phone was asked, or its settings opened, to allow the camera.
  bool _allowing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller.addListener(_noteTrouble);
  }

  /// Not allowing the camera is the driver's choice, and is only counted.
  void _noteTrouble() {
    final error = _controller.value.error;
    if (error == null) return;
    noteError(
      error,
      what: 'scan_camera',
      code: error.errorCode.name,
      expected: error.errorCode == MobileScannerErrorCode.permissionDenied,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The permission question also pauses the app; leave the camera alone then.
    if (!_controller.value.hasCameraPermission) {
      if (state == AppLifecycleState.resumed && _allowing) {
        unawaited(_startIfAllowed());
      }
      return;
    }
    if (state == AppLifecycleState.resumed) {
      unawaited(_restart());
    } else if (state == AppLifecycleState.inactive) {
      unawaited(_controller.stop());
    }
  }

  Future<void> _allow() async {
    _allowing = true;
    await PhoneSettings.turnOn(PhoneSetting.camera);
  }

  /// Back from the phone's question or settings.
  Future<void> _startIfAllowed() async {
    if (!await PhoneSettings.allowed(PhoneSetting.camera) || !mounted) return;
    _allowing = false;
    await _controller.start();
  }

  /// The camera forgets its zoom when it stops.
  Future<void> _restart() async {
    await _controller.start();
    if (mounted && _zoom > 0) await _controller.setZoomScale(_zoom);
  }

  void _setZoom(double zoom) {
    final next = zoom.clamp(0.0, 1.0);
    if (next == _zoom) return;
    setState(() => _zoom = next);
    unawaited(_controller.setZoomScale(next));
  }

  void _pinch(ScaleUpdateDetails details) {
    if (details.pointerCount < 2 || details.scale <= 0) return;
    // Fingers twice as far apart move the zoom by four tenths of its range.
    _setZoom(_zoomAtPinch + log(details.scale) / ln2 * 0.4);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_controller.dispose());
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    final now = DateTime.now();
    for (final barcode in capture.barcodes) {
      final code = barcode.rawValue;
      if (code == null) continue;
      _seen.removeWhere((_, at) => now.difference(at) >= _sameCodePause);
      final same = _seen.containsKey(code);
      _seen[code] = now;
      if (!same) widget.onCode(code);
      // Several labels in view: take one, so each result can be read.
      return;
    }
  }

  Widget _button(String name, IconData icon, bool enabled, double step) =>
      IconButton.filled(
        tooltip: name,
        style: IconButton.styleFrom(
          backgroundColor: F1Colors.navy,
          foregroundColor: F1Colors.onNavy,
          disabledBackgroundColor: F1Colors.navy.withValues(alpha: 0.5),
          disabledForegroundColor: F1Colors.onNavy.withValues(alpha: 0.5),
          minimumSize: const Size.square(F1Space.touch),
        ),
        icon: Icon(icon),
        onPressed: enabled ? () => _setZoom(_zoom + step) : null,
      );

  Widget _trouble(bool notAllowed) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 12,
        children: [
          Text(
            notAllowed
                ? 'Allow the camera to scan, or type what is printed on the '
                      'label below.'
                : 'The camera is not available here. Type what is printed on '
                      'the label below.',
            textAlign: TextAlign.center,
            style: F1Text.body.copyWith(color: F1Colors.onNavy),
          ),
          if (notAllowed) F1Button('Allow the camera', onPressed: _allow),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      MobileScanner(
        controller: _controller,
        onDetect: _onDetect,
        errorBuilder: (_, error) => ColoredBox(color: F1Colors.ink),
      ),
      Positioned.fill(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onScaleStart: (_) => _zoomAtPinch = _zoom,
          onScaleUpdate: _pinch,
        ),
      ),
      // Above the pinching, so that its button can be tapped.
      ValueListenableBuilder(
        valueListenable: _controller,
        builder: (_, state, _) => switch (state.error) {
          null => const SizedBox.shrink(),
          final error => _trouble(
            error.errorCode == MobileScannerErrorCode.permissionDenied,
          ),
        },
      ),
      Positioned(
        left: 8,
        bottom: 8,
        child: Row(
          spacing: 8,
          children: [
            _button('Zoom out', Icons.remove_rounded, _zoom > 0, -_zoomStep),
            _button('Zoom in', Icons.add_rounded, _zoom < 1, _zoomStep),
          ],
        ),
      ),
      Positioned(
        right: 8,
        bottom: 8,
        child: ValueListenableBuilder(
          valueListenable: _controller,
          builder: (_, state, _) => state.torchState == TorchState.unavailable
              ? const SizedBox.shrink()
              : IconButton.filled(
                  tooltip: 'Torch',
                  style: IconButton.styleFrom(
                    backgroundColor: F1Colors.navy,
                    foregroundColor: F1Colors.onNavy,
                    minimumSize: const Size.square(F1Space.touch),
                  ),
                  icon: Icon(
                    state.torchState == TorchState.on
                        ? Icons.flash_on_rounded
                        : Icons.flash_off_rounded,
                  ),
                  onPressed: _controller.toggleTorch,
                ),
        ),
      ),
    ],
  );
}
