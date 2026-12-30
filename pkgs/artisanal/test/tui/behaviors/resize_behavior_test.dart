import 'package:artisanal/behaviors.dart';
import 'package:artisanal/runtime.dart'
    show KeyMsg, MouseAction, MouseButton, MouseMsg;
import 'package:artisanal/terminal.dart' show Key, KeyType;
import 'package:test/test.dart';

import 'fake_behavior_context.dart';

const KeyMsg _left = KeyMsg(Key(KeyType.left));
const KeyMsg _right = KeyMsg(Key(KeyType.right));
const KeyMsg _up = KeyMsg(Key(KeyType.up));
const KeyMsg _down = KeyMsg(Key(KeyType.down));
const KeyMsg _escape = KeyMsg(Key(KeyType.escape));

MouseMsg _press(int x, int y) =>
    MouseMsg(action: MouseAction.press, button: MouseButton.left, x: x, y: y);
MouseMsg _motion(int x, int y) =>
    MouseMsg(action: MouseAction.motion, button: MouseButton.left, x: x, y: y);
MouseMsg _release(int x, int y) =>
    MouseMsg(action: MouseAction.release, button: MouseButton.left, x: x, y: y);

void main() {
  group('ResizeBehavior key handling', () {
    test('arrow keys step along axis and clamp to bounds', () {
      final context = FakeBehaviorContext();
      final resizes = <int>[];
      final updates = <int>[];
      final resize = ResizeBehavior(
        size: 10,
        min: 0,
        max: 12,
        step: 2,
        onResize: resizes.add,
        onUpdate: updates.add,
      );

      expect(resize.onKey(_right, context), isA<Handled>());
      expect(resize.size, 12);
      expect(resize.onKey(_right, context), isA<Handled>());
      expect(resize.size, 12);
      expect(resizes, <int>[12]);
      expect(updates, <int>[12, 12]);

      expect(resize.onKey(_left, context), isA<Handled>());
      expect(resize.size, 10);
      expect(resize.onKey(_left, context), isA<Handled>());
      expect(resize.onKey(_left, context), isA<Handled>());
      expect(resize.size, 6);

      // Vertical arrows are wrong-axis for a horizontal resize.
      expect(resize.onKey(_up, context), isA<Bubble>());
      expect(resize.onKey(_down, context), isA<Bubble>());
      expect(resize.size, 6);

      // Modified and unfocused keys bubble.
      expect(
        resize.onKey(const KeyMsg(Key(KeyType.right, ctrl: true)), context),
        isA<Bubble>(),
      );
      context.isFocused = false;
      expect(resize.onKey(_right, context), isA<Bubble>());
      expect(resize.size, 6);
    });

    test('vertical axis uses up/down, step, and reverse direction', () {
      final context = FakeBehaviorContext();
      final vertical = ResizeBehavior(
        size: 5,
        min: 3,
        max: 7,
        axis: FrameAxis.vertical,
      );
      expect(vertical.onKey(_down, context), isA<Handled>());
      expect(vertical.size, 6);
      expect(vertical.onKey(_up, context), isA<Handled>());
      expect(vertical.size, 5);
      expect(vertical.onKey(_left, context), isA<Bubble>());
      expect(vertical.onKey(_right, context), isA<Bubble>());

      final reversed = ResizeBehavior(
        size: 5,
        min: 0,
        max: 10,
        step: 3,
        reverse: true,
      );
      expect(reversed.onKey(_right, context), isA<Handled>());
      expect(reversed.size, 2);
      expect(reversed.onKey(_left, context), isA<Handled>());
      expect(reversed.size, 5);
    });

    test('setSize syncs and clamps without firing callbacks', () {
      final resizes = <int>[];
      final resize = ResizeBehavior(
        size: 10,
        min: 4,
        max: 12,
        onResize: resizes.add,
      );
      resize.setSize(99);
      expect(resize.size, 12);
      resize.setSize(0);
      expect(resize.size, 4);
      resize.setSize(7);
      expect(resize.size, 7);
      expect(resizes, isEmpty);
    });
  });

  group('ResizeBehavior drag handling', () {
    test('drag accumulates axis deltas and ignores cross-axis motion', () {
      final context = FakeBehaviorContext();
      final resizes = <int>[];
      final updates = <int>[];
      final resize = ResizeBehavior(
        size: 10,
        min: 0,
        max: 20,
        onResize: resizes.add,
        onUpdate: updates.add,
      );

      expect(resize.onPointer(_press(5, 5), context), isA<Handled>());
      expect(resize.isActive, isTrue);
      expect(resize.isDragging, isFalse);
      expect(resize.isCaptured, isTrue);

      expect(resize.onPointer(_motion(6, 5), context), isA<Handled>());
      expect(resize.isDragging, isTrue);
      expect(resize.size, 11);
      expect(resize.onPointer(_motion(6, 9), context), isA<Handled>());
      expect(resize.size, 11);
      expect(resize.onPointer(_motion(9, 9), context), isA<Handled>());
      expect(resize.size, 14);
      expect(resize.onPointer(_release(9, 9), context), isA<Handled>());
      expect(resize.size, 14);
      expect(resize.isActive, isFalse);
      expect(context.releaseCount, 1);
      expect(resizes, <int>[11, 14]);
      expect(updates, <int>[11, 11, 14, 14]);
    });

    test('vertical drag uses dy and clamps to bounds while updating', () {
      final context = FakeBehaviorContext();
      final resizes = <int>[];
      final updates = <int>[];
      final resize = ResizeBehavior(
        size: 8,
        min: 4,
        max: 10,
        axis: FrameAxis.vertical,
        onResize: resizes.add,
        onUpdate: updates.add,
      );

      resize.onPointer(_press(2, 2), context);
      resize.onPointer(_motion(2, 5), context);
      expect(resize.size, 10);
      resize.onPointer(_motion(2, 9), context);
      expect(resize.size, 10);
      expect(resizes, <int>[10]);
      resize.onPointer(_motion(2, -2), context);
      expect(resize.size, 4);
      resize.onPointer(_release(2, -2), context);
      expect(resize.size, 4);
      expect(resizes, <int>[10, 4]);
      expect(updates.last, 4);
    });

    test('Escape cancel restores the pre-drag size and releases capture', () {
      final context = FakeBehaviorContext();
      final resizes = <int>[];
      final reasons = <PointerCaptureCancelReason>[];
      final resize = ResizeBehavior(
        size: 10,
        min: 0,
        max: 20,
        onResize: resizes.add,
        onCancel: reasons.add,
      );

      resize.onPointer(_press(0, 0), context);
      resize.onPointer(_motion(1, 0), context);
      resize.onPointer(_motion(5, 0), context);
      expect(resize.size, 15);
      expect(resize.isCaptured, isTrue);

      expect(resize.onKey(_escape, context), isA<Handled>());
      expect(resize.size, 10);
      expect(resize.isActive, isFalse);
      expect(resize.isCaptured, isFalse);
      expect(context.releaseCount, 1);
      expect(resizes, <int>[11, 15, 10]);
      expect(reasons, <PointerCaptureCancelReason>[
        PointerCaptureCancelReason.escape,
      ]);
    });

    test('blur restore and reverse drag direction', () {
      final context = FakeBehaviorContext();
      final resizes = <int>[];
      final reasons = <PointerCaptureCancelReason>[];
      final resize = ResizeBehavior(
        size: 10,
        min: 0,
        max: 20,
        reverse: true,
        onResize: resizes.add,
        onCancel: reasons.add,
      );

      resize.onPointer(_press(5, 5), context);
      resize.onPointer(_motion(8, 5), context);
      expect(resize.size, 7);
      expect(resize.handleBlur(context), isTrue);
      expect(resize.size, 10);
      expect(resizes, <int>[7, 10]);
      expect(reasons, <PointerCaptureCancelReason>[
        PointerCaptureCancelReason.blur,
      ]);
      expect(resize.handleBlur(context), isFalse);
    });

    test('dispose keeps the current size, releases capture, and is inert', () {
      final context = FakeBehaviorContext();
      final resizes = <int>[];
      final reasons = <PointerCaptureCancelReason>[];
      final resize = ResizeBehavior(
        size: 10,
        min: 0,
        max: 20,
        onResize: resizes.add,
        onCancel: reasons.add,
      );

      resize.onPointer(_press(0, 0), context);
      resize.onPointer(_motion(2, 0), context);
      expect(resize.size, 12);
      resize.dispose();
      resize.dispose();
      expect(resize.isDisposed, isTrue);
      expect(resize.size, 12);
      expect(context.releaseCount, 1);
      expect(reasons, <PointerCaptureCancelReason>[
        PointerCaptureCancelReason.dispose,
      ]);
      expect(resize.onKey(_right, context), isA<Bubble>());
      expect(resize.onPointer(_press(1, 1), context), isA<Bubble>());
      expect(resize.size, 12);
    });

    test('unsupported capture host still resizes by drag', () {
      final context = FakeBehaviorContext(captureSupported: false);
      final resizes = <int>[];
      final resize = ResizeBehavior(
        size: 10,
        min: 0,
        max: 20,
        onResize: resizes.add,
      );

      expect(resize.onPointer(_press(1, 1), context), isA<Handled>());
      expect(resize.isCaptureSupported, isFalse);
      expect(resize.isCaptured, isFalse);
      expect(resize.onPointer(_motion(4, 1), context), isA<Handled>());
      expect(resize.size, 13);
      expect(resize.onPointer(_release(4, 1), context), isA<Handled>());
      expect(resize.size, 13);
      expect(resizes, <int>[13]);
      expect(context.releaseCount, 0);
      resize.dispose();
      expect(context.releaseCount, 0);
    });
  });
}
