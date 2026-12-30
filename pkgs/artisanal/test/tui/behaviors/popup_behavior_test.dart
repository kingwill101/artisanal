import 'package:artisanal/behaviors.dart';
import 'package:artisanal/runtime.dart'
    show KeyMsg, MouseAction, MouseButton, MouseMsg;
import 'package:artisanal/terminal.dart' show Key, KeyType;
import 'package:test/test.dart';

import 'fake_behavior_context.dart';

const KeyMsg _escape = KeyMsg(Key(KeyType.escape));

MouseMsg _press(int x, int y) =>
    MouseMsg(action: MouseAction.press, button: MouseButton.left, x: x, y: y);

void main() {
  group('PopupBehavior', () {
    test('place computes placement and updates dismissal bounds', () {
      final popup = PopupBehavior(
        id: 'popup',
        focusOrder: const <String>['a'],
        initialFocus: 'a',
      );
      final placed = popup.place(
        anchor: const PopupRect(x: 10, y: 5, width: 4, height: 1),
        width: 8,
        height: 3,
        bounds: const PopupRect(x: 0, y: 0, width: 40, height: 20),
      );

      expect(placed.rect, const PopupRect(x: 10, y: 6, width: 8, height: 3));
      expect(placed.side, PopupSide.below);
      expect(popup.placement, placed);
      expect(popup.dismiss.bounds, placed.rect);
    });

    test('open registers layer, traps focus, and close restores focus', () {
      final host = LayerHost();
      final context = FakeBehaviorContext(layerHost: host, initialFocus: 'app');
      final reasons = <DismissReason>[];
      final openChanges = <bool>[];
      final popup = PopupBehavior(
        id: 'popup',
        scope: 'app',
        focusOwner: 'field',
        focusOrder: const <String>['a', 'b'],
        initialFocus: 'a',
        onDismiss: reasons.add,
        onOpenChanged: openChanges.add,
      );
      popup.place(
        anchor: const PopupRect(x: 2, y: 2, width: 3, height: 1),
        width: 5,
        height: 2,
        bounds: const PopupRect(x: 0, y: 0, width: 20, height: 10),
      );

      expect(popup.open(context), isTrue);
      expect(popup.isOpen, isTrue);
      expect(context.focusedId, 'a');
      expect(popup.focusTrap.isActive, isTrue);
      expect(host.length, 1);
      final layer = host.topLayer!;
      expect(layer.id, 'popup');
      expect(layer.scope, 'app');
      expect(layer.focusOwner, 'field');
      expect(layer.bounds, const PopupRect(x: 2, y: 3, width: 5, height: 2));
      expect(openChanges, <bool>[true]);
      expect(popup.open(context), isFalse);
      expect(host.length, 1);

      expect(popup.close(context), isTrue);
      expect(popup.isOpen, isFalse);
      expect(host.isEmpty, isTrue);
      expect(context.focusedId, 'app');
      expect(popup.focusTrap.isActive, isFalse);
      expect(reasons, <DismissReason>[DismissReason.programmatic]);
      expect(openChanges, <bool>[true, false]);
    });

    test('open is transactional when layer or focus capability is missing', () {
      final noFocusPopup = PopupBehavior(
        id: 'no-focus',
        focusOrder: const <String>['a'],
      );
      final noFocusHost = LayerHost();
      final noFocusContext = FakeBehaviorContext(
        layerHost: noFocusHost,
        initialFocus: 'app',
        focusRegistry: false,
      );
      expect(() => noFocusPopup.open(noFocusContext), throwsUnsupportedError);
      expect(noFocusPopup.isOpen, isFalse);
      expect(noFocusHost.isEmpty, isTrue);

      final noLayerPopup = PopupBehavior(
        id: 'no-layer',
        focusOrder: const <String>['a'],
        initialFocus: 'a',
      );
      final noLayerContext = FakeBehaviorContext(initialFocus: 'app');
      expect(() => noLayerPopup.open(noLayerContext), throwsUnsupportedError);
      expect(noLayerPopup.isOpen, isFalse);
      expect(noLayerPopup.focusTrap.isActive, isFalse);
      expect(noLayerContext.focusedId, 'app');
    });

    test('Escape and outside press dismiss through the composed behavior', () {
      final host = LayerHost();
      final context = FakeBehaviorContext(layerHost: host, initialFocus: 'app');
      final reasons = <DismissReason>[];
      final openChanges = <bool>[];
      final popup = PopupBehavior(
        id: 'popup',
        focusOrder: const <String>['a'],
        initialFocus: 'a',
        onDismiss: reasons.add,
        onOpenChanged: openChanges.add,
      );
      popup.place(
        anchor: const PopupRect(x: 5, y: 5, width: 4, height: 1),
        width: 6,
        height: 2,
        bounds: const PopupRect(x: 0, y: 0, width: 30, height: 15),
      );
      popup.open(context);

      expect(popup.onPointer(_press(6, 6), context), isA<Bubble>());
      expect(popup.isOpen, isTrue);
      expect(popup.onPointer(_press(0, 0), context), isA<Handled>());
      expect(popup.isOpen, isFalse);
      expect(host.isEmpty, isTrue);
      expect(context.focusedId, 'app');
      expect(reasons, <DismissReason>[DismissReason.outsidePress]);

      expect(popup.open(context), isTrue);
      expect(popup.onKey(_escape, context), isA<Handled>());
      expect(popup.isOpen, isFalse);
      expect(host.isEmpty, isTrue);
      expect(context.focusedId, 'app');
      expect(reasons, <DismissReason>[
        DismissReason.outsidePress,
        DismissReason.escape,
      ]);
      expect(openChanges, <bool>[true, false, true, false]);
    });

    test('onRefuse blocks user dismissal but not programmatic close', () {
      final host = LayerHost();
      final context = FakeBehaviorContext(layerHost: host, initialFocus: 'app');
      final reasons = <DismissReason>[];
      final popup = PopupBehavior(
        id: 'popup',
        focusOrder: const <String>['a'],
        initialFocus: 'a',
        onRefuse: (reason) => reason == DismissReason.escape,
        onDismiss: reasons.add,
      );
      popup.place(
        anchor: const PopupRect(x: 5, y: 5, width: 4, height: 1),
        width: 6,
        height: 2,
        bounds: const PopupRect(x: 0, y: 0, width: 30, height: 15),
      );
      popup.open(context);

      expect(popup.onKey(_escape, context), isA<Handled>());
      expect(popup.isOpen, isTrue);
      expect(host.length, 1);
      expect(context.focusedId, 'a');
      expect(reasons, isEmpty);

      expect(popup.requestDismiss(DismissReason.outsidePress, context), isTrue);
      expect(popup.isOpen, isFalse);
      expect(context.focusedId, 'app');
      expect(reasons, <DismissReason>[DismissReason.outsidePress]);

      popup.open(context);
      expect(popup.close(context), isTrue);
      expect(reasons, <DismissReason>[
        DismissReason.outsidePress,
        DismissReason.programmatic,
      ]);
    });

    test('toggle flips state and respects options on the layer', () {
      final host = LayerHost();
      final context = FakeBehaviorContext(layerHost: host, initialFocus: 'app');
      final openChanges = <bool>[];
      final popup = PopupBehavior(
        id: 'popup',
        focusOrder: const <String>['a'],
        dismissible: false,
        keysFirst: false,
        dismissOnEscape: false,
        onOpenChanged: openChanges.add,
      );
      popup.place(
        anchor: const PopupRect(x: 2, y: 2, width: 3, height: 1),
        width: 5,
        height: 2,
        bounds: const PopupRect(x: 0, y: 0, width: 20, height: 10),
      );

      expect(popup.toggle(context), isTrue);
      expect(popup.isOpen, isTrue);
      final layer = host.topLayer!;
      expect(layer.keysFirst, isFalse);
      expect(layer.dismissible, isFalse);
      expect(popup.onKey(_escape, context), isA<Bubble>());
      expect(popup.isOpen, isTrue);

      expect(popup.toggle(context), isFalse);
      expect(popup.isOpen, isFalse);
      expect(host.isEmpty, isTrue);
      expect(openChanges, <bool>[true, false]);
    });

    test('nested popups route inner-first for keys and outside presses', () {
      final host = LayerHost();
      final context = FakeBehaviorContext(layerHost: host, initialFocus: 'app');
      final outerReasons = <DismissReason>[];
      final innerReasons = <DismissReason>[];
      final outer = PopupBehavior(
        id: 'outer',
        focusOrder: const <String>['outer-field'],
        onDismiss: outerReasons.add,
      );
      final inner = PopupBehavior(
        id: 'inner',
        focusOrder: const <String>['inner-field'],
        onDismiss: innerReasons.add,
      );
      outer.place(
        anchor: const PopupRect(x: 10, y: 10, width: 4, height: 1),
        width: 6,
        height: 2,
        bounds: const PopupRect(x: 0, y: 0, width: 50, height: 20),
      );
      inner.place(
        anchor: const PopupRect(x: 15, y: 5, width: 4, height: 1),
        width: 6,
        height: 2,
        bounds: const PopupRect(x: 0, y: 0, width: 50, height: 20),
      );

      outer.open(context);
      expect(context.focusedId, 'outer-field');
      inner.open(context);
      expect(context.focusedId, 'inner-field');
      expect(host.layers.map((layer) => layer.id), <Object>['outer', 'inner']);
      expect(host.outsidePressTarget(0, 0)?.id, 'inner');

      DispatchResult deliver(LayerEntry layer, KeyMsg msg) =>
          layer.id == 'inner'
          ? inner.onKey(msg, context)
          : outer.onKey(msg, context);

      expect(
        host.routeKey(_escape, deliver: deliver, app: (_) => const Bubble()),
        isA<Handled>(),
      );
      expect(inner.isOpen, isFalse);
      expect(outer.isOpen, isTrue);
      expect(host.topLayer?.id, 'outer');
      expect(context.focusedId, 'outer-field');
      expect(innerReasons, <DismissReason>[DismissReason.escape]);
      expect(outerReasons, isEmpty);
      expect(host.outsidePressTarget(0, 0)?.id, 'outer');

      expect(
        host.routeKey(_escape, deliver: deliver, app: (_) => const Bubble()),
        isA<Handled>(),
      );
      expect(outer.isOpen, isFalse);
      expect(host.isEmpty, isTrue);
      expect(context.focusedId, 'app');
      expect(outerReasons, <DismissReason>[DismissReason.escape]);
    });

    test('dispose is idempotent and makes dispatch inert', () {
      final host = LayerHost();
      final context = FakeBehaviorContext(layerHost: host, initialFocus: 'app');
      final popup = PopupBehavior(
        id: 'popup',
        focusOrder: const <String>['a'],
        initialFocus: 'a',
      );
      popup.place(
        anchor: const PopupRect(x: 2, y: 2, width: 3, height: 1),
        width: 5,
        height: 2,
        bounds: const PopupRect(x: 0, y: 0, width: 20, height: 10),
      );
      popup.open(context);
      expect(host.length, 1);

      popup.dispose();
      popup.dispose();
      expect(popup.isDisposed, isTrue);
      expect(popup.isOpen, isFalse);
      expect(popup.focusTrap.isDisposed, isTrue);
      expect(popup.onKey(_escape, context), isA<Bubble>());
      expect(popup.onPointer(_press(0, 0), context), isA<Bubble>());
      expect(popup.open(context), isFalse);
      expect(popup.close(context), isFalse);
      expect(popup.requestDismiss(DismissReason.escape, context), isFalse);
      expect(popup.toggle(context), isFalse);
      expect(context.pushedLayers, hasLength(1));
    });
  });
}
