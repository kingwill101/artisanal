import 'package:artisanal/behaviors.dart';
import 'package:artisanal/runtime.dart'
    show KeyMsg, MouseAction, MouseButton, MouseMsg;
import 'package:artisanal/terminal.dart' show Key, KeyType;
import 'package:test/test.dart';

import 'fake_behavior_context.dart';

const KeyMsg _escape = KeyMsg(Key(KeyType.escape));
const KeyMsg _enter = KeyMsg(Key(KeyType.enter));

void main() {
  group('PointerCaptureBehavior', () {
    test('capture installs lazily, is idempotent, and release clears', () {
      final behavior = PointerCaptureBehavior();
      final context = FakeBehaviorContext();

      expect(behavior.isCaptured, isFalse);
      expect(behavior.isSupported, isTrue);
      expect(context.captureCount, 0);

      expect(behavior.capture(context), isTrue);
      expect(behavior.isCaptured, isTrue);
      expect(context.captureCount, 1);
      expect(context.pointerCaptured, isTrue);

      // Repeated capture while already captured does not reinstall.
      expect(behavior.capture(context), isTrue);
      expect(context.captureCount, 1);

      expect(behavior.release(context), isTrue);
      expect(behavior.isCaptured, isFalse);
      expect(context.releaseCount, 1);
      expect(context.pointerCaptured, isFalse);
      expect(behavior.release(context), isFalse);
      expect(context.releaseCount, 1);
    });

    test('Escape cancels active capture and is configurable', () {
      final reasons = <PointerCaptureCancelReason>[];
      final context = FakeBehaviorContext();
      final behavior = PointerCaptureBehavior(onCancel: reasons.add);
      expect(behavior.capture(context), isTrue);

      expect(behavior.onKey(_escape, context), isA<Handled>());
      expect(behavior.isCaptured, isFalse);
      expect(context.releaseCount, 1);
      expect(reasons, <PointerCaptureCancelReason>[
        PointerCaptureCancelReason.escape,
      ]);
      expect(behavior.lastCancelReason, PointerCaptureCancelReason.escape);
      expect(behavior.onKey(_escape, context), isA<Bubble>());

      final noEscapeContext = FakeBehaviorContext();
      final noEscape = PointerCaptureBehavior(cancelOnEscape: false);
      expect(noEscape.capture(noEscapeContext), isTrue);
      expect(noEscape.onKey(_escape, noEscapeContext), isA<Bubble>());
      expect(noEscape.isCaptured, isTrue);
      expect(noEscapeContext.releaseCount, 0);
    });

    test('blur cancels via handleBlur and unfocused key dispatch', () {
      final reasons = <PointerCaptureCancelReason>[];
      final context = FakeBehaviorContext();
      final behavior = PointerCaptureBehavior(onCancel: reasons.add);
      behavior.capture(context);

      expect(behavior.handleBlur(context), isTrue);
      expect(behavior.isCaptured, isFalse);
      expect(context.releaseCount, 1);
      expect(reasons, <PointerCaptureCancelReason>[
        PointerCaptureCancelReason.blur,
      ]);
      expect(behavior.lastCancelReason, PointerCaptureCancelReason.blur);
      expect(behavior.handleBlur(context), isFalse);

      final disabledReasons = <PointerCaptureCancelReason>[];
      final disabledContext = FakeBehaviorContext();
      final disabled = PointerCaptureBehavior(
        cancelOnBlur: false,
        onCancel: disabledReasons.add,
      );
      disabled.capture(disabledContext);
      expect(disabled.handleBlur(disabledContext), isFalse);
      expect(disabled.isCaptured, isTrue);

      final unfocusedContext = FakeBehaviorContext();
      final unfocused = PointerCaptureBehavior(onCancel: reasons.add);
      unfocused.capture(unfocusedContext);
      unfocusedContext.isFocused = false;
      expect(unfocused.onKey(_enter, unfocusedContext), isA<Bubble>());
      expect(unfocused.isCaptured, isFalse);
      expect(unfocusedContext.releaseCount, 1);
      expect(reasons.last, PointerCaptureCancelReason.blur);
    });

    test('cancel is explicit, idempotent, and supports replace semantics', () {
      final reasons = <PointerCaptureCancelReason>[];
      final context = FakeBehaviorContext();
      final behavior = PointerCaptureBehavior(onCancel: reasons.add);
      behavior.capture(context);

      expect(
        behavior.cancel(PointerCaptureCancelReason.replace, context),
        isTrue,
      );
      expect(behavior.isCaptured, isFalse);
      expect(context.releaseCount, 1);
      expect(reasons, <PointerCaptureCancelReason>[
        PointerCaptureCancelReason.replace,
      ]);

      // Stale cancel/release calls cannot affect a newer capture.
      expect(
        behavior.cancel(PointerCaptureCancelReason.cancel, context),
        isFalse,
      );
      expect(behavior.release(context), isFalse);
      expect(context.releaseCount, 1);
      expect(reasons, hasLength(1));

      // A new capture after cancel installs again with the host.
      expect(behavior.capture(context), isTrue);
      expect(context.captureCount, 2);
      expect(context.pointerCaptured, isTrue);
      expect(
        behavior.cancel(PointerCaptureCancelReason.cancel, context),
        isTrue,
      );
      expect(reasons.last, PointerCaptureCancelReason.cancel);
    });

    test('dispose releases an active capture exactly once', () {
      final reasons = <PointerCaptureCancelReason>[];
      final context = FakeBehaviorContext();
      final behavior = PointerCaptureBehavior(onCancel: reasons.add);
      behavior.capture(context);

      behavior.dispose();
      expect(behavior.isDisposed, isTrue);
      expect(behavior.isCaptured, isFalse);
      expect(context.releaseCount, 1);
      expect(reasons, <PointerCaptureCancelReason>[
        PointerCaptureCancelReason.dispose,
      ]);

      behavior.dispose();
      expect(context.releaseCount, 1);
      expect(reasons, hasLength(1));
      expect(behavior.capture(context), isFalse);
      expect(context.captureCount, 1);
      expect(behavior.release(context), isFalse);
      expect(behavior.onKey(_escape, context), isA<Bubble>());
    });

    test('unsupported host capture degrades to a no-op without throwing', () {
      final reasons = <PointerCaptureCancelReason>[];
      final context = FakeBehaviorContext(captureSupported: false);
      final behavior = PointerCaptureBehavior(onCancel: reasons.add);

      expect(behavior.isSupported, isTrue);
      expect(behavior.capture(context), isFalse);
      expect(behavior.isSupported, isFalse);
      expect(behavior.isCaptured, isFalse);
      expect(context.captureCount, 0);
      expect(context.releaseCount, 0);

      // The limitation is remembered; later calls do not re-probe/throwing.
      expect(behavior.capture(context), isFalse);
      expect(behavior.release(context), isFalse);
      expect(
        behavior.cancel(PointerCaptureCancelReason.cancel, context),
        isFalse,
      );
      expect(behavior.onKey(_escape, context), isA<Bubble>());
      expect(behavior.handleBlur(context), isFalse);
      behavior.dispose();
      expect(context.releaseCount, 0);
      expect(reasons, isEmpty);
    });

    test('host routes captured pointer events outside bounds until cancel', () {
      final a = _RoutingPart(
        'a',
        const PopupRect(x: 0, y: 0, width: 5, height: 2),
      );
      final b = _RoutingPart(
        'b',
        const PopupRect(x: 20, y: 0, width: 5, height: 2),
      );
      final host = _RoutingHost(<_RoutingPart>[a, b]);
      final aContext = _PartContext(host, a);

      expect(a.capture.capture(aContext), isTrue);
      expect(host.captured, same(a));

      // A press nearby is delivered to A; then motion outside A's bounds (and
      // inside B's bounds) still routes to A while captured.
      expect(
        host.dispatchPointer(
          const MouseMsg(
            action: MouseAction.motion,
            button: MouseButton.left,
            x: 22,
            y: 1,
          ),
        ),
        isA<Handled>(),
      );
      expect(a.log, <String>['motion@22,1']);
      expect(b.log, isEmpty);

      // Escape cancels through the owner's capture behavior and restores
      // normal hit testing: the same motion now lands on B.
      expect(host.dispatchKey(_escape), isA<Handled>());
      expect(host.captured, isNull);
      expect(a.capture.isCaptured, isFalse);
      expect(a.capture.lastCancelReason, PointerCaptureCancelReason.escape);
      expect(b.capture.lastCancelReason, isNull);
      expect(
        host.dispatchPointer(
          const MouseMsg(
            action: MouseAction.motion,
            button: MouseButton.left,
            x: 22,
            y: 1,
          ),
        ),
        isA<Handled>(),
      );
      expect(a.log, hasLength(1));
      expect(b.log, <String>['motion@22,1']);

      // Blur also returns routing to hit testing, and dispose releases capture.
      expect(a.capture.capture(aContext), isTrue);
      expect(a.capture.handleBlur(aContext), isTrue);
      expect(host.captured, isNull);
      expect(a.capture.capture(aContext), isTrue);
      a.capture.dispose();
      expect(host.captured, isNull);
      expect(host.releases['a'], 3);
    });
  });
}

