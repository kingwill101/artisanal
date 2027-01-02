part of 'scroll_widgets.dart';

String _composeScrollbarWithCanvas({
  required String content,
  required String bar,
  required int width,
  required int height,
  required int barX,
}) {
  // Use a canvas when control sequences require real cell compositing.
  final canvas = Canvas(width, height);
  try {
    _drawStyledContent(canvas, content, 0, 0);
    _drawStyledContent(canvas, bar, barX, 0);
    return canvas.render();
  } finally {
    canvas.dispose();
  }
}

String _composeScrollbarBesideContent({
  required String content,
  required String bar,
  required int contentWidth,
  required int height,
  required int gapWidth,
  required int trackWidth,
}) {
  final contentLines = content.split('\n');
  final barLines = bar.split('\n');
  final gap = gapWidth > 0 ? ' ' * gapWidth : '';
  final buffer = StringBuffer();

  for (var y = 0; y < height; y++) {
    if (y > 0) buffer.write('\n');
    final contentLine = y < contentLines.length ? contentLines[y] : '';
    final barLine = y < barLines.length ? barLines[y] : '';
    buffer
      ..write(_padOrClipScrollbarLine(contentLine, contentWidth))
      ..write(gap)
      ..write(_padOrClipScrollbarLine(barLine, trackWidth));
  }

  return buffer.toString();
}

String _padOrClipScrollbarLine(String line, int width) {
  if (width <= 0) return '';
  final visibleWidth = Layout.visibleLength(line);
  if (visibleWidth > width) {
    return Layout.truncate(line, width, ellipsis: '');
  }
  if (visibleWidth == width) return line;
  final padding = ' ' * (width - visibleWidth);
  if (_mayLeaveTerminalStateOpen(line)) {
    return '$line${_resetOpenTerminalState(line)}$padding';
  }
  return '$line$padding';
}

bool _needsScrollbarCanvasComposition(String content) {
  return _hasUnsupportedScrollbarFastPathControls(content);
}

bool _hasUnsupportedScrollbarFastPathControls(String text) {
  final escape = terminal_keys.Ansi.escape;
  var escapeIndex = text.indexOf(escape);
  while (escapeIndex >= 0) {
    if (escapeIndex + 1 >= text.length) return true;
    final next = text.codeUnitAt(escapeIndex + 1);
    if (next == 0x5B) {
      // CSI, including SGR, is safe for line-wise composition.
      escapeIndex = text.indexOf(escape, escapeIndex + 2);
      continue;
    }
    if (next == 0x5D) {
      // OSC 8 hyperlinks do not occupy cells and are safe to keep in the
      // content side while appending a separate scrollbar column.
      final osc8End = _safeOsc8End(text, escapeIndex);
      if (osc8End < 0) return true;
      escapeIndex = text.indexOf(escape, osc8End);
      continue;
    }
    if (next == 0x5F) {
      // Kitty graphics controls are safe for non-overlay scrollbar composition:
      // the bar is appended beside the content, and the final UV renderer
      // reparses the complete frame into cells before emitting terminal output.
      final kittyEnd = _safeKittyGraphicsEnd(text, escapeIndex);
      if (kittyEnd < 0) return true;
      escapeIndex = text.indexOf(escape, kittyEnd);
      continue;
    }
    return true;
  }

  if (_hasMalformedC1KittyGraphics(text)) return true;
  // Sixel still uses canvas composition until the text parser can preserve its
  // display-cell width as precisely as Kitty retained graphics.
  if (text.contains('\x90q')) return true;

  return false;
}

bool _mayLeaveTerminalStateOpen(String line) {
  return line.contains(terminal_keys.Ansi.csi) ||
      line.contains('\x9b') ||
      line.contains('${terminal_keys.Ansi.osc}8;');
}

String _resetOpenTerminalState(String line) {
  final reset = StringBuffer();
  if (line.contains(terminal_keys.Ansi.csi) || line.contains('\x9b')) {
    reset.write(_ansiResetStyle);
  }
  if (line.contains('${terminal_keys.Ansi.osc}8;')) {
    reset.write(UvAnsi.resetHyperlinkSt());
  }
  return reset.toString();
}

int _safeOsc8End(String text, int escapeIndex) {
  final commandStart = escapeIndex + 2;
  if (commandStart >= text.length) return -1;

  final terminator = _oscTerminatorEnd(text, commandStart);
  if (terminator < 0) return -1;

  final commandEnd = text.indexOf(';', commandStart);
  if (commandEnd < 0 || commandEnd >= terminator) return -1;
  if (text.substring(commandStart, commandEnd) != '8') return -1;

  return terminator;
}

