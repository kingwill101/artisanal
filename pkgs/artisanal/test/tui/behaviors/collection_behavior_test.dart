import 'package:artisanal/behaviors.dart';
import 'package:artisanal/runtime.dart' show KeyMsg;
import 'package:artisanal/terminal.dart' show Key, KeyType;
import 'package:test/test.dart';

import 'fake_behavior_context.dart';

class _Row {
  const _Row(
    this.id,
    this.label,
    this.group, {
    this.enabled = true,
    this.keywords = const <String>[],
  });

  final String id;
  final String label;
  final String? group;
  final bool enabled;
  final List<String> keywords;
}

ListSourceAdapter<_Row> _source(List<_Row> rows) {
  return ListSourceAdapter<_Row>(
    rows,
    keyOf: (row, _) => row.id,
    labelOf: (row, _) => row.label,
    keywordsOf: (row, _) => row.keywords,
    isEnabledOf: (row, _) => row.enabled,
  );
}

const List<_Row> _rows = <_Row>[
  _Row('apple', 'Apple', 'fruit', keywords: <String>['red']),
  _Row('banana', 'Banana', 'fruit'),
  _Row('carrot', 'Carrot', 'veg'),
  _Row('celery', 'Celery', 'veg', enabled: false),
];

CollectionBehavior<_Row> _collection(
  List<_Row> rows, {
  bool separatorBetweenGroups = true,
  CollectionSeparatorAfter<_Row>? separatorAfter,
}) {
  return CollectionBehavior<_Row>(
    source: _source(rows),
    groupOf: (_, row) => row.group,
    headerOf: (group) => switch (group) {
      'fruit' => 'Fruits',
      'veg' => 'Vegetables',
      _ => null,
    },
    separatorBetweenGroups: separatorBetweenGroups,
    separatorAfter: separatorAfter,
    separatorText: '---',
  );
}

