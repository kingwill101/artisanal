import 'dart:convert';
import 'dart:typed_data';

import 'package:ultraviolet/terminal.dart';
import 'package:test/test.dart';

TerminalScreenDriver _driver({int columns = 20, int rows = 4}) =>
    TerminalScreenDriver(columns: columns, rows: rows);

void _feed(TerminalScreenDriver driver, String text) =>
    driver.feed(utf8.encode(text));

void main() {
  group('TerminalScreenSnapshot', () {
    test('is detached from later output, erases, and resizes', () {
      final driver = _driver(columns: 10, rows: 3);
      _feed(driver, '\x1b[1;31mhello\x1b[0m');
      final snapshot = driver.snapshot();
      final originalCell = snapshot.cellAt(0, 0);
      final originalTail = Uint8List.fromList(snapshot.rawOutputTail);

      _feed(driver, '\x1b[2J\x1b[1;1H\x1b[32mnew\x1b[0m');
      driver.resize(columns: 4, rows: 1);

      expect(snapshot.text, 'hello');
      expect(snapshot.lines, <String>['hello']);
      expect(snapshot.columns, 10);
      expect(snapshot.rows, 3);
      expect(snapshot.cellAt(0, 0), equals(originalCell));
      expect(snapshot.cellAt(0, 0).char, 'h');
      expect(snapshot.cellAt(0, 0).style.bold, isTrue);
      expect(snapshot.cellAt(0, 0).style.foreground, const TerminalBasicColor(1));
      expect(snapshot.cellAt(4, 0).char, 'o');
      expect(snapshot.cellAt(5, 0).char, ' ');
      expect(snapshot.rawOutputTail, orderedEquals(originalTail));

      final later = driver.snapshot();
      expect(later.text, 'new');
      expect(later.columns, 4);
      expect(later.rows, 1);
      expect(later.rawOutputTail, isNot(orderedEquals(originalTail)));
    });

    test('copies caller byte buffers instead of retaining them', () {
      final driver = _driver(columns: 10, rows: 2);
      final bytes = <int>[...utf8.encode('abc')];
      driver.feed(bytes);
      bytes[0] = 0x58;
      expect(driver.snapshot().text, 'abc');
    });

    test('exposes unmodifiable diagnostic and raw-tail views', () {
      final driver = _driver(columns: 10, rows: 2);
      _feed(driver, '\x1b[99z');
      final snapshot = driver.snapshot();
      expect(() => snapshot.diagnostics['changed'] = 1, throwsUnsupportedError);
      expect(() => snapshot.rawOutputTail[0] = 0, throwsUnsupportedError);
      expect(() => snapshot.lines.add('x'), throwsUnsupportedError);
    });

    test('trims trailing blank cells and trailing blank rows in text', () {
      final driver = _driver(columns: 5, rows: 3);
      _feed(driver, 'hi');
      final snapshot = driver.snapshot();
      expect(snapshot.columns, 5);
      expect(snapshot.rows, 3);
      expect(snapshot.text, 'hi');
      expect(snapshot.lines, <String>['hi']);
      expect(snapshot.cellAt(0, 0).char, 'h');
      expect(snapshot.cellAt(2, 0).char, ' ');
      expect(snapshot.cellAt(2, 0).width, 1);
      expect(snapshot.cellAt(4, 2).style, TerminalScreenStyle.none);

      _feed(driver, '\x1b[2;1H x');
      expect(driver.snapshot().text, 'hi\n x');
      expect(driver.snapshot().lines, <String>['hi', ' x']);
    });

    test('cellAt returns immutable cells and checks bounds', () {
      final driver = _driver(columns: 3, rows: 2);
      _feed(driver, '\x1b[32mZ');
      final snapshot = driver.snapshot();
      final cell = snapshot.cellAt(0, 0);
      expect(cell.char, 'Z');
      expect(cell.width, 1);
      expect(cell.style.foreground, const TerminalBasicColor(2));
      expect(() => snapshot.cellAt(-1, 0), throwsRangeError);
      expect(() => snapshot.cellAt(3, 0), throwsRangeError);
      expect(() => snapshot.cellAt(0, -1), throwsRangeError);
      expect(() => snapshot.cellAt(0, 2), throwsRangeError);
    });

    test('findText reports match coordinates and end positions', () {
      final driver = _driver(columns: 12, rows: 3);
      _feed(driver, 'foo bar foo\r\nxfoo');
      final snapshot = driver.snapshot();
      final matches = snapshot.findText('foo');
      expect(matches, hasLength(3));
      expect(
        matches.map((m) => (m.row, m.column, m.endRow, m.endColumn)),
        <(int, int, int, int)>[(0, 0, 0, 3), (0, 8, 0, 11), (1, 1, 1, 4)],
      );
      expect(snapshot.hasText('bar foo'), isTrue);
      expect(snapshot.hasText('missing'), isFalse);
      expect(() => snapshot.findText(''), throwsArgumentError);
    });

    test('findText maps wide characters to display columns', () {
      final driver = _driver(columns: 10, rows: 2);
      _feed(driver, '界a界a');
      final snapshot = driver.snapshot();
      final matches = snapshot.findText('a');
      expect(matches, hasLength(2));
      expect(matches[0].column, 2);
      expect(matches[0].endColumn, 3);
      expect(matches[1].column, 5);
      expect(matches[1].endColumn, 6);

      final wide = snapshot.findText('界a');
      expect(wide, hasLength(2));
      expect(wide[0].column, 0);
      expect(wide[0].endColumn, 3);
      expect(wide[1].column, 3);
      expect(wide[1].endColumn, 6);
    });

    test('findText supports matches across rows', () {
      final driver = _driver(columns: 10, rows: 3);
      _feed(driver, 'ab\r\ncd');
      final matches = driver.snapshot().findText('b\nc');
      expect(matches, hasLength(1));
      expect(matches.single.row, 0);
      expect(matches.single.column, 1);
      expect(matches.single.endRow, 1);
      expect(matches.single.endColumn, 1);
    });


    test('copyToBuffer maps cells, colors, attributes, and wide cells', () {
      final driver = _driver(columns: 6, rows: 2);
      _feed(
        driver,
        '\x1b[1;3;4;31;44m界A\x1b[0m'
        '\x1b[38;5;200;48;2;10;20;30;58:2::1:2:3mB',
      );
      final snapshot = driver.snapshot();
      final buffer = Buffer.create(1, 1);
      snapshot.copyToBuffer(buffer);
      expect(buffer.width(), 6);
      expect(buffer.height(), 2);

      final lead = buffer.cellAt(0, 0)!;
      expect(lead.content, '界');
      expect(lead.width, 2);
      expect(lead.style.fg, const UvBasic16(1));
      expect(lead.style.bg, const UvBasic16(4));
      expect(lead.style.underline, UnderlineStyle.single);
      expect(lead.style.attrs & Attr.bold, isNonZero);
      expect(lead.style.attrs & Attr.italic, isNonZero);

      final continuation = buffer.cellAt(1, 0)!;
      expect(continuation.content, isEmpty);
      expect(continuation.width, 0);

      final second = buffer.cellAt(2, 0)!;
      expect(second.content, 'A');
      expect(second.style.fg, const UvBasic16(1));
      expect(second.style.bg, const UvBasic16(4));

      final rgb = buffer.cellAt(3, 0)!;
      expect(rgb.content, 'B');
      expect(rgb.style.fg, const UvIndexed256(200));
      expect(rgb.style.bg, const UvRgb(10, 20, 30));
      expect(rgb.style.underlineColor, const UvRgb(1, 2, 3));
      expect(rgb.style.attrs, 0);

      expect(buffer.cellAt(0, 1)!.content, ' ');
      expect(buffer.cellAt(0, 1)!.style.isZero, isTrue);
      buffer.dispose();
    });

    test(
      'equal snapshots compare cells and styles; diagnostics are separate',
      () {
        final first = _driver(columns: 4, rows: 2);
        final second = _driver(columns: 4, rows: 2);
        _feed(first, '\x1b[31mab\x1b[0m');
        _feed(second, '\x1b[31mab\x1b[0m');
        expect(first.snapshot(), equals(second.snapshot()));
        expect(first.snapshot().hashCode, second.snapshot().hashCode);

        _feed(second, '\x1b[99z');
        expect(second.snapshot(), equals(first.snapshot()));
        expect(second.snapshot().diagnostics, isNotEmpty);
        expect(first.snapshot().diagnostics, isEmpty);
      },
    );
  });
}
