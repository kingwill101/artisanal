import 'dart:math' as math;

import 'package:artisanal/tui.dart';
import 'package:test/test.dart';

import '../../example/tui/globe_demo.dart' as example;

void main() {
  group('globe demo model', () {
    test('10 degree land bands, cities, routes, and samples are seeded', () {
      final first = example.GlobeModel(seed: 42, paused: true);
      final second = example.GlobeModel(seed: 42, paused: true);
      expect(example.GlobeModel.latBandCount, 18);
      expect(example.GlobeModel.lonBandCount, 36);
      expect(example.GlobeModel.bandDegrees, 10);
      expect(example.GlobeModel.latBandCount * 10, 180);
      expect(example.GlobeModel.lonBandCount * 10, 360);
      expect(first.seed, 42);
      expect(first.landBandCount, second.landBandCount);
      expect(first.landBandCount, greaterThan(18 * 36 ~/ 10));
      expect(first.landBandCount, lessThan(18 * 36 * 3 ~/ 4));

      const totalBands =
          example.GlobeModel.latBandCount * example.GlobeModel.lonBandCount;
      expect(totalBands, 648);
      expect(first.landBandCount, lessThan(totalBands));
      var differingBands = 0;
      final other = example.GlobeModel(seed: 99, paused: true);
      for (
        var latBand = 0;
        latBand < example.GlobeModel.latBandCount;
        latBand++
      ) {
        final lat = -90 + (latBand + 0.5) * example.GlobeModel.bandDegrees;
        for (
          var lonBand = 0;
          lonBand < example.GlobeModel.lonBandCount;
          lonBand++
        ) {
          final lon = -180 + (lonBand + 0.5) * example.GlobeModel.bandDegrees;
          final land = first.isLandBand(latBand, lonBand);
          expect(land, first.landAtLatLon(lat, lon));
          expect(land, second.isLandBand(latBand, lonBand));
          if (other.isLandBand(latBand, lonBand) != land) differingBands++;
        }
      }
      expect(differingBands, greaterThan(0));
      expect(first.isLandBand(5, 36), first.isLandBand(5, 0));
      expect(first.isLandBand(5, -1), first.isLandBand(5, 35));
      expect(first.isLandBand(-1, 0), isFalse);
      expect(first.isLandBand(example.GlobeModel.latBandCount, 0), isFalse);

      expect(first.cities, hasLength(example.GlobeModel.cityCount));
      expect(
        first.cities.map((city) => city.label).toList(),
        example.GlobeModel.cityLabels,
      );
      expect(
        first.cities.map((city) => city.label).toSet(),
        hasLength(example.GlobeModel.cityCount),
      );
      for (final city in first.cities) {
        expect(city.label, hasLength(3));
        expect(city.latitudeDeg, inInclusiveRange(-90, 90));
        expect(city.longitudeDeg, inInclusiveRange(-180, 180));
        expect(first.landAtLatLon(city.latitudeDeg, city.longitudeDeg), isTrue);
      }

      expect(first.routes, hasLength(example.GlobeModel.routeCount));
      for (var i = 0; i < first.routes.length; i++) {
        final route = first.routes[i];
        expect(route.from.label, first.cities[i].label);
        expect(
          route.to.label,
          first.cities[(i + 1) % first.cities.length].label,
        );
        expect(route.phase, inInclusiveRange(0, 1));
        expect(route.phase, lessThan(1));
        expect(route.label, '${route.from.label}>${route.to.label}');
      }

      expect(first.sampleCount, 120 * 240);
      expect(first.sampleCount, second.sampleCount);
      expect(first.landSampleCount, second.landSampleCount);
      expect(first.landSampleCount, greaterThan(0));
      expect(first.landSampleCount, lessThan(first.sampleCount));
      for (var i = 0; i < first.sampleCount; i += 193) {
        final a = first.samples[i];
        final b = second.samples[i];
        expect(a.x, b.x);
        expect(a.y, b.y);
        expect(a.z, b.z);
        expect(a.land, b.land);
        expect(a.x * a.x + a.y * a.y + a.z * a.z, closeTo(1, 1e-9));
      }
      // Samples inherit their 10 degree band's land flag.
      for (var i = 0; i < first.sampleCount; i += 101) {
        final sample = first.samples[i];
        final lat = math.asin(sample.y) * 180 / math.pi;
        final lon = math.atan2(sample.x, sample.z) * 180 / math.pi;
        expect(first.landAtLatLon(lat, lon), sample.land);
      }
    });

    test(
      'orthographic projection centers the near point and culls the back',
      () {
        final model = example.GlobeModel(paused: true);
        final center = model.projectLatLon(0, 0);
        expect(center.x, closeTo(0, 1e-9));
        expect(center.y, closeTo(0, 1e-9));
        expect(center.depth, closeTo(1, 1e-9));
        expect(center.visible, isTrue);

        final back = model.projectLatLon(0, 180);
        expect(back.x, closeTo(0, 1e-9));
        expect(back.y, closeTo(0, 1e-9));
        expect(back.depth, closeTo(-1, 1e-9));
        expect(back.visible, isFalse);

        final limb = model.projectLatLon(0, 90);
        expect(limb.depth, closeTo(0, 1e-9));
        expect(limb.visible, isFalse);

        for (final city in model.cities) {
          final projected = model.projectLatLon(
            city.latitudeDeg,
            city.longitudeDeg,
          );
          expect(projected.x.isFinite, isTrue);
          expect(projected.y.isFinite, isTrue);
          expect(projected.depth, inInclusiveRange(-1, 1));
        }
      },
    );

    test('rotation pauses on manual input and is periodic with ticks', () {
      final model = example.GlobeModel(paused: false);
      expect(model.yaw, 0);
      final progressStart = model.routeProgress(0);
      model.advance(const Duration(seconds: 1));
      expect(
        model.yaw,
        closeTo(example.GlobeModel.autoRotateRadiansPerSecond, 1e-9),
      );
      expect(model.simTimeSeconds, closeTo(1, 1e-9));
      expect(model.routeProgress(0), isNot(progressStart));

      final beforeArrow = model.yaw;
      expect(model.handleKey(const KeyMsg(Key(KeyType.right))), isFalse);
      expect(model.paused, isTrue);
      expect(
        model.yaw,
        closeTo(beforeArrow + example.GlobeModel.manualStepRadians, 1e-9),
      );
      final frozenTime = model.simTimeSeconds;
      final frozenProgress = model.routeProgress(0);
      model.advance(const Duration(seconds: 1));
      expect(model.simTimeSeconds, frozenTime);
      expect(model.routeProgress(0), frozenProgress);

      for (var i = 0; i < 30; i++) {
        model.handleKey(const KeyMsg(Key(KeyType.up)));
      }
      expect(model.pitch, closeTo(example.GlobeModel.maxPitch, 1e-9));
      expect(model.handleKey(const KeyMsg(Key(KeyType.space))), isFalse);
      expect(model.paused, isFalse);

      expect(model.showLabels, isFalse);
      expect(
        model.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x6c]))),
        isFalse,
      );
      expect(model.showLabels, isTrue);

      final periodic = example.GlobeModel(paused: false);
      final start = periodic.projectLatLon(23, 41);
      periodic.advance(
        Duration(
          microseconds: (example.GlobeModel.rotationPeriodSeconds * 1000000)
              .round(),
        ),
      );
      expect(periodic.yaw, closeTo(0, 1e-9));
      final after = periodic.projectLatLon(23, 41);
      expect(after.x, closeTo(start.x, 1e-9));
      expect(after.y, closeTo(start.y, 1e-9));
      expect(after.depth, closeTo(start.depth, 1e-9));

      final routeModel = example.GlobeModel(seed: 5, paused: false);
      final routeStart = routeModel.routeProgress(0);
      routeModel.advance(
        Duration(
          microseconds: (example.GlobeModel.routePeriodSeconds * 1000000)
              .round(),
        ),
      );
      expect(routeModel.routeProgress(0), closeTo(routeStart, 1e-9));
    });

    test('request arcs stay on the unit sphere and track route progress', () {
      final model = example.GlobeModel(seed: 7, paused: true);
      for (final route in model.routes) {
        for (final t in [0.0, 0.1, 0.25, 0.5, 0.75, 0.9, 1.0]) {
          final point = model.arcPoint(route, t);
          expect(
            point.x * point.x + point.y * point.y + point.z * point.z,
            closeTo(1, 1e-9),
          );
        }
        final start = model.arcPoint(route, 0);
        final from = model.projectLatLon(
          route.from.latitudeDeg,
          route.from.longitudeDeg,
        );
        final startProjected = model.project(start.x, start.y, start.z);
        expect(startProjected.x, closeTo(from.x, 1e-9));
        expect(startProjected.y, closeTo(from.y, 1e-9));
        expect(startProjected.depth, closeTo(from.depth, 1e-9));
        final end = model.arcPoint(route, 1);
        final to = model.projectLatLon(
          route.to.latitudeDeg,
          route.to.longitudeDeg,
        );
        final endProjected = model.project(end.x, end.y, end.z);
        expect(endProjected.x, closeTo(to.x, 1e-9));
        expect(endProjected.y, closeTo(to.y, 1e-9));
        expect(endProjected.depth, closeTo(to.depth, 1e-9));
      }
      for (var i = 0; i < model.routes.length; i++) {
        final progress = model.routeProgress(i);
        expect(progress, inInclusiveRange(0, 1));
        expect(progress, lessThan(1));
      }
    });

    test('quit keys return true and TEA wrapper forwards ticks and keys', () {
      final headless = example.GlobeModel(seed: 1);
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

      final demo = example.GlobeDemoModel();
      final yaw = demo.globe.yaw;
      demo.update(
        FrameTickMsg(
          time: DateTime(2026),
          frameNumber: 1,
          delta: const Duration(milliseconds: 16),
        ),
      );
      expect(demo.globe.yaw, isNot(yaw));
      demo.update(const KeyMsg(Key(KeyType.left)));
      expect(demo.globe.paused, isTrue);
      demo.update(const KeyMsg(Key(KeyType.runes, runes: [0x6c])));
      expect(demo.globe.showLabels, isTrue);
      final (_, cmd) = demo.update(
        const KeyMsg(Key(KeyType.runes, runes: [0x71])),
      );
      expect(cmd, isNotNull);
      expect(demo.view(), isA<FrameView>());
    });

    test(
      'same seed and tick sequence produce the same frame signature',
      () async {
        final a = example.GlobeModel(seed: 123);
        final b = example.GlobeModel(seed: 123);
        for (var i = 0; i < 40; i++) {
          final tick = Duration(milliseconds: 16 + (i % 3) * 4);
          a.advance(tick);
          b.advance(tick);
        }
        expect(a.yaw, b.yaw);
        expect(a.pitch, b.pitch);
        expect(a.simTimeSeconds, b.simTimeSeconds);
        for (var i = 0; i < a.routes.length; i++) {
          expect(a.routeProgress(i), b.routeProgress(i));
        }
        final sigA = await _renderSignature(
          example.GlobeDemoModel(globe: a).view(),
          width: 72,
          height: 24,
        );
        final sigB = await _renderSignature(
          example.GlobeDemoModel(globe: b).view(),
          width: 72,
          height: 24,
        );
        expect(sigA, sigB);

        final other = example.GlobeModel(seed: 124);
        for (var i = 0; i < 40; i++) {
          other.advance(Duration(milliseconds: 16 + (i % 3) * 4));
        }
        final sigOther = await _renderSignature(
          example.GlobeDemoModel(globe: other).view(),
          width: 72,
          height: 24,
        );
        expect(sigOther, isNot(sigA));
      },
    );

    test('renders braille globe, route sidebar, and HUD', () async {
      final model = example.GlobeModel(yaw: 0.4, pitch: 0.2, paused: true);
      final demo = example.GlobeDemoModel(globe: model);
      for (final size in [(width: 48, height: 14), (width: 24, height: 8)]) {
        final renderer = await _render(
          demo.view(),
          width: size.width,
          height: size.height,
        );
        final text = _screenText(renderer);
        expect(text.trim(), isNotEmpty);
        expect(_countBraille(text), greaterThan(size.width ~/ 2));
        expect(text, contains('GLOBE'));
        expect(text, anyOf(contains('space'), contains('q quit')));
        expect(_nonBlankRows(text), greaterThan(size.height ~/ 2));
        renderer.dispose();
      }

      final wideRenderer = await _render(demo.view(), width: 80, height: 24);
      final wideText = _screenText(wideRenderer);
      expect(wideText, contains('REQUESTS'));
      expect(wideText, contains('SFO>NYC'));
      expect(_countChar(wideText, '%'), example.GlobeModel.routeCount);
      for (final route in model.routes) {
        expect(wideText, contains(route.label));
      }
      expect(wideText, contains('█'));
      expect(wideText, contains('░'));
      wideRenderer.dispose();
    });

    test('label toggle draws city codes on the globe', () async {
      final plain = example.GlobeModel(
        seed: 5,
        paused: true,
        yaw: 0.4,
        pitch: 0.2,
      );
      final labelled = example.GlobeModel(
        seed: 5,
        paused: true,
        yaw: 0.4,
        pitch: 0.2,
        showLabels: true,
      );
      final plainRenderer = await _render(
        example.GlobeDemoModel(globe: plain).view(),
        width: 60,
        height: 20,
      );
      final labelRenderer = await _render(
        example.GlobeDemoModel(globe: labelled).view(),
        width: 60,
        height: 20,
      );
      final plainText = _screenText(plainRenderer);
      final labelText = _screenText(labelRenderer);
      expect(labelText, isNot(plainText));
      final visible = labelled.cities.where((city) {
        final projection = labelled.projectLatLon(
          city.latitudeDeg,
          city.longitudeDeg,
        );
        return projection.visible;
      }).toList();
      expect(visible, isNotEmpty);
      expect(visible.any((city) => labelText.contains(city.label)), isTrue);
      plainRenderer.dispose();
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

int _countChar(String text, String char) {
  var count = 0;
  for (final rune in text.runes) {
    if (String.fromCharCode(rune) == char) count++;
  }
  return count;
}

int _nonBlankRows(String text) =>
    text.split('\n').where((line) => line.trim().isNotEmpty).length;
