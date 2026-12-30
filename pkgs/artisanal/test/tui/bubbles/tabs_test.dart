import 'package:artisanal/bubbles.dart';
import 'package:artisanal/runtime.dart' show Key, KeyMsg, KeyType;
import 'package:test/test.dart';

KeyMsg _key(KeyType type) => KeyMsg(Key(type));

void main() {
  group('TabsModel', () {
    test('left/right navigation selects enabled tabs and skips disabled', () {
      final changes = <int>[];
      final model = TabsModel(
        tabs: const [
          TabItem('One'),
          TabItem('Two', enabled: false),
          TabItem('Three'),
          TabItem('Four'),
        ],
        onChanged: (index) {
          changes.add(index);
          return null;
        },
      );

      expect(model.selectedIndex, 0);
      expect(model.highlightIndex, 0);

      model.update(_key(KeyType.right));
      expect(model.selectedIndex, 2, reason: 'disabled Two is skipped');
      model.update(_key(KeyType.right));
      expect(model.selectedIndex, 3);
      model.update(_key(KeyType.right));
      expect(model.selectedIndex, 3, reason: 'no wrap at the end');
      model.update(_key(KeyType.left));
      expect(model.selectedIndex, 2);
      model.update(_key(KeyType.home));
      expect(model.selectedIndex, 0);
      model.update(_key(KeyType.end));
      expect(model.selectedIndex, 3);
      expect(changes, [2, 3, 2, 0, 3]);
    });

    test('wrap option wraps past ends', () {
      final model = TabsModel(
        tabs: const [TabItem('A'), TabItem('B'), TabItem('C')],
        wrap: true,
      );

      model.update(_key(KeyType.left));
      expect(model.selectedIndex, 2);
      model.update(_key(KeyType.right));
      expect(model.selectedIndex, 0);
    });

    test('space and enter activate and emit fallback message', () async {
      final model = TabsModel(
        tabs: const [TabItem('One'), TabItem('Two')],
        selectedIndex: 1,
      );
      final (_, spaceCmd) = model.update(_key(KeyType.space));
      expect(spaceCmd, isNotNull);
      final spaceMsg = await spaceCmd!.execute();
      expect(spaceMsg, isA<TabSelectedMsg>());
      expect((spaceMsg as TabSelectedMsg).index, 1);

      model.update(_key(KeyType.left));
      expect(model.selectedIndex, 0);
      final (_, enterCmd) = model.update(_key(KeyType.enter));
      expect(enterCmd, isNotNull);
      final enterMsg = await enterCmd!.execute();
      expect((enterMsg as TabSelectedMsg).index, 0);
    });

    test('all disabled tabs ignore input and still render', () {
      final model = TabsModel(
        tabs: const [
          TabItem('A', enabled: false),
          TabItem('B', enabled: false),
        ],
      );

      expect(model.highlightIndex, -1);
      final (_, cmd) = model.update(_key(KeyType.right));
      expect(cmd, isNull);
      expect(model.view(), contains('A'));
      expect(model.view(), contains('B'));
    });

    test('view marks selected tab and setTabs keeps selection in range', () {
      final model = TabsModel(
        tabs: const [TabItem('One'), TabItem('Two'), TabItem('Three')],
        selectedIndex: 2,
      );
      String plain(String view) =>
          view.replaceAll(RegExp(r'\x1B\[[0-9;]*m'), '');
      expect(plain(model.view()), contains('[Three]'));

      model.setTabs(const [TabItem('Alpha'), TabItem('Beta')]);
      expect(model.selectedIndex, 1);
      expect(plain(model.view()), contains('[Beta]'));
    });
  });
}
