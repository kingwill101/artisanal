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
}) =>
    null;

void clearLiveDemoRuntimeCache([String basePath = '']) {}
