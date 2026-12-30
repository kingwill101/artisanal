import 'package:test/test.dart';
import 'package:ultraviolet/core.dart' show Canvas;

import '../../example/tui/ember_lite_demo.dart' as example;

const _tick = Duration(microseconds: 16667);

void _runTicks(example.EmberLiteGame game, int ticks) {
  var steps = 0;
  for (var i = 0; i < ticks; i++) {
    steps += game.advance(_tick).steps;
  }
  expect(steps, ticks);
}

void main() {
  group('ember lite demo', () {
    test('moves by fixed ticks and stops flush against solid walls', () {
      final game = example.EmberLiteGame(
        rows: const [
          '########',
          '#......#',
          '#.@....#',
          '#......#',
          '########',
        ],
      );
      expect(game.player.x, 2);
      expect(game.player.y, 2);

      game.setInput(1, 0);
      _runTicks(game, 60);
      expect(game.player.x, closeTo(6, 1e-9));
      expect(game.player.y, 2);
      expect(game.map.isSolid(7, 2), isTrue);
      expect(game.map.isSolid(6, 2), isFalse);

      game.setInput(0, 1);
      _runTicks(game, 60);
      expect(game.player.x, closeTo(6, 1e-9));
      expect(game.player.y, closeTo(3, 1e-9));
      expect(game.map.isSolid(6, 4), isTrue);
    });

    test('camera follows the player and clamps at map corners', () {
      final game = example.EmberLiteGame();
      const viewW = 10;
      const viewH = 6;

      game.camera.follow(0, 0, viewW, viewH, game.map);
      expect(game.camera.x, 0);
      expect(game.camera.y, 0);

      game.camera.follow(
        game.map.columns.toDouble(),
        game.map.rows.toDouble(),
        viewW,
        viewH,
        game.map,
      );
      expect(game.camera.x, game.map.columns - viewW);
      expect(game.camera.y, game.map.rows - viewH);

      game.camera.follow(
        99,
        99,
        game.map.columns + 4,
        game.map.rows + 4,
        game.map,
      );
      expect(game.camera.x, 0);
      expect(game.camera.y, 0);

      // Painting a smaller viewport follows the default spawn and stays
      // clamped inside the cave.
      final canvas = Canvas(20, 10);
      game.paint(canvas);
      expect(game.camera.x, greaterThan(0));
      expect(game.camera.y, greaterThan(0));
      expect(game.camera.x, lessThanOrEqualTo(game.map.columns - 20));
      expect(game.camera.y, lessThanOrEqualTo(game.map.rows - 8));
    });

    test('enemy chase step is deterministic across ticks and replays', () {
      const rows = [
        '##########',
        '#........#',
        '#.@...e..#',
        '#........#',
        '##########',
      ];
      final game = example.EmberLiteGame(rows: rows);
      expect(game.enemies, hasLength(1));
      final enemy = game.enemies.single;
      expect(enemy.health, 1);
      final startX = enemy.body.x;
      final startY = enemy.body.y;
      expect(startX, 6);
      expect(startY, 2);

      final step = game.fixed.stepSeconds;
      expect(game.advance(_tick).steps, 1);
      expect(
        enemy.body.x,
        closeTo(startX - example.EmberLiteGame.enemySpeed * step, 1e-9),
      );
      expect(enemy.body.y, closeTo(startY, 1e-9));

      // A fresh game driven through the same ticks lands on the same spot.
      final replay = example.EmberLiteGame(rows: rows);
      _runTicks(game, 59);
      _runTicks(replay, 60);
      final other = replay.enemies.single;
      expect(other.body.x, closeTo(enemy.body.x, 1e-9));
      expect(other.body.y, closeTo(enemy.body.y, 1e-9));
      expect(
        enemy.body.x,
        closeTo(startX - example.EmberLiteGame.enemySpeed, 1e-9),
      );
    });

    test('projectile hit despawns enemy and awards score', () {
      final game = example.EmberLiteGame(
        rows: const [
          '###########',
          '#.........#',
          '#.@...e...#',
          '#.........#',
          '###########',
        ],
      );
      // Face right, then stop so the player stays in place.
      game.setInput(1, 0);
      game.setInput(0, 0);
      expect(game.fire(), isTrue);
      expect(game.fire(), isFalse, reason: 'cooldown blocks a second shot');
      expect(game.projectiles, hasLength(1));

      for (var i = 0; i < 60 && game.enemies.isNotEmpty; i++) {
        game.advance(_tick);
      }
      expect(game.enemies, isEmpty);
      expect(game.projectiles, isEmpty);
      expect(game.score, example.EmberLiteGame.hitScore);
    });

    test('brute enemy needs two hits to despawn', () {
      final game = example.EmberLiteGame(
        rows: const [
          '##############',
          '#............#',
          '#.@.......E..#',
          '#............#',
          '##############',
        ],
      );
      game.setInput(1, 0);
      game.setInput(0, 0);
      final brute = game.enemies.single;
      expect(brute.health, 2);
      expect(game.fire(), isTrue);

      for (var i = 0; i < 120 && game.score == 0; i++) {
        game.advance(_tick);
      }
      expect(game.score, example.EmberLiteGame.hitScore);
      expect(game.enemies, hasLength(1));
      expect(brute.health, 1);
      expect(game.projectiles, isEmpty);

      expect(game.fire(), isTrue);
      for (var i = 0; i < 120 && game.enemies.isNotEmpty; i++) {
        game.advance(_tick);
      }
      expect(game.enemies, isEmpty);
      expect(game.score, example.EmberLiteGame.hitScore * 2);
    });

    test('pickup removes the ember tile and adds score', () {
      final game = example.EmberLiteGame(
        rows: const ['#######', '#.....#', '#*@..*#', '#.....#', '#######'],
      );
      expect(game.embersTotal, 2);
      expect(game.embersLeft, 2);
      expect(game.map.tileAt(1, 2), '*');
      expect(game.won, isFalse);

      game.setInput(-1, 0);
      _runTicks(game, 12);
      expect(game.map.tileAt(1, 2), '.');
      expect(game.map.tileAt(5, 2), '*');
      expect(game.embersCollected, 1);
      expect(game.embersLeft, 1);
      expect(game.score, example.EmberLiteGame.pickupScore);
      expect(game.won, isFalse);
    });

    test('player hit respawns with a brief invulnerability window', () {
      final game = example.EmberLiteGame(
        rows: const ['#####', '#...#', '#@e.#', '#...#', '#####'],
      );
      expect(game.hitsTaken, 0);
      expect(game.invulnerable, 0);
      final spawnX = game.player.x;
      final spawnY = game.player.y;

      expect(game.advance(_tick).steps, 1);
      expect(game.hitsTaken, 1);
      expect(game.player.x, spawnX);
      expect(game.player.y, spawnY);
      expect(game.previousX, spawnX);
      expect(game.previousY, spawnY);
      expect(game.invulnerable, example.EmberLiteGame.invulnerabilitySeconds);

      // The enemy keeps overlapping, but the window blocks further hits.
      _runTicks(game, 75); // 1.25 s total, still inside the 1.5 s window
      expect(game.hitsTaken, 1);
      expect(game.invulnerable, greaterThan(0));

      _runTicks(game, 20); // 1.58 s total, past the window
      expect(game.hitsTaken, 2);
      expect(game.invulnerable, greaterThan(0));

      // The player sprite stays visible while blinking invulnerable.
      final canvas = Canvas(40, 10);
      game.paint(canvas);
      final painted = [for (var y = 0; y < 10; y++) _row(canvas, 40, y)]
          .join('\n');
      expect(painted, contains('▓'));
      expect(painted, contains('[INV]'));
    });

    test('collecting every ember wins and freezes the simulation', () {
      final game = example.EmberLiteGame(
        rows: const [
          '#############',
          '#.....#.....#',
          '#*@.*.#..e..#',
          '#.....#.....#',
          '#############',
        ],
      );
      expect(game.embersTotal, 2);
      expect(game.enemies, hasLength(1));
      expect(game.won, isFalse);

      game.setInput(-1, 0);
      _runTicks(game, 12);
      expect(game.embersCollected, 1);
      expect(game.won, isFalse);

      game.setInput(1, 0);
      _runTicks(game, 60);
      expect(game.embersCollected, 2);
      expect(game.embersLeft, 0);
      expect(game.won, isTrue);
      expect(game.score, example.EmberLiteGame.pickupScore * 2);
      expect(
        game.enemies,
        hasLength(1),
        reason: 'winning is by embers, not by clearing enemies',
      );

      final enemyX = game.enemies.single.body.x;
      final playerX = game.player.x;
      _runTicks(game, 30);
      expect(game.enemies.single.body.x, enemyX);
      expect(game.player.x, playerX);
    });

    test('paints tilemap, sprites, pickups, and HUD in screen regions', () {
      final game = example.EmberLiteGame();
      final canvas = Canvas(40, 14);
      game.paint(canvas);
      final rows = [for (var y = 0; y < 14; y++) _row(canvas, 40, y)];
      final playRows = rows.sublist(0, 12);
      final play = playRows.join('\n');
      final hud = rows.sublist(12).join('\n');

      expect(play, contains('█')); // solid cave walls
      expect(play, contains('▓')); // player palette creature
      expect(play, contains('▄')); // enemy sprites
      expect(play, contains('*')); // ember pickup tiles
      expect(hud, contains('Score: 0'));
      expect(hud, contains('Embers: 0/4'));
      expect(hud, contains('Fire: space'));

      for (var y = 0; y < playRows.length; y++) {
        expect(playRows[y].trim(), isNotEmpty, reason: 'play row $y');
      }
      final playGlyphs = play.replaceAll(RegExp(r'\s'), '');
      expect(playGlyphs.length, greaterThan(80));
      expect(hud.split('\n').every((line) => line.trim().isNotEmpty), isTrue);

      // A smaller view follows the player and clamps inside the map.
      final small = Canvas(20, 10);
      game.paint(small);
      expect(game.camera.x, greaterThan(0));
      expect(game.camera.y, greaterThan(0));
      // The player is drawn through the camera offset, not at raw map cells.
      expect(small.cellAt(9, 3)?.content, '▓');
      final smallText = [for (var y = 0; y < 9; y++) _row(small, 20, y)]
          .join('\n');
      expect(smallText, contains('▓'));

      // A fired bolt paints in the play area.
      expect(game.fire(), isTrue);
      game.paint(canvas);
      final fired = [for (var y = 0; y < 12; y++) _row(canvas, 40, y)]
          .join('\n');
      expect(fired, contains('•'));
    });

    test('centres the cave and HUD on a large terminal', () {
      final game = example.EmberLiteGame();
      final canvas = Canvas(120, 40);
      game.paint(canvas);
      final rows = [for (var y = 0; y < 40; y++) _row(canvas, 120, y)];

      final topWall = rows.indexWhere((row) => row.contains('█'));
      final hudRow = rows.indexWhere((row) => row.contains('Score:'));
      final controlsRow = rows.indexWhere((row) => row.contains('Fire: space'));
      expect(topWall, greaterThan(0), reason: 'cave is not pinned to the top');
      expect(rows[0].trim(), isEmpty);
      expect(rows[39].trim(), isEmpty, reason: 'HUD sits with the cave block');
      expect(hudRow, topWall + 14);
      expect(controlsRow, hudRow + 1);

      final wallRow = rows[topWall];
      final left = wallRow.indexOf('█');
      final right = wallRow.lastIndexOf('█');
      expect(left, greaterThan(0));
      expect((left - (120 - 1 - right)).abs(), lessThanOrEqualTo(1));
      expect(rows[hudRow], contains('Score: 0'));
      expect(rows[controlsRow], contains('Fire: space'));
    });
  });
}

String _row(Canvas canvas, int width, int y) {
  final buffer = StringBuffer();
  for (var x = 0; x < width; x++) {
    buffer.write(canvas.cellAt(x, y)?.content ?? ' ');
  }
  return buffer.toString();
}
