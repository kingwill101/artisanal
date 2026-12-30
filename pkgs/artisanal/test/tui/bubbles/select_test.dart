import 'package:artisanal/runtime.dart' show Key, KeyMsg, KeyType;
import 'package:artisanal/src/tui/bubbles/select.dart';
import 'package:test/test.dart';

String _plain(String s) => s.replaceAll(RegExp(r'\x1B\[[0-9;]*m'), '');

void _expectFits(String view, int width) {
  for (final line in _plain(view).split('\n')) {
    expect(line.length, lessThanOrEqualTo(width), reason: line);
  }
}

void main() {
  group('SelectModel width', () {
    test('setWidth ellipsizes title, items, and help', () {
      final model = SelectModel<String>(
        items: ['A very long option text here', 'Short'],
        title: 'Choose something wisely:',
      )..setWidth(20);
      final view = model.view();
      _expectFits(view, 20);
      expect(_plain(view), contains('A very long optio…'));
      expect(_plain(view), contains('Short'));
    });

    test('unbounded by default', () {
      final model = SelectModel<String>(
        items: ['A very long option text here'],
        title: 'Choose something wisely:',
      );
      expect(model.width, 0);
      expect(_plain(model.view()), contains('A very long option text here'));
    });
  });

  group('SelectModel behavior delegation', () {
    test('navigation and paging follow the shared behavior', () {
      final model = SelectModel<String>(
        items: List.generate(15, (i) => '$i'),
        showTitle: false,
        showHelp: false,
        showPagination: false,
      );

      model.update(const KeyMsg(Key(KeyType.down)));
      expect(model.cursor, 1);
      expect(model.selectedItem, '1');

      model.update(KeyMsg(Key(KeyType.runes, runes: 'j'.codeUnits)));
      expect(model.cursor, 2);

      model.update(const KeyMsg(Key(KeyType.end)));
      expect(model.cursor, 14);
      model.update(const KeyMsg(Key(KeyType.home)));
      expect(model.cursor, 0);
      model.update(const KeyMsg(Key(KeyType.pageDown)));
      expect(model.cursor, 10);
      model.update(const KeyMsg(Key(KeyType.pageUp)));
      expect(model.cursor, 0);
    });

    test('activation still emits SelectionMadeMsg', () async {
      final model = SelectModel<String>(items: ['Red', 'Green', 'Blue']);
      model.update(const KeyMsg(Key(KeyType.down)));

      final (_, command) = model.update(const KeyMsg(Key(KeyType.enter)));
      expect(command, isNotNull);
      final message = await command!.execute();
      expect(message, isA<SelectionMadeMsg<String>>());
      final selection = message as SelectionMadeMsg<String>;
      expect(selection.item, 'Green');
      expect(selection.index, 1);
    });

    test('empty select still emits no activation command', () {
      final model = SelectModel<String>(items: const []);
      final (_, command) = model.update(const KeyMsg(Key(KeyType.enter)));
      expect(command, isNull);
      expect(model.cursor, 0);
    });

    test('preserves highlight across data reorder by item identity', () async {
      final model = SelectModel<String>(
        items: ['Red', 'Green', 'Blue'],
        initialIndex: 1,
      );
      expect(model.cursor, 1);
      expect(model.selectedItem, 'Green');

      model.setItems(['Blue', 'Green', 'Red']);
      expect(model.cursor, 1);
      expect(model.selectedItem, 'Green');

      model.setItems(['Green', 'Red', 'Blue']);
      expect(model.cursor, 0);
      expect(model.selectedItem, 'Green');

      final (_, command) = model.update(const KeyMsg(Key(KeyType.enter)));
      final selection = await command!.execute() as SelectionMadeMsg<String>;
      expect(selection.item, 'Green');
      expect(selection.index, 0);
    });
  });

  group('MultiSelectModel behavior delegation', () {
    test('navigation moves the cursor used by toggles and confirm', () async {
      final model = MultiSelectModel<String>(
        items: ['a', 'b', 'c'],
        showTitle: false,
        showHint: false,
        showHelp: false,
        showPagination: false,
      );

      model.update(const KeyMsg(Key(KeyType.down)));
      expect(model.cursor, 1);
      model.update(const KeyMsg(Key(KeyType.space)));
      model.update(const KeyMsg(Key(KeyType.end)));
      expect(model.cursor, 2);
      model.update(const KeyMsg(Key(KeyType.space)));

      final (_, command) = model.update(const KeyMsg(Key(KeyType.enter)));
      final result = await command!.execute() as MultiSelectionMadeMsg<String>;
      expect(result.items, ['b', 'c']);
      expect(result.indices, [1, 2]);
    });
  });

  group('MultiSelectModel width', () {
    test('setWidth ellipsizes title, hint, items, and help', () {
      final model = MultiSelectModel<String>(
        items: ['A very long option text here', 'Short'],
        title: 'Choose several options wisely:',
      )..setWidth(20);
      final view = model.view();
      _expectFits(view, 20);
      expect(_plain(view), contains('A very long o…'));
      expect(_plain(view), contains('Short'));
    });
  });
}