class _RoutingPart {
  _RoutingPart(this.id, this.bounds);

  final String id;
  final PopupRect bounds;
  final List<String> log = <String>[];
  final PointerCaptureBehavior capture = PointerCaptureBehavior();
}

class _RoutingHost {
  _RoutingHost(this.parts);

  final List<_RoutingPart> parts;
  final Map<String, int> captures = <String, int>{};
  final Map<String, int> releases = <String, int>{};
  _RoutingPart? captured;

  DispatchResult dispatchPointer(MouseMsg msg) {
    final owner = captured;
    if (owner != null) {
      owner.log.add('${msg.action.name}@${msg.x},${msg.y}');
      return const Handled();
    }
    for (final part in parts) {
      if (part.bounds.contains(msg.x, msg.y)) {
        part.log.add('${msg.action.name}@${msg.x},${msg.y}');
        return const Handled();
      }
    }
    return const Bubble();
  }

  DispatchResult dispatchKey(KeyMsg msg) {
    final owner = captured;
    if (owner == null) return const Bubble();
    return owner.capture.onKey(msg, _PartContext(this, owner));
  }
}

class _PartContext extends FakeBehaviorContext {
  _PartContext(this.host, this.part) : super(ownerId: part.id);

  final _RoutingHost host;
  final _RoutingPart part;

  @override
  void capturePointer() {
    host.captures[part.id] = (host.captures[part.id] ?? 0) + 1;
    host.captured = part;
  }

  @override
  void releasePointer() {
    host.releases[part.id] = (host.releases[part.id] ?? 0) + 1;
    if (identical(host.captured, part)) host.captured = null;
  }
}
