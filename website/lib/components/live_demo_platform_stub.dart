import 'live_demo_types.dart';

/// Server-side stand-ins. The server renders the component markup only; the
/// browser platform implementation in `live_demo_platform_web.dart` owns all
/// DOM, native program, and event wiring.
class _NoopWarm implements LiveDemoWarmHandle {
  const _NoopWarm();
  @override
  void dispose() {}
}

LiveDemoWarmHandle watchLiveDemoWarmth(String figureId, void Function() onWarm, {void Function()? onCold}) =>
    const _NoopWarm();

LiveDemoSessionHandle? startLiveDemoSession({
  required String demoId,
  String basePath = '',
  required String containerId,
  required String figureId,
  required LiveDemoHooks hooks,
  LiveDemoBackend backend = LiveDemoBackend.canvas,
}) =>
    null;

/// The persisted backend preference (no storage on the server).
LiveDemoBackend readLiveDemoBackendPreference() => LiveDemoBackend.canvas;

/// Persists the backend preference across demos and page loads.
void writeLiveDemoBackendPreference(LiveDemoBackend backend) {}

void clearLiveDemoRuntimeCache([String basePath = '']) {}
