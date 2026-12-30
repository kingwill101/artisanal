import 'package:test/test.dart';
import 'package:ultraviolet/ultraviolet.dart';

void main() {
  tearDown(() {
    setEmojiPresentationWidth(2);
    setAmbiguousWidth(1);
  });

  group('grapheme clusters and index APIs', () {
    test('family, flag, combining, skin tone and keycap are single clusters', () {
      const samples = <String, int>{
        '👨‍👩‍👧‍👦': 1,
        '🇺🇸': 1,
        'e\u0301': 1,
        '👍🏽': 1,
        '❤️': 1,
        '1️⃣': 1,
        '👨‍👩‍👧‍👦x': 2,
        '🇺🇸x': 2,
        'e\u0301x': 2,
        '👍🏽x': 2,
      };
      for (final entry in samples.entries) {
        expect(
          graphemes(entry.key).length,
          entry.value,
          reason: 'cluster count for ${entry.key.runes.toList()}',
        );
      }
    });

    test('readGraphemeAt iterates by UTF-16 offset and always advances', () {
      for (final s in const [
        '👨‍👩‍👧‍👦x',
        '🇺🇸🇺',
        'e\u0301x',
        'a\u2060b',
        '漢字かな',
      ]) {
        final rebuilt = StringBuffer();
        var index = 0;
        var count = 0;
        while (index < s.length) {
          final r = readGraphemeAt(s, index);
          expect(r.grapheme, isNotEmpty);
          expect(r.nextIndex, greaterThan(index));
          expect(s.substring(index, r.nextIndex), r.grapheme);
          rebuilt.write(r.grapheme);
          index = r.nextIndex;
          count++;
        }
        expect(count, graphemes(s).length);
        expect(rebuilt.toString(), s);
      }
    });

    test('mid-cluster offsets return the containing cluster', () {
      const combining = 'e\u0301x';
      final insideCombining = readGraphemeAt(combining, 1);
      expect(insideCombining.grapheme, 'e\u0301');
      expect(insideCombining.nextIndex, 2);

      const family = '👨‍👩‍👧‍👦x';
      final insideFamily = readGraphemeAt(family, 3);
      expect(insideFamily.grapheme, '👨‍👩‍👧‍👦');
      expect(insideFamily.nextIndex, family.length - 1);

      final outOfRange = readGraphemeAt(combining, 99);
      expect(outOfRange.grapheme, '');
      expect(outOfRange.nextIndex, combining.length);
    });
  });

  group('display width', () {
    test('width table covers clusters, selectors, modifiers and combining marks', () {
      const cases = <String, int>{
        'hello': 5,
        '漢字': 4,
        'e\u0301': 1,
        '漢\u0301': 2,
        '⏳': 2,
        '👨‍👩‍👧‍👦': 2,
        '👍🏽': 2,
        '🇯🇵': 2,
        '❤️': 2,
        '1️⃣': 2,
        '❤‍❤': 2,
        '☀‍☁': 2,
        '❤‍❤︎': 1,
        '❤️‍🔥': 2,
        '☺️': 2,
        '☺︎': 1,
        '☕\uFE0E': 1,
        '☕\uFE0F': 2,
        'e\uFE0F': 1,
        '漢字かな': 8,
        '한국어': 6,
        'ﾊﾝｶｸ': 4,
        '\u1100\u1161\u11A8': 2,
        '\u0915\u093C': 1,
        'a\u2060b': 2,
        '\u{1F1FA}\u{1F1F8}': 2,
        '\u{1F1E6}': 2,
        '\u2713\uFE0F': 2,
        '\u{1F18E}': 2,
        '\u{1F100}': 1,
      };
      for (final entry in cases.entries) {
        expect(
          stringWidth(entry.key),
          entry.value,
          reason: 'width of ${entry.key.runes.toList()}',
        );
      }
    });

    test('format controls, combining marks and joiners are zero width', () {
      const zeroRunes = <int>[
        0x0301, // combining acute
        0x093C, // Devanagari nukta
        0x094D, // Devanagari virama
        0x0E31, // Thai mai han akat
        0x1161, // Hangul jungseong
        0x11A8, // Hangul jongseong
        0x200B, // ZWSP
        0x200C, // ZWNJ
        0x200D, // ZWJ
        0x200E, // LRM
        0x200F, // RLM
        0x2060, // word joiner
        0x2066, // LRI
        0xFE0E, // VS15
        0xFE0F, // VS16
        0xFEFF, // BOM
      ];
      for (final rune in zeroRunes) {
        expect(
          runeWidth(rune),
          0,
          reason: 'U+${rune.toRadixString(16).toUpperCase()}',
        );
      }
      expect(stringWidth('\u2060'), 0);
      expect(stringWidth('a\u200E\u2060b'), 2);
    });

    test('ambiguous width defaults to 1 and is configurable to 2', () {
      expect(ambiguousWidth, 1);
      expect(runeWidth(0x00B1), 1, reason: '±');
      expect(runeWidth(0x00B7), 1, reason: '·');
      expect(runeWidth(0x03B1), 1, reason: 'α');
      expect(runeWidth(0x2500), 1, reason: 'box drawing');
      expect(stringWidth('±·α'), 3);

      setAmbiguousWidth(2);
      expect(ambiguousWidth, 2);
      expect(runeWidth(0x00B1), 2);
      expect(runeWidth(0x00B7), 2);
      expect(runeWidth(0x03B1), 2);
      expect(runeWidth(0x2500), 2);
      expect(stringWidth('±·α'), 6);
      expect(stringWidth('A±'), 3);
      // Wide and zero-width tables still win over ambiguous.
      expect(stringWidth('漢'), 2);
      expect(stringWidth('e\u0301'), 1);
      expect(runeWidth(0x2060), 0);

      setAmbiguousWidth(3); // ignored
      expect(ambiguousWidth, 2);
      setAmbiguousWidth(1);
      expect(stringWidth('±·α'), 3);
    });

    test('changing ambiguous width invalidates cached string widths', () {
      const sample = '±×α';
      expect(stringWidth(sample), 3);
      setAmbiguousWidth(2);
      expect(stringWidth(sample), 6);
      setAmbiguousWidth(1);
      expect(stringWidth(sample), 3);
    });

    test('emojiPresentationWidth still controls emoji and selector widths', () {
      setEmojiPresentationWidth(1);
      expect(stringWidth('😀'), 1);
      expect(stringWidth('❤️'), 1);
      expect(stringWidth('👨‍👩‍👧‍👦'), 1);
      setEmojiPresentationWidth(2);
      expect(stringWidth('😀'), 2);
      expect(stringWidth('❤️'), 2);
    });
  });

  group('wrapTextLines / wrapText', () {
    const cases = <(String, int, List<String>)>[
      ('fix the flaky test', 10, ['fix the', 'flaky test']),
      ('abcdefghij', 4, ['abcd', 'efgh', 'ij']),
      ('one\n\ntwo', 10, ['one', '', 'two']),
      ('', 10, []),
      ('\n', 10, ['', '']),
      ('漢漢', 1, ['漢', '漢']),
      ('漢字漢字', 4, ['漢字', '漢字']),
      ('你abc', 3, ['你', 'abc']),
      ('한국어', 4, ['한국', '어']),
      ('❤‍❤x', 2, ['❤‍❤', 'x']),
      ('👨‍👩‍👧‍👦x', 2, ['👨‍👩‍👧‍👦', 'x']),
      ('Image\u00A01', 8, ['Image\u00A01']),
      ('Image\u00A01 two', 10, ['Image\u00A01', 'two']),
      ('ab\u00A0', 4, ['ab\u00A0']),
      ('a\u00A0b', 2, ['a\u00A0b']),
      ('a\u00A0b', 1, ['a\u00A0b']),
      ('a\u202Fb', 2, ['a\u202Fb']),
      ('a\u2060b', 2, ['a\u2060b']),
      ('ab   cd', 3, ['ab', ' cd']),
      ('a   b', 2, ['a', ' b']),
      ('ab\tcd', 2, ['ab', 'cd']),
      ('ab\tcd', 10, ['ab cd']),
    ];

    test('table-driven wrapping rules', () {
      for (final (text, width, expected) in cases) {
        expect(
          wrapTextLines(text, width),
          expected,
          reason: 'wrap ${text.runes.toList()} at $width',
        );
        expect(
          wrapText(text, width),
          expected.join('\n'),
          reason: 'wrapText ${text.runes.toList()} at $width',
        );
      }
    });

    test('custom breakpoints break and drop the breakpoint', () {
      expect(wrapTextLines('a-b-c', 2, breakpoints: '-'), ['a', 'b', 'c']);
      expect(wrapTextLines('a-b', 10, breakpoints: '-'), ['a-b']);
    });

    test('non-positive wrap width returns input from wrapText', () {
      expect(wrapText('abc', 0), 'abc');
      expect(wrapText('abc', -2), 'abc');
      expect(wrapTextLines('abc', 0), ['a', 'b', 'c']);
    });
  });

  group('truncateText', () {
    const cases = <(String, int, String, String)>[
      ('hello world', 8, '…', 'hello w…'),
      ('漢字漢字', 5, '…', '漢字…'),
      ('short', 8, '…', 'short'),
      ('a界b', 2, '…', 'a…'),
      ('界ab', 3, '…', '界…'),
      ('界ab', 2, '…', '…'),
      ('👨‍👩‍👧‍👦xy', 3, '…', '👨‍👩‍👧‍👦…'),
      ('👨‍👩‍👧‍👦xy', 2, '…', '…'),
      ('e\u0301xy', 2, '…', 'e\u0301…'),
      ('e\u0301xy', 1, '…', '…'),
      ('abcdef', 5, '...', 'ab...'),
      ('abc', 0, '…', ''),
      ('abc', 1, '..', ''),
      ('abc', 2, '..', '..'),
    ];

    test('table-driven truncation never splits clusters or wide chars', () {
      for (final (text, width, ellipsis, expected) in cases) {
        expect(
          truncateText(text, width, ellipsis: ellipsis),
          expected,
          reason: 'truncate ${text.runes.toList()} to $width',
        );
      }
    });

    test('output never exceeds the requested column width', () {
      const samples = [
        'hello world',
        '漢字漢字',
        'a界b',
        '👨‍👩‍👧‍👦xy',
        '🇺🇸🇯🇵x',
        '👍🏽x',
        'e\u0301xy',
        '±·α',
      ];
      for (final sample in samples) {
        for (var width = 1; width <= 8; width++) {
          final cut = truncateText(sample, width);
          expect(
            stringWidth(cut),
            lessThanOrEqualTo(width),
            reason: '$sample at $width -> $cut',
          );
          expect(cut.contains('\n'), isFalse);
        }
      }
    });

    test('ambiguous width applies to truncation too', () {
      setAmbiguousWidth(2);
      expect(truncateText('±·α', 3, ellipsis: ''), '±');
      expect(truncateText('±·α', 5, ellipsis: ''), '±·');
    });
  });

  group('wrapAnsiPreserving unicode behavior', () {
    test('breaks at CJK opportunities and tabs, and keeps NBSP attached', () {
      expect(wrapAnsiPreserving('你abc', 3), '你\nabc');
      expect(wrapAnsiPreserving('ab\tcd', 2), 'ab\ncd');
      expect(wrapAnsiPreserving('a\u00A0b', 2), 'a\u00A0b');
      expect(wrapAnsiPreserving('a\u00A0b', 1), 'a\u00A0b');
      expect(wrapAnsiPreserving('a\u2060b', 2), 'a\u2060b');
      expect(wrapAnsiPreserving('ab   cd', 3), 'ab\n cd');
    });

    test('preserves SGR state across a CJK break', () {
      const red = '\x1b[31m';
      const reset = UvAnsi.resetStyle;
      final wrapped = wrapAnsiPreserving('$red你abc$reset', 3);
      expect(wrapped, '$red你$reset\n${red}abc$reset');
    });

    test('preserves trailing spaces when no wrap break occurs', () {
      // Regression: fenced-code lines routed through wrapAnsiPreserving
      // must keep trailing spaces verbatim; trimming is for wrap breaks.
      expect(wrapAnsiPreserving('aa  bb ', 80), 'aa  bb ');
      expect(wrapTextLines('aa  bb ', 80), ['aa  bb ']);
      expect(wrapAnsiPreserving('ab   cd', 3), 'ab\n cd');
    });
  });
}
