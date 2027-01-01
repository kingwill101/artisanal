/// Browser-session color support for the web `TerminalRenderer`.
///
/// Inside a `startBrowserProgram` host the output surface is a real color
/// terminal: profile detection reports truecolor and the dark/light adaptive
/// palette is derived from the output element's background instead of
/// assuming a non-TTY.
library;

import 'package:web/web.dart' as web;

import '../web/browser_terminal_session.dart';

/// Whether a browser canvas host session is active in the current zone.
bool get hasActiveBrowserSession => BrowserTerminalSession.current != null;

/// Whether the active session output background is dark (luminance-based).
///
/// Falls back to dark when there is no session or no opaque background is
/// found by walking up from the output element (demo stages paint a dark
/// backdrop).
bool get browserSessionDarkBackground {
  final session = BrowserTerminalSession.current;
  if (session == null) return true;
  web.Element? element = session.outputElement;
  for (var depth = 0; depth < 6 && element != null; depth++) {
    final bg = web.window.getComputedStyle(element).backgroundColor;
    final luminance = _luminance(bg);
    if (luminance != null) return luminance < 0.5;
    element = element.parentElement;
  }
  return true;
}

/// Relative luminance (0..1) of an `rgb()/rgba()` computed color, or null
/// when transparent/unparseable.
double? _luminance(String color) {
  final match = RegExp(r'rgb\(\s*(\d+)\D+(\d+)\D+(\d+)(?:[\s,]+([\d.]+))?')
      .firstMatch(color);
  if (match == null) return null;
  final alpha = match.group(4) == null ? 1.0 : double.tryParse(match.group(4)!);
  if (alpha == null || alpha == 0) return null;
  final r = int.parse(match.group(1)!);
  final g = int.parse(match.group(2)!);
  final b = int.parse(match.group(3)!);
  return (0.299 * r + 0.587 * g + 0.114 * b) / 255;
}
