import 'package:ultraviolet/colorprofile.dart' as cp;

import '../io/console_defaults.dart' show ConsoleDefaults;
import '../style/color.dart' show ColorProfile;
import 'renderer.dart' show Renderer;
import 'renderer_terminal_core.dart';

/// A renderer that outputs through the installed console backend on web/WASM.
///
/// Browsers have no process terminal or `dart:io` sink. Writes are forwarded as
/// raw bytes to the [ConsoleDefaults.backend] that is installed when the write
/// occurs (the default web backend discards them), so an embedder can capture
/// output by installing a backend before writing.
///
/// Auto-detection reports [ColorProfile.ascii] because a browser has no TTY;
/// pass [forceProfile] to select a profile explicitly.
class TerminalRenderer implements Renderer {
  /// Creates a browser terminal renderer.
  ///
  /// If [forceProfile] is provided, uses that instead of auto-detection.
  /// If [forceDarkBackground] is provided, uses that instead of auto-detection.
  /// If [forceNoAnsi] is true, strips all ANSI escape sequences when writing.
  /// If [forceIsTty] is provided, it overrides the non-TTY default.
  TerminalRenderer({
    ColorProfile? forceProfile,
    bool? forceDarkBackground,
    bool? forceNoAnsi,
    bool? forceIsTty,
  }) {
    _core = TerminalRendererCore(
      forceProfile: forceProfile,
      forceDarkBackground: forceDarkBackground,
      forceNoAnsi: forceNoAnsi,
      forceIsTty: forceIsTty,
      detectProfile: (forceIsTty) => cp.detect(
        isTty: forceIsTty ?? false,
        env: const <String, String>{},
        isWindows: false,
      ),
    );
  }

  late final TerminalRendererCore _core;

  @override
  ColorProfile get colorProfile => _core.colorProfile;

  @override
  set colorProfile(ColorProfile profile) {
    _core.colorProfile = profile;
  }

  @override
  bool get hasDarkBackground => _core.hasDarkBackground;

  @override
  set hasDarkBackground(bool value) {
    _core.hasDarkBackground = value;
  }

  @override
  Object? get output => null;

  @override
  void write(String text) {
    final processed = _core.process(text);
    if (processed.isEmpty) return;
    ConsoleDefaults.backend.writeRaw(processed);
  }

  @override
  void writeln([String text = '']) {
    ConsoleDefaults.backend.writeRaw('${_core.process(text)}\n');
  }

  @override
  String toString() =>
      'TerminalRenderer(colorProfile: $colorProfile, darkBackground: $hasDarkBackground)';
}
