import 'package:artisanal/bubbles.dart';
import 'package:artisanal/runtime.dart'
    show Cmd, FrameTickMsg, Key, KeyMsg, KeyType, ListActivatedMsg;
import 'package:test/test.dart';

KeyMsg _key(KeyType type) => KeyMsg(Key(type));

KeyMsg _text(String text) => KeyMsg(Key(KeyType.runes, runes: text.codeUnits));

void main() {
  group('ListModel behavior delegation', () {
    test('navigates with arrows, page keys, home, and end', () {
      final list = ListModel(
        height: 2,
        showTitle: false,
        showFilter: false,
        showStatusBar: false,
        showPagination: false,
        showHelp: false,
        items: [
          StringItem('a'),
          StringItem('b'),
          StringItem('c'),
          StringItem('d'),
          StringItem('e'),
        ],
      );
      expect(list.index, 0);
      expect(list.cursor, 0);

      list.update(_key(KeyType.down));
      expect(list.index, 1);
      expect(list.cursor, 1);

      list.update(_key(KeyType.down));
      expect(list.index, 2);
      expect(list.cursor, 0);
      expect(list.paginator.page, 1);

      list.update(_key(KeyType.pageDown));
      expect(list.index, 4);
      list.update(_key(KeyType.pageUp));
      expect(list.index, 2);

      list.update(_key(KeyType.home));
      expect(list.index, 0);
      list.update(_key(KeyType.end));
      expect(list.index, 4);
    });

    test('maps infiniteScrolling to wrap behavior', () {
      final clamped = ListModel(items: [StringItem('a'), StringItem('b')]);
      clamped.update(_key(KeyType.up));
      expect(clamped.index, 0);

      final wrapped = ListModel(
        infiniteScrolling: true,
        items: [StringItem('a'), StringItem('b')],
      );
      wrapped.update(_key(KeyType.up));
      expect(wrapped.index, 1);
      wrapped.update(_key(KeyType.down));
      expect(wrapped.index, 0);
    });

    test('activation proposes a message when no callback is set', () async {
      final itemA = StringItem('a');
      final itemB = StringItem('b');
      final list = ListModel(items: [itemA, itemB]);
      list.update(_key(KeyType.down));

      final (_, command) = list.update(_key(KeyType.enter));
      expect(command, isNotNull);
      final proposal = await command!.execute();
      expect(proposal, isA<ListActivatedMsg<ListItem>>());
      final activated = proposal as ListActivatedMsg<ListItem>;
      expect(activated.index, 1);
      expect(activated.key, same(itemB));
      expect(activated.item, same(itemB));
    });

    test(
      'activation delegates to onActivate and returns its command',
      () async {
        final itemA = StringItem('a');
        final itemB = StringItem('b');
        int? activatedIndex;
        ListItem? activatedItem;
        final list = ListModel(
          items: [itemA, itemB],
          onActivate: (index, item) {
            activatedIndex = index;
            activatedItem = item;
            return Cmd.message(const KeyMsg(Key(KeyType.end)));
          },
        );
        list.update(_key(KeyType.down));

        final (_, command) = list.update(_key(KeyType.enter));
        expect(activatedIndex, 1);
        expect(activatedItem, same(itemB));
        expect(command, isNotNull);
        expect(await command!.execute(), isA<KeyMsg>());
      },
    );

    test('typeahead uses filterValue labels and frame deltas for timeout', () {
      final list = ListModel(
        items: [
          StringItem('Apple'),
          StringItem('Banana'),
          StringItem('Cherry'),
        ],
      );

      list.update(_text('b'));
      expect(list.index, 1);

      list.update(
        FrameTickMsg(
          time: DateTime(2024),
          frameNumber: 1,
          delta: const Duration(milliseconds: 600),
        ),
      );
      list.update(_text('a'));
      expect(list.index, 0);
    });

    test('preserves highlight by stable item identity across reorder', () {
      final apple = StringItem('Apple');
      final banana = StringItem('Banana');
      final cherry = StringItem('Cherry');
      final list = ListModel(items: [apple, banana, cherry]);
      list.select(1);
      expect(list.selectedItem, same(banana));

      list.setItems([cherry, banana, apple]);
      expect(list.selectedItem, same(banana));
      expect(list.index, 1);

      list.setItems([banana, apple, cherry]);
      expect(list.selectedItem, same(banana));
      expect(list.index, 0);
    });
  });
}
