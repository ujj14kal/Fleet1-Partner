import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/config/app_config.dart';
import 'core/config/secure_login.dart';
import 'core/config/supabase_config.dart';
import 'core/data/partner_repository.dart';
import 'core/data/sample_partner_repository.dart';
import 'core/data/supabase_partner_repository.dart';
import 'core/errors/error_report.dart';
import 'core/errors/reports.dart';
import 'core/errors/start_safely.dart';
import 'core/location/location_host.dart';
import 'core/push/phone_messages.dart';
import 'core/router/app_router.dart';
import 'core/state/app_scope.dart';
import 'core/state/session.dart';
import 'core/theme/app_theme.dart';
import 'features/driver/location_card.dart' show askForTrip;
import 'shared/widgets/partner_widgets.dart' show showMessage;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  listenForErrors();
  startReports();
  await startSafely(_open);
}

Future<Widget> _open() async {
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);

  final PartnerRepository repository;
  if (AppConfig.useSampleData) {
    repository = SamplePartnerRepository();
  } else {
    await Supabase.initialize(
      url: SupabaseConfig.url,
      anonKey: SupabaseConfig.anonKey,
      authOptions: FlutterAuthClientOptions(
        localStorage: SecureLogin(SupabaseConfig.url),
      ),
    );
    repository = SupabasePartnerRepository(Supabase.instance.client);
  }
  return PartnerApp(
    services: AppServices(
      repository,
      locationHost: phoneLocationHost(),
      messages: AppConfig.useSampleData ? null : FirebaseMessages.orNull(),
    ),
  );
}

class PartnerApp extends StatefulWidget {
  final AppServices services;
  const PartnerApp({super.key, required this.services});

  @override
  State<PartnerApp> createState() => _PartnerAppState();
}

class _PartnerAppState extends State<PartnerApp> {
  late final _router = buildRouter(widget.services.session);

  // Coming back to the app is a good moment to send waiting scans and to look
  // for new jobs.
  late final _lifecycle = AppLifecycleListener(
    // Also after a permission question or the notification bar.
    onResume: () {
      widget.services.scans.flush();
      widget.services.location.resume();
      _startPush();
    },
    // Only after the app was really away.
    onShow: () => widget.services.resumed.value++,
  );

  void _startPush() {
    if (widget.services.session.status != SessionStatus.signedIn) return;
    // After the first page, so that a tapped notification opens above it.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => widget.services.push.start(),
    );
  }

  Timer? _asking;

  /// Something keeps the running trip from being shared: ask for it at once,
  /// when the page of the moment has settled.
  void _askForTrip() {
    final location = widget.services.location;
    final needed = location.problem != null || location.batterySaves;
    if (!needed) {
      _asking?.cancel();
      _asking = null;
      return;
    }
    if (_asking?.isActive ?? false) return;
    _asking = Timer(const Duration(seconds: 1), () {
      final context = _router.routerDelegate.navigatorKey.currentContext;
      if (context == null ||
          widget.services.session.status != SessionStatus.signedIn) {
        return;
      }
      unawaited(askForTrip(context, location));
    });
  }

  void _onNews(PhoneNews news, bool tapped) {
    widget.services.resumed.value++;
    if (tapped) {
      final page = newsPage(widget.services.session.account?.role, news.route);
      if (page != null) _router.push(page);
    } else if (_router.routerDelegate.navigatorKey.currentContext
        case final context?) {
      showMessage(context, '${news.title}. ${news.body}');
    }
  }

  @override
  void initState() {
    super.initState();
    _lifecycle;
    errorReporter
      ?..place = (() => openPage(_router))
      ..show = (words) {
        final context = _router.routerDelegate.navigatorKey.currentContext;
        if (context != null) showMessage(context, words);
      };
    widget.services.onNews = _onNews;
    widget.services.location.addListener(_askForTrip);
    widget.services.session
      ..addListener(_startPush)
      ..restore();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _asking?.cancel();
    widget.services.location.removeListener(_askForTrip);
    widget.services.session.removeListener(_startPush);
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppScope(
    services: widget.services,
    child: MaterialApp.router(
      title: 'Fleet1 Network',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      routerConfig: _router,
    ),
  );
}
