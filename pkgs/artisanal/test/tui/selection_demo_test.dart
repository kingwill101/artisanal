import 'package:artisanal/tui.dart';
import 'package:test/test.dart';

import '../../example/tui/selection_demo.dart' as example;

const _space = KeyMsg(Key(KeyType.space));
const _shiftSpace = KeyMsg(Key(KeyType.space, shift: true));
const _down = KeyMsg(Key(KeyType.down));
const _enter = KeyMsg(Key(KeyType.enter));
const _clear = KeyMsg(Key(KeyType.runes, runes: [0x63]));
const _selectAll = KeyMsg(Key(KeyType.runes, runes: [0x61]));
const _mode = KeyMsg(Key(KeyType.runes, runes: [0x6d]));
const _quit = KeyMsg(Key(KeyType.runes, runes: [0x71]));
const _ctrlC = KeyMsg(Key(KeyType.runes, runes: [0x63], ctrl: true));

void main() {
  group('selection demo collection projection', () {
    test('projects headers, separators, items, and disabled rows', () {
      final model = example.SelectionModel();

      expect(model.collection.itemCount, example.selectionEntries.length);
      expect(model.rows.map((row) => row.kind).toList(), <CollectionRowKind>[
        CollectionRowKind.header,
        CollectionRowKind.item,
        CollectionRowKind.item,
        CollectionRowKind.item,
        CollectionRowKind.separator,
        CollectionRowKind.header,
        CollectionRowKind.item,
        CollectionRowKind.item,
        CollectionRowKind.item,
        CollectionRowKind.separator,
        CollectionRowKind.header,
        CollectionRowKind.item,
        CollectionRowKind.item,
      ]);
      expect(
        model.rows.where((row) => row.isHeader).map((row) => row.text),
        <String>['Fruits', 'Vegetables', 'Grains'],
      );
      expect(
        model.rows.where((row) => row.isSeparator).map((row) => row.text),
        <String>['---', '---'],
      );
      expect(model.collection.rowIndexForItemIndex(0), 1);
      expect(model.collection.rowIndexForItemIndex(5), 8);
      expect(model.rows[7].key, 'celery');
      expect(model.rows[7].enabled, isFalse);
      expect(model.rows[7].isSelectable, isFalse);
    });

    test('navigation skips headers, separators, and disabled rows', () {
      final model = example.SelectionModel();
      expect(model.highlightIndex, 0);
      expect(model.highlightKey, 'apple');
      expect(model.committedKeys, isEmpty);

      final visited = <Object?>[];
      for (var step = 0; step < 8; step++) {
        final rowIndex = model.collection.rowIndexForItemIndex(
          model.highlightIndex,
        );
        expect(rowIndex, greaterThanOrEqualTo(0));
        final row = model.rows[rowIndex];
        expect(row.isItem, isTrue);
        expect(row.isSelectable, isTrue);
        visited.add(model.highlightKey);
        model.handleKey(_down);
      }
      expect(visited, <Object?>[
        'apple',
        'banana',
        'cherry',
        'carrot',
        'daikon',
        'oats',
        'quinoa',
        'quinoa',
      ]);
      expect(model.highlightKey, 'quinoa');
    });
  });

  group('selection demo controlled host', () {
    test('stages proposals until the host commits them', () {
      final model = example.SelectionModel();
      expect(model.selection.controlled, isTrue);
      expect(model.selection.selectedKeys, isEmpty);
      expect(model.committedKeys, isEmpty);
      expect(model.pendingProposal, isNull);

      expect(model.selection.toggleIndex(0), isTrue);
      expect(
        model.selection.selectedKeys,
        isEmpty,
        reason: 'controlled behavior must not mutate its own selection',
      );
      expect(model.committedKeys, isEmpty);
      expect(model.pendingProposal?.keys, <Object>['apple']);

      expect(model.commitPendingSelection(), isTrue);
      expect(model.committedKeys, <Object>['apple']);
      expect(model.selection.selectedKeys, <Object>['apple']);
      expect(model.pendingProposal, isNull);
      expect(model.commitPendingSelection(), isFalse);

      expect(model.selection.toggleIndex(1), isTrue);
      expect(model.committedKeys, <Object>['apple']);
      expect(model.pendingProposal?.keys, <Object>['apple', 'banana']);
      expect(model.commitPendingSelection(), isTrue);
      expect(model.committedKeys, <Object>['apple', 'banana']);

      expect(model.selection.toggleIndex(4), isFalse);
      expect(model.pendingProposal, isNull);
      expect(model.committedKeys, <Object>['apple', 'banana']);
    });

    test(
      'key dispatch toggles, ranges, selects all, clears, and activates',
      () {
        final model = example.SelectionModel();

        expect(model.handleKey(_space), isFalse);
        expect(model.committedKeys, <Object>['apple']);
        expect(model.pendingProposal, isNull);

        final sourceRows = <String>[
          for (final row in model.rows)
            if (row.isItem) row.key! as String,
        ];
        expect(sourceRows, <String>[
          'apple',
          'banana',
          'cherry',
          'carrot',
          'celery',
          'daikon',
          'oats',
          'quinoa',
        ]);

        model.handleKey(_down); // banana
        model.handleKey(_down); // cherry
        model.handleKey(_down); // carrot
        model.handleKey(_down); // daikon (skips disabled celery)
        expect(model.highlightKey, 'daikon');
        model.handleKey(_shiftSpace);
        expect(model.committedKeys, <Object>[
          'apple',
          'banana',
          'cherry',
          'carrot',
          'daikon',
        ]);
        expect(model.selection.anchorKey, 'apple');

        model.handleKey(_enter);
        expect(model.lastActivated?.id, 'daikon');

        model.handleKey(_selectAll);
        expect(model.committedKeys, <Object>[
          'apple',
          'banana',
          'cherry',
          'carrot',
          'daikon',
          'oats',
        ], reason: 'default cap is 6');

        model.handleKey(_clear);
        expect(model.committedKeys, isEmpty);
        expect(model.selection.selectedKeys, isEmpty);
        model.handleKey(_space); // daikon on
        expect(model.committedKeys, <Object>['daikon']);
        model.handleKey(_space); // daikon off
        expect(model.committedKeys, isEmpty);

        expect(model.handleKey(_quit), isTrue);
        expect(model.handleKey(_ctrlC), isTrue);
      },
    );

    test('single/multiple mode switches trim and constrain selection', () {
      final model = example.SelectionModel();
      model.handleKey(_space);
      model.handleKey(_down);
      model.handleKey(_space);
      expect(model.committedKeys, <Object>['apple', 'banana']);

      expect(model.highlightKey, 'banana');
      model.handleKey(_mode);
      expect(model.mode, SelectionMode.single);
      expect(model.committedKeys, <Object>['apple']);
      expect(model.selection.selectedKeys, <Object>['apple']);

      model.handleKey(_space);
      expect(model.committedKeys, <Object>['banana']);
      model.handleKey(_space);
      expect(model.committedKeys, isEmpty);

      model.handleKey(_down); // cherry
      model.handleKey(_shiftSpace);
      expect(model.committedKeys, <Object>['cherry']);

      model.handleKey(_selectAll);
      expect(model.committedKeys, <Object>['cherry']);

      model.handleKey(_mode);
      expect(model.mode, SelectionMode.multiple);
      expect(model.committedKeys, <Object>['cherry']);
    });

    test('maxSelected caps multiple selection additions', () {
      final model = example.SelectionModel(maxSelected: 2);
      expect(model.selectAll(), isTrue);
      expect(model.committedKeys, <Object>['apple', 'banana']);
      expect(model.selectAll(), isFalse);

      model.handleKey(_clear);
      model.handleKey(_space); // apple
      model.handleKey(_down);
      model.handleKey(_space); // banana
      model.handleKey(_down);
      model.handleKey(_space); // cherry refused at cap
      expect(model.committedKeys, <Object>['apple', 'banana']);
    });
  });

  group('selection demo rendering', () {
    test('renders grouped rows, highlight, and selection state', () async {
      final demo = example.SelectionDemoModel();
      expect(demo.init(), isNull);
      expect(demo.selection.fallbackText(), contains('## Fruits'));

      demo.selection.handleKey(_space);
      final renderer = await _render(demo.view(), width: 80, height: 24);
      final screen = _screenText(renderer);

      expect(screen, contains('SELECTION DEMO'));
      expect(screen, contains('mode=multiple'));
      expect(screen, contains('selected=1/8'));
      expect(screen, contains('## Fruits'));
      expect(screen, contains('> [x] Apple'));
      expect(screen, contains('  [ ] Banana'));
      expect(screen, contains('---'));
      expect(screen, contains('## Vegetables'));
      expect(screen, contains('Celery (disabled)'));
      expect(screen, contains('selected: apple'));
      expect(screen, contains('space toggle'));
      renderer.dispose();

      final (_, quitCmd) = demo.update(_quit);
      expect(quitCmd, isNotNull);
    });
  });
}

Future<UltravioletTuiRenderer> _render(
  Object view, {
  required int width,
  required int height,
}) async {
  final terminal = StringTerminal(terminalWidth: width, terminalHeight: height);
  final renderer = UltravioletTuiRenderer(
    terminal: terminal,
    options: const TuiRendererOptions(altScreen: false),
  );
  renderer.render(view);
  await renderer.flush();
  return renderer;
}

String _screenText(UltravioletTuiRenderer renderer) {
  final screen = renderer.screenBuffer!;
  final lines = <String>[];
  for (var y = 0; y < screen.height(); y++) {
    final line = StringBuffer();
    for (var x = 0; x < screen.width(); x++) {
      line.write(screen.cellAt(x, y)?.content ?? ' ');
    }
    lines.add(line.toString());
  }
  return lines.join('\n');
}
