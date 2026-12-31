import 'dart:math' as math;

import 'package:artisanal/tui.dart';
import 'package:test/test.dart';

import '../../example/tui/fireworks_demo.dart' as example;

void main() {
  group('fireworks demo model', () {
    test('launch spawns a rocket and a burst stays within particle bounds', () {
      final model = example.FireworksModel(seed: 11, autoLaunch: false);
      expect(model.rockets, isEmpty);
      expect(model.particles, isEmpty);
      expect(model.launchCount, 0);
      expect(model.burstCount, 0);

      final rocket = model.launchAt(0.5);
      expect(rocket, isNotNull);
      expect(model.rockets, hasLength(1));
      expect(model.launchCount, 1);
      expect(rocket!.x, closeTo(0.5, 1e-12));
      expect(model.launchAt(2.0)!.x, example.FireworksModel.launchXMax);
      expect(model.launchAt(-1.0)!.x, example.FireworksModel.launchXMin);

      model.clear();
      expect(model.rockets, isEmpty);
      expect(model.particles, isEmpty);
      final second = model.launchAt(0.5)!;
      _runUntilBurst(model);
      expect(model.burstCount, 1);
      expect(model.rockets, isEmpty);
      expect(
        model.particles.length,
        inInclusiveRange(
          example.FireworksModel.minBurstParticles,
          example.FireworksModel.maxBurstParticles,
        ),
      );
      for (final particle in model.particles) {
        expect(
          particle.life,
          inInclusiveRange(
            example.FireworksModel.minParticleLife,
            example.FireworksModel.maxParticleLife,
          ),
        );
        expect(particle.remaining, 1.0);
        expect(particle.isAlive, isTrue);
        expect(particle.drag, example.FireworksModel.particleDrag);
        expect(particle.paletteIndex, second.paletteIndex);
      }
    });

    test('active rocket and particle caps hold under sustained launches', () {
      final model = example.FireworksModel(seed: 23, autoLaunch: false);
      for (var i = 0; i < example.FireworksModel.maxRockets; i++) {
        expect(model.launchAt(0.5), isNotNull);
      }
      expect(model.rockets, hasLength(example.FireworksModel.maxRockets));
      expect(model.launchAt(0.5), isNull);
      expect(model.launchCount, example.FireworksModel.maxRockets);

      for (var i = 0; i < 600 && model.rockets.isNotEmpty; i++) {
        model.advance(example.FireworksModel.fixedStep);
        expect(
          model.particles.length,
          lessThanOrEqualTo(example.FireworksModel.maxParticles),
        );
      }
      expect(model.rockets, isEmpty);
      expect(model.burstCount, example.FireworksModel.maxRockets);
      expect(model.particles, hasLength(example.FireworksModel.maxParticles));
      for (final particle in model.particles) {
        expect(particle.isAlive, isTrue);
      }
    });

    test('particles live to their lifetime then leave the list', () {
      final model = example.FireworksModel(seed: 5, autoLaunch: false);
      model.launchAt(0.4);
      _runUntilBurst(model);
      final initial = model.particles.length;
      expect(initial, greaterThan(0));
      final lifetimes = model.particles
          .map((particle) => particle.life)
          .toList(growable: false);
      final minLife = lifetimes.reduce(math.min);
      final maxLife = lifetimes.reduce(math.max);
      final stepSeconds =
          example.FireworksModel.fixedStep.inMicroseconds / 1000000.0;

      var firstDropStep = -1;
      for (var step = 1; step <= 400; step++) {
        model.advance(example.FireworksModel.fixedStep);
        for (final particle in model.particles) {
          expect(particle.remaining, inInclusiveRange(0, 1));
          expect(particle.isAlive, isTrue);
        }
        if (model.particles.length < initial) {
          firstDropStep = step;
          break;
        }
      }
      expect(firstDropStep, greaterThan(0));
      expect(firstDropStep * stepSeconds, greaterThanOrEqualTo(minLife - 1e-9));
      expect((firstDropStep - 1) * stepSeconds, lessThan(minLife));

      final remainingSteps = (maxLife / stepSeconds).ceil() + 2;
      _step(model, remainingSteps);
      expect(model.particles, isEmpty);
      expect(model.rockets, isEmpty);
    });

    test('fixed-step integration is deterministic and applies gravity', () {
      final a = example.FireworksModel(seed: 77, autoLaunch: false);
      final b = example.FireworksModel(seed: 77, autoLaunch: false);
      a.launchAt(0.35);
      b.launchAt(0.35);
      for (var i = 0; i < 500 && a.particles.isEmpty; i++) {
        a.advance(example.FireworksModel.fixedStep);
        b.advance(example.FireworksModel.fixedStep);
      }
      expect(a.particles, isNotEmpty);
      expect(a.particles.length, b.particles.length);
      for (var i = 0; i < a.particles.length; i++) {
        final pa = a.particles[i];
        final pb = b.particles[i];
        expect(pa.x, pb.x);
        expect(pa.y, pb.y);
        expect(pa.vx, pb.vx);
        expect(pa.vy, pb.vy);
        expect(pa.life, pb.life);
        expect(pa.age, pb.age);
        expect(pa.paletteIndex, pb.paletteIndex);
      }

      final particle = a.particles.first;
      final x0 = particle.x;
      final y0 = particle.y;
      final vx0 = particle.vx;
      final vy0 = particle.vy;
      final life = particle.life;
      final dt = example.FireworksModel.fixedStep.inMicroseconds / 1000000.0;
      final damping = math.exp(-particle.drag * dt);
      final expectedVx = vx0 * damping;
      final expectedVy = vy0 * damping - example.FireworksModel.gravity * dt;
      final expectedX = x0 + expectedVx * dt;
      final expectedY = y0 + expectedVy * dt;

      a.advance(example.FireworksModel.fixedStep);
      expect(particle.vx, closeTo(expectedVx, 1e-12));
      expect(particle.vy, closeTo(expectedVy, 1e-12));
      expect(particle.x, closeTo(expectedX, 1e-12));
      expect(particle.y, closeTo(expectedY, 1e-12));
      expect(particle.age, closeTo(dt, 1e-12));
      expect(particle.life, life);

      final chunked = example.FireworksModel(seed: 31, autoLaunch: false);
      final batched = example.FireworksModel(seed: 31, autoLaunch: false);
      chunked.launchAt(0.6);
      batched.launchAt(0.6);
      for (var i = 0; i < 500 && chunked.particles.isEmpty; i++) {
        chunked.advance(example.FireworksModel.fixedStep);
        batched.advance(example.FireworksModel.fixedStep);
      }
      expect(chunked.particles, isNotEmpty);
      chunked.advance(const Duration(milliseconds: 80));
      for (var i = 0; i < 5; i++) {
        batched.advance(const Duration(milliseconds: 16));
      }
      expect(chunked.simTime, batched.simTime);
      expect(chunked.particles.length, batched.particles.length);
      for (var i = 0; i < chunked.particles.length; i++) {
        final pc = chunked.particles[i];
        final pb = batched.particles[i];
        expect(pc.x, closeTo(pb.x, 1e-12));
        expect(pc.y, closeTo(pb.y, 1e-12));
        expect(pc.vx, closeTo(pb.vx, 1e-12));
        expect(pc.vy, closeTo(pb.vy, 1e-12));
        expect(pc.age, closeTo(pb.age, 1e-12));
      }
    });

    test('advance caps large deltas and ignores sub-step time', () {
      final model = example.FireworksModel(seed: 1, autoLaunch: false);
      model.advance(Duration.zero);
      model.advance(const Duration(milliseconds: -5));
      expect(model.simTime, 0);

      model.advance(const Duration(seconds: 5));
      final cappedSeconds =
          example.FireworksModel.maxFrameDelta.inMicroseconds / 1000000.0;
      expect(model.simTime, lessThanOrEqualTo(cappedSeconds));
      expect(model.simTime, closeTo(0.096, 1e-9));

      final before = model.simTime;
      model.advance(const Duration(milliseconds: 3));
      expect(model.simTime, before);
      model.advance(const Duration(milliseconds: 5));
      expect(model.simTime, greaterThan(before));
    });

    test('auto timer launches from the seeded model stream', () {
      final a = example.FireworksModel(
        seed: 12,
        autoLaunchInterval: const Duration(milliseconds: 800),
      );
      final b = example.FireworksModel(
        seed: 12,
        autoLaunchInterval: const Duration(milliseconds: 800),
      );
      expect(a.launchCount, 0);
      _step(a, 100); // 800ms simulated
      _step(b, 100);
      expect(a.launchCount, 1);
      expect(a.rockets, hasLength(1));
      expect(a.rockets.single.x, b.rockets.single.x);
      expect(a.rockets.single.vy, b.rockets.single.vy);
      _step(a, 150);
      _step(b, 150);
      expect(a.launchCount, greaterThanOrEqualTo(2));
      expect(a.launchCount, b.launchCount);

      final manual = example.FireworksModel(seed: 12, autoLaunch: false);
      _step(manual, 300);
      expect(manual.launchCount, 0);
      expect(manual.rockets, isEmpty);
    });

    test('key and mouse host bindings launch, clear, and quit', () {
      final headless = example.FireworksModel(seed: 8, autoLaunch: false);
      expect(headless.handleKey(const KeyMsg(Key(KeyType.space))), isFalse);
      expect(headless.rockets, hasLength(1));
      expect(
        headless.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x63]))),
        isFalse,
      );
      expect(headless.rockets, isEmpty);
      expect(
        headless.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x71]))),
        isTrue,
      );
      expect(
        headless.handleKey(
          const KeyMsg(Key(KeyType.runes, runes: [0x63], ctrl: true)),
        ),
        isTrue,
      );
      expect(headless.handleKey(const KeyMsg(Key(KeyType.escape))), isTrue);

      final demo = example.FireworksDemoModel(
        fireworks: example.FireworksModel(seed: 8, autoLaunch: false),
        viewWidth: 80,
      );
      demo.update(
        const MouseMsg(
          action: MouseAction.press,
          button: MouseButton.left,
          x: 40,
          y: 10,
        ),
      );
      expect(demo.fireworks.rockets, hasLength(1));
      expect(demo.fireworks.rockets.single.x, closeTo(40.5 / 80, 1e-9));
      demo.update(
        const MouseMsg(
          action: MouseAction.press,
          button: MouseButton.right,
          x: 10,
          y: 10,
        ),
      );
      expect(demo.fireworks.rockets, hasLength(1));
      demo.update(const KeyMsg(Key(KeyType.space)));
      expect(demo.fireworks.rockets, hasLength(2));
      final before = demo.fireworks.simTime;
      demo.update(
        FrameTickMsg(
          time: DateTime(2026),
          frameNumber: 1,
          delta: const Duration(milliseconds: 16),
        ),
      );
      expect(demo.fireworks.simTime, greaterThan(before));
      final (_, cmd) = demo.update(
        const KeyMsg(Key(KeyType.runes, runes: [0x71])),
      );
      expect(cmd, isNotNull);
      expect(demo.view(), isA<FrameView>());
    });

    test(
      'renders trails, braille sparks, skyline, and HUD at small sizes',
      () async {
        final model = example.FireworksModel(seed: 5, autoLaunch: false);
        model.launchAt(0.45);
        _runUntilBurst(model);
        _step(model, 90);
        final demo = example.FireworksDemoModel(fireworks: model);
        for (final size in [(width: 48, height: 14), (width: 24, height: 8)]) {
          final renderer = await _render(
            demo.view(),
            width: size.width,
            height: size.height,
          );
          final text = _screenText(renderer);
          expect(text.trim(), isNotEmpty);
          expect(_countBraille(text), greaterThan(size.width ~/ 2));
          expect(text, contains('FIREWORKS'));
          expect(text, anyOf(contains('space'), contains('q quit')));
          expect(_nonBlankRows(text), greaterThan(size.height ~/ 2));
          expect(
            text.runes.where((rune) => rune >= 0x2581 && rune <= 0x2588),
            isNotEmpty,
            reason: 'skyline uses lower block glyphs',
          );
          renderer.dispose();
        }
      },
    );
  });
}

void _runUntilBurst(example.FireworksModel model) {
  for (var i = 0; i < 500 && model.particles.isEmpty; i++) {
    model.advance(example.FireworksModel.fixedStep);
  }
  expect(
    model.particles,
    isNotEmpty,
    reason: 'rocket should reach its apex and burst',
  );
}

void _step(example.FireworksModel model, int steps) {
  for (var i = 0; i < steps; i++) {
    model.advance(example.FireworksModel.fixedStep);
  }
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

int _countBraille(String text) {
  var count = 0;
  for (final rune in text.runes) {
    if (rune >= 0x2800 && rune <= 0x28FF) count++;
  }
  return count;
}

int _nonBlankRows(String text) =>
    text.split('\n').where((line) => line.trim().isNotEmpty).length;
