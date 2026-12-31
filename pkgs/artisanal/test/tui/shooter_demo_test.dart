import 'package:artisanal/tui.dart' show Body, overlaps;
import 'package:test/test.dart';
import 'package:ultraviolet/core.dart' show Canvas;

import '../../example/tui/shooter_demo.dart' as example;

const _tick = Duration(microseconds: 16667);

void _runTicks(example.ShooterGame game, int ticks) {
  var steps = 0;
  for (var i = 0; i < ticks; i++) {
    steps += game.advance(_tick).steps;
  }
  expect(steps, ticks);
}

/// Advances one tick at a time with the arena kept empty so waves and enemies
/// cannot interfere with movement or collision assertions.
void _runQuietTicks(example.ShooterGame game, int ticks) {
  for (var i = 0; i < ticks; i++) {
    game.enemies.clear();
    expect(game.advance(_tick).steps, 1);
  }
}

void main() {
  group('shooter demo', () {
    test('fixed-step determinism: same advance sequence, same signature', () {
      final a = example.ShooterGame(seed: 42);
      final b = example.ShooterGame(seed: 42);
      expect(a.signature(), b.signature());

      a.setInput(1, -1);
      b.setInput(1, -1);
      a.setFiring(true);
      b.setFiring(true);
      const frames = [
        Duration(milliseconds: 16),
        Duration(milliseconds: 17),
        Duration(milliseconds: 33),
        Duration(milliseconds: 8),
        Duration(milliseconds: 50),
        Duration(milliseconds: 16),
      ];
      for (var round = 0; round < 10; round++) {
        for (final frame in frames) {
          a.advance(frame);
          b.advance(frame);
        }
      }
      expect(a.fixed.ticks, greaterThan(0));
      expect(a.fixed.ticks, b.fixed.ticks);
      expect(a.signature(), b.signature());
      expect(
        a.signature(),
        isNot(example.ShooterGame(seed: 42).signature()),
        reason: 'the simulation actually advanced',
      );
    });

    test('projectile kills an enemy and awards score', () {
      final game = example.ShooterGame(seed: 1);
      game.enemies
        ..clear()
        ..add(
          example.Enemy(
            body: Body(
              x: game.player.x + 4,
              y: game.player.y,
              width: 1,
              height: 1,
            ),
          ),
        );
      // Enemies chase the player every tick.
      final enemy = game.enemies.single;
      final startX = enemy.body.x;
      game.advance(_tick);
      expect(enemy.body.x, lessThan(startX));
      expect(enemy.body.y, closeTo(game.player.y, 1e-9));

      game.setInput(1, 0);
      game.setInput(0, 0);
      expect(game.facingX, 1);
      expect(game.facingY, 0);
      expect(game.fire(), isTrue);
      expect(game.fire(), isFalse, reason: 'cooldown blocks a second shot');
      expect(game.projectiles, hasLength(1));

      for (var i = 0; i < 60 && game.score == 0; i++) {
        game.advance(_tick);
      }
      expect(game.score, example.ShooterGame.killScore);
      expect(game.projectiles, isEmpty);
      expect(game.wave, 2, reason: 'clearing the wave spawns the next one');
      expect(
        game.enemies,
        hasLength(example.ShooterGame.enemyCountForWave(2)),
      );
    });

    test('fire cooldown expires after the configured interval', () {
      final game = example.ShooterGame(seed: 3);
      game.enemies.clear();
      expect(game.fire(), isTrue);
      expect(game.fire(), isFalse);
      _runQuietTicks(game, 20);
      expect(game.fire(), isTrue);
    });

    test('enemy contact costs a life and zero lives ends the run', () {
      final game = example.ShooterGame(seed: 5);
      expect(game.lives, example.ShooterGame.initialLives);
      expect(game.gameOver, isFalse);

      void touch() {
        game.enemies
          ..clear()
          ..add(
            example.Enemy(
              body: Body(
                x: game.player.x,
                y: game.player.y,
                width: 1,
                height: 1,
              ),
            ),
          );
        expect(game.advance(_tick).steps, 1);
      }

      touch();
      expect(game.lives, example.ShooterGame.initialLives - 1);
      expect(game.gameOver, isFalse);
      touch();
      expect(game.lives, 1);
      expect(game.gameOver, isFalse);
      touch();
      expect(game.lives, 0);
      expect(game.gameOver, isTrue);

      final frozen = game.signature();
      _runTicks(game, 30);
      expect(game.signature(), frozen);
    });

    test('waves advance and cap the number of enemies', () {
      final game = example.ShooterGame(seed: 9);
      expect(game.wave, 1);
      expect(game.enemies, hasLength(example.ShooterGame.enemyCountForWave(1)));
      expect(example.ShooterGame.enemyCountForWave(1), 3);

      for (var expectedWave = 2; expectedWave <= 10; expectedWave++) {
        game.enemies.clear();
        expect(game.advance(_tick).steps, 1);
        expect(game.wave, expectedWave);
        expect(
          game.enemies,
          hasLength(example.ShooterGame.enemyCountForWave(expectedWave)),
        );
      }
      expect(
        example.ShooterGame.enemyCountForWave(10),
        example.ShooterGame.maxWaveEnemies,
      );
    });

    test('spawns are deterministic by seed and restart resets the spawner', () {
      final a = example.ShooterGame(seed: 7);
      final b = example.ShooterGame(seed: 7);
      final c = example.ShooterGame(seed: 8);
      expect(a.signature(), b.signature());

      List<(double, double)> positions(example.ShooterGame game) => [
        for (final enemy in game.enemies) (enemy.body.x, enemy.body.y),
      ];
      expect(positions(a), equals(positions(b)));
      expect(positions(a), isNot(equals(positions(c))));
      expect(positions(a).toSet(), hasLength(positions(a).length));

      for (final enemy in a.enemies) {
        expect(
          enemy.body.x,
          inInclusiveRange(1, example.ShooterGame.arenaColumns - 2),
        );
        expect(
          enemy.body.y,
          inInclusiveRange(1, example.ShooterGame.arenaRows - 2),
        );
        final dx = (enemy.body.x + 0.5) - (a.player.x + 0.5);
        final dy = (enemy.body.y + 0.5) - (a.player.y + 0.5);
        expect(
          dx * dx + dy * dy,
          greaterThanOrEqualTo(
            example.ShooterGame.spawnMinDistance *
                example.ShooterGame.spawnMinDistance,
          ),
        );
      }
      for (var i = 0; i < a.enemies.length; i++) {
        for (var j = i + 1; j < a.enemies.length; j++) {
          expect(overlaps(a.enemies[i].body, a.enemies[j].body), isFalse);
        }
      }

      a.setInput(1, 0);
      b.setInput(1, 0);
      _runTicks(a, 90);
      _runTicks(b, 90);
      expect(a.signature(), b.signature());

      a.restart();
      expect(a.score, 0);
      expect(a.lives, example.ShooterGame.initialLives);
      expect(a.wave, 1);
      expect(a.gameOver, isFalse);
      expect(a.enemies, hasLength(example.ShooterGame.enemyCountForWave(1)));
      expect(a.player.x, example.ShooterGame.spawnX);
      expect(a.player.y, example.ShooterGame.spawnY);
      expect(a.signature(), example.ShooterGame(seed: 7).signature());
      expect(a.signature(), isNot(b.signature()));
    });

    test('player is clamped inside the arena walls', () {
      final game = example.ShooterGame(seed: 1);
      expect(game.map.columns, example.ShooterGame.arenaColumns);
      expect(game.map.rows, example.ShooterGame.arenaRows);

      game.setInput(-1, 0);
      _runQuietTicks(game, 300);
      expect(game.player.x, closeTo(1, 1e-9));
      expect(game.player.y, closeTo(example.ShooterGame.spawnY, 1e-9));

      game.setInput(1, 0);
      _runQuietTicks(game, 600);
      expect(
        game.player.x,
        closeTo(example.ShooterGame.arenaColumns - 2, 1e-9),
      );

      game.setInput(0, -1);
      _runQuietTicks(game, 600);
      expect(game.player.y, closeTo(1, 1e-9));

      game.setInput(0, 1);
      _runQuietTicks(game, 600);
      expect(
        game.player.y,
        closeTo(example.ShooterGame.arenaRows - 2, 1e-9),
      );

      game.setInput(1, 1);
      expect(game.inputX, closeTo(0.7071067811865476, 1e-12));
      expect(game.inputY, closeTo(0.7071067811865476, 1e-12));
    });

    test('paints arena, entities, bolt, and HUD in screen regions', () {
      final game = example.ShooterGame(seed: 1);
      final canvas = Canvas(50, 18);
      game.paint(canvas);
      final text = [for (var y = 0; y < 18; y++) _row(canvas, 50, y)]
          .join('\n');
      expect(text, contains('█')); // arena walls
      expect(text, contains('▒')); // player highlight
      expect(text, contains('▓')); // player body
      expect(text, contains('▄')); // enemy sprite
      expect(text, contains('Score: 0'));
      expect(text, contains('Lives: 3'));
      expect(text, contains('Wave: 1'));
      expect(text, contains('Fire: space'));

      expect(game.fire(), isTrue);
      _runTicks(game, 5);
      game.paint(canvas);
      expect(canvas.cellAt(24, 6)?.content, '•');
      final fired = [for (var y = 0; y < 18; y++) _row(canvas, 50, y)]
          .join('\n');
      expect(fired, contains('•'));

      game.gameOver = true;
      game.paint(canvas);
      final over = [for (var y = 0; y < 18; y++) _row(canvas, 50, y)]
          .join('\n');
      expect(over, contains('GAME OVER'));

      // A terminal smaller than the arena clips the view without crashing.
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
