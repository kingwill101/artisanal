/// Pixel-resolution painting surface backed by Ultraviolet cell buffers.
///
/// [PixelCanvas] stores one color per pixel and converts into ordinary [Cell]s
/// and [UvStyle]s when blitted into a [Screen] or [Buffer]. It is the pixel
/// counterpart to the cell-oriented `Canvas`: `Canvas` composes cells and
/// drawables, while `PixelCanvas` lets callers draw at sub-cell resolution and
/// then compose the result with `Canvas`, `ScreenBuffer`, or a terminal.
///
/// Two resolutions are supported:
///
/// - [PixelCanvasMode.blocks]: one pixel per cell column and two pixels per
///   cell row, rendered with the upper/lower half-block glyphs `▀` and `▄`.
/// - [PixelCanvasMode.braille]: two pixels per cell column and four pixels per
///   cell row, rendered with Unicode braille patterns (U+2800..U+28FF).
///
/// Empty pixels are transparent by default: they are skipped when blitting, so
/// painting a canvas over existing content preserves cells with no pixels.
/// Setting [background] paints every cell of the canvas with that background
/// color instead, making the canvas an opaque overlay. Call [clear] to reset
/// pixels to transparent, or [fill] to make every pixel opaque.
///
/// {@category Ultraviolet}
/// {@subCategory Rendering}
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'braille.dart';
import 'buffer.dart';
import 'cell.dart';
import 'cell_paint.dart';
import 'color_utils.dart';
import 'drawable.dart';
import 'geometry.dart';
import 'screen.dart';

/// Pixel resolution and glyph set used by a [PixelCanvas].
///
/// {@category Ultraviolet}
/// {@subCategory Rendering}
enum PixelCanvasMode {
  /// One pixel per cell column and two pixels per cell row, drawn with the
  /// upper and lower half-block glyphs.
  blocks,

  /// Two pixels per cell column and four pixels per cell row, drawn with
  /// Unicode braille patterns.
  braille;

  /// Horizontal pixels represented by one terminal cell.
  int get pixelsPerCellX => this == braille ? 2 : 1;

  /// Vertical pixels represented by one terminal cell.
  int get pixelsPerCellY => this == braille ? 4 : 2;
}

/// A mutable pixel grid that blits into Ultraviolet [Screen]s and [Buffer]s.
///
/// Pixel coordinates are zero-based. By default, pixels with no color are
/// transparent and skipped during blitting; set [background] to render every
/// covered cell with a background color. Colors are converted to [UvRgb]
/// (using the default [UvPaintPolicy] for palette colors) so the rendered
/// cells have the same color values as any other Ultraviolet paint path.
///
/// In [PixelCanvasMode.braille], a cell has only one foreground color. When a
/// cell contains pixels with different colors, the color of the most recently
/// painted pixel wins; the glyph keeps every lit dot in that color. This
/// matches painter order when multiple series share a cell.
///
/// {@category Ultraviolet}
/// {@subCategory Rendering}
final class PixelCanvas implements Drawable {
  /// Creates a pixel canvas of [width] × [height] pixels.
  ///
  /// The canvas is transparent unless [background] is supplied.
  ///
  /// Dimensions are in pixels, not cells. See [cellWidth] and [cellHeight] for
  /// the rendered cell extent, and [mode] for the resolution.
  PixelCanvas(
    int width,
    int height, {
    this.mode = PixelCanvasMode.blocks,
    this.background,
  }) {
    _width = _checkDimension(width, 'width');
    _height = _checkDimension(height, 'height');
    _pixels = Uint32List(_width * _height);
    if (mode == PixelCanvasMode.braille) {
      _brailleColors = Uint32List(cellWidth * cellHeight);
    }
  }

  /// Pixel resolution and glyph set used when blitting.
  final PixelCanvasMode mode;

  /// Optional color painted behind pixels that have no color.
  ///
  /// When `null` (the default), empty pixels and cells are transparent and
  /// skipped during blitting. When set, every cell covered by the canvas is
  /// rendered with this background color, including cells with no pixels.
  UvColor? background;

  late int _width;
  late int _height;
  late Uint32List _pixels;
  Uint32List? _brailleColors;

  static final UvPaintPolicy _defaultPaintPolicy = UvPaintPolicy();
  static const UvRgb _defaultCanvasColor = UvRgb(204, 204, 204);

  static int _checkDimension(int value, String name) {
    if (value < 0) {
      throw ArgumentError.value(value, name, 'must be non-negative');
    }
    return value;
  }

  /// Canvas width in pixels.
  int get width => _width;

  /// Canvas height in pixels.
  int get height => _height;

  /// Terminal cell columns required to display this canvas.
  int get cellWidth =>
      (_width + mode.pixelsPerCellX - 1) ~/ mode.pixelsPerCellX;

