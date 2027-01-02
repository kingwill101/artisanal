import 'package:ultraviolet/src/uv/uv.dart';
import 'package:test/test.dart';

// Port of the container composition parity cases from artisanal_widgets,
// expressed against drawStyledString directly. The reference below is the
// established two-grid composition (parse into a temporary canvas, then copy
// non-transparent cells), written independently of the implementation under
// test, so a direct-composition divergence fails here.
void main() {
  group('canComposeStyledStringDirectly', () {
    test('accepts append-only content', () {
      for (final content in [
        'plain text',
        'A\tB',
        '\x1b[1;31mred\x1b[0m plain',
        '\x1b[38:2::10:20:30mtext\x1b[0m',
        '界中',
        '😀',
        '\x1b]8;id=x;https://example.test\x1b\\link\x1b]8;;\x1b\\',
        '\x1b]8;;https://example.test\x07link\x1b]8;;\x07',
      ]) {
        expect(
          canComposeStyledStringDirectly(content),
          isTrue,
          reason: content,
        );
      }
    });

    test('rejects content that needs a temporary canvas', () {
      for (final content in [
        'e\u0301',
        '👩‍💻',
        '\u200d',
        'ABCDE\r ',
        '\x9b31mred\x9b0m',
        '\x1b[?25hX',
        '\x1b]0;title\x07X',
        '\x1b_Ga=T,f=32,s=1,v=1;AAAAAA==\x1b\\',
        '\x1b[31',
        '\ud800',
      ]) {
        expect(
          canComposeStyledStringDirectly(content),
          isFalse,
          reason: content,
        );
      }
    });
  });

  group('needsCanvasComposition', () {
    test('is false for CSI-only content', () {
      expect(needsCanvasComposition('plain'), isFalse);
      expect(needsCanvasComposition('\x1b[31mred\x1b[0m'), isFalse);
      expect(needsCanvasComposition('\x1b[?25hX'), isFalse);
      expect(needsCanvasComposition('\x9b31mred\x9b0m'), isFalse);
    });

    test('is true for graphics and unsupported controls', () {
      expect(needsCanvasComposition('\x1b]0;title\x07X'), isTrue);
      expect(
        needsCanvasComposition('\x1b_Ga=T,f=32,s=1,v=1;AAAAAA==\x1b\\'),
        isTrue,
      );
      expect(needsCanvasComposition('text\x1b'), isTrue);
      expect(needsCanvasComposition('\x90qAAAA\x9c'), isTrue);
    });
  });

  const width = 12;
  const height = 2;
  final cases = <String, String>{
    'plain': 'text',
    'blank': '    ',
    'tab': 'A\tB',
    'SGR': '\x1b[1;31mred\x1b[0m plain',
    'open SGR across rows': '\x1b[31mred',
    'foreground-only space': '\x1b[32m \x1b[0m',
    'bold-only space': '\x1b[1m \x1b[0m',
    'reverse space': '\x1b[7m \x1b[0m',
    'concealed text': '\x1b[8msecret\x1b[0m',
    'colon SGR': '\x1b[38:2::10:20:30mtext\x1b[0m',
    'underline space': '\x1b[4;58;2;1;2;3m \x1b[0m',
    'colored background': '\x1b[48;2;40;50;60mwide\x1b[0m',
    'OSC8 ST': '\x1b]8;id=x;https://example.test\x1b\\link\x1b]8;;\x1b\\',
    'OSC8 BEL': '\x1b]8;;https://example.test\x07link\x1b]8;;\x07',
    'CJK': '界中',
    'emoji': '😀',
    'combining fallback': 'e\u0301',
    'ZWJ fallback': '👩‍💻',
    'isolated format fallback': '\u200d',
    'rewrite fallback': 'ABCDE\r ',
    'C1 fallback': '\x9b31mred\x9b0m',
    'private CSI fallback': '\x1b[?25hX',
    'OSC title fallback': '\x1b]0;title\x07X',
    'graphics fallback': '\x1b_Ga=T,f=32,s=1,v=1;AAAAAA==\x1b\\',
    'malformed CSI fallback': '\x1b[31',
    'malformed UTF16 fallback': '\ud800',
    'clipped wide fallback': '${'x' * 11}界',
  };
  for (final entry in cases.entries) {
    for (final foreground in [false, true]) {
      test(
        '${entry.key}, foreground=$foreground matches two-grid composition',
        () {
          // The last row forces exact full-size geometry for eligible content;
          // the first row still exercises padding and transparent source cells.
          final source = '${entry.value}\n${' ' * width}';
          final style = UvStyle(
            bg: const UvRgb(0, 0, 255),
            fg: foreground ? const UvRgb(255, 255, 255) : null,
          );

          final actual = Canvas(width, height);
          addTearDown(actual.dispose);
          final fill = Cell(content: ' ', style: style);
          try {
            actual.fill(fill);
            drawStyledString(actual, source, 0, 0, fallbackBg: style);
          } finally {
            fill.dispose();
          }

          final expected = _referenceCanvas(source, width, height, style);
          addTearDown(expected.dispose);

          for (var y = 0; y < height; y++) {
            for (var x = 0; x < width; x++) {
              final a = actual.cellAt(x, y)!;
              final e = expected.cellAt(x, y)!;
              expect(
                (a.content, a.width, a.style, a.link),
                (e.content, e.width, e.style, e.link),
                reason: 'cell ($x, $y)',
              );
            }
          }
        },
      );
    }
  }

  test('direct composition releases temporary hyperlink ownership', () {
    const link = Link(
      url: 'https://direct-composition.example',
      params: 'id=x',
    );
    final probe = Cell(link: link);
    addTearDown(probe.dispose);
    final id = probe.linkId!;
    final baseline = debugLinkRefCount(id);

    final canvas = Canvas(width, height);
    const style = UvStyle(bg: UvRgb(0, 0, 255));
    final fill = Cell(content: ' ', style: style);
    try {
      canvas.fill(fill);
      drawStyledString(
        canvas,
        '\x1b]8;id=x;${link.url}\x1b\\A${' ' * 11}'
        '\x1b]8;;\x1b\\\n${' ' * width}',
        0,
        0,
        fallbackBg: style,
      );
      expect(canvas.cellAt(0, 0)!.link, link);
    } finally {
      fill.dispose();
      canvas.dispose();
    }

    expect(debugLinkRefCount(id), baseline);
  });

  test('draws at an offset without clearing the destination', () {
    final canvas = Canvas(6, 3);
    addTearDown(canvas.dispose);
    const style = UvStyle(bg: UvRgb(0, 0, 255));
    final fill = Cell(content: ' ', style: style);
    try {
      canvas.fill(fill);
      drawStyledString(canvas, '\x1b[31mhi\x1b[0m', 2, 1, fallbackBg: style);
    } finally {
      fill.dispose();
    }

    expect(canvas.cellAt(2, 1)!.content, 'h');
    expect(canvas.cellAt(3, 1)!.content, 'i');
    // Untouched and transparent cells keep the destination fill.
    expect(canvas.cellAt(0, 0)!.style.bg, const UvRgb(0, 0, 255));
    expect(canvas.cellAt(4, 1)!.style.bg, const UvRgb(0, 0, 255));
    expect(canvas.cellAt(2, 1)!.style.bg, const UvRgb(0, 0, 255));
  });

  test('skipTransparentSpaces false overwrites with plain spaces', () {
    final canvas = Canvas(4, 1);
    addTearDown(canvas.dispose);
    const style = UvStyle(bg: UvRgb(0, 0, 255));
    final fill = Cell(content: ' ', style: style);
    try {
      canvas.fill(fill);
      drawStyledString(canvas, '  ', 1, 0, skipTransparentSpaces: false);
    } finally {
      fill.dispose();
    }

    expect(canvas.cellAt(1, 0)!.isEmpty, isTrue);
    expect(canvas.cellAt(2, 0)!.isEmpty, isTrue);
    expect(canvas.cellAt(0, 0)!.style.bg, const UvRgb(0, 0, 255));
  });
}

