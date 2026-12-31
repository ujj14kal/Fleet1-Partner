import 'dart:async';

import 'package:fleet1_driver/core/phone/phone_settings.dart';
import 'package:fleet1_driver/core/state/scan_queue.dart';
import 'package:fleet1_driver/core/models/package.dart';
import 'package:fleet1_driver/core/models/shipment.dart';
import 'package:fleet1_driver/features/driver/scan_camera.dart';
import 'package:fleet1_driver/features/driver/scan_feel.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers.dart';

/// A camera that shows what the test puts in front of it.
class _Camera extends MobileScannerPlatform {
  final codes = StreamController<BarcodeCapture?>.broadcast();
  final zooms = <double>[];
  int starts = 0;
  bool allowed = true;

  void show(List<String> labels) => codes.add(
    BarcodeCapture(barcodes: [for (final l in labels) Barcode(rawValue: l)]),
  );

  @override
  Stream<BarcodeCapture?> get barcodesStream => codes.stream;
  @override
  Stream<TorchState> get torchStateStream => const Stream.empty();
  @override
  Stream<double> get zoomScaleStateStream => const Stream.empty();
  @override
  Widget buildCameraView() => const SizedBox.expand();
  @override
  Future<MobileScannerViewAttributes> start(StartOptions _) async {
    starts++;
    if (!allowed) {
      throw const MobileScannerException(
        errorCode: MobileScannerErrorCode.permissionDenied,
      );
    }
    return const MobileScannerViewAttributes(
      cameraDirection: CameraFacing.back,
      currentTorchMode: TorchState.off,
      size: Size(1080, 1920),
    );
  }

  @override
  Future<void> stop() async {}
  @override
  Future<void> dispose() async {}
  @override
  Future<void> updateScanWindow(Rect? _) async {}
  @override
  Future<void> setZoomScale(double zoomScale) async => zooms.add(zoomScale);
}

void main() {
  late _Camera camera;
  late List<String> read;

  setUp(() {
    camera = _Camera();
    read = [];
    MobileScannerPlatform.instance = camera;
  });

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ScanCamera(onCode: read.add)),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('camera not allowed: one tap asks, then it starts', (t) async {
    final asked = <MethodCall>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      PhoneSettings.channel,
      (call) async {
        asked.add(call);
        return call.method == 'allowed' ? camera.allowed : null;
      },
    );
    camera.allowed = false;
    await open(t);
    expect(find.textContaining('Allow the camera to scan'), findsOneWidget);
    await t.tap(find.text('Allow the camera'));
    await t.pumpAndSettle();
    expect((asked.single.method, asked.single.arguments), ('turnOn', 'camera'));
    void back() {
      t.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    }

    back(); // still no
    await t.pumpAndSettle();
    expect(find.text('Allow the camera'), findsOneWidget);
    camera.allowed = true;
    back();
    await t.pumpAndSettle();
    expect(find.text('Allow the camera'), findsNothing);
    expect(camera.starts, 2);
  });

  testWidgets('the buttons zoom in and out and stop at the ends', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.byTooltip('Zoom out'), warnIfMissed: false);
    expect(camera.zooms, isEmpty);
    for (var i = 0; i < 7; i++) {
      await tester.tap(find.byTooltip('Zoom in'), warnIfMissed: false);
      await tester.pump();
    }
    expect(camera.zooms.last, 1);
    expect(camera.zooms, hasLength(lessThanOrEqualTo(6)));
    await tester.tap(find.byTooltip('Zoom out'));
    await tester.pump();
    expect(camera.zooms.last, closeTo(0.8, 0.001));
  });

  testWidgets('two fingers zoom, one finger does not', (tester) async {
    await open(tester);
    await tester.drag(find.byType(ScanCamera), const Offset(0, 90));
    expect(camera.zooms, isEmpty);
    final centre = tester.getCenter(find.byType(ScanCamera));
    final a = await tester.startGesture(centre - const Offset(50, 0));
    final b = await tester.startGesture(centre + const Offset(50, 0));
    await a.moveBy(const Offset(-60, 0));
    await b.moveBy(const Offset(60, 0));
    await a.moveBy(const Offset(-60, 0));
    await b.moveBy(const Offset(60, 0));
    await tester.pump();
    expect(camera.zooms.last, inExclusiveRange(0.1, 1.0));
    await a.up();
    await b.up();
  });

  testWidgets('the zoom is kept after leaving the app and coming back', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.byTooltip('Zoom in'));
    await tester.pump();
    camera.zooms.clear();
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
      await tester.pumpAndSettle();
    }
    expect(camera.starts, 2);
    expect(camera.zooms, [closeTo(0.2, 0.001)]);
  });

  testWidgets('two labels in view are not read again and again', (
    tester,
  ) async {
    await open(tester);
    for (var i = 0; i < 4; i++) {
      camera.show(['A', 'B']);
      await tester.pump();
      camera.show(['B', 'A']);
      await tester.pump();
    }
    expect(read, ['A', 'B']);
  });

  testWidgets('a yes and a no feel different', (tester) async {
    final felt = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      ScanFeel.channel,
      (call) async {
        felt.add(call.method);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        ScanFeel.channel,
        null,
      ),
    );
    await ScanFeel.of(accepted: true);
    await ScanFeel.of(accepted: false);
    expect(felt, ['accepted', 'refused']);
  });

  testWidgets('a phone that cannot vibrate does not break the scan', (
    tester,
  ) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      ScanFeel.channel,
      (_) => throw PlatformException(code: 'none'),
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        ScanFeel.channel,
        null,
      ),
    );
    await ScanFeel.of(accepted: true);
  });

  test('says at once when the server refuses a label', () async {
    SharedPreferences.setMockInitialValues({});
    final repo = instantRepository();
    await repo.signIn(driverEmail, '');
    final queue = ScanQueue(repo);
    addTearDown(queue.dispose);
    await queue.open('sample-driver-001');
    final refused = <QueuedScan>[];
    queue.refusals.listen(refused.add);
    final code = (await repo.listPackages(smallPickup)).first.code;
    await queue.add(
      qr: PackageQr.build(code, 3, 'ZZZZZZZZ'),
      shipmentId: smallPickup,
      packageCode: code,
      stage: ScanStage.pickup,
    );
    await pumpEventQueue();
    expect(refused.single.packageCode, code);
    expect(refused.single.refusal, isNotNull);
  });
}
