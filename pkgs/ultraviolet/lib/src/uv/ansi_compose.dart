/// Composing styled strings onto a [Screen] without clearing the destination.
///
/// A styled string drawn over a pre-filled surface (for example a container
/// background) must let transparent cells fall through to what is already
/// there. [drawStyledString] does that, either directly through a filtering
/// screen or through a temporary [Canvas], depending on whether the content
/// is safe to compose directly.
///
/// {@category Ultraviolet}
/// {@subCategory Rendering}
library;

import '../unicode/width.dart';
import 'canvas.dart';
import 'cell.dart';
import 'geometry.dart';
import 'screen.dart';
import 'styled_string.dart';
import 'terminal_graphics.dart' show mayContainTerminalGraphics;

/// Whether [content] can be composed onto its destination directly, without
/// an intermediate canvas.
///
/// Direct composition is only safe for content the parser appends cell by
/// cell: plain text, tabs and newlines, SGR sequences, and OSC 8 hyperlinks.
/// Anything else (rewrites, combining marks, private sequences, terminal
/// graphics, malformed escapes) needs the temporary-canvas path in
/// [drawStyledString].
///
/// {@category Ultraviolet}
bool canComposeStyledStringDirectly(String content) {
  if (mayContainTerminalGraphics(content)) return false;
  for (var i = 0; i < content.length;) {
    final code = content.codeUnitAt(i);
    if (code == 0x0a || code == 0x09) {
      i++;
      continue;
    }
    if (code == 0x1b) {
      if (i + 1 >= content.length) return false;
      final next = content.codeUnitAt(i + 1);
      if (next == 0x5b) {
        final end = _findSequenceFinal(content, i + 2);
        if (end < 0 ||
            content.codeUnitAt(end) != 0x6d ||
            !_isSafeSgrParams(content, i + 2, end)) {
          return false;
        }
        i = end + 1;
        continue;
      }
      if (next == 0x5d) {
        final end = _findOscEnd(content, i + 2);
        if (end < 0) return false;
        final commandEnd = content.indexOf(';', i + 2);
        final terminatorLength = end >= 2 && content.codeUnitAt(end - 2) == 0x1b
            ? 2
            : 1;
        if (commandEnd < 0 ||
            commandEnd >= end ||
            content.substring(i + 2, commandEnd) != '8' ||
            !_isSafeOsc8(content, commandEnd + 1, end - terminatorLength)) {
          return false;
        }
        i = end;
        continue;
      }
      return false;
    }
    if (code == 0x0d ||
        code < 0x20 ||
        code == 0x7f ||
        (code >= 0x80 && code <= 0x9f)) {
      return false;
    }
    // Combining marks and format controls are not append-only cells.  Keep
    // these on the established temporary-canvas path.
    var codePoint = code;
    if (code >= 0xd800 && code <= 0xdbff) {
      if (i + 1 >= content.length) return false;
      final low = content.codeUnitAt(i + 1);
      if (low < 0xdc00 || low > 0xdfff) return false;
      codePoint = 0x10000 + ((code - 0xd800) << 10) + low - 0xdc00;
    } else if (code >= 0xdc00 && code <= 0xdfff) {
      return false;
    }
    if (runeWidth(codePoint) == 0) return false;
    i += codePoint > 0xffff ? 2 : 1;
  }
  return true;
}

bool _isSafeSgrParams(String text, int start, int end) {
  for (var i = start; i < end; i++) {
    final code = text.codeUnitAt(i);
    if (!((code >= 0x30 && code <= 0x39) ||
        code == 0x3b ||
        code == 0x3a ||
        code == 0x3f)) {
      return false;
    }
  }
  return true;
}

bool _isSafeOsc8(String text, int start, int end) {
  for (var i = start; i < end; i++) {
    final code = text.codeUnitAt(i);
    if (code < 0x20 || code == 0x7f || (code >= 0x80 && code <= 0x9f)) {
      return false;
    }
  }
  return true;
}

int _findSequenceFinal(String text, int start) {
  for (var i = start; i < text.length; i++) {
    final code = text.codeUnitAt(i);
    if (code >= 0x40 && code <= 0x7e) return i;
  }
  return -1;
}

int _findOscEnd(String text, int start) {
  for (var i = start; i < text.length; i++) {
    if (text.codeUnitAt(i) == 0x07) return i + 1;
    if (text.codeUnitAt(i) == 0x1b &&
        i + 1 < text.length &&
        text.codeUnitAt(i + 1) == 0x5c) {
      return i + 2;
    }
  }
  return -1;
}

/// Whether composing [content] as plain text would lose terminal state, so
/// it must go through a real cell canvas instead.
///
/// True when the content may carry terminal graphics, or when it contains
/// control sequences other than CSI (SGR included) and C1 CSI.
///
/// {@category Ultraviolet}
bool needsCanvasComposition(String content) {
  if (mayContainTerminalGraphics(content)) return true;
  return _hasUnsupportedControls(content);
}

