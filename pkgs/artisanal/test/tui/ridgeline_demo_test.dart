import 'package:artisanal/tui.dart';
import 'package:test/test.dart';

import '../../example/tui/ridgeline_demo.dart' as example;

void main() {
  group('ridgeline demo model', () {
    test('catalog constants and pre-populated slices are seeded', () {
      expect(example.RidgelineModel.ridgeCount, 34);
      expect(example.RidgelineModel.slicesPerSecond, 8);
      expect(example.RidgelineModel.sliceIntervalMicros, 125000);
      expect(example.RidgelineModel.shadeBandCount, 14);
      expect(example.RidgelineModel.spikeIntervalSeconds, 9);

      final first = example.RidgelineModel(seed: 42);
      final second = example.RidgelineModel(seed: 42);
      expect(first.sliceCount, example.RidgelineModel.ridgeCount);
      expect(first.slices, hasLength(example.RidgelineModel.ridgeCount));
      expect(first.simTimeSeconds, 0);
      expect(first.slices.first.index, -33);
      expect(first.slices.last.index, 0);
      for (var i = 0; i < first.sliceCount; i++) {
        final a = first.slices[i];
        final b = second.slices[i];
        expect(a.index, b.index);
        expect(a.startTimeSeconds, b.startTimeSeconds);
        expect(a.p50Ms, b.p50Ms);
        expect(a.p99Ms, b.p99Ms);
        expect(a.rps, b.rps);
        expect(a.spikeEnvelope, b.spikeEnvelope);
        expect(a.counts.length, example.RidgelineModel.binCount);
        expect(a.density.length, example.RidgelineModel.binCount);
        expect(
          a.p50Ms,
          inInclusiveRange(0, example.RidgelineModel.maxLatencyMs),
        );
        expect(a.p99Ms, greaterThanOrEqualTo(a.p50Ms));
        expect(
          a.p99Ms,
          inInclusiveRange(0, example.RidgelineModel.maxLatencyMs),
        );
        expect(a.rps, greaterThan(0));
        expect(a.spikeEnvelope, inInclusiveRange(0, 1));
        for (var bin = 0; bin < a.counts.length; bin++) {
          expect(a.counts[bin], greaterThanOrEqualTo(0));
          expect(a.density[bin], inInclusiveRange(0, 1));
          expect(a.density[bin], a.densityAt(bin));
          expect(a.density[bin], b.density[bin]);
        }
      }
      final other = example.RidgelineModel(seed: 43);
      var differs = false;
      for (var i = 0; i < first.sliceCount && !differs; i++) {
        for (var bin = 0; bin < first.slices[i].counts.length; bin++) {
          if (first.slices[i].counts[bin] != other.slices[i].counts[bin]) {
            differs = true;
            break;
          }
        }
      }
      expect(differs, isTrue);
    });

    test('advance generates 8 slices per second and is chunking-invariant', () {
      final model = example.RidgelineModel(seed: 7);
      final initialIndex = model.currentSlice.index;
      model.advance(const Duration(milliseconds: 125));
      expect(model.simTimeSeconds, closeTo(0.125, 1e-12));
      expect(model.currentSlice.index, initialIndex + 1);
      expect(model.sliceCount, example.RidgelineModel.ridgeCount);
      expect(model.slices.first.index, initialIndex + 1 - 33);
      model.advance(const Duration(milliseconds: 250));
      expect(model.currentSlice.index, initialIndex + 3);

      final a = example.RidgelineModel(seed: 11);
      final b = example.RidgelineModel(seed: 11);
      a.advance(const Duration(milliseconds: 500));
      for (var i = 0; i < 10; i++) {
        b.advance(const Duration(milliseconds: 50));
      }
      expect(a.simTimeSeconds, closeTo(b.simTimeSeconds, 1e-12));
      expect(a.currentSlice.index, b.currentSlice.index);
      expect(a.sliceCount, b.sliceCount);
      for (var i = 0; i < a.sliceCount; i++) {
        final sliceA = a.slices[i];
        final sliceB = b.slices[i];
        expect(sliceA.index, sliceB.index);
        expect(sliceA.p50Ms, sliceB.p50Ms);
        expect(sliceA.p99Ms, sliceB.p99Ms);
        expect(sliceA.rps, sliceB.rps);
        for (var bin = 0; bin < sliceA.counts.length; bin += 7) {
          expect(sliceA.counts[bin], closeTo(sliceB.counts[bin], 1e-12));
          expect(sliceA.density[bin], closeTo(sliceB.density[bin], 1e-12));
        }
      }

      final jump = example.RidgelineModel(seed: 11);
      jump.advance(const Duration(seconds: 10));
      expect(jump.currentSlice.index, 80);
      expect(jump.sliceCount, example.RidgelineModel.ridgeCount);
      expect(jump.slices.first.index, 80 - 33);

      final paused = example.RidgelineModel(seed: 7, paused: true);
      final beforeIndex = paused.currentSlice.index;
      final beforeP50 = paused.p50Ms;
      paused.advance(const Duration(seconds: 2));
      expect(paused.currentSlice.index, beforeIndex);
      expect(paused.p50Ms, beforeP50);
      paused.togglePause();
      paused.advance(const Duration(milliseconds: 125));
      expect(paused.currentSlice.index, beforeIndex + 1);
    });

    test('synthetic spike every 9 seconds raises p50, p99, and rps', () {
      final model = example.RidgelineModel(seed: 3);
      expect(model.spikeEnvelopeAt(5.25), closeTo(1, 1e-6));
      expect(model.spikeEnvelopeAt(14.25), closeTo(1, 1e-6));
      expect(model.spikeEnvelopeAt(5.25 + 9), closeTo(1, 1e-6));
      expect(model.spikeEnvelopeAt(7.0), 0);
      expect(model.spikeEnvelopeAt(-1.0), 0);

      final calm = example.RidgelineModel(seed: 3);
      final calmP50 = calm.p50Ms;
      final calmP99 = calm.p99Ms;
      final calmRps = calm.rps;
      expect(calm.currentSlice.spikeEnvelope, 0);

      final spiked = example.RidgelineModel(seed: 3);
      spiked.advance(const Duration(milliseconds: 5250));
      final peakEnvelope = spiked.currentSlice.spikeEnvelope;
      expect(peakEnvelope, greaterThan(0.9));
      expect(spiked.p99Ms, greaterThan(calmP99 + 20));
      expect(spiked.p50Ms, greaterThan(calmP50 + 20));
      expect(spiked.rps, greaterThan(calmRps * 1.2));

      final after = example.RidgelineModel(seed: 3);
      after.advance(const Duration(milliseconds: 6000));
      expect(after.currentSlice.spikeEnvelope, 0);
      expect(after.p99Ms, lessThan(spiked.p99Ms));

      final next = example.RidgelineModel(seed: 3);
      next.advance(const Duration(milliseconds: 5250 + 9000));
      expect(next.currentSlice.spikeEnvelope, closeTo(peakEnvelope, 1e-9));
    });

    test('live p50, p99, and rps match the newest slice counts', () {
      final model = example.RidgelineModel(seed: 5);
      model.advance(const Duration(milliseconds: 750));
      final slice = model.currentSlice;
      expect(model.p50Ms, slice.p50Ms);
      expect(model.p99Ms, slice.p99Ms);
      expect(model.rps, slice.rps);
      var total = 0.0;
      for (final count in slice.counts) {
        total += count;
      }
      expect(
        model.rps,
        closeTo(total / example.RidgelineModel.sliceSeconds, 1e-9),
      );
      expect(model.rps, closeTo(total * 8, 1e-9));
      expect(
        model.p50Ms,
        inInclusiveRange(0, example.RidgelineModel.maxLatencyMs),
      );
      expect(
        model.p99Ms,
        inInclusiveRange(0, example.RidgelineModel.maxLatencyMs),
      );
    });

    test('ridge heights and baselines stay inside the canvas bounds', () {
      final model = example.RidgelineModel(seed: 9);
      model.advance(const Duration(seconds: 4));
      expect(model.sliceCount, example.RidgelineModel.ridgeCount);
      for (final dotHeight in [1, 4, 24, 48, 88, 152]) {
        for (final dotWidth in [1, 16, 48, 96, 160]) {
          final maxLift = model.ridgeMaxLiftDots(dotHeight);
          for (var position = 0; position < model.sliceCount; position++) {
            final baseline = model.ridgeBaselineDot(position, dotHeight);
            expect(baseline, inInclusiveRange(0, dotHeight - 1));
            for (var column = 0; column < dotWidth; column += 5) {
              final density = model.ridgeDensityAt(position, column, dotWidth);
              expect(density, inInclusiveRange(0, 1));
              final lift = model.ridgeLiftDot(
                position,
                column,
                dotWidth,
                dotHeight,
              );
              expect(lift, inInclusiveRange(0, maxLift));
              final top = model.ridgeTopDot(
                position,
                column,
                dotWidth,
                dotHeight,
              );
              expect(top, inInclusiveRange(0, baseline));
              expect(top, inInclusiveRange(0, dotHeight - 1));
            }
          }
        }
      }
      expect(model.ridgeMaxLiftDots(0), 0);
      expect(model.ridgeBaselineDot(0, 0), 0);
      expect(model.ridgeTopDot(0, 0, 1, 1), 0);
    });

    test('pause, speed, and layer keys update state and quit', () {
      final model = example.RidgelineModel(seed: 1);
      expect(model.paused, isFalse);
      expect(model.speedMultiplier, 1);
      expect(model.showFill, isTrue);
      expect(model.handleKey(const KeyMsg(Key(KeyType.space))), isFalse);
      expect(model.paused, isTrue);
      expect(
        model.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x73]))),
        isFalse,
      );
      expect(model.speedMultiplier, 2);
      model.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x73])));
      expect(model.speedMultiplier, 4);
      model.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x73])));
      expect(model.speedMultiplier, 1);
      model.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x6c])));
      expect(model.showFill, isFalse);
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

      final fast = example.RidgelineModel(seed: 1);
      fast.cycleSpeed();
      fast.advance(const Duration(milliseconds: 125));
      expect(fast.simTimeSeconds, closeTo(0.25, 1e-12));
      expect(fast.currentSlice.index, 2);
      fast.cycleSpeed();
      fast.advance(const Duration(milliseconds: 125));
      expect(fast.simTimeSeconds, closeTo(0.75, 1e-12));
      expect(fast.currentSlice.index, 6);

      final demo = example.RidgelineDemoModel();
      demo.update(
        FrameTickMsg(
          time: DateTime(2026),
          frameNumber: 1,
          delta: const Duration(milliseconds: 16),
        ),
      );
      expect(demo.ridgeline.simTimeSeconds, greaterThan(0));
      demo.update(const KeyMsg(Key(KeyType.space)));
      expect(demo.ridgeline.paused, isTrue);
      final (_, cmd) = demo.update(
        const KeyMsg(Key(KeyType.runes, runes: [0x71])),
      );
      expect(cmd, isNotNull);
      expect(demo.view(), isA<FrameView>());
    });

    test(
      'same seed and tick sequence produce the same frame signature',
      () async {
        final a = example.RidgelineModel(seed: 77);
        final b = example.RidgelineModel(seed: 77);
        for (var i = 0; i < 120; i++) {
          final tick = Duration(milliseconds: 16 + (i % 4) * 3);
          a.advance(tick);
          b.advance(tick);
        }
        expect(a.simTimeSeconds, b.simTimeSeconds);
        expect(a.currentSlice.index, b.currentSlice.index);
        expect(a.p50Ms, b.p50Ms);
        expect(a.p99Ms, b.p99Ms);
        expect(a.rps, b.rps);
        final sigA = await _renderSignature(
          example.RidgelineDemoModel(ridgeline: a).view(),
          width: 72,
          height: 24,
        );
        final sigB = await _renderSignature(
          example.RidgelineDemoModel(ridgeline: b).view(),
          width: 72,
          height: 24,
        );
        expect(sigA, sigB);

        final other = example.RidgelineModel(seed: 78);
        for (var i = 0; i < 120; i++) {
          other.advance(Duration(milliseconds: 16 + (i % 4) * 3));
        }
        final sigOther = await _renderSignature(
          example.RidgelineDemoModel(ridgeline: other).view(),
          width: 72,
          height: 24,
        );
        expect(sigOther, isNot(sigA));
      },
    );

    test('renders braille ridgelines and HUD at small sizes', () async {
      final model = example.RidgelineModel(seed: 5);
      model.advance(const Duration(milliseconds: 5250));
      final demo = example.RidgelineDemoModel(ridgeline: model);
      for (final size in [(width: 48, height: 14), (width: 24, height: 8)]) {
        final renderer = await _render(
          demo.view(),
          width: size.width,
          height: size.height,
        );
        final text = _screenText(renderer);
        expect(text.trim(), isNotEmpty);
        expect(_countBraille(text), greaterThan(size.width ~/ 2));
        expect(text, contains('RIDGELINE'));
        expect(text, anyOf(contains('space'), contains('q quit')));
        expect(_nonBlankRows(text), greaterThan(size.height ~/ 2));
        renderer.dispose();
      }
      final wideRenderer = await _render(demo.view(), width: 80, height: 24);
      final wideText = _screenText(wideRenderer);
      expect(wideText, contains('p50'));
      expect(wideText, contains('p99'));
      expect(wideText, contains('rps'));
      expect(wideText, contains('FILL'));
      wideRenderer.dispose();
    });

    test(
      'layer toggle changes rendered cells between fill and outline',
      () async {
        final filled = example.RidgelineModel(seed: 5)
          ..advance(const Duration(milliseconds: 750));
        final outline = example.RidgelineModel(seed: 5)
          ..advance(const Duration(milliseconds: 750));
        outline.toggleLayer();
        expect(outline.showFill, isFalse);
        final filledRenderer = await _render(
          example.RidgelineDemoModel(ridgeline: filled).view(),
          width: 60,
          height: 20,
        );
        final outlineRenderer = await _render(
          example.RidgelineDemoModel(ridgeline: outline).view(),
          width: 60,
          height: 20,
        );
        final filledText = _screenText(filledRenderer);
        final outlineText = _screenText(outlineRenderer);
        expect(outlineText, isNot(filledText));
        expect(outlineText, contains('LINE'));
        expect(_countBraille(outlineText), greaterThan(0));
        expect(_countBraille(outlineText), lessThan(_countBraille(filledText)));
        filledRenderer.dispose();
        outlineRenderer.dispose();
      },
    );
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

Future<String> _renderSignature(
  Object view, {
  required int width,
  required int height,
}) async {
  final renderer = await _render(view, width: width, height: height);
  final signature = _frameSignature(renderer);
  renderer.dispose();
  return signature;
}

String _frameSignature(UltravioletTuiRenderer renderer) {
  final screen = renderer.screenBuffer!;
  final buffer = StringBuffer();
  for (var y = 0; y < screen.height(); y++) {
    for (var x = 0; x < screen.width(); x++) {
      final cell = screen.cellAt(x, y);
      if (cell == null) {
        buffer.write('.');
        continue;
      }
      buffer.write(cell.content);
      buffer.write(cell.renderFingerprint);
    }
    buffer.write('\n');
  }
  return buffer.toString();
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
