import 'package:artisanal_widgets/widgets.dart';
import 'package:artisanal_widgets/testing.dart';
import 'package:test/test.dart';

import '../testing/loose_layout_host.dart';

Future<void> _pump(WidgetTester tester, Widget child) =>
    tester.pumpWidget(LooseLayoutHost(child: child));

void main() {
  group('ListView.builder build caching', () {
    test('builds every item eagerly, not just the visible window', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      var calls = 0;
      Widget buildItem(BuildContext context, int index) {
        calls++;
        return Text('Item $index');
      }

      await _pump(
        tester,
        Container(
          width: 30,
          height: 5,
          child: ListView.builder(itemCount: 40, itemBuilder: buildItem),
        ),
      );

      // Eager by design (see ListView.builder doc): all items are built and
      // mounted so variable heights measure exactly. VirtualListView is the
      // windowed alternative. (Mount may build twice; the claim asserted
      // here is that every index was built, not the exact mount count.)
      expect(calls, greaterThanOrEqualTo(40));
      expect(tester.locateText('Item 0'), isNotNull);
    });

    test('same builder and count across rebuilds does not rebuild', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      var calls = 0;
      Widget buildItem(BuildContext context, int index) {
        calls++;
        return Text('Item $index');
      }

      Widget list() => Container(
        width: 30,
        height: 5,
        child: ListView.builder(itemCount: 40, itemBuilder: buildItem),
      );

      await _pump(tester, list());
      final afterMount = calls;
      expect(afterMount, greaterThanOrEqualTo(40));

      await _pump(tester, list());
      expect(calls, afterMount);
      expect(tester.locateText('Item 0'), isNotNull);
    });

    test('a new builder closure rebuilds with the new output', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      var calls = 0;
      Widget buildItem(BuildContext context, int index) {
        calls++;
        return Text('Item $index');
      }

      await _pump(
        tester,
        Container(
          width: 30,
          height: 5,
          child: ListView.builder(itemCount: 4, itemBuilder: buildItem),
        ),
      );
      final afterMount = calls;

      await _pump(
        tester,
        Container(
          width: 30,
          height: 5,
          child: ListView.builder(
            itemCount: 4,
            itemBuilder: (context, index) {
              calls++;
              return Text('Fresh $index');
            },
          ),
        ),
      );

      expect(calls, greaterThan(afterMount));
      expect(tester.locateText('Fresh 0'), isNotNull);
      expect(tester.locateText('Item 0'), isNull);
    });

    test('changing itemCount rebuilds', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      var calls = 0;
      Widget buildItem(BuildContext context, int index) {
        calls++;
        return Text('Item $index');
      }

      Widget list(int count) => Container(
        width: 30,
        height: 5,
        child: ListView.builder(itemCount: count, itemBuilder: buildItem),
      );

      await _pump(tester, list(4));
      final afterMount = calls;

      await _pump(tester, list(6));
      expect(calls, greaterThan(afterMount));
      expect(tester.locateText('Item 0'), isNotNull);
    });

    test('separated builders are cached across rebuilds', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      var itemCalls = 0;
      var separatorCalls = 0;
      Widget buildItem(BuildContext context, int index) {
        itemCalls++;
        return Text('Row $index');
      }

      Widget buildSeparator(BuildContext context, int index) {
        separatorCalls++;
        return Text('Sep $index');
      }

      Widget list() => Container(
        width: 30,
        height: 8,
        child: ListView.separated(
          itemCount: 4,
          itemBuilder: buildItem,
          separatorBuilder: buildSeparator,
        ),
      );

      await _pump(tester, list());
      final itemAfterMount = itemCalls;
      final separatorAfterMount = separatorCalls;
      expect(itemAfterMount, greaterThanOrEqualTo(4));
      expect(separatorAfterMount, greaterThanOrEqualTo(3));

      await _pump(tester, list());
      expect(itemCalls, itemAfterMount);
      expect(separatorCalls, separatorAfterMount);
      expect(tester.locateText('Row 0'), isNotNull);
      expect(tester.locateText('Sep 0'), isNotNull);
    });
  });
}
