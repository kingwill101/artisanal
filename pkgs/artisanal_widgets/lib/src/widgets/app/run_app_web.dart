import 'package:artisanal/runtime.dart' show ProgramOption;
import 'package:artisanal/web.dart' show BrowserRunOptions, runBrowserProgram;

import 'artisanal_app.dart' show ArtisanalApp;
import 'transport.dart' show defaultWidgetProgramLayer;
import 'widget_app.dart' show WidgetApp;

export 'package:artisanal/web.dart' show BrowserRunOptions;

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
  Object? legacyOptions,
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
