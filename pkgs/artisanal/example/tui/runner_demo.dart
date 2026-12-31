import 'dart:async';
import 'dart:math' as math;

import 'package:artisanal/tui.dart';
import 'package:ultraviolet/ultraviolet.dart';

/// An endless runner built on the J1 game helpers.
///
/// Run with:
///
/// ```sh
/// dart run example/tui/runner_demo.dart
/// ```
///
/// The player auto-runs while the world scrolls past. Press space or up to
/// jump over ground obstacles, hold down or `s` to duck under air obstacles,
/// press `r` to restart after a collision, and `q`, `esc`, or `ctrl+c` to
/// quit. Distance raises the scroll speed up to [RunnerGame.maxSpeed] and
/// obstacles spawn deterministically from a seed.
///
/// The simulation runs on [FixedStep] ticks while the view interpolates
/// between the previous and current tick with [lerp], following the same
/// headless model + manual [Terminal] loop pattern as `ember_lite_demo.dart`.
/// The playfield is a fixed 40 × 12 tilemap centred in the terminal; obstacle
/// positions are already view-relative, so no J1 [Camera] is needed.
Future<void> main() async {
  final terminal = Terminal();
  await terminal.start();
  terminal.enterAltScreen();
  terminal.hideCursor();
  terminal.setScrollOptim(false);
  terminal.setSynchronizedOutput(true);

  final game = RunnerGame();
  final clock = Stopwatch()..start();
  var lastFrame = clock.elapsed;
  var lastDuck = clock.elapsed;

  void render() {
    game.paint(terminal);
    terminal.draw();
  }

  final timer = Timer.periodic(const Duration(milliseconds: 16), (_) {
    final now = clock.elapsed;
    final elapsed = now - lastFrame;
    lastFrame = now;
    // Terminals that do not report key release keep ducking through key
    // repeat; stand back up shortly after repeat events stop arriving.
    if (now - lastDuck > const Duration(milliseconds: 350)) {
      game.setDucking(false);
    }
    game.advance(elapsed);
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
        if (event.matchString(' ', 'up', 'w')) {
          game.jump();
        } else if (event.matchString('down', 's')) {
          game.setDucking(true);
          lastDuck = clock.elapsed;
        } else if (event.matchString('r')) {
          game.restart();
          render();
        }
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
const _skyStyle = UvStyle(bg: _background);
const _groundStyle = UvStyle(fg: UvRgb(92, 96, 112), bg: _background);
const _playerHeadStyle = UvStyle(
  fg: UvRgb(255, 226, 170),
  bg: _background,
  attrs: Attr.bold,
);
const _playerBodyStyle = UvStyle(
  fg: UvRgb(255, 170, 60),
  bg: _background,
  attrs: Attr.bold,
);
const _groundObstacleStyle = UvStyle(
  fg: UvRgb(236, 112, 99),
  bg: _background,
  attrs: Attr.bold,
);
const _airObstacleStyle = UvStyle(
  fg: UvRgb(177, 108, 230),
  bg: _background,
  attrs: Attr.bold,
);
const _hudStyle = UvStyle(fg: UvRgb(150, 165, 186), bg: _background);
const _gameOverStyle = UvStyle(
  fg: UvRgb(236, 112, 99),
  bg: _background,
  attrs: Attr.bold,
);

const _hudMinWidth = 46;

final _standingSprite = Sprite(
  const ['a', 'b'],
  palette: const {
    'a': Paint(char: '▀', style: _playerHeadStyle),
    'b': Paint(char: '▒', style: _playerBodyStyle),
  },
);

final _duckingSprite = Sprite(
  const ['a'],
  palette: const {'a': Paint(char: '▒', style: _playerBodyStyle)},
);

final _groundObstacleSprite = Sprite(
  const ['a'],
  palette: const {'a': Paint(char: '█', style: _groundObstacleStyle)},
);

final _airObstacleSprite = Sprite(
  const ['a', 'a'],
  palette: const {'a': Paint(char: '▓', style: _airObstacleStyle)},
);

/// A ground or air obstacle scrolling toward the player.
final class Obstacle {
  Obstacle({required this.body, required this.air}) : previousX = body.x;

  /// Collision box in playfield cells.
  final Body body;

  /// Whether this is an air obstacle (duck under) or ground obstacle (jump).
  final bool air;

  /// Position at the previous fixed tick, for render interpolation.
  double previousX;

  void _capturePrevious() {
    previousX = body.x;
  }
}

/// The headless-constructible endless runner model and renderer.
///
/// All state lives here so tests can construct a runner with a fixed [seed],
/// drive [advance], and inspect [paint] without a terminal, while `main` only
/// adds the timer and key loop. The [seed] drives obstacle types and spacing
/// and is reset by [restart].
final class RunnerGame {
  /// Creates a runner whose obstacle spawner is seeded from [seed].
  RunnerGame({this.seed = 1}) : map = _buildTrack() {
    _rng = math.Random(seed);
    player = Body(
      x: playerX,
      y: groundY - standingHeight,
      width: 1,
      height: standingHeight,
    );
    previousY = player.y;
    fixed = FixedStep(_tick);
  }

  /// Playfield width in cells.
  static const int viewColumns = 40;

  /// Playfield height in cells, including the two ground rows.
  static const int viewRows = 12;

  /// Ground surface row: rows at and below this are solid ground.
  static const double groundY = 10;

  /// Player column, fixed while the world scrolls left.
  static const double playerX = 4;

  /// Player collision height while standing, in cells.
  static const double standingHeight = 2;

  /// Player collision height while ducking, in cells.
  static const double duckingHeight = 1;

  /// Starting scroll speed in cells per second.
  static const double baseSpeed = 8;

  /// Maximum scroll speed in cells per second.
  static const double maxSpeed = 16;

  /// Speed gained per cell of distance, in cells per second per cell.
  static const double speedRamp = 0.03;

  /// Upward launch speed of a jump in cells per second.
  static const double jumpVelocity = 14;

  /// Downward acceleration in cells per second squared.
  static const double gravity = 40;

  /// Distance travelled before the first obstacle spawns, in cells.
  static const double initialSpawnDistance = 12;

  /// Shortest distance between two obstacle spawns, in cells.
  static const double minSpawnGap = 14;

  /// Longest distance between two obstacle spawns, in cells.
  static const double maxSpawnGap = 24;

  /// Row of the one-cell-tall ground obstacle.
  static const double groundObstacleY = 9;

  /// Row of the two-cell-tall air obstacle (ducking passes under it).
  static const double airObstacleY = 7;

  /// Height of an air obstacle in cells.
  static const double airObstacleHeight = 2;

  /// Scroll speed at a given [distance], ramping from [baseSpeed] to
  /// [maxSpeed].
  static double speedAt(double distance) =>
      math.min(maxSpeed, baseSpeed + distance * speedRamp);

  /// Seed for the obstacle spawner; [restart] resets the generator to it.
  final int seed;

  /// The static track tilemap (ground rows are solid).
  final Tilemap map;

  /// The player's collision box; height changes when ducking.
  late final Body player;

  /// Fixed-step accumulator driving [_tick].
  late final FixedStep fixed;

  /// Obstacles currently on the track, ordered oldest first.
  final List<Obstacle> obstacles = <Obstacle>[];

  /// Player vertical position at the previous fixed tick, for interpolation.
  double previousY = 0;

  /// Total distance run in cells; also drives [speed] and [score].
  double distance = 0;

  /// Vertical velocity in cells per second (positive is down).
  double velocityY = 0;

  /// Whether the player is standing on the ground this tick.
  bool onGround = true;

  /// Whether the player is ducking (height [duckingHeight]).
  bool ducking = false;

  /// Whether a collision ended the run; ticks freeze until [restart].
  bool gameOver = false;

  double _nextSpawnDistance = initialSpawnDistance;
  late math.Random _rng;

  /// Current score, the integer distance in cells.
  int get score => distance.floor();

  /// Current scroll speed in cells per second, ramping with [distance].
  double get speed => speedAt(distance);

  /// Launches a jump if the player is on the ground.
  ///
  /// Returns whether the jump started; airborne or game-over jumps are
  /// ignored.
  bool jump() {
    if (gameOver || !onGround) return false;
    velocityY = -jumpVelocity;
    onGround = false;
    return true;
  }

  /// Sets whether the player ducks, adjusting the collision box height while
  /// keeping its feet anchored.
  void setDucking(bool value) {
    if (ducking == value) return;
    ducking = value;
    _applyDuckHeight();
  }

  /// Advances the simulation by [elapsed] and returns `(steps, alpha)`.
  ({int steps, double alpha}) advance(Duration elapsed) =>
      fixed.advance(elapsed);

  /// Resets distance, obstacles, player, and spawner to the start state.
  ///
  /// The seeded generator restarts from [seed], so a restarted run spawns the
  /// same obstacle sequence as a fresh game.
  void restart() {
    _rng = math.Random(seed);
    distance = 0;
    _nextSpawnDistance = initialSpawnDistance;
    velocityY = 0;
    onGround = true;
    ducking = false;
    gameOver = false;
    player
      ..x = playerX
      ..y = groundY - standingHeight
      ..width = 1
      ..height = standingHeight;
    previousY = player.y;
    obstacles.clear();
    fixed.reset();
  }

  /// Compact deterministic snapshot of the simulation state for tests and
  /// replays.
  String signature() {
    final buffer = StringBuffer()
      ..write('score=$score dist=${_fixed(distance)} over=$gameOver ')
      ..write(
        'duck=$ducking ground=$onGround vy=${_fixed(velocityY)} '
        'player=${_fixed(player.x)},${_fixed(player.y)},${_fixed(player.height)} '
        'obstacles=[',
      );
    for (final obstacle in obstacles) {
      buffer.write(
        '${obstacle.air ? 'a' : 'g'}:${_fixed(obstacle.body.x)},'
        '${_fixed(obstacle.body.y)};',
      );
    }
    buffer.write(']');
    return buffer.toString();
  }

  void _tick(double seconds) {
    if (gameOver) return;
    previousY = player.y;
    for (final obstacle in obstacles) {
      obstacle._capturePrevious();
    }

    final currentSpeed = speed;
    distance += currentSpeed * seconds;

    _applyDuckHeight();
    velocityY += gravity * seconds;
    final hit = moveBody(map, player, 0, velocityY * seconds);
    if (hit & Hit.bottom != 0) {
      velocityY = 0;
      onGround = true;
    } else {
      onGround = false;
      // The map edge is solid, so a high jump stops against the top row.
      if (hit & Hit.top != 0 && velocityY < 0) velocityY = 0;
    }
    if (player.y < 0) {
      player.y = 0;
      if (velocityY < 0) velocityY = 0;
    }

    final step = currentSpeed * seconds;
    for (var i = obstacles.length - 1; i >= 0; i--) {
      final obstacle = obstacles[i];
      obstacle.body.x -= step;
      if (obstacle.body.right < 0) obstacles.removeAt(i);
    }

    while (distance >= _nextSpawnDistance) {
      _spawnObstacle();
      _nextSpawnDistance += _nextGap();
    }

    for (final obstacle in obstacles) {
      if (overlaps(player, obstacle.body)) {
        gameOver = true;
        break;
      }
    }
  }

  void _applyDuckHeight() {
    final height = ducking ? duckingHeight : standingHeight;
    if (player.height == height) return;
    final bottom = player.y + player.height;
    player.height = height;
    player.y = bottom - height;
  }

  void _spawnObstacle() {
    final air = _rng.nextBool();
    final body = air
        ? Body(
            x: viewColumns.toDouble(),
            y: airObstacleY,
            width: 1,
            height: airObstacleHeight,
          )
        : Body(
            x: viewColumns.toDouble(),
            y: groundObstacleY,
            width: 1,
            height: 1,
          );
    obstacles.add(Obstacle(body: body, air: air));
  }

  double _nextGap() =>
      minSpawnGap + _rng.nextDouble() * (maxSpawnGap - minSpawnGap);

  /// Paints the track, obstacles, player, and HUD into [screen].
  ///
  /// The fixed playfield and its two-row HUD are centred as one block so a
  /// large terminal does not strand the game in a corner. A terminal smaller
  /// than the playfield clips the view to its top-left.
  void paint(Screen screen) {
    final bounds = screen.bounds();
    if (bounds.isEmpty) return;
    final hudRows = bounds.height >= 3 ? 2 : 0;
    final playHeight = bounds.height - hudRows;
    final blockWidth = math.min(
      bounds.width,
      math.max(map.columns, _hudMinWidth),
    );
    final viewWidth = math.min(blockWidth, map.columns);
    final viewHeight = math.min(playHeight, map.rows);
    final blockHeight = viewHeight + hudRows;
    final block = rect(
      bounds.minX + (bounds.width - blockWidth) ~/ 2,
      bounds.minY + (bounds.height - blockHeight) ~/ 2,
      blockWidth,
      blockHeight,
    );
    final view = rect(
      block.minX + (block.width - viewWidth) ~/ 2,
      block.minY,
      viewWidth,
      viewHeight,
    );
    final hud = rect(block.minX, view.maxY, block.width, hudRows);

    final alpha = fixed.alpha;
    final py = lerp(previousY, player.y, alpha);

    final background = Cell(content: ' ', style: _backgroundStyle);
    _fill(screen, block, background);
    drawTilemap(screen, map, view);

    for (final obstacle in obstacles) {
      final x = lerp(obstacle.previousX, obstacle.body.x, alpha);
      final sprite = obstacle.air ? _airObstacleSprite : _groundObstacleSprite;
      drawSprite(
        screen,
        sprite,
        view.minX + x,
        view.minY + obstacle.body.y,
        clip: view,
      );
    }
    drawSprite(
      screen,
      ducking ? _duckingSprite : _standingSprite,
      view.minX + player.x,
      view.minY + py,
      clip: view,
    );

    if (hudRows > 0) {
      _writeCenteredLine(
        screen,
        hud,
        hud.minY,
        'Score: $score  Speed: ${speed.toStringAsFixed(1)}',
        _hudStyle,
      );
      if (hudRows > 1) {
        _writeCenteredLine(
          screen,
          hud,
          hud.minY + 1,
          gameOver
              ? 'GAME OVER - press r to restart'
              : 'Jump: space/up  Duck: down/s  Restart: r  Quit: q',
          gameOver ? _gameOverStyle : _hudStyle,
        );
      }
    }
  }
}

Tilemap _buildTrack() {
  final sky = List<String>.filled(RunnerGame.viewColumns, '.').join();
  final ground = List<String>.filled(RunnerGame.viewColumns, '#').join();
  final rows = <String>[
    for (var y = 0; y < RunnerGame.viewRows; y++)
      y >= RunnerGame.groundY ? ground : sky,
  ];
  return Tilemap(
    rows,
    tiles: const {
      '.': Tile(char: ' ', style: _skyStyle),
      '#': Tile(char: '▄', style: _groundStyle, solid: true),
    },
  );
}

String _fixed(double value) => value.toStringAsFixed(6);

void _fill(Screen screen, Rectangle area, Cell cell) {
  for (var y = area.minY; y < area.maxY; y++) {
    for (var x = area.minX; x < area.maxX; x++) {
      screen.setCell(x, y, cell);
    }
  }
}

void _writeCenteredLine(
  Screen screen,
  Rectangle area,
  int y,
  String text,
  UvStyle style,
) {
  final offset = math.max(0, (area.width - text.runes.length) ~/ 2);
  _writeLine(screen, area.minX + offset, y, text, style);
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
