import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../core/errors/error_report.dart';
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

  final _controller = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
  );
  String? _lastCode;
  DateTime _lastSeen = DateTime(0);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The permission question also pauses the app; leave the camera alone then.
    if (!_controller.value.hasCameraPermission) return;
    if (state == AppLifecycleState.resumed) {
      unawaited(_controller.start());
    } else if (state == AppLifecycleState.inactive) {
      unawaited(_controller.stop());
    }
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
      final same =
          code == _lastCode && now.difference(_lastSeen) < _sameCodePause;
      _lastCode = code;
      _lastSeen = now;
      if (!same) widget.onCode(code);
      // Several labels in view: take one, so each result can be read.
      return;
    }
  }

  /// Not allowing the camera is the driver's choice, and is only counted.
  static Widget _noted(MobileScannerException error, Widget words) {
    noteError(
      error,
      what: 'scan_camera',
      code: error.errorCode.name,
      expected: error.errorCode == MobileScannerErrorCode.permissionDenied,
    );
    return words;
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      MobileScanner(
        controller: _controller,
        onDetect: _onDetect,
        errorBuilder: (_, error) => _noted(
          error,
          ColoredBox(
            color: F1Colors.ink,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  error.errorCode == MobileScannerErrorCode.permissionDenied
                      ? 'Allow the camera for Fleet1 Network in your phone '
                            'settings, or type what is printed on the label below.'
                      : 'The camera is not available here. Type what is '
                            'printed on the label below.',
                  textAlign: TextAlign.center,
                  style: F1Text.body.copyWith(color: F1Colors.onNavy),
                ),
              ),
            ),
          ),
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
