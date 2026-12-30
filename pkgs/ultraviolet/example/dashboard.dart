import 'dart:io';
import 'dart:math' as math;

import 'package:ultraviolet/ultraviolet.dart';

/// Dashboard-flavoured showcase for the draw painters.
///
/// Renders one static frame into an offscreen cell [Canvas] and prints it,
/// demonstrating:
/// - [PixelCanvas] blocks mode (half-block gradient)
/// - [PixelCanvas] braille mode (spiral plot)
/// - [drawSparklineRow]
/// - [drawMeter]
/// - [drawBrailleChart] with a labelled axis and two styled series
///
/// Run with: `dart run example/dashboard.dart`
void main() {
  const background = UvRgb(10, 14, 22);
  const borderColor = UvRgb(58, 76, 106);
  const titleColor = UvRgb(190, 220, 255);
  const muted = UvRgb(118, 138, 162);
  const cyan = UvRgb(86, 204, 242);
  const orange = UvRgb(255, 170, 84);
  const green = UvRgb(104, 216, 140);
  const yellow = UvRgb(248, 204, 92);
  const red = UvRgb(248, 112, 112);

  const borderStyle = UvStyle(fg: borderColor, bg: background);
  const titleStyle = UvStyle(fg: titleColor, bg: background, attrs: Attr.bold);
  const textStyle = UvStyle(fg: muted, bg: background);

  final canvas = Canvas(80, 25);
  canvas.fill(
    Cell(
      content: ' ',
      style: const UvStyle(bg: background),
    ),
  );

  _write(
    canvas,
    2,
    0,
    'UV draw painters  |  canvas / sparkline / meter / chart',
    titleStyle,
  );

  // --- 1. PixelCanvas blocks mode ---
  _panel(canvas, rect(2, 2, 34, 7), 'blocks canvas', borderStyle, titleStyle);
  final blocks = PixelCanvas(30, 8, background: background);
  for (var y = 0; y < blocks.height; y++) {
    for (var x = 0; x < blocks.width; x++) {
      final wave = (math.sin(x * 0.32 + y * 0.55) + 1) / 2;
      blocks.setPixel(
        x,
        y,
        UvRgb(
          (36 + 190 * wave).round(),
          (70 + 140 * (x / (blocks.width - 1))).round(),
          (200 - 120 * wave).round(),
        ),
      );
    }
  }
  blocks.drawCircle(25, 3, 2, const UvRgb(255, 232, 150), filled: true);
  blocks.drawLine(0, 7, 29, 0, const UvRgb(255, 255, 255));
  blocks.draw(canvas, rect(4, 4, 30, 4));

  // --- 2. PixelCanvas braille mode ---
  _panel(canvas, rect(38, 2, 40, 7), 'braille canvas', borderStyle, titleStyle);
  final braille = PixelCanvas(
    72,
    16,
    mode: PixelCanvasMode.braille,
    background: background,
  );
  for (var i = 0; i <= 260; i++) {
    final t = i / 260 * math.pi * 5;
    final radius = 2.5 + i * 0.045;
    final x = (36 + math.cos(t) * radius).round();
    final y = (8 + math.sin(t) * radius * 0.42).round();
    braille.setPixel(
      x,
      y,
      UvRgb(
        (90 + 160 * math.sin(t * 0.6).abs()).round(),
        (130 + 100 * math.cos(t * 0.4).abs()).round(),
        230,
      ),
    );
  }
  braille.drawCircle(36, 8, 7, cyan);
  braille.draw(canvas, rect(40, 4, 36, 4));

  // --- 3. Sparkline ---
  _panel(canvas, rect(2, 10, 34, 7), 'sparkline', borderStyle, titleStyle);
  _write(canvas, 4, 11, 'requests/s (newest at right)', textStyle);
  final samples = <num?>[
    for (var i = 0; i < 30; i++)
      i == 17 ? null : 46 + 22 * math.sin(i * 0.42) + i * 0.9,
  ];
  drawSparklineRow(
    canvas,
    rect(4, 13, 30, 1),
    samples,
    style: const UvStyle(fg: cyan, bg: background),
  );
  _write(canvas, 4, 15, 'gaps appear as breaks', textStyle);

  // --- 4. Meters ---
  _panel(canvas, rect(38, 10, 40, 7), 'meters', borderStyle, titleStyle);
  const trackStyle = UvStyle(fg: UvRgb(66, 82, 104), bg: background);
  final meters = <(String, double, UvColor)>[
    ('CPU', 0.42, green),
    ('MEM', 0.73, yellow),
    ('DSK', 0.91, red),
  ];
  for (var i = 0; i < meters.length; i++) {
    final (label, value, color) = meters[i];
    final row = 11 + i * 2;
    _write(canvas, 40, row, label, textStyle);
    drawMeter(
      canvas,
      rect(46, row, 24, 1),
      value,
      fillStyle: UvStyle(fg: color, bg: background),
      trackStyle: trackStyle,
    );
    _write(canvas, 72, row, '${(value * 100).round()}%', textStyle);
  }

  // --- 5. Multi-series braille chart ---
  _panel(
    canvas,
    rect(2, 18, 76, 7),
    'multi-series braille chart',
    borderStyle,
    titleStyle,
  );
  final fast = <num?>[
    for (var i = 0; i < 24; i++) i == 11 ? null : 55 + 22 * math.sin(i * 0.55),
  ];
  final slow = <num?>[
    for (var i = 0; i < 24; i++) 42 + 14 * math.cos(i * 0.42) + i * 1.1,
  ];
  drawBrailleChart(
    canvas,
    rect(4, 19, 72, 5),
    [
      BrailleChartSeries(
        values: fast,
        style: const UvStyle(fg: cyan, bg: background),
      ),
      BrailleChartSeries(
        values: slow,
        style: const UvStyle(fg: orange, bg: background),
      ),
    ],
    formatter: (value) => value.toStringAsFixed(0),
    axisStyle: const UvStyle(fg: muted, bg: background),
  );

  stdout.write('${canvas.render(trimTrailing: false)}\u001b[0m\n');
  canvas.dispose();
}

void _panel(
  Canvas canvas,
  Rectangle area,
  String title,
  UvStyle border,
  UvStyle titleStyle,
) {
  final minX = area.minX;
  final minY = area.minY;
  final maxX = area.maxX - 1;
  final maxY = area.maxY - 1;
  for (var x = minX; x <= maxX; x++) {
    canvas.setCell(x, minY, Cell(content: '─', style: border));
    canvas.setCell(x, maxY, Cell(content: '─', style: border));
  }
  for (var y = minY; y <= maxY; y++) {
    canvas.setCell(minX, y, Cell(content: '│', style: border));
    canvas.setCell(maxX, y, Cell(content: '│', style: border));
  }
  canvas.setCell(minX, minY, Cell(content: '┌', style: border));
  canvas.setCell(maxX, minY, Cell(content: '┐', style: border));
  canvas.setCell(minX, maxY, Cell(content: '└', style: border));
  canvas.setCell(maxX, maxY, Cell(content: '┘', style: border));
  _write(
    canvas,
    minX + 2,
    minY,
    ' $title ',
    titleStyle,
    maxWidth: area.width - 4,
  );
}

void _write(
  Canvas canvas,
  int x,
  int y,
  String text,
  UvStyle style, {
  int? maxWidth,
}) {
  final limit = maxWidth == null
      ? text.length
      : (text.length < maxWidth ? text.length : maxWidth);
  for (var i = 0; i < limit; i++) {
    canvas.setCell(x + i, y, Cell(content: text[i], style: style));
  }
}
