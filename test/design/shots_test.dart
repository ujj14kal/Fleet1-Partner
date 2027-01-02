import 'dart:io';
import 'dart:ui' as ui;

import 'package:fleet1_driver/core/state/app_scope.dart';
import 'package:fleet1_driver/features/driver/scan_screen.dart';
import 'package:fleet1_driver/features/terms/terms_page.dart';
import 'package:fleet1_driver/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers.dart';

/// Takes pictures of screens. Does nothing in a normal test run.
///
///     flutter test test/design/shots_test.dart \
///       --dart-define=SHOTS=/login,/t/home@600
///
/// Pictures go to `build/shots`. `@600` scrolls down 600 first.
const shots = String.fromEnvironment('SHOTS');

/// The part that shows in the Play Store pictures: `--dart-define=STORE=true`.
const store = bool.fromEnvironment('STORE');

void main() {
  for (final shot in shots.split(',').where((s) => s.isNotEmpty)) {
    testWidgets('picture of $shot', (tester) async {
      SharedPreferences.setMockInitialValues({});
      ScanScreen.cameraEnabled = false;
      tester.view
        ..physicalSize = store
            ? const Size(1170, 1665)
            : const Size(390, 844) * 2
        ..devicePixelRatio = store ? 3 : 2
        // Room for the status bar, as on a phone.
        ..padding = const FakeViewPadding(top: 94)
        ..viewPadding = const FakeViewPadding(top: 94);
      addTearDown(tester.view.reset);
      debugDisableShadows = false;

      final edge = GlobalKey();
      final [route, ...rest] = shot.split('@');
      final services = AppServices(instantRepository());
      await tester.pumpWidget(
        RepaintBoundary(
          key: edge,
          child: PartnerApp(services: services),
        ),
      );
      Future<void> settle() async {
        for (var i = 0; i < 12; i++) {
          // Real time, so that pictures on the page can load.
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)),
          );
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      await settle();
      if (route != '/intro' && !route.startsWith('/login')) {
        await services.session.signIn(
          route.startsWith('/d/') ? driverEmail : managerEmail,
          '',
        );
        await settle();
      }
      // The page that comes before everything else: /t/terms, /d/terms.
      if (route.endsWith('/terms') || route.endsWith('?before')) {
        services.session.account = services.session.account!.withTerms(
          const Terms(agreed: false),
        );
      }
      final router = GoRouter.of(tester.element(find.byType(Navigator).first));
      if (route.contains('/shipment/')) {
        router.push(route);
      } else {
        router.go(route);
      }
      await settle();
      if (rest.isNotEmpty) {
        await tester.drag(
          find
              .byWidgetPredicate(
                (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
              )
              .first,
          Offset(0, -double.parse(rest.first)),
          warnIfMissed: false,
        );
        await settle();
      }
      await tester.runAsync(() async {
        final box =
            edge.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await box.toImage(pixelRatio: store ? 3 : 2);
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        final name = shot.replaceAll(RegExp('[^a-zA-Z0-9]+'), '_');
        final file = File('build/shots/$name.png')..createSync(recursive: true);
        file.writeAsBytesSync(png!.buffer.asUint8List());
      });
      debugDisableShadows = true;
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 6));
    });
  }
}
