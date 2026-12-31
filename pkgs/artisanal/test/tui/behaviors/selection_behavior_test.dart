import 'package:artisanal/behaviors.dart';
import 'package:artisanal/runtime.dart' show KeyMsg, Msg;
import 'package:artisanal/terminal.dart' show Key, KeyType;
import 'package:test/test.dart';

import 'fake_behavior_context.dart';

class _Row {
  const _Row(this.id, this.label, {this.enabled = true, this.group = 'fruit'});

  final String id;
  final String label;
  final bool enabled;
  final String group;
}

ListSourceAdapter<_Row> _source(List<_Row> rows) {
  return ListSourceAdapter<_Row>(
    rows,
    keyOf: (row, _) => row.id,
    labelOf: (row, _) => row.label,
    isEnabledOf: (row, _) => row.enabled,
  );
}

const List<_Row> _rows = <_Row>[
  _Row('a', 'Alpha'),
  _Row('b', 'Beta'),
  _Row('c', 'Gamma'),
  _Row('d', 'Delta'),
];

void main() {
  group('SelectionChangedMsg', () {
    test('is a value type with list equality', () {
      final a = SelectionChangedMsg<_Row>(
        keys: const <Object>['a', 'b'],
        items: <_Row>[_rows[0], _rows[1]],
      );
      final b = SelectionChangedMsg<_Row>(
        keys: const <Object>['a', 'b'],
        items: <_Row>[_rows[0], _rows[1]],
      );
      final c = SelectionChangedMsg<_Row>(
        keys: const <Object>['a'],
        items: <_Row>[_rows[0]],
      );
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(c));
      expect(a.toString(), contains('a'));
    });
  });

  group('SelectionBehavior single mode', () {
    test('replaces selection and toggles the selected item off', () {
      final behavior = SelectionBehavior<_Row>(source: _source(_rows));

      expect(behavior.mode, SelectionMode.single);
      expect(behavior.selectedKeys, isEmpty);
      expect(behavior.selectedCount, 0);
      expect(behavior.anchorKey, isNull);

      expect(behavior.toggleIndex(0), isTrue);
      expect(behavior.selectedKeys, <Object>['a']);
      expect(behavior.selectedItems, <_Row>[_rows[0]]);
      expect(behavior.isSelectedKey('a'), isTrue);
      expect(behavior.isSelectedIndex(0), isTrue);
      expect(behavior.anchorKey, 'a');
      expect(behavior.anchorIndex, 0);

      expect(behavior.toggleIndex(2), isTrue);
      expect(behavior.selectedKeys, <Object>['c']);
      expect(behavior.isSelectedKey('a'), isFalse);
      expect(behavior.isSelectedKey('c'), isTrue);
      expect(behavior.anchorKey, 'c');

      expect(behavior.toggleIndex(2), isTrue);
      expect(behavior.selectedKeys, isEmpty);
      expect(behavior.selectedItems, isEmpty);
    });

    test('select, deselect, selectAll, and key-based helpers', () {
      final behavior = SelectionBehavior<_Row>(source: _source(_rows));

      expect(behavior.selectKey('b'), isTrue);
      expect(behavior.selectedKeys, <Object>['b']);
      expect(behavior.selectIndex(1), isFalse);
      expect(behavior.selectKey('missing'), isFalse);
      expect(behavior.selectIndex(9), isFalse);

      expect(behavior.deselectKey('b'), isTrue);
      expect(behavior.selectedKeys, isEmpty);
      expect(behavior.deselectIndex(1), isFalse);

      expect(behavior.selectIndex(3), isTrue);
      expect(behavior.selectedKeys, <Object>['d']);
      expect(
        behavior.selectAll(),
        isFalse,
        reason: 'single mode has no select-all',
      );
      expect(behavior.selectedKeys, <Object>['d']);
      expect(behavior.clear(), isTrue);
      expect(behavior.selectedKeys, isEmpty);
      expect(behavior.clear(), isFalse);
    });

    test('refuses disabled items and clears anchor on clear', () {
      final source = _source(const <_Row>[
        _Row('a', 'Alpha'),
        _Row('b', 'Beta', enabled: false),
        _Row('c', 'Gamma'),
      ]);
      final behavior = SelectionBehavior<_Row>(source: source);

      expect(behavior.toggleIndex(1), isFalse);
      expect(behavior.toggleKey('b'), isFalse);
      expect(behavior.selectIndex(1), isFalse);
      expect(behavior.selectedKeys, isEmpty);

      behavior.selectIndex(0);
      expect(behavior.clear(), isTrue);
      expect(behavior.anchorKey, isNull);
      expect(behavior.anchorIndex, -1);
    });

    test('extendToIndex selects only the target in single mode', () {
      final behavior = SelectionBehavior<_Row>(source: _source(_rows));

      behavior.selectIndex(0);
      expect(behavior.extendToIndex(2), isTrue);
      expect(behavior.selectedKeys, <Object>['c']);
      expect(behavior.anchorKey, 'a', reason: 'anchor stays at range origin');

      behavior.clear();
      expect(behavior.extendToIndex(3), isTrue);
      expect(behavior.selectedKeys, <Object>['d']);
      expect(behavior.anchorKey, 'd', reason: 'no anchor adopts target');
    });
  });

  group('SelectionBehavior multiple mode', () {
    test('toggles keys and preserves source order', () {
      final behavior = SelectionBehavior<_Row>(
        source: _source(_rows),
        mode: SelectionMode.multiple,
      );

      expect(behavior.toggleKey('c'), isTrue);
      expect(behavior.selectedKeys, <Object>['c']);
      expect(behavior.toggleKey('a'), isTrue);
      expect(behavior.selectedKeys, <Object>['a', 'c']);
      expect(behavior.toggleKey('b'), isTrue);
      expect(behavior.selectedKeys, <Object>['a', 'b', 'c']);
      expect(behavior.selectedItems, <_Row>[_rows[0], _rows[1], _rows[2]]);
      expect(behavior.toggleKey('a'), isTrue);
      expect(behavior.selectedKeys, <Object>['b', 'c']);
      expect(behavior.isSelectedKey('a'), isFalse);
    });

    test('selectAll selects enabled items and clear resets', () {
      final source = _source(const <_Row>[
        _Row('a', 'Alpha'),
        _Row('b', 'Beta', enabled: false),
        _Row('c', 'Gamma'),
        _Row('d', 'Delta'),
      ]);
      final behavior = SelectionBehavior<_Row>(
        source: source,
        mode: SelectionMode.multiple,
      );

      expect(behavior.selectAll(), isTrue);
      expect(behavior.selectedKeys, <Object>['a', 'c', 'd']);
      expect(behavior.selectedItems, hasLength(3));
      expect(behavior.anchorKey, 'a');
      expect(behavior.selectAll(), isFalse);
      expect(behavior.clear(), isTrue);
      expect(behavior.selectedKeys, isEmpty);
      expect(behavior.anchorKey, isNull);
    });

    test('range extend from anchor skips disabled items', () {
      final source = _source(const <_Row>[
        _Row('a', 'Alpha'),
        _Row('b', 'Beta', enabled: false),
        _Row('c', 'Gamma'),
        _Row('d', 'Delta'),
        _Row('e', 'Epsilon'),
      ]);
      final behavior = SelectionBehavior<_Row>(
        source: source,
        mode: SelectionMode.multiple,
      );

      behavior.toggleIndex(0);
      expect(behavior.selectedKeys, <Object>['a']);
      expect(behavior.anchorKey, 'a');

      expect(behavior.extendToIndex(3), isTrue);
      expect(behavior.selectedKeys, <Object>['a', 'c', 'd']);
      expect(behavior.anchorKey, 'a', reason: 'range keeps original anchor');

      expect(behavior.extendToIndex(2), isTrue);
      expect(behavior.selectedKeys, <Object>['a', 'c']);

      expect(behavior.extendToIndex(0), isTrue);
      expect(behavior.selectedKeys, <Object>['a']);

      // Without an anchor the target becomes the anchor.
      behavior.clear();
      expect(behavior.extendToIndex(3), isTrue);
      expect(behavior.selectedKeys, <Object>['d']);
      expect(behavior.anchorKey, 'd');
      expect(behavior.extendToIndex(1), isFalse, reason: 'disabled target');
      expect(behavior.selectedKeys, <Object>['d']);
    });

    test('additive range extend keeps existing selection', () {
      final behavior = SelectionBehavior<_Row>(
        source: _source(_rows),
        mode: SelectionMode.multiple,
      );

      behavior.toggleKey('a');
      expect(behavior.extendToKey('c', additive: true), isTrue);
      expect(behavior.selectedKeys, <Object>['a', 'b', 'c']);
      expect(behavior.anchorKey, 'a');
    });

    test('maxSelected refuses additions and caps selectAll', () {
      final behavior = SelectionBehavior<_Row>(
        source: _source(_rows),
        mode: SelectionMode.multiple,
        maxSelected: 2,
      );

      expect(behavior.toggleIndex(0), isTrue);
      expect(behavior.toggleIndex(1), isTrue);
      expect(behavior.toggleIndex(2), isFalse);
      expect(behavior.selectedKeys, <Object>['a', 'b']);

      expect(behavior.selectIndex(2), isFalse);
      expect(behavior.selectAll(), isFalse);
      expect(behavior.selectedKeys, <Object>['a', 'b']);

      expect(behavior.toggleIndex(0), isTrue);
      expect(behavior.selectedKeys, <Object>['b']);
      expect(behavior.selectIndex(2), isTrue);
      expect(behavior.selectedKeys, <Object>['b', 'c']);

      behavior.clear();
      expect(behavior.toggleIndex(3), isTrue);
      expect(behavior.extendToIndex(0, additive: true), isTrue);
      expect(behavior.selectedKeys, <Object>[
        'a',
        'd',
      ], reason: 'range addition stops at cap');

      behavior.clear();
      expect(behavior.selectAll(), isTrue);
      expect(behavior.selectedKeys, <Object>['a', 'b']);
    });

    test('keeps selected keys absent from a replaced source', () {
      final behavior = SelectionBehavior<_Row>(
        source: _source(_rows),
        mode: SelectionMode.multiple,
      );

      behavior.toggleKey('c');
      behavior.toggleKey('a');
      expect(behavior.selectedKeys, <Object>['a', 'c']);

      behavior.updateSource(
        _source(const <_Row>[_Row('c', 'Gamma'), _Row('b', 'Beta')]),
      );
      expect(behavior.selectedKeys, <Object>['c', 'a']);
      expect(behavior.selectedItems, hasLength(1));
      expect(behavior.isSelectedKey('a'), isTrue);

      behavior.updateSource(_source(_rows));
      expect(behavior.selectedKeys, <Object>['a', 'c']);
    });
  });

  group('SelectionBehavior proposals and controlled mode', () {
    test('uncontrolled mode updates state and notifies callback', () {
      final proposals = <SelectionChangedMsg<_Row>>[];
      final behavior = SelectionBehavior<_Row>(
        source: _source(_rows),
        mode: SelectionMode.multiple,
        onSelectionChanged: proposals.add,
      );

      expect(behavior.toggleKey('b'), isTrue);
      expect(behavior.selectedKeys, <Object>['b']);
      expect(proposals, hasLength(1));
      expect(proposals.single.keys, <Object>['b']);
      expect(proposals.single.items, <_Row>[_rows[1]]);

      expect(behavior.toggleKey('a'), isTrue);
      expect(proposals, hasLength(2));
      expect(proposals.last.keys, <Object>['a', 'b']);
      expect(proposals.last.items, <_Row>[_rows[0], _rows[1]]);

      expect(behavior.toggleKey('a'), isTrue);
      expect(proposals, hasLength(3));
      expect(proposals.last.keys, <Object>['b']);

      expect(behavior.toggleKey('missing'), isFalse);
      expect(proposals, hasLength(3));
    });

    test('controlled mode proposes without mutating until host sync', () {
      final proposals = <SelectionChangedMsg<_Row>>[];
      final behavior = SelectionBehavior<_Row>(
        source: _source(_rows),
        mode: SelectionMode.multiple,
        initialSelectedKeys: const <Object>['a'],
        controlled: true,
        onSelectionChanged: proposals.add,
      );

      expect(behavior.selectedKeys, <Object>['a']);
      expect(behavior.anchorKey, 'a');

      expect(behavior.toggleKey('b'), isTrue);
      expect(behavior.selectedKeys, <Object>['a'], reason: 'host owns commit');
      expect(proposals, hasLength(1));
      expect(proposals.single.keys, <Object>['a', 'b']);
      expect(proposals.single.items, <_Row>[_rows[0], _rows[1]]);

      expect(behavior.setSelectedKeys(proposals.single.keys), isTrue);
      expect(behavior.selectedKeys, <Object>['a', 'b']);
      expect(behavior.setSelectedKeys(proposals.single.keys), isFalse);

      expect(behavior.toggleKey('a'), isTrue);
      expect(behavior.selectedKeys, <Object>['a', 'b']);
      expect(proposals.last.keys, <Object>['b']);
      expect(behavior.setSelectedKeys(proposals.last.keys), isTrue);
      expect(behavior.selectedKeys, <Object>['b']);
    });

    test('host sync enforces single and max constraints', () {
      final single = SelectionBehavior<_Row>(
        source: _source(_rows),
        controlled: true,
      );
      expect(single.setSelectedKeys(const <Object>['b', 'a']), isTrue);
      expect(single.selectedKeys, <Object>['a'], reason: 'source order wins');

      final capped = SelectionBehavior<_Row>(
        source: _source(_rows),
        mode: SelectionMode.multiple,
        maxSelected: 2,
        controlled: true,
      );
      expect(capped.setSelectedKeys(const <Object>['c', 'a', 'b']), isTrue);
      expect(capped.selectedKeys, <Object>['a', 'b']);
    });

    test('setSelectedKeys preserves behavior-owned anchor mechanics', () {
      final behavior = SelectionBehavior<_Row>(
        source: _source(_rows),
        mode: SelectionMode.multiple,
        controlled: true,
      );

      expect(behavior.setSelectedKeys(const <Object>['a', 'c']), isTrue);
      expect(behavior.anchorKey, 'a', reason: 'null anchor seeds first key');
      expect(behavior.toggleKey('b'), isTrue);
      expect(behavior.anchorKey, 'b');
      behavior.setSelectedKeys(const <Object>['a', 'b']);
      expect(behavior.anchorKey, 'b', reason: 'sync keeps active anchor');
      behavior.setSelectedKeys(const <Object>['c']);
      expect(behavior.anchorKey, 'b', reason: 'sync does not reset anchor');
      expect(behavior.clear(), isTrue);
      expect(behavior.anchorKey, isNull);
      behavior.setSelectedKeys(const <Object>['d']);
      expect(behavior.anchorKey, 'd');
    });
  });

  group('SelectionBehavior key handling', () {
    test('Space toggles active item and emits a proposal effect', () {
      final proposals = <SelectionChangedMsg<_Row>>[];
      final navigation = ListNavigationBehavior<_Row>(source: _source(_rows));
      final behavior = SelectionBehavior<_Row>(
        source: navigation.source,
        mode: SelectionMode.multiple,
        activeIndex: () => navigation.highlightIndex,
        onSelectionChanged: proposals.add,
      );
      final context = FakeBehaviorContext();

      final result = behavior.onKey(const KeyMsg(Key(KeyType.space)), context);
      expect(result, isA<Handled>());
      final handled = result as Handled;
      expect(handled.effects, hasLength(1));
      final effect = handled.effects.single as Emit;
      final message = effect.message as SelectionChangedMsg<_Row>;
      expect(message.keys, <Object>['a']);
      expect(message.items, <_Row>[_rows[0]]);
      expect(proposals.single, message);
      expect(behavior.selectedKeys, <Object>['a']);
      expect(context.rebuildRequested, isTrue);

      navigation.moveDown(context);
      expect(navigation.highlightKey, 'b');
      final second = behavior.onKey(
        const KeyMsg(Key(KeyType.runes, runes: <int>[0x20])),
        context,
      );
      expect(second, isA<Handled>());
      expect(behavior.selectedKeys, <Object>['a', 'b']);
    });

    test('Shift+Space extends range from the anchor', () {
      final navigation = ListNavigationBehavior<_Row>(source: _source(_rows));
      final behavior = SelectionBehavior<_Row>(
        source: navigation.source,
        mode: SelectionMode.multiple,
        activeIndex: () => navigation.highlightIndex,
      );
      final context = FakeBehaviorContext();

      expect(
        behavior.onKey(const KeyMsg(Key(KeyType.space)), context),
        isA<Handled>(),
      );
      expect(behavior.selectedKeys, <Object>['a']);
      expect(behavior.anchorKey, 'a');

      navigation.moveDown(context);
      navigation.moveDown(context);
      expect(navigation.highlightKey, 'c');

      final extended = behavior.onKey(
        const KeyMsg(Key(KeyType.space, shift: true)),
        context,
      );
      expect(extended, isA<Handled>());
      expect(behavior.selectedKeys, <Object>['a', 'b', 'c']);
      expect(behavior.anchorKey, 'a');
    });

    test('bubbles when unfocused, unbound, no active item, or non-space', () {
      final navigation = ListNavigationBehavior<_Row>(source: _source(_rows));
      final behavior = SelectionBehavior<_Row>(
        source: navigation.source,
        mode: SelectionMode.multiple,
        activeIndex: () => navigation.highlightIndex,
      );

      expect(
        behavior.onKey(
          const KeyMsg(Key(KeyType.space)),
          FakeBehaviorContext(isFocused: false),
        ),
        isA<Bubble>(),
      );
      expect(
        behavior.onKey(const KeyMsg(Key(KeyType.enter)), FakeBehaviorContext()),
        isA<Bubble>(),
      );
      expect(
        behavior.onKey(
          const KeyMsg(Key(KeyType.space, ctrl: true)),
          FakeBehaviorContext(),
        ),
        isA<Bubble>(),
      );
      expect(
        behavior.onKey(
          const KeyMsg(Key(KeyType.space, isRelease: true)),
          FakeBehaviorContext(),
        ),
        isA<Bubble>(),
      );

      final unbound = SelectionBehavior<_Row>(source: _source(_rows));
      expect(
        unbound.onKey(const KeyMsg(Key(KeyType.space)), FakeBehaviorContext()),
        isA<Bubble>(),
      );

      final empty = SelectionBehavior<_Row>(
        source: _source(const <_Row>[]),
        activeIndex: () => 0,
      );
      expect(
        empty.onKey(const KeyMsg(Key(KeyType.space)), FakeBehaviorContext()),
        isA<Bubble>(),
      );
    });

    test(
      'owns Space for disabled or capped active items without a proposal',
      () {
        final proposals = <SelectionChangedMsg<_Row>>[];
        final disabledSource = _source(const <_Row>[
          _Row('a', 'Alpha', enabled: false),
        ]);
        final disabled = SelectionBehavior<_Row>(
          source: disabledSource,
          mode: SelectionMode.multiple,
          activeIndex: () => 0,
          onSelectionChanged: proposals.add,
        );
        final context = FakeBehaviorContext();
        final result = disabled.onKey(
          const KeyMsg(Key(KeyType.space)),
          context,
        );
        expect(result, isA<Handled>());
        expect((result as Handled).effects, isEmpty);
        expect(proposals, isEmpty);
        expect(context.rebuildRequested, isFalse);

        final capped = SelectionBehavior<_Row>(
          source: _source(_rows),
          mode: SelectionMode.multiple,
          maxSelected: 1,
          initialSelectedKeys: const <Object>['a'],
          activeIndex: () => 1,
        );
        expect(
          capped.onKey(const KeyMsg(Key(KeyType.space)), FakeBehaviorContext()),
          isA<Handled>(),
        );
        expect(capped.selectedKeys, <Object>['a']);
      },
    );

    test('dispose makes operations inert and bubbles keys', () {
      final behavior = SelectionBehavior<_Row>(
        source: _source(_rows),
        activeIndex: () => 0,
      );
      behavior.toggleKey('a');
      behavior.dispose();
      behavior.dispose();
      expect(behavior.isDisposed, isTrue);
      expect(behavior.toggleKey('b'), isFalse);
      expect(behavior.selectAll(), isFalse);
      expect(behavior.clear(), isFalse);
      expect(behavior.setSelectedKeys(const <Object>['c']), isFalse);
      expect(behavior.selectedKeys, <Object>['a']);
      expect(
        behavior.onKey(const KeyMsg(Key(KeyType.space)), FakeBehaviorContext()),
        isA<Bubble>(),
      );
    });
  });

  group('SelectionBehavior list host integration', () {
    test(
      'CollectionBehavior + ListNavigationBehavior + controlled selection',
      () {
        final host = _ListHost();
        final context = FakeBehaviorContext();

        expect(host.navigation.highlightKey, 'apple');
        expect(host.collection.rowIndexForItemIndex(0), 1);

        // Space toggles the highlighted item; the host commits the proposal.
        expect(
          host.dispatch(const KeyMsg(Key(KeyType.space)), context),
          isA<Handled>(),
        );
        expect(host.selection.selectedKeys, <Object>['apple']);
        expect(host.committedKeys, <Object>['apple']);

        host.dispatch(const KeyMsg(Key(KeyType.down)), context);
        expect(host.navigation.highlightKey, 'banana');
        host.dispatch(const KeyMsg(Key(KeyType.space)), context);
        expect(host.selection.selectedKeys, <Object>['apple', 'banana']);
        expect(host.committedKeys, <Object>['apple', 'banana']);

        // Navigation skips the disabled Celery item and headers/separators.
        host.dispatch(const KeyMsg(Key(KeyType.down)), context);
        expect(host.navigation.highlightKey, 'carrot');
        expect(
          host.collection.rowIndexForItemIndex(host.navigation.highlightIndex),
          5,
        );
        host.dispatch(const KeyMsg(Key(KeyType.space)), context);
        expect(host.selection.selectedKeys, <Object>[
          'apple',
          'banana',
          'carrot',
        ]);

        // Space again toggles the active carrot off.
        host.dispatch(const KeyMsg(Key(KeyType.space)), context);
        expect(host.selection.selectedKeys, <Object>['apple', 'banana']);
        expect(host.selection.anchorKey, 'carrot');

        // Selected keys resolve to drawable item rows.
        for (final key in host.selection.selectedKeys) {
          final row = host.collection.rowForKey(key);
          expect(row, isNotNull);
          expect(row!.isItem, isTrue);
          expect(row.isSelectable, isTrue);
        }

        // Enter still proposes activation through the navigation behavior.
        host.dispatch(const KeyMsg(Key(KeyType.enter)), context);
        expect(host.activated, hasLength(1));
        expect(host.activated.single.id, 'carrot');

        final lines = host.renderLines();
        expect(lines, <String>[
          '## Fruits',
          '  [x] Apple',
          '  [x] Banana',
          '---',
          '## Vegetables',
          '> [ ] Carrot',
          '  [ ] Celery',
        ]);
      },
    );

    test('Shift+Space range extension works through host dispatch', () {
      final host = _ListHost();
      final context = FakeBehaviorContext();

      host.dispatch(const KeyMsg(Key(KeyType.space)), context);
      expect(host.selection.selectedKeys, <Object>['apple']);
      host.dispatch(const KeyMsg(Key(KeyType.down)), context);
      host.dispatch(const KeyMsg(Key(KeyType.down)), context);
      expect(host.navigation.highlightKey, 'carrot');

      host.dispatch(const KeyMsg(Key(KeyType.space, shift: true)), context);
      expect(host.selection.selectedKeys, <Object>[
        'apple',
        'banana',
        'carrot',
      ]);
      expect(host.selection.anchorKey, 'apple');
    });

    test('highlighted row rendering follows navigation highlight', () {
      final host = _ListHost();
      final context = FakeBehaviorContext();

      expect(host.renderLines()[1], '> [ ] Apple');
      expect(
        host.renderLines().where((line) => line.startsWith('>')).single,
        '> [ ] Apple',
      );

      host.dispatch(const KeyMsg(Key(KeyType.down)), context);
      expect(
        host.renderLines().where((line) => line.startsWith('>')).single,
        '> [ ] Banana',
      );
    });
  });
}

