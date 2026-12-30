/// Sparkline painter for compact single-row value graphs.
///
/// {@category Ultraviolet}
/// {@subCategory Rendering}
library;

import 'cell.dart';
import 'geometry.dart';
import 'paint_utils.dart';
import 'screen.dart';

const String _sparklineBlocks = '▁▂▃▄▅▆▇█';

/// Draws a one-row sparkline into the first row of [area].
///
/// Each column in [area] represents one value, with the newest value at the
/// right edge. When [values] is shorter than the area width, leading columns
/// are rendered as gaps; when it is longer, the oldest values are dropped.
/// Values are normalized against the finite range of the visible values (or
/// explicit [min] and [max] bounds) and mapped to the eight block glyphs
/// `▁▂▃▄▅▆▇█`. `null` and non-finite values render as spaces with [style].
///
/// [area] only uses its first row (`area.minY`); pass a one-row rectangle for a
/// typical sparkline. If the bounds are flat (`min == max`), all finite values
/// map to the lowest block.
///
/// Throws [ArgumentError] when [min] or [max] is non-finite, or when
/// `min > max`.
void drawSparklineRow(
  Screen screen,
  Rectangle area,
  List<num?> values, {
  UvStyle style = const UvStyle(),
  double? min,
  double? max,
}) {
  if (area.isEmpty) return;
  final start = values.length - area.width;
  final range = resolveValueRange(
    start > 0 ? values.skip(start) : values,
    min: min,
    max: max,
  );

  // One lazily-built template per glyph plus one for blank gap cells. `setCell`
  // clones the template into the destination, so reusing it avoids per-cell
  // `Cell` allocations while sharing one `UvStyle` instance.
  final templates = List<Cell?>.filled(_sparklineBlocks.length + 1, null);
  const blankIndex = _sparklineBlocks.length;
  for (var column = 0; column < area.width; column++) {
    var glyphIndex = blankIndex;
    final valueIndex = start + column;
    if (valueIndex >= 0 && valueIndex < values.length) {
      final normalized = normalizeValue(
        values[valueIndex],
        range.min,
        range.max,
      );
      if (normalized != null) {
        glyphIndex = (normalized * (_sparklineBlocks.length - 1)).round();
      }
    }
    final glyph = glyphIndex == blankIndex ? ' ' : _sparklineBlocks[glyphIndex];
    final cell = templates[glyphIndex] ??= Cell(content: glyph, style: style);
    screen.setCell(area.minX + column, area.minY, cell);
  }
}
