import 'widgets_pilot_host_types.dart';

/// Server-side no-op stand-in. The browser implementation in
/// `widgets_pilot_host_web.dart` owns DOM and program wiring.
WidgetsPilotHandle startWidgetsPilotHost({
  required String demoId,
  required String containerId,
  required WidgetsPilotHooks hooks,
}) => const _NoopWidgetsPilotHandle();

class _NoopWidgetsPilotHandle implements WidgetsPilotHandle {
  const _NoopWidgetsPilotHandle();

  @override
  void dispose() {}
}
