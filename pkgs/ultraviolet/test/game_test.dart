import 'package:test/test.dart';
import 'package:ultraviolet/core.dart';

const _red = UvRgb(255, 0, 0);
const _blue = UvRgb(0, 0, 255);
const _redStyle = UvStyle(fg: _red);
const _blueStyle = UvStyle(fg: _blue);
const _greenStyle = UvStyle(fg: UvRgb(0, 255, 0));
const _wallStyle = UvStyle(fg: UvRgb(120, 120, 120));
const _floorStyle = UvStyle(bg: UvRgb(10, 10, 16));
const _emberStyle = UvStyle(fg: UvRgb(245, 166, 35));

void main() {
  group('Sprite / drawSprite', () {
    test('draws palette glyphs and leaves spaces transparent', () {
      final sprite = Sprite(
        [' ^ ', '<r>'],
        palette: const {
          '^': Paint(style: _greenStyle),
          'r': Paint(char: '█', style: _redStyle),
          '<': Paint(style: _blueStyle),
          '>': Paint(style: _blueStyle),
        },
      );
      expect(sprite.columns, 3);
      expect(sprite.rows, 2);

      final screen = Canvas(6, 3);
      screen.fill(Cell(content: 'X'));
      drawSprite(screen, sprite, 1, 0);

      // Row 0 is ' ^ ': leading/trailing spaces keep the destination cells.
      expect(screen.cellAt(0, 0)!.content, 'X');
      expect(screen.cellAt(1, 0)!.content, 'X');
      expect(screen.cellAt(2, 0)!.content, '^');
      expect(screen.cellAt(2, 0)!.style.fg, const UvRgb(0, 255, 0));
      expect(screen.cellAt(3, 0)!.content, 'X');

      // Row 1 is '<r>': palette replaces r with a block glyph.
      expect(screen.cellAt(1, 1)!.content, '<');
      expect(screen.cellAt(2, 1)!.content, '█');
      expect(screen.cellAt(2, 1)!.style.fg, _red);
      expect(screen.cellAt(3, 1)!.content, '>');
      expect(screen.cellAt(4, 1)!.content, 'X');
      expect(screen.cellAt(0, 2)!.content, 'X');
    });

    test('renders unnamed glyphs with the default style', () {
      final sprite = Sprite(['ab']);
      final screen = Canvas(2, 1);
      drawSprite(screen, sprite, 0, 0);
      expect(screen.cellAt(0, 0)!.content, 'a');
      expect(screen.cellAt(1, 0)!.content, 'b');
      expect(screen.cellAt(0, 0)!.style, const UvStyle());
    });

    test('clips to the clip rect and screen, and rounds positions', () {
      final sprite = Sprite(['abc', 'def']);
      final screen = Canvas(5, 3);
      screen.fill(Cell(content: 'X'));

      // (1.5, 0.4) rounds to cell (2, 0); the sprite is 3 wide, 2 tall.
      drawSprite(screen, sprite, 1.5, 0.4, clip: rect(3, 0, 1, 2));
      expect(screen.cellAt(2, 0)!.content, 'X');
      expect(screen.cellAt(3, 0)!.content, 'b');
      expect(screen.cellAt(3, 1)!.content, 'e');
      expect(screen.cellAt(4, 0)!.content, 'X');
      expect(screen.cellAt(3, 2)!.content, 'X');

      // A clip outside the screen clips to nothing; a negative position draws
      // only the overlapping part.
      final other = Canvas(4, 2);
      other.fill(Cell(content: 'X'));
      drawSprite(other, sprite, 0, 0, clip: rect(10, 10, 2, 2));
      expect(other.cellAt(0, 0)!.content, 'X');
      drawSprite(other, Sprite(['abcd']), -2, 0);
      expect(other.cellAt(0, 0)!.content, 'c');
      expect(other.cellAt(1, 0)!.content, 'd');
      expect(other.cellAt(2, 0)!.content, 'X');

      final roundedDown = Canvas(4, 1);
      drawSprite(roundedDown, Sprite(['z']), 1.4, 0);
      expect(roundedDown.cellAt(1, 0)!.content, 'z');
      expect(roundedDown.cellAt(2, 0)!.isEmpty, isTrue);
    });

    test('leaves out glyphs that are not one cell wide', () {
      final sprite = Sprite(
        ['😀@', '界a'],
        palette: const {
          '@': Paint(char: '*', style: _redStyle),
          'a': Paint(style: _blueStyle),
        },
      );
      expect(sprite.columns, 2);

      final screen = Canvas(2, 2);
      screen.fill(Cell(content: 'X'));
      drawSprite(screen, sprite, 0, 0);

      // The wide glyph at column 0 is skipped, preserving the destination.
      expect(screen.cellAt(0, 0)!.content, 'X');
      expect(screen.cellAt(0, 1)!.content, 'X');
      // The following character still occupies its own grid column.
      expect(screen.cellAt(1, 0)!.content, '*');
      expect(screen.cellAt(1, 0)!.style.fg, _red);
      expect(screen.cellAt(1, 1)!.content, 'a');
      expect(screen.cellAt(1, 1)!.style.fg, _blue);

      // A palette replacement that is itself wide is skipped too; a wide key
      // mapped to a narrow glyph draws the narrow glyph.
      final widePaint = Canvas(1, 1);
      widePaint.fill(Cell(content: 'X'));
      drawSprite(
        widePaint,
        Sprite(['k'], palette: const {'k': Paint(char: '界')}),
        0,
        0,
      );
      expect(widePaint.cellAt(0, 0)!.content, 'X');

      final narrowPaint = Canvas(1, 1);
      drawSprite(
        narrowPaint,
        Sprite(
          ['😀'],
          palette: const {'😀': Paint(char: 'x', style: _redStyle)},
        ),
        0,
        0,
      );
      expect(narrowPaint.cellAt(0, 0)!.content, 'x');
      expect(narrowPaint.cellAt(0, 0)!.style.fg, _red);
    });
  });

  group('Tilemap / drawTilemap', () {
    Tilemap room() => Tilemap(
      ['#####', '#.*.#', '#.~.#', '#####'],
      tiles: const {
        '#': Tile(char: '█', style: _wallStyle, solid: true),
        '.': Tile(char: ' ', style: _floorStyle),
        '*': Tile(char: 'o', style: _emberStyle),
      },
    );

    test('queries tiles, solids, outside-map, set and find', () {
      final map = room();
      expect(map.columns, 5);
      expect(map.rows, 4);
      expect(map.tileAt(0, 0), '#');
      expect(map.tileAt(2, 1), '*');
      expect(map.tileAt(2, 2), '~');
      expect(map.tileAt(-1, 0), '');
      expect(map.tileAt(5, 0), '');
      expect(map.tileAt(0, 4), '');

      expect(map.isSolid(0, 0), isTrue);
      expect(map.isSolid(1, 1), isFalse);
      expect(map.isSolid(2, 2), isFalse, reason: 'unnamed tile is not solid');
      expect(map.isSolid(-1, 2), isTrue, reason: 'outside is solid');
      expect(map.isSolid(5, 2), isTrue);
      expect(map.isSolid(2, -1), isTrue);

      expect(map.find('*'), const [Position(2, 1)]);
      expect(map.find('~'), const [Position(2, 2)]);
      expect(map.find('!'), isEmpty);

      map.setTile(2, 1, '.');
      expect(map.tileAt(2, 1), '.');
      expect(map.find('*'), isEmpty);
      map.setTile(99, 99, '#');
      expect(map.tileAt(99, 99), '');

      // Setting an unnamed key registers it as a drawable, non-solid tile.
      map.setTile(1, 1, 'X');
      expect(map.tileAt(1, 1), 'X');
      expect(map.isSolid(1, 1), isFalse);
    });

    test('draws visible tiles from a camera offset and clips', () {
      final map = Tilemap(const ['abcdef', 'ghijkl', 'mnopqr']);
      final screen = Canvas(8, 5);
      screen.fill(Cell(content: 'X'));

      drawTilemap(screen, map, rect(1, 1, 3, 2), cameraX: 2, cameraY: 1);

      // Visible map region is columns 2..4 and rows 1..2.
      expect(screen.cellAt(1, 1)!.content, 'i');
      expect(screen.cellAt(2, 1)!.content, 'j');
      expect(screen.cellAt(3, 1)!.content, 'k');
      expect(screen.cellAt(1, 2)!.content, 'o');
      expect(screen.cellAt(2, 2)!.content, 'p');
      expect(screen.cellAt(3, 2)!.content, 'q');
      // Outside the area stays untouched.
      expect(screen.cellAt(0, 1)!.content, 'X');
      expect(screen.cellAt(1, 0)!.content, 'X');
      expect(screen.cellAt(4, 1)!.content, 'X');
      expect(screen.cellAt(1, 3)!.content, 'X');
    });

    test('clips partially off-map and off-screen camera views', () {
      final map = Tilemap(const ['abc', 'def']);
      final screen = Canvas(4, 2);
      screen.fill(Cell(content: 'X'));

      // Camera at -1 maps cell (0,0) to screen column 1; column 0 is untouched.
      drawTilemap(screen, map, rect(0, 0, 3, 1), cameraX: -1);
      expect(screen.cellAt(0, 0)!.content, 'X');
      expect(screen.cellAt(1, 0)!.content, 'a');
      expect(screen.cellAt(2, 0)!.content, 'b');

      // Camera past the map draws nothing.
      final blank = Canvas(3, 1);
      blank.fill(Cell(content: 'X'));
      drawTilemap(blank, map, rect(0, 0, 3, 1), cameraX: 99);
      expect(blank.cellAt(0, 0)!.content, 'X');
      expect(blank.cellAt(2, 0)!.content, 'X');

      // Screen bounds clip an area that starts off-screen.
      final clipped = Canvas(2, 1);
      drawTilemap(clipped, map, rect(-1, 0, 3, 1), cameraX: 0);
      expect(clipped.cellAt(0, 0)!.content, 'b');
      expect(clipped.cellAt(1, 0)!.content, 'c');
    });

    test('applies tile styles, opaque space floors, and skips wide glyphs', () {
      final map = room();
      final screen = Canvas(5, 4);
      screen.fill(Cell(content: 'X'));
      drawTilemap(screen, map, rect(0, 0, 5, 4));

      expect(screen.cellAt(0, 0)!.content, '█');
      expect(screen.cellAt(0, 0)!.style.fg, const UvRgb(120, 120, 120));
      // Floor space tiles overwrite existing cells with their style.
      expect(screen.cellAt(1, 1)!.content, ' ');
      expect(screen.cellAt(1, 1)!.style.bg, const UvRgb(10, 10, 16));
      expect(screen.cellAt(2, 1)!.content, 'o');
      expect(screen.cellAt(2, 1)!.style.fg, const UvRgb(245, 166, 35));
      // Unnamed '~' draws as itself with the default style.
      expect(screen.cellAt(2, 2)!.content, '~');
      expect(screen.cellAt(2, 2)!.style, const UvStyle());

      final wide = Tilemap(const ['A😀B']);
      final wideScreen = Canvas(3, 1);
      wideScreen.fill(Cell(content: 'X'));
      drawTilemap(wideScreen, wide, rect(0, 0, 3, 1));
      expect(wideScreen.cellAt(0, 0)!.content, 'A');
      expect(wideScreen.cellAt(1, 0)!.content, 'X');
      expect(wideScreen.cellAt(2, 0)!.content, 'B');
    });

    test('handles empty maps and empty areas without throwing', () {
      final empty = Tilemap(const []);
      expect(empty.columns, 0);
      expect(empty.rows, 0);
      expect(empty.isSolid(0, 0), isTrue);
      expect(empty.tileAt(0, 0), '');
      final screen = Canvas(2, 2);
      drawTilemap(screen, empty, rect(0, 0, 2, 2));
      final map = Tilemap(const ['a']);
      drawTilemap(screen, map, rect(0, 0, 0, 0));
      expect(screen.cellAt(0, 0)!.isEmpty, isTrue);
    });
  });
}
