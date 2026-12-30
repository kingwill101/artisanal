import 'package:artisanal/behaviors.dart';
import 'package:artisanal/runtime.dart'
    show KeyMsg, MouseAction, MouseButton, MouseMsg;
import 'package:artisanal/terminal.dart' show Key, KeyType;
import 'package:test/test.dart';

import 'fake_behavior_context.dart';

const KeyMsg _escape = KeyMsg(Key(KeyType.escape));

MouseMsg _press(int x, int y, {MouseAction action = MouseAction.press}) {
  return MouseMsg(action: action, button: MouseButton.left, x: x, y: y);
}

void main() {
  group('DismissBehavior', () {
    test('registers its layer only while open', () {
      final host = LayerHost();
      final context = FakeBehaviorContext(layerHost: host);
      final reasons = <DismissReason>[];
      final behavior = DismissBehavior(
        id: 'popup',
        scope: 'app',
        focusOwner: 'field',
        bounds: const PopupRect(x: 10, y: 10, width: 20, height: 5),
        keysFirst: false,
        onDismiss: reasons.add,
      );

      expect(behavior.isOpen, isFalse);
      expect(behavior.onKey(_escape, context), isA<Bubble>());
      expect(host.isEmpty, isTrue);

      expect(behavior.open(context), isTrue);
      expect(behavior.isOpen, isTrue);
      expect(host.length, 1);
      final entry = host.topLayer!;
      expect(entry.id, 'popup');
      expect(entry.scope, 'app');
      expect(entry.focusOwner, 'field');
      expect(entry.dismissible, isTrue);
      expect(entry.keysFirst, isFalse);
      expect(entry.bounds, const PopupRect(x: 10, y: 10, width: 20, height: 5));
      expect(context.pushedLayers, hasLength(1));
      expect(behavior.open(context), isFalse);
      expect(host.length, 1);

      expect(behavior.close(context), isTrue);
      expect(behavior.isOpen, isFalse);
      expect(host.isEmpty, isTrue);
      expect(context.poppedLayers, hasLength(1));
      expect(reasons, <DismissReason>[DismissReason.programmatic]);
      expect(behavior.lastDismissReason, DismissReason.programmatic);
      expect(behavior.close(context), isFalse);
      expect(context.poppedLayers, hasLength(1));
    });

    test('dismisses on Escape and reports the reason', () {
      final host = LayerHost();
      final context = FakeBehaviorContext(layerHost: host);
      final reasons = <DismissReason>[];
      final behavior = DismissBehavior(
        id: 'popup',
        bounds: const PopupRect(x: 2, y: 2, width: 5, height: 5),
        onDismiss: reasons.add,
      );
      behavior.open(context);

      expect(behavior.onKey(_escape, context), isA<Handled>());
      expect(behavior.isOpen, isFalse);
      expect(host.isEmpty, isTrue);
      expect(reasons, <DismissReason>[DismissReason.escape]);
      expect(behavior.onKey(_escape, context), isA<Bubble>());
    });

    test('dismissOnEscape false bubbles and keeps the layer open', () {
      final host = LayerHost();
      final context = FakeBehaviorContext(layerHost: host);
      final behavior = DismissBehavior(
        id: 'popup',
        dismissOnEscape: false,
        bounds: const PopupRect(x: 0, y: 0, width: 5, height: 5),
      );
      behavior.open(context);

      expect(behavior.onKey(_escape, context), isA<Bubble>());
      expect(behavior.isOpen, isTrue);
      expect(host.length, 1);
    });

    test('onRefuse vetoes user dismissal but Handled still consumes input', () {
      final host = LayerHost();
      final context = FakeBehaviorContext(layerHost: host);
      final reasons = <DismissReason>[];
      final behavior = DismissBehavior(
        id: 'popup',
        bounds: const PopupRect(x: 10, y: 10, width: 5, height: 5),
        onRefuse: (reason) => reason == DismissReason.escape,
        onDismiss: reasons.add,
      );
      behavior.open(context);

      expect(behavior.onKey(_escape, context), isA<Handled>());
      expect(behavior.isOpen, isTrue);
      expect(host.length, 1);
      expect(reasons, isEmpty);

      // Programmatic close bypasses refusal.
      expect(behavior.close(context), isTrue);
      expect(behavior.isOpen, isFalse);
      expect(reasons, <DismissReason>[DismissReason.programmatic]);
    });

    test('outside press dismisses and inside/non-press bubbles', () {
      final host = LayerHost();
      final context = FakeBehaviorContext(layerHost: host);
      final reasons = <DismissReason>[];
      final behavior = DismissBehavior(
        id: 'popup',
        bounds: const PopupRect(x: 10, y: 10, width: 5, height: 5),
        onDismiss: reasons.add,
      );
      behavior.open(context);

      expect(behavior.onPointer(_press(11, 11), context), isA<Bubble>());
      expect(
        behavior.onPointer(_press(1, 1, action: MouseAction.motion), context),
        isA<Bubble>(),
      );
      expect(behavior.isOpen, isTrue);

      expect(behavior.onPointer(_press(1, 1), context), isA<Handled>());
      expect(behavior.isOpen, isFalse);
      expect(host.isEmpty, isTrue);
      expect(reasons, <DismissReason>[DismissReason.outsidePress]);
      expect(behavior.onPointer(_press(1, 1), context), isA<Bubble>());
    });

    test('outside press without bounds or disabled bubbles', () {
      final host = LayerHost();
      final context = FakeBehaviorContext(layerHost: host);
      final unset = DismissBehavior(id: 'unset');
      unset.open(context);
      expect(unset.onPointer(_press(1, 1), context), isA<Bubble>());
      expect(unset.isOpen, isTrue);
      unset.close(context);

      final disabled = DismissBehavior(
        id: 'disabled',
        bounds: const PopupRect(x: 0, y: 0, width: 2, height: 2),
        dismissOnOutsidePress: false,
      );
      disabled.open(context);
      expect(disabled.onPointer(_press(9, 9), context), isA<Bubble>());
      expect(disabled.isOpen, isTrue);
    });

    test('open throws UnsupportedError without a host layer stack', () {
      final context = FakeBehaviorContext();
      final behavior = DismissBehavior(id: 'popup');

      expect(() => behavior.open(context), throwsUnsupportedError);
      expect(behavior.isOpen, isFalse);
      expect(context.pushedLayers, isEmpty);
    });

    test('dispose clears local state and makes the behavior inert', () {
      final host = LayerHost();
      final context = FakeBehaviorContext(layerHost: host);
      final reasons = <DismissReason>[];
      final behavior = DismissBehavior(id: 'popup', onDismiss: reasons.add);
      behavior.open(context);
      expect(host.length, 1);

      behavior.dispose();
      behavior.dispose();
      expect(behavior.isDisposed, isTrue);
      expect(behavior.isOpen, isFalse);
      expect(behavior.activeLayer, isNull);
      expect(behavior.onKey(_escape, context), isA<Bubble>());
      expect(behavior.onPointer(_press(1, 1), context), isA<Bubble>());
      expect(behavior.open(context), isFalse);
      expect(behavior.close(context), isFalse);
      expect(behavior.requestDismiss(DismissReason.escape, context), isFalse);
      expect(context.pushedLayers, hasLength(1));
      expect(reasons, isEmpty);
    });
  });
}
