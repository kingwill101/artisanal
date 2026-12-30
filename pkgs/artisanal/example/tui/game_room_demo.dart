import 'dart:async';

import 'package:artisanal/tui.dart';
import 'package:ultraviolet/ultraviolet.dart';

/// A tiny tilemap room walked with the J1 game helpers.
///
/// Run with:
///
/// ```sh
/// dart run example/tui/game_room_demo.dart
/// ```
///
/// Move with the arrow keys or WASD, press space to stop, and press `q`,
/// `esc`, or `ctrl+c` to quit. The simulation runs on [FixedStep] ticks while
/// the view interpolates between the previous and current tick with [lerp].
/// Walk onto an ember (`*`) to pick it up; the tilemap tile becomes floor.
Future<void> main() async {
  final terminal = Terminal();
  await terminal.start();
  terminal.enterAltScreen();
  terminal.hideCursor();
  terminal.setScrollOptim(false);
  terminal.setSynchronizedOutput(true);

  final room = GameRoom();
  final clock = Stopwatch()..start();
  var lastFrame = clock.elapsed;
  var lastInput = clock.elapsed;

  void render() {
    room.paint(terminal);
    terminal.draw();
  }

  final timer = Timer.periodic(const Duration(milliseconds: 16), (_) {
    final now = clock.elapsed;
    final elapsed = now - lastFrame;
    lastFrame = now;
    // Terminals that do not report key release keep a direction alive through
    // key repeat; stop shortly after repeat events stop arriving.
    if (now - lastInput > const Duration(milliseconds: 350)) {
      room.setInput(0, 0);
    }
    room.advance(elapsed);
    render();
  });

  try {
    render();
    await for (final event in terminal.events) {
      if (event is WindowSizeEvent) {
        terminal.resize(event.width, event.height);
        terminal.clearScreen();
        render();
      } else if (event is KeyEvent) {
        if (event.matchString('q', 'esc', 'ctrl+c')) break;
        var moved = true;
        if (event.matchString('up', 'w')) {
          room.setInput(0, -1);
        } else if (event.matchString('down', 's')) {
          room.setInput(0, 1);
        } else if (event.matchString('left', 'a')) {
          room.setInput(-1, 0);
        } else if (event.matchString('right', 'd')) {
          room.setInput(1, 0);
        } else if (event.matchString(' ')) {
          room.setInput(0, 0);
        } else {
          moved = false;
        }
        if (moved) lastInput = clock.elapsed;
      }
    }
  } finally {
    timer.cancel();
    terminal.showCursor();
    terminal.exitAltScreen();
    await terminal.stop();
  }
}

const _background = UvRgb(8, 10, 18);
const _backgroundStyle = UvStyle(bg: _background);
const _wallStyle = UvStyle(fg: UvRgb(92, 96, 112), bg: _background);
const _floorStyle = UvStyle(bg: _background);
const _emberStyle = UvStyle(
  fg: UvRgb(245, 166, 35),
  bg: _background,
  attrs: Attr.bold,
);
const _playerStyle = UvStyle(
  fg: UvRgb(237, 237, 237),
  bg: _background,
  attrs: Attr.bold,
);
const _hudStyle = UvStyle(fg: UvRgb(150, 165, 186), bg: _background);

const _roomRows = <String>[
  '########################',
  '#......................#',
  '#..*.......#...........#',
  '#..........#.....*.....#',
  '#.....##...#..####.....#',
  '#.....##...........#...#',
  '#...........@..*...#...#',
  '#..*...............#...#',
  '#......................#',
  '########################',
];

final _playerSprite = Sprite(
  const ['@'],
  palette: const {'@': Paint(style: _playerStyle)},
);

/// The headless-constructible room model and renderer used by the demo.
///
/// All state lives here so tests can drive [advance] and inspect [paint]
/// without a terminal, while `main` only adds a timer and key loop.
final class GameRoom {
  GameRoom() : map = _buildMap(), camera = Camera() {
    final spawns = map.find('@');
    final spawn = spawns.isEmpty ? const Position(1, 1) : spawns.first;
    player = Body(
      x: spawn.x.toDouble(),
      y: spawn.y.toDouble(),
      width: 1,
      height: 1,
    );
    previousX = player.x;
    previousY = player.y;
    embersLeft = map.find('*').length;
    fixed = FixedStep(_tick);
  }

