// Equivalence battery for the single-pass ESC/C1 path of
// Ansi.visibleLength.
//
// Expected values were recorded from the previous regex-based
// implementation (replaceAllMapped over ansiPattern, then grapheme
// measurement of the stripped string) over this corpus, so they pin
// the in-place scanner to exactly the old semantics: span boundaries
// (CSI to first final byte, BEL/ST-terminated strings, C1 forms,
// charset and DECsave/restore), unterminated spans staying text,
// display-control widths (kitty c=, sixel = 1), newlines inside
// consumed spans not splitting lines, and grapheme clusters intact or
// split across spans.

import 'package:test/test.dart';
import 'package:ultraviolet/ultraviolet.dart';

void main() {
  group('Ansi.visibleLength single-pass ESC/C1 equivalence', () {
    final cases = <(String, int)>[
      ('\x1b[31mred\x1b[0m', 3),
      ('\x1b[1m\x1b[31m\x1b[3mnested\x1b[0m\x1b[0mplain', 11),
      ('\x1b[4:3mcurly\x1b[58:2::1:2:3munder\x1b[0m', 10),
      ('\x1b[?25hAB', 2),
      ('\x1b[?1049\$pAB', 2),
      // Kitty graphics display widths.
      ('\x1b_Ga=T,c=3;DATA\x1b\\X', 4),
      ('\x1b_Ga=T,c=3;DATA\x07X', 4),
      ('\x9fGa=T,c=3;DATA\x9cX', 4),
      ('\x9fGa=p,c=2;DATA\x07X', 3),
      ('\x1b_Ga=T;DATA\x1b\\X', 1),
      ('\x1b_Ga=d,c=10;DATA\x1b\\X', 1),
      ('\x1b_Ga=T,c=x;DATA\x1b\\X', 1),
      ('\x1b_Ga=T,c=-2;DATA\x1b\\X', 1),
      ('\x1b_Ga=T,c=3;DA\nTA\x1b\\X', 4),
      // Sixel and other DCS spans.
      ('\x1bPq#1;2x\x1b\\X', 2),
      ('\x90q#1;2x\x07X', 2),
      ('\x1bPqline1\nline2\x1b\\X', 2),
      // OSC links, 7-bit and 8-bit.
      ('\x1b]8;;https://example.test\x07link\x1b]8;;\x07', 4),
      ('\x9d8;;https://example.test\x9clink\x9d8;;\x9c', 4),
      ('\x1b]ab\x1b[31mcd\x07X', 1),
      ('\x1b]ab\x1b[31mcd', 5),
      ('\x1b]never terminated', 17),
      // BEL-terminated device strings, every introducer.
      ('\x1bPpay\x07X', 1),
      ('\x1bXpay\x07X', 1),
      ('\x1b^pay\x07X', 1),
      ('\x1b_pay\x07X', 1),
      ('\x90pay\x07X', 1),
      ('\x98pay\x07X', 1),
      ('\x9epay\x07X', 1),
      ('\x9fpay\x07X', 1),
      ('\x1bPpay', 4),
      ('\x90pay', 3),
      // C1 CSI.
      ('\x9b31mred\x9b0m', 3),
      ('a\x9bb', 1),
      ('\x9b31', 2),
      ('\x9b[31mX', 4),
      // Malformed and unterminated forms stay text.
      ('\x1b[?25', 4),
      ('\x1b[', 1),
      ('\x1b', 0),
      ('\x1b[31\x1b[0mX', 3),
      ('\x1b[?5\x1b7', 3),
      ('\x1b[?5\x1b7x', 0),
      ('\x1bcAB', 3),
      ('\x1b\\AB', 3),
      ('\x1bOPAB', 4),
      ('\x1b(BAB', 2),
      ('\x1b(XAB', 4),
      ('\x1b7AB', 2),
      ('\x1b9AB', 3),
      // Newlines inside consumed spans do not split lines.
      ('\x1b[1;2;3mAB\x1b[31\nmCD', 4),
      ('\x1b]0;ti\ntle\x07AB', 2),
      // Tabs, CRs and controls in styled lines.
      ('\x1b[31mA\tB\x1b[0m', 2),
      ('\x1b[31mA\r\nBB\x1b[0m', 2),
      ('\x1b[31ma\x00b\x1fc\x7fd\x1b[0m', 4),
      ('a\x85\x1b[0mb', 2),
      // Wide glyphs and emoji, intact and split across spans.
      ('\x1b[31m\u4e2d\u6587\x1b[0m', 4),
      ('\x1b[31m\u{1F468}\u200D\u{1F469}\u200D\u{1F467}\u200D\u{1F466}\x1b[0m', 2),
      ('\u{1F468}\x1b[31m\u200D\u{1F469}\x1b[0m', 2),
      ('\u{1F44D}\x1b[31m\u{1F3FD}\x1b[0m', 2),
      ('\u{1F1FA}\x1b[31m\u{1F1F8}\x1b[0m', 2),
      ('\x1b[31m\u2764\uFE0Fx\x1b[0m', 3),
      ('\u2764\x1b[31m\uFE0Fx\x1b[0m', 3),
      ('e\x1b[31m\u0301x\x1b[0m', 2),
      ('1\x1b[31m\uFE0F\u20E3\x1b[0m', 2),
      // Multi-line.
      ('\x1b[31mab\ncdef\x1b[0m\ng', 4),
      ('\x1b_Ga=T,c=5;DATA\x1b\\\nxy', 5),
      ('\x1b[31m\x1b[0m\x1b[32m\x1b[0m', 0),
    ];

    for (final (input, expected) in cases) {
      test('visibleLength case == $expected', () {
        expect(Ansi.visibleLength(input), equals(expected));
      });
    }

    test('padToSize pads a kitty-bearing styled line by visible width', () {
      expect(
        padToSize('\x1b_Ga=T,c=3;DATA\x1b\\X', 6, 2),
        equals('\x1b_Ga=T,c=3;DATA\x1b\\X  \n      '),
      );
    });

    test('padToSize pads around a newline inside a consumed span', () {
      // visibleLength does not split at the span-internal newline, but
      // padToSize splits content on '\n' first; both keep old values.
      expect(Ansi.visibleLength('\x1b[31mAB\x1b[31\nmCD\x1b[0m'), equals(4));
      expect(
        padToSize('\x1b[31mAB\x1b[31\nmCD\x1b[0m', 6, 2),
        equals('\x1b[31mAB\x1b[31 \nmCD\x1b[0m   '),
      );
    });
  });
}
