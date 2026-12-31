import 'package:artisanal/tui.dart';
import 'package:test/test.dart';
import 'package:ultraviolet/core.dart' show Canvas;

import '../../example/tui/koi_demo.dart' as example;

const _tick = Duration(microseconds: 16667);
const _threeTicks = Duration(microseconds: 50001);

void main() {
  group('koi pond', () {
    test('seeded pond places twelve koi, pellets, and pads in bounds', () {
      final model = example.KoiPond(seed: 7);
      expect(model.fish, hasLength(example.KoiPond.fishCount));
      expect(model.pellets, hasLength(example.KoiPond.initialPellets));
      expect(model.lilyPads, hasLength(3));
      expect(model.ripples, isEmpty);
      expect(model.simTime, 0);
      expect(model.eatenCount, 0);
      expect(model.foodDropCount, 0);

      const low = example.KoiPond.boundsMargin;
      const high = example.KoiPond.pondSize - example.KoiPond.boundsMargin;
      for (final fish in model.fish) {
        expect(fish.x, inInclusiveRange(low, high));
        expect(fish.y, inInclusiveRange(low, high));
        expect(fish.vx.isFinite, isTrue);
        expect(fish.vy.isFinite, isTrue);
        expect(
          fish.speed,
          inInclusiveRange(
            example.KoiPond.minSpeed - 1e-9,
            example.KoiPond.maxSpeed + 1e-9,
          ),
        );
        expect(fish.paletteIndex, greaterThanOrEqualTo(0));
        expect(fish.wanderRate.isFinite, isTrue);
      }
      for (final pellet in model.pellets) {
        expect(pellet.x, inInclusiveRange(low, high));
        expect(pellet.y, inInclusiveRange(low, high));
      }
    });

    test(
      'same seed and events give identical signatures across tick splits',
      () {
        final a = example.KoiPond(seed: 42);
        final b = example.KoiPond(seed: 42);
        expect(a.signature(), b.signature());
        expect(example.KoiPond(seed: 43).signature(), isNot(a.signature()));

        a.feedRandom();
        b.feedRandom();
        a.dropFood(0.25, 0.75);
        b.dropFood(0.25, 0.75);
        expect(a.signature(), b.signature());
        expect(a.foodDropCount, 2);

        for (var i = 0; i < 30; i++) {
          expect(a.advance(_tick).steps, 1);
        }
        for (var i = 0; i < 10; i++) {
          expect(b.advance(_threeTicks).steps, 3);
        }
        expect(a.fixed.ticks, 30);
        expect(b.fixed.ticks, 30);
        expect(a.signature(), b.signature());

        a.dropFood(0.6, 0.4);
        b.dropFood(0.6, 0.4);
        for (var i = 0; i < 30; i++) {
          a.advance(_tick);
        }
        for (var i = 0; i < 10; i++) {
          b.advance(_threeTicks);
        }
        expect(a.fixed.ticks, 60);
        expect(b.fixed.ticks, 60);
        expect(a.signature(), b.signature());
      },
    );

    test('advance caps one huge delta like the fixed-step helper', () {
      final model = example.KoiPond(seed: 3);
      final result = model.advance(const Duration(seconds: 5));
      expect(result.steps, inInclusiveRange(5, 6));
      expect(
        model.simTime,
        lessThanOrEqualTo(
          example.KoiPond.maxFrameDelta.inMicroseconds / 1000000.0 + 1e-9,
        ),
      );
      final unchanged = model.signature();
      expect(model.advance(Duration.zero).steps, 0);
      expect(model.signature(), unchanged);
    });

    test('steering invariants: finite values, bounds, and speed clamps', () {
      final model = example.KoiPond(seed: 99);
      const low = example.KoiPond.boundsMargin;
      const high = example.KoiPond.pondSize - example.KoiPond.boundsMargin;
      for (var step = 0; step < 600; step++) {
        if (step % 37 == 0) model.feedRandom();
        if (step % 53 == 0) model.dropFood(0.1, 0.9);
        model.advance(_tick);
        expect(
          model.pellets.length,
          lessThanOrEqualTo(example.KoiPond.maxPellets),
        );
        expect(
          model.ripples.length,
          lessThanOrEqualTo(example.KoiPond.maxRipples),
        );
        for (final fish in model.fish) {
          expect(fish.x.isFinite, isTrue);
          expect(fish.y.isFinite, isTrue);
          expect(fish.vx.isFinite, isTrue);
          expect(fish.vy.isFinite, isTrue);
          expect(fish.wanderPhase.isFinite, isTrue);
          expect(fish.swimPhase.isFinite, isTrue);
          expect(fish.x, inInclusiveRange(low, high));
          expect(fish.y, inInclusiveRange(low, high));
          expect(
            fish.speed,
            inInclusiveRange(
              example.KoiPond.minSpeed - 1e-6,
              example.KoiPond.maxSpeed + 1e-6,
            ),
          );
        }
        for (final pellet in model.pellets) {
          expect(pellet.x.isFinite, isTrue);
          expect(pellet.y.isFinite, isTrue);
          expect(pellet.age, isNonNegative);
          expect(pellet.age, lessThan(example.KoiPond.pelletLife));
        }
        for (final ripple in model.ripples) {
          expect(ripple.x.isFinite, isTrue);
          expect(ripple.y.isFinite, isTrue);
          expect(ripple.radius.isFinite, isTrue);
          expect(ripple.progress, inInclusiveRange(0, 1));
          expect(ripple.isAlive, isTrue);
        }
      }
    });

    test('dropped food is eaten and ripples expand then expire', () {
      final model = example.KoiPond(seed: 5);
      final fish = model.fish.first;
      final pelletsBefore = model.pellets.length;
      final eatenBefore = model.eatenCount;
      final pellet = model.dropFood(
        fish.x / example.KoiPond.pondSize,
        fish.y / example.KoiPond.pondSize,
      );
      expect(model.pellets.length, pelletsBefore + 1);
      expect(model.foodDropCount, 1);
      expect(model.ripples, isNotEmpty);
      final dropRipple = model.ripples.last;
      expect(dropRipple.radius, closeTo(0, 1e-9));
      expect(pellet.x, closeTo(fish.x, 1e-9));
      expect(pellet.y, closeTo(fish.y, 1e-9));

      model.advance(_tick);
      expect(model.eatenCount, greaterThan(eatenBefore));
      expect(model.pellets.contains(pellet), isFalse);
      expect(dropRipple.age, greaterThan(0));
      final firstRadius = dropRipple.radius;
      for (var i = 0; i < 5; i++) {
        model.advance(_tick);
      }
      expect(dropRipple.radius, greaterThan(firstRadius));
      expect(model.ripples, contains(dropRipple));

      for (var i = 0; i < 110; i++) {
        model.advance(_tick);
      }
      expect(model.ripples, isNot(contains(dropRipple)));
      for (final ripple in model.ripples) {
        expect(ripple.isAlive, isTrue);
      }
    });

    test('key host closes on q/esc/ctrl+c and space feeds', () {
      final model = example.KoiPond(seed: 8);
      final before = model.pellets.length;
      expect(model.handleKey(const KeyMsg(Key(KeyType.space))), isFalse);
      expect(model.pellets.length, before + 1);
      expect(model.ripples, isNotEmpty);
      expect(
        model.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x71]))),
        isTrue,
      );
      expect(model.handleKey(const KeyMsg(Key(KeyType.escape))), isTrue);
      expect(
        model.handleKey(
          const KeyMsg(Key(KeyType.runes, runes: [0x63], ctrl: true)),
        ),
        isTrue,
      );
    });

    test('TEA wrapper advances, feeds on click, and quits', () {
      final pond = example.KoiPond(seed: 8);
      final demo = example.KoiDemoModel(pond: pond);
      expect(demo.init(), isNull);
      expect(demo.view(), isA<FrameView>());

      demo.update(const KeyMsg(Key(KeyType.space)));
      final pelletsAfterSpace = pond.pellets.length;
      expect(pelletsAfterSpace, example.KoiPond.initialPellets + 1);

      final area = example.koiPondArea(Canvas(80, 24).bounds());
      expect(area.isEmpty, isFalse);
      expect(area.width, 2 * area.height);
      final cx = area.minX + area.width ~/ 2;
      final cy = area.minY + area.height ~/ 2;
      demo.update(
        MouseMsg(
          action: MouseAction.press,
          button: MouseButton.left,
          x: cx,
          y: cy,
        ),
      );
      expect(pond.pellets.length, pelletsAfterSpace + 1);
      expect(pond.foodDropCount, 2);

      demo.update(
        const MouseMsg(
          action: MouseAction.press,
          button: MouseButton.left,
          x: 0,
          y: 0,
        ),
      );
      expect(pond.pellets.length, pelletsAfterSpace + 1);

      final before = pond.simTime;
      demo.update(
        FrameTickMsg(
          time: DateTime(2026),
          frameNumber: 1,
          delta: const Duration(milliseconds: 17),
        ),
      );
      expect(pond.simTime, greaterThan(before));

      final (_, cmd) = demo.update(
        const KeyMsg(Key(KeyType.runes, runes: [0x71])),
      );
      expect(cmd, isNotNull);
    });

    test('TEA frame view renders pond and HUD through the renderer', () async {
      final pond = example.KoiPond(seed: 7);
      pond.dropFood(0.5, 0.5);
      final demo = example.KoiDemoModel(pond: pond);
      for (final size in [(width: 60, height: 20), (width: 24, height: 8)]) {
        final renderer = await _render(
          demo.view(),
          width: size.width,
          height: size.height,
        );
        final text = _screenText(renderer);
        expect(text.trim(), isNotEmpty);
        expect(text, contains('KOI'));
        expect(_countChar(text, '▀'), greaterThan(20));
        renderer.dispose();
      }
    });

    test(
      'renders water blocks, HUD, and distinct fish styles at small sizes',
      () {
        final model = example.KoiPond(seed: 7);
        model.dropFood(0.5, 0.5);
        final canvas = Canvas(80, 24);
        model.paint(canvas);
        final text = _rows(canvas, 80, 24);
        expect(text, contains('KOI'));
        expect(text, contains('space food'));
        expect(text, contains('q quit'));
        expect(_countChar(text, '▀'), greaterThan(100));

        final bgColors = <Object?>{};
        for (var y = 0; y < 24; y++) {
          for (var x = 0; x < 80; x++) {
            final cell = canvas.cellAt(x, y);
            if (cell != null && cell.content == '▀') {
              bgColors.add(cell.style.bg);
              bgColors.add(cell.style.fg);
            }
          }
        }
        expect(bgColors.length, greaterThan(4));

        for (final size in [(width: 40, height: 12), (width: 20, height: 6)]) {
          final small = Canvas(size.width, size.height);
          model.paint(small);
          final smallText = _rows(small, size.width, size.height);
          expect(smallText.trim(), isNotEmpty);
          expect(_countChar(smallText, '▀'), greaterThan(10));
        }
        final tiny = Canvas(4, 2);
        model.paint(tiny);
        expect(_rows(tiny, 4, 2).trim(), isNotEmpty);
      },
    );
  });
}

String _rows(Canvas canvas, int width, int height) {
  final buffer = StringBuffer();
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      buffer.write(canvas.cellAt(x, y)?.content ?? ' ');
    }
    if (y < height - 1) buffer.write('\n');
  }
  return buffer.toString();
}

int _countChar(String text, String char) {
  var count = 0;
  for (final rune in text.runes) {
    if (String.fromCharCode(rune) == char) count++;
  }
  return count;
}

Future<UltravioletTuiRenderer> _render(
  Object view, {
  required int width,
  required int height,
}) async {
  final terminal = StringTerminal(terminalWidth: width, terminalHeight: height);
  final renderer = UltravioletTuiRenderer(
    terminal: terminal,
    options: const TuiRendererOptions(altScreen: false),
  );
  renderer.render(view);
  await renderer.flush();
  return renderer;
}

String _screenText(UltravioletTuiRenderer renderer) {
  final screen = renderer.screenBuffer!;
  final lines = <String>[];
  for (var y = 0; y < screen.height(); y++) {
    final line = StringBuffer();
    for (var x = 0; x < screen.width(); x++) {
      line.write(screen.cellAt(x, y)?.content ?? ' ');
    }
    lines.add(line.toString());
  }
  return lines.join('\n');
}
