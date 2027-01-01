import 'dart:io' as io;

import 'package:artisanal/style.dart' show ColorProfile;
import 'package:artisanal/terminal.dart'
    show
        BrowserTerminalHostServer,
        SocketTerminalHostServer,
        TerminalDimensions,
        TerminalHostServer;
import 'package:artisanal/runtime.dart'
    show ProgramConfig, ProgramHost, ProgramOption, ProgramOptions, runProgram;

import 'artisanal_app.dart' show ArtisanalApp;
import 'transport.dart'
    show
        Transport,
        defaultWidgetProgramLayer,
        defaultWidgetProgramOptionList,
        defaultWidgetProgramOptions;
import 'widget_app.dart' show WidgetApp;
import '../layout/image.dart' show ImageAutoMode;

T _configureImageAutoMode<T extends WidgetApp>(
  T app, {
  ImageAutoMode? imageAutoMode,
}) {
  if (imageAutoMode == null) return app;
  app.imageAutoMode = imageAutoMode;
  return app;
}

Future<T> _runWithDebugCapture<T>(ArtisanalApp app, Future<T> Function() body) {
  final controller = app.debugConsoleController;
  if (controller == null) return body();
  if (!app.debugConsoleCapturePrint && !app.debugConsoleCaptureErrors) {
    return body();
  }
  return controller.runZoned(
    body,
    capturePrint: app.debugConsoleCapturePrint,
    captureErrors: app.debugConsoleCaptureErrors,
  );
}

/// Runs a [WidgetApp] in the local terminal.
///
/// Pass [options] to layer caller [ProgramOption]s over the widget package
/// defaults, or [host] to target a custom terminal/backend such as a bridge,
/// websocket, or embedded terminal. The deprecated [legacyOptions] parameter
/// keeps the previous [ProgramOptions] replacement behaviour during the v1
/// migration and must not be combined with a non-empty [options] list.
///
/// If [app] is an [ArtisanalApp], its debug console capture and startup title
/// are applied automatically. The inferred title is delivered as a
/// `.title(...)` package-default option, so a caller `.title()` wins.
Future<void> runWidgetApp(
  WidgetApp app, {
  List<ProgramOption> options = const [],
  @Deprecated('Use the ProgramOption list instead')
  ProgramOptions? legacyOptions,
  ProgramHost? host,
  ImageAutoMode? imageAutoMode,
}) {
  if (options.isNotEmpty && legacyOptions != null) {
    throw ArgumentError(
      'Provide either ProgramOption options or legacyOptions, not both.',
    );
  }
  final configured = _configureImageAutoMode(app, imageAutoMode: imageAutoMode);
  final inferredTitle = app is ArtisanalApp ? app.title : null;
  if (legacyOptions != null) {
    final resolvedOptions = legacyOptions.copyWith(
      startupTitle: legacyOptions.startupTitle ?? inferredTitle,
    );
    return _runWithWidgetLifecycle(app, () async {
      await runProgram(
        configured,
        // ignore: deprecated_member_use
        legacyOptions: resolvedOptions,
        host: host,
      );
    });
  }
  final config = ProgramConfig.resolve(
    hostDefaults: host?.defaults ?? const [],
    packageDefaults: defaultWidgetProgramLayer(title: inferredTitle),
    options: options,
  );
  return _runWithWidgetLifecycle(app, () async {
    await runProgram(configured, config: config, host: host);
  });
}

Future<void> _runWithWidgetLifecycle(
  WidgetApp app,
  Future<void> Function() body,
) {
  Future<void> run() async {
    try {
      await body();
    } finally {
      app.dispose();
    }
  }

  if (app is ArtisanalApp) {
    return _runWithDebugCapture(app, run);
  }
  return run();
}

/// Serves a [WidgetApp] over the network using the given [transport].
///
/// [appBuilder] is called per connection to create a fresh app instance.
///
/// On [Transport.browser] a [BrowserTerminalHostServer] is started on [port]
/// serving an xterm.js-compatible client page over HTTP with WebSocket upgrades.
///
/// On [Transport.socket] a [SocketTerminalHostServer] is started on [port]
/// accepting raw TCP connections with terminal-resize control sequences.
///
/// Returns a [TerminalHostServer] that can be [close]d to shut down the server
/// and release resources.
Future<TerminalHostServer> serveWidgetApp({
  required WidgetApp Function() appBuilder,
  Transport transport = Transport.browser,
  int port = 2323,
  ImageAutoMode imageAutoMode = ImageAutoMode.sessionCapabilities,
  List<ProgramOption> options = const [],
  @Deprecated('Use the ProgramOption list instead')
  ProgramOptions? legacyOptions,
  // Browser-specific
  io.InternetAddress? address,
  String pagePath = '/',
  String webSocketPath = '/ws',
  String browserTitle = 'Artisanal Widget Host',
  String? pageHtml,
  // Socket-specific
  bool v6Only = false,
  bool shared = false,
  TerminalDimensions initialSize = const (width: 80, height: 24),
  bool supportsAnsi = true,
  ColorProfile colorProfile = ColorProfile.trueColor,
}) async {
  if (options.isNotEmpty && legacyOptions != null) {
    throw ArgumentError(
      'Provide either ProgramOption options or legacyOptions, not both.',
    );
  }
  final useLegacy = legacyOptions != null;
  final resolvedLegacy = legacyOptions ?? defaultWidgetProgramOptions;
  switch (transport) {
    case Transport.browser:
      return await BrowserTerminalHostServer.serveProgram<WidgetApp>(
        address: address,
        port: port,
        pagePath: pagePath,
        webSocketPath: webSocketPath,
        title: browserTitle,
        pageHtml: pageHtml,
        modelBuilder: () =>
            _configureImageAutoMode(appBuilder(), imageAutoMode: imageAutoMode),
        // ignore: deprecated_member_use
        legacyOptions: useLegacy ? resolvedLegacy : null,
        packageDefaults: useLegacy
            ? const <ProgramOption>[]
            : defaultWidgetProgramOptionList,
        options: useLegacy ? const <ProgramOption>[] : options,
      );
    case Transport.socket:
      return await SocketTerminalHostServer.serveProgram<WidgetApp>(
        address: address,
        port: port,
        v6Only: v6Only,
        shared: shared,
        initialSize: initialSize,
        supportsAnsi: supportsAnsi,
        colorProfile: colorProfile,
        modelBuilder: () =>
            _configureImageAutoMode(appBuilder(), imageAutoMode: imageAutoMode),
        // ignore: deprecated_member_use
        legacyOptions: useLegacy ? resolvedLegacy : null,
        packageDefaults: useLegacy
            ? const <ProgramOption>[]
            : defaultWidgetProgramOptionList,
        options: useLegacy ? const <ProgramOption>[] : options,
      );
  }
}
