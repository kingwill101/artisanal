import 'package:test/test.dart';
import 'package:ultraviolet/core.dart';

void main() {
  group('drawSparklineRow', () {
    test('puts the newest value at the right and pads old gaps', () {
      final screen = Canvas(4, 1);
      drawSparklineRow(screen, rect(0, 0, 4, 1), [0, 1]);
      expect(screen.cellAt(0, 0)!.content, ' ');
      expect(screen.cellAt(1, 0)!.content, ' ');
      expect(screen.cellAt(2, 0)!.content, '▁');
      expect(screen.cellAt(3, 0)!.content, '█');
    });

    test('drops older values and scales the visible window', () {
      final screen = Canvas(3, 1);
      drawSparklineRow(screen, rect(0, 0, 3, 1), [100, 0.25, 0.5, 1]);
      // Visible window is [0.25, 0.5, 1].
      expect(screen.cellAt(0, 0)!.content, '▁');
      expect(screen.cellAt(1, 0)!.content, '▃');
      expect(screen.cellAt(2, 0)!.content, '█');
    });

    test('maps gaps, NaN, and infinities to spaces', () {
      const style = UvStyle(fg: UvRgb(1, 2, 3), attrs: Attr.bold);
      final screen = Canvas(5, 1);
      drawSparklineRow(screen, rect(0, 0, 5, 1), [
        1,
        null,
        double.nan,
        double.infinity,
        2,
      ], style: style);
      expect(screen.cellAt(0, 0)!.content, '▁');
      for (var column = 1; column <= 3; column++) {
        expect(screen.cellAt(column, 0)!.content, ' ');
      }
      expect(screen.cellAt(4, 0)!.content, '█');
      for (var column = 0; column < 5; column++) {
        expect(screen.cellAt(column, 0)!.style, style);
      }
    });

    test('handles empty values and flat ranges', () {
      final empty = Canvas(3, 1);
      drawSparklineRow(empty, rect(0, 0, 3, 1), const []);
      for (var column = 0; column < 3; column++) {
        expect(empty.cellAt(column, 0)!.content, ' ');
      }

      final flat = Canvas(3, 1);
      drawSparklineRow(flat, rect(0, 0, 3, 1), [5, 5, 5]);
      expect(flat.cellAt(0, 0)!.content, '▁');
      expect(flat.cellAt(1, 0)!.content, '▁');
      expect(flat.cellAt(2, 0)!.content, '▁');
    });

    test('honors explicit bounds and clamps out-of-range values', () {
      final half = Canvas(1, 1);
      drawSparklineRow(half, rect(0, 0, 1, 1), [0.5], min: 0, max: 1);
      expect(half.cellAt(0, 0)!.content, '▅');

      final clamped = Canvas(2, 1);
      drawSparklineRow(clamped, rect(0, 0, 2, 1), [-100, 100], min: -1, max: 1);
      expect(clamped.cellAt(0, 0)!.content, '▁');
      expect(clamped.cellAt(1, 0)!.content, '█');
    });

    test('uses only the first row and clips to the rect', () {
      const style = UvStyle(fg: UvRgb(10, 20, 30));
      final screen = Canvas(4, 2);
      drawSparklineRow(screen, rect(1, 0, 2, 2), [0, 1], style: style);
      expect(screen.cellAt(1, 0)!.content, '▁');
      expect(screen.cellAt(2, 0)!.content, '█');
      expect(screen.cellAt(1, 0)!.style, style);
      expect(screen.cellAt(0, 0)!.isEmpty, isTrue);
      expect(screen.cellAt(3, 0)!.isEmpty, isTrue);
      expect(screen.cellAt(1, 1)!.isEmpty, isTrue);
      expect(screen.cellAt(2, 1)!.isEmpty, isTrue);
    });

    test('supports 1x1 rects and ignores empty rects', () {
      final small = Canvas(2, 2);
      drawSparklineRow(small, rect(1, 1, 1, 1), [0.5], min: 0, max: 1);
      expect(small.cellAt(1, 1)!.content, '▅');
      expect(small.cellAt(0, 0)!.isEmpty, isTrue);
      expect(small.cellAt(1, 0)!.isEmpty, isTrue);
      expect(small.cellAt(0, 1)!.isEmpty, isTrue);

      final untouched = Canvas(2, 1);
      drawSparklineRow(untouched, rect(0, 0, 0, 1), [1]);
      drawSparklineRow(untouched, rect(0, 0, 2, 0), [1]);
      expect(untouched.cellAt(0, 0)!.isEmpty, isTrue);
      expect(untouched.cellAt(1, 0)!.isEmpty, isTrue);
    });

    test('rejects invalid bounds', () {
      final screen = Canvas(1, 1);
      expect(
        () => drawSparklineRow(screen, rect(0, 0, 1, 1), [1], min: double.nan),
        throwsArgumentError,
      );
      expect(
        () => drawSparklineRow(screen, rect(0, 0, 1, 1), [
          1,
        ], max: double.infinity),
        throwsArgumentError,
      );
      expect(
        () => drawSparklineRow(screen, rect(0, 0, 1, 1), [1], min: 2, max: 1),
        throwsArgumentError,
      );
    });
  });
}