int _oscTerminatorEnd(String text, int start) {
  for (var i = start; i < text.length; i++) {
    final code = text.codeUnitAt(i);
    if (code == 0x07) return i + 1;
    if (code == 0x1B && i + 1 < text.length && text.codeUnitAt(i + 1) == 0x5C) {
      return i + 2;
    }
  }
  return -1;
}

int _safeKittyGraphicsEnd(String text, int escapeIndex) {
  if (escapeIndex + 2 >= text.length) return -1;
  if (text.codeUnitAt(escapeIndex + 1) != 0x5F ||
      text.codeUnitAt(escapeIndex + 2) != 0x47) {
    return -1;
  }
  return _stringTerminatorEnd(text, escapeIndex + 3);
}

bool _hasMalformedC1KittyGraphics(String text) {
  var c1Index = text.indexOf('\x9fG');
  while (c1Index >= 0) {
    final end = text.indexOf('\x9c', c1Index + 2);
    if (end < 0) return true;
    c1Index = text.indexOf('\x9fG', end + 1);
  }
  return false;
}

int _stringTerminatorEnd(String text, int start) {
  for (var i = start; i < text.length - 1; i++) {
    if (text.codeUnitAt(i) == 0x1B && text.codeUnitAt(i + 1) == 0x5C) {
      return i + 2;
    }
  }
  return -1;
}

const _ansiResetStyle = UvAnsi.resetStyle;

String _renderScrollbar({
  required ScrollController controller,
  required int height,
  required int trackWidth,
  required int thumbWidth,
  required Style trackStyle,
  required Style thumbStyle,
  required ScrollbarGradient? trackGradient,
  required ScrollbarGradient? thumbGradient,
  required bool trackUsesBackground,
  required bool thumbUsesBackground,
  required String trackChar,
  required String thumbChar,
  required String? thumbCapTopChar,
  required String? thumbCapBottomChar,
  required String zoneId,
}) {
  if (height <= 0 || trackWidth <= 0 || thumbWidth <= 0) return '';
  final viewport = controller.viewportExtent;
  final content = controller.contentExtent;
  if (viewport <= 0 || content <= 0) return '';

  final effectiveViewport = math.min(height, viewport);

  // Auto-hide: nothing to scroll when content fits the viewport.
  if (content <= effectiveViewport) return '';

  final maxOffset = controller.maxOffset;
  final thumbExtent = math.max(
    1,
    (effectiveViewport * effectiveViewport) ~/ content,
  );
  final maxThumbTop = math.max(0, effectiveViewport - thumbExtent);
  final thumbTop = maxOffset == 0
      ? 0
      : ((controller.offset / maxOffset) * maxThumbTop).round();

  final trackUsesBg =
      trackUsesBackground || (trackGradient?.useBackground ?? false);
  final thumbUsesBg =
      thumbUsesBackground || (thumbGradient?.useBackground ?? false);
  final padLeft = ((trackWidth - thumbWidth) / 2).floor();
  final padRight = trackWidth - thumbWidth - padLeft;
  final lines = <String>[];
  for (var i = 0; i < effectiveViewport; i++) {
    final isThumb = i >= thumbTop && i < thumbTop + thumbExtent;
    if (!isThumb) {
      lines.add(
        _styleLine(
          trackStyle,
          trackChar,
          trackWidth,
          line: i,
          height: effectiveViewport,
          gradient: trackGradient,
          useBackground: trackUsesBg,
        ),
      );
      continue;
    }

    final capChar = _thumbCapChar(
      thumbChar,
      thumbCapTopChar,
      thumbCapBottomChar,
      i,
      thumbTop,
      thumbExtent,
    );
    final thumbLine = _styleLine(
      thumbStyle,
      capChar,
      thumbWidth,
      line: i,
      height: effectiveViewport,
      gradient: thumbGradient,
      useBackground: thumbUsesBg,
    );
    if (trackWidth == thumbWidth) {
      lines.add(thumbLine);
      continue;
    }

    final left = padLeft <= 0
        ? ''
        : _styleLine(
            trackStyle,
            trackChar,
            padLeft,
            line: i,
            height: effectiveViewport,
            gradient: trackGradient,
            useBackground: trackUsesBg,
          );
    final right = padRight <= 0
        ? ''
        : _styleLine(
            trackStyle,
            trackChar,
            padRight,
            line: i,
            height: effectiveViewport,
            gradient: trackGradient,
            useBackground: trackUsesBg,
          );
    lines.add('$left$thumbLine$right');
  }

  final contentStr = lines.join('\n');
  return contentStr;
}

