import 'package:artisanal/behaviors.dart';
import 'package:artisanal/runtime.dart'
    show KeyMsg, MouseAction, MouseButton, MouseMsg;
import 'package:artisanal/terminal.dart' show Key, KeyType;
import 'package:test/test.dart';

import 'fake_behavior_context.dart';

const KeyMsg _enter = KeyMsg(Key(KeyType.enter));
const KeyMsg _space = KeyMsg(Key(KeyType.space));
const KeyMsg _letter = KeyMsg(Key(KeyType.runes, runes: <int>[0x61]));

MouseMsg _press(
  int x,
  int y, {
  MouseButton button = MouseButton.left,
  MouseAction action = MouseAction.press,
}) => MouseMsg(action: action, button: button, x: x, y: y);

void main() {
  group('PressBehavior', () {
    test('Enter, Space, and left click activate when focused', () {
      final context = FakeBehaviorContext();
      var activations = 0;
      final press = PressBehavior(onPress: () => activations++);

      expect(press.onKey(_enter, context), isA<Handled>());
      expect(press.onKey(_space, context), isA<Handled>());
      expect(activations, 2);

      // Pointer activation does not require focus (the host already hit-tested).
      context.isFocused = false;
      expect(press.onPointer(_press(5, 5), context), isA<Handled>());
      expect(activations, 3);
    });

    test('non-activation keys, buttons, actions, and focus bubble', () {
      final context = FakeBehaviorContext();
      var activations = 0;
      final press = PressBehavior(onPress: () => activations++);

      expect(press.onKey(_letter, context), isA<Bubble>());
      expect(
        press.onKey(const KeyMsg(Key(KeyType.enter, isRelease: true)), context),
        isA<Bubble>(),
      );
      expect(
        press.onKey(const KeyMsg(Key(KeyType.enter, ctrl: true)), context),
        isA<Bubble>(),
      );
      context.isFocused = false;
      expect(press.onKey(_enter, context), isA<Bubble>());
      expect(press.onKey(_space, context), isA<Bubble>());
      expect(activations, 0);

      expect(
        press.onPointer(_press(5, 5, button: MouseButton.right), context),
        isA<Bubble>(),
      );
      expect(
        press.onPointer(_press(5, 5, action: MouseAction.release), context),
        isA<Bubble>(),
      );
      expect(
        press.onPointer(_press(5, 5, action: MouseAction.motion), context),
        isA<Bubble>(),
      );
      expect(activations, 0);
    });

    test('disabled controls bubble and reject programmatic press', () {
      final context = FakeBehaviorContext();
      var activations = 0;
      final press = PressBehavior(enabled: false, onPress: () => activations++);

      expect(press.onKey(_enter, context), isA<Bubble>());
      expect(press.onKey(_space, context), isA<Bubble>());
      expect(press.onPointer(_press(1, 1), context), isA<Bubble>());
      expect(press.press(), isFalse);
      expect(activations, 0);

      press.enabled = true;
      expect(press.press(), isTrue);
      expect(activations, 1);
      press.enabled = false;
      expect(press.onKey(_enter, context), isA<Bubble>());
      expect(activations, 1);
    });

    test('programmatic press requires an activation callback', () {
      final noCallback = PressBehavior();
      expect(noCallback.press(), isFalse);
      expect(noCallback.onKey(_enter, FakeBehaviorContext()), isA<Bubble>());

      var activations = 0;
      final press = PressBehavior(onPress: () => activations++);
      expect(press.press(), isTrue);
      expect(activations, 1);
    });

    test(
      'spaceSelectsOption routes Space to onSelect and keeps Enter/click',
      () {
        final context = FakeBehaviorContext();
        final calls = <String>[];
        final press = PressBehavior(
          spaceSelectsOption: true,
          onPress: () => calls.add('press'),
          onSelect: () => calls.add('select'),
        );

        expect(press.onKey(_space, context), isA<Handled>());
        expect(calls, <String>['select']);
        expect(press.onKey(_enter, context), isA<Handled>());
        expect(press.onPointer(_press(1, 1), context), isA<Handled>());
        expect(calls, <String>['select', 'press', 'press']);

        // Without onSelect, Space falls back to onPress.
        final fallbackCalls = <String>[];
        final fallback = PressBehavior(
          spaceSelectsOption: true,
          onPress: () => fallbackCalls.add('press'),
        );
        expect(fallback.onKey(_space, context), isA<Handled>());
        expect(fallbackCalls, <String>['press']);
      },
    );

    test('dispose makes dispatch inert and idempotent', () {
      final context = FakeBehaviorContext();
      var activations = 0;
      final press = PressBehavior(onPress: () => activations++);
      press.dispose();
      press.dispose();
      expect(press.isDisposed, isTrue);
      expect(press.onKey(_enter, context), isA<Bubble>());
      expect(press.onPointer(_press(1, 1), context), isA<Bubble>());
      expect(press.press(), isFalse);
      expect(activations, 0);
    });
  });
}
