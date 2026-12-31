import 'dart:io';

import '../colorprofile/detect_impl.dart' as cp_detect;

import '../style/color.dart' show ColorProfile;
import 'renderer.dart' show Renderer;
import 'renderer_terminal_core.dart';

/// A renderer that outputs to a terminal.
///
/// Automatically detects the terminal's color capabilities from
/// environment variables.
class TerminalRenderer implements Renderer {
  /// Creates a terminal renderer.
  ///
  /// If [output] is not provided, defaults to [stdout].
  /// If [forceProfile] is provided, uses that instead of auto-detection.
  /// If [forceDarkBackground] is provided, uses that instead of auto-detection.
  /// If [forceNoAnsi] is true, strips all ANSI escape sequences when writing.
  /// If [forceIsTty] is provided, it overrides TTY detection.
  TerminalRenderer({
    IOSink? output,
    ColorProfile? forceProfile,
    bool? forceDarkBackground,
    bool? forceNoAnsi,
    bool? forceIsTty,
  }) : _output = output ?? stdout {
    _core = TerminalRendererCore(
      forceProfile: forceProfile,
      forceDarkBackground: forceDarkBackground,
      forceNoAnsi: forceNoAnsi,
      forceIsTty: forceIsTty,
      detectProfile: (forceIsTty) => cp_detect.detectForSink(
        _output,
        env: Platform.environment,
        forceIsTty: forceIsTty,
      ),
      detectDarkBackground: _detectDarkBackground,
    );
  }

  IOSink _output;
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
  IOSink get output => _output;

  /// Sets the output sink for this renderer.
  set output(IOSink sink) {
    _output = sink;
    _core.invalidateProfileCache();
  }

  @override
  void write(String text) {
    _output.write(_core.process(text));
  }

  @override
  void writeln([String text = '']) {
    _output.writeln(_core.process(text));
  }

  /// Detects whether the terminal has a dark background.
  ///
  /// This is a heuristic based on common terminal configurations.
  /// Most terminals default to dark backgrounds, so we default to true.
  static bool _detectDarkBackground() {
    final env = Platform.environment;
    final colorFgBg = env['COLORFGBG'];
    if (colorFgBg != null) {
      final parts = colorFgBg.split(';');
      if (parts.length >= 2) {
        final bg = int.tryParse(parts.last);
        if (bg != null) {
          return bg != 7 && bg != 15;
        }
      }
    }
    final termProgram = env['TERM_PROGRAM'];
    if (termProgram == 'Apple_Terminal') {
      return true;
    }
    return true;
  }

  @override
  String toString() =>
      'TerminalRenderer(colorProfile: $colorProfile, darkBackground: $hasDarkBackground)';
}
