import 'dart:async';
import 'dart:math' as math;

import 'package:artisanal/tui.dart';
import 'package:test/test.dart';

import '../../example/tui/earth_demo.dart' as example;

void main() {
  group('earth demo model', () {
    test('sphere point set is deterministic with land and ocean points', () {
      final first = example.EarthModel(seed: 42, paused: true);
      final second = example.EarthModel(seed: 42, paused: true);
      expect(first.pointCount, 120 * 240);
      expect(first.pointCount, second.pointCount);
      expect(first.landPointCount, second.landPointCount);
      expect(first.landPointCount, greaterThan(first.pointCount ~/ 10));
      expect(first.landPointCount, lessThan(first.pointCount * 3 ~/ 4));
      for (var i = 0; i < first.pointCount; i += 97) {
        final a = first.points[i];
        final b = second.points[i];
        expect(a.x, b.x);
        expect(a.y, b.y);
        expect(a.z, b.z);
        expect(a.land, b.land);
        expect(a.x * a.x + a.y * a.y + a.z * a.z, closeTo(1, 1e-9));
      }
      final other = example.EarthModel(seed: 99, paused: true);
      expect(
        other.landPointCount == first.landPointCount &&
            List.generate(
              first.pointCount,
              (i) => other.points[i].land == first.points[i].land,
            ).every((same) => same),
        isFalse,
      );
    });

    test(
      'orthographic projection centers the near point and culls the back',
      () {
        final model = example.EarthModel(paused: true);
        final center = model.projectLatLon(0, 0);
        expect(center.x, closeTo(0, 1e-9));
        expect(center.y, closeTo(0, 1e-9));
        expect(center.depth, closeTo(1, 1e-9));
        expect(center.visible, isTrue);
        expect(center.illumination, greaterThan(0));

        final back = model.projectLatLon(0, 180);
        expect(back.x, closeTo(0, 1e-9));
        expect(back.y, closeTo(0, 1e-9));
        expect(back.depth, closeTo(-1, 1e-9));
        expect(back.visible, isFalse);
        expect(back.illumination, 0);

        final limb = model.projectLatLon(0, 90);
        expect(limb.depth, closeTo(0, 1e-9));
        expect(limb.visible, isFalse);

        // Terminator shading follows the fixed upper-left front light.
        final lit = model.projectLatLon(30, -30);
        final dark = model.projectLatLon(-45, 150);
        expect(lit.illumination, greaterThan(center.illumination));
        expect(dark.illumination, 0);
        expect(dark.visible, isFalse);
      },
    );

    test('manual rotation pauses auto and rotation is periodic', () {
      final model = example.EarthModel(paused: false);
      expect(model.yaw, 0);
      model.advance(const Duration(seconds: 1));
      expect(
        model.yaw,
        closeTo(example.EarthModel.autoRotateRadiansPerSecond, 1e-9),
      );
      expect(model.yaw, greaterThan(0));

      final beforeArrow = model.yaw;
      expect(model.handleKey(const KeyMsg(Key(KeyType.right))), isFalse);
      expect(model.paused, isTrue);
      final manualYaw = model.yaw;
      expect(
        manualYaw,
        closeTo(beforeArrow + example.EarthModel.manualStepRadians, 1e-9),
      );
      model.advance(const Duration(seconds: 1));
      expect(model.yaw, manualYaw, reason: 'manual rotation pauses auto');

      expect(model.handleKey(const KeyMsg(Key(KeyType.up))), isFalse);
      expect(model.pitch, closeTo(example.EarthModel.manualStepRadians, 1e-9));
      for (var i = 0; i < 30; i++) {
        model.handleKey(const KeyMsg(Key(KeyType.up)));
      }
      expect(model.pitch, closeTo(example.EarthModel.maxPitch, 1e-9));

      expect(model.handleKey(const KeyMsg(Key(KeyType.space))), isFalse);
      expect(model.paused, isFalse);

      final periodic = example.EarthModel(paused: false);
      final start = periodic.projectLatLon(23, 41);
      periodic.advance(
        Duration(
          microseconds: (example.EarthModel.rotationPeriodSeconds * 1000000)
              .round(),
        ),
      );
      expect(periodic.yaw, closeTo(0, 1e-9));
      final after = periodic.projectLatLon(23, 41);
      expect(after.x, closeTo(start.x, 1e-9));
      expect(after.y, closeTo(start.y, 1e-9));
      expect(after.depth, closeTo(start.depth, 1e-9));
      expect(after.illumination, closeTo(start.illumination, 1e-9));
    });

    test('zoom, graticule, and quit keys update state', () {
      final model = example.EarthModel(paused: true);
      expect(model.showGraticule, isFalse);
      model.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x67])));
      expect(model.showGraticule, isTrue);

      final zoom = model.zoom;
      model.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x2b])));
      expect(model.zoom, greaterThan(zoom));
      for (var i = 0; i < 20; i++) {
        model.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x2d])));
      }
      expect(model.zoom, example.EarthModel.minZoom);
      for (var i = 0; i < 30; i++) {
        model.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x3d])));
      }
      expect(model.zoom, example.EarthModel.maxZoom);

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
      final demo = example.EarthDemoModel();
      final yaw = demo.earth.yaw;
      demo.update(
        FrameTickMsg(
          time: DateTime(2026),
          frameNumber: 1,
          delta: const Duration(milliseconds: 16),
        ),
      );
      expect(demo.earth.yaw, isNot(yaw));
      demo.update(const KeyMsg(Key(KeyType.left)));
      expect(demo.earth.paused, isTrue);
      final (_, cmd) = demo.update(
        const KeyMsg(Key(KeyType.runes, runes: [0x71])),
      );
      expect(cmd, isNotNull);
      expect(demo.view(), isA<FrameView>());
    });

    test('demand follows pause state', () {
      final demo = example.EarthDemoModel(earth: example.EarthModel());
      expect(demo, isA<FrameTickModel>());
      expect(demo.wantsFrameTicks, isTrue);
      demo.earth.paused = true;
      expect(demo.wantsFrameTicks, isFalse);
    });

    test(
      'Program delivers ticks from demand despite legacy frameTick: false',
      () async {
        final demo = example.EarthDemoModel();
        final initialYaw = demo.earth.yaw;
        final input = StreamController<List<int>>();
        final firstTick = Completer<FrameTickMsg>();
        final run = runProgram<example.EarthDemoModel>(
          demo,
          legacyOptions: ProgramOptions(
            altScreen: false,
            frameTick: false,
            fps: 120,
            startupProbes: false,
            signalHandlers: false,
            hotReload: false,
            input: input.stream,
            filter: (model, msg) {
              if (msg is FrameTickMsg &&
                  msg.frameNumber >= 2 &&
                  !firstTick.isCompleted) {
                firstTick.complete(msg);
              }
              return msg;
            },
          ),
          host: ProgramHost.backend(EmbeddedTerminalBackend(output: (_) {})),
        );

        final tick = await firstTick.future.timeout(const Duration(seconds: 2));
        expect(tick.frameNumber, greaterThanOrEqualTo(2));
        expect(demo.earth.yaw, isNot(initialYaw));

        input.add([0x71]); // 'q' quits
        await run.timeout(const Duration(seconds: 2));
        await input.close();
      },
    );

    test('renders braille globe and HUD at small sizes', () async {
      final model = example.EarthModel(paused: true, yaw: 0.4, pitch: 0.2);
      final demo = example.EarthDemoModel(earth: model);
      for (final size in [(width: 48, height: 14), (width: 24, height: 8)]) {
        final renderer = await _render(
          demo.view(),
          width: size.width,
          height: size.height,
        );
        final text = _screenText(renderer);
        expect(text.trim(), isNotEmpty);
        expect(_countBraille(text), greaterThan(size.width));
        expect(text, contains('EARTH'));
        expect(text, anyOf(contains('space'), contains('q quit')));
        expect(_nonBlankRows(text), greaterThan(size.height ~/ 2));
        renderer.dispose();
      }
    });

    test('graticule toggle changes rendered globe cells', () async {
      final plain = example.EarthModel(paused: true, yaw: 0.4, pitch: 0.2);
      final grid = example.EarthModel(
        paused: true,
        yaw: 0.4,
        pitch: 0.2,
        showGraticule: true,
      );
      final plainRenderer = await _render(
        example.EarthDemoModel(earth: plain).view(),
        width: 48,
        height: 14,
      );
      final gridRenderer = await _render(
        example.EarthDemoModel(earth: grid).view(),
        width: 48,
        height: 14,
      );
      final plainText = _screenText(plainRenderer);
      final gridText = _screenText(gridRenderer);
      expect(gridText, isNot(plainText));
      expect(
        _countBraille(gridText),
        greaterThanOrEqualTo(_countBraille(plainText)),
      );
      plainRenderer.dispose();
      gridRenderer.dispose();
    });

    test('pitch and yaw remain finite across long rotations', () {
      final model = example.EarthModel(paused: false);
      for (var i = 0; i < 4000; i++) {
        model.advance(const Duration(milliseconds: 16));
      }
      expect(model.yaw.isFinite, isTrue);
      expect(model.yaw, inInclusiveRange(-math.pi, math.pi));
      expect(model.pitch.isFinite, isTrue);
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
