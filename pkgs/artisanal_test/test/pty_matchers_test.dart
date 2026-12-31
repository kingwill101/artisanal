import 'dart:convert';

import 'package:artisanal_test/artisanal_test.dart';
import 'package:artisanal_test/src/pty/pty_screen.dart';
import 'package:test/test.dart';

PtyScreenSnapshot _snapshot(String output, {int columns = 20, int rows = 4}) {
  final driver = PtyScreenDriver(columns: columns, rows: rows);
  driver.feed(utf8.encode(output));
  return driver.snapshot();
}

String _failureMessage(Matcher matcher, Object? actual) {
  try {
    expect(actual, matcher);
  } on TestFailure catch (error) {
    return error.message ?? '';
  }
  fail('Expected $matcher to fail.');
}

void main() {
  group('hasText', () {
    test('matches text on the current screen', () {
      final snapshot = _snapshot('\x1b[31mhello\x1b[0m');
      expect(snapshot, hasText('hello'));
      expect(snapshot, hasText('ell'));
      expect(snapshot, isNot(hasText('missing')));
    });

    test('describes mismatch with excerpts, size, and escaped raw tail', () {
      final snapshot = _snapshot('\x1b[31mhello\x1b[0m', columns: 12, rows: 3);
      final message = _failureMessage(hasText('missing'), snapshot);
      expect(message, contains('did not find "missing"'));
      expect(message, contains('expected text excerpt:'));
      expect(message, contains('  | missing'));
      expect(message, contains('actual screen text excerpt:'));
      expect(message, contains('  | hello'));
      expect(message, contains('match coordinates: none'));
      expect(message, contains('screen size: 12x3'));
      expect(message, contains('raw output tail (escaped, last 256 bytes):'));
      expect(message, contains(r'\x1b[31mhello\x1b[0m'));
      expect(message, isNot(contains('\x1b')));
    });

    test('rejects non-snapshot values clearly', () {
      final message = _failureMessage(hasText('x'), 'not a snapshot');
      expect(message, contains('is not a PtyScreenSnapshot'));
      expect(message, contains('String'));
    });

    test('rejects empty search text eagerly', () {
      expect(() => hasText(''), throwsArgumentError);
      expect(() => findsText(''), throwsArgumentError);
    });
  });

  group('findsText', () {
    test('matches text anywhere and at requested coordinates', () {
      final snapshot = _snapshot('alpha\r\n  beta alpha', columns: 20);
      expect(snapshot, findsText('alpha'));
      expect(snapshot, findsText('alpha', row: 0, column: 0));
      expect(snapshot, findsText('alpha', row: 1, column: 7));
      expect(snapshot, findsText('beta', row: 1));
      expect(snapshot, isNot(findsText('alpha', row: 0, column: 7)));
    });

    test('describes coordinate mismatch with actual coordinates and cells', () {
      final snapshot = _snapshot('alpha\r\n  beta alpha', columns: 20);
      final message = _failureMessage(
        findsText('alpha', row: 0, column: 7),
        snapshot,
      );
      expect(
        message,
        contains('found "alpha" at row 0, column 0; row 1, column 7'),
      );
      expect(message, contains('but expected row 0, column 7'));
      expect(message, contains('expected row: 0'));
      expect(message, contains('changed row coordinate: 0'));
      expect(message, contains('expected column: 7'));
      expect(message, contains('changed column coordinate: 7'));
      expect(message, contains('expected text excerpt:'));
      expect(message, contains('actual screen text excerpt:'));
      expect(message, contains('screen size: 20x4'));
      expect(message, contains('raw output tail'));
    });

    test('describes missing text with excerpts and raw tail', () {
      final snapshot = _snapshot('alpha beta', columns: 14, rows: 2);
      final message = _failureMessage(
        findsText('gamma', row: 0, column: 3),
        snapshot,
      );
      expect(message, contains('did not find "gamma"'));
      expect(message, contains('match coordinates: none'));
      expect(message, contains('  | alpha beta'));
      expect(message, contains('screen size: 14x2'));
      expect(message, contains('raw output tail'));
    });
  });

  group('cellAt', () {
    test('matches char, style, and width including continuation cells', () {
      final snapshot = _snapshot('\x1b[1;31mA界', columns: 10, rows: 2);
      expect(snapshot, cellAt(0, 0, char: 'A'));
      expect(snapshot, cellAt(0, 0, width: 1));
      expect(
        snapshot,
        cellAt(
          0,
          0,
          char: 'A',
          width: 1,
          style: const PtyScreenStyle(bold: true, foreground: PtyBasicColor(1)),
        ),
      );
      expect(snapshot, cellAt(1, 0, char: '界', width: 2));
      expect(snapshot, cellAt(2, 0, char: '', width: 0));
      expect(snapshot, cellAt(1, 0, char: startsWith('界')));
      expect(snapshot, cellAt(0, 0, style: isA<PtyScreenStyle>()));
      expect(snapshot, isNot(cellAt(0, 0, char: 'B')));
    });

    test('describes mismatch with coordinate, expected/actual, and tail', () {
      final snapshot = _snapshot('\x1b[1;31mA界', columns: 10, rows: 2);
      final message = _failureMessage(
        cellAt(0, 0, char: 'B', width: 2),
        snapshot,
      );
      expect(message, contains('cell (0, 0) did not match'));
      expect(message, contains('changed cell coordinates: (0, 0)'));
      expect(message, contains('expected cell (0, 0): char="B", width=2'));
      expect(message, contains('actual cell (0, 0): char="A", width=1'));
      expect(message, contains('style=TerminalScreenStyle(fg=basic(1), bold)'));
      expect(message, contains('actual text excerpt (row 0):'));
      expect(message, contains('  | A界'));
      expect(message, contains('screen size: 10x2'));
      expect(message, contains('raw output tail'));
      expect(message, contains(r'\x1b[1;31m'));
      expect(message, isNot(contains('\x1b')));
    });

    test('describes style mismatch', () {
      final snapshot = _snapshot('\x1b[1mA', columns: 5, rows: 2);
      final message = _failureMessage(
        cellAt(0, 0, style: const PtyScreenStyle(italic: true)),
        snapshot,
      );
      expect(
        message,
        contains('expected cell (0, 0): style=TerminalScreenStyle(italic)'),
      );
      expect(message, contains('style=TerminalScreenStyle(bold)'));
    });

    test('describes out-of-bounds cells and wrong types', () {
      final snapshot = _snapshot('A', columns: 5, rows: 2);
      final outOfBounds = _failureMessage(cellAt(9, 0, char: 'A'), snapshot);
      expect(outOfBounds, contains('cell (9, 0) is outside screen bounds'));
      expect(outOfBounds, contains('screen size: 5x2'));
      expect(outOfBounds, contains('raw output tail'));

      final wrongType = _failureMessage(cellAt(0, 0, char: 'A'), 42);
      expect(wrongType, contains('is not a PtyScreenSnapshot'));
      expect(wrongType, contains('int'));
    });
  });

  group('hasStyle', () {
    const style = PtyScreenStyle(
      foreground: PtyBasicColor(1),
      background: PtyIndexedColor(17),
      underline: PtyUnderlineStyle.curly,
      bold: true,
    );

    test('matches partial style fields with exact values and matchers', () {
      expect(style, hasStyle(foreground: const PtyBasicColor(1)));
      expect(
        style,
        hasStyle(
          foreground: isA<PtyBasicColor>(),
          background: const PtyIndexedColor(17),
          underline: PtyUnderlineStyle.curly,
          bold: true,
        ),
      );
      expect(style, hasStyle(italic: false, foreground: isNotNull));
      expect(style, isNot(hasStyle(foreground: isNull)));
      expect(style, isNot(hasStyle(foreground: const PtyBasicColor(2))));
      expect(PtyScreenStyle.none, hasStyle(foreground: isNull, bold: false));
      expect(PtyScreenStyle.none, isNot(hasStyle(bold: true)));
    });

    test('describes mismatched fields and wrong types', () {
      final message = _failureMessage(
        hasStyle(foreground: const PtyBasicColor(2), bold: false),
        style,
      );
      expect(message, contains('style did not match'));
      expect(
        message,
        contains('expected style fields: foreground=basic(2), bold=false'),
      );
      expect(
        message,
        contains(
          'actual style: TerminalScreenStyle('
          'fg=basic(1), bg=indexed(17), underline=curly, bold)',
        ),
      );
      expect(message, contains('mismatched fields:'));
      expect(
        message,
        contains('foreground: expected basic(2), actual basic(1)'),
      );
      expect(message, contains('bold: expected false, actual true'));

      final wrongType = _failureMessage(hasStyle(bold: true), 'not a style');
      expect(wrongType, contains('is not a PtyScreenStyle'));
      expect(wrongType, contains('String'));
    });
  });

  group('hasCell', () {
    const cell = PtyScreenCell(
      char: 'A',
      width: 1,
      style: PtyScreenStyle(foreground: PtyBasicColor(1), bold: true),
    );

    test('matches char, width, style, and style fields', () {
      expect(cell, hasCell(char: 'A', foreground: const PtyBasicColor(1)));
      expect(cell, hasCell(char: 'A', width: 1, bold: true));
      expect(cell, hasCell(style: cell.style));
      expect(
        cell,
        hasCell(
          style: hasStyle(italic: false, foreground: isA<PtyBasicColor>()),
        ),
      );
      expect(cell, hasCell(char: startsWith('A')));
      expect(cell, isNot(hasCell(char: 'B')));
      expect(cell, isNot(hasCell(italic: true)));
    });

    test('describes mismatched fields and wrong types', () {
      final message = _failureMessage(
        hasCell(char: 'B', foreground: const PtyBasicColor(2)),
        cell,
      );
      expect(message, contains('cell did not match'));
      expect(message, contains('expected cell: char="B", foreground=basic(2)'));
      expect(message, contains('actual cell: char="A", width=1'));
      expect(message, contains('mismatched fields:'));
      expect(message, contains('char: expected "B", actual "A"'));
      expect(
        message,
        contains('foreground: expected basic(2), actual basic(1)'),
      );

      final wrongType = _failureMessage(hasCell(char: 'A'), 42);
      expect(wrongType, contains('is not a PtyScreenCell'));
      expect(wrongType, contains('int'));
    });
  });

  group('cellAt style fields', () {
    test('matches style fields and describes mismatched fields', () {
      final snapshot = _snapshot('\x1b[1;31;44mA', columns: 5, rows: 2);
      expect(
        snapshot,
        cellAt(
          0,
          0,
          char: 'A',
          foreground: const PtyBasicColor(1),
          background: const PtyBasicColor(4),
          bold: true,
          italic: false,
        ),
      );
      expect(
        snapshot,
        cellAt(
          0,
          0,
          foreground: isA<PtyBasicColor>(),
          underline: PtyUnderlineStyle.none,
        ),
      );
      expect(snapshot, isNot(cellAt(0, 0, foreground: const PtyBasicColor(2))));

      final message = _failureMessage(
        cellAt(0, 0, foreground: const PtyBasicColor(2), italic: true),
        snapshot,
      );
      expect(
        message,
        contains('expected cell (0, 0): foreground=basic(2), italic=true'),
      );
      expect(message, contains('mismatched fields:'));
      expect(
        message,
        contains('foreground: expected basic(2), actual basic(1)'),
      );
      expect(message, contains('italic: expected true, actual false'));
    });
  });

  group('matchesScreen', () {
    test('normalizes trailing spaces and blank trailing rows', () {
      final snapshot = _snapshot('one\r\ntwo\r\nthree', columns: 10, rows: 4);
      expect(snapshot, matchesScreen('one\ntwo\nthree'));
      expect(snapshot, matchesScreen('one  \ntwo   \nthree\n\n'));
    });

    test('fails with unified diff, changed cells, size, and escaped tail', () {
      final snapshot = _snapshot(
        '\x1b[31mone\x1b[0m\r\ntwo changed\r\nthree',
        columns: 12,
        rows: 3,
      );
      final message = _failureMessage(
        matchesScreen('one\ntwo\nthree'),
        snapshot,
      );
      expect(message, contains('screen text did not match expected'));
      expect(message, contains('screen size: 12x3'));
      expect(message, contains('--- expected screen'));
      expect(message, contains('+++ actual screen'));
      expect(message, contains('@@'));
      expect(message, contains('-two'));
      expect(message, contains('+two changed'));
      expect(message, contains('changed cells (x, y):'));
      expect(message, contains('(4, 1)'));
      expect(message, contains('raw output tail'));
      expect(message, contains(r'\x1b[31m'));
      expect(message, isNot(contains('\x1b')));
    });

    test('reports expected text that exceeds screen bounds', () {
      final snapshot = _snapshot('abc', columns: 5, rows: 2);
      final message = _failureMessage(
        matchesScreen('abcdef\nextra\nmore'),
        snapshot,
      );
      expect(message, contains('expected text exceeds screen bounds (5x2)'));
      expect(message, contains('changed cells (x, y):'));
    });

    test('matches only the current screen, not history', () {
      final snapshot = _snapshot(
        'old\x1b[2J\x1b[1;1Hnew',
        columns: 10,
        rows: 2,
      );
      expect(snapshot, matchesScreen('new'));
      expect(snapshot, isNot(matchesScreen('old')));
      final message = _failureMessage(matchesScreen('old'), snapshot);
      expect(message, contains('+new'));
      expect(message, contains('-old'));
    });

    test('unified diff is the ANSI-free default', () {
      final snapshot = _snapshot(
        '\x1b[31mone\x1b[0m\r\ntwo changed',
        columns: 20,
        rows: 3,
      );
      final message = _failureMessage(matchesScreen('one\ntwo'), snapshot);
      expect(message, contains('--- expected screen'));
      expect(message, contains('+++ actual screen'));
      expect(message, isNot(contains('side-by-side diff:')));
      expect(message, isNot(contains('\x1b')));
    });

    test('side-by-side diff is opt-in, bounded, and ANSI-free', () {
      final snapshot = _snapshot(
        '\x1b[31mone\x1b[0m\r\ntwo changed\r\nthree',
        columns: 20,
        rows: 4,
      );
      final message = _failureMessage(
        matchesScreen('one\ntwo\nthree', sideBySide: true, diffWidth: 60),
        snapshot,
      );
      expect(message, contains('side-by-side diff:'));
      expect(message, contains('--- expected screen'));
      expect(message, contains('+++ actual screen'));
      expect(message, contains('- two'));
      expect(message, contains('+ two changed'));
      expect(message, isNot(contains('\x1b')));

      final start = message.indexOf('side-by-side diff:');
      final end = message.indexOf('changed cells (x, y):');
      expect(start, greaterThanOrEqualTo(0));
      expect(end, greaterThan(start));
      final tableLines = message.substring(start, end).trimRight().split('\n');
      for (final line in tableLines) {
        // package:test prefixes continuation mismatch lines with indentation;
        // check the formatter's own bounded width.
        expect(line.trimLeft().length, lessThanOrEqualTo(60));
      }
    });

    test('side-by-side diff truncates long lines and validates width', () {
      final longLine = 'x' * 120;
      final snapshot = _snapshot(longLine, columns: 130, rows: 2);
      final message = _failureMessage(
        matchesScreen('short', sideBySide: true, diffWidth: 40),
        snapshot,
      );
      expect(message, contains('side-by-side diff:'));
      expect(message, contains('…'));
      for (final line in message.split('\n')) {
        if (line.contains(' | ')) {
          expect(line.trimLeft().length, lessThanOrEqualTo(40));
        }
      }
      expect(
        () => matchesScreen('x', sideBySide: true, diffWidth: 10),
        throwsArgumentError,
      );
    });
  });
}
