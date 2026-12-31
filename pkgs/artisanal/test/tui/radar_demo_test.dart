import 'package:artisanal/tui.dart';
import 'package:test/test.dart';

import '../../example/tui/radar_demo.dart' as example;

void main() {
  group('radar demo model', () {
    test('seeded targets are deterministic and sweep advances by ticks', () {
      final first = example.RadarModel(seed: 9);
      final second = example.RadarModel(seed: 9);
      expect(first.targets, hasLength(example.RadarModel.defaultTargetCount));
      expect(first.totalTargets, first.targets.length);
      for (var i = 0; i < first.targets.length; i++) {
        final a = first.targets[i];
        final b = second.targets[i];
        expect(a.bearing, b.bearing);
        expect(a.range, b.range);
        expect(a.label, b.label);
        expect(a.brightness, 0);
        expect(a.range, inInclusiveRange(0, 1));
        expect(a.bearing, inInclusiveRange(0, 2 * 3.141592653589793));
      }
      final otherSeed = example.RadarModel(seed: 10);
      expect(
        List.generate(
          first.targets.length,
          (i) => first.targets[i].bearing == otherSeed.targets[i].bearing,
        ).every((same) => same),
        isFalse,
      );

      expect(first.sweepAngle, 0);
      first.advance(const Duration(milliseconds: 16));
      expect(
        first.sweepAngle,
        closeTo(first.sweepRadiansPerSecond * 0.016, 1e-9),
      );
      final swept = first.sweepAngle;
      first.togglePause();
      expect(first.paused, isTrue);
      first.advance(const Duration(seconds: 2));
      expect(first.sweepAngle, swept);
      expect(first.trailBucket(0), first.trailBucket(0));

      final full = example.RadarModel(initialSweepAngle: 0);
      full.advance(full.sweepPeriod);
      expect(full.sweepAngle, closeTo(0, 1e-9));
    });

    test('phosphor trail brightens on pass and decays within bounds', () {
      final model = example.RadarModel(
        seed: 3,
        initialSweepAngle: 0,
        sweepPeriod: const Duration(seconds: 4),
        phosphorTau: const Duration(milliseconds: 500),
      );
      expect(model.trailIntensityAt(0), 0);
      model.advance(const Duration(milliseconds: 16));
      expect(model.trailBucket(0), closeTo(1, 1e-9));
      for (var i = 0; i < model.trailBuckets; i++) {
        expect(model.trailBucket(i), inInclusiveRange(0, 1));
      }
      final justPassedAngle = model.sweepAngle - 0.01;
      final first = model.trailIntensityAt(justPassedAngle);
      expect(first, greaterThan(0.9));
      model.advance(const Duration(milliseconds: 16));
      final second = model.trailIntensityAt(justPassedAngle);
      expect(second, lessThan(first));
      expect(second, inInclusiveRange(0, 1));

      // A full revolution sweeps bucket 0 again and re-brightens it.
      for (var i = 0; i < 250; i++) {
        model.advance(const Duration(milliseconds: 16));
        for (var bucket = 0; bucket < model.trailBuckets; bucket++) {
          expect(model.trailBucket(bucket), inInclusiveRange(0, 1));
        }
      }
      expect(model.trailBucket(0), greaterThan(0.9));
      expect(model.sweepAngle, closeTo(0, 0.1));

      // Paused models do not decay the trail.
      model.togglePause();
      final frozen = model.trailBucket(1);
      model.advance(const Duration(seconds: 1));
      expect(model.trailBucket(1), frozen);
    });

    test('blips brighten when the sweep passes and fade within bounds', () {
      final model = example.RadarModel(
        seed: 11,
        initialSweepAngle: 0,
        sweepPeriod: const Duration(seconds: 4),
        blipFade: const Duration(seconds: 2),
      );
      final target = model.targets.first;
      expect(target.brightness, 0);

      var crossed = false;
      for (var i = 0; i < 300; i++) {
        final before = target.brightness;
        model.advance(const Duration(milliseconds: 16));
        expect(target.brightness, inInclusiveRange(0, 1));
        if (target.brightness > before + 0.05) {
          expect(target.brightness, closeTo(1, 1e-9));
          crossed = true;
          break;
        }
      }
      expect(crossed, isTrue, reason: 'sweep passes every target each turn');

      // Immediately after the pass, brightness decays monotonically to zero.
      var previous = target.brightness;
      for (var i = 0; i < 140; i++) {
        model.advance(const Duration(milliseconds: 16));
        expect(target.brightness, inInclusiveRange(0, 1));
        expect(target.brightness, lessThanOrEqualTo(previous + 1e-9));
        previous = target.brightness;
      }
      expect(target.brightness, 0);

      // The next revolution re-brightens the same target.
      var rehit = false;
      for (var i = 0; i < 200; i++) {
        final before = target.brightness;
        model.advance(const Duration(milliseconds: 16));
        expect(target.brightness, inInclusiveRange(0, 1));
        if (target.brightness > before + 0.05) {
          expect(target.brightness, closeTo(1, 1e-9));
          rehit = true;
          break;
        }
      }
      expect(rehit, isTrue);
    });

    test('pause and label keys update state and quit', () {
      final model = example.RadarModel(seed: 1);
      expect(model.paused, isFalse);
      expect(model.showLabels, isFalse);
      expect(model.handleKey(const KeyMsg(Key(KeyType.space))), isFalse);
      expect(model.paused, isTrue);
      expect(
        model.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x6c]))),
        isFalse,
      );
      expect(model.showLabels, isTrue);
      expect(
        model.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x71]))),
        isTrue,
      );
      expect(
        model.handleKey(
          const KeyMsg(Key(KeyType.runes, runes: [0x63], ctrl: true)),
        ),
        isTrue,
      );
      expect(model.handleKey(const KeyMsg(Key(KeyType.escape))), isTrue);
    });

    test('TEA wrapper forwards frame ticks and keys', () {
      final demo = example.RadarDemoModel();
      demo.update(
        FrameTickMsg(
          time: DateTime(2026),
          frameNumber: 1,
          delta: const Duration(milliseconds: 16),
        ),
      );
      expect(demo.radar.sweepAngle, greaterThan(0));
      demo.update(const KeyMsg(Key(KeyType.space)));
      expect(demo.radar.paused, isTrue);
      final (_, cmd) = demo.update(
        const KeyMsg(Key(KeyType.runes, runes: [0x71])),
      );
      expect(cmd, isNotNull);
      expect(demo.view(), isA<FrameView>());
    });

    test('renders rings, sweep, blips, HUD, and optional labels', () async {
      final model = example.RadarModel(seed: 5, initialSweepAngle: 0.7);
      model.advance(const Duration(milliseconds: 160));
      final demo = example.RadarDemoModel(radar: model);
      for (final size in [(width: 48, height: 14), (width: 24, height: 8)]) {
        final renderer = await _render(
          demo.view(),
          width: size.width,
          height: size.height,
        );
        final text = _screenText(renderer);
        expect(text.trim(), isNotEmpty);
        expect(_countBraille(text), greaterThan(size.width));
        expect(text, contains('RADAR'));
        expect(text, anyOf(contains('space'), contains('q quit')));
        expect(_nonBlankRows(text), greaterThan(size.height ~/ 2));
        renderer.dispose();
      }

      final paused = example.RadarModel(
        seed: 5,
        initialSweepAngle: 0.7,
        paused: true,
      );
      final plainRenderer = await _render(
        example.RadarDemoModel(radar: paused).view(),
        width: 60,
        height: 20,
      );
      final plainText = _screenText(plainRenderer);
      expect(plainText, contains('labels off'));
      plainRenderer.dispose();

      final labelled = example.RadarModel(
        seed: 5,
        initialSweepAngle: 0.7,
        paused: true,
        showLabels: true,
      );
      final labelRenderer = await _render(
        example.RadarDemoModel(radar: labelled).view(),
        width: 60,
        height: 20,
      );
      final labelText = _screenText(labelRenderer);
      expect(labelText, contains('labels on'));
      expect(labelText, isNot(plainText));
      expect(labelText.contains('T1'), isTrue);
      labelRenderer.dispose();
    });
  });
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
