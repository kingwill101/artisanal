import 'dart:js_interop';

import 'package:artisanal/runtime.dart' show ProgramOption;
import 'package:artisanal/web.dart' show BrowserRunOptions, runBrowserProgram;

import 'artisanal_app.dart' show ArtisanalApp;
import 'transport.dart' show defaultWidgetProgramLayer;
import 'widget_app.dart' show WidgetApp;

export 'package:artisanal/web.dart' show BrowserRunOptions;

extension type _MediaQueryList(JSObject _) implements JSObject {
  external bool get matches;
}

extension type _Window(JSObject _) implements JSObject {
  external _MediaQueryList matchMedia(String query);
}

@JS('window')
external _Window get _window;

/// Whether the browser reports `prefers-reduced-motion`. Unlike native
/// terminals, browsers have a standard reduced-motion query.
bool get _prefersReducedMotion {
  try {
    return _window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  } catch (_) {
    return false;
  }
}

/// Runs a [WidgetApp] in a browser canvas.
///
/// Browser host defaults are applied first, then the widget package defaults
/// (with the app title as an inferred `.title(...)` option), then caller
/// [options].
Future<void> runWidgetApp(
  WidgetApp app, {
  BrowserRunOptions browserOptions = const BrowserRunOptions(),
  List<ProgramOption> options = const [],
}) async {
  if (_prefersReducedMotion && !app.disableAnimations) {
    app.disableAnimations = true;
  }
  try {
    await runBrowserProgram(
      app,
      browserOptions: browserOptions,
      packageDefaults: defaultWidgetProgramLayer(
        title: app is ArtisanalApp ? app.title : null,
      ),
      options: options,
    );
  } finally {
    app.dispose();
  }
}

/// Network hosting is unavailable inside a browser tab.
Future<Never> serveWidgetApp({
  required Object Function() appBuilder,
  Object? transport,
  int port = 2323,
  Object? imageAutoMode,
  Object? options,
  Object? packageDefaults,
  Object? address,
  String pagePath = '/',
  String webSocketPath = '/ws',
  String browserTitle = 'Artisanal Widget Host',
  String? pageHtml,
  bool v6Only = false,
  bool shared = false,
  Object? initialSize,
  bool supportsAnsi = true,
  Object? colorProfile,
}) => throw UnsupportedError('serveWidgetApp is not available on web.');
