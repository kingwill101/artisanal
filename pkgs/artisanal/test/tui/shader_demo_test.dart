import 'package:artisanal/tui.dart';
import 'package:artisanal/uv.dart' show Canvas, UvRgb;
import 'package:test/test.dart';

import '../../example/tui/shader_demo.dart' as example;

void main() {
  group('shader demo model', () {
    test('field scalar is deterministic, bounded, and parameterized', () {
      for (
        var pattern = 0;
        pattern < example.ShaderModel.patternNames.length;
        pattern++
      ) {
        for (final point in [(0.0, 0.0), (0.37, -0.21), (-0.8, 0.4)]) {
          final a = example.ShaderModel.fieldScalar(
            pattern,
            point.$1,
            point.$2,
            scale: 1.2,
            time: 1.5,
          );
          final b = example.ShaderModel.fieldScalar(
            pattern,
            point.$1,
            point.$2,
            scale: 1.2,
            time: 1.5,
          );
          expect(a, b);
          expect(a.isFinite, isTrue);
          expect(a, inInclusiveRange(-1.0, 1.0));
        }
      }

      final values = [
        for (
          var pattern = 0;
          pattern < example.ShaderModel.patternNames.length;
          pattern++
        )
          example.ShaderModel.fieldScalar(
            pattern,
            0.37,
            -0.21,
            scale: 1.0,
            time: 1.5,
          ),
      ];
      expect(values.toSet().length, greaterThan(2));
      expect(
        example.ShaderModel.fieldScalar(0, 0.37, -0.21, scale: 1.0, time: 1.5),
        isNot(
          example.ShaderModel.fieldScalar(
            0,
            0.37,
            -0.21,
            scale: 2.0,
            time: 1.5,
          ),
        ),
      );
      expect(
        example.ShaderModel.fieldScalar(0, 0.37, -0.21, scale: 1.0, time: 1.5),
        isNot(
          example.ShaderModel.fieldScalar(
            0,
            0.37,
            -0.21,
            scale: 1.0,
            time: 2.5,
          ),
        ),
      );
    });

    test('sampleColor is a deterministic continuous palette gradient', () {
      final palette = example.ShaderModel.palettes.first;
      final a = example.ShaderModel.sampleColor(
        pattern: 0,
        palette: palette,
        scale: 1.0,
        nx: 0.3,
        ny: -0.2,
        time: 1.0,
      );
      final b = example.ShaderModel.sampleColor(
        pattern: 0,
        palette: palette,
        scale: 1.0,
        nx: 0.3,
        ny: -0.2,
        time: 1.0,
      );
      expect(a, b);
      expect(a.a, 255);
      expect(
        example.ShaderModel.sampleColor(
          pattern: 1,
          palette: palette,
          scale: 1.0,
          nx: 0.3,
          ny: -0.2,
          time: 1.0,
        ),
        isNot(a),
      );
      expect(
        example.ShaderModel.sampleColor(
          pattern: 0,
          palette: example.ShaderModel.palettes[1],
          scale: 1.0,
          nx: 0.3,
          ny: -0.2,
          time: 1.0,
        ),
        isNot(a),
      );
    });

    test('advance respects pause and ignores negative durations', () {
      final model = example.ShaderModel();
      expect(model.time, 0);
      model.advance(const Duration(milliseconds: 500));
      expect(model.time, closeTo(0.5, 1e-9));
      model.advance(const Duration(milliseconds: -250));
      expect(model.time, closeTo(0.5, 1e-9));
      model.togglePause();
      expect(model.paused, isTrue);
      model.advance(const Duration(seconds: 3));
      expect(model.time, closeTo(0.5, 1e-9));
      model.togglePause();
      model.advance(const Duration(milliseconds: 250));
      expect(model.time, closeTo(0.75, 1e-9));
    });

    test('keys cycle pattern/palette, adjust scale, pause, and quit', () {
      final model = example.ShaderModel();
      expect(model.patternIndex, 0);
      expect(model.patternName, 'plasma');
      expect(model.paletteIndex, 0);
      expect(model.scale, 1.0);

      model.handleKey(const KeyMsg(Key(KeyType.tab)));
      expect(model.patternIndex, 1);
      expect(model.patternName, 'waves');
      model.handleKey(const KeyMsg(Key(KeyType.tab, shift: true)));
      expect(model.patternIndex, 0);
      model.handleKey(const KeyMsg(Key(KeyType.tab, shift: true)));
      expect(model.patternIndex, example.ShaderModel.patternNames.length - 1);

      model.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x33])));
      expect(model.patternIndex, 2);
      expect(model.patternName, 'tunnel');
      model.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x31])));
      expect(model.patternIndex, 0);

      model.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x63])));
      expect(model.paletteIndex, 1);
      expect(model.palette.name, 'ember');
      for (var i = 0; i < 3; i++) {
        model.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x63])));
      }
      expect(model.paletteIndex, 0);

      model.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x2b])));
      expect(model.scale, closeTo(1.15, 1e-9));
      model.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x2d])));
      expect(model.scale, closeTo(1.0, 1e-9));
      for (var i = 0; i < 50; i++) {
        model.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x2b])));
      }
      expect(model.scale, example.ShaderModel.maxScale);
      for (var i = 0; i < 50; i++) {
        model.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x2d])));
      }
      expect(model.scale, example.ShaderModel.minScale);

      model.handleKey(const KeyMsg(Key(KeyType.space)));
      expect(model.paused, isTrue);
      model.handleKey(const KeyMsg(Key(KeyType.space)));
      expect(model.paused, isFalse);

      expect(
        model.handleKey(
          const KeyMsg(Key(KeyType.runes, runes: [0x71], isRelease: true)),
        ),
        isFalse,
      );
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

    test('TEA wrapper forwards ticks and keys and renders a FrameView', () {
      final demo = example.ShaderDemoModel();
      expect(demo.init(), isNull);
      expect(demo.view(), isA<FrameView>());
      expect((demo.view() as FrameView).content, contains('SHADER'));

      demo.update(
        FrameTickMsg(
          time: DateTime(2026),
          frameNumber: 1,
          delta: const Duration(milliseconds: 250),
        ),
      );
      expect(demo.shader.time, closeTo(0.25, 1e-9));
      demo.update(const KeyMsg(Key(KeyType.tab)));
      expect(demo.shader.patternIndex, 1);
      demo.update(const KeyMsg(Key(KeyType.runes, runes: [0x63])));
      expect(demo.shader.paletteIndex, 1);
      demo.update(const KeyMsg(Key(KeyType.space)));
      expect(demo.shader.paused, isTrue);
      demo.update(
        FrameTickMsg(
          time: DateTime(2026),
          frameNumber: 2,
          delta: const Duration(seconds: 1),
        ),
      );
      expect(demo.shader.time, closeTo(0.25, 1e-9));
      final (_, cmd) = demo.update(
        const KeyMsg(Key(KeyType.runes, runes: [0x71])),
      );
      expect(cmd, isNotNull);
    });
  });

  group('shader demo render', () {
    test('paints field cells through drawShader with palette colors', () {
      final model = example.ShaderModel(time: 1.2);
      final canvas = Canvas(80, 24);
      model.paint(canvas);
      final palette = model.palette.colors.toSet();
      final header = _rowText(canvas, 0);
      final footer = _rowText(canvas, 23);
      expect(header, contains('SHADER'));
      expect(header, contains('pattern:plasma'));
      expect(header, contains('palette:aurora'));
      expect(header, contains('scale:1.00x'));
      expect(header, contains('RUNNING'));
      expect(footer, contains('tab/1-4 pattern'));
      expect(footer, contains('q quit'));

      final usedColors = <Object?>{};
      var shaderCells = 0;
      for (var y = 1; y < 23; y++) {
        for (var x = 0; x < 80; x++) {
          final cell = canvas.cellAt(x, y)!;
          expect(cell.content, '▀');
          expect(palette, contains(cell.style.fg));
          expect(palette, contains(cell.style.bg));
          usedColors.add(cell.style.fg);
          shaderCells++;
        }
      }
      expect(shaderCells, 80 * 22);
      expect(usedColors.length, greaterThanOrEqualTo(3));
      canvas.dispose();
    });

    test('pattern, palette, scale, and time change rendered cells', () {
      String snapshot(example.ShaderModel model) {
        final canvas = Canvas(40, 14);
        model.paint(canvas);
        final buffer = StringBuffer();
        for (var y = 0; y < 14; y++) {
          for (var x = 0; x < 40; x++) {
            final cell = canvas.cellAt(x, y)!;
            buffer.write(cell.content);
            _writeColor(buffer, cell.style.fg);
            _writeColor(buffer, cell.style.bg);
          }
        }
        canvas.dispose();
        return buffer.toString();
      }

      final base = snapshot(example.ShaderModel(time: 1.0));
      expect(snapshot(example.ShaderModel(time: 1.0)), base);
      expect(
        snapshot(example.ShaderModel(time: 1.0, patternIndex: 1)),
        isNot(base),
      );
      expect(
        snapshot(example.ShaderModel(time: 1.0, paletteIndex: 1)),
        isNot(base),
      );
      expect(snapshot(example.ShaderModel(time: 1.0, scale: 1.8)), isNot(base));
      expect(snapshot(example.ShaderModel(time: 2.0)), isNot(base));
    });

    test('renders through FrameView at wide and small sizes', () async {
      final model = example.ShaderModel(time: 0.7);
      final wide = await _render(
        example.ShaderDemoModel(shader: model).view(),
        width: 80,
        height: 24,
      );
      final text = _screenText(wide);
      expect(text, contains('SHADER'));
      expect(text, contains('pattern:plasma'));
      expect(_countBlockGlyphs(text), greaterThan(80 * 20));
      wide.dispose();

      model.selectPattern(2);
      model.selectPalette(2);
      final small = await _render(
        example.ShaderDemoModel(shader: model).view(),
        width: 36,
        height: 8,
      );
      final smallText = _screenText(small);
      expect(smallText, contains('tunnel'));
      expect(smallText, contains('ocean'));
      expect(_countBlockGlyphs(smallText), greaterThan(20));
      small.dispose();

      final tiny = await _render(
        example.ShaderDemoModel(shader: model).view(),
        width: 12,
        height: 2,
      );
      expect(_countBlockGlyphs(_screenText(tiny)), greaterThan(0));
      tiny.dispose();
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

void _writeColor(StringBuffer buffer, Object? color) {
  if (color is UvRgb) {
    buffer.write('${color.r},${color.g},${color.b}');
  } else {
    buffer.write(color);
  }
}

String _rowText(Canvas canvas, int y) {
  final line = StringBuffer();
  for (var x = 0; x < canvas.width(); x++) {
    line.write(canvas.cellAt(x, y)?.content ?? ' ');
  }
  return line.toString();
}

int _countBlockGlyphs(String text) {
  var count = 0;
  for (final rune in text.runes) {
    if (rune == 0x2580 || rune == 0x2584) count++;
  }
  return count;
}
