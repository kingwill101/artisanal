import 'dart:async';

import 'package:ultraviolet/rendering.dart' show TerminalRenderer;

import '../tui/renderer.dart';

/// A UV renderer that bridges the screen buffer to a browser output surface.
///
/// [WebUltravioletRenderer] extends [UltravioletTuiRenderer] to perform the
/// full ANSI→StyledString→ScreenBuffer pipeline, then renders the resulting
/// cell buffer through a pluggable [TerminalRenderer] (canvas or DOM)
/// instead of (or in addition to) flushing ANSI output to a terminal.
final class WebUltravioletRenderer extends UltravioletTuiRenderer {
  WebUltravioletRenderer({
    required super.terminal,
    super.options,
    required this.renderer,
    this.onPainted,
  });

  /// The renderer that paints cell frames (canvas or DOM).
  final TerminalRenderer renderer;

  /// Called once after the first cell buffer has been painted.
  ///
  /// Canvas draws and DOM grid updates both apply synchronously, so this fires
  /// once the first frame is present in the output surface (used for the
  /// host's first-frame ready signal).
  final void Function()? onPainted;

  bool _paintedOnce = false;

  @override
  Future<void> flush() async {
    await super.flush();
    final buf = screenBuffer;
    if (buf != null) {
      renderer.render(buf.buffer);
      if (!_paintedOnce) {
        _paintedOnce = true;
        onPainted?.call();
      }
    }
  }
}
