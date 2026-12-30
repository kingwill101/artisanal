import 'package:artisanal/behaviors.dart';
import 'package:artisanal/runtime.dart' show KeyMsg;
import 'package:artisanal/terminal.dart' show Key, KeyType;
import 'package:test/test.dart';

void main() {
  group('LayerHost', () {
    test('pushes, finds, updates, and pops layers in stack order', () {
      final host = LayerHost();
      const outer = LayerEntry(
        id: 'outer',
        scope: 'app',
        focusOwner: 'shell',
        bounds: PopupRect(x: 0, y: 0, width: 80, height: 24),
      );
      const inner = LayerEntry(id: 'inner', scope: 'pane', focusOwner: 'field');

      host.pushLayer(outer);
      host.pushLayer(inner);
      expect(host.length, 2);
      expect(host.layers, <LayerEntry>[outer, inner]);
      expect(host.topFirst, <LayerEntry>[inner, outer]);
      expect(host.topLayer, inner);
      expect(host.findLayer('outer'), outer);
      expect(host.contains(inner), isTrue);
      expect(host.topLayerForScope('app'), outer);
      expect(host.layersForScope('pane'), <LayerEntry>[inner]);

      const updated = LayerEntry(
        id: 'inner',
        bounds: PopupRect(x: 2, y: 2, width: 4, height: 4),
      );
      expect(host.updateLayer(updated), isTrue);
      expect(host.topLayer, updated);
      expect(host.updateLayer(const LayerEntry(id: 'missing')), isFalse);

      expect(host.popLayer('outer'), outer);
      expect(host.layers, <LayerEntry>[updated]);
      expect(host.popTop(), updated);
      expect(host.isEmpty, isTrue);
      expect(host.popLayer('missing'), isNull);
    });

    test('rejects duplicate active layer ids', () {
      final host = LayerHost();
      host.pushLayer(const LayerEntry(id: 'popup'));
      expect(
        () => host.pushLayer(const LayerEntry(id: 'popup')),
        throwsArgumentError,
      );
    });

    test('routes keys first-first / app / last, topmost-first', () {
      final host = LayerHost();
      host.pushLayer(const LayerEntry(id: 'outer', keysFirst: false));
      host.pushLayer(const LayerEntry(id: 'inner', keysFirst: true));
      host.pushLayer(const LayerEntry(id: 'top', keysFirst: true));
      final msg = const KeyMsg(Key(KeyType.escape));
      final log = <String>[];

      final result = host.routeKey(
        msg,
        deliver: (layer, message) {
          log.add('layer:${layer.id}');
          return const Bubble();
        },
        app: (message) {
          log.add('app');
          return const Bubble();
        },
      );

      expect(result, isA<Bubble>());
      expect(log, <String>['layer:top', 'layer:inner', 'app', 'layer:outer']);
    });

    test('stops at the first handled layer or app handler', () {
      final host = LayerHost();
      host.pushLayer(const LayerEntry(id: 'outer', keysFirst: false));
      host.pushLayer(const LayerEntry(id: 'inner', keysFirst: true));
      final msg = const KeyMsg(Key(KeyType.escape));

      var log = <String>[];
      var result = host.routeKey(
        msg,
        deliver: (layer, message) {
          log.add('layer:${layer.id}');
          return layer.id == 'inner' ? const Handled() : const Bubble();
        },
        app: (message) {
          log.add('app');
          return const Bubble();
        },
      );
      expect(result, isA<Handled>());
      expect(log, <String>['layer:inner']);

      log = <String>[];
      result = host.routeKey(
        msg,
        deliver: (layer, message) {
          log.add('layer:${layer.id}');
          return const Bubble();
        },
        app: (message) {
          log.add('app');
          return const Handled();
        },
      );
      expect(result, isA<Handled>());
      expect(log, <String>['layer:inner', 'app']);

      log = <String>[];
      result = host.routeKey(
        msg,
        deliver: (layer, message) {
          log.add('layer:${layer.id}');
          return layer.id == 'outer' ? const Handled() : const Bubble();
        },
        app: (message) {
          log.add('app');
          return const Bubble();
        },
      );
      expect(result, isA<Handled>());
      expect(log, <String>['layer:inner', 'app', 'layer:outer']);
    });

    test('routes outside presses only to the topmost dismissible layer', () {
      final host = LayerHost();
      const outer = LayerEntry(
        id: 'outer',
        bounds: PopupRect(x: 0, y: 0, width: 80, height: 24),
      );
      const inner = LayerEntry(
        id: 'inner',
        bounds: PopupRect(x: 10, y: 10, width: 5, height: 5),
      );
      host.pushLayer(outer);
      host.pushLayer(inner);

      expect(host.outsidePressTarget(11, 11), isNull);
      expect(host.outsidePressTarget(50, 1), inner);
      expect(host.outsidePressTarget(2, 2), inner);

      host.pushLayer(const LayerEntry(id: 'blocked', dismissible: false));
      expect(host.outsidePressTarget(50, 1), isNull);
      host.popTop();

      expect(host.popTop(), inner);
      expect(host.outsidePressTarget(50, 1), isNull);
      expect(host.outsidePressTarget(90, 1), outer);
      expect(host.outsidePressTarget(20, 5), isNull);

      host.pushLayer(const LayerEntry(id: 'unbounded'));
      expect(host.outsidePressTarget(20, 5)?.id, 'unbounded');
    });

    test('dismissTop pops dismissible top layer and notifies once', () {
      final host = LayerHost();
      final reasons = <DismissReason>[];
      host.pushLayer(
        LayerEntry(id: 'outer', onDismiss: (reason) => reasons.add(reason)),
      );
      host.pushLayer(
        LayerEntry(id: 'inner', onDismiss: (reason) => reasons.add(reason)),
      );

      final dismissed = host.dismissTop(DismissReason.outsidePress);
      expect(dismissed?.id, 'inner');
      expect(reasons, <DismissReason>[DismissReason.outsidePress]);
      expect(host.topLayer?.id, 'outer');

      host.clear();
      expect(host.isEmpty, isTrue);
      expect(host.dismissTop(DismissReason.programmatic), isNull);
      expect(reasons, hasLength(1));
    });
  });
}
