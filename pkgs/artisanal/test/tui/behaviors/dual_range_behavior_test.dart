import 'package:artisanal/behaviors.dart';
import 'package:artisanal/runtime.dart' show KeyMsg, Msg;
import 'package:artisanal/terminal.dart' show Key, KeyType;
import 'package:test/test.dart';

import 'fake_behavior_context.dart';

KeyMsg _key(
  KeyType type, {
  bool ctrl = false,
  bool alt = false,
  bool meta = false,
  bool hyper = false,
  bool superKey = false,
  bool isRelease = false,
}) => KeyMsg(
  Key(
    type,
    ctrl: ctrl,
    alt: alt,
    meta: meta,
    hyper: hyper,
    superKey: superKey,
    isRelease: isRelease,
  ),
);

KeyMsg _char(String char) => KeyMsg(Key(KeyType.runes, runes: char.codeUnits));

Matcher _closePair(double start, double end) => isA<(double, double)>()
    .having((pair) => pair.$1, 'start', closeTo(start, 1e-9))
    .having((pair) => pair.$2, 'end', closeTo(end, 1e-9));

void _expectMsg(DualRangeChangedMsg? message, double start, double end) {
  expect(message, isNotNull);
  expect(message!.start, closeTo(start, 1e-9));
  expect(message.end, closeTo(end, 1e-9));
}

