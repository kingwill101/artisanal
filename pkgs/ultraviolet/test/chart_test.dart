import 'package:test/test.dart';
import 'package:ultraviolet/core.dart';

const _red = UvRgb(255, 0, 0);
const _blue = UvRgb(0, 0, 255);
const _redStyle = UvStyle(fg: _red);
const _blueStyle = UvStyle(fg: _blue);

String _braille(int mask) => String.fromCharCode(0x2800 | mask);

void main() {
  group('drawBrailleChart', () {
    test('renders a constant series across a braille row', () {
      final screen = Canvas(4, 2);
      drawBrailleChart(
        screen,
        rect(0, 0, 4, 2),
        [
          BrailleChartSeries(values: [0, 0], style: _redStyle),
        ],
        min: 0,
        max: 1,
        showAxis: false,
      );
      for (var column = 0; column < 4; column++) {
        final bottom = screen.cellAt(column, 1)!;
        expect(bottom.content, _braille(0xC0));
        expect(bottom.style.fg, _red);
        expect(screen.cellAt(column, 0)!.isEmpty, isTrue);
      }
      expect(
        identical(screen.cellAt(0, 1)!.style, screen.cellAt(1, 1)!.style),
        isTrue,
      );
    });

    test('renders multiple series with their own styles', () {
      final screen = Canvas(2, 2);
      drawBrailleChart(
        screen,
        rect(0, 0, 2, 2),
        [
          BrailleChartSeries(values: [0, 0], style: _redStyle),
          BrailleChartSeries(values: [1, 1], style: _blueStyle),
        ],
        min: 0,
        max: 1,
        showAxis: false,
      );
      expect(screen.cellAt(0, 1)!.content, _braille(0xC0));
      expect(screen.cellAt(1, 1)!.content, _braille(0xC0));
      expect(screen.cellAt(0, 1)!.style.fg, _red);
      expect(screen.cellAt(1, 1)!.style.fg, _red);
      expect(screen.cellAt(0, 0)!.content, _braille(0x09));
      expect(screen.cellAt(1, 0)!.content, _braille(0x09));
      expect(screen.cellAt(0, 0)!.style.fg, _blue);
      expect(screen.cellAt(1, 0)!.style.fg, _blue);
    });

    test('breaks the line at missing and non-finite values', () {
      for (final gap in <num?>[null, double.nan, double.infinity]) {
        final screen = Canvas(3, 1);
        drawBrailleChart(
          screen,
          rect(0, 0, 3, 1),
          [
            BrailleChartSeries(values: [0, gap, 0], style: _redStyle),
          ],
          min: 0,
          max: 1,
          showAxis: false,
        );
        expect(screen.cellAt(0, 0)!.content, _braille(0x40));
        expect(screen.cellAt(1, 0)!.isEmpty, isTrue, reason: 'gap $gap');
        expect(screen.cellAt(2, 0)!.content, _braille(0x80));
      }
    });

    test('draws a labelled vertical axis with a formatter', () {
      const axisStyle = UvStyle(fg: UvRgb(120, 120, 120));
      final screen = Canvas(12, 4);
      drawBrailleChart(
        screen,
        rect(0, 0, 12, 4),
        [
          BrailleChartSeries(values: [0, 100], style: _redStyle),
        ],
        formatter: (value) => value.toStringAsFixed(0),
        axisStyle: axisStyle,
      );
      expect(screen.cellAt(0, 0)!.content, '1');
      expect(screen.cellAt(1, 0)!.content, '0');
      expect(screen.cellAt(2, 0)!.content, '0');
      expect(screen.cellAt(0, 0)!.style, axisStyle);
      expect(screen.cellAt(2, 3)!.content, '0');
      expect(screen.cellAt(0, 3)!.isEmpty, isTrue);
      expect(screen.cellAt(1, 3)!.isEmpty, isTrue);
      expect(screen.cellAt(2, 3)!.style, axisStyle);
      expect(screen.cellAt(3, 0)!.isEmpty, isTrue);

      var plotted = 0;
      for (var y = 0; y < 4; y++) {
        for (var x = 4; x < 12; x++) {
          final cell = screen.cellAt(x, y)!;
          if (cell.isEmpty) continue;
          expect(cell.style.fg, _red);
          plotted++;
        }
      }
      expect(plotted, greaterThan(0));
    });

    test('clamps values to explicit bounds and handles flat ranges', () {
      final flat = Canvas(2, 1);
      drawBrailleChart(flat, rect(0, 0, 2, 1), [
        BrailleChartSeries(values: [5, 5], style: _redStyle),
      ], showAxis: false);
      // A zero-width range maps finite values to 0 (bottom row).
      expect(flat.cellAt(0, 0)!.content, _braille(0xC0));
      expect(flat.cellAt(1, 0)!.content, _braille(0xC0));

      final mid = Canvas(2, 2);
      drawBrailleChart(
        mid,
        rect(0, 0, 2, 2),
        [
          BrailleChartSeries(values: [50, 50], style: _redStyle),
        ],
        min: 0,
        max: 100,
        showAxis: false,
      );
      expect(mid.cellAt(0, 1)!.content, _braille(0x09));
      expect(mid.cellAt(1, 1)!.content, _braille(0x09));
      expect(mid.cellAt(0, 0)!.isEmpty, isTrue);

      final clamped = Canvas(4, 2);
      drawBrailleChart(
        clamped,
        rect(0, 0, 4, 2),
        [
          BrailleChartSeries(values: [-10, 110], style: _redStyle),
        ],
        min: 0,
        max: 100,
        showAxis: false,
      );
      expect(clamped.cellAt(0, 1)!.content, _braille(0x60));
      expect(clamped.cellAt(3, 0)!.content, _braille(0x0A));
    });

    test('renders a single sample as a point', () {
      final screen = Canvas(1, 1);
      drawBrailleChart(
        screen,
        rect(0, 0, 1, 1),
        [
          BrailleChartSeries(values: [42], style: _redStyle),
        ],
        min: 0,
        max: 100,
        showAxis: false,
      );
      expect(screen.cellAt(0, 0)!.content, _braille(0x04));
      expect(screen.cellAt(0, 0)!.style.fg, _red);
    });

    test('handles empty and all-gap series', () {
      final empty = Canvas(8, 2);
      drawBrailleChart(empty, rect(0, 0, 8, 2), const []);
      expect(empty.cellAt(0, 0)!.content, '1');
      expect(empty.cellAt(0, 1)!.content, '0');
      for (var y = 0; y < 2; y++) {
        for (var x = 2; x < 8; x++) {
          expect(empty.cellAt(x, y)!.isEmpty, isTrue);
        }
      }

      final gaps = Canvas(8, 2);
      drawBrailleChart(gaps, rect(0, 0, 8, 2), [
        BrailleChartSeries(values: [null, double.nan, double.infinity]),
      ], showAxis: false);
      for (var y = 0; y < 2; y++) {
        for (var x = 0; x < 8; x++) {
          expect(gaps.cellAt(x, y)!.isEmpty, isTrue);
        }
      }
    });

    test('falls back to plot-only when the axis gutter would not fit', () {
      final screen = Canvas(2, 2);
      drawBrailleChart(screen, rect(0, 0, 2, 2), [
        BrailleChartSeries(values: [0, 1], style: _redStyle),
      ]);
      for (var y = 0; y < 2; y++) {
        for (var x = 0; x < 2; x++) {
          final cell = screen.cellAt(x, y)!;
          if (cell.isEmpty) continue;
          expect(cell.content.codeUnitAt(0), greaterThanOrEqualTo(0x2800));
        }
      }
    });

    test('handles 1x1 rects without writing outside the rect', () {
      final screen = Canvas(2, 2);
      drawBrailleChart(screen, rect(0, 0, 1, 1), [
        BrailleChartSeries(values: [0, 1], style: _redStyle),
      ]);
      expect(screen.cellAt(0, 0)!.content, isNotEmpty);
      expect(screen.cellAt(0, 0)!.style.fg, _red);
      expect(screen.cellAt(1, 0)!.isEmpty, isTrue);
      expect(screen.cellAt(0, 1)!.isEmpty, isTrue);
      expect(screen.cellAt(1, 1)!.isEmpty, isTrue);

      final offset = Canvas(3, 2);
      drawBrailleChart(offset, rect(1, 1, 1, 1), [
        BrailleChartSeries(values: [0, 1], style: _redStyle),
      ]);
      expect(offset.cellAt(1, 1)!.content, isNotEmpty);
      expect(offset.cellAt(0, 0)!.isEmpty, isTrue);
      expect(offset.cellAt(2, 0)!.isEmpty, isTrue);
    });

    test('ignores empty rects and rejects invalid bounds', () {
      final screen = Canvas(2, 2);
      drawBrailleChart(screen, rect(0, 0, 0, 2), [
        BrailleChartSeries(values: [1]),
      ]);
      drawBrailleChart(screen, rect(0, 0, 2, 0), [
        BrailleChartSeries(values: [1]),
      ]);
      expect(screen.cellAt(0, 0)!.isEmpty, isTrue);

      expect(
        () => drawBrailleChart(screen, rect(0, 0, 2, 2), [
          BrailleChartSeries(values: [1]),
        ], min: double.nan),
        throwsArgumentError,
      );
      expect(
        () => drawBrailleChart(screen, rect(0, 0, 2, 2), [
          BrailleChartSeries(values: [1]),
        ], max: double.infinity),
        throwsArgumentError,
      );
      expect(
        () => drawBrailleChart(
          screen,
          rect(0, 0, 2, 2),
          [
            BrailleChartSeries(values: [1]),
          ],
          min: 2,
          max: 1,
        ),
        throwsArgumentError,
      );
    });
  });
}
