import 'dart:async';
import 'dart:math' as math;

import 'package:artisanal/tui.dart';
import 'package:ultraviolet/ultraviolet.dart';

/// An ember-lite cave shooter proof built on the J1 game helpers.
///
/// Run with:
///
/// ```sh
/// dart run example/tui/ember_lite_demo.dart
/// ```
///
/// Move with the arrow keys or WASD and hold space (or `f`) to shoot an ember
/// bolt in the last-moved direction. Collect every ember orb (`*`) in the cave
/// to win; shooting chasers (`e`, one hit) and brutes (`E`, two hits) only
/// adds score. Touching an enemy respawns the player at the start with a short
/// invulnerability window. Press `q`, `esc`, or `ctrl+c` to quit.
///
/// The simulation runs on [FixedStep] ticks while the view interpolates
/// between the previous and current tick with [lerp], following the same
/// headless model + manual [Terminal] loop pattern as `game_room_demo.dart`.
Future<void> main() async {
  final terminal = Terminal();
  await terminal.start();
  terminal.enterAltScreen();
  terminal.hideCursor();
  terminal.setScrollOptim(false);
  terminal.setSynchronizedOutput(true);

  final game = EmberLiteGame();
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
        } else if (event.matchString(' ', 'f')) {
          game.setFiring(true);
          lastFire = clock.elapsed;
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
const _emberStyle = UvStyle(
  fg: UvRgb(245, 166, 35),
  bg: _background,
  attrs: Attr.bold,
);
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
const _playerInvulnerableBodyStyle = UvStyle(
  fg: UvRgb(120, 170, 235),
  bg: _background,
  attrs: Attr.bold,
);
const _playerInvulnerableHighlightStyle = UvStyle(
  fg: UvRgb(210, 236, 255),
  bg: _background,
  attrs: Attr.bold,
);
const _chaserStyle = UvStyle(
  fg: UvRgb(236, 112, 99),
  bg: _background,
  attrs: Attr.bold,
);
const _bruteStyle = UvStyle(
  fg: UvRgb(177, 108, 230),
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
const _winStyle = UvStyle(
  fg: UvRgb(255, 226, 170),
  bg: _background,
  attrs: Attr.bold,
);

const _caveRows = <String>[
  '################################',
  '#..............................#',
  '#....##...........##...........#',
  '#....##....*......##.....e.....#',
  '#.........###...........###....#',
  '#...e.....#..............#.....#',
  '#.........#.....*........#..*..#',
  '#.............@...........#....#',
  '#.........###..........###.....#',
  '#....##...........##......e....#',
  '#....##.....*.....##...........#',
  '#....................E.........#',
  '#..............................#',
  '################################',
];

const _hudMinWidth = 46;

final _playerSprite = Sprite(
  const ['  a  ', ' aba ', 'abbba'],
  palette: const {
    'a': Paint(char: '▒', style: _playerHighlightStyle),
    'b': Paint(char: '▓', style: _playerBodyStyle),
  },
);

final _playerInvulnerableSprite = Sprite(
  const ['  a  ', ' aba ', 'abbba'],
  palette: const {
    'a': Paint(char: '▒', style: _playerInvulnerableHighlightStyle),
    'b': Paint(char: '▓', style: _playerInvulnerableBodyStyle),
  },
);

final _chaserSprite = Sprite(
  const ['ddd', 'beb'],
  palette: const {
    'd': Paint(char: '▄', style: _chaserStyle),
    'b': Paint(char: '▀', style: _chaserStyle),
    'e': Paint(char: '•', style: _enemyEyeStyle),
  },
);

final _bruteSprite = Sprite(
  const ['ddd', 'beb', 'bbb'],
  palette: const {
    'd': Paint(char: '▄', style: _bruteStyle),
    'b': Paint(char: '█', style: _bruteStyle),
    'e': Paint(char: '•', style: _enemyEyeStyle),
  },
);

final _boltSprite = Sprite(
  const ['p'],
  palette: const {'p': Paint(char: '•', style: _boltStyle)},
);

/// A cave enemy that chases the player every fixed tick.
///
/// The [Body] is a one-cell collision box and [sprite] is centred on it when
/// painted. Health is one for chasers (`e`) and two for brutes (`E`).
final class Enemy {
  Enemy({required Body body, required this.health, required this.sprite})
    : body = body,
      previousX = body.x,
      previousY = body.y;

  /// Collision box in map cells.
  final Body body;

  /// Remaining projectile hits before this enemy despawns.
  int health;

  /// Sprite drawn centred on [body].
  final Sprite sprite;

  /// Position at the previous fixed tick, for render interpolation.
  double previousX;
  double previousY;

  void _capturePrevious() {
    previousX = body.x;
    previousY = body.y;
  }
}

/// A player ember bolt that flies straight until it hits something or fizzles.
final class Projectile {
  Projectile({
    required Body body,
    required this.velocityX,
    required this.velocityY,
    required this.life,
  }) : body = body,
       previousX = body.x,
       previousY = body.y;

  /// Collision box in map cells.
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

/// The headless-constructible cave shooter model and renderer.
///
/// All state lives here so tests can construct a game from custom [rows],
/// drive [advance], and inspect [paint] without a terminal, while `main` only
/// adds the timer and key loop. The win condition is collecting every ember
/// orb (`*`) in the map; enemies only add score and pressure.
final class EmberLiteGame {
  /// Creates the game from [rows], defaulting to the built-in cave map.
  ///
  /// Spawn markers are consumed: `@` is the player start, `e` a one-hit
  /// chaser, `E` a two-hit brute, and `*` an ember pickup. Walls (`#`) are
  /// solid; outside the map is solid too.
  EmberLiteGame({List<String>? rows}) : map = _buildMap(rows ?? _caveRows) {
    final spawns = map.find('@');
    final spawn = spawns.isEmpty ? const Position(1, 1) : spawns.first;
    spawnX = spawn.x.toDouble();
    spawnY = spawn.y.toDouble();
    for (final at in spawns) {
      map.setTile(at.x, at.y, '.');
    }
    player = Body(x: spawnX, y: spawnY, width: 1, height: 1);
    previousX = player.x;
    previousY = player.y;

    for (final at in map.find('e')) {
      map.setTile(at.x, at.y, '.');
      enemies.add(
        Enemy(
          body: Body(
            x: at.x.toDouble(),
            y: at.y.toDouble(),
            width: 1,
            height: 1,
          ),
          health: 1,
          sprite: _chaserSprite,
        ),
      );
    }
    for (final at in map.find('E')) {
      map.setTile(at.x, at.y, '.');
      enemies.add(
        Enemy(
          body: Body(
            x: at.x.toDouble(),
            y: at.y.toDouble(),
            width: 1,
            height: 1,
          ),
          health: 2,
          sprite: _bruteSprite,
        ),
      );
    }
    embersTotal = map.find('*').length;
    fixed = FixedStep(_tick);
  }

  /// Player movement speed in cells per second.
  static const double playerSpeed = 6;

  /// Enemy chase speed in cells per second.
  static const double enemySpeed = 2.2;

  /// Player bolt speed in cells per second.
  static const double projectileSpeed = 16;

  /// Minimum seconds between shots.
  static const double fireCooldown = 0.25;

  /// Seconds a bolt lives before fizzling out.
  static const double projectileLifetime = 1.4;

  /// Seconds of invulnerability after the player is hit.
  static const double invulnerabilitySeconds = 1.5;

  /// Score awarded for each projectile hit on an enemy.
  static const int hitScore = 10;

  /// Score awarded for collecting one ember orb.
  static const int pickupScore = 25;

  final Tilemap map;
  final Camera camera = Camera();
  late final Body player;
  late final FixedStep fixed;
  late final double spawnX;
  late final double spawnY;
  final List<Enemy> enemies = <Enemy>[];
  final List<Projectile> projectiles = <Projectile>[];

  /// Player position at the previous fixed tick, for render interpolation.
  double previousX = 0;
  double previousY = 0;

  /// Held movement direction (unit length, set by [setInput]).
  double inputX = 0;
  double inputY = 0;

  /// Direction of the most recent movement input, used by [fire].
  double facingX = 1;
  double facingY = 0;

  /// Whether the fire control is held.
  bool firing = false;

  /// Total ember orbs placed in the map at start.
  late final int embersTotal;

  /// Ember orbs collected so far.
  int embersCollected = 0;

  /// Current score from projectile hits and pickups.
  int score = 0;

  /// Number of times the player has been hit and respawned.
  int hitsTaken = 0;

  /// Seconds of invulnerability left after a hit.
  double invulnerable = 0;

  /// Whether every ember orb has been collected.
  bool won = false;

  double _shootCooldown = 0;

  /// Ember orbs still waiting on the map.
  int get embersLeft => embersTotal - embersCollected;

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
  /// Returns whether a bolt spawned. A bolt despawns on solid tiles, after
  /// [projectileLifetime] seconds, or on its first enemy hit.
  bool fire() {
    if (won || _shootCooldown > 0) return false;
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

  void _tick(double seconds) {
    if (won) return;
    previousX = player.x;
    previousY = player.y;
    for (final enemy in enemies) {
      enemy._capturePrevious();
    }
    for (final projectile in projectiles) {
      projectile._capturePrevious();
    }

    if (invulnerable > 0) {
      invulnerable = math.max(0, invulnerable - seconds);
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
    _collectEmber();
    if (won) return;

    if (firing) fire();
    _updateProjectiles(seconds);
    _updateEnemies(seconds);
  }

  void _collectEmber() {
    if (!touches(map, player, '*')) return;
    final x = (player.x + player.width / 2).floor();
    final y = (player.y + player.height / 2).floor();
    if (map.tileAt(x, y) != '*') return;
    map.setTile(x, y, '.');
    embersCollected++;
    score += pickupScore;
    if (embersCollected >= embersTotal) {
      won = true;
    }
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
        final enemy = enemies[j];
        if (!overlaps(projectile.body, enemy.body)) continue;
        enemy.health -= 1;
        score += hitScore;
        if (enemy.health <= 0) {
          enemies.removeAt(j);
        }
        projectiles.removeAt(i);
        break;
      }
    }
  }

  void _updateEnemies(double seconds) {
    for (final enemy in enemies) {
      final dx =
          (player.x + player.width / 2) - (enemy.body.x + enemy.body.width / 2);
      final dy =
          (player.y + player.height / 2) -
          (enemy.body.y + enemy.body.height / 2);
      final distance = math.sqrt(dx * dx + dy * dy);
      if (distance > 0) {
        final step = enemySpeed * seconds;
        moveBody(map, enemy.body, dx / distance * step, dy / distance * step);
      }
      if (invulnerable <= 0 && overlaps(enemy.body, player)) {
        _hitPlayer();
        break;
      }
    }
  }

  void _hitPlayer() {
    hitsTaken++;
    player.x = spawnX;
    player.y = spawnY;
    previousX = spawnX;
    previousY = spawnY;
    invulnerable = invulnerabilitySeconds;
  }

  /// Paints the cave, entities, and HUD into [screen].
  ///
  /// The cave view and its two-row HUD are centred as one block in the screen
  /// so a large terminal does not strand the game in a corner. When the map is
  /// larger than the available space the view shrinks to the screen and the
  /// camera follows the player.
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
    camera.follow(
      px + player.width / 2,
      py + player.height / 2,
      view.width,
      view.height,
      map,
    );

    final background = Cell(content: ' ', style: _backgroundStyle);
    _fill(screen, block, background);
    drawTilemap(screen, map, view, cameraX: camera.x, cameraY: camera.y);

    for (final projectile in projectiles) {
      final x = lerp(projectile.previousX, projectile.body.x, alpha);
      final y = lerp(projectile.previousY, projectile.body.y, alpha);
      _drawCentered(
        screen,
        _boltSprite,
        x + projectile.body.width / 2,
        y + projectile.body.height / 2,
        view,
        camera,
      );
    }
    for (final enemy in enemies) {
      final x = lerp(enemy.previousX, enemy.body.x, alpha);
      final y = lerp(enemy.previousY, enemy.body.y, alpha);
      _drawCentered(
        screen,
        enemy.sprite,
        x + enemy.body.width / 2,
        y + enemy.body.height / 2,
        view,
        camera,
      );
    }
    // Colour-swap while invulnerable so the player always stays visible.
    final invulnerableBlink =
        invulnerable > 0 && (invulnerable * 10).floor().isOdd;
    _drawCentered(
      screen,
      invulnerableBlink ? _playerInvulnerableSprite : _playerSprite,
      px + player.width / 2,
      py + player.height / 2,
      view,
      camera,
    );

    if (hudRows > 0) {
      _writeCenteredLine(
        screen,
        hud,
        hud.minY,
        'Score: $score  Embers: $embersCollected/$embersTotal  '
        'Hits: $hitsTaken${invulnerable > 0 ? ' [INV]' : ''}  '
        'Foes: ${enemies.length}',
        _hudStyle,
      );
      if (hudRows > 1) {
        _writeCenteredLine(
          screen,
          hud,
          hud.minY + 1,
          won
              ? 'Cave cleared! Press q to quit'
              : 'Move: WASD/arrows  Fire: space  Quit: q',
          won ? _winStyle : _hudStyle,
        );
      }
    }
  }
}

Tilemap _buildMap(List<String> rows) => Tilemap(
  rows,
  tiles: const {
    '#': Tile(char: '█', style: _wallStyle, solid: true),
    '.': Tile(char: ' ', style: _floorStyle),
    '@': Tile(char: ' ', style: _floorStyle),
    'e': Tile(char: ' ', style: _floorStyle),
    'E': Tile(char: ' ', style: _floorStyle),
    '*': Tile(style: _emberStyle),
  },
);

void _drawCentered(
  Screen screen,
  Sprite sprite,
  double centerX,
  double centerY,
  Rectangle clip,
  Camera camera,
) {
  drawSprite(
    screen,
    sprite,
    clip.minX + centerX - camera.x - sprite.columns / 2,
    clip.minY + centerY - camera.y - sprite.rows / 2,
    clip: clip,
  );
}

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
