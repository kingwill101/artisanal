import 'package:artisanal/tui.dart' show Body;
import 'package:test/test.dart';
import 'package:ultraviolet/core.dart' show Canvas;

import '../../example/tui/runner_demo.dart' as example;

const _tick = Duration(microseconds: 16667);
const _threeTicks = Duration(microseconds: 50001);

example.Obstacle _groundAt(double x) => example.Obstacle(
  body: Body(
    x: x,
    y: example.RunnerGame.groundObstacleY,
    width: 1,
    height: 1,
  ),
  air: false,
);

example.Obstacle _airAt(double x) => example.Obstacle(
  body: Body(
    x: x,
    y: example.RunnerGame.airObstacleY,
    width: 1,
    height: example.RunnerGame.airObstacleHeight,
  ),
  air: true,
);

void main() {
  group('runner demo', () {
    test('fixed-step determinism across tick and frame segmentation', () {
      final a = example.RunnerGame(seed: 11);
      final b = example.RunnerGame(seed: 11);
      expect(a.signature(), b.signature());

      expect(a.jump(), isTrue);
      expect(b.jump(), isTrue);
      expect(a.jump(), isFalse, reason: 'already airborne');

      // 30 single ticks and 10 three-tick frames must land identically.
      for (var i = 0; i < 30; i++) {
        expect(a.advance(_tick).steps, 1);
      }
      for (var i = 0; i < 10; i++) {
        expect(b.advance(_threeTicks).steps, 3);
      }
      expect(a.fixed.ticks, 30);
      expect(b.fixed.ticks, 30);
      expect(a.signature(), b.signature());

      for (var i = 0; i < 30; i++) {
        a.advance(_tick);
      }
      for (var i = 0; i < 10; i++) {
        b.advance(_threeTicks);
      }
      expect(a.fixed.ticks, 60);
      expect(a.onGround, isTrue);
      expect(a.signature(), b.signature());

      a.setDucking(true);
      b.setDucking(true);
      for (var i = 0; i < 30; i++) {
        a.advance(_tick);
      }
      for (var i = 0; i < 10; i++) {
        b.advance(_threeTicks);
      }
      expect(a.fixed.ticks, 90);
      expect(a.ducking, isTrue);
      expect(a.player.height, example.RunnerGame.duckingHeight);
      expect(a.signature(), b.signature());
      expect(
        a.signature(),
        isNot(example.RunnerGame(seed: 11).signature()),
        reason: 'the simulation actually advanced',
      );
    });

    test('ground obstacle collides unless the player jumps over it', () {
      final standing = example.RunnerGame(seed: 1);
      standing.obstacles
        ..clear()
        ..add(_groundAt(standing.player.x + 3));
      for (var i = 0; i < 60 && !standing.gameOver; i++) {
        standing.advance(_tick);
      }
      expect(standing.gameOver, isTrue);

      final jumping = example.RunnerGame(seed: 1);
      jumping.obstacles
        ..clear()
        ..add(_groundAt(jumping.player.x + 3));
      expect(jumping.jump(), isTrue);
      var steps = 0;
      for (var i = 0; i < 70; i++) {
        steps += jumping.advance(_tick).steps;
      }
      expect(steps, 70);
      expect(jumping.gameOver, isFalse);
      expect(jumping.obstacles, isEmpty);
      expect(jumping.onGround, isTrue);
      expect(
        jumping.player.y,
        closeTo(
          example.RunnerGame.groundY - example.RunnerGame.standingHeight,
          1e-9,
        ),
      );
    });

    test('air obstacle collides standing and passes when ducking', () {
      final standing = example.RunnerGame(seed: 1);
      standing.obstacles
        ..clear()
        ..add(_airAt(standing.player.x + 3));
      for (var i = 0; i < 60 && !standing.gameOver; i++) {
        standing.advance(_tick);
      }
      expect(standing.gameOver, isTrue);

      final ducking = example.RunnerGame(seed: 1);
      ducking.obstacles
        ..clear()
        ..add(_airAt(ducking.player.x + 3));
      ducking.setDucking(true);
      expect(ducking.player.height, example.RunnerGame.duckingHeight);
      expect(
        ducking.player.y,
        closeTo(
          example.RunnerGame.groundY - example.RunnerGame.duckingHeight,
          1e-9,
        ),
      );
      expect(
        ducking.player.y + ducking.player.height,
        closeTo(example.RunnerGame.groundY, 1e-9),
      );
      for (var i = 0; i < 70; i++) {
        ducking.advance(_tick);
      }
      expect(ducking.gameOver, isFalse);
      expect(ducking.obstacles, isEmpty);

      ducking.setDucking(false);
      expect(ducking.player.height, example.RunnerGame.standingHeight);
      expect(
        ducking.player.y,
        closeTo(
          example.RunnerGame.groundY - example.RunnerGame.standingHeight,
          1e-9,
        ),
      );
    });

    test('player is clamped to the ground and the playfield top', () {
      final game = example.RunnerGame(seed: 2);
      game.obstacles.clear();
      for (var i = 0; i < 60; i++) {
        game.obstacles.clear();
        game.advance(_tick);
        expect(
          game.player.bottom,
          lessThanOrEqualTo(example.RunnerGame.groundY + 1e-9),
        );
        expect(game.player.x, example.RunnerGame.playerX);
      }
      expect(
        game.player.y,
        closeTo(
          example.RunnerGame.groundY - example.RunnerGame.standingHeight,
          1e-9,
        ),
      );
      expect(game.onGround, isTrue);

      var minY = game.player.y;
      for (var i = 0; i < 600; i++) {
        game.obstacles.clear();
        if (game.onGround) expect(game.jump(), isTrue);
        game.advance(_tick);
        if (game.player.y < minY) minY = game.player.y;
        expect(game.player.y, greaterThanOrEqualTo(0));
        expect(
          game.player.bottom,
          lessThanOrEqualTo(example.RunnerGame.groundY + 1e-9),
        );
        expect(game.player.x, example.RunnerGame.playerX);
      }
      expect(
        minY,
        lessThan(
          example.RunnerGame.groundY - example.RunnerGame.standingHeight,
        ),
      );

      // The explicit ceiling clamp stops a very fast upward launch.
      final ceiling = example.RunnerGame(seed: 2);
      ceiling.obstacles.clear();
      ceiling.player.y = 0.2;
      ceiling.velocityY = -50;
      ceiling.onGround = false;
      ceiling.advance(_tick);
      expect(ceiling.player.y, 0);
      expect(ceiling.velocityY, 0);
    });

    test('obstacle spawns are deterministic by seed', () {
      final a = example.RunnerGame(seed: 7);
      final b = example.RunnerGame(seed: 7);
      final c = example.RunnerGame(seed: 8);

      void run(example.RunnerGame game, int ticks) {
        for (var i = 0; i < ticks; i++) {
          game.advance(_tick);
        }
      }

      // 240 ticks is 4 seconds (~33 cells): enough for spawns, too early for
      // the first obstacle to reach the player at column 4.
      run(a, 240);
      run(b, 240);
      expect(a.obstacles, isNotEmpty);
      expect(a.gameOver, isFalse);
      expect(a.signature(), b.signature());

      List<String> spawns(example.RunnerGame game) => [
        for (final obstacle in game.obstacles)
          '${obstacle.air}:${obstacle.body.x}:${obstacle.body.y}',
      ];
      expect(spawns(a), equals(spawns(b)));

      run(c, 240);
      expect(spawns(c), isNot(equals(spawns(a))));
    });

    test('spawner emits both obstacle kinds with valid geometry', () {
      final seen = <bool>[];
      for (var seed = 1; seed <= 5; seed++) {
        final game = example.RunnerGame(seed: seed);
        for (var i = 0; i < 900; i++) {
          game.obstacles.clear();
          game.advance(_tick);
          for (final obstacle in game.obstacles) {
            expect(obstacle.body.x, example.RunnerGame.viewColumns);
            if (obstacle.air) {
              expect(obstacle.body.y, example.RunnerGame.airObstacleY);
              expect(obstacle.body.height, example.RunnerGame.airObstacleHeight);
            } else {
              expect(obstacle.body.y, example.RunnerGame.groundObstacleY);
              expect(obstacle.body.height, 1);
            }
            seen.add(obstacle.air);
          }
        }
      }
      expect(seen, contains(false));
      expect(seen, contains(true));
    });

    test('speed ramps with distance and caps at maxSpeed', () {
      expect(example.RunnerGame.speedAt(0), example.RunnerGame.baseSpeed);
      expect(example.RunnerGame.speedAt(1e9), example.RunnerGame.maxSpeed);
      expect(example.RunnerGame.speedAt(1000), example.RunnerGame.maxSpeed);

      final game = example.RunnerGame(seed: 3);
      game.obstacles.clear();
      final startSpeed = game.speed;
      for (var i = 0; i < 600; i++) {
        game.obstacles.clear();
        game.advance(_tick);
      }
      expect(game.distance, greaterThan(80));
      expect(game.score, game.distance.floor());
      expect(game.speed, greaterThan(startSpeed));
      expect(game.speed, lessThanOrEqualTo(example.RunnerGame.maxSpeed));

      game.distance = 1000;
      expect(game.speed, example.RunnerGame.maxSpeed);
      expect(game.score, 1000);
    });

    test('game over freezes the run and restart resets it', () {
      final game = example.RunnerGame(seed: 4);
      game.obstacles
        ..clear()
        ..add(_groundAt(game.player.x));
      game.advance(_tick);
      expect(game.gameOver, isTrue);
      expect(game.distance, greaterThan(0));
      expect(game.jump(), isFalse);

      final frozen = game.signature();
      for (var i = 0; i < 30; i++) {
        expect(game.advance(_tick).steps, 1);
      }
      expect(game.signature(), frozen);

      game.restart();
      expect(game.gameOver, isFalse);
      expect(game.distance, 0);
      expect(game.score, 0);
      expect(game.obstacles, isEmpty);
      expect(game.ducking, isFalse);
      expect(game.onGround, isTrue);
      expect(game.velocityY, 0);
      expect(game.player.x, example.RunnerGame.playerX);
      expect(
        game.player.y,
        closeTo(
          example.RunnerGame.groundY - example.RunnerGame.standingHeight,
          1e-9,
        ),
      );
      expect(game.player.height, example.RunnerGame.standingHeight);
      expect(game.signature(), example.RunnerGame(seed: 4).signature());

      final fresh = example.RunnerGame(seed: 4);
      for (var i = 0; i < 240; i++) {
        game.advance(_tick);
        fresh.advance(_tick);
      }
      expect(game.signature(), fresh.signature());
    });

    test('paints track, player, obstacles, and HUD', () {
      final game = example.RunnerGame(seed: 1);
      final canvas = Canvas(50, 16);
      game.paint(canvas);
      final text = [for (var y = 0; y < 16; y++) _row(canvas, 50, y)]
          .join('\n');
      expect(text, contains('▄')); // ground tiles
      expect(text, contains('▀')); // player head
      expect(text, contains('▒')); // player body
      expect(text, contains('Score: 0'));
      expect(text, contains('Speed: 8.0'));
      expect(text, contains('Jump: space/up'));

      game.obstacles
        ..clear()
        ..add(_groundAt(10))
        ..add(_airAt(14));
      game.paint(canvas);
      final withObstacles = [for (var y = 0; y < 16; y++) _row(canvas, 50, y)]
          .join('\n');
      expect(withObstacles, contains('█')); // ground obstacle
      expect(withObstacles, contains('▓')); // air obstacle

      game.setDucking(true);
      game.paint(canvas);
      final ducked = [for (var y = 0; y < 16; y++) _row(canvas, 50, y)]
          .join('\n');
      expect(ducked, isNot(contains('▀')));
      expect(ducked, contains('▒'));

      game.gameOver = true;
      game.paint(canvas);
      final over = [for (var y = 0; y < 16; y++) _row(canvas, 50, y)]
          .join('\n');
      expect(over, contains('GAME OVER'));

      // A smaller terminal clips the playfield and HUD without crashing.
      game.gameOver = false;
      final small = Canvas(20, 8);
      game.paint(small);
      final smallText = [for (var y = 0; y < 8; y++) _row(small, 20, y)]
          .join('\n');
      expect(smallText, contains('Score:'));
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