  static const double _speed = 6; // cells per second

  final Tilemap map;
  final Camera camera;
  late final Body player;
  late final FixedStep fixed;

  /// Player position at the previous fixed tick, for render interpolation.
  double previousX = 0;
  double previousY = 0;

  /// Held direction in cells per second, set by [setInput].
  double inputX = 0;
  double inputY = 0;

  /// Embers still on the map.
  int embersLeft = 0;

  /// Sets the held movement direction (each component in `-1..1`).
  void setInput(double x, double y) {
    inputX = x;
    inputY = y;
  }

  /// Advances the simulation by [elapsed] and returns `(steps, alpha)`.
  ({int steps, double alpha}) advance(Duration elapsed) =>
      fixed.advance(elapsed);

  void _tick(double seconds) {
    previousX = player.x;
    previousY = player.y;
    moveBody(map, player, inputX * _speed * seconds, inputY * _speed * seconds);
    if (touches(map, player, '*')) {
      final x = (player.x + player.width / 2).floor();
      final y = (player.y + player.height / 2).floor();
      if (map.tileAt(x, y) == '*') {
        map.setTile(x, y, '.');
        embersLeft--;
      }
    }
  }

  /// Paints the current frame into [screen], reserving the last two rows for a
  /// HUD when the screen is tall enough.
  void paint(Screen screen) {
    final bounds = screen.bounds();
    if (bounds.isEmpty) return;
    final hudRows = bounds.height >= 3 ? 2 : 0;
    final play = rect(
      bounds.minX,
      bounds.minY,
      bounds.width,
      bounds.height - hudRows,
    );

    final alpha = fixed.alpha;
    final px = lerp(previousX, player.x, alpha);
    final py = lerp(previousY, player.y, alpha);
    camera.follow(
      px + player.width / 2,
      py + player.height / 2,
      play.width,
      play.height,
      map,
    );

    final background = Cell(content: ' ', style: _backgroundStyle);
    _fill(screen, play, background);
    drawTilemap(screen, map, play, cameraX: camera.x, cameraY: camera.y);
    drawSprite(
      screen,
      _playerSprite,
      play.minX + px - camera.x,
      play.minY + py - camera.y,
      clip: play,
    );

    if (hudRows > 0) {
      final hud = rect(bounds.minX, play.maxY, bounds.width, hudRows);
      _fill(screen, hud, background);
      _writeLine(
        screen,
        hud.minX,
        hud.minY,
        'Embers left: $embersLeft   camera: (${camera.x}, ${camera.y})',
        _hudStyle,
      );
      if (hudRows > 1) {
        _writeLine(
          screen,
          hud.minX,
          hud.minY + 1,
          'Arrows/WASD move   space stop   q/esc quit',
          _hudStyle,
        );
      }
    }
  }
}

Tilemap _buildMap() => Tilemap(
  _roomRows,
  tiles: const {
    '#': Tile(char: '█', style: _wallStyle, solid: true),
    '.': Tile(char: ' ', style: _floorStyle),
    '@': Tile(char: ' ', style: _floorStyle),
    '*': Tile(style: _emberStyle),
  },
);

void _fill(Screen screen, Rectangle area, Cell cell) {
  for (var y = area.minY; y < area.maxY; y++) {
    for (var x = area.minX; x < area.maxX; x++) {
      screen.setCell(x, y, cell);
    }
  }
}

void _writeLine(Screen screen, int x, int y, String text, UvStyle style) {
  final bounds = screen.bounds();
  var column = x;
  for (final rune in text.runes) {
    if (column >= bounds.maxX) break;
    screen.setCell(
      column,
      y,
      Cell(content: String.fromCharCode(rune), style: style),
    );
    column++;
  }
}
