import 'package:artisanal/src/tui/bubbles/text_layout.dart';
import 'package:test/test.dart';

void main() {
  group('buildVisualLines', () {
    test('wraps emoji and flag clusters by display cells', () {
      final lines = buildVisualLines(
        [
          ['🇺🇸', 'a', '👍🏽', '👨‍👩‍👧‍👦'],
        ],
        softWrap: true,
        wrapWidthCells: 2,
      );

      expect(lines.map((line) => line.text).toList(), [
        '🇺🇸',
        'a',
        '👍🏽',
        '👨‍👩‍👧‍👦',
      ]);
      expect(lines.map((line) => line.displayWidth).toList(), [2, 1, 2, 2]);
    });

    test('wraps combining sequence as a single cell cluster', () {
      final lines = buildVisualLines(
        [
          ['e\u0301', 'x'],
        ],
        softWrap: true,
        wrapWidthCells: 1,
      );

      expect(lines.map((line) => line.text).toList(), ['e\u0301', 'x']);
      expect(lines.map((line) => line.displayWidth).toList(), [1, 1]);
    });
  });

  group('localCellXToGraphemeIndex', () {
    test('maps cells across wide and zero-width clusters', () {
      const text = 'a🇺🇸b';
      expect(localCellXToGraphemeIndex(text, 0), 0);
      expect(localCellXToGraphemeIndex(text, 1), 1, reason: 'before flag');
      expect(localCellXToGraphemeIndex(text, 2), 1, reason: 'mid flag');
      expect(localCellXToGraphemeIndex(text, 3), 2, reason: 'after flag');
      expect(localCellXToGraphemeIndex(text, 4), 3, reason: 'past end');
    });
  });
}
