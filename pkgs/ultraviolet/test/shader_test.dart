import 'package:test/test.dart';
import 'package:ultraviolet/core.dart';

const _black = UvRgb(0, 0, 0);
const _white = UvRgb(255, 255, 255);
const _red = UvRgb(255, 0, 0);
const _blue = UvRgb(0, 0, 255);

void main() {
  test('RGB555 dithers adjacent vertical samples and preserves alpha', () {
    const color = UvRgb(128, 0, 255, a: 90);
    expect(ditherRgb555(color, 0, 0), const UvRgb(123, 0, 255, a: 90));
    expect(ditherRgb555(color, 0, 1), const UvRgb(132, 0, 255, a: 90));
    expect(ditherRgb555(color, 4, 5), ditherRgb555(color, 0, 1));
  });

  group('drawShader', () {
    test('evaluates two pixels per cell with local coordinates and time', () {
      final screen = Canvas(2, 2);
      final calls = <(int, int, double)>[];
      drawShader(screen, rect(0, 0, 2, 2), (x, y, time) {
        calls.add((x, y, time));
        return UvRgb(x * 10, y * 20, 5);
      }, time: 1.5);

      expect(calls.length, 8);
      expect(
        calls,
        containsAll(<(int, int, double)>[
          (0, 0, 1.5),
          (0, 1, 1.5),
          (1, 0, 1.5),
          (1, 1, 1.5),
          (0, 2, 1.5),
          (0, 3, 1.5),
          (1, 2, 1.5),
          (1, 3, 1.5),
        ]),
      );

      final topLeft = screen.cellAt(0, 0)!;
      expect(topLeft.content, '▀');
      expect(topLeft.style.fg, const UvRgb(0, 0, 5));
      expect(topLeft.style.bg, const UvRgb(0, 20, 5));

      final bottomRight = screen.cellAt(1, 1)!;
      expect(bottomRight.style.fg, const UvRgb(10, 40, 5));
      expect(bottomRight.style.bg, const UvRgb(10, 60, 5));
    });

    test('uses area-relative coordinates and clips to the screen', () {
      final screen = Canvas(3, 2);
      screen.setCell(0, 0, Cell(content: 'X'));
      final calls = <(int, int)>[];
      drawShader(screen, rect(-1, 0, 2, 2), (x, y, time) {
        calls.add((x, y));
        return UvRgb(x * 10, y * 10, 0);
      });

      expect(calls.toSet(), {(1, 0), (1, 1), (1, 2), (1, 3)});
      final top = screen.cellAt(0, 0)!;
      expect(top.content, '▀');
      expect(top.style.fg, const UvRgb(10, 0, 0));
      expect(top.style.bg, const UvRgb(10, 10, 0));
      final bottom = screen.cellAt(0, 1)!;
      expect(bottom.style.fg, const UvRgb(10, 20, 0));
      expect(bottom.style.bg, const UvRgb(10, 30, 0));
      expect(screen.cellAt(1, 0)!.isEmpty, isTrue);
      expect(screen.cellAt(2, 0)!.isEmpty, isTrue);
    });

    test('skips transparent pixels and preserves existing cells', () {
      final screen = Canvas(2, 1);
      screen.setCell(0, 0, Cell(content: 'X'));
      drawShader(screen, rect(0, 0, 2, 1), (x, y, time) {
        if (x == 0) return const UvRgb(0, 0, 0, a: 0);
        return y.isEven ? _black : const UvRgb(0, 0, 0, a: 0);
      });
      expect(screen.cellAt(0, 0)!.content, 'X');
      final topOnly = screen.cellAt(1, 0)!;
      expect(topOnly.content, '▀');
      expect(topOnly.style.fg, _black);
      expect(topOnly.style.bg, isNull);

      final bottomOnly = Canvas(1, 1);
      drawShader(
        bottomOnly,
        rect(0, 0, 1, 1),
        (x, y, time) => y.isEven ? const UvRgb(0, 0, 0, a: 0) : _white,
      );
      expect(bottomOnly.cellAt(0, 0)!.content, '▄');
      expect(bottomOnly.cellAt(0, 0)!.style.fg, _white);
      expect(bottomOnly.cellAt(0, 0)!.style.bg, isNull);
    });

    test('quantizes to the nearest palette color without dithering', () {
      final light = Canvas(1, 1);
      drawShader(
        light,
        rect(0, 0, 1, 1),
        (x, y, time) => const UvRgb(200, 200, 200),
        palette: const [_black, _white],
        dither: false,
      );
      expect(light.cellAt(0, 0)!.style.fg, _white);
      expect(light.cellAt(0, 0)!.style.bg, _white);

      final dark = Canvas(1, 1);
      drawShader(
        dark,
        rect(0, 0, 1, 1),
        (x, y, time) => const UvRgb(100, 100, 100),
        palette: const [_black, _white],
        dither: false,
      );
      expect(dark.cellAt(0, 0)!.style.fg, _black);
    });

    test(
      'ordered dithering produces both palette colors and reuses styles',
      () {
        final screen = Canvas(4, 4);
        drawShader(
          screen,
          rect(0, 0, 4, 4),
          (x, y, time) => const UvRgb(128, 128, 128),
          palette: const [_black, _white],
        );

        final colors = <UvRgb>{};
        final styleIdentities = Set<UvStyle>.identity();
        for (var y = 0; y < 4; y++) {
          for (var x = 0; x < 4; x++) {
            final style = screen.cellAt(x, y)!.style;
            styleIdentities.add(style);
            colors.add(style.fg! as UvRgb);
            colors.add(style.bg! as UvRgb);
          }
        }
        expect(colors, containsAll(<UvRgb>[_black, _white]));
        expect(styleIdentities.length, lessThanOrEqualTo(4));
      },
    );

    test('reuses one cell/style template for a single palette color', () {
      final screen = Canvas(3, 2);
      drawShader(
        screen,
        rect(0, 0, 3, 2),
        (x, y, time) => UvRgb(x * 40, y * 20, 0),
        palette: const [_red],
      );
      final first = screen.cellAt(0, 0)!.style;
      for (var y = 0; y < 2; y++) {
        for (var x = 0; x < 3; x++) {
          final cell = screen.cellAt(x, y)!;
          expect(cell.style.fg, _red);
          expect(cell.style.bg, _red);
          expect(identical(cell.style, first), isTrue);
        }
      }
    });

    test('treats an empty palette as no quantization and ignores transparent entries', () {
      final exact = Canvas(1, 1);
      drawShader(
        exact,
        rect(0, 0, 1, 1),
        (x, y, time) => const UvRgb(1, 2, 3),
        palette: const [],
      );
      expect(exact.cellAt(0, 0)!.style.fg, const UvRgb(1, 2, 3));
      expect(exact.cellAt(0, 0)!.style.bg, const UvRgb(1, 2, 3));

      final filtered = Canvas(1, 1);
      drawShader(
        filtered,
        rect(0, 0, 1, 1),
        (x, y, time) => const UvRgb(200, 200, 200),
        palette: const [UvRgb(0, 0, 0, a: 0), _white],
        dither: false,
      );
      expect(filtered.cellAt(0, 0)!.style.fg, _white);
    });

    test('handles 1x1 and empty rects', () {
      final one = Canvas(1, 1);
      drawShader(one, rect(0, 0, 1, 1), (x, y, time) => y == 0 ? _red : _blue);
      expect(one.cellAt(0, 0)!.content, '▀');
      expect(one.cellAt(0, 0)!.style.fg, _red);
      expect(one.cellAt(0, 0)!.style.bg, _blue);

      final untouched = Canvas(2, 1);
      drawShader(untouched, rect(0, 0, 0, 1), (x, y, time) => _red);
      drawShader(untouched, rect(0, 0, 2, 0), (x, y, time) => _red);
      expect(untouched.cellAt(0, 0)!.isEmpty, isTrue);
      expect(untouched.cellAt(1, 0)!.isEmpty, isTrue);
    });
  });
}