/// The established two-grid composition: parse into a temporary canvas sized
/// to the styled bounds, then copy every non-transparent cell, merging the
/// fallback background into cells that have none.
Canvas _referenceCanvas(String content, int width, int height, UvStyle style) {
  final canvas = Canvas(width, height);
  final fill = Cell(content: ' ', style: style);
  try {
    canvas.fill(fill);
    final styled = StyledString(content);
    final bounds = styled.bounds();
    final tempCanvas = Canvas(bounds.width, bounds.height);
    try {
      styled.draw(tempCanvas, tempCanvas.bounds());
      for (var y = 0; y < bounds.height; y++) {
        for (var x = 0; x < bounds.width; x++) {
          if (x >= canvas.width() || y >= canvas.height()) continue;
          final srcCell = tempCanvas.cellAt(x, y);
          if (srcCell == null || srcCell.isZero) continue;
          final normalizedStyle = srcCell.style;
          final isTransparentSpace =
              srcCell.content == ' ' &&
              srcCell.width == 1 &&
              normalizedStyle.fg == null &&
              normalizedStyle.bg == null &&
              normalizedStyle.underlineColor == null &&
              normalizedStyle.underline == UnderlineStyle.none &&
              (normalizedStyle.attrs & Attr.reverse) == 0 &&
              srcCell.link.isZero;
          if (srcCell.isEmpty || isTransparentSpace) continue;

          final mergedStyle = normalizedStyle.bg == null && style.bg != null
              ? normalizedStyle.copyWith(bg: style.bg)
              : normalizedStyle;
          canvas.setCellOwned(
            x,
            y,
            Cell(
              content: srcCell.content,
              width: srcCell.width,
              style: mergedStyle,
              link: srcCell.link,
            ),
          );
        }
      }
      return canvas;
    } finally {
      tempCanvas.dispose();
    }
  } finally {
    fill.dispose();
  }
}
