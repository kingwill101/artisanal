// Regression tests for Kitty APC width accounting in visible-length helpers.
//
// The Kitty Graphics Protocol encodes images as APC sequences:
//   ESC _ G <params> ; <data> ESC \
//
// The `c=N` parameter specifies how many terminal columns the image occupies.
// `Ansi.stripAnsi` should still remove control sequences entirely, but
// `Ansi.visibleLength` must account for Kitty display width so higher-level
// layout code measures image blocks correctly.

import 'package:test/test.dart';
import 'package:ultraviolet/ultraviolet.dart';

void main() {
  group('Ansi.visibleLength: Kitty APC width', () {
    test('stripAnsi removes Kitty APC payloads completely', () {
      const apc = '\x1b_Ga=T,q=2,f=32,c=10,r=4;AAAA\x1b\\';
      expect(Ansi.stripAnsi(apc), isEmpty);
    });

    test('Ansi.visibleLength of Kitty APC equals c= param', () {
      const apc = '\x1b_Ga=T,q=2,f=32,c=10,r=4;AAAA\x1b\\';
      expect(Ansi.visibleLength(apc), equals(10));
    });

    test('Kitty APC with c=1 reports width 1', () {
      const apc = '\x1b_Ga=T,q=2,c=1,r=1;DATA\x1b\\';
      expect(Ansi.visibleLength(apc), equals(1));
    });

    test('Kitty APC without c= param reports width 0', () {
      const apc = '\x1b_Ga=d,d=I,i=42,q=2\x1b\\'; // delete sequence
      expect(Ansi.visibleLength(apc), equals(0));
    });

    test('multi-chunk Kitty APC total width equals c= from first chunk', () {
      // Multi-chunk: first chunk carries c=10, subsequent chunks don't
      const chunk1 = '\x1b_Ga=T,q=2,f=32,c=10,r=4,m=1;DATA1\x1b\\';
      const chunk2 = '\x1b_Gm=0;DATA2\x1b\\';
      final apc = chunk1 + chunk2;
      expect(
        Ansi.visibleLength(apc),
        equals(10),
        reason: 'Multi-chunk Kitty APC width comes from first chunk c= param',
      );
    });

    test('text adjacent to Kitty APC has correct visibleLength', () {
      const apc = '\x1b_Ga=T,q=2,c=10,r=1;DATA\x1b\\';
      const line = '${apc}HELLO';
      // APC occupies 10 cells, "HELLO" occupies 5, total = 15
      expect(Ansi.visibleLength(line), equals(15));
    });

    test('non-Kitty APC is still stripped to empty', () {
      // An APC that doesn't start with 'G' is not Kitty graphics
      const apc = '\x1b_Xsome other protocol\x1b\\';
      expect(Ansi.visibleLength(apc), equals(0));
    });

    test('regular ANSI CSI still stripped normally', () {
      const csi = '\x1b[31mHELLO\x1b[0m';
      expect(Ansi.visibleLength(csi), equals(5));
    });
  });

  group('Ansi.visibleLength: BEL-terminated control strings', () {
    // BEL must terminate DCS/SOS/PM/APC spans exactly like ST: the
    // BEL form measures the same as the ST form of the same span.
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
      test('$name BEL-terminated span measures like ST form', () {
        final bel =
            '$introducer'
            'pay\x07X';
        final stForm =
            '$introducer'
            'pay$st'
            'X';
        expect(Ansi.visibleLength(stForm), equals(1));
        expect(Ansi.visibleLength(bel), equals(Ansi.visibleLength(stForm)));
        expect(Ansi.stripAnsi(bel), equals('X'));
      });
    }

    test('BEL-terminated span does not swallow following text', () {
      expect(Ansi.visibleLength('\x1b_pay\x07ab'), equals(2));
    });

    test('OSC BEL termination unchanged (7-bit and 8-bit)', () {
      expect(Ansi.visibleLength('\x1b]8;;u\x07X'), equals(1));
      expect(Ansi.visibleLength('\x1b]8;;u\x1b\\X'), equals(1));
      expect(Ansi.visibleLength('\x9d8;;u\x07X'), equals(1));
      expect(Ansi.visibleLength('\x9d8;;u\x9cX'), equals(1));
    });

    test('unterminated control strings still count as text', () {
      // No terminator: the span never matches, payload stays visible.
      expect(Ansi.visibleLength('\x1bPpay'), equals(4));
      expect(Ansi.visibleLength('\x1b_pay'), equals(4));
      expect(Ansi.visibleLength('\x90pay'), equals(3));
    });

    test('bare BEL outside a control string is unchanged', () {
      expect(Ansi.visibleLength('a\x07b'), equals(2));
    });

    test('Kitty APC keeps c= width under BEL terminator', () {
      const stForm = '\x1b_Ga=T,c=2;DATA\x1b\\';
      const bel = '\x1b_Ga=T,c=2;DATA\x07';
      const st8 = '\x9fGa=T,c=2;DATA\x9c';
      const bel8 = '\x9fGa=T,c=2;DATA\x07';
      expect(Ansi.visibleLength(stForm), equals(2));
      expect(Ansi.visibleLength(bel), equals(2));
      expect(Ansi.visibleLength(st8), equals(2));
      expect(Ansi.visibleLength(bel8), equals(2));
      expect(Ansi.visibleLength('${bel}HELLO'), equals(7));
      expect(Ansi.stripAnsi(bel), isEmpty);
    });

    test('Sixel DCS keeps 1-cell width under BEL terminator', () {
      const stForm = '\x1bPq#1;2x\x1b\\';
      const bel = '\x1bPq#1;2x\x07';
      const st8 = '\x90q#1;2x\x9c';
      const bel8 = '\x90q#1;2x\x07';
      expect(Ansi.visibleLength(stForm), equals(1));
      expect(Ansi.visibleLength(bel), equals(1));
      expect(Ansi.visibleLength(st8), equals(1));
      expect(Ansi.visibleLength(bel8), equals(1));
    });
  });

  group('Ansi: private-mode CSI spans', () {
    // CSI spans end at the first final byte (0x40-0x7E), so parameter
    // bytes outside [0-9;:] — the private prefixes ? < = > and
    // intermediates such as $ — are consumed like any other byte.
    for (final (name, seq) in [
      ('?25h', '\x1b[?25h'),
      ('?1049h', '\x1b[?1049h'),
      ('?996n', '\x1b[?996n'),
      ('>4;1m', '\x1b[>4;1m'),
      ('<u', '\x1b[<u'),
      ('=c', '\x1b[=c'),
      (r'?1049$p', '\x1b[?1049\$p'),
    ]) {
      test('$name measures zero width and strips', () {
        expect(Ansi.visibleLength('${seq}X'), equals(1), reason: name);
        expect(Ansi.stripAnsi('${seq}X'), equals('X'), reason: name);
      });
    }

    test('8-bit private CSI measures zero width and strips', () {
      expect(Ansi.visibleLength('\x9b?25hX'), equals(1));
      expect(Ansi.stripAnsi('\x9b?25hX'), equals('X'));
    });

    test('private CSI inside CJK text measures by glyph width', () {
      expect(Ansi.visibleLength('\x1b[?25h\u754c\u4e2d'), equals(4));
      expect(Ansi.stripAnsi('\x1b[?25h\u754c\u4e2d'), equals('\u754c\u4e2d'));
    });

    test('cut preserves private CSI spans inside the slice', () {
      expect(Ansi.cut('AB\x1b[?25hCD', 1, 3), equals('B\x1b[?25hC'));
      expect(Ansi.cut('AB\x1b[?25hCD', 0, 4), equals('AB\x1b[?25hCD'));
    });

    test('unterminated private CSI stays text', () {
      expect(Ansi.visibleLength('\x1b[?25'), equals(4));
      expect(Ansi.stripAnsi('\x1b[?25'), equals('\x1b[?25'));
    });
  });

  group('Ansi.consumeEscapeSequence: BEL-terminated device strings', () {
    test('DCS/APC/PM/SOS end at BEL like ST', () {
      for (final intro in ['P', '_', '^', 'X']) {
        final bel = '\x1b${intro}pay\x07X';
        final st = '\x1b${intro}pay\x1b\\X';
        // Index just past the terminator (the trailing X).
        expect(
          Ansi.consumeEscapeSequence(bel, 0),
          equals(6),
          reason: 'BEL form for ESC $intro',
        );
        expect(
          Ansi.consumeEscapeSequence(st, 0),
          equals(7),
          reason: 'ST form for ESC $intro',
        );
      }
    });

    test('unterminated device string consumes to end of text', () {
      expect(Ansi.consumeEscapeSequence('\x1bPpay', 0), equals(5));
      expect(Ansi.consumeEscapeSequence('\x1b_pay', 0), equals(5));
    });

    test('OSC still ends at BEL', () {
      expect(Ansi.consumeEscapeSequence('\x1b]8;;x\x07y', 0), equals(7));
    });
  });
}