class _ListHost {
  _ListHost() {
    final source = ListSourceAdapter<_Row>(
      const <_Row>[
        _Row('apple', 'Apple'),
        _Row('banana', 'Banana'),
        _Row('carrot', 'Carrot', group: 'veg'),
        _Row('celery', 'Celery', group: 'veg', enabled: false),
      ],
      keyOf: (row, _) => row.id,
      labelOf: (row, _) => row.label,
      isEnabledOf: (row, _) => row.enabled,
    );
    collection = CollectionBehavior<_Row>(
      source: source,
      groupOf: (_, row) => row.group,
      headerOf: (group) => switch (group) {
        'fruit' => 'Fruits',
        'veg' => 'Vegetables',
        _ => null,
      },
      separatorBetweenGroups: true,
      separatorText: '---',
    );
    navigation = ListNavigationBehavior<_Row>(source: collection);
    selection = SelectionBehavior<_Row>(
      source: collection,
      mode: SelectionMode.multiple,
      controlled: true,
      activeIndex: () => navigation.highlightIndex,
    );
  }

  late final CollectionBehavior<_Row> collection;
  late final ListNavigationBehavior<_Row> navigation;
  late final SelectionBehavior<_Row> selection;
  final List<Object> committedKeys = <Object>[];
  final List<_Row> activated = <_Row>[];
  final List<Msg> messages = <Msg>[];

