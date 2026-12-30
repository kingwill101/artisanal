import 'package:artisanal/behaviors.dart';
import 'package:artisanal/runtime.dart'
    show KeyMsg, MouseAction, MouseButton, MouseMsg;
import 'package:artisanal/terminal.dart' show Key, KeyType;
import 'package:test/test.dart';

import 'fake_behavior_context.dart';

const KeyMsg _escape = KeyMsg(Key(KeyType.escape));
const KeyMsg _enter = KeyMsg(Key(KeyType.enter));

MouseMsg _press(int x, int y, {MouseButton button = MouseButton.left}) =>
    MouseMsg(action: MouseAction.press, button: button, x: x, y: y);

MouseMsg _motion(int x, int y, {MouseButton button = MouseButton.left}) =>
    MouseMsg(action: MouseAction.motion, button: button, x: x, y: y);

MouseMsg _release(int x, int y, {MouseButton button = MouseButton.left}) =>
    MouseMsg(action: MouseAction.release, button: button, x: x, y: y);

void main() {
  group('DragBehavior', () {
    test('threshold waits for Manhattan distance before starting', () {
      final context = FakeBehaviorContext();
      final starts = <DragSample>[];
      final moves = <DragSample>[];
      final ends = <DragSample>[];
      final drag = DragBehavior(
        threshold: 2,
        onStart: starts.add,
        onMove: moves.add,
        onEnd: ends.add,
      );

      expect(drag.onPointer(_press(10, 5), context), isA<Handled>());
      expect(drag.isActive, isTrue);
      expect(drag.isDragging, isFalse);
      expect(drag.isCaptured, isTrue);
      expect(context.captureCount, 1);
      expect(starts, isEmpty);

      // Distance 1 is below the threshold of 2.
      expect(drag.onPointer(_motion(11, 5), context), isA<Handled>());
      expect(drag.isDragging, isFalse);
      expect(starts, isEmpty);

      // Distance 4 crosses the threshold; start carries the delta since press.
      expect(drag.onPointer(_motion(12, 7), context), isA<Handled>());
      expect(drag.isDragging, isTrue);
      expect(starts, <DragSample>[
        const DragSample(x: 12, y: 7, deltaX: 2, deltaY: 2),
      ]);

      expect(drag.onPointer(_motion(15, 7), context), isA<Handled>());
      expect(moves, <DragSample>[
        const DragSample(x: 15, y: 7, deltaX: 3, deltaY: 0),
      ]);

      expect(drag.onPointer(_release(15, 8), context), isA<Handled>());
      expect(ends, <DragSample>[
        const DragSample(x: 15, y: 8, deltaX: 0, deltaY: 1),
      ]);
      expect(drag.isActive, isFalse);
      expect(drag.isDragging, isFalse);
      expect(drag.isCaptured, isFalse);
      expect(context.captureCount, 1);
      expect(context.releaseCount, 1);
      expect(context.pointerCaptured, isFalse);

      // Emitted samples are immutable; earlier callbacks kept their values.
      expect(starts.single.x, 12);
      expect(starts.single.deltaX, 2);
      expect(moves.single.deltaY, 0);
    });

    test('threshold 0 starts on press with a zero delta sample', () {
      final context = FakeBehaviorContext();
      final starts = <DragSample>[];
      final moves = <DragSample>[];
      final ends = <DragSample>[];
      final drag = DragBehavior(
        threshold: 0,
        onStart: starts.add,
        onMove: moves.add,
        onEnd: ends.add,
      );

      expect(drag.onPointer(_press(4, 4), context), isA<Handled>());
      expect(drag.isDragging, isTrue);
      expect(starts, <DragSample>[
        const DragSample(x: 4, y: 4, deltaX: 0, deltaY: 0),
      ]);

      expect(drag.onPointer(_motion(6, 4), context), isA<Handled>());
      expect(moves, <DragSample>[
        const DragSample(x: 6, y: 4, deltaX: 2, deltaY: 0),
      ]);
      expect(drag.onPointer(_release(6, 4), context), isA<Handled>());
      expect(ends.single, const DragSample(x: 6, y: 4, deltaX: 0, deltaY: 0));
    });

    test('button filter rejects other buttons and motion tolerates none', () {
      final context = FakeBehaviorContext();
      final starts = <DragSample>[];
      final ends = <DragSample>[];
      final drag = DragBehavior(
        buttons: const <MouseButton>{MouseButton.right},
        threshold: 0,
        onStart: starts.add,
        onEnd: ends.add,
      );

      expect(drag.onPointer(_press(1, 1), context), isA<Bubble>());
      expect(drag.isActive, isFalse);
      expect(context.captureCount, 0);

      expect(
        drag.onPointer(_press(1, 1, button: MouseButton.right), context),
        isA<Handled>(),
      );
      expect(drag.isDragging, isTrue);
      // Motion events may report no button while a button is held.
      expect(
        drag.onPointer(_motion(3, 2, button: MouseButton.none), context),
        isA<Handled>(),
      );
      expect(
        drag.lastSample,
        const DragSample(
          x: 3,
          y: 2,
          deltaX: 2,
          deltaY: 1,
          button: MouseButton.right,
        ),
      );
      // Release of a different button leaves the drag active.
      expect(
        drag.onPointer(_release(3, 2, button: MouseButton.left), context),
        isA<Bubble>(),
      );
      expect(drag.isActive, isTrue);
      // X10 release reports MouseButton.none and still completes the drag.
      expect(
        drag.onPointer(_release(3, 2, button: MouseButton.none), context),
        isA<Handled>(),
      );
      expect(drag.isActive, isFalse);
      expect(starts, hasLength(1));
      expect(ends, hasLength(1));
      expect(context.releaseCount, 1);
    });

    test('release before the threshold ends silently', () {
      final context = FakeBehaviorContext();
      final starts = <DragSample>[];
      final ends = <DragSample>[];
      final drag = DragBehavior(
        threshold: 3,
        onStart: starts.add,
        onEnd: ends.add,
      );

      drag.onPointer(_press(1, 1), context);
      drag.onPointer(_motion(2, 1), context);
      expect(drag.onPointer(_release(2, 1), context), isA<Handled>());
      expect(drag.isActive, isFalse);
      expect(starts, isEmpty);
      expect(ends, isEmpty);
      expect(context.releaseCount, 1);
    });

    test('Escape, blur, and dispose cancel and release capture', () {
      final context = FakeBehaviorContext();
      final reasons = <PointerCaptureCancelReason>[];
      final drag = DragBehavior(threshold: 0, onCancel: reasons.add);
      drag.onPointer(_press(1, 1), context);
      expect(drag.onKey(_escape, context), isA<Handled>());
      expect(drag.isActive, isFalse);
      expect(drag.isCaptured, isFalse);
      expect(context.releaseCount, 1);
      expect(reasons, <PointerCaptureCancelReason>[
        PointerCaptureCancelReason.escape,
      ]);
      expect(drag.onPointer(_motion(2, 2), context), isA<Bubble>());

      final noEscapeContext = FakeBehaviorContext();
      final noEscapeReasons = <PointerCaptureCancelReason>[];
      final noEscape = DragBehavior(
        threshold: 0,
        cancelOnEscape: false,
        onCancel: noEscapeReasons.add,
      );
      noEscape.onPointer(_press(1, 1), noEscapeContext);
      expect(noEscape.onKey(_escape, noEscapeContext), isA<Bubble>());
      expect(noEscape.isActive, isTrue);
      noEscape.onPointer(_release(1, 1), noEscapeContext);

      expect(drag.handleBlur(context), isFalse);
      final blurContext = FakeBehaviorContext();
      final blurReasons = <PointerCaptureCancelReason>[];
      final blurDrag = DragBehavior(threshold: 0, onCancel: blurReasons.add);
      blurDrag.onPointer(_press(1, 1), blurContext);
      expect(blurDrag.handleBlur(blurContext), isTrue);
      expect(blurReasons, <PointerCaptureCancelReason>[
        PointerCaptureCancelReason.blur,
      ]);
      expect(blurDrag.isActive, isFalse);
      expect(blurContext.releaseCount, 1);
      expect(blurDrag.handleBlur(blurContext), isFalse);

      // Unfocused key dispatch treats the owner as blurred and bubbles.
      final unfocusedContext = FakeBehaviorContext();
      final unfocused = DragBehavior(threshold: 0, onCancel: blurReasons.add);
      unfocused.onPointer(_press(1, 1), unfocusedContext);
      unfocusedContext.isFocused = false;
      expect(unfocused.onKey(_enter, unfocusedContext), isA<Bubble>());
      expect(unfocused.isActive, isFalse);
      expect(blurReasons.last, PointerCaptureCancelReason.blur);

      final disposeContext = FakeBehaviorContext();
      final disposeReasons = <PointerCaptureCancelReason>[];
      final disposed = DragBehavior(threshold: 0, onCancel: disposeReasons.add);
      disposed.onPointer(_press(1, 1), disposeContext);
      disposed.dispose();
      expect(disposed.isDisposed, isTrue);
      expect(disposed.isActive, isFalse);
      expect(disposeContext.releaseCount, 1);
      expect(disposeReasons, <PointerCaptureCancelReason>[
        PointerCaptureCancelReason.dispose,
      ]);
      disposed.dispose();
      expect(disposeContext.releaseCount, 1);
      expect(disposed.onPointer(_press(1, 1), disposeContext), isA<Bubble>());
      expect(disposed.onKey(_escape, disposeContext), isA<Bubble>());
    });

    test('a new press replaces the active drag session', () {
      final context = FakeBehaviorContext();
      final reasons = <PointerCaptureCancelReason>[];
      final starts = <DragSample>[];
      final drag = DragBehavior(
        threshold: 0,
        onStart: starts.add,
        onCancel: reasons.add,
      );

      drag.onPointer(_press(1, 1), context);
      expect(drag.onPointer(_press(10, 10), context), isA<Handled>());
      expect(reasons, <PointerCaptureCancelReason>[
        PointerCaptureCancelReason.replace,
      ]);
      expect(starts, <DragSample>[
        const DragSample(x: 1, y: 1, deltaX: 0, deltaY: 0),
        const DragSample(x: 10, y: 10, deltaX: 0, deltaY: 0),
      ]);
      expect(context.captureCount, 2);
      expect(context.releaseCount, 1);
      expect(drag.isDragging, isTrue);
    });

    test('unsupported capture host degrades to hit-tested drag', () {
      final context = FakeBehaviorContext(captureSupported: false);
      final starts = <DragSample>[];
      final moves = <DragSample>[];
      final ends = <DragSample>[];
      final drag = DragBehavior(
        threshold: 1,
        onStart: starts.add,
        onMove: moves.add,
        onEnd: ends.add,
      );

      expect(drag.onPointer(_press(2, 2), context), isA<Handled>());
      expect(drag.isCaptureSupported, isFalse);
      expect(drag.isCaptured, isFalse);
      expect(context.captureCount, 0);

      expect(drag.onPointer(_motion(3, 2), context), isA<Handled>());
      expect(drag.isDragging, isTrue);
      expect(drag.onPointer(_motion(4, 2), context), isA<Handled>());
      expect(drag.onPointer(_release(4, 2), context), isA<Handled>());
      expect(starts.single, const DragSample(x: 3, y: 2, deltaX: 1, deltaY: 0));
      expect(moves.single, const DragSample(x: 4, y: 2, deltaX: 1, deltaY: 0));
      expect(ends.single, const DragSample(x: 4, y: 2, deltaX: 0, deltaY: 0));
      expect(context.releaseCount, 0);
      expect(drag.onPointer(_motion(5, 5), context), isA<Bubble>());
      drag.dispose();
      expect(context.releaseCount, 0);
    });
  });
}