  /// Terminal cell rows required to display this canvas.
  int get cellHeight =>
      (_height + mode.pixelsPerCellY - 1) ~/ mode.pixelsPerCellY;

  /// Returns the drawable bounds in cells.
  @override
  Rectangle bounds() => rect(0, 0, cellWidth, cellHeight);

  /// Resizes the canvas to [width] × [height] pixels, preserving the overlap.
  ///
  /// New pixels are transparent. Pixels outside the new dimensions are
  /// discarded.
  void resize(int width, int height) {
    final newWidth = _checkDimension(width, 'width');
    final newHeight = _checkDimension(height, 'height');
    if (newWidth == _width && newHeight == _height) return;
    final next = Uint32List(newWidth * newHeight);
    final copyWidth = newWidth < _width ? newWidth : _width;
    final copyHeight = newHeight < _height ? newHeight : _height;
    for (var y = 0; y < copyHeight; y++) {
      next.setRange(
        y * newWidth,
        y * newWidth + copyWidth,
        _pixels,
        y * _width,
      );
    }
    _width = newWidth;
    _height = newHeight;
    _pixels = next;
    final braille = _brailleColors;
    if (braille != null) {
      _brailleColors = Uint32List(cellWidth * cellHeight);
      _rebuildBrailleColors();
    }
  }

  /// Resets every pixel to transparent.
  void clear() {
    _pixels.fillRange(0, _pixels.length, 0);
    _brailleColors?.fillRange(0, _brailleColors!.length, 0);
  }

  /// Fills every pixel with [color], or clears the canvas when `null`.
  void fill(UvColor? color) {
    final packed = _packColor(color);
    _pixels.fillRange(0, _pixels.length, packed);
    final braille = _brailleColors;
    if (braille != null) {
      if (packed == 0) {
        braille.fillRange(0, braille.length, 0);
      } else {
        braille.fillRange(0, braille.length, packed);
      }
    }
  }

  /// Sets the pixel at ([x], [y]) to [color], or clears it when `null`.
  ///
  /// Out-of-bounds coordinates are ignored.
  void setPixel(int x, int y, UvColor? color) {
    if (x < 0 || y < 0 || x >= _width || y >= _height) return;
    _setPackedPixel(x, y, _packColor(color));
  }

  /// Returns the color of the pixel at ([x], [y]), or `null` when transparent
  /// or out of bounds.
  UvRgb? getPixel(int x, int y) {
    if (x < 0 || y < 0 || x >= _width || y >= _height) return null;
    final packed = _pixels[y * _width + x];
    return packed == 0 ? null : _unpackColor(packed);
  }

  /// Whether the pixel at ([x], [y]) is inside the canvas and painted.
  bool hasPixel(int x, int y) =>
      x >= 0 &&
      y >= 0 &&
      x < _width &&
      y < _height &&
      _pixels[y * _width + x] != 0;

  /// Draws a one-pixel-wide line from ([x0], [y0]) to ([x1], [y1]).
  ///
  /// Endpoints are inclusive and out-of-bounds pixels are clipped. Passing
  /// `null` for [color] erases the line's pixels.
  void drawLine(int x0, int y0, int x1, int y1, UvColor? color) {
    final packed = _packColor(color);
    final dx = (x1 - x0).abs();
    final dy = (y1 - y0).abs();
    final sx = x0 < x1 ? 1 : -1;
    final sy = y0 < y1 ? 1 : -1;
    var err = dx - dy;
    var cx = x0;
    var cy = y0;
    while (true) {
      _setPackedPixel(cx, cy, packed);
      if (cx == x1 && cy == y1) break;
      // Multiply instead of shifting: dart2js compiles `err << 1` into an
      // unsigned shift (`>>> 0`), which turns a negative error term into a
      // huge positive one and makes steep lines (dy > dx) loop forever in
      // the browser. Multiplication keeps signed semantics everywhere.
      final e2 = err * 2;
      if (e2 > -dy) {
        err -= dy;
        cx += sx;
      }
      if (e2 < dx) {
        err += dx;
        cy += sy;
      }
    }
  }

  /// Draws a rectangle at ([x], [y]) with [width] × [height] pixels.
  ///
  /// Draws an outline by default, or a solid rectangle when [filled] is true.
  /// Non-positive sizes are ignored and out-of-bounds pixels are clipped.
  void drawRect(
    int x,
    int y,
    int width,
    int height,
    UvColor? color, {
    bool filled = false,
  }) {
    if (width <= 0 || height <= 0) return;
    final packed = _packColor(color);
    if (filled) {
      for (var py = y; py < y + height; py++) {
        for (var px = x; px < x + width; px++) {
          _setPackedPixel(px, py, packed);
        }
      }
      return;
    }
    final right = x + width - 1;
    final bottom = y + height - 1;
    for (var px = x; px <= right; px++) {
      _setPackedPixel(px, y, packed);
      _setPackedPixel(px, bottom, packed);
    }
    for (var py = y; py <= bottom; py++) {
      _setPackedPixel(x, py, packed);
      _setPackedPixel(right, py, packed);
    }
  }

