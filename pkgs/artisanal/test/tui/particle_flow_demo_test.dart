import 'package:artisanal/tui.dart';
import 'package:test/test.dart';
import 'package:ultraviolet/ultraviolet.dart' hide Key, MouseButton;

import '../../example/tui/particle_flow_demo.dart' as example;

void main() {
  group('fluid demo model', () {
    test('seeded emitters, spawns, and particle bounds are deterministic', () {
      final a = example.FluidModel(seed: 11, autoEmit: false);
      final b = example.FluidModel(seed: 11, autoEmit: false);
      expect(a.emitters, hasLength(3));
      expect(a.emitters.map((e) => e.dyeIndex), <int>[0, 1, 2]);
      expect(a.particleCount, 0);
      expect(a.overwriteCount, 0);
      for (var i = 0; i < a.emitters.length; i++) {
        final ea = a.emitters[i];
        final eb = b.emitters[i];
        expect(ea.x, eb.x);
        expect(ea.y, eb.y);
        expect(ea.x, inInclusiveRange(0, 1));
        expect(ea.y, inInclusiveRange(0, 1));
      }
      final other = example.FluidModel(seed: 99, autoEmit: false);
      var layoutDiffers = false;
      for (var i = 0; i < a.emitters.length; i++) {
        if (a.emitters[i].x != other.emitters[i].x ||
            a.emitters[i].y != other.emitters[i].y) {
          layoutDiffers = true;
        }
      }
      expect(layoutDiffers, isTrue);

      final pa = a.spawnAt(0.5, 0.5, dyeIndex: 1, vx: 0.01, vy: -0.02);
      final pb = b.spawnAt(0.5, 0.5, dyeIndex: 1, vx: 0.01, vy: -0.02);
      expect(a.particleCount, 1);
      expect(pa.dyeIndex, 1);
      expect(pa.life, pb.life);
      expect(
        pa.life,
        inInclusiveRange(
          example.FluidModel.minParticleLife,
          example.FluidModel.maxParticleLife,
        ),
      );
      expect(pa.remaining, 1.0);
      expect(pa.isAlive, isTrue);
      expect(pa.trail.length, 1);
      expect(pa.trail.xAt(0), 0.5);
      expect(pa.trail.yAt(0), 0.5);

      final clamped = a.spawnAt(2.0, -1.0, dyeIndex: -1);
      expect(clamped.x, 1.0);
      expect(clamped.y, 0.0);
      expect(clamped.dyeIndex, 2);
    });

    test('auto emitters release all three dyes on the fixed cadence', () {
      final model = example.FluidModel(
        seed: 7,
        emitInterval: const Duration(milliseconds: 32),
      );
      expect(model.particleCount, 0);
      _step(model, 3);
      expect(model.particleCount, 0);
      _step(model, 1); // 32 ms simulated: one emission per source
      expect(model.particleCount, 3);
      expect(
        model.particles.map((particle) => particle.dyeIndex).toSet(),
        <int>{0, 1, 2},
      );
      _step(model, 160);
      expect(model.particleCount, greaterThan(3));
      expect(
        model.particleCount,
        lessThanOrEqualTo(example.FluidModel.maxParticles),
      );

      final manual = example.FluidModel(seed: 7, autoEmit: false);
      _step(manual, 100);
      expect(manual.particleCount, 0);
    });

    test('ring-buffer pool overwrites the oldest slot at the cap', () {
      final model = example.FluidModel(seed: 23, autoEmit: false);
      model.spawnAt(0.123456, 0.5, dyeIndex: 0);
      for (var i = 0; i < example.FluidModel.maxParticles + 24; i++) {
        model.spawnAt(0.75, 0.25, dyeIndex: 1);
      }
      expect(model.particleCount, example.FluidModel.maxParticles);
      expect(model.spawnCount, example.FluidModel.maxParticles + 25);
      expect(model.overwriteCount, 25);
      final particles = model.particles.toList(growable: false);
      expect(particles, hasLength(example.FluidModel.maxParticles));
      for (final particle in particles) {
        expect(particle.x, 0.75);
        expect(particle.y, 0.25);
        expect(particle.dyeIndex, 1);
      }
      expect(
        () => model.particleAt(example.FluidModel.maxParticles),
        throwsRangeError,
      );
    });

    test('particles wrap, sample trails to the ring cap, and die', () {
      final model = example.FluidModel(seed: 5, autoEmit: false);
      final particle = model.spawnAt(0.3, 0.2, vx: 0.01, vy: -0.01);
      final startX = particle.x;
      final startY = particle.y;
      _step(model, 20);
      expect(particle.age, closeTo(0.16, 1e-9));
      expect(particle.remaining, inInclusiveRange(0, 1));
      expect(particle.isAlive, isTrue);
      expect(
        particle.trail.length,
        1 + 20 ~/ example.FluidModel.trailSampleStride,
      );
      expect(particle.x, isNot(startX));
      expect(particle.y, isNot(startY));
      expect(particle.x, inInclusiveRange(0, 1));
      expect(particle.y, inInclusiveRange(0, 1));

      _step(model, 100);
      expect(particle.trail.length, example.FluidModel.maxTrailPoints);
      expect(particle.x.isFinite, isTrue);
      expect(particle.y.isFinite, isTrue);

      var guard = 0;
      while (model.particleCount > 0 && guard < 1000) {
        _step(model, 1);
        guard++;
        for (var i = 0; i < model.particleCount; i++) {
          final active = model.particleAt(i);
          expect(active.isAlive, isTrue);
          expect(active.remaining, inInclusiveRange(0, 1));
          expect(
            active.trail.length,
            lessThanOrEqualTo(example.FluidModel.maxTrailPoints),
          );
        }
      }
      expect(model.particleCount, 0);
      expect(particle.isAlive, isFalse);
    });

    test('advance caps large deltas, pauses, scales speed, and batches', () {
      final model = example.FluidModel(seed: 1, autoEmit: false);
      model.advance(Duration.zero);
      model.advance(const Duration(milliseconds: -5));
      expect(model.simTime, 0);

      model.advance(const Duration(seconds: 5));
      expect(model.simTime, closeTo(0.096, 1e-9));
      final beforeSubStep = model.simTime;
      model.advance(const Duration(milliseconds: 3));
      expect(model.simTime, beforeSubStep);
      model.advance(const Duration(milliseconds: 5));
      expect(model.simTime, closeTo(beforeSubStep + 0.008, 1e-9));

      model.togglePause();
      expect(model.paused, isTrue);
      final frozen = model.simTime;
      model.advance(const Duration(seconds: 1));
      expect(model.simTime, frozen);
      model.togglePause();
      model.advance(example.FluidModel.fixedStep);
      expect(model.simTime, greaterThan(frozen));

      final fast = example.FluidModel(
        seed: 1,
        autoEmit: false,
        speedLevelIndex: 4,
      );
      expect(fast.speed, 4.0);
      fast.advance(const Duration(seconds: 5));
      expect(fast.simTime, closeTo(0.4, 1e-9));

      final chunked = example.FluidModel(seed: 31);
      final batched = example.FluidModel(seed: 31);
      chunked.advance(const Duration(milliseconds: 80));
      for (var i = 0; i < 5; i++) {
        batched.advance(const Duration(milliseconds: 16));
      }
      expect(chunked.simTime, batched.simTime);
      expect(chunked.particleCount, batched.particleCount);
      expect(chunked.particleCount, greaterThan(0));
      for (var i = 0; i < chunked.particleCount; i++) {
        final a = chunked.particleAt(i);
        final b = batched.particleAt(i);
        expect(a.x, b.x);
        expect(a.y, b.y);
        expect(a.vx, b.vx);
        expect(a.vy, b.vy);
        expect(a.age, b.age);
        expect(a.life, b.life);
        expect(a.dyeIndex, b.dyeIndex);
        expect(a.trail.length, b.trail.length);
      }
    });

    test('field modes and pointer stirs change deterministic trajectories', () {
      final curl = example.FluidModel(
        seed: 5,
        autoEmit: false,
        fieldModeIndex: 0,
      );
      final braid = example.FluidModel(
        seed: 5,
        autoEmit: false,
        fieldModeIndex: 1,
      );
      final shear = example.FluidModel(
        seed: 5,
        autoEmit: false,
        fieldModeIndex: 2,
      );
      final pCurl = curl.spawnAt(0.3, 0.2);
      final pBraid = braid.spawnAt(0.3, 0.2);
      final pShear = shear.spawnAt(0.3, 0.2);
      _step(curl, 25);
      _step(braid, 25);
      _step(shear, 25);
      expect(
        (pCurl.x - pBraid.x).abs() + (pCurl.y - pBraid.y).abs(),
        greaterThan(1e-4),
      );
      expect(
        (pCurl.x - pShear.x).abs() + (pCurl.y - pShear.y).abs(),
        greaterThan(1e-4),
      );

      final still = example.FluidModel(seed: 5, autoEmit: false);
      final stirred = example.FluidModel(seed: 5, autoEmit: false);
      final pStill = still.spawnAt(0.3, 0.2);
      final pStirred = stirred.spawnAt(0.3, 0.2);
      stirred.stirAt(0.32, 0.21);
      expect(stirred.totalStirs, 1);
      expect(stirred.activeStirCount, 1);
      expect(stirred.particleCount, 1 + example.FluidModel.stirSpawnCount);
      _step(still, 20);
      _step(stirred, 20);
      expect(
        (pStill.x - pStirred.x).abs() + (pStill.y - pStirred.y).abs(),
        greaterThan(1e-4),
      );

      for (var i = 0; i < example.FluidModel.maxStirs + 4; i++) {
        stirred.stirAt(0.1 + i * 0.05, 0.5);
      }
      expect(
        stirred.activeStirCount,
        example.FluidModel.maxStirs,
        reason: 'active vortex cap is bounded',
      );
    });

    test('key and mouse host bindings pause, cycle, clear, and stir', () {
      final headless = example.FluidModel(seed: 8, autoEmit: false);
      expect(headless.fieldModeName, 'curl');
      expect(
        headless.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x66]))),
        isFalse,
      );
      expect(headless.fieldModeName, 'braid');
      expect(headless.handleKey(const KeyMsg(Key(KeyType.tab))), isFalse);
      expect(headless.fieldModeName, 'shear');
      expect(
        headless.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x66]))),
        isFalse,
      );
      expect(headless.fieldModeName, 'curl');

      expect(headless.speed, 1.0);
      expect(
        headless.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x2b]))),
        isFalse,
      );
      expect(headless.speed, 2.0);
      expect(
        headless.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x3d]))),
        isFalse,
      );
      expect(headless.speed, 4.0);
      expect(
        headless.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x2d]))),
        isFalse,
      );
      expect(headless.speed, 2.0);
      for (var i = 0; i < 10; i++) {
        headless.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x2d])));
      }
      expect(headless.speed, example.FluidModel.speedLevels.first);
      for (var i = 0; i < 10; i++) {
        headless.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x2b])));
      }
      expect(headless.speed, example.FluidModel.speedLevels.last);

      expect(headless.handleKey(const KeyMsg(Key(KeyType.space))), isFalse);
      expect(headless.paused, isTrue);
      expect(headless.handleKey(const KeyMsg(Key(KeyType.space))), isFalse);
      expect(headless.paused, isFalse);
      headless.stirAt(0.5, 0.5);
      expect(headless.particleCount, greaterThan(0));
      expect(
        headless.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x63]))),
        isFalse,
      );
      expect(headless.particleCount, 0);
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

      final demo = example.FluidDemoModel(
        fluid: example.FluidModel(seed: 8, autoEmit: false),
      );
      demo.update(
        const MouseMsg(
          action: MouseAction.press,
          button: MouseButton.left,
          x: 40,
          y: 12,
        ),
      );
      expect(demo.fluid.totalStirs, 1);
      expect(demo.fluid.particleCount, example.FluidModel.stirSpawnCount);
      demo.update(
        const MouseMsg(
          action: MouseAction.motion,
          button: MouseButton.none,
          x: 42,
          y: 12,
        ),
      );
      expect(demo.fluid.totalStirs, 2);
      demo.update(
        const MouseMsg(
          action: MouseAction.release,
          button: MouseButton.left,
          x: 42,
          y: 12,
        ),
      );
      demo.update(
        const MouseMsg(
          action: MouseAction.motion,
          button: MouseButton.none,
          x: 44,
          y: 12,
        ),
      );
      expect(demo.fluid.totalStirs, 2);
      demo.update(
        const MouseMsg(
          action: MouseAction.press,
          button: MouseButton.right,
          x: 20,
          y: 12,
        ),
      );
      expect(demo.fluid.totalStirs, 2);
      demo.update(
        const MouseMsg(
          action: MouseAction.press,
          button: MouseButton.left,
          x: 20,
          y: 0,
        ),
      );
      expect(demo.fluid.totalStirs, 2, reason: 'HUD row is outside content');

      final before = demo.fluid.simTime;
      demo.update(
        FrameTickMsg(
          time: DateTime(2026),
          frameNumber: 1,
          delta: const Duration(milliseconds: 16),
        ),
      );
      expect(demo.fluid.simTime, greaterThan(before));
      expect(demo.view(), isA<FrameView>());
    });

    test('same seed and events produce the same painted canvas hash', () {
      final a = example.FluidDemoModel(
        fluid: example.FluidModel(
          seed: 42,
          emitInterval: const Duration(milliseconds: 32),
        ),
      );
      final b = example.FluidDemoModel(
        fluid: example.FluidModel(
          seed: 42,
          emitInterval: const Duration(milliseconds: 32),
        ),
      );
      final events = <Msg>[
        for (var i = 0; i < 12; i++)
          FrameTickMsg(
            time: DateTime(2026),
            frameNumber: i,
            delta: const Duration(milliseconds: 16),
          ),
        const KeyMsg(Key(KeyType.runes, runes: [0x66])),
        const MouseMsg(
          action: MouseAction.press,
          button: MouseButton.left,
          x: 38,
          y: 12,
        ),
        const MouseMsg(
          action: MouseAction.motion,
          button: MouseButton.none,
          x: 46,
          y: 15,
        ),
        const MouseMsg(
          action: MouseAction.release,
          button: MouseButton.left,
          x: 46,
          y: 15,
        ),
        const KeyMsg(Key(KeyType.runes, runes: [0x2b])),
        for (var i = 12; i < 30; i++)
          FrameTickMsg(
            time: DateTime(2026),
            frameNumber: i,
            delta: const Duration(milliseconds: 16),
          ),
      ];
      for (final event in events) {
        a.update(event);
        b.update(event);
      }
      expect(a.fluid.simTime, b.fluid.simTime);
      expect(a.fluid.particleCount, b.fluid.particleCount);
      expect(a.fluid.overwriteCount, b.fluid.overwriteCount);
      expect(_paintSignature(a.fluid), _paintSignature(b.fluid));

      final different = example.FluidDemoModel(
        fluid: example.FluidModel(
          seed: 43,
          emitInterval: const Duration(milliseconds: 32),
        ),
      );
      for (final event in events) {
        different.update(event);
      }
      expect(_paintSignature(different.fluid), isNot(_paintSignature(a.fluid)));

      final chunked = example.FluidDemoModel(
        fluid: example.FluidModel(
          seed: 9,
          emitInterval: const Duration(milliseconds: 32),
        ),
      );
      final batched = example.FluidDemoModel(
        fluid: example.FluidModel(
          seed: 9,
          emitInterval: const Duration(milliseconds: 32),
        ),
      );
      chunked.update(
        FrameTickMsg(
          time: DateTime(2026),
          frameNumber: 1,
          delta: const Duration(milliseconds: 80),
        ),
      );
      for (var i = 0; i < 5; i++) {
        batched.update(
          FrameTickMsg(
            time: DateTime(2026),
            frameNumber: i,
            delta: const Duration(milliseconds: 16),
          ),
        );
      }
      expect(_paintSignature(chunked.fluid), _paintSignature(batched.fluid));
    });

    test('renders braille trails, emitters, and HUD at small sizes', () async {
      final model = example.FluidModel(
        seed: 5,
        emitInterval: const Duration(milliseconds: 32),
      );
      _step(model, 120);
      final demo = example.FluidDemoModel(fluid: model);
      for (final size in [(width: 48, height: 14), (width: 24, height: 8)]) {
        final renderer = await _render(
          demo.view(),
          width: size.width,
          height: size.height,
        );
        final text = _screenText(renderer);
        expect(text.trim(), isNotEmpty);
        expect(_countBraille(text), greaterThan(size.width ~/ 2));
        expect(text, contains('FLUID'));
        expect(text, anyOf(contains('space'), contains('q quit')));
        expect(_nonBlankRows(text), greaterThan(size.height ~/ 2));
        renderer.dispose();
      }
    });
  });
}

