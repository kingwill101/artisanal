import 'package:artisanal/tui.dart';
import 'package:test/test.dart';
import 'package:ultraviolet/unicode.dart' as uni;

import '../../example/tui/unicode_demo.dart' as example;

void main() {
  late int savedAmbiguous;
  late int savedEmoji;

  setUp(() {
    savedAmbiguous = uni.ambiguousWidth;
    savedEmoji = uni.emojiPresentationWidth;
    uni.setAmbiguousWidth(1);
    uni.setEmojiPresentationWidth(2);
  });

  tearDown(() {
    uni.setAmbiguousWidth(savedAmbiguous);
    uni.setEmojiPresentationWidth(savedEmoji);
  });

  group('unicode demo model', () {
    test('pinned preset widths match uv stringWidth directly', () {
      const expected = [
        (name: 'flags', graphemes: 5, codePoints: 8, width: 8),
        (name: 'zwj', graphemes: 3, codePoints: 11, width: 5),
        (name: 'keycaps', graphemes: 5, codePoints: 11, width: 8),
        (name: 'combining', graphemes: 5, codePoints: 8, width: 5),
        (name: 'cjk', graphemes: 6, codePoints: 6, width: 12),
        (name: 'ambiguous', graphemes: 9, codePoints: 9, width: 9),
        (name: 'mixed', graphemes: 8, codePoints: 10, width: 12),
      ];
      expect(example.UnicodeInspectorModel.presets, hasLength(expected.length));
      final model = example.UnicodeInspectorModel();
      for (var i = 0; i < expected.length; i++) {
        model.selectPreset(i);
        final preset = model.preset;
        final want = expected[i];
        expect(preset.name, want.name);
        expect(model.text, preset.sample);
        expect(model.graphemeCount, want.graphemes, reason: preset.name);
        expect(model.codePointCount, want.codePoints, reason: preset.name);
        expect(model.totalWidth, want.width, reason: preset.name);
        expect(
          model.totalWidth,
          uni.stringWidth(preset.sample),
          reason: preset.name,
        );

        final rows = model.rows;
        expect(rows, hasLength(want.graphemes));
        var sum = 0;
        for (var rowIndex = 0; rowIndex < rows.length; rowIndex++) {
          final row = rows[rowIndex];
          expect(row.index, rowIndex);
          expect(row.cluster, isNotEmpty);
          expect(row.codePoints, row.cluster.runes.toList(growable: false));
          expect(row.codePointLabel, contains('U+'));
          expect(row.width, uni.stringWidth(row.cluster));
          expect(row.hint, isNotEmpty);
          sum += row.width;
        }
        expect(sum, model.totalWidth, reason: preset.name);
      }
    });

    test('breakdown exposes code points, widths, and category hints', () {
      final model = example.UnicodeInspectorModel();

      model.selectPreset(0); // flags
      var rows = model.rows;
      expect(rows.first.cluster, '🇺🇸');
      expect(rows.first.codePointLabel, 'U+1F1FA U+1F1F8');
      expect(rows.first.width, 2);
      expect(rows.first.hint, 'flag');

      model.selectPreset(1); // zwj
      rows = model.rows;
      expect(rows.first.codePoints.first, 0x1F468);
      expect(rows.first.codePoints, contains(0x200D));
      expect(rows.first.width, 2);
      expect(rows.first.hint, 'ZWJ');

      model.selectPreset(2); // keycaps
      rows = model.rows;
      expect(rows.first.codePoints, [0x31, 0xFE0F, 0x20E3]);
      expect(rows.first.width, 2);
      expect(rows.first.hint, 'keycap');

      model.selectPreset(3); // combining
      rows = model.rows;
      expect(rows.first.codePoints, [0x65, 0x301]);
      expect(rows.first.width, 1);
      expect(rows.first.hint, 'combining');

      model.selectPreset(4); // cjk
      rows = model.rows;
      expect(rows.first.codePoints, [0x6F22]);
      expect(rows.first.width, 2);
      expect(rows.first.hint, 'CJK wide');

      model.selectPreset(5); // ambiguous
      rows = model.rows;
      expect(rows.first.cluster, '·');
      expect(rows.first.codePointLabel, 'U+00B7');
      expect(rows.first.width, 1);
      expect(rows.first.hint, 'ambiguous');

      model.selectPreset(6); // mixed
      rows = model.rows;
      expect(rows.first.codePoints, [0x2702, 0xFE0F]);
      expect(rows.first.hint, 'VS16');
      expect(rows[2].hint, 'emoji');
      expect(rows[4].hint, 'CJK wide');
      expect(rows[7].hint, 'combining');
      expect(example.formatCodePoints([0x1F1FA, 0x1F1F8]), 'U+1F1FA U+1F1F8');
    });

    test('ambiguous and emoji toggles re-measure live', () {
      var model = example.UnicodeInspectorModel(presetIndex: 5);
      expect(model.ambiguousWidth, 1);
      expect(model.emojiPresentationWidth, 2);
      expect(uni.ambiguousWidth, 1);
      expect(uni.emojiPresentationWidth, 2);
      expect(model.totalWidth, 9);

      model.toggleAmbiguousWidth();
      expect(model.ambiguousWidth, 2);
      expect(uni.ambiguousWidth, 2);
      expect(model.totalWidth, 14);
      expect(model.totalWidth, uni.stringWidth(model.text));
      expect(model.rows.map((row) => row.width).toList(), [
        2,
        1,
        2,
        1,
        2,
        1,
        2,
        1,
        2,
      ]);
      model.toggleAmbiguousWidth();
      expect(model.ambiguousWidth, 1);
      expect(uni.ambiguousWidth, 1);
      expect(model.totalWidth, 9);

      model.selectPreset(0); // flags
      expect(model.totalWidth, 8);
      model.toggleEmojiPresentationWidth();
      expect(model.emojiPresentationWidth, 1);
      expect(uni.emojiPresentationWidth, 1);
      expect(model.totalWidth, 5);
      expect(model.totalWidth, uni.stringWidth(model.text));
      expect(model.rows.map((row) => row.width).toList(), [1, 1, 1, 1, 1]);
      model.toggleEmojiPresentationWidth();
      expect(model.totalWidth, 8);

      model.selectPreset(1); // zwj
      model.toggleEmojiPresentationWidth();
      expect(model.totalWidth, 3);
      model.toggleEmojiPresentationWidth();
      expect(model.totalWidth, 5);

      model.selectPreset(2); // keycaps
      model.toggleEmojiPresentationWidth();
      expect(model.totalWidth, 5);
      model.toggleEmojiPresentationWidth();
      expect(model.totalWidth, 8);

      model.selectPreset(6); // mixed
      expect(model.totalWidth, 12);
      model.toggleEmojiPresentationWidth();
      expect(model.totalWidth, 10);
      model.toggleEmojiPresentationWidth();
      expect(model.totalWidth, 12);

      // Invalid width values are ignored and constructor values are applied.
      model.setAmbiguousWidth(3);
      model.setEmojiPresentationWidth(0);
      expect(model.ambiguousWidth, 1);
      expect(model.emojiPresentationWidth, 2);
      final custom = example.UnicodeInspectorModel(
        ambiguousWidth: 2,
        emojiPresentationWidth: 1,
      );
      expect(custom.ambiguousWidth, 2);
      expect(custom.emojiPresentationWidth, 1);
      expect(uni.ambiguousWidth, 2);
      expect(uni.emojiPresentationWidth, 1);
      expect(
        custom.totalWidth,
        uni.stringWidth(example.UnicodeInspectorModel.presets.first.sample),
      );
    });

    test('editable text uses TextEditingBehavior and updates totals', () {
      final model = example.UnicodeInspectorModel(initialText: 'ab');
      expect(model.text, 'ab');
      expect(model.cursor, 2);
      expect(model.totalWidth, 2);

      expect(_type(model, 0x63), isFalse); // c
      expect(model.text, 'abc');
      expect(model.cursor, 3);
      expect(model.totalWidth, 3);

      expect(model.handleKey(const KeyMsg(Key(KeyType.backspace))), isFalse);
      expect(model.text, 'ab');
      expect(model.cursor, 2);

      model.handleKey(const KeyMsg(Key(KeyType.left)));
      expect(model.cursor, 1);
      expect(_type(model, 0x58), isFalse); // X
      expect(model.text, 'aXb');
      expect(model.cursor, 2);

      expect(_type(model, 0x6F22), isFalse); // 漢 (wide)
      expect(model.text, 'aX漢b');
      expect(model.totalWidth, 5);
      expect(model.rows[2].hint, 'CJK wide');
      expect(model.rows[2].width, 2);

      // q is editable text, not quit; release events are ignored.
      expect(_type(model, 0x71), isFalse);
      expect(model.text, 'aX漢qb');
      expect(
        model.handleKey(
          const KeyMsg(Key(KeyType.runes, runes: [0x7A], isRelease: true)),
        ),
        isFalse,
      );
      expect(model.text, 'aX漢qb');

      // Tab cycles presets and resets the editing buffer.
      model.selectPreset(1);
      expect(model.preset.name, 'zwj');
      expect(model.text, model.preset.sample);
      expect(model.cursor, model.graphemes.length);
      model.handleKey(const KeyMsg(Key(KeyType.tab)));
      expect(model.preset.name, 'keycaps');
      model.handleKey(const KeyMsg(Key(KeyType.tab, shift: true)));
      expect(model.preset.name, 'zwj');

      expect(model.handleKey(const KeyMsg(Key(KeyType.escape))), isTrue);
      expect(
        model.handleKey(
          const KeyMsg(Key(KeyType.runes, runes: [0x63], ctrl: true)),
        ),
        isTrue,
      );
      expect(
        model.handleKey(
          const KeyMsg(Key(KeyType.runes, runes: [0x71], ctrl: true)),
        ),
        isTrue,
      );
    });

    test('ctrl+t and ctrl+y toggle settings through handleKey', () {
      final model = example.UnicodeInspectorModel(presetIndex: 5);
      expect(model.totalWidth, 9);
      model.handleKey(
        const KeyMsg(Key(KeyType.runes, runes: [0x74], ctrl: true)),
      );
      expect(model.ambiguousWidth, 2);
      expect(model.totalWidth, 14);
      model.handleKey(
        const KeyMsg(Key(KeyType.runes, runes: [0x74], ctrl: true)),
      );
      expect(model.totalWidth, 9);
      model.selectPreset(0);
      model.handleKey(
        const KeyMsg(Key(KeyType.runes, runes: [0x79], ctrl: true)),
      );
      expect(model.emojiPresentationWidth, 1);
      expect(model.totalWidth, 5);
      expect(model.fallbackText(), contains('emojiPresentationWidth 1'));
    });

    test('TEA wrapper forwards keys and exposes a FrameView', () {
      final inspector = example.UnicodeInspectorModel(initialText: 'ab');
      final demo = example.UnicodeDemoModel(inspector: inspector);
      expect(demo.init(), isNull);
      expect(demo.view(), isA<FrameView>());
      expect((demo.view() as FrameView).content, contains('UNICODE INSPECTOR'));

      demo.update(const KeyMsg(Key(KeyType.runes, runes: [0x63])));
      expect(inspector.text, 'abc');
      demo.update(const KeyMsg(Key(KeyType.tab)));
      expect(inspector.preset.name, 'zwj');
      demo.update(const KeyMsg(Key(KeyType.runes, runes: [0x74], ctrl: true)));
      expect(inspector.ambiguousWidth, 2);
      final (_, cmd) = demo.update(const KeyMsg(Key(KeyType.escape)));
      expect(cmd, isNotNull);
    });
  });

  group('unicode demo render', () {
    test(
      'renders header, editable sample, breakdown rows, and footer',
      () async {
        final model = example.UnicodeInspectorModel();
        final renderer = await _render(
          example.UnicodeDemoModel(inspector: model).view(),
          width: 80,
          height: 24,
        );
        final text = _screenText(renderer);
        expect(text, contains('UNICODE'));
        expect(text, contains('preset 1/7:flags'));
        expect(text, contains('g:5'));
        expect(text, contains('cp:8'));
        expect(text, contains('w:8'));
        expect(text, contains('amb:1'));
        expect(text, contains('emoji:2'));
        expect(text, contains('text>'));
        expect(text, contains('category'));
        expect(text, contains('codepoints'));
        expect(text, contains('w=2'));
        expect(text, contains('U+1F1FA U+1F1F8'));
        expect(text, contains('flag'));
        expect(text, contains('ctrl+t:ambiguousWidth=1'));
        expect(text, contains('ctrl+y:emojiWidth=2'));
        expect(text, contains('esc:quit'));
        renderer.dispose();
      },
    );

    test('preset, toggles, and edits update rendered rows live', () async {
      final model = example.UnicodeInspectorModel();
      final demo = example.UnicodeDemoModel(inspector: model);

      model.selectPreset(1); // zwj
      final zwj = await _render(demo.view(), width: 80, height: 24);
      final zwjText = _screenText(zwj);
      expect(zwjText, contains('preset 2/7:zwj'));
      expect(zwjText, contains('ZWJ'));
      expect(zwjText, contains('U+1F468'));
      expect(zwjText, contains('U+200D'));
      zwj.dispose();

      model.selectPreset(5); // ambiguous
      final amb1 = await _render(demo.view(), width: 80, height: 24);
      final amb1Text = _screenText(amb1);
      expect(amb1Text, contains('w:9'));
      expect(amb1Text, contains('ambiguousWidth=1'));
      amb1.dispose();

      model.handleKey(
        const KeyMsg(Key(KeyType.runes, runes: [0x74], ctrl: true)),
      );
      final amb2 = await _render(demo.view(), width: 80, height: 24);
      final amb2Text = _screenText(amb2);
      expect(amb2Text, contains('w:14'));
      expect(amb2Text, contains('amb:2'));
      expect(amb2Text, contains('ambiguousWidth=2'));
      expect(amb2Text, isNot(amb1Text));
      amb2.dispose();

      model.selectPreset(0); // flags
      model.handleKey(
        const KeyMsg(Key(KeyType.runes, runes: [0x79], ctrl: true)),
      );
      final emoji1 = await _render(demo.view(), width: 80, height: 24);
      final emoji1Text = _screenText(emoji1);
      expect(emoji1Text, contains('w:5'));
      expect(emoji1Text, contains('emoji:1'));
      expect(emoji1Text, contains('emojiWidth=1'));
      emoji1.dispose();

      final editable = example.UnicodeInspectorModel(initialText: 'ab');
      editable.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x6F22])));
      final edited = await _render(
        example.UnicodeDemoModel(inspector: editable).view(),
        width: 80,
        height: 24,
      );
      final editedText = _screenText(edited);
      expect(editedText, contains('g:3'));
      expect(editedText, contains('cp:3'));
      expect(editedText, contains('w:4'));
      expect(editedText, contains('U+6F22'));
      expect(editedText, contains('CJK wide'));
      edited.dispose();
    });

    test('small and tiny layouts clip cleanly without throwing', () async {
      final model = example.UnicodeInspectorModel(presetIndex: 6); // mixed
      final narrow = await _render(
        example.UnicodeDemoModel(inspector: model).view(),
        width: 48,
        height: 10,
      );
      final narrowText = _screenText(narrow);
      expect(narrowText, contains('UNICODE'));
      expect(narrowText, contains('VS16'));
      expect(narrowText, contains('tab'));
      narrow.dispose();

      final tiny = await _render(
        example.UnicodeDemoModel(inspector: model).view(),
        width: 24,
        height: 4,
      );
      expect(_screenText(tiny).trim(), isNotEmpty);
      tiny.dispose();
    });
  });
}

bool _type(example.UnicodeInspectorModel model, int rune) =>
    model.handleKey(KeyMsg(Key(KeyType.runes, runes: [rune])));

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
