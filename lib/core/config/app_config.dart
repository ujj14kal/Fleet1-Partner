/// App-wide switches.
class AppConfig {
  AppConfig._();

  /// While true the app runs on in-memory sample data and never touches the
  /// network. Build with `--dart-define=USE_SAMPLE_DATA=false` once the backend
  /// described in Fleet-1/docs/ARCHITECTURE.md is live.
  static const bool useSampleData = bool.fromEnvironment(
    'USE_SAMPLE_DATA',
    // An app for a phone is the real one, also when somebody forgets the switch.
    defaultValue: !bool.fromEnvironment('dart.vm.product'),
  );

  static const int pageSize = 20;
  static const Duration networkTimeout = Duration(seconds: 15);
}