void main() {
  group('CollectionBehavior rows', () {
    test('projects headers, items, separators, and disabled items', () {
      final collection = _collection(_rows);

      expect(collection.itemCount, 4);
      expect(collection.length, 4);
      expect(collection.rowCount, 7);
      expect(
        collection.rows.map((row) => row.kind).toList(),
        <CollectionRowKind>[
          CollectionRowKind.header,
          CollectionRowKind.item,
          CollectionRowKind.item,
          CollectionRowKind.separator,
          CollectionRowKind.header,
          CollectionRowKind.item,
          CollectionRowKind.item,
        ],
      );
      expect(collection.rows.map((row) => row.text).toList(), <String>[
        'Fruits',
        'Apple',
        'Banana',
        '---',
        'Vegetables',
        'Carrot',
        'Celery',
      ]);

      final header = collection.rowAt(0);
      expect(header.isHeader, isTrue);
      expect(header.isItem, isFalse);
      expect(header.item, isNull);
      expect(header.key, isNull);
      expect(header.sourceIndex, isNull);
      expect(header.enabled, isFalse);
      expect(header.isSelectable, isFalse);

      final separator = collection.rowAt(3);
      expect(separator.isSeparator, isTrue);
      expect(separator.text, '---');
      expect(separator.item, isNull);
      expect(separator.key, isNull);
      expect(separator.sourceIndex, isNull);
      expect(separator.enabled, isFalse);
      expect(separator.isSelectable, isFalse);

      final apple = collection.rowAt(1);
      expect(apple.isItem, isTrue);
      expect(apple.text, 'Apple');
      expect(apple.item, same(_rows[0]));
      expect(apple.key, 'apple');
      expect(apple.sourceIndex, 0);
      expect(apple.enabled, isTrue);
      expect(apple.isSelectable, isTrue);

      final celery = collection.rowAt(6);
      expect(celery.isItem, isTrue);
      expect(celery.enabled, isFalse);
      expect(celery.isSelectable, isFalse);
      expect(() => collection.rowAt(7), throwsRangeError);
      expect(() => collection.rowAt(-1), throwsRangeError);
    });

    test('maps item/navigation indices to row indices and back', () {
      final collection = _collection(_rows);

      expect(collection.rowIndexForItemIndex(0), 1);
      expect(collection.rowIndexForItemIndex(1), 2);
      expect(collection.rowIndexForItemIndex(2), 5);
      expect(collection.rowIndexForItemIndex(3), 6);
      expect(collection.rowIndexForItemIndex(-1), -1);
      expect(collection.rowIndexForItemIndex(4), -1);

      expect(collection.itemIndexForRowIndex(0), isNull);
      expect(collection.itemIndexForRowIndex(1), 0);
      expect(collection.itemIndexForRowIndex(2), 1);
      expect(collection.itemIndexForRowIndex(3), isNull);
      expect(collection.itemIndexForRowIndex(4), isNull);
      expect(collection.itemIndexForRowIndex(5), 2);
      expect(collection.itemIndexForRowIndex(6), 3);
      expect(collection.itemIndexForRowIndex(-1), isNull);
      expect(collection.itemIndexForRowIndex(7), isNull);
    });

    test('looks up rows by key and delegates ListSource accessors', () {
      final collection = _collection(_rows);

      expect(collection.rowIndexForKey('carrot'), 5);
      expect(collection.rowForKey('apple'), collection.rowAt(1));
      expect(collection.rowIndexForKey('missing'), -1);
      expect(collection.rowForKey('missing'), isNull);
      expect(collection.rowForKey(null), isNull);

      expect(collection.length, 4);
      expect(collection.keyAt(2), 'carrot');
      expect(collection.itemAt(2), same(_rows[2]));
      expect(collection.labelAt(0), 'Apple');
      expect(collection.isEnabled(3), isFalse);
      expect(collection.keywordsAt(0), <String>['red']);
      expect(collection.indexOfKey('banana'), 1);
    });

    test('defaults headers to group.toString and omits null headers', () {
      final collection = CollectionBehavior<_Row>(
        source: _source(const <_Row>[
          _Row('a', 'Alpha', 'one'),
          _Row('b', 'Beta', null),
          _Row('c', 'Gamma', 'two'),
        ]),
        groupOf: (_, row) => row.group,
      );

      expect(
        collection.rows.map((row) => '${row.kind.name}:${row.text}').toList(),
        <String>[
          'header:one',
          'item:Alpha',
          'item:Beta',
          'header:two',
          'item:Gamma',
        ],
      );
    });

    test('omits headers when headerOf returns null', () {
      final collection = CollectionBehavior<_Row>(
        source: _source(const <_Row>[
          _Row('a', 'Alpha', 'one'),
          _Row('b', 'Beta', 'two'),
        ]),
        groupOf: (_, row) => row.group,
        headerOf: (_) => null,
        separatorBetweenGroups: true,
        separatorText: '-',
      );

      expect(
        collection.rows.map((row) => '${row.kind.name}:${row.text}').toList(),
        <String>['item:Alpha', 'separator:-', 'item:Beta'],
      );
    });

    test('separatorAfter inserts separators without leading/trailing rows', () {
      final collection = CollectionBehavior<_Row>(
        source: _source(const <_Row>[
          _Row('a', 'Alpha', null),
          _Row('b', 'Beta', null),
          _Row('c', 'Gamma', null),
        ]),
        separatorAfter: (index, _) => index == 0 || index == 1 || index == 2,
        separatorText: '·',
      );

      expect(
        collection.rows.map((row) => '${row.kind.name}:${row.text}').toList(),
        <String>[
          'item:Alpha',
          'separator:·',
          'item:Beta',
          'separator:·',
          'item:Gamma',
        ],
      );
    });

    test('collapses group-boundary and predicate separators', () {
      final collection = _collection(const <_Row>[
        _Row('a', 'Alpha', 'fruit'),
        _Row('b', 'Beta', 'fruit'),
        _Row('c', 'Gamma', 'veg'),
      ], separatorAfter: (index, _) => index == 1);

      expect(
        collection.rows.map((row) => '${row.kind.name}:${row.text}').toList(),
        <String>[
          'header:Fruits',
          'item:Alpha',
          'item:Beta',
          'separator:---',
          'header:Vegetables',
          'item:Gamma',
        ],
      );
    });

    test('updateSource rebuilds rows and mappings', () {
      final collection = _collection(_rows);

      collection.updateSource(
        _source(const <_Row>[
          _Row('carrot', 'Carrot', 'veg'),
          _Row('apple', 'Apple', 'fruit'),
        ]),
      );

      expect(collection.itemCount, 2);
      expect(collection.rowCount, 5);
      expect(
        collection.rows.map((row) => '${row.kind.name}:${row.text}').toList(),
        <String>[
          'header:Vegetables',
          'item:Carrot',
          'separator:---',
          'header:Fruits',
          'item:Apple',
        ],
      );
      expect(collection.rowIndexForItemIndex(0), 1);
      expect(collection.rowIndexForItemIndex(1), 4);
      expect(collection.itemIndexForRowIndex(2), isNull);
      expect(collection.rowIndexForKey('apple'), 4);
      expect(collection.rowIndexForKey('banana'), -1);
    });

    test('rejects headerOf without groupOf', () {
      expect(
        () => CollectionBehavior<_Row>(
          source: _source(_rows),
          headerOf: (_) => 'Header',
        ),
        throwsA(isA<AssertionError>()),
      );
    });
  });

  group('CollectionBehavior navigation integration', () {
    test('ListNavigationBehavior operates on item rows only', () {
      final collection = _collection(_rows);
      final navigation = ListNavigationBehavior<_Row>(source: collection);
      final context = FakeBehaviorContext();

      expect(navigation.highlightIndex, 0);
      expect(navigation.highlightKey, 'apple');
      expect(
        collection
            .rowAt(collection.rowIndexForItemIndex(navigation.highlightIndex))
            .key,
        'apple',
      );

      navigation.moveDown(context);
      expect(navigation.highlightKey, 'banana');
      expect(navigation.highlightIndex, 1);
      expect(
        collection
            .rowAt(collection.rowIndexForItemIndex(navigation.highlightIndex))
            .sourceIndex,
        1,
      );

      // Carrot is the next enabled item; disabled Celery is skipped.
      navigation.moveDown(context);
      expect(navigation.highlightKey, 'carrot');
      expect(navigation.highlightIndex, 2);
      expect(collection.rowIndexForItemIndex(2), 5);

      navigation.moveDown(context);
      expect(navigation.highlightKey, 'carrot');
      navigation.moveUp(context);
      expect(navigation.highlightKey, 'banana');
      navigation.moveEnd(context);
      expect(navigation.highlightKey, 'carrot');
      navigation.moveHome(context);
      expect(navigation.highlightKey, 'apple');

      // Headers/separators are absent from the ListSource projection.
      expect(collection.isEnabled(0), isTrue);
      expect(collection.itemAt(0), same(_rows[0]));
      expect(collection.rows.where((row) => row.isHeader).length, 2);
      expect(collection.rows.where((row) => row.isSeparator).length, 1);
    });

    test('typeahead matches items but not headers or separators', () {
      final collection = _collection(_rows);
      final navigation = ListNavigationBehavior<_Row>(source: collection);
      final context = FakeBehaviorContext();

      final result = navigation.onKey(
        const KeyMsg(Key(KeyType.runes, runes: <int>[0x63])),
        context,
      );
      expect(result, isA<Handled>());
      expect(navigation.highlightKey, 'carrot');

      final headerOnly = navigation.onKey(
        const KeyMsg(Key(KeyType.runes, runes: <int>[0x46])),
        context,
      );
      expect(headerOnly, isA<Bubble>(), reason: 'Fruits header is not a row');
      expect(navigation.highlightKey, 'carrot');
    });

    test('activation proposes the highlighted item with its key and index', () {
      final collection = _collection(_rows);
      final navigation = ListNavigationBehavior<_Row>(source: collection);
      final context = FakeBehaviorContext();

      navigation.moveEnd(context);
      final result = navigation.onKey(
        const KeyMsg(Key(KeyType.enter)),
        context,
      );
      expect(result, isA<Handled>());
      final effect = (result as Handled).effects.single;
      expect(effect, isA<Emit>());
      final message = (effect as Emit).message;
      expect(message, isA<ListActivatedMsg<_Row>>());
      final activated = message as ListActivatedMsg<_Row>;
      expect(activated.index, 2);
      expect(activated.key, 'carrot');
      expect(activated.item, same(_rows[2]));
    });

    test('updateSource keeps navigation keyed highlight and row mapping', () {
      final collection = _collection(_rows);
      final navigation = ListNavigationBehavior<_Row>(source: collection);
      final context = FakeBehaviorContext();
      navigation.moveDown(context);
      navigation.moveDown(context);
      expect(navigation.highlightKey, 'carrot');

      collection.updateSource(
        _source(const <_Row>[
          _Row('new', 'New', 'veg'),
          _Row('carrot', 'Carrot', 'veg'),
          _Row('apple', 'Apple', 'fruit'),
        ]),
      );
      navigation.updateSource(collection);

      expect(navigation.highlightKey, 'carrot');
      expect(navigation.highlightIndex, 1);
      expect(collection.rowIndexForItemIndex(1), 2);
      expect(collection.rows.first.text, 'Vegetables');
    });
  });
}
