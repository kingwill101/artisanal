/// Heatmap renderer for UV screens.
library;

import 'package:ultraviolet/core.dart';

import 'package:artisanal/style.dart' show Layout;

import 'core.dart';
import 'palette.dart';
import 'types.dart';

/// Draws a heatmap of the 2-D [grid] values into [area] on [screen].
void drawHeatmap(
  Screen screen,
  Rectangle area,
  List<List<double>> grid, {
  ChartRamp? ramp,
  bool useBackground = true,
  String glyph = ' ',
  bool showGrid = false,
  int gridRows = 3,
  int gridCols = 3,
  UvStyle gridStyle = const UvStyle(),
  List<String>? xLabels,
  List<String>? yLabels,
  UvStyle labelStyle = const UvStyle(),
}) {
  final width = area.width;
  final height = area.height;
  if (width <= 0 || height <= 0 || grid.isEmpty) return;

  final gridHeight = grid.length;
  final gridWidth = grid.first.length;
  if (gridWidth == 0) return;

  final rampToUse = ramp ?? ChartRamp.thermal();

  // Reserve the bottom row for x labels; cells plot above it.
  final hasXLabels = xLabels != null && xLabels.isNotEmpty;
  final plotHeight = hasXLabels && height > 1 ? height - 1 : height;
  final plotArea = Rectangle(
    minX: area.minX,
    minY: area.minY,
    maxX: area.maxX,
    maxY: area.minY + plotHeight,
  );

  final xScale = gridWidth / width;
  final yScale = gridHeight / plotHeight;

  for (var y = 0; y < plotHeight; y++) {
    final sourceY = (y * yScale).floor().clamp(0, gridHeight - 1);
    final row = grid[sourceY];
    for (var x = 0; x < width; x++) {
      final sourceX = (x * xScale).floor().clamp(0, gridWidth - 1);
      final value = clamp01(row[sourceX]);
      final style = rampToUse.styleFor(value, background: useBackground);
      final cellStyle = useBackground ? style : style.copyWith(clearBg: true);
      putCell(screen, area.minX + x, area.minY + y, glyph, cellStyle);
    }
  }

  if (showGrid) {
    drawGrid(
      screen,
      plotArea,
      rows: gridRows,
      cols: gridCols,
      style: gridStyle,
      hChar: '┄',
      vChar: '┆',
      intersectionChar: LineChars.cross,
      preserveBackground: useBackground,
    );
  }

  if (hasXLabels) {
    // One label per column, centered on its cells and truncated to
    // the cell width so neighbours never run together.
    final cellW = width / gridWidth;
    final slot = cellW.floor() < 1 ? 1 : cellW.floor();
    for (var i = 0; i < xLabels.length && i < gridWidth; i++) {
      final label = Layout.stripAnsi(Layout.truncate(xLabels[i], slot));
      final w = Layout.visibleLength(label);
      final center = (i + 0.5) * cellW;
      final x = (area.minX + (center - w / 2).round()).clamp(
        area.minX,
        area.maxX - w < area.minX ? area.minX : area.maxX - w,
      );
      putText(screen, area, x, area.maxY - 1, label, labelStyle);
    }
  }

  if (yLabels != null && yLabels.isNotEmpty) {
    drawAxisLabels(
      screen,
      area,
      yLabels: yLabels,
      reserveBottomRow: hasXLabels,
      style: labelStyle,
    );
  }
}
