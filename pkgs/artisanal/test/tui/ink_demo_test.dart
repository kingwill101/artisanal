import 'package:artisanal/tui.dart';
import 'package:test/test.dart';

import '../../example/tui/ink_demo.dart' as example;

void main() {
  group('ink demo model', () {
    test(
      'starts with an empty braille-resolution canvas and centered cursor',
      () {
        final ink = example.InkModel();
        expect(ink.pixelWidth, 160);
        expect(ink.pixelHeight, 88);
        expect(ink.viewCellWidth, 80);
        expect(ink.viewCellHeight, 22);
        expect(ink.viewOriginX, 0);
        expect(ink.viewOriginY, 1);
        expect(ink.brushSize, example.InkModel.defaultBrushSize);
        expect(ink.colorIndex, 0);
        expect(ink.eraseMode, isFalse);
        expect(ink.penDown, isFalse);
        expect(ink.paintedPixels, 0);
        expect(ink.strokeCount, 0);
        expect(ink.pointCount, 0);
        expect(ink.strokePoints, isEmpty);
        expect(ink.cursorX, 79);
        expect(ink.cursorY, 43);
        expect(ink.fallbackText(), contains('INK'));
        expect(ink.fallbackText(), contains('replay'));
      },
    );

    test('brush lines set contiguous pixels and brush size widens them', () {
      final thin = example.InkModel(brushSize: 1);
      thin.beginStrokeAt(10, 10);
      thin.extendStrokeTo(30, 10);
      thin.endStroke();
      expect(thin.strokeCount, 1);
      expect(thin.pointCount, 2);
      expect(thin.strokes.single.points.length, 2);
      expect(thin.strokes.single.brushSize, 1);
      expect(thin.strokes.single.colorIndex, 0);
      expect(thin.strokes.single.erase, isFalse);
      for (var x = 10; x <= 30; x++) {
        expect(thin.isPainted(x, 10), isTrue, reason: 'line pixel at $x');
        expect(thin.colorIndexAt(x, 10), 0);
      }
      expect(thin.isPainted(9, 10), isFalse);
      expect(thin.isPainted(31, 10), isFalse);
      expect(thin.isPainted(10, 9), isFalse);
      expect(thin.isPainted(10, 11), isFalse);
      expect(thin.paintedPixels, 21);

      expect(example.InkModel.radiusFor(1, 1.0), 0);
      expect(example.InkModel.radiusFor(5, 0.0), 1);
      expect(example.InkModel.radiusFor(5, 0.5), 3);
      expect(example.InkModel.radiusFor(5, 1.0), 4);

      final thick = example.InkModel(brushSize: 5);
      thick.beginStrokeAt(40, 40, pressure: 1.0);
      thick.extendStrokeTo(60, 40, pressure: 1.0);
      thick.endStroke();
      expect(thick.isPainted(50, 44), isTrue);
      expect(thick.isPainted(50, 45), isFalse);
      expect(thick.isPainted(50, 36), isTrue);
      expect(thick.isPainted(50, 35), isFalse);
      expect(thick.paintedPixels, greaterThan(thin.paintedPixels));

      final keyed = example.InkModel(brushSize: 3);
      expect(
        keyed.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x5d]))),
        isFalse,
      );
      expect(keyed.brushSize, 4);
      expect(
        keyed.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x5b]))),
        isFalse,
      );
      expect(keyed.brushSize, 3);
      for (var i = 0; i < 6; i++) {
        keyed.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x5b])));
      }
      expect(keyed.brushSize, example.InkModel.minBrushSize);
      for (var i = 0; i < 20; i++) {
        keyed.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x5d])));
      }
      expect(keyed.brushSize, example.InkModel.maxBrushSize);
    });

    test('pressure ramps brush size along a stroke', () {
      final ink = example.InkModel(brushSize: 5);
      ink.beginStrokeAt(10, 10, pressure: 0.0);
      ink.extendStrokeTo(50, 10, pressure: 1.0);
      ink.endStroke();
      final stroke = ink.strokes.single;
      expect(stroke.points.first.pressure, 0.0);
      expect(stroke.points.last.pressure, 1.0);
      expect(stroke.points.length, 2);

      expect(ink.isPainted(10, 10), isTrue);
      expect(ink.isPainted(10, 11), isTrue);
      expect(ink.isPainted(10, 12), isFalse);
      expect(ink.isPainted(20, 12), isTrue);
      expect(ink.isPainted(20, 13), isFalse);
      expect(ink.isPainted(50, 14), isTrue);
      expect(ink.isPainted(50, 15), isFalse);
    });

    test('erase strokes clear pixels and are recorded', () {
      final ink = example.InkModel(brushSize: 6);
      ink.beginStrokeAt(20, 20, pressure: 1.0);
      ink.extendStrokeTo(60, 20, pressure: 1.0);
      ink.endStroke();
      final painted = ink.paintedPixels;
      expect(painted, greaterThan(0));
      expect(ink.isPainted(40, 20), isTrue);

      ink.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x65])));
      expect(ink.eraseMode, isTrue);
      ink.beginStrokeAt(30, 20, pressure: 1.0);
      ink.extendStrokeTo(50, 20, pressure: 1.0);
      ink.endStroke();
      expect(ink.strokeCount, 2);
      expect(ink.strokes.last.erase, isTrue);
      expect(ink.paintedPixels, lessThan(painted));
      expect(ink.isPainted(40, 20), isFalse);
      expect(ink.isPainted(40, 15), isFalse);
      expect(ink.isPainted(20, 20), isTrue);
      expect(ink.isPainted(60, 20), isTrue);

      ink.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x65])));
      expect(ink.eraseMode, isFalse);
      ink.beginStrokeAt(40, 20, pressure: 1.0);
      ink.endStroke();
      expect(ink.isPainted(40, 20), isTrue);
      expect(ink.strokes.last.erase, isFalse);
    });

    test('keyboard arrows move the cursor and draw while pen is down', () {
      final ink = example.InkModel();
      expect(ink.handleKey(const KeyMsg(Key(KeyType.space))), isFalse);
      expect(ink.penDown, isTrue);
      expect(ink.strokeCount, 1);
      expect(ink.pointCount, 1);
      expect(ink.paintedPixels, greaterThan(0));
      expect(ink.isPainted(ink.cursorX, ink.cursorY), isTrue);

      ink.handleKey(const KeyMsg(Key(KeyType.right)));
      expect(ink.cursorX, 80);
      expect(ink.pointCount, 2);
      final afterRight = ink.paintedPixels;
      expect(afterRight, greaterThan(0));
      ink.handleKey(const KeyMsg(Key(KeyType.down)));
      expect(ink.cursorY, 44);
      expect(ink.pointCount, 3);
      ink.handleKey(const KeyMsg(Key(KeyType.right)));
      ink.handleKey(const KeyMsg(Key(KeyType.up)));
      expect(ink.pointCount, 5);
      expect(ink.strokeCount, 1);

      ink.handleKey(const KeyMsg(Key(KeyType.space)));
      expect(ink.penDown, isFalse);
      final pausedPixels = ink.paintedPixels;
      final pausedStrokes = ink.strokeCount;
      ink.handleKey(const KeyMsg(Key(KeyType.left)));
      expect(ink.cursorX, 80);
      expect(ink.paintedPixels, pausedPixels);
      expect(ink.strokeCount, pausedStrokes);

      for (var i = 0; i < 200; i++) {
        ink.handleKey(const KeyMsg(Key(KeyType.right)));
      }
      expect(ink.cursorX, ink.pixelWidth - 1);
      for (var i = 0; i < 200; i++) {
        ink.handleKey(const KeyMsg(Key(KeyType.down)));
      }
      expect(ink.cursorY, ink.pixelHeight - 1);

      ink.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x6b])));
      expect(ink.colorIndex, 1);
      expect(
        ink.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x63]))),
        isFalse,
      );
      expect(ink.paintedPixels, 0);
      expect(ink.strokeCount, 0);
      expect(ink.pointCount, 0);
      expect(ink.strokePoints, isEmpty);
      expect(
        ink.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x71]))),
        isTrue,
      );
      expect(
        ink.handleKey(
          const KeyMsg(Key(KeyType.runes, runes: [0x63], ctrl: true)),
        ),
        isTrue,
      );
      expect(ink.handleKey(const KeyMsg(Key(KeyType.escape))), isTrue);
    });

    test('mouse presses and drags map cells to braille pixels', () {
      final demo = example.InkDemoModel(ink: example.InkModel());
      final ink = demo.ink;
      demo.update(
        const MouseMsg(
          action: MouseAction.press,
          button: MouseButton.left,
          x: 10,
          y: 5,
        ),
      );
      expect(ink.strokeCount, 1);
      expect(ink.pointCount, 1);
      expect(ink.cursorX, 21);
      expect(ink.cursorY, 18);
      expect(ink.strokes.first.points.first.x, 21);
      expect(ink.strokes.first.points.first.y, 18);
      expect(
        ink.strokes.first.points.first.pressure,
        example.InkModel.mousePressure,
      );
      expect(ink.isPainted(21, 18), isTrue);

      demo.update(
        const MouseMsg(
          action: MouseAction.motion,
          button: MouseButton.none,
          x: 20,
          y: 5,
        ),
      );
      expect(ink.pointCount, 2);
      expect(ink.cursorX, 41);
      expect(ink.isPainted(30, 18), isTrue);
      expect(ink.isPainted(30, 20), isTrue);
      expect(ink.isPainted(30, 21), isFalse);

      demo.update(
        const MouseMsg(
          action: MouseAction.motion,
          button: MouseButton.none,
          x: 25,
          y: 5,
          shift: true,
        ),
      );
      demo.update(
        const MouseMsg(
          action: MouseAction.motion,
          button: MouseButton.none,
          x: 30,
          y: 5,
          alt: true,
        ),
      );
      final pressures = ink.strokes.single.points
          .map((point) => point.pressure)
          .toList(growable: false);
      expect(pressures.length, 4);
      expect(pressures[0], example.InkModel.mousePressure);
      expect(pressures[2], example.InkModel.lightPressure);
      expect(pressures[3], example.InkModel.heavyPressure);

      final beforeRelease = ink.pointCount;
      demo.update(
        const MouseMsg(
          action: MouseAction.release,
          button: MouseButton.left,
          x: 30,
          y: 5,
        ),
      );
      demo.update(
        const MouseMsg(
          action: MouseAction.motion,
          button: MouseButton.none,
          x: 35,
          y: 5,
        ),
      );
      expect(ink.pointCount, beforeRelease);
      demo.update(
        const MouseMsg(
          action: MouseAction.press,
          button: MouseButton.right,
          x: 20,
          y: 5,
        ),
      );
      expect(ink.strokeCount, 1);
      demo.update(
        const MouseMsg(
          action: MouseAction.press,
          button: MouseButton.left,
          x: 10,
          y: 0,
        ),
      );
      expect(ink.strokeCount, 1, reason: 'HUD row is outside content');
      expect(demo.view(), isA<FrameView>());
    });

    test('stroke log replays to the exact same canvas signature', () {
      final ink = example.InkModel();
      ink.beginStrokeAt(10, 10, pressure: 0.2);
      ink.extendStrokeTo(30, 15, pressure: 0.9);
      ink.endStroke();
      ink.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x6b])));
      expect(ink.colorIndex, 1);
      ink.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x5d])));
      expect(ink.brushSize, 4);
      ink.beginStrokeAt(20, 20, pressure: 0.5);
      ink.extendStrokeTo(50, 25, pressure: 1.0);
      ink.endStroke();
      ink.beginStrokeAt(25, 12, pressure: 0.8, erase: true);
      ink.extendStrokeTo(35, 12, pressure: 0.8);
      ink.endStroke();

      final signature = ink.canvasSignature();
      final painted = ink.paintedPixels;
      final strokes = ink.strokeCount;
      final points = ink.pointCount;
      final log = ink.strokePoints;
      expect(strokes, 3);
      expect(points, 6);
      expect(log, hasLength(points));
      expect(log.first.x, 10);
      expect(log.first.pressure, closeTo(0.2, 1e-9));
      expect(log.last.x, 35);
      expect(ink.strokes.last.erase, isTrue);

      ink.replay();
      expect(ink.canvasSignature(), signature);
      expect(ink.paintedPixels, painted);
      expect(ink.strokeCount, strokes);
      expect(ink.pointCount, points);
      expect(ink.strokePoints, hasLength(points));
      expect(
        ink.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x72]))),
        isFalse,
      );
      expect(ink.canvasSignature(), signature);
      expect(ink.paintedPixels, painted);

      ink.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x63])));
      expect(ink.paintedPixels, 0);
      expect(ink.strokeCount, 0);
      expect(ink.pointCount, 0);
      expect(ink.canvasSignature(), example.InkModel().canvasSignature());
    });

    test('same events produce the same canvas signature', () {
      final a = example.InkDemoModel(ink: example.InkModel());
      final b = example.InkDemoModel(ink: example.InkModel());
      final events = <Msg>[
        const KeyMsg(Key(KeyType.space)),
        const KeyMsg(Key(KeyType.right)),
        const KeyMsg(Key(KeyType.right)),
        const KeyMsg(Key(KeyType.down)),
        const KeyMsg(Key(KeyType.space)),
        const KeyMsg(Key(KeyType.runes, runes: [0x5d])),
        const KeyMsg(Key(KeyType.runes, runes: [0x6b])),
        const KeyMsg(Key(KeyType.space)),
        const KeyMsg(Key(KeyType.left)),
        const KeyMsg(Key(KeyType.up)),
        const KeyMsg(Key(KeyType.space)),
        const MouseMsg(
          action: MouseAction.press,
          button: MouseButton.left,
          x: 14,
          y: 6,
        ),
        const MouseMsg(
          action: MouseAction.motion,
          button: MouseButton.none,
          x: 24,
          y: 9,
          alt: true,
        ),
        const MouseMsg(
          action: MouseAction.release,
          button: MouseButton.left,
          x: 24,
          y: 9,
        ),
      ];
      for (final event in events) {
        a.update(event);
        b.update(event);
      }
      expect(a.ink.canvasSignature(), b.ink.canvasSignature());
      expect(a.ink.strokeCount, b.ink.strokeCount);
      expect(a.ink.pointCount, b.ink.pointCount);
      expect(a.ink.paintedPixels, b.ink.paintedPixels);

      final different = example.InkDemoModel(ink: example.InkModel());
      for (final event in events.skip(1)) {
        different.update(event);
      }
      expect(different.ink.canvasSignature(), isNot(a.ink.canvasSignature()));
    });

    test('renders braille strokes and HUD at small sizes', () async {
      final ink = example.InkModel();
      for (var y = 3; y <= 21; y += 3) {
        ink.beginStrokeAt(4, y, pressure: 0.9);
        ink.extendStrokeTo(42, y, pressure: 0.9);
        ink.endStroke();
      }
      ink.beginStrokeAt(6, 4, pressure: 0.7);
      ink.extendStrokeTo(40, 20, pressure: 1.0);
      ink.endStroke();
      final demo = example.InkDemoModel(ink: ink);
      for (final size in [(width: 48, height: 14), (width: 24, height: 8)]) {
        final renderer = await _render(
          demo.view(),
          width: size.width,
          height: size.height,
        );
        final text = _screenText(renderer);
        expect(text.trim(), isNotEmpty);
        expect(_countBraille(text), greaterThan(size.width ~/ 2));
        expect(text, contains('INK'));
        expect(text, anyOf(contains('space'), contains('q quit')));
        expect(_nonBlankRows(text), greaterThan(size.height ~/ 2));
        renderer.dispose();
      }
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
