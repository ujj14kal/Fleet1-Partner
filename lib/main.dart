import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/config/app_config.dart';
import 'core/config/supabase_config.dart';
import 'core/data/partner_repository.dart';
import 'core/data/sample_partner_repository.dart';
import 'core/data/supabase_partner_repository.dart';
import 'core/router/app_router.dart';
import 'core/state/app_scope.dart';
import 'core/theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);

  final PartnerRepository repository;
  if (AppConfig.useSampleData) {
    repository = SamplePartnerRepository();
  } else {
    await Supabase.initialize(
      url: SupabaseConfig.url,
      anonKey: SupabaseConfig.anonKey,
    );
    repository = SupabasePartnerRepository(Supabase.instance.client);
  }
  runApp(PartnerApp(services: AppServices(repository)));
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
    onResume: () {
      widget.services.scans.flush();
      widget.services.resumed.value++;
    },
  );

  @override
  void initState() {
    super.initState();
    _lifecycle;
    widget.services.session.restore();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppScope(
    services: widget.services,
    child: MaterialApp.router(
      title: 'FLEET1 Partner',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      routerConfig: _router,
    ),
  );
}
