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

    test('keyless children (repeated null keys) update without throwing', () {
      final owner = BuildOwner();
      final tree = ElementTree(
        Column(children: [Text('a'), Text('b'), Text('c')]),
        owner: owner,
      );
      addTearDown(tree.unmount);

      tree.root.updateChildren([
        Text('a2'),
        Text('b2'),
        Text('c2'),
        Text('d2'),
      ]);
      expect(tree.root.children.length, 4);

      tree.root.updateChildren([Text('only')]);
      expect(tree.root.children.length, 1);
    });

    test(
      'duplicate error message, order, and pre-mutation guard unchanged',
      () {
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
        final before = List.of(tree.root.children);

        // k1 repeats at index 2, before k2 repeats at index 3: k1 must win.
        expect(
          () => tree.root.updateChildren([
            Text('a', key: const ValueKey('k1')),
            Text('b', key: const ValueKey('k2')),
            Text('a2', key: const ValueKey('k1')),
            Text('b2', key: const ValueKey('k2')),
          ]),
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'message',
              'Duplicate key ${const ValueKey('k1')} in children of Column. '
                  'Keys must be unique among siblings.',
            ),
          ),
        );
        // Guard runs before any mutation: mounted children are untouched.
        expect(tree.root.children, orderedEquals(before));
      },
    );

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
