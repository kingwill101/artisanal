/// Multi-series braille line chart painter.
///
/// {@category Ultraviolet}
/// {@subCategory Rendering}
library;

import 'dart:math' as math;
import 'dart:typed_data';

import '../unicode/grapheme.dart';
import '../unicode/width.dart';
import 'braille.dart';
import 'cell.dart';
import 'geometry.dart';
import 'paint_utils.dart';
import 'screen.dart';

/// Formats a value for a chart axis label.
typedef ChartValueFormatter = String Function(double value);

/// One data series rendered by [drawBrailleChart].
///
/// Each non-gap value is a sample in x order. Missing (`null`) and non-finite
/// values break the line instead of connecting across the gap. The series
/// [style] is applied to every braille cell painted for the series; when
/// series share a cell, the series drawn later wins that cell's style.
///
/// {@category Ultraviolet}
/// {@subCategory Rendering}
final class BrailleChartSeries {
  /// Creates a chart series from [values] and an optional cell [style].
  const BrailleChartSeries({
    required this.values,
    this.style = const UvStyle(),
  });

  /// Sample values in x order; `null` and non-finite values are gaps.
  final List<num?> values;

  /// Style applied to the braille cells for this series.
  final UvStyle style;
}

/// Draws a multi-series braille line chart into [area].
///
/// The plot uses braille pixels (2 columns × 4 rows per terminal cell) and
/// supports multiple styled series. Values are normalized against the combined
/// finite range of all series or explicit [min]/[max] bounds; out-of-range
/// values clamp to the plot edges. Each series independently spans the plot's
/// horizontal pixel range, and gaps split the line into separate segments.
///
/// When [showAxis] is true and the area is tall and wide enough, the maximum
/// and minimum bound labels are drawn in a left-hand gutter (top and bottom
/// rows), formatted with [formatter] and styled with [axisStyle]. The default
/// formatter prints integers without decimals and other values with up to two
/// decimal places. If the gutter would leave no plotting columns, the axis is
/// omitted and the full width is used for the plot.
///
/// Empty series, all-gap series, and `1×1` areas are handled without throwing.
/// Throws [ArgumentError] when [min] or [max] is non-finite, or when `min > max`.
void drawBrailleChart(
  Screen screen,
  Rectangle area,
  List<BrailleChartSeries> series, {
  double? min,
  double? max,
  bool showAxis = true,
  ChartValueFormatter? formatter,
  UvStyle axisStyle = const UvStyle(),
}) {
  if (area.isEmpty) return;
  if (series.length > 0xFFFE) {
    throw ArgumentError.value(
      series.length,
      'series',
      'at most 65534 series are supported',
    );
  }

  final range = resolveValueRange(_allValues(series), min: min, max: max);
  final format = formatter ?? _defaultFormatter;
  final method = screen.widthMethod();

  var plotX = area.minX;
  var plotWidth = area.width;
  if (showAxis && area.height >= 2) {
    final topLabel = format(range.max);
    final bottomLabel = format(range.min);
    final labelWidth = math.max(
      method.stringWidth(topLabel),
      method.stringWidth(bottomLabel),
    );
    if (labelWidth > 0 && labelWidth + 1 < area.width) {
      _drawLabel(
        screen,
        area.minX,
        area.minY,
        labelWidth,
        topLabel,
        axisStyle,
        method,
      );
      _drawLabel(
        screen,
        area.minX,
        area.maxY - 1,
        labelWidth,
        bottomLabel,
        axisStyle,
        method,
      );
      plotX = area.minX + labelWidth + 1;
      plotWidth = area.width - labelWidth - 1;
    }
  }

  final pixelWidth = plotWidth * 2;
  final pixelHeight = area.height * 4;
  final owners = Uint16List(pixelWidth * pixelHeight);
  final cellOwners = Uint16List(plotWidth * area.height);

  for (var index = 0; index < series.length; index++) {
    final values = series[index].values;
    final count = values.length;
    if (count == 0) continue;
    final marker = index + 1;
    var hasPrevious = false;
    var previousX = 0;
    var previousY = 0;
    for (var i = 0; i < count; i++) {
      final normalized = normalizeValue(values[i], range.min, range.max);
      if (normalized == null) {
        hasPrevious = false;
        continue;
      }
      final x = count == 1 ? 0 : (i * (pixelWidth - 1) / (count - 1)).round();
      final y = ((1 - normalized) * (pixelHeight - 1)).round();
      if (hasPrevious) {
        _plotLine(
          owners,
          cellOwners,
          pixelWidth,
          plotWidth,
          previousX,
          previousY,
          x,
          y,
          marker,
        );
      } else {
        _plotDot(owners, cellOwners, pixelWidth, plotWidth, x, y, marker);
      }
      hasPrevious = true;
      previousX = x;
      previousY = y;
    }
  }

  final caches = List<Map<int, Cell>?>.filled(series.length, null);
  for (var cy = 0; cy < area.height; cy++) {
    final startY = cy << 2;
    final destY = area.minY + cy;
    for (var cx = 0; cx < plotWidth; cx++) {
      final startX = cx << 1;
      var mask = 0;
      for (var dy = 0; dy < 4; dy++) {
        final row = (startY + dy) * pixelWidth;
        for (var dx = 0; dx < 2; dx++) {
          if (owners[row + startX + dx] != 0) {
            mask |= brailleDotBits[(dy << 1) + dx];
          }
        }
      }
      if (mask == 0) continue;
      final marker = cellOwners[cy * plotWidth + cx];
      if (marker == 0) continue;
      final seriesIndex = marker - 1;
      final cache = caches[seriesIndex] ??= <int, Cell>{};
      final cell = cache[mask] ??= Cell(
        content: brailleGlyphs[mask],
        style: series[seriesIndex].style,
      );
      screen.setCell(plotX + cx, destY, cell);
    }
  }
}

