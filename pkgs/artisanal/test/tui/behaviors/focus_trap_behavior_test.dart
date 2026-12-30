import 'package:artisanal/behaviors.dart';
import 'package:artisanal/runtime.dart' show KeyMsg;
import 'package:artisanal/terminal.dart' show Key, KeyType;
import 'package:test/test.dart';

import 'fake_behavior_context.dart';

const KeyMsg _tab = KeyMsg(Key(KeyType.tab));
const KeyMsg _shiftTab = KeyMsg(Key(KeyType.tab, shift: true));

void main() {
  group('FocusTrapBehavior', () {
    test('activates with explicit or first initial focus and saves prior', () {
      final context = FakeBehaviorContext(initialFocus: 'app');
      final explicit = FocusTrapBehavior(
        focusOrder: const <String>['a', 'b', 'c'],
        initialFocus: 'b',
      );
      expect(explicit.activate(context), isTrue);
      expect(explicit.isActive, isTrue);
      expect(explicit.previousFocus, 'app');
      expect(context.focusedId, 'b');

      final fallbackContext = FakeBehaviorContext(initialFocus: 'app');
      final fallback = FocusTrapBehavior(focusOrder: const <String>['a', 'b']);
      fallback.activate(fallbackContext);
      expect(fallbackContext.focusedId, 'a');
    });

    test('Tab and Shift-Tab cycle inside and wrap', () {
      final context = FakeBehaviorContext(initialFocus: 'app');
      final trap = FocusTrapBehavior(
        focusOrder: const <String>['a', 'b', 'c'],
        initialFocus: 'a',
      );
      trap.activate(context);
      expect(context.focusedId, 'a');

      expect(trap.onKey(_tab, context), isA<Handled>());
      expect(context.focusedId, 'b');
      expect(trap.onKey(_tab, context), isA<Handled>());
      expect(context.focusedId, 'c');
      expect(trap.onKey(_tab, context), isA<Handled>());
      expect(context.focusedId, 'a');

      expect(trap.onKey(_shiftTab, context), isA<Handled>());
      expect(context.focusedId, 'c');
      expect(trap.onKey(_shiftTab, context), isA<Handled>());
      expect(context.focusedId, 'b');
    });

    test('Tab recovers to first/last when focus starts outside the order', () {
      final context = FakeBehaviorContext(initialFocus: 'a');
      final trap = FocusTrapBehavior(
        focusOrder: const <String>['a', 'b', 'c'],
        initialFocus: 'a',
      );
      trap.activate(context);
      context.focusedId = 'outside';

      expect(trap.onKey(_tab, context), isA<Handled>());
      expect(context.focusedId, 'a');
      context.focusedId = 'outside';
      expect(trap.onKey(_shiftTab, context), isA<Handled>());
      expect(context.focusedId, 'c');
    });

    test('wrap false consumes Tab at the edges without moving', () {
      final context = FakeBehaviorContext(initialFocus: 'app');
      final trap = FocusTrapBehavior(
        focusOrder: const <String>['a', 'b'],
        initialFocus: 'a',
        wrap: false,
      );
      trap.activate(context);
      expect(trap.onKey(_shiftTab, context), isA<Handled>());
      expect(context.focusedId, 'a');
      trap.onKey(_tab, context);
      expect(context.focusedId, 'b');
      expect(trap.onKey(_tab, context), isA<Handled>());
      expect(context.focusedId, 'b');
    });

    test('empty order and modified Tab containment', () {
      final context = FakeBehaviorContext(initialFocus: 'app');
      final trap = FocusTrapBehavior();
      trap.activate(context);
      expect(trap.onKey(_tab, context), isA<Handled>());
      expect(context.focusRequests, isEmpty);

      final ctrlTab = FocusTrapBehavior(focusOrder: const <String>['a']);
      final ctrlContext = FakeBehaviorContext(initialFocus: 'app');
      ctrlTab.activate(ctrlContext);
      expect(
        ctrlTab.onKey(const KeyMsg(Key(KeyType.tab, ctrl: true)), ctrlContext),
        isA<Bubble>(),
      );
    });

    test('deactivate restores previous focus or uses direct focusOnClose', () {
      final context = FakeBehaviorContext(initialFocus: 'app');
      final trap = FocusTrapBehavior(
        focusOrder: const <String>['a', 'b'],
        initialFocus: 'b',
      );
      trap.activate(context);
      expect(trap.deactivate(context), isTrue);
      expect(context.focusedId, 'app');
      expect(trap.isActive, isFalse);
      expect(trap.previousFocus, isNull);
      expect(trap.deactivate(context), isFalse);
      expect(context.focusRequests, <String?>['b', 'app']);

      final directContext = FakeBehaviorContext(initialFocus: 'app');
      final direct = FocusTrapBehavior(
        focusOrder: const <String>['a', 'b'],
        initialFocus: 'a',
        focusOnClose: 'toolbar',
      );
      direct.activate(directContext);
      direct.deactivate(directContext);
      expect(directContext.focusedId, 'toolbar');
      expect(directContext.focusRequests, <String?>['a', 'toolbar']);
    });

    test('restoreFocusOnClose false leaves focus alone on close', () {
      final context = FakeBehaviorContext(initialFocus: 'app');
      final trap = FocusTrapBehavior(
        focusOrder: const <String>['a'],
        restoreFocusOnClose: false,
      );
      trap.activate(context);
      expect(trap.deactivate(context), isTrue);
      expect(context.focusedId, 'a');
      expect(context.focusRequests, <String?>['a']);
    });

    test('activation is transactional on focus service failures', () {
      final unsupported = FakeBehaviorContext(
        initialFocus: 'app',
        focusRegistry: false,
      );
      final trap = FocusTrapBehavior(focusOrder: const <String>['a']);
      expect(() => trap.activate(unsupported), throwsUnsupportedError);
      expect(trap.isActive, isFalse);
      expect(trap.previousFocus, isNull);

      final failing = FakeBehaviorContext(
        initialFocus: 'app',
        throwOnRequestFocus: true,
      );
      expect(() => trap.activate(failing), throwsStateError);
      expect(trap.isActive, isFalse);
      expect(trap.previousFocus, isNull);
      expect(failing.focusedId, 'app');
      expect(failing.focusRequests, contains('app'));
    });

    test('deactivation is transactional on focus service failure', () {
      final context = FakeBehaviorContext(initialFocus: 'app');
      final trap = FocusTrapBehavior(
        focusOrder: const <String>['a'],
        initialFocus: 'a',
      );
      trap.activate(context);
      context.throwOnRestoreFocus = true;

      expect(() => trap.deactivate(context), throwsStateError);
      expect(trap.isActive, isTrue);
      expect(trap.previousFocus, 'app');

      context.throwOnRestoreFocus = false;
      expect(trap.deactivate(context), isTrue);
      expect(trap.isActive, isFalse);
      expect(context.focusedId, 'app');
    });

    test('dispose clears state and makes the trap inert', () {
      final context = FakeBehaviorContext(initialFocus: 'app');
      final trap = FocusTrapBehavior(
        focusOrder: const <String>['a'],
        initialFocus: 'a',
      );
      trap.activate(context);
      trap.dispose();
      trap.dispose();
      expect(trap.isDisposed, isTrue);
      expect(trap.isActive, isFalse);
      expect(trap.previousFocus, isNull);
      expect(trap.onKey(_tab, context), isA<Bubble>());
      expect(trap.activate(context), isFalse);
      expect(trap.deactivate(context), isFalse);
      expect(context.focusedId, 'a');
    });
  });
}
