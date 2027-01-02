import 'package:test/test.dart';
import 'package:ultraviolet/ultraviolet.dart';

void main() {
  group('padToSize', () {
    test('truncates by height only, keeping the first lines', () {
      expect(padToSize('a\nb\nc', 1, 2), 'a\nb');
      expect(padToSize('a\nbbbbb\nc', 3, 2), 'a  \nbbbbb');
    });

    test('never truncates width', () {
      expect(padToSize('longer', 3, 1), 'longer');
      expect(padToSize('longer\nx', 2, 2), 'longer\nx ');
    });

    test('pads each line to the target width', () {
      expect(padToSize('ab\nc', 3, 2), 'ab \nc  ');
      expect(padToSize('x', 2, 3), 'x \n  \n  ');
    });

    test('returns content unchanged when already the exact size', () {
      expect(padToSize('ab\ncd', 2, 2), 'ab\ncd');
      expect(padToSize('', 0, 1), '');
    });

    test('measures ANSI styled lines by visible width', () {
      const styled = '\x1b[31m界\x1b[0m';
      const content = '$styled\nlonger\n';
      // The container composition parity cases, ported from
      // artisanal_widgets padToStackSize/padToWidth.
      expect(padToSize(content, 3, 4), '$styled \nlonger\n   \n   ');
      expect(padToSize(content, 2, 2), '$styled\nlonger');
      expect(padToSize('$styled\nab', 2, 2), '$styled\nab');
      expect(
        padToSize('\x1b[31mred\x1b[0m', 5, 1),
        '\x1b[31mred\x1b[0m  ',
      );
      expect(
        padToSize('\x1b]8;;https://example.test\x07link\x1b]8;;\x07', 6, 1),
        '\x1b]8;;https://example.test\x07link\x1b]8;;\x07  ',
      );
    });

    test('counts wide CJK and emoji glyphs as two cells', () {
      expect(padToSize('界', 4, 1), '界  ');
      expect(padToSize('界中', 3, 1), '界中');
      expect(padToSize('😀', 3, 1), '😀 ');
      expect(padToSize('e\u0301', 3, 1), 'e\u0301  ');
    });

    test('pads empty content to blank lines', () {
      expect(padToSize('', 0, 3), '\n\n');
      expect(padToSize('', 3, 2), '   \n   ');
      expect(padToSize('', 5, 1), '     ');
      expect(padToSize('a\n', 2, 2), 'a \n  ');
    });

    test('counts private-mode CSI sequences as zero width', () {
      expect(padToSize('\x1b[?25hAB', 4, 1), '\x1b[?25hAB  ');
      expect(padToSize('\x1b[?25lAB', 3, 1), '\x1b[?25lAB ');
      expect(
        padToSize('\x1b[31m\x1b[?25hAB\x1b[0m', 4, 1),
        '\x1b[31m\x1b[?25hAB\x1b[0m  ',
      );
    });

    test('counts bare controls as one cell in ESC-free ASCII lines', () {
      expect(padToSize('A\tB', 4, 1), 'A\tB ');
      expect(padToSize('A\x07B', 4, 1), 'A\x07B ');
      expect(padToSize('A\x7fB', 4, 1), 'A\x7fB ');
      expect(padToSize('A\rB', 4, 1), 'A\rB ');
    });

    test('matches the old scanner on mixed lines', () {
      // 8-bit CSI is consumed whole, as before.
      expect(padToSize('\x9b31mred\x9b0m', 5, 1), '\x9b31mred\x9b0m  ');
      // Controls in ANSI-bearing lines measured zero under the old
      // scanner (stringWidth path), unlike the ESC-free fast path.
      expect(
        padToSize('\x1b[31mA\tB\x1b[0m', 4, 1),
        '\x1b[31mA\tB\x1b[0m  ',
      );
      expect(padToSize('界\t', 3, 1), '界\t ');
      // Unterminated CSI stays text: ESC is 0, the rest counts.
      expect(padToSize('\x1b[31', 5, 1), '\x1b[31  ');
    });

    test('non-positive height yields an empty string', () {
      expect(padToSize('abc', 3, 0), '');
      expect(padToSize('abc', 3, -1), '');
      expect(padToSize('', 3, 0), '');
    });

    test('non-positive width pads nothing and appends empty lines', () {
      expect(padToSize('ab', 0, 2), 'ab\n');
      expect(padToSize('ab', -2, 2), 'ab\n');
      expect(padToSize('ab\ncd', 0, 1), 'ab');
    });
  });
}
