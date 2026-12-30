/// Eighth-cell meter painter for compact progress and level bars.
///
/// {@category Ultraviolet}
/// {@subCategory Rendering}
library;

import 'cell.dart';
import 'geometry.dart';
import 'screen.dart';

const String _eighthBlocks = '▏▎▍▌▋▊▉';

/// Draws a horizontal meter for [value] in the first row of [area].
///
/// [value] is clamped to `0..1` (NaN renders as zero) and converted to eight
/// increments per cell: full cells use `█`, a trailing partial cell uses the
/// matching horizontal block glyph from `▏▎▍▌▋▊▉`, and remaining cells use
/// [trackGlyph] with [trackStyle]. The fill glyphs use [fillStyle].
///
/// [area] only uses its first row (`area.minY`); pass a one-row rectangle for a
/// typical meter.
void drawMeter(
  Screen screen,
  Rectangle area,
  double value, {
  UvStyle fillStyle = const UvStyle(),
  UvStyle trackStyle = const UvStyle(),
  String trackGlyph = '░',
}) {
  if (area.isEmpty) return;
  final width = area.width;
  final normalized = value.isNaN ? 0.0 : value.clamp(0.0, 1.0).toDouble();
  final totalEighths = width * 8;
  final eighths = normalized >= 1.0
      ? totalEighths
      : (normalized * totalEighths + 1e-9).floor().clamp(0, totalEighths);
  final fullCells = eighths ~/ 8;
  final remainder = eighths % 8;

  // Templates are reused through `setCell`, which clones cells into the
  // destination; this avoids rebuilding the same fill cell for every column.
  final fillTemplates = <String, Cell>{};
  final trackCell = Cell(
    content: trackGlyph.isEmpty ? ' ' : trackGlyph,
    style: trackStyle,
  );

  for (var column = 0; column < width; column++) {
    final Cell cell;
    if (column < fullCells) {
      cell = fillTemplates['█'] ??= Cell(content: '█', style: fillStyle);
    } else if (column == fullCells && remainder > 0) {
      final glyph = _eighthBlocks[remainder - 1];
      cell = fillTemplates[glyph] ??= Cell(content: glyph, style: fillStyle);
    } else {
      cell = trackCell;
    }
    screen.setCell(area.minX + column, area.minY, cell);
  }
}
