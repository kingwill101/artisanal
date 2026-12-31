/// Options and lifecycle types for the native widgets pilot host.
///
/// Mirrors the shape of `LiveDemoHooks` / `LiveDemoSessionHandle` in
/// `live_demo_types.dart`, but hosts a `WidgetApp` directly on the current
/// page instead of calling into the wasm dispatcher.
class WidgetsPilotHooks {
  const WidgetsPilotHooks({
    required this.onReady,
    required this.onError,
    required this.onFocusChange,
  });

  final void Function() onReady;
  final void Function(String message) onError;
  final void Function(bool focused) onFocusChange;
}

abstract interface class WidgetsPilotHandle {
  void dispose();
}
