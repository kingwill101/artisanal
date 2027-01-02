/// Stub for `run_app.dart` when neither `dart:io` nor `dart:html` is available.
library;

import 'package:artisanal/runtime.dart' show ProgramHost, ProgramOption;
import 'package:artisanal/style.dart' show ColorProfile;
import 'package:artisanal/terminal.dart'
    show TerminalDimensions, TerminalHostServer;

import 'transport.dart' show Transport;
import 'widget_app.dart' show WidgetApp;
import '../layout/image.dart' show ImageAutoMode;

Never _throw() => throw UnsupportedError(
  'Widget app entrypoints are not available on this platform.',
);

Future<void> runWidgetApp(
  WidgetApp app, {
  List<ProgramOption> options = const [],
  ProgramHost? host,
  ImageAutoMode? imageAutoMode,
}) async => _throw();

Future<TerminalHostServer> serveWidgetApp({
  required WidgetApp Function() appBuilder,
  Transport transport = Transport.browser,
  int port = 2323,
  ImageAutoMode imageAutoMode = ImageAutoMode.sessionCapabilities,
  List<ProgramOption> options = const [],
  // `dart:io` types (e.g. InternetAddress) cannot appear in this stub; the
  // io variant accepts them. Callers on stub platforms cannot serve anyway.
  Object? address,
  String pagePath = '/',
  String webSocketPath = '/ws',
  String browserTitle = 'Artisanal Widget Host',
  String? pageHtml,
  bool v6Only = false,
  bool shared = false,
  TerminalDimensions initialSize = const (width: 80, height: 24),
  bool supportsAnsi = true,
  ColorProfile colorProfile = ColorProfile.trueColor,
}) async => _throw();