bool _hasUnsupportedControls(String text) {
  for (var i = 0; i < text.length; i++) {
    final code = text.codeUnitAt(i);
    if (code == 0x1B) {
      if (i + 1 >= text.length) return true;
      final next = text.codeUnitAt(i + 1);
      if (next == 0x5B) continue; // CSI, including SGR.
      return true;
    }
    if (code == 0x9B) continue; // C1 CSI.
    if (code >= 0x80 && code <= 0x9F) return true;
  }
  return false;
}

/// Draws [content] onto [dest] at (`x`, `y`) without clearing the cells
/// underneath it.
///
/// Empty cells and unstyled spaces are transparent: they are skipped so the
/// destination content shows through, unless [skipTransparentSpaces] is
/// false. When a drawn cell has no background of its own and [fallbackBg]
/// has one, the fallback background is merged into the cell.
///
/// Content that [canComposeStyledStringDirectly] is parsed straight into
/// [dest] through a filtering screen, which disposes each skipped cell.
/// Other content is parsed into a temporary canvas and copied cell by cell;
/// the temporary canvas is disposed when the copy completes, releasing the
/// cells that were skipped.
///
/// {@category Ultraviolet}
void drawStyledString(
  Screen dest,
  String content,
  int x,
  int y, {
  UvStyle? fallbackBg,
  bool skipTransparentSpaces = true,
}) {
  final styled = StyledString(content);
  final styledBounds = styled.bounds();
  if (canComposeStyledStringDirectly(content)) {
    final area = Rectangle(
      minX: x,
      minY: y,
      maxX: x + styledBounds.width,
      maxY: y + styledBounds.height,
    );
    final screen = _ComposingScreen(
      dest,
      area,
      fallbackBg,
      skipTransparentSpaces: skipTransparentSpaces,
    );
    styled.draw(screen, area);
    return;
  }

  final destBounds = dest.bounds();
  final tempCanvas = Canvas(styledBounds.width, styledBounds.height);
  try {
    styled.draw(tempCanvas, tempCanvas.bounds());

    for (var row = 0; row < styledBounds.height; row++) {
      for (var col = 0; col < styledBounds.width; col++) {
        final destX = x + col;
        final destY = y + row;

        if (destX < destBounds.minX ||
            destY < destBounds.minY ||
            destX >= destBounds.maxX ||
            destY >= destBounds.maxY) {
          continue;
        }

        final srcCell = tempCanvas.cellAt(col, row);
        if (srcCell == null || srcCell.isZero) continue;
        // Skip layout/padding spaces that have no visible styling of their
        // own so the destination background remains visible. This covers
        // both plain empty cells and spaces that only carried a
        // foreground/default-background style after ANSI round-tripping.
        if (skipTransparentSpaces &&
            (srcCell.isEmpty || _isTransparentSpace(srcCell))) {
          continue;
        }

        final cell = srcCell.clone();
        _applyFallbackBg(cell, fallbackBg);
        _putCell(dest, destX, destY, cell);
      }
    }
  } finally {
    tempCanvas.dispose();
  }
}

bool _isTransparentSpace(Cell cell) {
  final style = cell.style;
  return cell.content == ' ' &&
      cell.width == 1 &&
      style.fg == null &&
      style.bg == null &&
      style.underlineColor == null &&
      style.underline == UnderlineStyle.none &&
      (style.attrs & Attr.reverse) == 0 &&
      cell.link.isZero;
}

void _applyFallbackBg(Cell cell, UvStyle? fallbackBg) {
  if (fallbackBg != null && fallbackBg.bg != null && cell.style.bg == null) {
    cell.style = cell.style.copyWith(bg: fallbackBg.bg);
  }
}

void _putCell(Screen dest, int x, int y, Cell cell) {
  if (dest is OwnedCellScreen) {
    dest.setCellOwned(x, y, cell);
  } else {
    dest.setCell(x, y, cell);
  }
}

/// Applies the transparent-space filtering of [drawStyledString] while the
/// parser writes directly to the destination.
final class _ComposingScreen
    implements Screen, OwnedCellScreen, ClearAreaScreen {
  _ComposingScreen(
    this._target,
    this._area,
    this._fallbackBg, {
    required this._skipTransparentSpaces,
  });

  final Screen _target;
  final Rectangle _area;
  final UvStyle? _fallbackBg;
  final bool _skipTransparentSpaces;

  @override
  Rectangle bounds() => _area;

  @override
  Cell? cellAt(int x, int y) => _target.cellAt(x, y);

  @override
  WidthMethod widthMethod() => _target.widthMethod();

  // The destination was already filled by the caller. Clearing here would
  // erase that background before the parser starts writing.
  @override
  void clearArea(Rectangle area) {}

  @override
  void setCell(int x, int y, Cell? cell) {
    if (cell == null) return;
    _write(x, y, cell.clone());
  }

  @override
  void setCellOwned(int x, int y, Cell? cell) {
    if (cell == null) return;
    _write(x, y, cell);
  }

  void _write(int x, int y, Cell cell) {
    if (_skipTransparentSpaces && (cell.isEmpty || _isTransparentSpace(cell))) {
      cell.dispose();
      return;
    }

    _applyFallbackBg(cell, _fallbackBg);
    _putCell(_target, x, y, cell);
  }
}
