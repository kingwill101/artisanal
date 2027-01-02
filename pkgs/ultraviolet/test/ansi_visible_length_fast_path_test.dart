// Characterization battery for Ansi.visibleLength.
//
// Expected values were captured from the regex-based implementation before
// the no-ESC fast path landed, so this file pins the fast path to exactly
// the old semantics across controls, tabs, line breaks, CJK, emoji
// sequences, combining marks and C1 bytes.

import 'package:test/test.dart';
import 'package:ultraviolet/ultraviolet.dart';

void main() {
  setUpAll(() {
    // Guard against global width-mode mutation leaking between tests in
    // this isolate; expected values below assume the defaults.
    setEmojiPresentationWidth(2);
    setAmbiguousWidth(1);
  });

  group('Ansi.visibleLength characterization (pre-fast-path values)', () {
    final cases = <(String, int)>[
      ('', 0),
      ('hello', 5),
      ('a\x07b', 2),
      ('a\tb', 2),
      ('\t', 0),
      ('a\rb', 2),
      ('a\r\nbb', 2),
      ('a\nbbb', 3),
      ('\n', 0),
      ('\n\n', 0),
      ('abc\n', 3),
      ('a\x00b\x1fc\x7fd', 4),
      (' \x20  ', 4),
      ('\x1b[31mred\x1b[0m', 3),
      ('\x1b[?25', 4),
      ('\x1bPpay', 4),
      ('\x90pay', 3),
      ('\u4e2d\u6587', 4),
      ('a\u4e2db', 4),
      ('\u{1F468}\u200D\u{1F469}\u200D\u{1F467}\u200D\u{1F466}', 2),
      ('\u{1F44D}\u{1F3FD}', 2),
      ('\u{1F1FA}\u{1F1F8}', 2),
      ('\u{1F1E6}', 2),
      ('e\u0301', 1),
      ('a\u0301b', 2),
      ('\u2764\uFE0F', 2),
      ('\u2708\uFE0F', 2),
      ('a\x85b', 2),
      ('a\x9bb', 1),
      ('\u00A0', 1),
      ('x\u00A0y', 3),
      ('\u{1F600}', 2),
      ('a\u{1F600}b', 4),
      ('\u{1F600}\u{1F600}', 4),
      ('caf\u00E9', 4),
      ('\u00E9\u00E9', 2),
      ('1\uFE0F\u20E3', 2),
      ('#\uFE0F\u20E3', 2),
      ('a\u200Db', 2),
      ('\u200D', 0),
      ('\uFE0F', 0),
      ('ab\nc\r\ndefg', 4),
      ('\r\n', 0),
      ('\r', 0),
      ('\x1b_Ga=T,c=3;DATA\x1b\\X', 4),
      ('\x1bPq#1;2x\x1b\\X', 2),
    ];

    for (final (input, expected) in cases) {
      test('visibleLength(${_repr(input)}) == $expected', () {
        expect(Ansi.visibleLength(input), equals(expected));
      });
    }

    test('single code units 0x00-0xFF match pre-fast-path widths', () {
      // 0x00-0x1F: 0 (controls, incl. ESC alone and tab), 0x20-0x7E: 1,
      // 0x7F: 0, 0x80-0x9F: 0 (C1 controls), 0xA0-0xFF: 1 except U+00AD: 0.
      for (var i = 0; i < 256; i++) {
        final expected =
            i < 0x20 || i == 0x7F || (i >= 0x80 && i <= 0x9F) || i == 0xAD
            ? 0
            : 1;
        expect(
          Ansi.visibleLength(String.fromCharCode(i)),
          equals(expected),
          reason: 'code unit 0x${i.toRadixString(16)}',
        );
      }
    });
  });

  group('Ansi.visibleLength ASCII fast path vs independent oracle', () {
    // Independent oracle for ESC-free ASCII: width is the widest
    // newline-separated segment counting only 0x20-0x7E. Tab, CR, BEL,
    // DEL and other controls count 0; a lone CR does not split lines
    // (it counts 0 either way, so CRLF normalization drops out).
    int oracle(String s) {
      var maxWidth = 0;
      var width = 0;
      for (var i = 0; i < s.length; i++) {
        final cu = s.codeUnitAt(i);
        if (cu == 0x0A) {
          if (width > maxWidth) maxWidth = width;
          width = 0;
        } else if (cu >= 0x20 && cu < 0x7F) {
          width++;
        }
      }
      return width > maxWidth ? width : maxWidth;
    }

    test('generated ESC-free ASCII strings (controls/tabs/CR/LF/DEL)', () {
      const alphabet = <int>[
        0x00,
        0x07,
        0x09,
        0x0A,
        0x0D,
        0x1F,
        0x20,
        0x21,
        0x41,
        0x61,
        0x7E,
        0x7F,
      ];
      var seed = 0x2545F491;
      int next() {
        seed = (seed * 1103515245 + 12345) & 0x7FFFFFFF;
        return seed;
      }

      for (var caseIndex = 0; caseIndex < 600; caseIndex++) {
        final length = next() % 48;
        final units = List<int>.generate(
          length,
          (_) => alphabet[next() % alphabet.length],
        );
        final input = String.fromCharCodes(units);
        expect(
          Ansi.visibleLength(input),
          equals(oracle(input)),
          reason: 'case $caseIndex units=$units',
        );
      }
    });

    test('generated plain non-ASCII strings stay on the unicode path', () {
      // CJK (width 2), accented letters (1), combining acute (0),
      // NBSP (1): composed cases with hand-computed widths, no ESC/C1.
      final cases = <(String, int)>[
        ('\u4e2d', 2),
        ('\u4e2d\u4e2d\u4e2d', 6),
        ('\u00e9\u4e2d\u00e9', 4),
        ('\u4e2d\n\u00e9\u00e9\u00e9', 3),
        ('a\u0301\u4e2d', 3),
        ('\u00A0\u4e2d', 3),
      ];
      for (final (input, expected) in cases) {
        expect(
          Ansi.visibleLength(input),
          equals(expected),
          reason: _repr(input),
        );
      }
    });
  });
}

String _repr(String s) {
  final buf = StringBuffer("'");
  for (var i = 0; i < s.length; i++) {
    final cu = s.codeUnitAt(i);
    if (cu == 0x27) {
      buf.write("\\'");
    } else if (cu < 0x20 || cu == 0x7F || (cu >= 0x80 && cu <= 0x9F)) {
      buf.write('\\x${cu.toRadixString(16).padLeft(2, '0')}');
    } else {
      buf.writeCharCode(cu);
    }
  }
  buf.write("'");
  return buf.toString();
}
