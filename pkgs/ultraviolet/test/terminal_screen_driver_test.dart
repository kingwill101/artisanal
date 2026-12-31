import 'dart:convert';

import 'package:ultraviolet/terminal.dart';
import 'package:test/test.dart';

TerminalScreenDriver _driver({int columns = 20, int rows = 5}) =>
    TerminalScreenDriver(columns: columns, rows: rows);

void _feed(TerminalScreenDriver driver, String text) =>
    driver.feed(utf8.encode(text));

void main() {
  group('printing and controls', () {
    test('handles plain text, CR, LF, BS, and tabs', () {
      final driver = _driver(columns: 20, rows: 4);
      _feed(driver, 'ab\r\ncd');
      expect(driver.snapshot().text, 'ab\ncd');

      _feed(driver, '\r\nef');
      expect(driver.snapshot().text, 'ab\ncd\nef');

      final bs = _driver(columns: 10, rows: 2);
      _feed(bs, 'abc\bX');
      expect(bs.snapshot().text, 'abX');

      final tab = _driver(columns: 20, rows: 2);
      _feed(tab, 'a\tb');
      expect(tab.snapshot().text, 'a       b');
      expect(tab.snapshot().cellAt(8, 0).char, 'b');

      final lf = _driver(columns: 10, rows: 3);
      _feed(lf, 'ab\ncd');
      expect(lf.snapshot().text, 'ab\n  cd');
    });

    test('defers autowrap until the next printable character', () {
      final driver = _driver(columns: 4, rows: 3);
      _feed(driver, 'abcd');
      // Writing the last column arms wrap but does not advance yet.
      expect(driver.snapshot().text, 'abcd');
      _feed(driver, 'X');
      expect(driver.snapshot().text, 'abcd\nX');
      expect(driver.snapshot().cellAt(0, 1).char, 'X');
    });

    test('DECAWM off overwrites the final column instead of wrapping', () {
      final driver = _driver(columns: 4, rows: 2);
      _feed(driver, '\x1b[?7lABCDE');
      expect(driver.snapshot().text, 'ABCE');
      _feed(driver, '\x1b[?7hF');
      expect(driver.snapshot().text, 'ABCF');
    });

    test('stores wide characters as lead and continuation cells', () {
      final driver = _driver(columns: 4, rows: 2);
      _feed(driver, '界a');
      final snapshot = driver.snapshot();
      expect(snapshot.text, '界a');
      expect(snapshot.cellAt(0, 0).char, '界');
      expect(snapshot.cellAt(0, 0).width, 2);
      expect(snapshot.cellAt(1, 0).width, 0);
      expect(snapshot.cellAt(1, 0).char, '');
      expect(snapshot.cellAt(1, 0).isContinuation, isTrue);
      expect(snapshot.cellAt(2, 0).char, 'a');
    });

    test('wraps a wide character that does not fit in the last column', () {
      final driver = _driver(columns: 3, rows: 2);
      _feed(driver, 'ab界');
      final snapshot = driver.snapshot();
      expect(snapshot.text, 'ab\n界');
      expect(snapshot.cellAt(0, 1).char, '界');
      expect(snapshot.cellAt(0, 1).width, 2);
      expect(snapshot.cellAt(2, 0).char, ' ');

      final noWrap = _driver(columns: 3, rows: 2);
      _feed(noWrap, '\x1b[?7lab界');
      expect(noWrap.snapshot().text, 'ab');
      expect(
        noWrap.snapshot().diagnostics.keys,
        contains('wide character does not fit'),
      );
    });

    test('splits decoding across chunk boundaries without corruption', () {
      final driver = _driver(columns: 10, rows: 2);
      final bytes = utf8.encode('a界b');
      for (final byte in bytes) {
        driver.feed(<int>[byte]);
      }
      expect(driver.snapshot().text, 'a界b');
      expect(driver.snapshot().diagnostics, isEmpty);
    });

    test('attaches a combining mark delivered in a later chunk', () {
      final driver = _driver(columns: 10, rows: 2);
      _feed(driver, 'e');
      _feed(driver, '\u0301');
      expect(driver.snapshot().text, 'e\u0301');
      expect(driver.snapshot().cellAt(0, 0).char, 'e\u0301');
      expect(driver.snapshot().cellAt(0, 0).width, 1);
      expect(driver.snapshot().diagnostics, isEmpty);
    });
  });

  group('cursor addressing', () {
    test('CUP, CUU/CUD/CUF/CUB move and clamp inside the screen', () {
      final driver = _driver(columns: 10, rows: 4);
      _feed(driver, 'X\x1b[3;4HY');
      expect(driver.snapshot().text, 'X\n\n   Y');

      _feed(driver, '\x1b[2A\x1b[3D');
      _feed(driver, 'Z');
      expect(driver.snapshot().cellAt(1, 0).char, 'Z');

      _feed(driver, '\x1b[99B\x1b[99CX');
      expect(driver.snapshot().cellAt(9, 3).char, 'X');
      _feed(driver, '\x1b[99A\x1b[99D#');
      expect(driver.snapshot().cellAt(0, 0).char, '#');
    });

    test('CHA, VPA, HPR, VPR, CNL, and CPL position the cursor', () {
      final driver = _driver(columns: 10, rows: 5);
      _feed(driver, '\x1b[5G\x1b[4dQ');
      expect(driver.snapshot().cellAt(4, 3).char, 'Q');

      _feed(driver, '\x1b[2a');
      _feed(driver, 'R');
      expect(driver.snapshot().cellAt(7, 3).char, 'R');

      _feed(driver, '\x1b[2e');
      _feed(driver, 'S');
      expect(driver.snapshot().cellAt(8, 4).char, 'S');

      _feed(driver, '\x1b[2F');
      _feed(driver, 'T');
      expect(driver.snapshot().cellAt(0, 2).char, 'T');

      _feed(driver, '\x1b[2E');
      _feed(driver, 'U');
      expect(driver.snapshot().cellAt(0, 4).char, 'U');
    });

    test('DECSC/DECRC, CSI s/u, and ?1048 save and restore position', () {
      final driver = _driver(columns: 10, rows: 4);
      _feed(driver, '\x1b[2;3H\x1b[31m\x1b7\x1b[4;8H\x1b8A');
      final first = driver.snapshot().cellAt(2, 1);
      expect(first.char, 'A');
      expect(first.style.foreground, const TerminalBasicColor(1));

      _feed(driver, '\x1b[3;5H\x1b[s\x1b[1;1H\x1b[uB');
      expect(driver.snapshot().cellAt(4, 2).char, 'B');

      _feed(driver, '\x1b[?1048h\x1b[1;1H\x1b[?1048lC');
      expect(driver.snapshot().cellAt(5, 2).char, 'C');
    });
  });

  group('erase', () {
    TerminalScreenDriver filled() {
      final driver = _driver(columns: 6, rows: 3);
      _feed(driver, 'abcdef\r\nghijkl\r\nmnopqr');
      return driver;
    }

    test('ED modes 0, 1, 2, and 3', () {
      final ed0 = filled();
      _feed(ed0, '\x1b[2;3H\x1b[0J');
      expect(ed0.snapshot().text, 'abcdef\ngh');

      final ed1 = filled();
      _feed(ed1, '\x1b[2;3H\x1b[1J');
      expect(ed1.snapshot().text, '\n   jkl\nmnopqr');

      final ed2 = filled();
      _feed(ed2, '\x1b[2J');
      expect(ed2.snapshot().text, '');

      final ed3 = filled();
      _feed(ed3, '\x1b[3J');
      expect(ed3.snapshot().text, '');
    });

    test('EL modes 0, 1, and 2', () {
      final el0 = filled();
      _feed(el0, '\x1b[2;2H\x1b[K');
      expect(el0.snapshot().text, 'abcdef\ng\nmnopqr');

      final el1 = filled();
      _feed(el1, '\x1b[2;3H\x1b[1K');
      expect(el1.snapshot().text, 'abcdef\n   jkl\nmnopqr');

      final el2 = filled();
      _feed(el2, '\x1b[2;2H\x1b[2K');
      expect(el2.snapshot().text, 'abcdef\n\nmnopqr');
    });

    test('ECH erases characters without moving the cursor', () {
      final driver = filled();
      _feed(driver, '\x1b[2;2H\x1b[2XZ');
      expect(driver.snapshot().text, 'abcdef\ngZ jkl\nmnopqr');
    });

    test('erase fills blanks with the current background color', () {
      final driver = filled();
      _feed(driver, '\x1b[41m\x1b[2;2H\x1b[K');
      final blank = driver.snapshot().cellAt(1, 1);
      expect(blank.char, ' ');
      expect(blank.style.background, const TerminalBasicColor(1));
      expect(blank.style.foreground, isNull);
      expect(blank.style.bold, isFalse);

      _feed(driver, '\x1b[0m\x1b[3;1H\x1b[K');
      expect(driver.snapshot().cellAt(0, 2).style, TerminalScreenStyle.none);
    });

    test('erasing half of a wide character clears both halves', () {
      final driver = _driver(columns: 6, rows: 2);
      _feed(driver, 'ab界cd\x1b[1;2H\x1b[2X');
      expect(driver.snapshot().text, 'a   cd');
      expect(driver.snapshot().cellAt(2, 0).char, ' ');
      expect(driver.snapshot().cellAt(2, 0).width, 1);
    });
  });

  group('SGR styles', () {
    test('tracks attributes, colors, underline styles, and resets', () {
      final driver = _driver(columns: 20, rows: 2);
      _feed(driver, '\x1b[1;3;4;31mA');
      final styled = driver.snapshot().cellAt(0, 0);
      expect(styled.char, 'A');
      expect(
        styled.style,
        const TerminalScreenStyle(
          bold: true,
          italic: true,
          underline: TerminalUnderlineStyle.single,
          foreground: TerminalBasicColor(1),
        ),
      );

      _feed(driver, '\x1b[0mB');
      expect(driver.snapshot().cellAt(1, 0).style, TerminalScreenStyle.none);

      _feed(driver, '\x1b[92;104mC');
      expect(
        driver.snapshot().cellAt(2, 0).style,
        const TerminalScreenStyle(
          foreground: TerminalBasicColor(2, bright: true),
          background: TerminalBasicColor(4, bright: true),
        ),
      );

      _feed(driver, '\x1b[38;5;200;48;5;17mD');
      expect(
        driver.snapshot().cellAt(3, 0).style,
        const TerminalScreenStyle(
          foreground: TerminalIndexedColor(200),
          background: TerminalIndexedColor(17),
        ),
      );

      _feed(driver, '\x1b[38;2;1;2;3;48;2;4;5;6mE');
      expect(
        driver.snapshot().cellAt(4, 0).style,
        const TerminalScreenStyle(
          foreground: TerminalRgbColor(1, 2, 3),
          background: TerminalRgbColor(4, 5, 6),
        ),
      );

      _feed(driver, '\x1b[0m\x1b[4:3;58:2::10:20:30mF');
      expect(
        driver.snapshot().cellAt(5, 0).style,
        const TerminalScreenStyle(
          underline: TerminalUnderlineStyle.curly,
          underlineColor: TerminalRgbColor(10, 20, 30),
        ),
      );
    });

    test('turns attributes and colors off without resetting everything', () {
      final driver = _driver(columns: 10, rows: 2);
      _feed(
        driver,
        '\x1b[1;2;3;4;5;6;7;8;9;31;42m'
        '\x1b[22;23;24;25;27;28;29;39;49mA',
      );
      final style = driver.snapshot().cellAt(0, 0).style;
      expect(style.bold, isFalse);
      expect(style.dim, isFalse);
      expect(style.italic, isFalse);
      expect(style.underline, TerminalUnderlineStyle.none);
      expect(style.blink, isFalse);
      expect(style.rapidBlink, isFalse);
      expect(style.reverse, isFalse);
      expect(style.hidden, isFalse);
      expect(style.strikethrough, isFalse);
      expect(style.foreground, isNull);
      expect(style.background, isNull);
    });

    test('unknown SGR codes are diagnosed and ignored', () {
      final driver = _driver(columns: 10, rows: 2);
      _feed(driver, '\x1b[1;123;31mX');
      final cell = driver.snapshot().cellAt(0, 0);
      expect(cell.style.bold, isTrue);
      expect(cell.style.foreground, const TerminalBasicColor(1));
      expect(
        driver.snapshot().diagnostics,
        containsPair('unsupported SGR 123', 1),
      );
    });
  });

  group('scrolling and margins', () {
    test('line feed at the bottom scrolls the screen up', () {
      final driver = _driver(columns: 5, rows: 3);
      _feed(driver, 'L1\r\nL2\r\nL3\r\nL4');
      expect(driver.snapshot().text, 'L2\nL3\nL4');
    });

    test('reverse index at the top scrolls down', () {
      final driver = _driver(columns: 5, rows: 3);
      _feed(driver, 'A\r\nB\r\nC\x1b[1;1H\x1bMZ');
      expect(driver.snapshot().text, 'Z\nA\nB');
    });

    test('SU and SD scroll by count', () {
      final driver = _driver(columns: 5, rows: 3);
      _feed(driver, 'A\r\nB\r\nC\x1b[2S');
      expect(driver.snapshot().text, 'C');
      _feed(driver, '\x1b[T');
      expect(driver.snapshot().text, '\nC');
    });

    test('DECSTBM confines scrolling to rows inside the region', () {
      final driver = _driver(columns: 5, rows: 4);
      _feed(driver, 'A\r\nB\r\nC\r\nD');
      _feed(driver, '\x1b[2;4r\x1b[4;1HX\n');
      expect(driver.snapshot().text, 'A\nC\nX');
    });

    test('IL and DL insert and delete lines inside the region', () {
      final driver = _driver(columns: 5, rows: 4);
      _feed(driver, 'A\r\nB\r\nC\r\nD');
      _feed(driver, '\x1b[2;1H\x1b[L');
      expect(driver.snapshot().text, 'A\n\nB\nC');
      _feed(driver, '\x1b[2;1H\x1b[M');
      expect(driver.snapshot().text, 'A\nB\nC');
    });
  });

  group('editing and repeat', () {
    test('ICH, DCH insert and delete characters', () {
      final driver = _driver(columns: 6, rows: 2);
      _feed(driver, 'abcdef\x1b[1;2H\x1b[2@');
      expect(driver.snapshot().text, 'a  bcd');
      _feed(driver, '\x1b[1;2H\x1b[2P');
      expect(driver.snapshot().text, 'abcd');
    });

    test('REP repeats the previous grapheme', () {
      final driver = _driver(columns: 6, rows: 2);
      _feed(driver, 'x\x1b[3b');
      expect(driver.snapshot().text, 'xxxx');
    });
  });

  group('alternate screen', () {
    test('restores the primary screen, cursor, and style on exit', () {
      final driver = _driver(columns: 8, rows: 3);
      _feed(driver, '\x1b[31mmain\x1b[?1049h');
      expect(driver.snapshot().text, '');
      _feed(driver, '\x1b[32malt\x1b[?1049l');
      expect(driver.snapshot().text, 'main');
      final cell = driver.snapshot().cellAt(0, 0);
      expect(cell.char, 'm');
      expect(cell.style.foreground, const TerminalBasicColor(1));
    });

    test('resizes both primary and alternate buffers', () {
      final driver = _driver(columns: 6, rows: 2);
      _feed(driver, 'abcdef\x1b[?1049halt');
      driver.resize(columns: 3, rows: 2);
      _feed(driver, '\x1b[?1049l');
      expect(driver.snapshot().text, 'abc');
    });
  });

  group('resize', () {
    test('keeps top-left content, adds blanks, and clamps the cursor', () {
      final driver = _driver(columns: 5, rows: 2);
      _feed(driver, 'abcde\r\nvwxyz');
      driver.resize(columns: 3, rows: 3);
      final snapshot = driver.snapshot();
      expect(snapshot.columns, 3);
      expect(snapshot.rows, 3);
      expect(snapshot.text, 'abc\nvwx');
      expect(snapshot.cellAt(2, 2).char, ' ');

      _feed(driver, '\x1b[3;3HZ');
      expect(driver.snapshot().cellAt(2, 2).char, 'Z');

      driver.resize(columns: 5, rows: 4);
      expect(driver.snapshot().text, 'abc\nvwx\n  Z');
    });

    test('clears a wide character cut at the right edge', () {
      final driver = _driver(columns: 4, rows: 2);
      _feed(driver, 'ab界');
      driver.resize(columns: 3, rows: 2);
      final snapshot = driver.snapshot();
      expect(snapshot.text, 'ab');
      expect(snapshot.cellAt(2, 0).char, ' ');
      expect(snapshot.cellAt(2, 0).width, 1);
    });
  });

  group('chunk boundaries and malformed input', () {
    test('byte-at-a-time feeding matches a single feed', () {
      const payload =
          'ab\x1b[1;31m红\x1b[0mcd\r\n'
          '\x1b[2;3Hxy\x1b]8;;https://example.com\x1b\\z\x1b[?1049h';
      final whole = _driver(columns: 12, rows: 4);
      _feed(whole, payload);
      final bytes = utf8.encode(payload);
      final chunked = _driver(columns: 12, rows: 4);
      for (final byte in bytes) {
        chunked.feed(<int>[byte]);
      }
      final wholeScreen = whole.snapshot();
      final chunkedScreen = chunked.snapshot();
      expect(chunkedScreen, equals(wholeScreen));
      expect(chunkedScreen.diagnostics, wholeScreen.diagnostics);
      expect(chunkedScreen.rawOutputTail, wholeScreen.rawOutputTail);
    });

    test('incomplete sequences do not render and resume on later chunks', () {
      final driver = _driver(columns: 10, rows: 2);
      _feed(driver, 'A\x1b[3');
      expect(driver.snapshot().text, 'A');
      _feed(driver, '1mB');
      expect(driver.snapshot().text, 'AB');
      expect(
        driver.snapshot().cellAt(1, 0).style.foreground,
        const TerminalBasicColor(1),
      );
    });

    test('OSC and DCS sequences split across chunks are consumed safely', () {
      final driver = _driver(columns: 10, rows: 2);
      _feed(driver, 'A\x1b]8;;https://example.com');
      expect(driver.snapshot().text, 'A');
      _feed(driver, '\x1b');
      expect(driver.snapshot().text, 'A');
      _feed(driver, '\\B');
      expect(driver.snapshot().text, 'AB');
      expect(driver.snapshot().diagnostics, isEmpty);

      final dcs = _driver(columns: 10, rows: 2);
      _feed(dcs, 'A\x1bPpayload');
      expect(dcs.snapshot().text, 'A');
      _feed(dcs, '\x1b\\B');
      expect(dcs.snapshot().text, 'AB');
      expect(
        dcs.snapshot().diagnostics,
        containsPair('unsupported DCS sequence', 1),
      );
    });

    test('incomplete UTF-8 stays pending instead of rendering garbage', () {
      final driver = _driver(columns: 10, rows: 2);
      final bytes = utf8.encode('€');
      driver.feed(bytes.sublist(0, 2));
      expect(driver.snapshot().text, '');
      expect(driver.snapshot().diagnostics, isEmpty);
      driver.feed(bytes.sublist(2));
      expect(driver.snapshot().text, '€');
      expect(driver.snapshot().diagnostics, isEmpty);
    });

    test('malformed UTF-8 renders replacement characters and is diagnosed', () {
      final driver = _driver(columns: 10, rows: 2);
      driver.feed(<int>[0xFF]);
      expect(driver.snapshot().text, '\uFFFD');
      expect(driver.snapshot().diagnostics, containsPair('malformed UTF-8', 1));

      driver.feed(<int>[0xE2, 0x28, 0xA1]);
      expect(driver.snapshot().text, '\uFFFD\uFFFD(\uFFFD');
      expect(driver.snapshot().diagnostics['malformed UTF-8'], 3);
    });

    test('unsupported escapes are diagnosed, never rendered as text', () {
      final driver = _driver(columns: 10, rows: 2);
      _feed(driver, 'A\x1b[99zB\x1bZC\x1b[?9999hD\x1b]999;x\x07E');
      expect(driver.snapshot().text, 'ABCDE');
      expect(
        driver.snapshot().diagnostics,
        allOf(
          containsPair('unsupported CSI 99z', 1),
          containsPair('unsupported ESC Z', 1),
          containsPair('unsupported DEC private mode 9999', 1),
          containsPair('unsupported OSC 999', 1),
        ),
      );
    });

    test('malformed CSI recovers at the next escape sequence', () {
      final driver = _driver(columns: 10, rows: 2);
      _feed(driver, '\x1b[1\x1b[31mX');
      expect(driver.snapshot().text, 'X');
      expect(
        driver.snapshot().cellAt(0, 0).style.foreground,
        const TerminalBasicColor(1),
      );
      expect(driver.snapshot().diagnostics, containsPair('malformed CSI', 1));
    });

    test('recognized-but-ignored sequences produce no diagnostics', () {
      final driver = _driver(columns: 10, rows: 2);
      _feed(
        driver,
        '\x1b[?25l\x1b[?1006h\x1b[?2004h\x1b[?1004h\x1b[?2026h'
        '\x1b[?2026l\x1b[?25h\x1b[>4;2u\x1b[<u\x1b[>c\x1b[6n'
        '\x1b]0;title\x07\x1b]8;;https://example.com\x1b\\'
        'ok\x1b]8;;\x1b\\',
      );
      expect(driver.snapshot().text, 'ok');
      expect(driver.snapshot().diagnostics, isEmpty);
    });

    test('raw output tail is bounded and preserves the newest bytes', () {
      final driver = _driver(columns: 10, rows: 2);
      final bytes = List<int>.generate(5000, (index) => index % 251);
      driver.feed(bytes);
      final tail = driver.snapshot().rawOutputTail;
      expect(tail.length, 4096);
      expect(tail, orderedEquals(bytes.sublist(bytes.length - 4096)));
    });
  });
}