Iterable<num?> _allValues(List<BrailleChartSeries> series) sync* {
  for (final item in series) {
    yield* item.values;
  }
}

void _plotDot(
  Uint16List owners,
  Uint16List cellOwners,
  int pixelWidth,
  int cellWidth,
  int x,
  int y,
  int marker,
) {
  owners[y * pixelWidth + x] = marker;
  cellOwners[(y >> 2) * cellWidth + (x >> 1)] = marker;
}

void _plotLine(
  Uint16List owners,
  Uint16List cellOwners,
  int pixelWidth,
  int cellWidth,
  int x0,
  int y0,
  int x1,
  int y1,
  int marker,
) {
  final dx = (x1 - x0).abs();
  final dy = (y1 - y0).abs();
  final sx = x0 < x1 ? 1 : -1;
  final sy = y0 < y1 ? 1 : -1;
  var err = dx - dy;
  var cx = x0;
  var cy = y0;
  while (true) {
    owners[cy * pixelWidth + cx] = marker;
    cellOwners[(cy >> 2) * cellWidth + (cx >> 1)] = marker;
    if (cx == x1 && cy == y1) break;
    final e2 = err << 1;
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

void _drawLabel(
  Screen screen,
  int minX,
  int y,
  int width,
  String text,
  UvStyle style,
  WidthMethod method,
) {
  final totalWidth = method.stringWidth(text);
  if (totalWidth <= 0) return;
  var x = minX + width - totalWidth;
  var index = 0;
  while (index < text.length) {
    final read = readGraphemeAt(text, index);
    final grapheme = read.grapheme;
    if (grapheme.isEmpty) break;
    index = read.nextIndex;
    final graphemeWidth = method.stringWidth(grapheme);
    if (graphemeWidth <= 0) continue;
    if (x >= minX && x + graphemeWidth <= minX + width) {
      final cell = Cell.newCell(method, grapheme)..style = style;
      if (screen is OwnedCellScreen) {
        screen.setCellOwned(x, y, cell);
      } else {
        screen.setCell(x, y, cell);
      }
    }
    x += graphemeWidth;
  }
}

String _defaultFormatter(double value) {
  if (value == 0) return '0';
  if (value == value.roundToDouble() && value.abs() < 1e15) {
    return value.toStringAsFixed(0);
  }
  var text = value.toStringAsFixed(2);
  while (text.endsWith('0')) {
    text = text.substring(0, text.length - 1);
  }
  if (text.endsWith('.')) {
    text = text.substring(0, text.length - 1);
  }
  if (text == '0' || text == '-0') return value.toString();
  return text;
}
