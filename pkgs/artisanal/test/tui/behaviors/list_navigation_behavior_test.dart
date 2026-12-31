import 'package:artisanal/behaviors.dart';
import 'package:artisanal/runtime.dart' show Cmd, KeyMsg, Msg;
import 'package:artisanal/terminal.dart' show Key, KeyType;
import 'package:test/test.dart';

class _Row {
  const _Row(
    this.id,
    this.label, {
    this.keywords = const <String>[],
    this.enabled = true,
  });

  final String id;
  final String label;
  final List<String> keywords;
  final bool enabled;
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

class _CountingSource implements ListSource<_Row> {
  _CountingSource(List<_Row> rows) : _rows = rows;

  final List<_Row> _rows;

  int labelReads = 0;
  int keywordReads = 0;
  int enabledReads = 0;
  int itemReads = 0;

  @override
  int get length => _rows.length;

  @override
  Object keyAt(int index) => _rows[index].id;

  @override
  _Row itemAt(int index) {
    itemReads++;
    return _rows[index];
  }

  @override
  String labelAt(int index) {
    labelReads++;
    return _rows[index].label;
  }

  @override
  bool isEnabled(int index) {
    enabledReads++;
    return _rows[index].enabled;
  }

  @override
  List<String> keywordsAt(int index) {
    keywordReads++;
    return _rows[index].keywords;
  }

  @override
  int indexOfKey(Object? key) {
    for (var index = 0; index < _rows.length; index++) {
      if (_rows[index].id == key) return index;
    }
    return -1;
  }
}

class _FakeContext implements BehaviorContext {
  _FakeContext({this.isFocused = true, this.layout});

  @override
  String get ownerId => 'test-owner';

  @override
  bool isFocused;

  @override
  BehaviorLayout? layout;

  bool rebuildRequested = false;
  bool repaintRequested = false;
  int captureCount = 0;
  int releaseCount = 0;
  final List<Object> pushedLayers = <Object>[];
  final List<Object> poppedLayers = <Object>[];
  final List<BehaviorEffect> emitted = <BehaviorEffect>[];

  @override
  void requestRebuild() {
    rebuildRequested = true;
  }

  @override
  void requestRepaint() {
    repaintRequested = true;
  }

  @override
  void capturePointer() {
    captureCount++;
  }

  @override
  void releasePointer() {
    releaseCount++;
  }

  @override
  void pushLayer(Object layer) {
    pushedLayers.add(layer);
  }

  @override
  void popLayer(Object layer) {
    poppedLayers.add(layer);
  }

  @override
  LayerHost? get layerHost => null;

  @override
  String? get currentFocus =>
      throw UnsupportedError('test context has no focus registry');

  @override
  bool requestFocus(String focusId) =>
      throw UnsupportedError('test context has no focus registry');

  @override
  bool restoreFocus(String? focusId) =>
      throw UnsupportedError('test context has no focus registry');

  @override
  void emit(Msg message) {
    emitted.add(Emit(message));
  }