  /// Draws a circle centered at ([centerX], [centerY]) with [radius] pixels.
  ///
  /// Draws an outline by default, or a filled disc when [filled] is true.
  /// Negative radii are ignored and out-of-bounds pixels are clipped.
  void drawCircle(
    int centerX,
    int centerY,
    int radius,
    UvColor? color, {
    bool filled = false,
  }) {
    if (radius < 0) return;
    final packed = _packColor(color);
    final radiusSquared = radius * radius;
    for (var dy = -radius; dy <= radius; dy++) {
      final dx = math.sqrt(radiusSquared - dy * dy).floor();
      final py = centerY + dy;
      if (filled) {
        for (var px = centerX - dx; px <= centerX + dx; px++) {
          _setPackedPixel(px, py, packed);
        }
      } else {
        _setPackedPixel(centerX - dx, py, packed);
        _setPackedPixel(centerX + dx, py, packed);
      }
    }
  }

  /// Draws this canvas into [screen], mapping cell `(0, 0)` to
  /// `(area.minX, area.minY)`.
  ///
  /// The blit is clipped to both [area] and the screen bounds. Transparent
  /// pixels are skipped, so empty canvas cells leave destination cells intact.
  @override
  void draw(Screen screen, Rectangle area) {
    if (area.isEmpty || cellWidth == 0 || cellHeight == 0) return;
    final visible = area.intersect(screen.bounds());
    if (visible.isEmpty) return;
    final firstCx = visible.minX - area.minX;
    final firstCy = visible.minY - area.minY;
    final lastCx = math.min(cellWidth, firstCx + visible.width);
    final lastCy = math.min(cellHeight, firstCy + visible.height);
    if (firstCx >= lastCx || firstCy >= lastCy) return;
    _blitCells(
      firstCx,
      lastCx,
      firstCy,
      lastCy,
      area.minX,
      area.minY,
      (x, y, cell) => screen.setCell(x, y, cell),
    );
  }

  /// Draws this canvas into [buffer], mapping cell `(0, 0)` to
  /// `(area.minX, area.minY)`.
  ///
  /// The blit is clipped to both [area] and the buffer bounds. Transparent
  /// pixels are skipped, so empty canvas cells leave destination cells intact.
  void blitToBuffer(Buffer buffer, Rectangle area) {
    if (area.isEmpty || cellWidth == 0 || cellHeight == 0) return;
    final visible = area.intersect(buffer.bounds());
    if (visible.isEmpty) return;
    final firstCx = visible.minX - area.minX;
    final firstCy = visible.minY - area.minY;
    final lastCx = math.min(cellWidth, firstCx + visible.width);
    final lastCy = math.min(cellHeight, firstCy + visible.height);
    if (firstCx >= lastCx || firstCy >= lastCy) return;
    _blitCells(
      firstCx,
      lastCx,
      firstCy,
      lastCy,
      area.minX,
      area.minY,
      (x, y, cell) => buffer.setCell(x, y, cell),
    );
  }

  void _setPackedPixel(int x, int y, int packed) {
    if (x < 0 || y < 0 || x >= _width || y >= _height) return;
    final index = y * _width + x;
    final previous = _pixels[index];
    if (previous == packed) return;
    _pixels[index] = packed;
    final braille = _brailleColors;
    if (braille != null) {
      final cellIndex = (y >> 2) * cellWidth + (x >> 1);
      if (packed != 0) {
        braille[cellIndex] = packed;
      } else if (braille[cellIndex] == previous) {
        braille[cellIndex] = _cellColorFromPixels(x >> 1, y >> 2);
      }
    }
  }

  int _cellColorFromPixels(int cellX, int cellY) {
    var color = 0;
    final startX = cellX << 1;
    final startY = cellY << 2;
    for (var dy = 0; dy < 4; dy++) {
      final y = startY + dy;
      if (y >= _height) break;
      final row = y * _width;
      for (var dx = 0; dx < 2; dx++) {
        final x = startX + dx;
        if (x >= _width) break;
        final packed = _pixels[row + x];
        if (packed != 0) color = packed;
      }
    }
    return color;
  }

