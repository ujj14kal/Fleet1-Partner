import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../auth/number_proof.dart' show LoginProblem;
import '../config/app_config.dart';
import '../config/supabase_config.dart';
import '../data/partner_exception.dart';
import 'error_report.dart';

/// The version in pubspec.yaml; a test compares them.
const kAppVersion = '1.0.0+1';

/// A "no" with a reason: the person was told and can act on it. The repository
/// has written down what is behind the other two.
String? refusalOf(Object error) => switch (error) {
  PartnerException(code: ErrorCode.network || ErrorCode.unknown) => '',
  PartnerException() => error.code.id,
  LoginProblem(cause: null) => 'LOGIN',
  _ => null,
};

/// The location service runs apart from the app and without the login. It
/// leaves its reports here, and the app sends them.
const _tripBox = 'fleet1_errors_trip';

/// From here on FLEET1 hears what goes wrong. The sample version sends nothing.
void startReports() {
  if (AppConfig.useSampleData || errorReporter != null) return;
  final reporter = errorReporter = ErrorReporter(
    app: 'network',
    url: SupabaseConfig.url,
    key: SupabaseConfig.anonKey,
    version: kAppVersion,
    refusal: refusalOf,
    user: () => Supabase.instance.client.auth.currentUser?.id,
    token: () => Supabase.instance.client.auth.currentSession?.accessToken,
  );
  unawaited(reporter.start().then((_) => reporter.takeOver(_tripBox)));
  AppLifecycleListener(
    onShow: () {
      reporter.resumed();
      unawaited(reporter.takeOver(_tripBox));
    },
  );
}

String? _driver;

/// Inside the location service.
void startTripReports() {
  if (AppConfig.useSampleData) return;
  errorReporter = ErrorReporter(
    app: 'network',
    url: SupabaseConfig.url,
    key: SupabaseConfig.anonKey,
    version: kAppVersion,
    user: () => _driver,
    place: () => 'location service',
    box: _tripBox,
    keepOnly: true,
  );
}

/// Whose trip it is.
void tripReportsOf(String driver) => _driver = driver;
