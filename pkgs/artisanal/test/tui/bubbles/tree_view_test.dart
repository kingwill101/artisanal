import 'package:artisanal/bubbles.dart';
import 'package:artisanal/runtime.dart'
    show KeyMsg, MouseAction, MouseButton, MouseMsg;
import 'package:artisanal/style.dart' show Style;
import 'package:artisanal/terminal.dart' show Key, KeyType;
import 'package:test/test.dart';

void main() {
  group('TreeModel', () {
    late TreeModel<String> tree;

    setUp(() {
      tree = TreeModel<String>(
        height: 3,
        items: [
          TreeItem(
            id: 'lib',
            label: 'lib',
            value: 'lib',
            children: [
              TreeItem(
                id: 'lib/src',
                label: 'src',
                value: 'src',
                children: [
                  TreeItem(
                    id: 'lib/src/main.dart',
                    label: 'main.dart',
                    value: 'main',
                  ),
                ],
              ),
            ],
          ),
          TreeItem(id: 'README.md', label: 'README.md', value: 'readme'),
        ],
      );
    });

    test('projects expanded hierarchy with stable depth and connectors', () {
      expect(tree.rows.map((row) => row.item.id), [
        'lib',
        'lib/src',
        'lib/src/main.dart',
        'README.md',
      ]);
      expect(tree.rows.map((row) => row.depth), [0, 1, 2, 0]);
      expect(tree.rows[1].connector, '└─ ');
      expect(tree.rows[2].connector, '└─ ');
      expect(tree.view(), contains('main.dart'));
    });

    test('collapse hides descendants and keeps their selection on parent', () {
      tree.select('lib/src/main.dart');

      expect(tree.collapse('lib'), isTrue);
      expect(tree.rows.map((row) => row.item.id), ['lib', 'README.md']);
      expect(tree.selectedItem?.id, 'lib');
    });

    test(
      'keyboard navigation expands, collapses, and activates rows',
      () async {
        tree
          ..select('lib')
          ..update(const KeyMsg(Key(KeyType.left)));
        expect(tree.isExpanded('lib'), isFalse);

        tree.update(const KeyMsg(Key(KeyType.right)));
        expect(tree.isExpanded('lib'), isTrue);
        tree.update(const KeyMsg(Key(KeyType.right)));
        expect(tree.selectedItem?.id, 'lib/src');

        final (_, command) = tree.update(const KeyMsg(Key(KeyType.enter)));
        expect(command, isNotNull);
        expect(await command!.execute(), isA<TreeItemActivatedMsg<String>>());
      },
    );

    test('mouse wheel scrolls viewport without moving selection', () {
      final selected = tree.selectedItem;

      tree.update(
        const MouseMsg(
          action: MouseAction.wheel,
          button: MouseButton.wheelDown,
          x: 0,
          y: 0,
        ),
      );

      expect(tree.offset, 1);
      expect(tree.selectedItem, same(selected));
      expect(tree.visibleRows.first.item.id, 'lib/src');
    });

    test('horizontal panning is independent from tree expansion', () {
      expect(tree.horizontalOffset, 0);

      tree
        ..panBy(6)
        ..update(const KeyMsg(Key(KeyType.left, shift: true)));

      expect(tree.horizontalOffset, 4);
      expect(tree.isExpanded('lib'), isTrue);
      tree.update(const KeyMsg(Key(KeyType.right, shift: true)));
      expect(tree.horizontalOffset, 6);
      expect(Style.stripAnsi(tree.view()).split('\n').first, startsWith('b'));

      tree
        ..width = 6
        ..setHorizontalOffset(1000);
      expect(tree.horizontalOffset, tree.maxHorizontalOffset);
      expect(tree.horizontalOffset, lessThan(1000));
    });

    test('large movement clamps to the last selectable row', () {
      tree
        ..height = 20
        ..select('lib/src/main.dart')
        ..update(const KeyMsg(Key(KeyType.pageDown)));

      expect(tree.selectedItem?.id, 'README.md');

      tree.update(const KeyMsg(Key(KeyType.pageUp)));
      expect(tree.selectedItem?.id, 'lib');
    });

    test('horizontal panning preserves emoji and wide characters', () {
      final unicodeTree = TreeModel<String>(
        items: [
          TreeItem(
            id: 'unicode',
            label: '你好.dart',
            value: 'unicode',
            icon: '📁',
          ),
        ],
        styles: TreeStyles(cursor: '', leafIndicator: ''),
      );

      unicodeTree.setHorizontalOffset(1);
      var rendered = Style.stripAnsi(unicodeTree.view());
      expect(rendered, startsWith('📁'));
      expect(rendered, isNot(contains('\uFFFD')));

      unicodeTree.setHorizontalOffset(4);
      rendered = Style.stripAnsi(unicodeTree.view());
      expect(rendered, startsWith('你'));
      expect(rendered, isNot(contains('\uFFFD')));
    });

    test('replacement preserves expansion and selection by stable ID', () {
      tree
        ..collapse('lib/src')
        ..select('README.md')
        ..replaceItems([
          TreeItem(
            id: 'lib',
            label: 'lib',
            value: 'lib',
            children: [
              TreeItem(
                id: 'lib/src',
                label: 'source',
                value: 'src',
                children: [
                  TreeItem(
                    id: 'lib/src/next.dart',
                    label: 'next.dart',
                    value: 'next',
                  ),
                ],
              ),
            ],
          ),
          TreeItem(id: 'README.md', label: 'README', value: 'readme'),
        ]);

      expect(tree.isExpanded('lib/src'), isFalse);
      expect(tree.selectedItem?.id, 'README.md');
    });

    test('bulk expansion preserves selection by stable ID', () {
      tree
        ..collapseAll()
        ..select('README.md')
        ..expandAll();

      expect(tree.selectedItem?.id, 'README.md');
    });

    test('bulk collapse selects the nearest visible ancestor', () {
      tree
        ..select('lib/src/main.dart')
        ..collapseAll();

      expect(tree.selectedItem?.id, 'lib');
    });
  });

  group('TreeModel behavior delegation', () {
    test(
      'skips unselectable rows and activates through the behavior',
      () async {
        final tree = TreeModel<String>(
          items: [
            TreeItem(
              id: 'disabled-first',
              label: 'disabled first',
              value: 'x',
              selectable: false,
            ),
            TreeItem(id: 'a', label: 'A', value: 'a'),
            TreeItem(
              id: 'disabled-mid',
              label: 'disabled mid',
              value: 'x',
              selectable: false,
            ),
            TreeItem(id: 'b', label: 'B', value: 'b'),
            TreeItem(
              id: 'disabled-last',
              label: 'disabled last',
              value: 'x',
              selectable: false,
            ),
          ],
        );

        expect(tree.cursor, 1);
        expect(tree.selectedItem?.id, 'a');
        expect(tree.select('disabled-mid'), isFalse);

        tree.update(const KeyMsg(Key(KeyType.down)));
        expect(tree.cursor, 3);
        expect(tree.selectedItem?.id, 'b');
        tree.update(const KeyMsg(Key(KeyType.down)));
        expect(tree.selectedItem?.id, 'b');
        tree.update(const KeyMsg(Key(KeyType.up)));
        expect(tree.selectedItem?.id, 'a');
        tree.update(const KeyMsg(Key(KeyType.end)));
        expect(tree.selectedItem?.id, 'b');
        tree.update(const KeyMsg(Key(KeyType.home)));
        expect(tree.selectedItem?.id, 'a');

        final (_, command) = tree.update(const KeyMsg(Key(KeyType.enter)));
        expect(command, isNotNull);
        final message = await command!.execute();
        expect(message, isA<TreeItemActivatedMsg<String>>());
        expect((message as TreeItemActivatedMsg<String>).item.id, 'a');
      },
    );

    test('replacement preserves selection across reordered IDs', () {
      final tree = TreeModel<String>(
        items: [
          TreeItem(id: 'a', label: 'A', value: 'a'),
          TreeItem(id: 'b', label: 'B', value: 'b'),
          TreeItem(id: 'c', label: 'C', value: 'c'),
        ],
      );
      tree.select('b');
      expect(tree.cursor, 1);

      tree.replaceItems([
        TreeItem(id: 'c', label: 'C', value: 'c'),
        TreeItem(id: 'a', label: 'A', value: 'a'),
        TreeItem(id: 'b', label: 'B', value: 'b'),
      ]);
      expect(tree.selectedItem?.id, 'b');
      expect(tree.cursor, 2);
    });
  });
}
