/// Per-pixel shader painter using half-block cells.
///
/// {@category Ultraviolet}
/// {@subCategory Rendering}
library;

import 'cell.dart';
import 'color_utils.dart';
import 'geometry.dart';
import 'screen.dart';

/// Callback evaluated for each shader pixel.
///
/// Coordinates are local to the painted rectangle: `x` is the column
/// (`0..area.width - 1`) and `y` is the vertical pixel row
/// (`0..area.height * 2 - 1`), with two pixels per cell row. [time] is the
/// caller-supplied time in seconds.
typedef ShaderCallback = UvRgb Function(int x, int y, double time);

// 4×4 Bayer ordered-dithering thresholds.
const List<List<int>> _bayer4 = <List<int>>[
  <int>[0, 8, 2, 10],
  <int>[12, 4, 14, 6],
  <int>[3, 11, 1, 9],
  <int>[15, 7, 13, 5],
];

const double _ditherSpread = 48.0;
const int _maxCachedCells = 4096;

/// Paints a per-pixel shader into [area] using half-block cells.
///
/// [shade] is evaluated twice per cell (top and bottom pixel) and the two
/// colors are emitted as a `▀` cell with foreground/background colors. Pixels
/// whose alpha is zero are transparent; a fully transparent cell is skipped so
/// existing destination content remains visible.
///
/// When [palette] is non-empty, each pixel is quantized to the nearest palette
/// color. With [dither] enabled (default), 4×4 Bayer ordered dithering offsets
/// the quantized color so gradients render as stable stipple patterns. Cells
/// with identical color pairs share one cell/style template, which keeps style
/// IDs deduplicated for repeated palette colors.
///
/// [time] is forwarded to [shade] unchanged.
void drawShader(
  Screen screen,
  Rectangle area,
  ShaderCallback shade, {
  double time = 0,
  List<UvRgb>? palette,
  bool dither = true,
}) {
  if (area.isEmpty) return;
  final visible = area.intersect(screen.bounds());
  if (visible.isEmpty) return;
  final resolver = _ShaderPalette(palette, dither);

  final templates = <UvRgb?, Map<UvRgb?, Cell>>{};
  var cachedCells = 0;
  for (var destY = visible.minY; destY < visible.maxY; destY++) {
    final localCellY = destY - area.minY;
    final pixelY = localCellY << 1;
    for (var destX = visible.minX; destX < visible.maxX; destX++) {
      final pixelX = destX - area.minX;
      final top = resolver.resolve(shade(pixelX, pixelY, time), pixelX, pixelY);
      final bottom = resolver.resolve(
        shade(pixelX, pixelY + 1, time),
        pixelX,
        pixelY + 1,
      );
      if (top == null && bottom == null) continue;

      Cell? cell;
      if (cachedCells < _maxCachedCells) {
        final byTop = templates[top] ??= <UvRgb?, Cell>{};
        cell = byTop[bottom];
        if (cell == null) {
          cell = _shaderCell(top, bottom);
          byTop[bottom] = cell;
          cachedCells++;
        }
      } else {
        cell = _shaderCell(top, bottom);
      }
      screen.setCell(destX, destY, cell);
    }
  }
}

Cell _shaderCell(UvRgb? top, UvRgb? bottom) {
  if (top != null && bottom != null) {
    return Cell(
      content: '▀',
      style: UvStyle(fg: top, bg: bottom),
    );
  }
  if (top != null) {
    return Cell(
      content: '▀',
      style: UvStyle(fg: top),
    );
  }
  return Cell(
    content: '▄',
    style: UvStyle(fg: bottom),
  );
}

final class _ShaderPalette {
  _ShaderPalette(List<UvRgb>? palette, this.dither)
    : palette = _normalizePalette(palette);

  final List<UvRgb>? palette;
  final bool dither;

  static List<UvRgb>? _normalizePalette(List<UvRgb>? palette) {
    if (palette == null || palette.isEmpty) return null;
    final resolved = <UvRgb>[];
    for (final color in palette) {
      final clamped = _clampColor(color);
      if (clamped.a > 0) resolved.add(clamped);
    }
    return resolved.isEmpty ? null : resolved;
  }

  UvRgb? resolve(UvRgb color, int x, int y) {
    if (color.a <= 0) return null;
    final palette = this.palette;
    if (palette == null) {
      if (color.a <= 0) return null;
      return _clampColor(color);
    }
    var r = clampRgbChannel(color.r);
    var g = clampRgbChannel(color.g);
    var b = clampRgbChannel(color.b);
    if (dither) {
      final threshold = _bayer4[y & 3][x & 3] + 0.5;
      final offset = (threshold / 16.0 - 0.5) * _ditherSpread;
      r = clampRgbChannel((r + offset).round());
      g = clampRgbChannel((g + offset).round());
      b = clampRgbChannel((b + offset).round());
    }
    var best = palette.first;
    var bestDistance = 1 << 30;
    for (final candidate in palette) {
      final dr = r - candidate.r;
      final dg = g - candidate.g;
      final db = b - candidate.b;
      final distance = dr * dr + dg * dg + db * db;
      if (distance < bestDistance) {
        best = candidate;
        bestDistance = distance;
        if (distance == 0) break;
      }
    }
    return best;
  }
}

UvRgb _clampColor(UvRgb color) {
  final a = clampRgbChannel(color.a);
  final r = clampRgbChannel(color.r);
  final g = clampRgbChannel(color.g);
  final b = clampRgbChannel(color.b);
  if (a == color.a && r == color.r && g == color.g && b == color.b) {
    return color;
  }
  return UvRgb(r, g, b, a: a);
}

/// Quantizes a shader pixel to RGB555 with ordered dithering.
///
/// Pass local pixel coordinates (two vertical pixels per terminal cell).
/// The returned channels expand back to eight bits for terminal output.
UvRgb ditherRgb555(UvRgb color, int x, int y) {
  final threshold = (_bayer4[y & 3][x & 3] + 0.5) / 16;
  int channel(int value) {
    final level = (clampRgbChannel(value) * 31 / 255 + threshold).floor();
    return (level << 3) | (level >> 2);
  }

  return UvRgb(
    channel(color.r),
    channel(color.g),
    channel(color.b),
    a: color.a,
  );
}
