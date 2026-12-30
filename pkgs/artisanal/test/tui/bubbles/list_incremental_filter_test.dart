import 'package:artisanal/bubbles.dart';
import 'package:artisanal/runtime.dart' show FrameTickMsg, Key, KeyMsg, KeyType;
import 'package:test/test.dart';

KeyMsg _rune(String text) => KeyMsg(Key(KeyType.runes, runes: text.codeUnits));

List<String> _labels(ListModel list) => [
  for (final item in list.visibleItems) item.filterValue(),
];

void main() {
  group('ListModel incremental filter integration', () {
    test('default filter preserves fuzzy matching, order, and highlights', () {
      final list = ListModel(
        items: [
          StringItem('banana'),
          StringItem('apple'),
          StringItem('cherry'),
        ],
      );

      list.update(_rune('/'));
      list.update(_rune('a'));
      expect(list.settingFilter, isTrue);
      expect(_labels(list), ['apple', 'banana']);
      expect(list.matchesForItem(0), [0]);
      expect(list.matchesForItem(1), [1]);

      // Query extension reuses the previous match candidates.
      list.update(_rune('n'));
      expect(_labels(list), ['banana']);
      expect(list.matchesForItem(0), [1, 2]);

      list.update(const KeyMsg(Key(KeyType.enter)));
      expect(list.isFiltered, isTrue);
      expect(_labels(list), ['banana']);

      list.resetFilter();
      expect(list.isFiltered, isFalse);
      expect(list.visibleItems.length, 3);
    });

    test('custom FilterFunc keeps the legacy batch path', () {
      final list = ListModel(
        items: [StringItem('alpha'), StringItem('beta'), StringItem('alps')],
        filter: (term, targets) => [
          for (var i = 0; i < targets.length; i++)
            if (targets[i].toLowerCase().startsWith(term.toLowerCase()))
              Rank(index: i),
        ],
      );

      list.update(_rune('/'));
      list.update(_rune('al'));
      expect(_labels(list), ['alpha', 'alps']);
      expect(list.matchesForItem(0), isEmpty);

      list.update(_rune('p'));
      expect(_labels(list), ['alpha', 'alps']);
    });

    test('replacing items while filtering rebuilds the engine', () {
      final list = ListModel(
        items: [StringItem('apple'), StringItem('banana')],
      );
      list.update(_rune('/'));
      list.update(_rune('b'));
      expect(_labels(list), ['banana']);

      list.setItems([StringItem('blueberry'), StringItem('apple')]);
      expect(_labels(list), ['blueberry']);
      expect(list.matchesForItem(0), [0]);
    });

    test('frame ticks are harmless after synchronous drain', () {
      final list = ListModel(
        items: [StringItem('apple'), StringItem('banana')],
      );
      list.update(_rune('/'));
      list.update(_rune('a'));
      final before = _labels(list);
      final (updated, _) = list.update(
        FrameTickMsg(
          time: DateTime(2024),
          frameNumber: 1,
          delta: const Duration(milliseconds: 16),
        ),
      );
      expect(identical(updated, list), isTrue);
      expect(_labels(updated), before);
    });
  });
}
