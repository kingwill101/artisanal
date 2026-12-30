import 'dart:async';

import 'package:ultraviolet/web.dart' show CanvasTerminalRenderer;

import '../tui/renderer.dart';

/// A UV renderer that bridges the screen buffer to an HTML5 canvas.
///
/// [WebUltravioletRenderer] extends [UltravioletTuiRenderer] to perform the
/// full ANSI→StyledString→ScreenBuffer pipeline, then renders the resulting
/// cell buffer to a [CanvasTerminalRenderer] instead of (or in addition to)
/// flushing ANSI output to a terminal.
final class WebUltravioletRenderer extends UltravioletTuiRenderer {
  WebUltravioletRenderer({
    required super.terminal,
    super.options,
    required this.canvasRenderer,
    this.onPainted,
  });

  /// The canvas renderer that draws cell frames to a 2D canvas context.
  final CanvasTerminalRenderer canvasRenderer;

  /// Called once after the first cell buffer has been drawn to the canvas.
  ///
  /// A 2D canvas draw is immediate, so this fires once the first frame is
  /// actually present in the backing store (used for the host's first-frame
  /// ready signal).
  final void Function()? onPainted;

  bool _paintedOnce = false;

  @override
  Future<void> flush() async {
    await super.flush();
    final buf = screenBuffer;
    if (buf != null) {
      canvasRenderer.render(buf.buffer);
      if (!_paintedOnce) {
        _paintedOnce = true;
        onPainted?.call();
      }
    }
  }
}