  void _rebuildBrailleColors() {
    final braille = _brailleColors;
    if (braille == null) return;
    braille.fillRange(0, braille.length, 0);
    if (_width == 0 || _height == 0) return;
    final cw = cellWidth;
    for (var y = 0; y < _height; y++) {
      final row = y * _width;
      final cellRow = (y >> 2) * cw;
      for (var x = 0; x < _width; x++) {
        final packed = _pixels[row + x];
        if (packed != 0) braille[cellRow + (x >> 1)] = packed;
      }
    }
  }

  void _blitCells(
    int firstCx,
    int lastCx,
    int firstCy,
    int lastCy,
    int originX,
    int originY,
    void Function(int x, int y, Cell cell) put,
  ) {
    final backgroundPacked = _packColor(background);
    if (mode == PixelCanvasMode.blocks) {
      var cachedTop = 0;
      var cachedBottom = 0;
      var cachedGlyph = '';
      Cell? cached;
      for (var cy = firstCy; cy < lastCy; cy++) {
        final topRow = (cy << 1) * _width;
        final bottomY = (cy << 1) + 1;
        final bottomRow = bottomY * _width;
        final hasBottom = bottomY < _height;
        final destY = originY + cy;
        for (var cx = firstCx; cx < lastCx; cx++) {
          final rawTop = _pixels[topRow + cx];
          final rawBottom = hasBottom ? _pixels[bottomRow + cx] : 0;
          final int top;
          final int bottom;
          if (backgroundPacked == 0) {
            if (rawTop == 0 && rawBottom == 0) continue;
            top = rawTop;
            bottom = rawBottom;
          } else {
            top = rawTop == 0 ? backgroundPacked : rawTop;
            bottom = rawBottom == 0 ? backgroundPacked : rawBottom;
          }
          final glyph = top != 0 ? '▀' : '▄';
          if (cached == null ||
              top != cachedTop ||
              bottom != cachedBottom ||
              glyph != cachedGlyph) {
            final UvStyle style;
            if (top != 0 && bottom != 0) {
              style = UvStyle(fg: _unpackColor(top), bg: _unpackColor(bottom));
            } else if (top != 0) {
              style = UvStyle(fg: _unpackColor(top));
            } else {
              style = UvStyle(fg: _unpackColor(bottom));
            }
            cached = Cell(content: glyph, style: style);
            cachedTop = top;
            cachedBottom = bottom;
            cachedGlyph = glyph;
          }
          put(originX + cx, destY, cached);
        }
      }
      return;
    }

    final colors = _brailleColors!;
    final styles = <int, UvStyle>{};
    final templates = <int, Cell>{};
    Cell? backgroundCell;
    final backgroundRgb = backgroundPacked == 0
        ? null
        : _unpackColor(backgroundPacked);
    final backgroundStyle = backgroundRgb == null
        ? null
        : UvStyle(bg: backgroundRgb);
    final cw = cellWidth;
    for (var cy = firstCy; cy < lastCy; cy++) {
      final startY = cy << 2;
      final destY = originY + cy;
      for (var cx = firstCx; cx < lastCx; cx++) {
        final startX = cx << 1;
        var mask = 0;
        for (var dy = 0; dy < 4; dy++) {
          final y = startY + dy;
          if (y >= _height) break;
          final row = y * _width;
          for (var dx = 0; dx < 2; dx++) {
            final x = startX + dx;
            if (x >= _width) break;
            if (_pixels[row + x] != 0) {
              mask |= brailleDotBits[(dy << 1) + dx];
            }
          }
        }
        if (mask == 0) {
          if (backgroundStyle != null) {
            backgroundCell ??= Cell(content: ' ', style: backgroundStyle);
            put(originX + cx, destY, backgroundCell);
          }
          continue;
        }
        var color = colors[cy * cw + cx];
        if (color == 0) {
          color = _cellColorFromPixels(cx, cy);
          if (color == 0) continue;
        }
        final style = styles[color] ??= UvStyle(
          fg: _unpackColor(color),
          bg: backgroundRgb,
        );
        final key = (color << 8) | mask;
        final template = templates[key] ??= Cell(
          content: brailleGlyphs[mask],
          style: style,
        );
        put(originX + cx, destY, template);
      }
    }
  }

  static int _packColor(UvColor? color) {
    if (color == null) return 0;
    final rgb = color is UvRgb
        ? color
        : _defaultPaintPolicy.resolveColor(color, _defaultCanvasColor);
    final a = clampRgbChannel(rgb.a);
    if (a == 0) return 0;
    return (a << 24) |
        (clampRgbChannel(rgb.r) << 16) |
        (clampRgbChannel(rgb.g) << 8) |
        clampRgbChannel(rgb.b);
  }

  static UvRgb _unpackColor(int packed) => UvRgb(
    (packed >> 16) & 0xFF,
    (packed >> 8) & 0xFF,
    packed & 0xFF,
    a: (packed >> 24) & 0xFF,
  );
}
