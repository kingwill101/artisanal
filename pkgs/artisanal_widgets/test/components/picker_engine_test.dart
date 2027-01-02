import 'package:artisanal_widgets/src/widgets/components/picker_engine.dart';
import 'package:test/test.dart';

/// Builds an engine over plain strings mirroring how DialogSelect and
/// SettingsList wire their predicates in initState: substring matching,
/// identity by value, and a preferred index of the first row.
PickerEngine<String> _engine(
  List<String> items, {
  Set<String> disabled = const <String>{},
  List<String>? highlights,
}) {
  final engine = PickerEngine<String>(
    matchesQuery: (item, query) =>
        item.toLowerCase().contains(query.toLowerCase()),
    searchScore: (item, query) =>
        item.toLowerCase().contains(query.toLowerCase()) ? 1 : 0,
    isDisabled: (item) => disabled.contains(item),
    isSameItem: (left, right) => left == right,
    preferredIndex: (items, {required bool preserveSelection}) => 0,
    onHighlightChanged: highlights?.add,
  )..updateItems(items);
  engine.recompute(preserveSelection: false);
  return engine;
}

void main() {
  group('PickerEngine.move wrap', () {
    test('wraps forward past the end to the first item', () {
      final engine = _engine(const ['a', 'b', 'c']);
      engine.selectIndex(2);

      expect(engine.move(1, wrap: true), isTrue);

      expect(engine.selectedIndex, 0);
      expect(engine.selectedItem, 'a');
    });

    test('wraps backward past the start to the last item', () {
      final engine = _engine(const ['a', 'b', 'c']);

      expect(engine.move(-1, wrap: true), isTrue);

      expect(engine.selectedIndex, 2);
      expect(engine.selectedItem, 'c');
    });

    test('wrap skipping disabled steps over a disabled first item', () {
      final engine = _engine(const ['a', 'b', 'c', 'd'], disabled: const {'a'});
      engine.selectIndex(3);

      expect(engine.move(1, wrap: true, skipDisabled: true), isTrue);

      expect(engine.selectedIndex, 1);
      expect(engine.selectedItem, 'b');
    });

    test('wrap skipping disabled steps over a disabled last item', () {
      final engine = _engine(const ['a', 'b', 'c', 'd'], disabled: const {'d'});

      expect(engine.move(-1, wrap: true, skipDisabled: true), isTrue);

      expect(engine.selectedIndex, 2);
      expect(engine.selectedItem, 'c');
    });

    test('wrap skipping disabled is rejected when every item is disabled', () {
      final engine = _engine(const ['a', 'b'], disabled: const {'a', 'b'});

      expect(engine.move(1, wrap: true, skipDisabled: true), isFalse);

      expect(engine.selectedIndex, 0);
      expect(engine.selectedItem, 'a');
    });

    test('unwrapped move clamps at both ends instead of wrapping', () {
      final engine = _engine(const ['a', 'b', 'c']);
      engine.selectIndex(2);

      expect(engine.move(1), isTrue);
      expect(engine.selectedIndex, 2);
      expect(engine.selectedItem, 'c');

      engine.selectIndex(0);
      expect(engine.move(-1), isTrue);
      expect(engine.selectedIndex, 0);
      expect(engine.selectedItem, 'a');
    });

    test('page, home and end clamp instead of wrapping', () {
      final engine = _engine(List.generate(15, (i) => 'item$i'));

      engine.selectIndex(3);
      expect(engine.page(-1), isTrue);
      expect(engine.selectedIndex, 0);

      engine.selectIndex(12);
      expect(engine.page(1), isTrue);
      expect(engine.selectedIndex, 14);
      expect(engine.selectedItem, 'item14');

      expect(engine.home(), isTrue);
      expect(engine.selectedIndex, 0);

      expect(engine.end(), isTrue);
      expect(engine.selectedIndex, 14);
    });

    test('highlight callback fires on wrapped moves', () {
      final highlights = <String>[];
      final engine = _engine(const ['a', 'b', 'c'], highlights: highlights);
      engine.selectIndex(2);

      var previous = engine.selectedItem;
      expect(engine.move(1, wrap: true), isTrue);
      engine.notifySelectionChanged(previous);
      expect(highlights, ['a']);

      previous = engine.selectedItem;
      expect(engine.move(-1, wrap: true), isTrue);
      engine.notifySelectionChanged(previous);
      expect(highlights, ['a', 'c']);

      engine.notifySelectionChanged(engine.selectedItem);
      expect(highlights, ['a', 'c']);
    });
  });
}
