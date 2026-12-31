import 'package:test/test.dart';
import 'package:ultraviolet/core.dart';

const _red = UvRgb(255, 0, 0);
const _green = UvRgb(0, 255, 0);
const _blue = UvRgb(0, 0, 255);

void main() {
  group('PixelCanvas blocks mode', () {
    test('maps two vertical pixels per cell to half blocks', () {
      final canvas = PixelCanvas(2, 4);
      canvas.setPixel(0, 0, _red);
      canvas.setPixel(0, 1, _blue);
      canvas.setPixel(1, 3, _green);

      expect(canvas.cellWidth, 2);
      expect(canvas.cellHeight, 2);
      expect(canvas.getPixel(0, 0), _red);
      expect(canvas.getPixel(0, 1), _blue);
      expect(canvas.getPixel(0, 2), isNull);
      expect(canvas.bounds(), rect(0, 0, 2, 2));

      final screen = Canvas(2, 2);
      canvas.draw(screen, rect(0, 0, 2, 2));

      final upper = screen.cellAt(0, 0)!;
      expect(upper.content, '▀');
      expect(upper.style.fg, _red);
      expect(upper.style.bg, _blue);

      final lowerOnly = screen.cellAt(1, 1)!;
      expect(lowerOnly.content, '▄');
      expect(lowerOnly.style.fg, _green);
      expect(lowerOnly.style.bg, isNull);
    });

    test('renders top-only cells with a transparent background', () {
      final canvas = PixelCanvas(1, 2);
      canvas.setPixel(0, 0, _red);
      final screen = Canvas(1, 1);
      canvas.draw(screen, rect(0, 0, 1, 1));
      final cell = screen.cellAt(0, 0)!;
      expect(cell.content, '▀');
      expect(cell.style.fg, _red);
      expect(cell.style.bg, isNull);
    });

    test('skips transparent cells and preserves destination content', () {
      final canvas = PixelCanvas(2, 2);
      canvas.setPixel(1, 1, _blue);
      final screen = Canvas(2, 1);
      screen.setCell(0, 0, Cell(content: 'X'));
      canvas.draw(screen, rect(0, 0, 2, 1));
      expect(screen.cellAt(0, 0)!.content, 'X');
      expect(screen.cellAt(1, 0)!.content, '▄');
      expect(screen.cellAt(1, 0)!.style.fg, _blue);
    });

    test('handles odd pixel heights and 1x1 canvases', () {
      final canvas = PixelCanvas(1, 1);
      canvas.setPixel(0, 0, _red);
      expect(canvas.cellWidth, 1);
      expect(canvas.cellHeight, 1);
      final screen = Canvas(1, 1);
      canvas.draw(screen, rect(0, 0, 1, 1));
      expect(screen.cellAt(0, 0)!.content, '▀');
      expect(screen.cellAt(0, 0)!.style.bg, isNull);

      final odd = PixelCanvas(1, 3);
      expect(odd.cellHeight, 2);
      odd.setPixel(0, 2, _green);
      final oddScreen = Canvas(1, 2);
      odd.draw(oddScreen, rect(0, 0, 1, 2));
      expect(oddScreen.cellAt(0, 1)!.content, '▀');
      expect(oddScreen.cellAt(0, 1)!.style.fg, _green);
    });

    test('resize preserves overlapping pixels and clear/fill reset', () {
      final canvas = PixelCanvas(2, 2);
      canvas.setPixel(0, 0, _red);
      canvas.setPixel(1, 1, _blue);

      canvas.resize(3, 3);
      expect(canvas.width, 3);
      expect(canvas.height, 3);
      expect(canvas.getPixel(0, 0), _red);
      expect(canvas.getPixel(1, 1), _blue);
      expect(canvas.getPixel(2, 2), isNull);

      canvas.resize(1, 1);
      expect(canvas.getPixel(0, 0), _red);
      expect(canvas.getPixel(1, 1), isNull);

      canvas.fill(_green);
      expect(canvas.hasPixel(0, 0), isTrue);
      expect(canvas.getPixel(0, 0), _green);

      canvas.clear();
      expect(canvas.hasPixel(0, 0), isFalse);
      expect(canvas.getPixel(0, 0), isNull);
    });

    test('rejects negative dimensions and ignores out-of-bounds access', () {
      expect(() => PixelCanvas(-1, 2), throwsArgumentError);
      expect(() => PixelCanvas(2, -1), throwsArgumentError);
      final canvas = PixelCanvas(2, 2);
      canvas.setPixel(-1, 0, _red);
      canvas.setPixel(2, 0, _red);
      canvas.setPixel(0, 2, _red);
      expect(canvas.getPixel(-1, 0), isNull);
      expect(canvas.getPixel(2, 0), isNull);
      expect(canvas.hasPixel(0, 2), isFalse);
      expect(() => canvas.resize(-1, 1), throwsArgumentError);
    });

    test('resolves palette colors like UvPaintPolicy', () {
      final canvas = PixelCanvas(1, 2);
      canvas.setPixel(0, 0, const UvColor.basic16(1));
      expect(canvas.getPixel(0, 0), const UvRgb(128, 0, 0));
      canvas.setPixel(0, 1, const UvColor.rgb(10, 20, 30));
      expect(canvas.getPixel(0, 1), const UvRgb(10, 20, 30));
    });

    test('treats zero-alpha colors as transparent', () {
      final canvas = PixelCanvas(1, 2);
      canvas.setPixel(0, 0, const UvRgb(10, 20, 30, a: 0));
      expect(canvas.getPixel(0, 0), isNull);
      canvas.setPixel(0, 0, const UvRgb(10, 20, 30, a: 128));
      expect(canvas.getPixel(0, 0), const UvRgb(10, 20, 30, a: 128));
    });

    test('draws lines, rectangles, and circles with clipping', () {
      final canvas = PixelCanvas(5, 5);
      canvas.drawLine(0, 0, 4, 4, _red);
      for (var i = 0; i < 5; i++) {
        expect(canvas.getPixel(i, i), _red, reason: 'diagonal $i');
      }
      expect(canvas.getPixel(0, 1), isNull);

      canvas.clear();
      canvas.drawRect(1, 1, 3, 3, _blue);
      expect(canvas.getPixel(1, 1), _blue);
      expect(canvas.getPixel(3, 3), _blue);
      expect(canvas.getPixel(1, 3), _blue);
      expect(canvas.getPixel(3, 1), _blue);
      expect(canvas.getPixel(2, 2), isNull);

      canvas.drawRect(1, 1, 3, 3, _green, filled: true);
      for (var y = 1; y <= 3; y++) {
        for (var x = 1; x <= 3; x++) {
          expect(canvas.getPixel(x, y), _green);
        }
      }
      expect(canvas.getPixel(0, 0), isNull);

      canvas.clear();
      canvas.drawCircle(2, 2, 2, _red);
      expect(canvas.getPixel(2, 0), _red);
      expect(canvas.getPixel(0, 2), _red);
      expect(canvas.getPixel(4, 2), _red);
      expect(canvas.getPixel(2, 4), _red);
      expect(canvas.getPixel(1, 1), _red);
      expect(canvas.getPixel(2, 2), isNull);
      expect(canvas.getPixel(0, 0), isNull);

      canvas.drawCircle(2, 2, 2, _green, filled: true);
      expect(canvas.getPixel(2, 2), _green);
      expect(canvas.getPixel(1, 2), _green);
      expect(canvas.getPixel(0, 0), isNull);

      canvas.drawLine(-3, 0, 1, 0, _blue);
      expect(canvas.getPixel(0, 0), _blue);
      expect(canvas.getPixel(1, 0), _blue);
      expect(canvas.getPixel(2, 0), _green);

      canvas.drawLine(0, 0, 1, 0, null);
      expect(canvas.getPixel(0, 0), isNull);
      expect(canvas.getPixel(1, 0), isNull);

      canvas.drawRect(0, 0, 0, 2, _red);
      canvas.drawCircle(0, 0, -1, _red);
      expect(canvas.getPixel(0, 0), isNull);
    });

    test('draws steep lines without hanging (browser regression)', () {
      // Regression: dart2js compiled the Bresenham error shift into an
      // unsigned shift, so steep lines (dy > dx) never advanced y and
      // froze the browser tab (fluid demo trails). Every row of a steep
      // line must be painted exactly once, in both directions.
      final canvas = PixelCanvas(3, 7);
      canvas.drawLine(0, 0, 1, 6, _red);
      expect(canvas.getPixel(0, 0), _red);
      expect(canvas.getPixel(1, 6), _red);
      for (var y = 0; y < 7; y++) {
        final painted = [
          for (var x = 0; x < 3; x++)
            if (canvas.getPixel(x, y) == _red) x,
        ];
        expect(painted.length, 1, reason: 'row $y painted once');
        expect(painted.single, inInclusiveRange(0, 1));
      }

      canvas.clear();
      canvas.drawLine(1, 6, 0, 0, _red);
      expect(canvas.getPixel(0, 0), _red);
      expect(canvas.getPixel(1, 6), _red);
      for (var y = 0; y < 7; y++) {
        final painted = [
          for (var x = 0; x < 3; x++)
            if (canvas.getPixel(x, y) == _red) x,
        ];
        expect(painted.length, 1, reason: 'reversed row $y painted once');
      }
    });

    test('clips draw to area and screen bounds', () {
      final canvas = PixelCanvas(2, 2);
      canvas.setPixel(0, 0, _red);
      canvas.setPixel(1, 0, _blue);
      canvas.setPixel(0, 1, _green);
      canvas.setPixel(1, 1, _blue);

      final screen = Canvas(3, 2);
      canvas.draw(screen, rect(1, 0, 2, 1));
      expect(screen.cellAt(1, 0)!.style.fg, _red);
      expect(screen.cellAt(1, 0)!.style.bg, _green);
      expect(screen.cellAt(2, 0)!.style.fg, _blue);
      expect(screen.cellAt(0, 0)!.isEmpty, isTrue);

      final clipped = Canvas(2, 2);
      canvas.draw(clipped, rect(1, 1, 2, 2));
      expect(clipped.cellAt(1, 1)!.style.fg, _red);
      expect(clipped.cellAt(1, 1)!.style.bg, _green);
      expect(clipped.cellAt(0, 0)!.isEmpty, isTrue);

      final offscreen = Canvas(2, 2);
      canvas.draw(offscreen, rect(-1, 0, 2, 1));
      expect(offscreen.cellAt(0, 0)!.style.fg, _blue);
      expect(offscreen.cellAt(0, 0)!.style.bg, _blue);
    });

    test('composes with the cell Canvas as a Drawable', () {
      final pixels = PixelCanvas(2, 2);
      pixels.setPixel(0, 0, _red);
      pixels.setPixel(1, 1, _blue);
      final canvas = Canvas(2, 1);
      canvas.compose(pixels);
      expect(canvas.cellAt(0, 0)!.content, '▀');
      expect(canvas.cellAt(0, 0)!.style.fg, _red);
      expect(canvas.cellAt(1, 0)!.content, '▄');
      expect(canvas.cellAt(1, 0)!.style.fg, _blue);
    });

    test('paints a background across empty and partial cells', () {
      const background = UvRgb(10, 20, 30);
      final canvas = PixelCanvas(2, 2, background: background);
      canvas.setPixel(0, 0, _red);
      final screen = Canvas(2, 1);
      canvas.draw(screen, rect(0, 0, 2, 1));

      final partial = screen.cellAt(0, 0)!;
      expect(partial.content, '▀');
      expect(partial.style.fg, _red);
      expect(partial.style.bg, background);

      final empty = screen.cellAt(1, 0)!;
      expect(empty.content, '▀');
      expect(empty.style.fg, background);
      expect(empty.style.bg, background);
    });

    test('blits into Buffer', () {
      final canvas = PixelCanvas(2, 2);
      canvas.setPixel(0, 0, _red);
      canvas.setPixel(1, 1, _blue);
      final buffer = Buffer.create(2, 1);
      canvas.blitToBuffer(buffer, rect(0, 0, 2, 1));
      expect(buffer.cellAt(0, 0)!.content, '▀');
      expect(buffer.cellAt(0, 0)!.style.fg, _red);
      expect(buffer.cellAt(1, 0)!.content, '▄');
      expect(buffer.cellAt(1, 0)!.style.fg, _blue);
      buffer.dispose();
    });
  });

  group('PixelCanvas braille mode', () {
    test('maps each dot to its braille bit', () {
      const dots = <(int, int, int)>[
        (0, 0, 0x01),
        (1, 0, 0x08),
        (0, 1, 0x02),
        (1, 1, 0x10),
        (0, 2, 0x04),
        (1, 2, 0x20),
        (0, 3, 0x40),
        (1, 3, 0x80),
      ];
      for (final (x, y, mask) in dots) {
        final canvas = PixelCanvas(2, 4, mode: PixelCanvasMode.braille);
        canvas.setPixel(x, y, _red);
        final screen = Canvas(1, 1);
        canvas.draw(screen, rect(0, 0, 1, 1));
        final cell = screen.cellAt(0, 0)!;
        expect(
          cell.content,
          String.fromCharCode(0x2800 | mask),
          reason: 'dot at ($x, $y)',
        );
        expect(cell.style.fg, _red);
        expect(cell.style.bg, isNull);
      }
    });

    test('renders a full 2x4 cell as U+28FF', () {
      final canvas = PixelCanvas(2, 4, mode: PixelCanvasMode.braille);
      canvas.fill(_green);
      final screen = Canvas(1, 1);
      canvas.draw(screen, rect(0, 0, 1, 1));
      expect(screen.cellAt(0, 0)!.content, String.fromCharCode(0x28FF));
      expect(screen.cellAt(0, 0)!.style.fg, _green);
    });

    test('uses the last painted color for a mixed-color braille cell', () {
      final canvas = PixelCanvas(2, 4, mode: PixelCanvasMode.braille);
      canvas.setPixel(0, 0, _red);
      canvas.setPixel(1, 1, _blue);
      final screen = Canvas(1, 1);
      canvas.draw(screen, rect(0, 0, 1, 1));
      var cell = screen.cellAt(0, 0)!;
      expect(cell.content, String.fromCharCode(0x2800 | 0x01 | 0x10));
      expect(cell.style.fg, _blue);

      canvas.setPixel(1, 1, null);
      final screen2 = Canvas(1, 1);
      canvas.draw(screen2, rect(0, 0, 1, 1));
      cell = screen2.cellAt(0, 0)!;
      expect(cell.content, String.fromCharCode(0x2800 | 0x01));
      expect(cell.style.fg, _red);
    });

    test('cell dimensions round up and clipping works', () {
      final canvas = PixelCanvas(3, 5, mode: PixelCanvasMode.braille);
      expect(canvas.cellWidth, 2);
      expect(canvas.cellHeight, 2);
      expect(canvas.bounds(), rect(0, 0, 2, 2));
      canvas.setPixel(2, 4, _red);
      final screen = Canvas(3, 3);
      canvas.draw(screen, rect(0, 0, 2, 2));
      expect(screen.cellAt(1, 1)!.content, String.fromCharCode(0x2800 | 0x01));
      expect(screen.cellAt(0, 0)!.isEmpty, isTrue);
      expect(screen.cellAt(2, 2)!.isEmpty, isTrue);
    });

    test('resize preserves and rebuilds braille cell colors', () {
      final canvas = PixelCanvas(2, 4, mode: PixelCanvasMode.braille);
      canvas.setPixel(0, 3, _red);
      canvas.resize(2, 8);
      expect(canvas.cellHeight, 2);
      final screen = Canvas(1, 2);
      canvas.draw(screen, rect(0, 0, 1, 2));
      expect(screen.cellAt(0, 0)!.content, String.fromCharCode(0x2800 | 0x40));
      expect(screen.cellAt(0, 0)!.style.fg, _red);

      canvas.resize(2, 5);
      final clipped = Canvas(1, 2);
      canvas.draw(clipped, rect(0, 0, 1, 2));
      expect(clipped.cellAt(0, 0)!.content, String.fromCharCode(0x2800 | 0x40));
      expect(clipped.cellAt(0, 1)!.isEmpty, isTrue);

      canvas.resize(2, 3);
      final discarded = Canvas(1, 2);
      canvas.draw(discarded, rect(0, 0, 1, 2));
      expect(discarded.cellAt(0, 0)!.isEmpty, isTrue);
    });

    test('paints a background behind braille cells', () {
      const background = UvRgb(10, 20, 30);
      final canvas = PixelCanvas(
        4,
        4,
        mode: PixelCanvasMode.braille,
        background: background,
      );
      canvas.setPixel(1, 0, _blue);
      final screen = Canvas(2, 1);
      canvas.draw(screen, rect(0, 0, 2, 1));

      final dotted = screen.cellAt(0, 0)!;
      expect(dotted.content, String.fromCharCode(0x2800 | 0x08));
      expect(dotted.style.fg, _blue);
      expect(dotted.style.bg, background);

      final empty = screen.cellAt(1, 0)!;
      expect(empty.content, ' ');
      expect(empty.style.fg, isNull);
      expect(empty.style.bg, background);
    });

    test('draws helpers in braille pixels', () {
      final canvas = PixelCanvas(4, 4, mode: PixelCanvasMode.braille);
      canvas.drawRect(0, 0, 4, 4, _red, filled: true);
      final screen = Canvas(2, 1);
      canvas.draw(screen, rect(0, 0, 2, 1));
      expect(screen.cellAt(0, 0)!.content, String.fromCharCode(0x28FF));
      expect(screen.cellAt(1, 0)!.content, String.fromCharCode(0x28FF));
    });
  });
}
