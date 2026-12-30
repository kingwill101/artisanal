import 'package:test/test.dart';
import 'package:ultraviolet/core.dart';

const _fill = UvStyle(fg: UvRgb(255, 0, 0), attrs: Attr.bold);
const _track = UvStyle(fg: UvRgb(100, 100, 100));

void main() {
  group('drawMeter', () {
    test('fills full and partial cells in eighth increments', () {
      final screen = Canvas(8, 1);
      drawMeter(screen, rect(0, 0, 8, 1), 0.5);
      expect(
        [for (var x = 0; x < 8; x++) screen.cellAt(x, 0)!.content],
        ['█', '█', '█', '█', '░', '░', '░', '░'],
      );
    });

    test('renders every partial eighth block', () {
      final expected = <double, String>{
        0.125: '▏',
        0.25: '▎',
        0.375: '▍',
        0.5: '▌',
        0.625: '▋',
        0.75: '▊',
        0.875: '▉',
      };
      for (final entry in expected.entries) {
        final screen = Canvas(1, 1);
        drawMeter(screen, rect(0, 0, 1, 1), entry.key);
        expect(
          screen.cellAt(0, 0)!.content,
          entry.value,
          reason: 'value ${entry.key}',
        );
      }
    });

    test('handles 0, 1, floating boundaries, and invalid values', () {
      String glyphFor(double value, {int width = 1}) {
        final screen = Canvas(width, 1);
        drawMeter(screen, rect(0, 0, width, 1), value);
        return [for (var x = 0; x < width; x++) screen.cellAt(x, 0)!.content]
            .join();
      }

      expect(glyphFor(0), '░');
      expect(glyphFor(1), '█');
      expect(glyphFor(0.3, width: 10), '███░░░░░░░');
      expect(glyphFor(-1), '░');
      expect(glyphFor(2), '█');
      expect(glyphFor(double.nan), '░');
      expect(glyphFor(double.infinity), '█');
      expect(glyphFor(double.negativeInfinity), '░');
    });

    test('applies fill style, track style, and custom track glyph', () {
      final screen = Canvas(3, 1);
      drawMeter(
        screen,
        rect(0, 0, 3, 1),
        0.5,
        fillStyle: _fill,
        trackStyle: _track,
        trackGlyph: '─',
      );
      expect(screen.cellAt(0, 0)!.content, '█');
      expect(screen.cellAt(1, 0)!.content, '▌');
      expect(screen.cellAt(2, 0)!.content, '─');
      expect(screen.cellAt(0, 0)!.style, _fill);
      expect(screen.cellAt(1, 0)!.style, _fill);
      expect(screen.cellAt(2, 0)!.style, _track);

      final blankTrack = Canvas(1, 1);
      drawMeter(blankTrack, rect(0, 0, 1, 1), 0, trackGlyph: '');
      expect(blankTrack.cellAt(0, 0)!.content, ' ');
    });

    test('honors rect offset, only uses the first row, and clips', () {
      final screen = Canvas(4, 2);
      drawMeter(
        screen,
        rect(1, 0, 2, 2),
        1,
        fillStyle: _fill,
        trackStyle: _track,
      );
      expect(screen.cellAt(1, 0)!.content, '█');
      expect(screen.cellAt(2, 0)!.content, '█');
      expect(screen.cellAt(1, 0)!.style, _fill);
      expect(screen.cellAt(0, 0)!.isEmpty, isTrue);
      expect(screen.cellAt(3, 0)!.isEmpty, isTrue);
      expect(screen.cellAt(1, 1)!.isEmpty, isTrue);
      expect(screen.cellAt(2, 1)!.isEmpty, isTrue);
    });

    test('supports 1x1 rects and ignores empty rects', () {
      final small = Canvas(2, 2);
      drawMeter(small, rect(1, 1, 1, 1), 0.5);
      expect(small.cellAt(1, 1)!.content, '▌');
      expect(small.cellAt(0, 0)!.isEmpty, isTrue);
      expect(small.cellAt(1, 0)!.isEmpty, isTrue);
      expect(small.cellAt(0, 1)!.isEmpty, isTrue);

      final untouched = Canvas(2, 1);
      drawMeter(untouched, rect(0, 0, 0, 1), 0.5);
      drawMeter(untouched, rect(0, 0, 2, 0), 0.5);
      expect(untouched.cellAt(0, 0)!.isEmpty, isTrue);
      expect(untouched.cellAt(1, 0)!.isEmpty, isTrue);
    });
  });
}