  DispatchResult dispatch(KeyMsg msg, FakeBehaviorContext context) {
    for (final behavior in <Object>[navigation, selection]) {
      if (behavior is KeyHandling) {
        final result = behavior.onKey(msg, context);
        if (result is Handled) {
          _applyEffects(<BehaviorEffect>[
            ...context.effects,
            ...result.effects,
          ]);
          context.effects.clear();
          return result;
        }
      }
    }
    return const Bubble();
  }

  void _applyEffects(List<BehaviorEffect> effects) {
    for (final effect in effects) {
      if (effect is! Emit) continue;
      final message = effect.message;
      messages.add(message);
      if (message is SelectionChangedMsg<_Row>) {
        committedKeys
          ..clear()
          ..addAll(message.keys);
        selection.setSelectedKeys(message.keys);
      } else if (message is ListActivatedMsg<_Row>) {
        activated.add(message.item);
      }
    }
  }

  List<String> renderLines() {
    final lines = <String>[];
    for (final row in collection.rows) {
      switch (row.kind) {
        case CollectionRowKind.header:
          lines.add('## ${row.text}');
        case CollectionRowKind.separator:
          lines.add(row.text);
        case CollectionRowKind.item:
          final highlighted =
              row.sourceIndex == navigation.highlightIndex && row.isSelectable;
          final marker = highlighted ? '>' : ' ';
          final selected = selection.isSelectedKey(row.key) ? '[x]' : '[ ]';
          lines.add('$marker $selected ${row.text}');
      }
    }
    return lines;
  }
}
