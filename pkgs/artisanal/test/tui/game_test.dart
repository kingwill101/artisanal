import 'package:artisanal/tui.dart';
import 'package:test/test.dart';
import 'package:ultraviolet/core.dart' show Tile, Tilemap;

Tilemap _walls(List<String> rows) =>
    Tilemap(rows, tiles: const {'#': Tile(solid: true)});

void main() {
  group('Camera', () {
    final map = Tilemap(const [
      '..........',
      '..........',
      '..........',
      '..........',
      '..........',
      '..........',
      '..........',
      '..........',
      '..........',
      '..........',
    ]);

    test('centres a target and clamps to map bounds', () {
      final camera = Camera();
      camera.follow(5, 5, 4, 4, map);
      expect(camera.x, 3);
      expect(camera.y, 3);

      camera.follow(0, 0, 4, 4, map);
      expect(camera.x, 0);
      expect(camera.y, 0);

      camera.follow(99, 99, 4, 4, map);
      expect(camera.x, 6);
      expect(camera.y, 6);
    });

    test('rounds fractional targets and pins a view larger than the map', () {
      final camera = Camera();
      camera.follow(2.5, 3.5, 4, 4, map);
      expect(camera.x, 1);
      expect(camera.y, 2);

      camera.follow(4, 4, 20, 20, map);
      expect(camera.x, 0);
      expect(camera.y, 0);
    });

    test('ignores non-finite targets', () {
      final camera = Camera(x: 2, y: 3);
      camera.follow(double.nan, 1, 4, 4, map);
      expect(camera.x, 2);
      expect(camera.y, 3);
      camera.follow(1, double.infinity, 4, 4, map);
      expect(camera.x, 2);
      expect(camera.y, 3);
    });
  });

  group('FixedStep', () {
    test('runs fixed ticks and exposes interpolation alpha', () {
      final ticks = <double>[];
      final fixed = FixedStep((seconds) => ticks.add(seconds), rate: 100);
      expect(fixed.rate, 100);
      expect(fixed.stepSeconds, closeTo(0.01, 1e-12));
      expect(fixed.maxCatchUpMs, 250);
      expect(fixed.alpha, 0);
      expect(fixed.ticks, 0);

      final first = fixed.advance(const Duration(milliseconds: 35));
      expect(first.steps, 3);
      expect(first.alpha, closeTo(0.5, 1e-12));
      expect(fixed.alpha, closeTo(0.5, 1e-12));
      expect(fixed.ticks, 3);
      expect(ticks.length, 3);
      for (final seconds in ticks) {
        expect(seconds, closeTo(0.01, 1e-12));
      }

      final second = fixed.advance(const Duration(milliseconds: 5));
      expect(second.steps, 1);
      expect(second.alpha, closeTo(0, 1e-12));
      expect(fixed.ticks, 4);
    });

    test('caps catch-up per advance', () {
      var ran = 0;
      final fixed = FixedStep((_) => ran++, rate: 100);
      final result = fixed.advance(const Duration(seconds: 10));
      expect(result.steps, 25); // 250 ms default cap at 10 ms steps
      expect(ran, 25);
      expect(result.alpha, closeTo(0, 1e-12));

      // Dropped time is not carried over to the next call.
      final next = fixed.advance(const Duration(milliseconds: 10));
      expect(next.steps, 1);
      expect(fixed.ticks, 26);

      var tightRan = 0;
      final tight = FixedStep(
        (_) => tightRan++,
        rate: 100,
        maxCatchUp: const Duration(milliseconds: 50),
      );
      expect(tight.maxCatchUpMs, 50);
      expect(tight.advance(const Duration(seconds: 5)).steps, 5);
      expect(tightRan, 5);

      // Default 60 Hz cap: a 5 second stall runs far fewer than 300 ticks.
      var stallTicks = 0;
      final stalled = FixedStep((_) => stallTicks++);
      stalled.advance(const Duration(seconds: 5));
      expect(stallTicks, inInclusiveRange(14, 15));
      expect(stallTicks * stalled.stepSeconds, lessThanOrEqualTo(0.25 + 1e-9));
    });

    test('interpolates between ticks with lerp and alpha', () {
      final fixed = FixedStep((_) {}, rate: 100);
      final result = fixed.advance(const Duration(milliseconds: 25));
      expect(result.steps, 2);
      expect(result.alpha, closeTo(0.5, 1e-12));
      expect(lerp(10, 20, result.alpha), closeTo(15, 1e-9));
    });

    test('is deterministic across identical advance sequences', () {
      ({List<int> steps, List<double> alphas, double value}) run() {
        final steps = <int>[];
        final alphas = <double>[];
        var value = 0.0;
        final fixed = FixedStep((seconds) {
          value += 20 * seconds;
        }, rate: 120);
        for (var frame = 0; frame < 60; frame++) {
          final result = fixed.advance(const Duration(microseconds: 16667));
          steps.add(result.steps);
          alphas.add(result.alpha);
        }
        return (steps: steps, alphas: alphas, value: value);
      }

      final first = run();
      final second = run();
      expect(first.steps, second.steps);
      expect(first.alphas, second.alphas);
      expect(first.steps.fold<int>(0, (a, b) => a + b), greaterThan(100));
      // 60 frames of 16.667 ms at 120 Hz is about one second of simulation,
      // and 20 cells/s over that span lands at 20 cells.
      expect(first.value, closeTo(20, 0.25));
    });

    test('reset drops pending time and sanitizes options', () {
      var ticks = 0;
      final fixed = FixedStep((_) => ticks++, rate: 0);
      expect(fixed.rate, 60);
      expect(FixedStep((_) {}, rate: 5000).rate, 1000);
      expect(
        FixedStep(
          (_) {},
          maxCatchUp: const Duration(milliseconds: -5),
        ).maxCatchUpMs,
        250,
      );
      expect(fixed.advance(const Duration(milliseconds: -100)).steps, 0);
      expect(fixed.advance(Duration.zero).steps, 0);
      expect(ticks, 0);

      final partial = FixedStep((_) => ticks++, rate: 100);
      expect(partial.advance(const Duration(milliseconds: 25)).steps, 2);
      expect(partial.alpha, closeTo(0.5, 1e-12));
      expect(partial.ticks, 2);
      partial.reset();
      expect(partial.alpha, 0);
      expect(partial.ticks, 2, reason: 'reset keeps the running total');
      final after = partial.advance(const Duration(milliseconds: 5));
      expect(after.steps, 0);
      expect(after.alpha, closeTo(0.5, 1e-12));
    });
  });

  group('moveBody', () {
    test('resolves x then y and stops flush against walls', () {
      final map = _walls(const [
        '########',
        '#......#',
        '#......#',
        '########',
      ]);
      final body = Body(x: 2, y: 1, width: 1, height: 1);

      expect(moveBody(map, body, 10, 0), Hit.right);
      expect(body.x, 6);
      expect(body.y, 1);

      expect(moveBody(map, body, -10, 0), Hit.left);
      expect(body.x, 1);

      expect(moveBody(map, body, 0, 10), Hit.bottom);
      expect(body.y, 2);

      expect(moveBody(map, body, 0, -10), Hit.top);
      expect(body.y, 1);
    });

    test('slides along a wall when moving diagonally', () {
      final map = _walls(const ['#####', '#...#', '#...#', '#####']);
      final body = Body(x: 2, y: 1, width: 1, height: 1);
      final hit = moveBody(map, body, 5, 1);
      expect(hit, Hit.right);
      expect(body.x, 3);
      expect(body.y, 2);
      expect(hit & Hit.bottom, 0);
    });

    test('caps sub-steps so fast bodies cannot tunnel through walls', () {
      final map = _walls(const ['#########', '#...#...#', '#########']);
      final body = Body(x: 1, y: 1, width: 1, height: 1);
      final hit = moveBody(map, body, 100, 0);
      expect(hit, Hit.right);
      expect(body.x, 3);
      expect(body.y, 1);
    });

    test('stops fractional bodies flush against tiles', () {
      final map = _walls(const ['#####', '#...#', '#####']);
      final body = Body(x: 1, y: 1, width: 0.5, height: 0.5);
      final hit = moveBody(map, body, 5, 0);
      expect(hit, Hit.right);
      expect(body.x, 3.5);
      expect(body.y, 1);
    });

    test('treats outside the map as solid', () {
      final map = _walls(const ['...', '...']);
      final body = Body(x: 1, y: 0, width: 1, height: 1);
      final hit = moveBody(map, body, 5, 0);
      expect(hit, Hit.right);
      expect(body.x, 2);
      final down = moveBody(map, body, 0, 5);
      expect(down, Hit.bottom);
      expect(body.y, 1);
    });

    test('ignores non-finite bodies and axes, and passes zero-size boxes', () {
      final map = _walls(const ['...', '...', '...']);
      final body = Body(x: 1, y: 1, width: 1, height: 1);
      expect(moveBody(map, body, double.nan, 0), 0);
      expect(body.x, 1);
      expect(body.y, 1);
      // X finishes, non-finite Y is skipped, as in the reference loop.
      expect(moveBody(map, body, 1, double.infinity), 0);
      expect(body.x, 2);
      expect(body.y, 1);

      final bad = Body(x: double.nan, y: 0, width: 1, height: 1);
      expect(moveBody(map, bad, 1, 1), 0);
      expect(bad.x.isNaN, isTrue);
      expect(bad.y, 0);

      final wall = _walls(const ['###', '###']);
      final empty = Body(x: 0, y: 0, width: 0, height: 0);
      expect(moveBody(wall, empty, 2, 0), 0);
      expect(empty.x, 2);
    });
  });

  group('overlaps / touches / lerp', () {
    test('overlaps is strict and ignores edge-touching boxes', () {
      final a = Body(x: 1, y: 1, width: 2, height: 2);
      expect(overlaps(a, Body(x: 2, y: 1.5, width: 2, height: 1)), isTrue);
      expect(overlaps(a, Body(x: 3, y: 1, width: 2, height: 2)), isFalse);
      expect(overlaps(a, Body(x: 1, y: 3, width: 2, height: 1)), isFalse);
      expect(overlaps(a, Body(x: 3.1, y: 1, width: 1, height: 1)), isFalse);
    });

    test('touches matches tile keys under fractional boxes', () {
      final map = Tilemap(
        const ['####', '#*.#', '####'],
        tiles: const {'#': Tile(solid: true)},
      );
      expect(touches(map, Body(x: 1, y: 1, width: 1, height: 1), '*'), isTrue);
      expect(
        touches(map, Body(x: 1.25, y: 1.25, width: 0.5, height: 0.5), '*'),
        isTrue,
      );
      final floor = Body(x: 2, y: 1, width: 1, height: 1);
      expect(touches(map, floor, '*'), isFalse);
      expect(touches(map, floor, '.'), isTrue);
      expect(touches(map, floor, '#'), isFalse);

      // An edge exactly on a cell boundary does not reach the next cell.
      final edge = Body(x: 0, y: 1, width: 1, height: 1);
      expect(touches(map, edge, '*'), isFalse);
      expect(touches(map, edge, '#'), isTrue);

      // An empty key matches outside the map (`tileAt` reports '' there).
      expect(
        touches(map, Body(x: -0.5, y: 1, width: 1, height: 1), ''),
        isTrue,
      );
      expect(touches(map, floor, ''), isFalse);
      expect(
        touches(map, Body(x: double.nan, y: 0, width: 1, height: 1), '*'),
        isFalse,
      );
    });

    test('lerp interpolates linearly without clipping amount', () {
      expect(lerp(0, 10, 0.25), 2.5);
      expect(lerp(-5, 5, 0.5), 0);
      expect(lerp(2, 4, 2), 6);
    });
  });
}