void _step(example.FluidModel model, int steps) {
  for (var i = 0; i < steps; i++) {
    model.advance(example.FluidModel.fixedStep);
  }
}

int _paintSignature(example.FluidModel model) {
  final screen = ScreenBuffer(80, 24);
  model.paint(screen);
  final signature = _screenSignature(screen);
  screen.dispose();
  return signature;
}

int _screenSignature(ScreenBuffer screen) {
  var hash = 2166136261;
  void mixByte(int value) {
    hash = ((hash ^ (value & 0xFF)) * 16777619) & 0xFFFFFFFF;
  }

  void mixWord(int value) {
    mixByte(value);
    mixByte(value >> 8);
    mixByte(value >> 16);
    mixByte(value >> 24);
  }

  for (var y = 0; y < screen.height(); y++) {
    for (var x = 0; x < screen.width(); x++) {
      final cell = screen.cellAt(x, y);
      if (cell == null) {
        mixWord(0);
        continue;
      }
      for (final rune in cell.content.runes) {
        mixWord(rune);
      }
      mixWord(_colorCode(cell.style.fg));
      mixWord(_colorCode(cell.style.bg));
      mixWord(cell.style.attrs);
    }
  }
  return hash;
}

int _colorCode(UvColor? color) => switch (color) {
  null => 0,
  UvRgb(:final r, :final g, :final b, :final a) =>
    (r << 24) | (g << 16) | (b << 8) | a,
  UvBasic16(:final index, :final bright) =>
    0x10000000 | index | (bright ? 0x100 : 0),
  UvIndexed256(:final index) => 0x20000000 | index,
};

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
