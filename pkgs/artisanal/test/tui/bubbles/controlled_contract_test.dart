import 'package:artisanal/bubbles.dart';
import 'package:artisanal/runtime.dart'
    show Cmd, Key, KeyMsg, KeyType, TextChangedMsg;
import 'package:test/test.dart';

KeyMsg _key(KeyType type) => KeyMsg(Key(type));

KeyMsg _char(String text) => KeyMsg(Key.char(text));

Future<Object?> _exec(Cmd? cmd) async {
  if (cmd == null) return null;
  return cmd.execute();
}

void main() {
  group('ListModel controlled contract', () {
    test(
      'initialIndex seeds highlight and later navigation updates internally',
      () {
        final changes = <int>[];
        final model = ListModel(
          items: [StringItem('a'), StringItem('b'), StringItem('c')],
          initialIndex: 2,
          showTitle: false,
          showFilter: false,
          showStatusBar: false,
          showPagination: false,
          showHelp: false,
          onChanged: (index) {
            changes.add(index);
            return null;
          },
        );

        expect(model.index, 2);
        expect(model.selectedItem, isA<StringItem>());
        expect((model.selectedItem as StringItem).value, 'c');

        model.update(_key(KeyType.up));
        expect(
          model.index,
          1,
          reason: 'initialIndex is not a controlled lock-in',
        );
        expect(changes, [1]);

        model.select(0);
        expect(model.index, 0);
        expect(changes, [1], reason: 'programmatic select is sync only');
      },
    );

    test(
      'controlled proposals leave highlight unchanged until select sync',
      () {
        final changes = <int>[];
        final model = ListModel(
          items: [
            StringItem('a'),
            StringItem('b'),
            StringItem('c'),
            StringItem('d'),
          ],
          initialIndex: 1,
          controlled: true,
          showTitle: false,
          showFilter: false,
          showStatusBar: false,
          showPagination: false,
          showHelp: false,
          onChanged: (index) {
            changes.add(index);
            return null;
          },
        );

        model.update(_key(KeyType.down));
        expect(changes, [2]);
        expect(model.index, 1, reason: 'host has not accepted the proposal');

        model.select(2);
        expect(model.index, 2);
        expect(changes, [2], reason: 'accepting sync is not a new proposal');

        model.update(_key(KeyType.down));
        expect(changes, [2, 3]);
        expect(model.index, 2);
      },
    );

    test('navigation proposals return the callback command', () async {
      final model = ListModel(
        items: [StringItem('a'), StringItem('b')],
        showTitle: false,
        showFilter: false,
        showStatusBar: false,
        showPagination: false,
        showHelp: false,
        onChanged: (index) => Cmd.message(const KeyMsg(Key(KeyType.end))),
      );

      final (_, cmd) = model.update(_key(KeyType.down));
      expect(model.index, 1);
      expect(cmd, isNotNull);
      expect(await _exec(cmd), isA<KeyMsg>());
    });
  });

  group('SelectModel controlled contract', () {
    test(
      'initialIndex seeds cursor and later navigation updates internally',
      () {
        final changes = <int>[];
        final model = SelectModel<String>(
          items: const ['a', 'b', 'c'],
          initialIndex: 2,
          onChanged: (index) {
            changes.add(index);
            return null;
          },
        );

        expect(model.cursor, 2);
        expect(model.selectedItem, 'c');

        model.update(_key(KeyType.up));
        expect(model.cursor, 1);
        expect(model.selectedItem, 'b');
        expect(changes, [1]);

        model.setCursor(0);
        expect(model.cursor, 0);
        expect(changes, [1], reason: 'programmatic setCursor is sync only');
      },
    );

    test(
      'controlled proposals leave cursor unchanged until setCursor sync',
      () async {
        final changes = <int>[];
        final model = SelectModel<String>(
          items: const ['a', 'b', 'c'],
          controlled: true,
          onChanged: (index) {
            changes.add(index);
            return null;
          },
        );

        model.update(_key(KeyType.down));
        expect(changes, [1]);
        expect(model.cursor, 0, reason: 'host rejected proposal');

        model.setCursor(1);
        expect(model.cursor, 1);
        expect(changes, [1], reason: 'accepting sync is not a proposal');

        model.update(_key(KeyType.down));
        expect(changes, [1, 2]);
        expect(model.cursor, 1);

        final (_, cmd) = model.update(_key(KeyType.enter));
        final message = await _exec(cmd);
        expect(message, isA<SelectionMadeMsg<String>>());
        expect((message as SelectionMadeMsg<String>).index, 1);
      },
    );
  });

  group('MultiSelectModel controlled contract', () {
    test('initial selection seeds state and toggles update internally', () {
      final changes = <Set<int>>[];
      final model = MultiSelectModel<String>(
        items: const ['a', 'b', 'c'],
        initialIndex: 1,
        initialSelected: {0},
        onChanged: (indices) {
          changes.add(indices);
          return null;
        },
      );

      expect(model.cursor, 1);
      expect(model.selectedIndices, {0});

      model.update(_key(KeyType.space));
      expect(model.selectedIndices, {0, 1});
      expect(changes.single, {0, 1});

      model.update(_key(KeyType.end));
      expect(model.cursor, 2);
      model.update(_key(KeyType.space));
      expect(model.selectedIndices, {0, 1, 2});
      expect(changes.length, 2);

      expect(model.setSelectedIndices([1]), isTrue);
      expect(model.selectedIndices, {1});
      expect(model.selectedItems, ['b']);
      expect(
        changes.length,
        2,
        reason: 'programmatic setSelectedIndices is sync only',
      );
      expect(model.setSelectedIndices([1]), isFalse);
    });

    test('controlled proposals leave selection unchanged until sync', () async {
      final changes = <Set<int>>[];
      final model = MultiSelectModel<String>(
        items: const ['a', 'b', 'c'],
        initialIndex: 1,
        initialSelected: {0},
        controlled: true,
        onChanged: (indices) {
          changes.add(indices);
          return null;
        },
      );

      model.update(_key(KeyType.space));
      expect(changes.single, {0, 1});
      expect(model.selectedIndices, {0}, reason: 'host rejected proposal');

      model.setSelectedIndices([0, 1]);
      expect(model.selectedIndices, {0, 1});
      expect(changes.length, 1);

      final (_, cmd) = model.update(_key(KeyType.enter));
      final message = await _exec(cmd);
      expect(message, isA<MultiSelectionMadeMsg<String>>());
      expect((message as MultiSelectionMadeMsg<String>).indices, [0, 1]);
    });
  });

  group('TextInputModel controlled contract', () {
    test('defaultValue seeds text and later edits update internally', () {
      final changes = <String>[];
      final input = TextInputModel(
        defaultValue: 'ab',
        onChanged: (value) {
          changes.add(value);
          return null;
        },
      )..focus();

      expect(input.value, 'ab');

      input.update(_char('c'));
      expect(input.value, 'abc');
      expect(changes, ['abc']);

      input.setText('other');
      expect(input.value, 'other');
      expect(changes, ['abc'], reason: 'programmatic setText is sync only');
    });

    test('controlled proposals leave document unchanged until value sync', () {
      final changes = <String>[];
      final input = TextInputModel(
        defaultValue: 'ab',
        controlled: true,
        onChanged: (value) {
          changes.add(value);
          return null;
        },
      )..focus();

      input.update(_char('c'));
      expect(changes, ['abc']);
      expect(input.value, 'ab', reason: 'host rejected proposal');
      expect(input.position, 2);

      input.value = 'abc';
      expect(input.value, 'abc');
      expect(changes, ['abc']);

      input.update(_char('d'));
      expect(changes, ['abc', 'abcd']);
      expect(input.value, 'abc');
    });

    test('controlled without callback emits TextChangedMsg proposal', () async {
      final input = TextInputModel(defaultValue: 'a', controlled: true)
        ..focus();

      final (_, cmd) = input.update(_char('b'));
      expect(input.value, 'a');
      final message = await _exec(cmd);
      expect(message, isA<TextChangedMsg>());
      expect((message as TextChangedMsg).text, 'ab');
      expect(message.cursor, 2);
    });

    test('controlled paste emits TextChangedMsg proposal', () async {
      final input = TextInputModel(defaultValue: 'ab', controlled: true)
        ..focus();

      final (_, cmd) = input.update(PasteMsg('XY'));
      expect(input.value, 'ab', reason: 'host rejected proposal');
      final message = await _exec(cmd);
      expect(message, isA<TextChangedMsg>());
      expect((message as TextChangedMsg).text, 'abXY');
      expect(message.cursor, 4);
    });
  });

  group('TextAreaModel controlled contract', () {
    test('defaultValue seeds text and later edits update internally', () {
      final changes = <String>[];
      final area = TextAreaModel(
        defaultValue: 'hi',
        onChanged: (value) {
          changes.add(value);
          return null;
        },
      )..focus();

      expect(area.value, 'hi');

      area.update(_char('!'));
      expect(area.value, 'hi!');
      expect(changes, ['hi!']);

      area.setValue('reset');
      expect(area.value, 'reset');
      expect(changes, ['hi!'], reason: 'programmatic setValue is sync only');
    });

    test('controlled proposals leave document unchanged until value sync', () {
      final changes = <String>[];
      final area = TextAreaModel(
        defaultValue: 'hi',
        controlled: true,
        onChanged: (value) {
          changes.add(value);
          return null;
        },
      )..focus();

      area.update(_char('!'));
      expect(changes, ['hi!']);
      expect(area.value, 'hi', reason: 'host rejected proposal');

      area.setValue('hi!');
      expect(area.value, 'hi!');
      expect(changes, ['hi!']);
    });

    test('controlled without callback emits TextChangedMsg proposal', () async {
      final area = TextAreaModel(defaultValue: 'hi', controlled: true)..focus();

      final (_, cmd) = area.update(_char('!'));
      expect(area.value, 'hi');
      final message = await _exec(cmd);
      expect(message, isA<TextChangedMsg>());
      expect((message as TextChangedMsg).text, 'hi!');
    });

    test('controlled paste emits TextChangedMsg proposal', () async {
      final area = TextAreaModel(defaultValue: 'hi', controlled: true)..focus();

      final (_, cmd) = area.update(PasteMsg('XY'));
      expect(area.value, 'hi', reason: 'host rejected proposal');
      final message = await _exec(cmd);
      expect(message, isA<TextChangedMsg>());
      expect((message as TextChangedMsg).text, 'hiXY');
    });
  });

  group('FormModel controlled contract', () {
    test('FormField.defaultValue seeds fields and edits update internally', () {
      final changes = <(String, String)>[];
      final form = FormModel(
        fields: const [
          FormField(name: 'name', label: 'Name', defaultValue: 'Al'),
        ],
        onChanged: (name, value) {
          changes.add((name, value));
          return null;
        },
      );

      expect(form.values['name'], 'Al');

      form.update(_char('i'));
      expect(form.values['name'], 'Ali');
      expect(changes, [('name', 'Ali')]);

      form.setValue('name', 'Bob');
      expect(form.values['name'], 'Bob');
      expect(changes.length, 1, reason: 'setValue is sync only');
    });

    test('controlled proposals keep field value until setValue sync', () {
      final changes = <(String, String)>[];
      final form = FormModel(
        fields: const [
          FormField(name: 'name', label: 'Name', defaultValue: 'Al'),
        ],
        controlled: true,
        onChanged: (name, value) {
          changes.add((name, value));
          return null;
        },
      );

      form.update(_char('i'));
      expect(changes, [('name', 'Ali')]);
      expect(form.values['name'], 'Al', reason: 'host rejected proposal');

      form.setValue('name', 'Ali');
      expect(form.values['name'], 'Ali');
      expect(changes, [('name', 'Ali')]);
    });

    test(
      'controlled without callback emits FormFieldChangedMsg proposal',
      () async {
        final form = FormModel(
          fields: const [FormField(name: 'name', label: 'Name')],
          controlled: true,
        );

        final (_, cmd) = form.update(_char('a'));
        expect(form.values['name'], '');
        final message = await _exec(cmd);
        expect(message, isA<FormFieldChangedMsg>());
        expect((message as FormFieldChangedMsg).name, 'name');
        expect(message.value, 'a');
      },
    );
  });
}
