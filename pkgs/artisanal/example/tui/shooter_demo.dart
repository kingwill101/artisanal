import 'dart:async';
import 'dart:math' as math;

import 'package:artisanal/tui.dart';
import 'package:ultraviolet/ultraviolet.dart';

/// A top-down arena shooter built on the J1 game helpers.
///
/// Run with:
///
/// ```sh
/// dart run example/tui/shooter_demo.dart
/// ```
///
/// Move with the arrow keys or WASD and hold space to fire in the last-moved
/// direction. Seeded waves of enemies spawn around the arena and chase the
/// player; each projectile hit scores [ShooterGame.killScore] and each enemy
/// contact costs a life. Losing every life ends the run until `r` restarts it.
/// Press `q`, `esc`, or `ctrl+c` to quit.
///
/// The simulation runs on [FixedStep] ticks while the view interpolates
/// between the previous and current tick with [lerp], following the same
/// headless model + manual [Terminal] loop pattern as `ember_lite_demo.dart`.
///
/// The arena is a fixed [ShooterGame.arenaColumns] × [ShooterGame.arenaRows]
/// tilemap centred in the terminal instead of a scrolling camera. A static
/// arena keeps gameplay identical at every terminal size and fits the play
/// area without the J1 [Camera] helper; a terminal smaller than the arena
/// clips the view to its top-left rather than scrolling.
Future<void> main() async {
  final terminal = Terminal();
  await terminal.start();
  terminal.enterAltScreen();
  terminal.hideCursor();
  terminal.setScrollOptim(false);
  terminal.setSynchronizedOutput(true);

  final game = ShooterGame();
  final clock = Stopwatch()..start();
  var lastFrame = clock.elapsed;
  var lastMove = clock.elapsed;
  var lastFire = clock.elapsed;

  void render() {
    game.paint(terminal);
    terminal.draw();
  }

  final timer = Timer.periodic(const Duration(milliseconds: 16), (_) {
    final now = clock.elapsed;
    final elapsed = now - lastFrame;
    lastFrame = now;
    // Terminals that do not report key release keep a direction alive through
    // key repeat; stop shortly after repeat events stop arriving.
    if (now - lastMove > const Duration(milliseconds: 350)) {
      game.setInput(0, 0);
    }
    if (now - lastFire > const Duration(milliseconds: 350)) {
      game.setFiring(false);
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
        if (event.matchString('up', 'w')) {
          game.setInput(0, -1);
          lastMove = clock.elapsed;
        } else if (event.matchString('down', 's')) {
          game.setInput(0, 1);
          lastMove = clock.elapsed;
        } else if (event.matchString('left', 'a')) {
          game.setInput(-1, 0);
          lastMove = clock.elapsed;
        } else if (event.matchString('right', 'd')) {
          game.setInput(1, 0);
          lastMove = clock.elapsed;
        } else if (event.matchString(' ')) {
          game.setFiring(true);
          lastFire = clock.elapsed;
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
const _wallStyle = UvStyle(fg: UvRgb(92, 96, 112), bg: _background);
const _floorStyle = UvStyle(bg: _background);
const _playerBodyStyle = UvStyle(
  fg: UvRgb(255, 170, 60),
  bg: _background,
  attrs: Attr.bold,
);
const _playerHighlightStyle = UvStyle(
  fg: UvRgb(255, 226, 170),
  bg: _background,
  attrs: Attr.bold,
);
const _enemyStyle = UvStyle(
  fg: UvRgb(236, 112, 99),
  bg: _background,
  attrs: Attr.bold,
);
const _enemyEyeStyle = UvStyle(
  fg: UvRgb(255, 241, 220),
  bg: _background,
  attrs: Attr.bold,
);
const _boltStyle = UvStyle(
  fg: UvRgb(255, 241, 170),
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

final _playerSprite = Sprite(
  const [' a ', 'aba'],
  palette: const {
    'a': Paint(char: '▒', style: _playerHighlightStyle),
    'b': Paint(char: '▓', style: _playerBodyStyle),
  },
);

final _enemySprite = Sprite(
  const ['ddd', 'beb'],
  palette: const {
    'd': Paint(char: '▄', style: _enemyStyle),
    'b': Paint(char: '▀', style: _enemyStyle),
    'e': Paint(char: '•', style: _enemyEyeStyle),
  },
);

final _boltSprite = Sprite(
  const ['p'],
  palette: const {'p': Paint(char: '•', style: _boltStyle)},
);

/// A chasing enemy in the arena.
///
/// The [Body] is a one-cell collision box and the enemy sprite is centred on
/// it when painted.
final class Enemy {
  Enemy({required this.body})
    : previousX = body.x,
      previousY = body.y;

  /// Collision box in arena cells.
  final Body body;

  /// Position at the previous fixed tick, for render interpolation.
  double previousX;
  double previousY;

  void _capturePrevious() {
    previousX = body.x;
    previousY = body.y;
  }
}

/// A player bolt that flies straight until it hits something or fizzles.
final class Projectile {
  Projectile({
    required this.body,
    required this.velocityX,
    required this.velocityY,
    required this.life,
  }) : previousX = body.x,
       previousY = body.y;

  /// Collision box in arena cells.
  final Body body;

  /// Velocity in cells per second.
  final double velocityX;
  final double velocityY;

  /// Remaining lifetime in seconds before the bolt fizzles out.
  double life;

  /// Position at the previous fixed tick, for render interpolation.
  double previousX;
  double previousY;

  void _capturePrevious() {
    previousX = body.x;
    previousY = body.y;
  }
}

/// The headless-constructible arena shooter model and renderer.
///
/// All state lives here so tests can construct a game with a fixed [seed],
/// drive [advance], and inspect [paint] without a terminal, while `main` only
/// adds the timer and key loop. The [seed] drives both wave spawn positions
/// and [restart] replays so a run can be reproduced exactly.
final class ShooterGame {
  /// Creates a game whose waves spawn deterministically from [seed].
  ShooterGame({this.seed = 1}) : map = _buildArena() {
    _rng = math.Random(seed);
    player = Body(x: spawnX, y: spawnY, width: 1, height: 1);
    previousX = spawnX;
    previousY = spawnY;
    _spawnWave();
    fixed = FixedStep(_tick);
  }

  /// Arena width in cells, including the one-cell wall border.
  static const int arenaColumns = 40;

  /// Arena height in cells, including the one-cell wall border.
  static const int arenaRows = 16;

  /// Player start column.
  static const double spawnX = 19;

  /// Player start row.
  static const double spawnY = 7;

  /// Player movement speed in cells per second.
  static const double playerSpeed = 7;

  /// Enemy chase speed in cells per second.
  static const double enemySpeed = 2.4;

  /// Player bolt speed in cells per second.
  static const double projectileSpeed = 18;

  /// Minimum seconds between shots.
  static const double fireCooldown = 0.22;

  /// Seconds a bolt lives before fizzling out.
  static const double projectileLifetime = 1.1;

  /// Score awarded for each enemy destroyed by a projectile.
  static const int killScore = 10;

  /// Lives the player starts (and restarts) with.
  static const int initialLives = 3;

  /// Minimum spawn distance from the player, in cells.
  static const double spawnMinDistance = 8;

  /// Upper bound on enemies spawned in one wave.
  static const int maxWaveEnemies = 8;

  /// Enemies spawned for a given [wave], growing with the wave number.
  static int enemyCountForWave(int wave) => math.min(2 + wave, maxWaveEnemies);

  /// Seed for the wave spawner; [restart] resets the generator to it.
  final int seed;

  /// The static arena tilemap (border walls are solid).
  final Tilemap map;

  /// The player's one-cell collision box.
  late final Body player;

  /// Fixed-step accumulator driving [_tick].
  late final FixedStep fixed;

  /// Enemies currently alive in the arena.
  final List<Enemy> enemies = <Enemy>[];

  /// Bolts currently in flight.
  final List<Projectile> projectiles = <Projectile>[];

  /// Player position at the previous fixed tick, for render interpolation.
  double previousX = 0;
  double previousY = 0;

  /// Held movement direction (unit length, set by [setInput]).
  double inputX = 0;
  double inputY = 0;

  /// Direction of the most recent movement input, used by [fire].
  double facingX = 0;
  double facingY = -1;

  /// Whether the fire control is held.
  bool firing = false;

  /// Current score from destroyed enemies.
  int score = 0;

  /// Remaining lives; reaching zero sets [gameOver].
  int lives = initialLives;

  /// Current wave number, starting at 1 and increasing as waves clear.
  int wave = 1;

  /// Whether the run has ended; ticks freeze until [restart].
  bool gameOver = false;

  double _shootCooldown = 0;
  late math.Random _rng;

  /// Sets the held movement direction (each component in `-1..1`).
  ///
  /// Non-zero input also updates the facing used by [fire]. The vector is
  /// normalised so diagonal movement keeps the same speed.
  void setInput(double x, double y) {
    if (x == 0 && y == 0) {
      inputX = 0;
      inputY = 0;
      return;
    }
    final length = math.sqrt(x * x + y * y);
    inputX = x / length;
    inputY = y / length;
    facingX = inputX;
    facingY = inputY;
  }

  /// Sets whether the fire control is held; ticks call [fire] while true.
  void setFiring(bool value) {
    firing = value;
  }

  /// Fires one bolt in the facing direction if the cooldown has elapsed.
  ///
  /// Returns whether a bolt spawned. A bolt despawns on solid walls, after
  /// [projectileLifetime] seconds, or on its first enemy hit.
  bool fire() {
    if (gameOver || _shootCooldown > 0) return false;
    _shootCooldown = fireCooldown;
    const size = 0.5;
    final body = Body(
      x: player.x + player.width / 2 - size / 2,
      y: player.y + player.height / 2 - size / 2,
      width: size,
      height: size,
    );
    projectiles.add(
      Projectile(
        body: body,
        velocityX: facingX * projectileSpeed,
        velocityY: facingY * projectileSpeed,
        life: projectileLifetime,
      ),
    );
    return true;
  }

  /// Advances the simulation by [elapsed] and returns `(steps, alpha)`.
  ({int steps, double alpha}) advance(Duration elapsed) =>
      fixed.advance(elapsed);

  /// Resets score, lives, wave, entities, and the spawner to the start state.
  ///
  /// The seeded generator restarts from [seed], so a restarted run spawns the
  /// same waves as a fresh game.
  void restart() {
    _rng = math.Random(seed);
    score = 0;
    lives = initialLives;
    wave = 1;
    gameOver = false;
    inputX = 0;
    inputY = 0;
    facingX = 0;
    facingY = -1;
    firing = false;
    _shootCooldown = 0;
    player.x = spawnX;
    player.y = spawnY;
    previousX = spawnX;
    previousY = spawnY;
    enemies.clear();
    projectiles.clear();
    _spawnWave();
    fixed.reset();
  }

  /// Compact deterministic snapshot of the simulation state for tests and
  /// replays.
  String signature() {
    final buffer = StringBuffer()
      ..write('score=$score lives=$lives wave=$wave over=$gameOver ')
      ..write('player=${_fixed(player.x)},${_fixed(player.y)} enemies=[');
    for (final enemy in enemies) {
      buffer.write('${_fixed(enemy.body.x)},${_fixed(enemy.body.y)};');
    }
    buffer.write('] projectiles=[');
    for (final projectile in projectiles) {
      buffer.write(
        '${_fixed(projectile.body.x)},${_fixed(projectile.body.y)};',
      );
    }
    buffer.write(']');
    return buffer.toString();
  }

  void _tick(double seconds) {
    if (gameOver) return;
    previousX = player.x;
    previousY = player.y;
    for (final enemy in enemies) {
      enemy._capturePrevious();
    }
    for (final projectile in projectiles) {
      projectile._capturePrevious();
    }

    if (_shootCooldown > 0) {
      _shootCooldown = math.max(0, _shootCooldown - seconds);
    }

    moveBody(
      map,
      player,
      inputX * playerSpeed * seconds,
      inputY * playerSpeed * seconds,
    );

    if (firing) fire();
    _updateProjectiles(seconds);
    _updateEnemies(seconds);

    if (!gameOver && enemies.isEmpty) {
      wave++;
      _spawnWave();
    }
  }

  void _spawnWave() {
    final count = enemyCountForWave(wave);
    for (var i = 0; i < count; i++) {
      final spot = _findSpawnCell();
      if (spot == null) break;
      enemies.add(
        Enemy(
          body: Body(
            x: spot.$1.toDouble(),
            y: spot.$2.toDouble(),
            width: 1,
            height: 1,
          ),
        ),
      );
    }
  }

  (int, int)? _findSpawnCell() {
    for (var attempt = 0; attempt < 200; attempt++) {
      final x = 1 + _rng.nextInt(arenaColumns - 2);
      final y = 1 + _rng.nextInt(arenaRows - 2);
      final dx = (x + 0.5) - (player.x + player.width / 2);
      final dy = (y + 0.5) - (player.y + player.height / 2);
      if (dx * dx + dy * dy < spawnMinDistance * spawnMinDistance) continue;
      final candidate = Body(
        x: x.toDouble(),
        y: y.toDouble(),
        width: 1,
        height: 1,
      );
      var occupied = false;
      for (final enemy in enemies) {
        if (overlaps(candidate, enemy.body)) {
          occupied = true;
          break;
        }
      }
      if (occupied) continue;
      return (x, y);
    }
    return null;
  }

  void _updateProjectiles(double seconds) {
    for (var i = projectiles.length - 1; i >= 0; i--) {
      final projectile = projectiles[i];
      projectile.life -= seconds;
      if (projectile.life <= 0) {
        projectiles.removeAt(i);
        continue;
      }
      final hit = moveBody(
        map,
        projectile.body,
        projectile.velocityX * seconds,
        projectile.velocityY * seconds,
      );
      if (hit != 0) {
        projectiles.removeAt(i);
        continue;
      }
      for (var j = 0; j < enemies.length; j++) {
        if (!overlaps(projectile.body, enemies[j].body)) continue;
        enemies.removeAt(j);
        score += killScore;
        projectiles.removeAt(i);
        break;
      }
    }
  }

  void _updateEnemies(double seconds) {
    for (var i = enemies.length - 1; i >= 0; i--) {
      final enemy = enemies[i];
      final dx =
          (player.x + player.width / 2) -
          (enemy.body.x + enemy.body.width / 2);
      final dy =
          (player.y + player.height / 2) -
          (enemy.body.y + enemy.body.height / 2);
      final distance = math.sqrt(dx * dx + dy * dy);
      if (distance > 0) {
        final step = enemySpeed * seconds;
        moveBody(map, enemy.body, dx / distance * step, dy / distance * step);
      }
      if (overlaps(enemy.body, player)) {
        enemies.removeAt(i);
        lives--;
        if (lives <= 0) {
          lives = 0;
          gameOver = true;
          break;
        }
      }
    }
  }

  /// Paints the arena, entities, and HUD into [screen].
  ///
  /// The static arena and its two-row HUD are centred as one block so a large
  /// terminal does not strand the game in a corner. A terminal smaller than
  /// the arena clips the view to its top-left.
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
    final px = lerp(previousX, player.x, alpha);
    final py = lerp(previousY, player.y, alpha);

    final background = Cell(content: ' ', style: _backgroundStyle);
    _fill(screen, block, background);
    drawTilemap(screen, map, view);

    for (final projectile in projectiles) {
      final x = lerp(projectile.previousX, projectile.body.x, alpha);
      final y = lerp(projectile.previousY, projectile.body.y, alpha);
      drawSprite(
        screen,
        _boltSprite,
        view.minX + x + projectile.body.width / 2 - _boltSprite.columns / 2,
        view.minY + y + projectile.body.height / 2 - _boltSprite.rows / 2,
        clip: view,
      );
    }
    for (final enemy in enemies) {
      final x = lerp(enemy.previousX, enemy.body.x, alpha);
      final y = lerp(enemy.previousY, enemy.body.y, alpha);
      drawSprite(
        screen,
        _enemySprite,
        view.minX + x + enemy.body.width / 2 - _enemySprite.columns / 2,
        view.minY + y + enemy.body.height / 2 - _enemySprite.rows / 2,
        clip: view,
      );
    }
    drawSprite(
      screen,
      _playerSprite,
      view.minX + px + player.width / 2 - _playerSprite.columns / 2,
      view.minY + py + player.height / 2 - _playerSprite.rows / 2,
      clip: view,
    );

    if (hudRows > 0) {
      _writeCenteredLine(
        screen,
        hud,
        hud.minY,
        'Score: $score  Lives: $lives  Wave: $wave',
        _hudStyle,
      );
      if (hudRows > 1) {
        _writeCenteredLine(
          screen,
          hud,
          hud.minY + 1,
          gameOver
              ? 'GAME OVER - press r to restart'
              : 'Move: WASD/arrows  Fire: space  Restart: r  Quit: q',
          gameOver ? _gameOverStyle : _hudStyle,
        );
      }
    }
  }
}

Tilemap _buildArena() {
  final wall = List<String>.filled(
    ShooterGame.arenaColumns,
    '#',
  ).join();
  final floor = '#${List<String>.filled(ShooterGame.arenaColumns - 2, '.').join()}#';
  final rows = <String>[
    wall,
    for (var y = 1; y < ShooterGame.arenaRows - 1; y++) floor,
    wall,
  ];
  return Tilemap(
    rows,
    tiles: const {
      '#': Tile(char: '█', style: _wallStyle, solid: true),
      '.': Tile(char: ' ', style: _floorStyle),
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
