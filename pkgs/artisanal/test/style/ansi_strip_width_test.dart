import 'package:artisanal/artisanal.dart';
import 'package:test/test.dart';

void main() {
  group('ANSI stripping + width', () {
    test('Layout.stripAnsi removes OSC 8 hyperlinks (ST terminated)', () {
      const s = '\x1b]8;;https://example.com\x1b\\Hello\x1b]8;;\x1b\\';
      expect(Layout.stripAnsi(s), equals('Hello'));
    });

    test('Layout.visibleLength ignores OSC 8 hyperlinks', () {
      const s = '\x1b]8;;https://example.com\x1b\\Hello\x1b]8;;\x1b\\';
      expect(Layout.visibleLength(s), equals(5));
    });

    test('Layout.visibleLength ignores non-SGR CSI sequences', () {
      const s = '\x1b[2CHi\x1b[1D!';
      expect(Layout.visibleLength(s), equals(3));
      expect(Layout.stripAnsi(s), equals('Hi!'));
    });

    test('Style.stripAnsi removes OSC 8 hyperlinks (BEL terminated)', () {
      const s = '\x1b]8;;https://example.com\x07Hello\x1b]8;;\x07';
      expect(Style.stripAnsi(s), equals('Hello'));
    });

    test('Style.visibleLength ignores OSC 8 hyperlinks', () {
      const s = '\x1b]8;;https://example.com\x07Hello\x1b]8;;\x07';
      expect(Style.visibleLength(s), equals(5));
    });

    test('Layout.stripAnsi removes APC/PM/SOS (ST terminated)', () {
      const s =
          '\x1b_ignored apc\x1b\\'
          '\x1b^ignored pm\x1b\\'
          '\x1bXignored sos\x1b\\'
          'Hello';
      expect(Layout.stripAnsi(s), equals('Hello'));
      expect(Layout.visibleLength(s), equals(5));
    });

    test('Layout.visibleLength ignores 8-bit CSI sequences', () {
      const s = '\x9b2CHi\x9b1D!';
      expect(Layout.stripAnsi(s), equals('Hi!'));
      expect(Layout.visibleLength(s), equals(3));
    });

    test('Style.stripAnsi removes 8-bit OSC sequences (ST terminated)', () {
      const s = '\x9d8;;https://example.com\x9cHello\x9d8;;\x9c';
      expect(Style.stripAnsi(s), equals('Hello'));
      expect(Style.visibleLength(s), equals(5));
    });

    test('visible width handles adjacent 7-bit and 8-bit controls', () {
      const s =
          'A\x1b[31mB\x1b[0m'
          '\x9b1mC\x9b0m'
          '\x1b]8;;https://example.com\x07D\x1b]8;;\x1b\\'
          '\x9d8;;https://example.com\x9cE\x9d8;;\x9c'
          '\x1b(0F\x1b(B';
      expect(Layout.visibleLength(s), equals(6));
    });

    test('visible width leaves unterminated control strings measurable', () {
      const s = 'before\x1b]unterminated after';
      expect(Layout.visibleLength(s), equals(s.length - 1));
    });

    test('private-mode CSI measures zero width and strips', () {
      // CSI spans end at the first final byte, so ? < = > prefixes are
      // consumed (matching Ultraviolet's Ansi, which artisanal delegates to).
      for (final seq in [
        '\x1b[?25h',
        '\x1b[?1049h',
        '\x1b[>4;1m',
        '\x1b[<u',
        '\x1b[=c',
        '\x9b?25h',
      ]) {
        expect(Ansi.visibleLength('${seq}X'), equals(1), reason: seq);
        expect(Ansi.stripAnsi('${seq}X'), equals('X'), reason: seq);
        expect(Layout.visibleLength('${seq}X'), equals(1), reason: seq);
        expect(Layout.stripAnsi('${seq}X'), equals('X'), reason: seq);
      }
    });

    test('unterminated private CSI stays text', () {
      expect(Ansi.visibleLength('\x1b[?25'), equals(4));
      expect(Ansi.stripAnsi('\x1b[?25'), equals('\x1b[?25'));
    });

    group('BEL-terminated control strings', () {
      for (final (name, introducer, st) in [
        ('DCS 7-bit', '\x1bP', '\x1b\\'),
        ('SOS 7-bit', '\x1bX', '\x1b\\'),
        ('PM 7-bit', '\x1b^', '\x1b\\'),
        ('APC 7-bit', '\x1b_', '\x1b\\'),
        ('DCS 8-bit', '\x90', '\x9c'),
        ('SOS 8-bit', '\x98', '\x9c'),
        ('PM 8-bit', '\x9e', '\x9c'),
        ('APC 8-bit', '\x9f', '\x9c'),
      ]) {
        test('$name BEL span measures and strips like ST form', () {
          final bel = '${introducer}pay\x07X';
          final stForm = '${introducer}pay${st}X';
          expect(Ansi.visibleLength(stForm), equals(1));
          expect(Ansi.visibleLength(bel), equals(Ansi.visibleLength(stForm)));
          expect(Layout.visibleLength(bel), equals(1));
          expect(Ansi.stripAnsi(bel), equals('X'));
          expect(Layout.stripAnsi(bel), equals('X'));
        });
      }

      test('BEL-terminated span does not swallow following text', () {
        expect(Ansi.visibleLength('\x1b_pay\x07ab'), equals(2));
        expect(Ansi.visibleLength('\x90pay\x07ab'), equals(2));
      });

      test('unterminated control strings still count as text', () {
        expect(Ansi.visibleLength('\x1bPpay'), equals(4));
        expect(Ansi.visibleLength('\x1b_pay'), equals(4));
        expect(Ansi.visibleLength('\x90pay'), equals(3));
        expect(Ansi.stripAnsi('\x1bPpay'), equals('\x1bPpay'));
      });

      test('bare BEL outside a control string is unchanged', () {
        expect(Ansi.visibleLength('a\x07b'), equals(2));
        expect(Ansi.stripAnsi('a\x07b'), equals('a\x07b'));
      });

      test('Kitty APC keeps c= width under BEL terminator', () {
        const bel = '\x1b_Ga=T,c=2;DATA\x07';
        const bel8 = '\x9fGa=T,c=2;DATA\x07';
        expect(Ansi.visibleLength(bel), equals(2));
        expect(Ansi.visibleLength(bel8), equals(2));
        expect(Ansi.visibleLength('${bel}HELLO'), equals(7));
        expect(Layout.visibleLength(bel), equals(2));
        expect(Ansi.stripAnsi(bel), isEmpty);
      });

      test('Sixel DCS keeps 1-cell width under BEL terminator', () {
        expect(Ansi.visibleLength('\x1bPq#1;2x\x07'), equals(1));
        expect(Ansi.visibleLength('\x90q#1;2x\x07'), equals(1));
        expect(Layout.visibleLength('\x1bPq#1;2x\x07'), equals(1));
      });

      test('consumeEscapeSequence stops at BEL for control strings', () {
        const s = '\x1b_pay\x07X';
        expect(Ansi.consumeEscapeSequence(s, 0), equals(6));
        const s8 = '\x90pay\x07X';
        // 8-bit introducer is not ESC-led; consumeEscapeSequence is a
        // 7-bit-only scanner, so only the 7-bit form is asserted here.
        expect(s8.length, equals(6));
      });
    });
  });
}
