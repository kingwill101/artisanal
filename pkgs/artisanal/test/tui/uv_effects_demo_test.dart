import 'package:artisanal/tui.dart';
import 'package:test/test.dart';
import 'package:ultraviolet/ultraviolet.dart' show UvRgb;

import '../../example/tui/uv_effects_demo.dart' as example;

void main() {
  group('uv effects demo model', () {
    test(
      'cycles filters with arrows and number keys, ignoring unknown keys',
      () {
        final demo = example.UvEffectsDemoModel();
        expect(demo.filterIndex, 0);
        expect(demo.filterName, 'None');
        expect(demo.effectNames, [
          'None',
          'CRT',
          'Scanline',
          'Vignette',
          'Wave',
          'Ghosting',
          'Liquify',
          'Atmosphere',
          'Grayscale',
          'Tint',
        ]);

        demo.update(const KeyMsg(Key(KeyType.right)));
        expect(demo.filterName, 'CRT');
        demo.update(const KeyMsg(Key(KeyType.left)));
        expect(demo.filterName, 'None');
        demo.update(const KeyMsg(Key(KeyType.left)));
        expect(demo.filterName, 'Tint');
        demo.update(const KeyMsg(Key(KeyType.right)));
        expect(demo.filterName, 'None');

        demo.update(const KeyMsg(Key(KeyType.runes, runes: [0x33])));
        expect(demo.filterIndex, 2);
        expect(demo.filterName, 'Scanline');
        demo.update(const KeyMsg(Key(KeyType.runes, runes: [0x30])));
        expect(demo.filterIndex, 9);
        expect(demo.filterName, 'Tint');
        demo.update(const KeyMsg(Key(KeyType.runes, runes: [0x31])));
        expect(demo.filterIndex, 0);

        // Unknown keys, modified digits, and release events are ignored.
        demo.update(const KeyMsg(Key(KeyType.runes, runes: [0x78])));
        demo.update(
          const KeyMsg(Key(KeyType.runes, runes: [0x32], ctrl: true)),
        );
        demo.update(
          const KeyMsg(Key(KeyType.runes, runes: [0x34], isRelease: true)),
        );
        expect(demo.filterIndex, 0);
        expect(demo.paused, isFalse);
      },
    );

    test('space toggles pause, freezes frame index, and q quits', () async {
      final demo = example.UvEffectsDemoModel();
      expect(demo.frameIndex, 0);
      expect(demo.wantsFrameTicks, isTrue);

      demo.update(
        FrameTickMsg(
          time: DateTime.utc(2026),
          frameNumber: 1,
          delta: const Duration(milliseconds: 16),
        ),
      );
      expect(demo.frameIndex, 1);
      expect(demo.elapsedSeconds, closeTo(0.016, 1e-9));

      demo.update(const KeyMsg(Key(KeyType.space)));
      expect(demo.paused, isTrue);
      expect(demo.wantsFrameTicks, isFalse);
      demo.update(
        FrameTickMsg(
          time: DateTime.utc(2026),
          frameNumber: 2,
          delta: const Duration(milliseconds: 16),
        ),
      );
      expect(demo.frameIndex, 1);
      expect(demo.elapsedSeconds, closeTo(0.016, 1e-9));

      demo.update(const KeyMsg(Key(KeyType.space)));
      expect(demo.paused, isFalse);
      expect(demo.wantsFrameTicks, isTrue);
      demo.update(
        FrameTickMsg(
          time: DateTime.utc(2026),
          frameNumber: 3,
          delta: const Duration(milliseconds: 16),
        ),
      );
      expect(demo.frameIndex, 2);

      final (_, quitCmd) = demo.update(
        const KeyMsg(Key(KeyType.runes, runes: [0x71])),
      );
      expect(quitCmd, isNotNull);
      expect(await quitCmd!.execute(), isA<QuitMsg>());
      final (_, ctrlCCmd) = demo.update(
        const KeyMsg(Key(KeyType.runes, runes: [0x63], ctrl: true)),
      );
      expect(ctrlCCmd, isNotNull);
      expect(await ctrlCCmd!.execute(), isA<QuitMsg>());
    });
  });

  group('uv effects demo render', () {
    test('renders non-empty output at 32x12 for every filter', () async {
      final probe = example.UvEffectsDemoModel();
      for (var i = 0; i < probe.effectNames.length; i++) {
        final demo = example.UvEffectsDemoModel()..selectFilter(i);
        final renderer = await _render(demo.view(), width: 32, height: 12);
        final text = _screenText(renderer);
        expect(text, contains('filter: ${demo.filterName}'));
        expect(
          _countBlockGlyphs(text),
          greaterThan(100),
          reason: '${demo.filterName} should paint the plasma scene',
        );
        renderer.dispose();
      }
    });

    test('tolerates tiny frames without throwing', () async {
      final demo = example.UvEffectsDemoModel()..selectFilter(1);
      for (final size in [(1, 1), (4, 2), (12, 4)]) {
        final renderer = await _render(
          demo.view(),
          width: size.$1,
          height: size.$2,
        );
        expect(renderer.screenBuffer, isNotNull);
        renderer.dispose();
      }
    });

    test('rendered scene differs between None, CRT, and Grayscale', () async {
      Future<(String, bool)> snapshot(int filterIndex) async {
        final demo = example.UvEffectsDemoModel()..selectFilter(filterIndex);
        final renderer = await _render(demo.view(), width: 32, height: 12);
        final hash = _sceneHash(renderer);
        final gray = _sceneColors(renderer)
            .whereType<UvRgb>()
            .every((c) => c.r == c.g && c.g == c.b);
        renderer.dispose();
        return (hash, gray);
      }

      final none = await snapshot(0);
      final crt = await snapshot(1);
      final grayscale = await snapshot(8);

      expect({none.$1, crt.$1, grayscale.$1}.length, 3);
      expect(none.$2, isFalse, reason: 'None keeps plasma colors');
      expect(crt.$2, isFalse, reason: 'CRT keeps colored scanlines');
      expect(
        grayscale.$2,
        isTrue,
        reason: 'Grayscale converts every scene color to gray',
      );
    });

    test(
      'stateful filters are deterministic under identical tick sequences',
      () async {
        final names = example.UvEffectsDemoModel().effectNames;
        for (final index in [1, 2, 4, 5, 6, 7]) {
          Future<String> run() async {
            final demo = example.UvEffectsDemoModel()..selectFilter(index);
            final first = await _render(demo.view(), width: 32, height: 12);
            var hash = _sceneHash(first);
            first.dispose();
            for (var frame = 0; frame < 4; frame++) {
              demo.update(
                FrameTickMsg(
                  time: DateTime.utc(2026),
                  frameNumber: frame + 1,
                  delta: const Duration(milliseconds: 16),
                ),
              );
              final renderer = await _render(
                demo.view(),
                width: 32,
                height: 12,
              );
              hash = _sceneHash(renderer);
              renderer.dispose();
            }
            return hash;
          }

          expect(
            await run(),
            await run(),
            reason: 'filter ${names[index]} should be deterministic',
          );
        }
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

String _sceneHash(UltravioletTuiRenderer renderer) {
  final screen = renderer.screenBuffer!;
  final buffer = StringBuffer();
  for (var y = 1; y < screen.height() - 1; y++) {
    for (var x = 0; x < screen.width(); x++) {
      final cell = screen.cellAt(x, y);
      buffer.write(cell?.content ?? ' ');
      _writeColor(buffer, cell?.style.fg);
      _writeColor(buffer, cell?.style.bg);
    }
  }
  return buffer.toString();
}

Iterable<Object?> _sceneColors(UltravioletTuiRenderer renderer) sync* {
  final screen = renderer.screenBuffer!;
  for (var y = 1; y < screen.height() - 1; y++) {
    for (var x = 0; x < screen.width(); x++) {
      final style = screen.cellAt(x, y)?.style;
      if (style == null) continue;
      if (style.fg != null) yield style.fg;
      if (style.bg != null) yield style.bg;
    }
  }
}

void _writeColor(StringBuffer buffer, Object? color) {
  if (color is UvRgb) {
    buffer.write('${color.r},${color.g},${color.b};');
  } else {
    buffer.write('$color;');
  }
}

int _countBlockGlyphs(String text) {
  var count = 0;
  for (final rune in text.runes) {
    if (rune == 0x2580 || rune == 0x2584) count++;
  }
  return count;
}
