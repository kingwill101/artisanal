/// Default caption/height shared by the native live-demo wrapper and its
/// callers (matching the old Docusaurus LiveExample defaults).
const String defaultLiveDemoCaption =
    'Click the demo to focus. Keys are captured only while it has focus.';
const int defaultLiveDemoHeight = 480;

/// Caption for scripted Console/print playback embeds.
const String consolePlaybackCaption =
    'Scripted console playback: prompt answers come from a fixed script, not live input.';

/// Rendering backend a live demo paints through.
///
/// Mirrors `BrowserTerminalBackend` from `package:artisanal/web.dart` so the
/// shared stage component stays platform-neutral.
enum LiveDemoBackend { canvas, dom }

abstract interface class LiveDemoWarmHandle {
  void dispose();
}

abstract interface class LiveDemoSessionHandle {
  void focus();
  void blur();
  void toggleFullscreen();
  void dispose();
}

class LiveDemoHooks {
  const LiveDemoHooks({
    required this.onReady,
    required this.onError,
    required this.onFocusChange,
    required this.onFullscreenChange,
  });

  final void Function() onReady;
  final void Function(String message) onError;
  final void Function(bool focused) onFocusChange;
  final void Function(bool fullscreen) onFullscreenChange;
}
