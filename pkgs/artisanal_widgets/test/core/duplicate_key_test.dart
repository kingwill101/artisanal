import 'package:artisanal_widgets/src/widgets/core/element.dart';
import 'package:artisanal_widgets/src/widgets/core/key.dart';
import 'package:artisanal_widgets/src/widgets/layout/_layout_core.dart';
import 'package:test/test.dart';

void main() {
  group('duplicate sibling keys', () {
    test('updateChildren throws StateError on duplicate new keys', () {
      final owner = BuildOwner();
      final tree = ElementTree(
        Column(
          children: [
            Text('a', key: const ValueKey('k1')),
            Text('b', key: const ValueKey('k2')),
          ],
        ),
        owner: owner,
      );
      addTearDown(tree.unmount);

      expect(
        () => tree.root.updateChildren([
          Text('a', key: const ValueKey('dup')),
          Text('b', key: const ValueKey('dup')),
        ]),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('Duplicate key'),
          ),
        ),
      );
    });

    test('unique sibling keys reconcile normally', () {
      final owner = BuildOwner();
      final tree = ElementTree(
        Column(
          children: [
            Text('a', key: const ValueKey('k1')),
            Text('b', key: const ValueKey('k2')),
          ],
        ),
        owner: owner,
      );
      addTearDown(tree.unmount);

      // Reordered unique keys must not throw and must keep both slots.
      tree.root.updateChildren([
        Text('b2', key: const ValueKey('k2')),
        Text('a2', key: const ValueKey('k1')),
      ]);
      expect(tree.root.children.length, 2);
    });
  });
}