void main() {
  group('DualRangeChangedMsg', () {
    test('is a value type', () {
      const a = DualRangeChangedMsg(0.25, 0.75);
      const b = DualRangeChangedMsg(0.25, 0.75);
      const c = DualRangeChangedMsg(0.25, 0.5);

      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(c));
      expect(a, isA<Msg>());
      expect(a.toString(), 'DualRangeChangedMsg(0.25, 0.75)');
    });
  });

  group('DualRangeBehavior construction and normalization', () {
    test('snaps and clamps each thumb against shared bounds', () {
      final behavior = DualRangeBehavior(
        start: 0.3,
        end: 0.7,
        min: 0,
        max: 1,
        divisions: 4,
      );
      expect(behavior.start, 0.25);
      expect(behavior.end, 0.75);
      expect(behavior.range, 1);
      expect(behavior.isEnabled, isTrue);
      expect(behavior.snapInterval, 0.25);

      final clamped = DualRangeBehavior(start: -5, end: 25, min: 0, max: 10);
      expect(clamped.start, 0);
      expect(clamped.end, 10);
      expect(clamped.snapValue(-1), 0);
      expect(clamped.clampValue(12), 10);
      expect(clamped.formatValue(2.5), '2.5');
      expect(DualRangeBehavior.defaultFormat(5), '5');

      final degenerate = DualRangeBehavior(start: 4, end: 6, min: 3, max: 3);
      expect(degenerate.start, 3);
      expect(degenerate.end, 3);
      expect(degenerate.isEnabled, isFalse);
    });

    test('rejects invalid step and divisions combinations', () {
      expect(
        () => DualRangeBehavior(step: 1, divisions: 4),
        throwsA(isA<AssertionError>()),
      );
      expect(() => DualRangeBehavior(step: 0), throwsA(isA<AssertionError>()));
      expect(
        () => DualRangeBehavior(divisions: 0),
        throwsA(isA<AssertionError>()),
      );
    });

    test('crossed values collapse both thumbs to the snapped midpoint', () {
      // Preserved RangeSlider quirk: crossed input collapses to midpoint
      // (snapped) rather than sorting or clamping one side.
      final divided = DualRangeBehavior(
        start: 0.83,
        end: 0.12,
        min: 0,
        max: 1,
        divisions: 10,
      );
      expect(divided.start, 0.5);
      expect(divided.end, 0.5);

      final continuous = DualRangeBehavior(start: 8, end: 2, min: 0, max: 10);
      expect(continuous.start, 5);
      expect(continuous.end, 5);
    });

    test('setValues syncs silently with snapping and midpoint collapse', () {
      final calls = <(double, double)>[];
      final behavior = DualRangeBehavior(
        start: 0.2,
        end: 0.8,
        min: 0,
        max: 1,
        divisions: 10,
        controlled: true,
        onChanged: (start, end) => calls.add((start, end)),
      );

      expect(behavior.setValues(0.34, 0.66), isTrue);
      expect(behavior.start, closeTo(0.3, 1e-9));
      expect(behavior.end, closeTo(0.7, 1e-9));
      expect(behavior.setValues(0.3, 0.7), isFalse);
      expect(behavior.setValues(0.9, 0.1), isTrue);
      expect(behavior.start, closeTo(0.5, 1e-9));
      expect(behavior.end, closeTo(0.5, 1e-9));
      expect(calls, isEmpty);
    });
  });

  group('DualRangeBehavior cross-clamp', () {
    test('start cannot pass end in either snapped direction', () {
      final up = DualRangeBehavior(
        start: 0.2,
        end: 0.4,
        min: 0,
        max: 1,
        step: 0.2,
      );
      _expectMsg(up.proposeThumb(RangeThumb.start, 0.9), 0.4, 0.4);
      expect(up.start, closeTo(0.4, 1e-9));
      expect(
        up.end,
        closeTo(0.4, 1e-9),
        reason: 'end stays put; start clamps to it',
      );

      final down = DualRangeBehavior(
        start: 0.4,
        end: 0.8,
        min: 0,
        max: 1,
        step: 0.2,
      );
      _expectMsg(down.proposeThumb(RangeThumb.end, 0.1), 0.4, 0.4);
      expect(down.start, closeTo(0.4, 1e-9));
      expect(
        down.end,
        closeTo(0.4, 1e-9),
        reason: 'start stays put; end clamps to it',
      );
    });

    test('snaps before clamping against the other thumb', () {
      final behavior = DualRangeBehavior(
        start: 0,
        end: 4,
        min: 0,
        max: 10,
        step: 4,
      );
      final proposal = behavior.proposeThumb(RangeThumb.start, 9);
      expect(proposal, const DualRangeChangedMsg(4, 4));
      expect(behavior.start, 4);
      expect(behavior.end, 4);
    });

    test('repeated proposals at the cross-clamped bound are no-ops', () {
      final calls = <(double, double)>[];
      final behavior = DualRangeBehavior(
        start: 0.2,
        end: 0.4,
        min: 0,
        max: 1,
        step: 0.2,
        onChanged: (start, end) => calls.add((start, end)),
      );

      expect(behavior.proposeThumb(RangeThumb.start, 1), isNotNull);
      expect(calls, [_closePair(0.4, 0.4)]);
      expect(behavior.proposeThumb(RangeThumb.start, 0.8), isNull);
      expect(behavior.proposeThumb(RangeThumb.end, 0.2), isNull);
      expect(calls, [_closePair(0.4, 0.4)]);
    });

    test('direct proposeValues keeps midpoint-collapse semantics', () {
      final behavior = DualRangeBehavior(
        start: 0.2,
        end: 0.8,
        min: 0,
        max: 1,
        divisions: 10,
      );
      final proposal = behavior.proposeValues(0.9, 0.1);
      _expectMsg(proposal, 0.5, 0.5);
      expect(behavior.start, closeTo(0.5, 1e-9));
      expect(behavior.end, closeTo(0.5, 1e-9));
      expect(behavior.proposeValues(0.5, 0.5), isNull);
    });
  });

  group('DualRangeBehavior nearest thumb picking', () {
    test('picks nearest thumb and breaks midpoint ties toward start', () {
      final behavior = DualRangeBehavior(
        start: 0.2,
        end: 0.8,
        min: 0,
        max: 1,
        divisions: 10,
        trackExtent: () => 11,
      );

      expect(behavior.thumbForLocalX(2), RangeThumb.start);
      expect(behavior.thumbForLocalX(8), RangeThumb.end);
      expect(behavior.thumbForLocalX(4), RangeThumb.start);
      expect(behavior.thumbForLocalX(6), RangeThumb.end);
      expect(
        behavior.thumbForLocalX(5),
        RangeThumb.start,
        reason: 'midpoint tie selects start',
      );
      expect(
        behavior.thumbForLocalX(5, extent: 11),
        RangeThumb.start,
        reason: 'explicit extent keeps midpoint tie on start',
      );
      expect(
        behavior.thumbForLocalX(5, extent: 6),
        RangeThumb.end,
        reason: 'explicit extent overrides the callback',
      );
    });

    test('rounds and clamps localX before comparing distances', () {
      final behavior = DualRangeBehavior(
        start: 0.2,
        end: 0.8,
        min: 0,
        max: 1,
        divisions: 10,
        trackExtent: () => 11,
      );

      expect(behavior.thumbForLocalX(4.5), RangeThumb.start);
      expect(behavior.thumbForLocalX(5.5), RangeThumb.end);
      expect(behavior.thumbForLocalX(5.4), RangeThumb.start);
      expect(behavior.thumbForLocalX(5.6), RangeThumb.end);
      expect(behavior.thumbForLocalX(-5), RangeThumb.start);
      expect(behavior.thumbForLocalX(50), RangeThumb.end);
    });

    test('collapsed thumbs tie toward start everywhere on the track', () {
      final behavior = DualRangeBehavior(
        start: 0.5,
        end: 0.5,
        min: 0,
        max: 1,
        divisions: 10,
        trackExtent: () => 11,
      );
      expect(behavior.thumbForLocalX(0), RangeThumb.start);
      expect(behavior.thumbForLocalX(5), RangeThumb.start);
      expect(behavior.thumbForLocalX(10), RangeThumb.start);
    });

    test('clickAt activates and proposes the picked thumb', () {
      final behavior = DualRangeBehavior(
        start: 0.2,
        end: 0.8,
        min: 0,
        max: 1,
        divisions: 10,
        trackExtent: () => 11,
      );

      final midpoint = behavior.clickAt(5);
      expect(behavior.activeThumb, RangeThumb.start);
      _expectMsg(midpoint, 0.5, 0.8);
      expect(behavior.start, closeTo(0.5, 1e-9));
      expect(behavior.end, closeTo(0.8, 1e-9));

      final nearEnd = behavior.clickAt(9);
      expect(behavior.activeThumb, RangeThumb.end);
      _expectMsg(nearEnd, 0.5, 0.9);
      expect(behavior.end, closeTo(0.9, 1e-9));

      // Active thumb still changes when the picked thumb is already at the
      // mapped value and no proposal is emitted.
      final unchanged = behavior.clickAt(5);
      expect(behavior.activeThumb, RangeThumb.start);
      expect(unchanged, isNull);
      expect(behavior.start, closeTo(0.5, 1e-9));
      expect(behavior.end, closeTo(0.9, 1e-9));
    });

    test('drag locks the thumb picked at drag start', () {
      final behavior = DualRangeBehavior(
        start: 0.2,
        end: 0.9,
        min: 0,
        max: 1,
        divisions: 10,
        trackExtent: () => 11,
      );

      expect(behavior.beginDragAt(2), isNull, reason: 'already at start');
      expect(behavior.activeThumb, RangeThumb.start);
      expect(behavior.dragThumb, RangeThumb.start);

      // x=7 is nearer end, but the drag stays locked on start.
      final moved = behavior.dragTo(7);
      _expectMsg(moved, 0.7, 0.9);
      expect(behavior.start, closeTo(0.7, 1e-9));
      expect(behavior.end, closeTo(0.9, 1e-9));
      expect(behavior.activeThumb, RangeThumb.start);

      // Releasing the drag lets a new drag target the selected thumb.
      behavior.endDrag();
      expect(behavior.dragThumb, isNull);
      behavior.selectThumb(RangeThumb.end);
      _expectMsg(behavior.dragTo(8), 0.7, 0.8);
      expect(behavior.start, closeTo(0.7, 1e-9));
      expect(behavior.end, closeTo(0.8, 1e-9));

      // A fresh start drag crosses the track and clamps to the end thumb.
      expect(behavior.beginDragAt(7), isNull, reason: 'already at start');
      expect(behavior.dragThumb, RangeThumb.start);
      final collapsed = behavior.dragTo(10);
      _expectMsg(collapsed, 0.8, 0.8);
      expect(behavior.start, closeTo(0.8, 1e-9));
      expect(behavior.end, closeTo(0.8, 1e-9));
      behavior.endDrag();
      expect(behavior.dragThumb, isNull);
    });

    test('pointer and drag actions are inert when disabled', () {
      final behavior = DualRangeBehavior(
        start: 0.2,
        end: 0.8,
        min: 0,
        max: 1,
        divisions: 10,
        enabled: false,
      );
      expect(behavior.clickAt(8), isNull);
      expect(behavior.beginDragAt(8), isNull);
      expect(behavior.dragThumb, isNull);
      expect(behavior.activeThumb, RangeThumb.start);
      expect(behavior.start, 0.2);
      expect(behavior.end, 0.8);
    });
  });

  group('DualRangeBehavior keyboard handling', () {
    test('s/e switches the active thumb and arrows move only it', () {
      final changes = <(double, double)>[];
      final behavior = DualRangeBehavior(
        start: 0.2,
        end: 0.8,
        min: 0,
        max: 1,
        divisions: 10,
        onChanged: (start, end) => changes.add((start, end)),
      );
      final context = FakeBehaviorContext();

      expect(behavior.onKey(_key(KeyType.right), context), isA<Handled>());
      expect(changes, [_closePair(0.3, 0.8)]);

      expect(behavior.onKey(_char('e'), context), isA<Handled>());
      expect(behavior.activeThumb, RangeThumb.end);
      expect(context.rebuildRequested, isTrue);

      expect(behavior.onKey(_key(KeyType.right), context), isA<Handled>());
      expect(changes, [_closePair(0.3, 0.8), _closePair(0.3, 0.9)]);

      expect(behavior.onKey(_key(KeyType.left), context), isA<Handled>());
      expect(changes.last, _closePair(0.3, 0.8));

      expect(behavior.onKey(_char('s'), context), isA<Handled>());
      expect(behavior.activeThumb, RangeThumb.start);

      expect(behavior.onKey(_key(KeyType.up), context), isA<Handled>());
      expect(changes.last, _closePair(0.4, 0.8));
      expect(behavior.onKey(_key(KeyType.down), context), isA<Handled>());
      expect(changes.last, _closePair(0.3, 0.8));
    });

    test('selection keys are consumed even when active thumb is unchanged', () {
      final behavior = DualRangeBehavior(
        start: 0.2,
        end: 0.8,
        min: 0,
        max: 1,
        divisions: 10,
      );
      final context = FakeBehaviorContext();

      final same = behavior.onKey(_char('s'), context);
      expect(same, isA<Handled>());
      expect((same as Handled).effects, isEmpty);
      expect(context.rebuildRequested, isFalse);

      behavior.onKey(_char('e'), context);
      context.rebuildRequested = false;
      final repeated = behavior.onKey(_char('e'), context);
      expect(repeated, isA<Handled>());
      expect((repeated as Handled).effects, isEmpty);
      expect(context.rebuildRequested, isFalse);
    });

    test('Home and End clamp the active thumb against the other thumb', () {
      final behavior = DualRangeBehavior(
        start: 0.2,
        end: 0.8,
        min: 0,
        max: 1,
        divisions: 10,
      );
      final context = FakeBehaviorContext();

      expect(behavior.onKey(_key(KeyType.home), context), isA<Handled>());
      expect(behavior.start, closeTo(0, 1e-9));
      expect(behavior.end, closeTo(0.8, 1e-9));

      expect(behavior.onKey(_key(KeyType.end), context), isA<Handled>());
      expect(
        behavior.start,
        closeTo(0.8, 1e-9),
        reason: 'active start collapses to end at the upper bound',
      );
      expect(behavior.end, closeTo(0.8, 1e-9));

      behavior.setValues(0.4, 0.6);
      behavior.selectThumb(RangeThumb.end);
      expect(behavior.onKey(_key(KeyType.home), context), isA<Handled>());
      expect(behavior.start, closeTo(0.4, 1e-9));
      expect(behavior.end, closeTo(0.4, 1e-9));
    });

    test('bound arrows bubble without proposals', () {
      final changes = <(double, double)>[];
      final behavior = DualRangeBehavior(
        start: 0.8,
        end: 0.9,
        min: 0,
        max: 1,
        divisions: 10,
        onChanged: (start, end) => changes.add((start, end)),
      );
      final context = FakeBehaviorContext();

      // Start cross-clamps at end on the first step, then stays bounded.
      expect(behavior.onKey(_key(KeyType.right), context), isA<Handled>());
      expect(changes, [_closePair(0.9, 0.9)]);
      context.rebuildRequested = false;

      final bounded = behavior.onKey(_key(KeyType.right), context);
      expect(
        bounded,
        isA<Bubble>(),
        reason: 'RangeSlider no-op navigation bubbles',
      );
      expect(changes, [_closePair(0.9, 0.9)]);
      expect(context.rebuildRequested, isFalse);
    });

    test('page keys, modifiers, releases, blur, and disabled bubble', () {
      final behavior = DualRangeBehavior(
        start: 0.2,
        end: 0.8,
        min: 0,
        max: 1,
        divisions: 10,
      );
      final context = FakeBehaviorContext();

      expect(behavior.onKey(_key(KeyType.pageUp), context), isA<Bubble>());
      expect(behavior.onKey(_key(KeyType.pageDown), context), isA<Bubble>());
      expect(
        behavior.onKey(_key(KeyType.right, ctrl: true), context),
        isA<Bubble>(),
      );
      expect(
        behavior.onKey(_key(KeyType.right, alt: true), context),
        isA<Bubble>(),
      );
      expect(
        behavior.onKey(_key(KeyType.right, meta: true), context),
        isA<Bubble>(),
      );
      expect(
        behavior.onKey(_key(KeyType.right, hyper: true), context),
        isA<Bubble>(),
      );
      expect(
        behavior.onKey(_key(KeyType.right, superKey: true), context),
        isA<Bubble>(),
      );
      expect(
        behavior.onKey(_key(KeyType.right, isRelease: true), context),
        isA<Bubble>(),
      );
      expect(behavior.onKey(_key(KeyType.escape), context), isA<Bubble>());
      expect(
        behavior.onKey(
          _key(KeyType.right),
          FakeBehaviorContext(isFocused: false),
        ),
        isA<Bubble>(),
      );
      expect(behavior.start, 0.2);
      expect(behavior.end, 0.8);

      final disabled = DualRangeBehavior(
        start: 0.2,
        end: 0.8,
        min: 0,
        max: 1,
        divisions: 10,
        enabled: false,
      );
      expect(disabled.onKey(_key(KeyType.right), context), isA<Bubble>());
      expect(disabled.proposeValues(0.3, 0.7), isNull);
      expect(disabled.start, 0.2);
      expect(disabled.end, 0.8);

      behavior.dispose();
      expect(behavior.isDisposed, isTrue);
      expect(behavior.onKey(_key(KeyType.right), context), isA<Bubble>());
      expect(behavior.proposeValues(0.3, 0.7), isNull);
      expect(behavior.setValues(0.3, 0.7), isFalse);
      expect(behavior.start, 0.2);
      expect(behavior.end, 0.8);
    });
  });

  group('DualRangeBehavior controlled mode', () {
    test('proposals contain both values and reject without host sync', () {
      final calls = <(double, double)>[];
      final behavior = DualRangeBehavior(
        start: 0.2,
        end: 0.8,
        min: 0,
        max: 1,
        step: 0.2,
        controlled: true,
        onChanged: (start, end) => calls.add((start, end)),
      );
      final context = FakeBehaviorContext();

      expect(behavior.onKey(_key(KeyType.right), context), isA<Handled>());
      expect(calls, [_closePair(0.4, 0.8)]);
      expect(behavior.start, closeTo(0.2, 1e-9), reason: 'host owns start');
      expect(behavior.end, closeTo(0.8, 1e-9));

      // Rejected proposal: committed start stays at 0.2, so the same key
      // proposes from 0.2 again.
      expect(behavior.onKey(_key(KeyType.right), context), isA<Handled>());
      expect(calls, [_closePair(0.4, 0.8), _closePair(0.4, 0.8)]);
      expect(behavior.start, closeTo(0.2, 1e-9));

      behavior.onKey(_char('e'), context);
      expect(behavior.onKey(_key(KeyType.left), context), isA<Handled>());
      expect(calls.last, _closePair(0.2, 0.6));
      expect(behavior.end, closeTo(0.8, 1e-9), reason: 'host owns end');

      expect(behavior.setValues(0.4, 0.6), isTrue);
      expect(calls, hasLength(3), reason: 'sync never calls onChanged');
      expect(behavior.start, closeTo(0.4, 1e-9));
      expect(behavior.end, closeTo(0.6, 1e-9));

      behavior.onKey(_char('s'), context);
      expect(behavior.onKey(_key(KeyType.right), context), isA<Handled>());
      expect(calls.last, _closePair(0.6, 0.6));
      expect(behavior.start, closeTo(0.4, 1e-9));
    });

    test('emits DualRangeChangedMsg when controlled without a callback', () {
      final behavior = DualRangeBehavior(
        start: 0.2,
        end: 0.8,
        min: 0,
        max: 1,
        step: 0.2,
        controlled: true,
      );
      final context = FakeBehaviorContext();

      final result = behavior.onKey(_key(KeyType.right), context);
      expect(result, isA<Handled>());
      final effects = (result as Handled).effects;
      expect(effects, hasLength(1));
      _expectMsg(
        (effects.single as Emit).message as DualRangeChangedMsg,
        0.4,
        0.8,
      );
      expect(behavior.start, closeTo(0.2, 1e-9));
      expect(behavior.end, closeTo(0.8, 1e-9));
      expect(context.rebuildRequested, isTrue);

      expect(behavior.setValues(0.4, 0.8), isTrue);
      expect(behavior.start, closeTo(0.4, 1e-9));
      expect(behavior.end, closeTo(0.8, 1e-9));

      behavior.selectThumb(RangeThumb.end);
      final left = behavior.onKey(_key(KeyType.left), context);
      final emitted = ((left as Handled).effects.single as Emit).message;
      _expectMsg(emitted as DualRangeChangedMsg, 0.4, 0.6);
    });

    test('uncontrolled commits both values and notifies callback', () {
      final calls = <(double, double)>[];
      final behavior = DualRangeBehavior(
        start: 0.2,
        end: 0.8,
        min: 0,
        max: 1,
        step: 0.2,
        onChanged: (start, end) => calls.add((start, end)),
      );
      final context = FakeBehaviorContext();

      final result = behavior.onKey(_key(KeyType.right), context);
      expect(result, isA<Handled>());
      expect((result as Handled).effects, isEmpty);
      expect(behavior.start, closeTo(0.4, 1e-9));
      expect(behavior.end, closeTo(0.8, 1e-9));
      expect(calls, [_closePair(0.4, 0.8)]);

      expect(behavior.setValues(0.4, 0.6), isTrue);
      expect(calls, hasLength(1), reason: 'setValues is silent');
      expect(behavior.start, closeTo(0.4, 1e-9));
      expect(behavior.end, closeTo(0.6, 1e-9));
    });
  });
}