String _styleLine(
  Style style,
  String char,
  int width, {
  required int line,
  required int height,
  required ScrollbarGradient? gradient,
  required bool useBackground,
}) {
  final resolved = _resolveScrollbarStyle(
    base: style,
    line: line,
    height: height,
    gradient: gradient,
    useBackground: useBackground,
  );
  final text = _repeatChar(char, width);
  return resolved.render(text);
}

String _thumbCapChar(
  String fallback,
  String? top,
  String? bottom,
  int line,
  int thumbTop,
  int thumbExtent,
) {
  if (thumbExtent <= 0) return fallback;
  if (line == thumbTop) return top ?? fallback;
  if (line == thumbTop + thumbExtent - 1) return bottom ?? fallback;
  return fallback;
}

Style _resolveScrollbarStyle({
  required Style base,
  required int line,
  required int height,
  required ScrollbarGradient? gradient,
  required bool useBackground,
}) {
  if (gradient == null && base.hasDarkBackground == hasDarkBackground) {
    return base;
  }

  final style = base.copy();
  style.hasDarkBackground = hasDarkBackground;

  if (gradient != null) {
    final color = _gradientColor(gradient, line, height);
    if (color != null) {
      if (gradient.useBackground || useBackground) {
        style.background(color);
      } else {
        style.foreground(color);
      }
    }
  }

  return style;
}

Color? _gradientColor(ScrollbarGradient gradient, int line, int height) {
  if (height <= 1) return _resolveGradientStop(gradient.start);
  final t = (line / (height - 1)).clamp(0, 1.0);
  final start = _resolveGradientStop(gradient.start);
  final end = _resolveGradientStop(gradient.end);
  final startRgb = _colorToRgb(start);
  final endRgb = _colorToRgb(end);
  if (startRgb == null || endRgb == null) return start;
  final r = (startRgb.$1 + (endRgb.$1 - startRgb.$1) * t).round();
  final g = (startRgb.$2 + (endRgb.$2 - startRgb.$2) * t).round();
  final b = (startRgb.$3 + (endRgb.$3 - startRgb.$3) * t).round();
  return BasicColor(_hexFromRgb(r, g, b));
}

Color _resolveGradientStop(Color color) {
  if (color is AdaptiveColor) {
    return hasDarkBackground ? color.dark : color.light;
  }
  return color;
}

(int, int, int)? _colorToRgb(Color color) {
  final hex = color.toHex();
  if (hex.isEmpty) return null;
  var value = hex.startsWith('#') ? hex.substring(1) : hex;
  if (value.length == 3) {
    value = value.split('').map((c) => '$c$c').join();
  }
  if (value.length != 6) return null;
  final r = int.tryParse(value.substring(0, 2), radix: 16);
  final g = int.tryParse(value.substring(2, 4), radix: 16);
  final b = int.tryParse(value.substring(4, 6), radix: 16);
  if (r == null || g == null || b == null) return null;
  return (r, g, b);
}

String _hexFromRgb(int r, int g, int b) {
  final rr = r.clamp(0, 255).toRadixString(16).padLeft(2, '0');
  final gg = g.clamp(0, 255).toRadixString(16).padLeft(2, '0');
  final bb = b.clamp(0, 255).toRadixString(16).padLeft(2, '0');
  return '#$rr$gg$bb';
}

String _repeatChar(String char, int count) {
  if (count <= 0) return '';
  if (count == 1) return char;
  final buffer = StringBuffer();
  for (var i = 0; i < count; i++) {
    buffer.write(char);
  }
  return buffer.toString();
}

void _drawStyledContent(
  Canvas canvas,
  String content,
  int startX,
  int startY, {
  bool treatSpacesAsTransparent = false,
}) {
  final styled = StyledString(content);
  final styledBounds = styled.bounds();
  final tempCanvas = Canvas(styledBounds.width, styledBounds.height);
  try {
    styled.draw(tempCanvas, tempCanvas.bounds());

    for (var y = 0; y < styledBounds.height; y++) {
      for (var x = 0; x < styledBounds.width; x++) {
        final destX = startX + x;
        final destY = startY + y;

        if (destX < 0 || destY < 0) continue;
        if (destX >= canvas.width() || destY >= canvas.height()) continue;

        final srcCell = tempCanvas.cellAt(x, y);
        if (srcCell == null || srcCell.isZero) continue;
        if (treatSpacesAsTransparent && srcCell.isEmpty) continue;

        canvas.setCellOwned(destX, destY, srcCell.clone());
      }
    }
  } finally {
    tempCanvas.dispose();
  }
}