  @override
  void run(Cmd command) {
    emitted.add(Run(command));
  }
}

KeyMsg _key(KeyType type, {bool ctrl = false}) {
  return KeyMsg(Key(type, ctrl: ctrl));
}

KeyMsg _text(String text) {
  return KeyMsg(Key(KeyType.runes, runes: text.codeUnits));
}

void main() {
  group('ListSourceAdapter', () {
    test('projects length, keys, labels, keywords, and enabled state', () {
      final source = _source(const <_Row>[
        _Row('a', 'Alpha', keywords: <String>['first']),
        _Row('b', 'Beta', enabled: false),
      ]);

      expect(source.length, 2);
      expect(source.keyAt(0), 'a');
      expect(source.itemAt(1).label, 'Beta');
      expect(source.labelAt(0), 'Alpha');
      expect(source.keywordsAt(0), <String>['first']);
      expect(source.isEnabled(0), isTrue);
      expect(source.isEnabled(1), isFalse);
      expect(source.indexOfKey('b'), 1);
      expect(source.indexOfKey('missing'), -1);
      expect(() => source.itemAt(2), throwsRangeError);
    });

    test('defaults to index keys, labels, no keywords, and enabled rows', () {
      final source = ListSourceAdapter<String>(<String>['one', 'two']);

      expect(source.keyAt(1), 1);
      expect(source.labelAt(0), 'one');
      expect(source.keywordsAt(0), isEmpty);
      expect(source.isEnabled(0), isTrue);
      expect(source.indexOfKey(1), 1);
    });
  });

  group('ListNavigationBehavior navigation', () {
    test('moves with arrows and tracks highlight index and stable key', () {
      final behavior = ListNavigationBehavior<_Row>(
        source: _source(const <_Row>[
          _Row('a', 'Alpha'),
          _Row('b', 'Beta'),
          _Row('c', 'Gamma'),
        ]),
      );
      final context = _FakeContext();

      expect(behavior.highlightIndex, 0);
      expect(behavior.highlightKey, 'a');
      expect(behavior.highlightedItem?.label, 'Alpha');

      final down = behavior.onKey(_key(KeyType.down), context);
      expect(down, isA<Handled>());
      expect(behavior.highlightIndex, 1);
      expect(behavior.highlightKey, 'b');
      expect(context.rebuildRequested, isTrue);

      context.rebuildRequested = false;
      expect(behavior.onKey(_key(KeyType.down), context), isA<Handled>());
      expect(behavior.highlightIndex, 2);
      expect(context.rebuildRequested, isTrue);

      context.rebuildRequested = false;
      expect(behavior.onKey(_key(KeyType.down), context), isA<Handled>());
      expect(behavior.highlightIndex, 2);
      expect(context.rebuildRequested, isFalse);

      expect(behavior.onKey(_key(KeyType.up), context), isA<Handled>());
      expect(behavior.highlightIndex, 1);

      expect(behavior.onKey(_key(KeyType.home), context), isA<Handled>());
      expect(behavior.highlightIndex, 0);

      expect(behavior.onKey(_key(KeyType.end), context), isA<Handled>());
      expect(behavior.highlightIndex, 2);
    });

    test('wraps only when wrap is enabled', () {
      final source = _source(const <_Row>[
        _Row('a', 'Alpha'),
        _Row('b', 'Beta'),
        _Row('c', 'Gamma'),
      ]);
      final clamped = ListNavigationBehavior<_Row>(source: source);
      final wrapped = ListNavigationBehavior<_Row>(source: source, wrap: true);
      final context = _FakeContext();

      clamped.setHighlightIndex(0);
      clamped.moveUp(context);
      expect(clamped.highlightIndex, 0);
      clamped.setHighlightIndex(2);
      clamped.moveDown(context);
      expect(clamped.highlightIndex, 2);

      wrapped.setHighlightIndex(0);
      wrapped.moveUp(context);
      expect(wrapped.highlightIndex, 2);
      wrapped.moveDown(context);
      expect(wrapped.highlightIndex, 0);
    });

    test('skips disabled rows on navigation, home, end, and paging', () {
      final behavior = ListNavigationBehavior<_Row>(
        source: _source(const <_Row>[
          _Row('a', 'Alpha'),
          _Row('b', 'Beta', enabled: false),
          _Row('c', 'Gamma'),
          _Row('d', 'Delta', enabled: false),
          _Row('e', 'Epsilon'),
        ]),
        pageSize: 2,
      );
      final context = _FakeContext();

      expect(behavior.highlightIndex, 0);
      final beforeEnd = behavior.moveDown(context);
      expect(beforeEnd, isA<Handled>());
      expect(behavior.highlightIndex, 2);
      behavior.moveDown(context);
      expect(behavior.highlightIndex, 4);
      behavior.moveUp(context);
      expect(behavior.highlightIndex, 2);
      behavior.moveUp(context);
      expect(behavior.highlightIndex, 0);

      behavior.moveEnd(context);
      expect(behavior.highlightIndex, 4);
      behavior.moveHome(context);
      expect(behavior.highlightIndex, 0);

      behavior.movePageDown(context);
      expect(behavior.highlightIndex, 2);
      behavior.movePageDown(context);
      expect(behavior.highlightIndex, 4);
      behavior.movePageUp(context);
      expect(behavior.highlightIndex, 2);

      // Landing on a disabled row skips to an enabled row.
      final disabledLanding = ListNavigationBehavior<_Row>(
        source: _source(const <_Row>[
          _Row('a', 'Alpha'),
          _Row('b', 'Beta', enabled: false),
          _Row('c', 'Gamma'),
        ]),
        pageSize: 1,
      );
      disabledLanding.movePageDown(context);
      expect(disabledLanding.highlightIndex, 2);
    });

    test('returns Bubble when no row is enabled', () {
      final behavior = ListNavigationBehavior<_Row>(
        source: _source(const <_Row>[
          _Row('a', 'Alpha', enabled: false),
          _Row('b', 'Beta', enabled: false),
        ]),
      );
      final context = _FakeContext();

      expect(behavior.highlightIndex, -1);
      expect(behavior.highlightKey, isNull);
      expect(behavior.highlightedItem, isNull);
      expect(behavior.moveDown(context), isA<Bubble>());
      expect(behavior.activate(context), isA<Bubble>());
      expect(behavior.setHighlightIndex(0), isFalse);
    });

    test('page navigation uses layout page size ahead of option', () {
      final behavior = ListNavigationBehavior<_Row>(
        source: _source(const <_Row>[
          _Row('0', '0'),
          _Row('1', '1'),
          _Row('2', '2'),
          _Row('3', '3'),
          _Row('4', '4'),
          _Row('5', '5'),
        ]),
        pageSize: 2,
      );
      final context = _FakeContext(
        layout: const BehaviorLayout(width: 20, height: 4, pageSize: 3),
      );

      behavior.movePageDown(context);
      expect(behavior.highlightIndex, 3);

      final layoutContext = _FakeContext(
        layout: const BehaviorLayout(width: 20, height: 4),
      );
      behavior.onLayout(
        const BehaviorLayout(width: 20, height: 4, pageSize: 2),
        layoutContext,
      );
      behavior.movePageUp(layoutContext);
      expect(behavior.highlightIndex, 1);

      behavior.onLayout(
        const BehaviorLayout(width: 20, height: 4, pageSize: 4),
        layoutContext,
      );
      behavior.movePageDown(layoutContext);
      expect(behavior.highlightIndex, 5);
    });
  });

  group('ListNavigationBehavior sources', () {
    test('handles empty source and transitions to and from it', () {
      final behavior = ListNavigationBehavior<_Row>(
        source: _source(const <_Row>[]),
      );
      final context = _FakeContext();

      expect(behavior.highlightIndex, -1);
      expect(behavior.onKey(_key(KeyType.down), context), isA<Bubble>());
      expect(behavior.onKey(_key(KeyType.enter), context), isA<Bubble>());
      expect(behavior.onKey(_text('a'), context), isA<Bubble>());

      behavior.updateSource(
        _source(const <_Row>[_Row('a', 'Alpha'), _Row('b', 'Beta')]),
      );
      expect(behavior.highlightIndex, 0);
      expect(behavior.highlightKey, 'a');
      expect(behavior.onKey(_key(KeyType.down), context), isA<Handled>());
      expect(behavior.highlightIndex, 1);

      behavior.updateSource(_source(const <_Row>[]));
      expect(behavior.highlightIndex, -1);
      expect(behavior.highlightKey, isNull);
      expect(behavior.onKey(_key(KeyType.down), context), isA<Bubble>());
    });

    test('preserves highlight by stable key across reorder', () {
      final behavior = ListNavigationBehavior<_Row>(
        source: _source(const <_Row>[
          _Row('a', 'Alpha'),
          _Row('b', 'Beta'),
          _Row('c', 'Gamma'),
        ]),
      );
      final context = _FakeContext();
      behavior.setHighlightIndex(1);
      expect(behavior.highlightKey, 'b');

      behavior.updateSource(
        _source(const <_Row>[
          _Row('c', 'Gamma'),
          _Row('b', 'Beta'),
          _Row('a', 'Alpha'),
        ]),
      );
      expect(behavior.highlightKey, 'b');
      expect(behavior.highlightIndex, 1);
      expect(behavior.onKey(_key(KeyType.down), context), isA<Handled>());
      expect(behavior.highlightKey, 'a');
      expect(behavior.highlightIndex, 2);
    });

    test('clamps when the highlighted key disappears', () {
      final behavior = ListNavigationBehavior<_Row>(
        source: _source(const <_Row>[
          _Row('a', 'Alpha'),
          _Row('b', 'Beta'),
          _Row('c', 'Gamma'),
        ]),
      );
      behavior.setHighlightKey('c');
      expect(behavior.highlightIndex, 2);

      behavior.updateSource(
        _source(const <_Row>[_Row('a', 'Alpha'), _Row('b', 'Beta')]),
      );
      expect(behavior.highlightIndex, 1);
      expect(behavior.highlightKey, 'b');
    });

    test('setHighlightKey focuses a stable key when enabled', () {
      final behavior = ListNavigationBehavior<_Row>(
        source: _source(const <_Row>[
          _Row('a', 'Alpha'),
          _Row('b', 'Beta', enabled: false),
          _Row('c', 'Gamma'),
        ]),
      );

      expect(behavior.setHighlightKey('c'), isTrue);
      expect(behavior.highlightIndex, 2);
      expect(behavior.setHighlightKey('b'), isFalse);
      expect(behavior.setHighlightKey('missing'), isFalse);
      expect(behavior.highlightIndex, 2);
    });
  });

  group('ListNavigationBehavior typeahead', () {
    test('jumps by label prefix and keywords', () {
      final behavior = ListNavigationBehavior<_Row>(
        source: _source(const <_Row>[
          _Row('a', 'Apple'),
          _Row('b', 'Banana', keywords: <String>['yellow', 'fruit']),
          _Row('c', 'Blueberry'),
          _Row('d', 'Cherry'),
        ]),
      );
      final context = _FakeContext();

      expect(behavior.onKey(_text('b'), context), isA<Handled>());
      expect(behavior.highlightIndex, 1);
      expect(behavior.typeaheadQuery, 'b');

      expect(behavior.onKey(_text('l'), context), isA<Handled>());
      expect(behavior.highlightIndex, 2);
      expect(behavior.typeaheadQuery, 'bl');

      expect(behavior.onKey(_text('c'), context), isA<Bubble>());
      expect(behavior.highlightIndex, 2);
      expect(behavior.typeaheadQuery, isEmpty);

      expect(behavior.onKey(_text('c'), context), isA<Handled>());
      expect(behavior.highlightIndex, 3);

      behavior.tick(const Duration(seconds: 1));
      expect(behavior.typeaheadQuery, isEmpty);
      expect(behavior.onKey(_text('f'), context), isA<Handled>());
      expect(behavior.highlightIndex, 1);
      expect(behavior.typeaheadQuery, 'f');
      expect(behavior.onKey(_text('r'), context), isA<Handled>());
      expect(behavior.highlightIndex, 1);
      expect(behavior.typeaheadQuery, 'fr');
    });

    test('skips disabled typeahead matches', () {
      final behavior = ListNavigationBehavior<_Row>(
        source: _source(const <_Row>[
          _Row('a', 'Apple'),
          _Row('b', 'Banana', enabled: false),
          _Row('c', 'Blueberry'),
        ]),
      );
      final context = _FakeContext();

      expect(behavior.onKey(_text('b'), context), isA<Handled>());
      expect(behavior.highlightIndex, 2);
    });

    test('uses injected frame deltas for timeout and reset', () {
      final behavior = ListNavigationBehavior<_Row>(
        source: _source(const <_Row>[
          _Row('a', 'Apple'),
          _Row('b', 'Banana'),
          _Row('c', 'Cherry'),
        ]),
        typeaheadTimeout: const Duration(milliseconds: 100),
      );
      final context = _FakeContext();

      behavior.onKey(_text('b'), context);
      expect(behavior.highlightIndex, 1);
      expect(behavior.typeaheadQuery, 'b');

      behavior.onFrame(const Duration(milliseconds: 99), context);
      expect(behavior.typeaheadQuery, 'b');
      behavior.onFrame(const Duration(milliseconds: 1), context);
      expect(behavior.typeaheadQuery, isEmpty);
      expect(behavior.onKey(_text('a'), context), isA<Handled>());
      expect(behavior.highlightIndex, 0);
      expect(behavior.typeaheadQuery, 'a');
    });

    test('bubbles printable keys without scanning when disabled', () {
      final source = _CountingSource(const <_Row>[
        _Row('a', 'Apple'),
        _Row('b', 'Banana', keywords: <String>['yellow']),
        _Row('c', 'Blueberry'),
      ]);
      final behavior = ListNavigationBehavior<_Row>(
        source: source,
        typeaheadEnabled: false,
      );
      final context = _FakeContext();

      expect(behavior.typeaheadEnabled, isFalse);
      expect(behavior.highlightIndex, 0);
      final enabledBefore = source.enabledReads;
      expect(source.labelReads, 0);
      expect(source.keywordReads, 0);

      expect(behavior.onKey(_text('b'), context), isA<Bubble>());
      expect(behavior.onKey(_key(KeyType.space), context), isA<Bubble>());
      expect(behavior.onKey(_text('z'), context), isA<Bubble>());
      expect(behavior.highlightIndex, 0);
      expect(behavior.typeaheadQuery, isEmpty);
      expect(source.labelReads, 0);
      expect(source.keywordReads, 0);
      expect(source.enabledReads, enabledBefore);
      expect(source.itemReads, 0);
      expect(context.rebuildRequested, isFalse);

      // No timeout state accumulates while disabled.
      behavior.onFrame(const Duration(seconds: 1), context);
      expect(behavior.typeaheadQuery, isEmpty);

      // Navigation still works over the source and never reads labels.
      expect(behavior.onKey(_key(KeyType.down), context), isA<Handled>());
      expect(behavior.highlightIndex, 1);
      expect(source.labelReads, 0);
      expect(source.keywordReads, 0);
    });

    test(
      'updateOptions clears active typeahead and re-enabling scans again',
      () {
        final source = _CountingSource(const <_Row>[
          _Row('a', 'Apple'),
          _Row('b', 'Banana'),
          _Row('c', 'Cherry'),
        ]);
        final behavior = ListNavigationBehavior<_Row>(source: source);
        final context = _FakeContext();

        expect(behavior.typeaheadEnabled, isTrue);
        expect(behavior.onKey(_text('b'), context), isA<Handled>());
        expect(behavior.highlightIndex, 1);
        expect(behavior.typeaheadQuery, 'b');
        final labelsAfterFirstScan = source.labelReads;
        expect(labelsAfterFirstScan, greaterThan(0));

        behavior.updateOptions(typeaheadEnabled: false);
        expect(behavior.typeaheadEnabled, isFalse);
        expect(behavior.typeaheadQuery, isEmpty);

        expect(behavior.onKey(_text('a'), context), isA<Bubble>());
        expect(behavior.highlightIndex, 1);
        expect(source.labelReads, labelsAfterFirstScan);
        behavior.onFrame(const Duration(seconds: 1), context);
        expect(behavior.typeaheadQuery, isEmpty);

        behavior.updateOptions(typeaheadEnabled: true);
        expect(behavior.typeaheadEnabled, isTrue);
        expect(behavior.onKey(_text('a'), context), isA<Handled>());
        expect(behavior.highlightIndex, 0);
        expect(behavior.typeaheadQuery, 'a');
        expect(source.labelReads, greaterThan(labelsAfterFirstScan));
      },
    );

    test('resets prefix on navigation and rejects modified keys', () {
      final behavior = ListNavigationBehavior<_Row>(
        source: _source(const <_Row>[
          _Row('a', 'Apple'),
          _Row('b', 'Banana'),
          _Row('c', 'Cherry'),
        ]),
      );
      final context = _FakeContext();

      behavior.onKey(_text('b'), context);
      expect(behavior.typeaheadQuery, 'b');
      behavior.onKey(_key(KeyType.down), context);
      expect(behavior.typeaheadQuery, isEmpty);

      final modified = behavior.onKey(
        const KeyMsg(Key(KeyType.runes, runes: <int>[0x63], ctrl: true)),
        context,
      );
      expect(modified, isA<Bubble>());
      expect(behavior.typeaheadQuery, isEmpty);
    });
  });

  group('ListNavigationBehavior horizontal mode', () {
    test('never runs typeahead over the source', () {
      final source = _CountingSource(const <_Row>[
        _Row('a', 'Apple'),
        _Row('b', 'Banana'),
      ]);
      final behavior = ListNavigationBehavior<_Row>(
        source: source,
        axis: ListNavigationAxis.horizontal,
      );
      final context = _FakeContext();

      expect(behavior.typeaheadEnabled, isTrue);
      final enabledBefore = source.enabledReads;
      expect(behavior.onKey(_text('b'), context), isA<Bubble>());
      expect(behavior.onKey(_key(KeyType.space), context), isA<Bubble>());
      expect(behavior.highlightIndex, 0);
      expect(behavior.typeaheadQuery, isEmpty);
      expect(source.labelReads, 0);
      expect(source.keywordReads, 0);
      expect(source.enabledReads, enabledBefore);

      expect(behavior.onKey(_key(KeyType.right), context), isA<Handled>());
      expect(behavior.highlightIndex, 1);
      expect(source.labelReads, 0);
      expect(source.keywordReads, 0);
    });

    test('moves left/right, honors wrap, and skips disabled items', () {
      final compact = ListNavigationBehavior<_Row>(
        source: _source(const <_Row>[
          _Row('a', 'Alpha'),
          _Row('b', 'Beta', enabled: false),
          _Row('c', 'Gamma'),
          _Row('d', 'Delta'),
        ]),
        axis: ListNavigationAxis.horizontal,
      );
      final wrapping = ListNavigationBehavior<_Row>(
        source: _source(const <_Row>[
          _Row('a', 'Alpha'),
          _Row('b', 'Beta', enabled: false),
          _Row('c', 'Gamma'),
        ]),
        axis: ListNavigationAxis.horizontal,
        wrap: true,
      );
      final context = _FakeContext();

      expect(compact.highlightKey, 'a');
      expect(compact.onKey(_key(KeyType.right), context), isA<Handled>());
      expect(compact.highlightKey, 'c', reason: 'disabled Beta is skipped');
      compact.onKey(_key(KeyType.right), context);
      expect(compact.highlightKey, 'd');
      compact.onKey(_key(KeyType.right), context);
      expect(compact.highlightKey, 'd', reason: 'no wrap keeps edge');
      compact.onKey(_key(KeyType.left), context);
      expect(compact.highlightKey, 'c');
      compact.onKey(_key(KeyType.home), context);
      expect(compact.highlightKey, 'a');
      compact.onKey(_key(KeyType.end), context);
      expect(compact.highlightKey, 'd');

      expect(wrapping.onKey(_key(KeyType.left), context), isA<Handled>());
      expect(wrapping.highlightKey, 'c', reason: 'wrap left to last');
      expect(wrapping.onKey(_key(KeyType.right), context), isA<Handled>());
      expect(wrapping.highlightKey, 'a', reason: 'wrap right to first');
    });

    test('leaves vertical keys and printable text to the host', () {
      final behavior = ListNavigationBehavior<_Row>(
        source: _source(const <_Row>[_Row('a', 'Alpha'), _Row('b', 'Beta')]),
        axis: ListNavigationAxis.horizontal,
      );
      final context = _FakeContext();

      expect(behavior.onKey(_key(KeyType.down), context), isA<Bubble>());
      expect(behavior.onKey(_key(KeyType.up), context), isA<Bubble>());
      expect(behavior.onKey(_key(KeyType.pageDown), context), isA<Bubble>());
      expect(behavior.onKey(_key(KeyType.space), context), isA<Bubble>());
      expect(behavior.onKey(_text('b'), context), isA<Bubble>());
      expect(behavior.highlightKey, 'a');

      final activated = behavior.onKey(_key(KeyType.enter), context);
      expect(activated, isA<Handled>());
      final effect = (activated as Handled).effects.single as Emit;
      expect((effect.message as ListActivatedMsg<_Row>).key, 'a');
    });

    test('axis can be rebound after construction', () {
      final behavior = ListNavigationBehavior<_Row>(
        source: _source(const <_Row>[_Row('a', 'Alpha'), _Row('b', 'Beta')]),
      );
      final context = _FakeContext();

      expect(behavior.axis, ListNavigationAxis.vertical);
      behavior.updateOptions(axis: ListNavigationAxis.horizontal, wrap: true);
      expect(behavior.axis, ListNavigationAxis.horizontal);
      expect(behavior.onKey(_key(KeyType.left), context), isA<Handled>());
      expect(behavior.highlightKey, 'b');
    });
  });

  group('ListNavigationBehavior activation and boundaries', () {
    test('proposes activation with an Emit effect', () {
      final behavior = ListNavigationBehavior<_Row>(
        source: _source(const <_Row>[_Row('a', 'Alpha'), _Row('b', 'Beta')]),
      );
      final context = _FakeContext();
      behavior.moveDown(context);

      final result = behavior.onKey(_key(KeyType.enter), context);
      expect(result, isA<Handled>());
      final handled = result as Handled;
      expect(handled.effects, hasLength(1));
      final effect = handled.effects.single;
      expect(effect, isA<Emit>());
      final message = (effect as Emit).message;
      expect(message, isA<ListActivatedMsg<_Row>>());
      final activated = message as ListActivatedMsg<_Row>;
      expect(activated.index, 1);
      expect(activated.key, 'b');
      expect(activated.item.label, 'Beta');
    });

    test('bubbles when unfocused, unknown keys, or no enabled rows', () {
      final behavior = ListNavigationBehavior<_Row>(
        source: _source(const <_Row>[_Row('a', 'Alpha'), _Row('b', 'Beta')]),
      );
      final unfocused = _FakeContext(isFocused: false);
      expect(behavior.onKey(_key(KeyType.down), unfocused), isA<Bubble>());
      expect(behavior.highlightIndex, 0);
      expect(unfocused.rebuildRequested, isFalse);

      final focused = _FakeContext();
      expect(behavior.onKey(_key(KeyType.escape), focused), isA<Bubble>());
      expect(behavior.onKey(_key(KeyType.tab), focused), isA<Bubble>());

      // At a non-wrapping boundary the list still owns the navigation key.
      expect(behavior.onKey(_key(KeyType.up), focused), isA<Handled>());
      expect(behavior.highlightIndex, 0);
    });

    test('updateOptions and dispose are deterministic', () {
      final behavior = ListNavigationBehavior<_Row>(
        source: _source(const <_Row>[
          _Row('a', 'Alpha'),
          _Row('b', 'Beta'),
          _Row('c', 'Gamma'),
        ]),
      );
      final context = _FakeContext();

      behavior.updateOptions(wrap: true, pageSize: 1);
      behavior.moveUp(context);
      expect(behavior.highlightIndex, 2);

      expect(() => behavior.updateOptions(pageSize: 0), throwsArgumentError);
      behavior.updateOptions(
        typeaheadTimeout: const Duration(milliseconds: 10),
      );
      expect(behavior.typeaheadTimeout, const Duration(milliseconds: 10));

      behavior.dispose();
      behavior.dispose();
      expect(behavior.isDisposed, isTrue);
      final index = behavior.highlightIndex;
      expect(behavior.onKey(_key(KeyType.down), context), isA<Bubble>());
      expect(behavior.moveUp(context), isA<Bubble>());
      expect(behavior.activate(context), isA<Bubble>());
      expect(behavior.highlightIndex, index);
      expect(behavior.setHighlightIndex(0), isFalse);
      behavior.updateSource(_source(const <_Row>[]));
      expect(behavior.source.length, 3);
      behavior.updateOptions(wrap: false);
      expect(behavior.wrap, isTrue);
    });
  });
}
