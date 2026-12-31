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

void main() {
  group('RangeChangedMsg', () {
    test('is a value type', () {
      const a = RangeChangedMsg(0.5);
      const b = RangeChangedMsg(0.5);
      const c = RangeChangedMsg(0.25);

      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(c));
      expect(a, isA<Msg>());
      expect(a.toString(), 'RangeChangedMsg(0.5)');
    });
  });

  group('RangeBehavior clamps and snaps', () {
    test('clamps values into bounds and collapses degenerate ranges', () {
      final behavior = RangeBehavior(value: 15, min: 0, max: 10);
      expect(behavior.value, 10);
      expect(behavior.isEnabled, isTrue);
      expect(behavior.range, 10);

      expect(behavior.clampValue(-5), 0);
      expect(behavior.clampValue(5), 5);
      expect(behavior.clampValue(25), 10);

      final degenerate = RangeBehavior(value: 4, min: 3, max: 3);
      expect(degenerate.value, 3);
      expect(degenerate.clampValue(99), 3);
      expect(degenerate.isEnabled, isFalse);
      expect(degenerate.range, 0);
    });

    test('snaps step grids anchored at min and clamps overflow', () {
      final behavior = RangeBehavior(value: 0, min: 0, max: 10, step: 4);

      expect(behavior.snapValue(-3), 0);
      expect(behavior.snapValue(0), 0);
      expect(behavior.snapValue(1.9), 0);
      expect(behavior.snapValue(3), 4);
      expect(behavior.snapValue(7), 8);
      expect(behavior.snapValue(9), 8);
      expect(behavior.snapValue(10), 10, reason: 'max clamps after snapping');
      expect(behavior.snapValue(100), 10);

      final anchored = RangeBehavior(value: 2, min: 2, max: 10, step: 4);
      expect(anchored.snapInterval, 4);
      expect(anchored.snapValue(2), 2);
      expect(anchored.snapValue(4), 6, reason: 'grid is anchored at min');
      expect(anchored.snapValue(8), 10);
    });

    test('snap edge rounding uses round half away from zero', () {
      final half = RangeBehavior(value: 0, min: 0, max: 10, step: 5);
      expect(half.snapValue(2.4), 0);
      expect(half.snapValue(2.5), 5);
      expect(half.snapValue(7.5), 10);

      final divisions = RangeBehavior(value: 0, min: 0, max: 1, divisions: 4);
      expect(divisions.snapInterval, 0.25);
      expect(divisions.snapValue(0.125), 0.25);
      expect(divisions.snapValue(0.3), 0.25);
      expect(divisions.snapValue(0.375), 0.5);
      expect(divisions.snapValue(0.9), 1.0);
    });

    test('divisions resolve to a snap interval and are mutually exclusive', () {
      final behavior = RangeBehavior(value: 0, min: 2, max: 10, divisions: 4);
      expect(behavior.snapInterval, 2);
      expect(behavior.snapValue(3), 4);
      expect(behavior.snapValue(4.9), 4);
      expect(behavior.snapValue(5), 6);

      expect(
        () => RangeBehavior(value: 0, step: 1, divisions: 4),
        throwsA(isA<AssertionError>()),
      );
      expect(
        () => RangeBehavior(value: 0, step: 0),
        throwsA(isA<AssertionError>()),
      );
      expect(
        () => RangeBehavior(value: 0, divisions: 0),
        throwsA(isA<AssertionError>()),
      );
    });

    test('effectiveStep uses step, divisions, or one track cell', () {
      expect(
        RangeBehavior(value: 0, min: 0, max: 10, step: 4).effectiveStep,
        4,
      );
      expect(
        RangeBehavior(value: 0, min: 0, max: 1, divisions: 4).effectiveStep,
        0.25,
      );
      expect(
        RangeBehavior(
          value: 0,
          min: 0,
          max: 10,
          trackExtent: () => 11,
        ).effectiveStep,
        1,
      );
      expect(
        RangeBehavior(
          value: 0,
          min: 0,
          max: 10,
          trackExtent: () => 1,
        ).effectiveStep,
        0,
      );
      expect(RangeBehavior(value: 0, min: 2, max: 2).effectiveStep, 0);
    });

    test('setValue snaps/clamps silently in all modes', () {
      final proposals = <double>[];
      final behavior = RangeBehavior(
        value: 0,
        min: 0,
        max: 10,
        step: 2,
        controlled: true,
        onChanged: proposals.add,
      );

      expect(behavior.setValue(7), isTrue);
      expect(behavior.value, 8);
      expect(behavior.setValue(8), isFalse);
      expect(behavior.setValue(100), isTrue);
      expect(behavior.value, 10);
      expect(proposals, isEmpty);
      expect(behavior.setValue(-1), isTrue);
      expect(behavior.value, 0);
      expect(proposals, isEmpty);
    });
  });

  group('RangeBehavior page increments', () {
    test('defaults to ten percent of a continuous range', () {
      final behavior = RangeBehavior(value: 0, min: 0, max: 1);
      expect(behavior.pageIncrement, closeTo(0.1, 1e-12));
      expect(behavior.pageUp()?.value, closeTo(0.1, 1e-12));
      expect(behavior.value, closeTo(0.1, 1e-12));
      expect(behavior.pageDown()?.value, 0);
      expect(behavior.value, 0);
      expect(behavior.pageDown(), isNull, reason: 'clamped at min');

      behavior.setValue(1);
      expect(behavior.pageUp(), isNull, reason: 'clamped at max');
      expect(behavior.value, 1);
    });

    test('moves at least one snap interval and honors explicit pageStep', () {
      final coarse = RangeBehavior(value: 0, min: 0, max: 10, step: 4);
      expect(coarse.pageIncrement, 4);
      expect(coarse.pageUp()?.value, 4);

      final divisions = RangeBehavior(value: 0, min: 0, max: 1, divisions: 100);
      expect(divisions.pageIncrement, closeTo(0.1, 1e-12));
      expect(divisions.pageUp()?.value, closeTo(0.1, 1e-12));

      final explicit = RangeBehavior(value: 0, min: 0, max: 1, pageStep: 0.3);
      expect(explicit.pageIncrement, 0.3);
      expect(explicit.pageUp()?.value, closeTo(0.3, 1e-12));
      expect(explicit.pageDown()?.value, 0);
    });
  });

  group('RangeBehavior formatting', () {
    test('uses the format callback or trimmed numeric fallback', () {
      final formatted = RangeBehavior(
        value: 0.5,
        min: 0,
        max: 1,
        format: (value) => '${(value * 100).round()}%',
      );
      expect(formatted.formatValue(0.5), '50%');

      final plain = RangeBehavior(value: 0, min: 0, max: 1);
      expect(plain.formatValue(5), '5');
      expect(plain.formatValue(2.5), '2.5');
      expect(plain.formatValue(0.1234), '0.123');
      expect(plain.formatValue(double.infinity), 'Infinity');
    });
  });

  group('RangeBehavior controlled mode', () {
    test('proposes without mutating until host sync', () {
      final proposals = <double>[];
      final context = FakeBehaviorContext();
      final behavior = RangeBehavior(
        value: 0.5,
        min: 0,
        max: 1,
        step: 0.25,
        controlled: true,
        onChanged: proposals.add,
      );

      final result = behavior.onKey(_key(KeyType.right), context);
      expect(result, isA<Handled>());
      expect((result as Handled).effects, isEmpty);
      expect(behavior.value, 0.5, reason: 'host owns the committed value');
      expect(proposals, <double>[0.75]);
      expect(context.rebuildRequested, isTrue);

      expect(behavior.setValue(proposals.single), isTrue);
      expect(behavior.value, 0.75);
      expect(proposals, hasLength(1), reason: 'sync never calls onChanged');

      behavior.onKey(_key(KeyType.left), context);
      expect(behavior.value, 0.75);
      expect(proposals, <double>[0.75, 0.5]);
    });

    test('emits RangeChangedMsg when controlled without a callback', () {
      final context = FakeBehaviorContext();
      final behavior = RangeBehavior(
        value: 0.5,
        min: 0,
        max: 1,
        step: 0.25,
        controlled: true,
      );

      final result = behavior.onKey(_key(KeyType.right), context);
      expect(result, isA<Handled>());
      final effects = (result as Handled).effects;
      expect(effects, hasLength(1));
      final emitted = (effects.single as Emit).message;
      expect(emitted, const RangeChangedMsg(0.75));
      expect(behavior.value, 0.5);
      expect(context.rebuildRequested, isTrue);

      expect(behavior.setValue(0.75), isTrue);
      expect(behavior.value, 0.75);
      expect(behavior.onKey(_key(KeyType.pageDown), context), isA<Handled>());
    });

    test('disabled rejects proposals and bubbles keys', () {
      final proposals = <double>[];
      final behavior = RangeBehavior(
        value: 0.5,
        min: 0,
        max: 1,
        enabled: false,
        onChanged: proposals.add,
      );

      expect(behavior.proposeValue(0.75), isNull);
      expect(behavior.value, 0.5);
      expect(proposals, isEmpty);
      expect(
        behavior.onKey(_key(KeyType.right), FakeBehaviorContext()),
        isA<Bubble>(),
      );
      expect(proposals, isEmpty);
    });

    test('uncontrolled commits and notifies callback', () {
      final proposals = <double>[];
      final behavior = RangeBehavior(
        value: 0,
        min: 0,
        max: 1,
        step: 0.25,
        onChanged: proposals.add,
      );

      final result = behavior.onKey(_key(KeyType.right), FakeBehaviorContext());
      expect(result, isA<Handled>());
      expect((result as Handled).effects, isEmpty);
      expect(behavior.value, 0.25);
      expect(proposals, <double>[0.25]);
    });
  });

  group('RangeBehavior keyboard handling', () {
    test('arrows, Home, End, PageUp, and PageDown preserve slider map', () {
      final changes = <double>[];
      final context = FakeBehaviorContext();
      final behavior = RangeBehavior(
        value: 4,
        min: 0,
        max: 10,
        step: 2,
        pageStep: 4,
        onChanged: changes.add,
      );

      behavior.onKey(_key(KeyType.right), context);
      expect(behavior.value, 6);
      behavior.onKey(_key(KeyType.up), context);
      expect(behavior.value, 8);
      behavior.onKey(_key(KeyType.left), context);
      expect(behavior.value, 6);
      behavior.onKey(_key(KeyType.down), context);
      expect(behavior.value, 4);
      behavior.onKey(_key(KeyType.pageUp), context);
      expect(behavior.value, 8);
      behavior.onKey(_key(KeyType.pageDown), context);
      expect(behavior.value, 4);
      behavior.onKey(_key(KeyType.home), context);
      expect(behavior.value, 0);
      behavior.onKey(_key(KeyType.end), context);
      expect(behavior.value, 10);
      expect(changes, <double>[6, 8, 6, 4, 8, 4, 0, 10]);
    });

    test('consumes bound keys at boundaries without proposals', () {
      final proposals = <double>[];
      final context = FakeBehaviorContext();
      final behavior = RangeBehavior(
        value: 10,
        min: 0,
        max: 10,
        step: 2,
        onChanged: proposals.add,
      );

      final result = behavior.onKey(_key(KeyType.right), context);
      expect(result, isA<Handled>());
      expect((result as Handled).effects, isEmpty);
      expect(behavior.value, 10);
      expect(proposals, isEmpty);
      expect(context.rebuildRequested, isFalse);
    });

    test('bubbles modifiers, releases, unbound, blurred, and disabled', () {
      final behavior = RangeBehavior(value: 4, min: 0, max: 10, step: 2);
      final context = FakeBehaviorContext();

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
      expect(behavior.value, 4);

      behavior.dispose();
      expect(behavior.isDisposed, isTrue);
      expect(behavior.onKey(_key(KeyType.right), context), isA<Bubble>());
      expect(behavior.proposeValue(8), isNull);
      expect(behavior.setValue(8), isFalse);
      expect(behavior.value, 4);
    });

    test('increments and decrements clamp at bounds', () {
      final behavior = RangeBehavior(value: 0, min: 0, max: 10, step: 4);
      expect(behavior.decrement(), isNull);
      expect(behavior.increment()?.value, 4);
      expect(behavior.increment()?.value, 8);
      expect(behavior.increment()?.value, 10);
      expect(behavior.increment(), isNull);
      expect(behavior.goToMin()?.value, 0);
      expect(behavior.goToMax()?.value, 10);
      expect(behavior.goToMax(), isNull);
    });
  });

  group('RangeBehavior pointer fraction mapping', () {
    test('fraction boundaries and out-of-range clamp', () {
      final behavior = RangeBehavior(value: 0, min: 0, max: 10);

      expect(behavior.valueForFraction(0), 0);
      expect(behavior.valueForFraction(1), 10);
      expect(behavior.valueForFraction(0.5), 5);
      expect(behavior.valueForFraction(-0.5), 0);
      expect(behavior.valueForFraction(1.5), 10);
      expect(behavior.valueForFraction(double.nan), 0);

      final snapped = RangeBehavior(value: 0, min: 0, max: 10, step: 2);
      expect(snapped.valueForFraction(0), 0);
      expect(snapped.valueForFraction(1), 10);
      expect(snapped.valueForFraction(0.5), 6);
      expect(snapped.valueForFraction(-1), 0);
      expect(snapped.valueForFraction(2), 10);

      final degenerate = RangeBehavior(value: 3, min: 3, max: 3);
      expect(degenerate.valueForFraction(0.5), 3);
      expect(degenerate.fractionForValue(5), 0);
    });

    test('fractionForValue clamps and handles degenerate ranges', () {
      final behavior = RangeBehavior(value: 0, min: 0, max: 10);
      expect(behavior.fractionForValue(0), 0);
      expect(behavior.fractionForValue(10), 1);
      expect(behavior.fractionForValue(5), 0.5);
      expect(behavior.fractionForValue(-5), 0);
      expect(behavior.fractionForValue(15), 1);
    });

    test('local track positions map through host-supplied extent', () {
      final behavior = RangeBehavior(
        value: 0,
        min: 0,
        max: 10,
        step: 2,
        trackExtent: () => 6,
      );

      expect(behavior.valueForLocalX(0), 0);
      expect(behavior.valueForLocalX(5), 10);
      expect(behavior.valueForLocalX(-2), 0, reason: 'left of track clamps');
      expect(behavior.valueForLocalX(99), 10, reason: 'right clamps to end');
      expect(behavior.valueForLocalX(2), 4);

      final continuous = RangeBehavior(
        value: 0,
        min: 0,
        max: 10,
        trackExtent: () => 11,
      );
      expect(continuous.valueForLocalX(2.5), 2.5);
      expect(continuous.valueForLocalX(10), 10);
      expect(
        continuous.valueForLocalX(5, extent: 6),
        10,
        reason: 'explicit extent overrides callback',
      );
      expect(
        continuous.valueForLocalX(5),
        5,
        reason: 'callback extent maps middle cell',
      );

      final single = RangeBehavior(value: 0, min: 2, max: 10);
      expect(single.valueForLocalX(4, extent: 1), 2);
      expect(single.valueForLocalX(4), 2, reason: 'no extent falls back to 1');
    });

    test('indexForValue rounds and clamps across extent', () {
      final behavior = RangeBehavior(value: 0, min: 0, max: 10);
      expect(behavior.indexForValue(0, extent: 11), 0);
      expect(behavior.indexForValue(5, extent: 11), 5);
      expect(behavior.indexForValue(10, extent: 11), 10);
      expect(behavior.indexForValue(-3, extent: 11), 0);
      expect(behavior.indexForValue(30, extent: 11), 10);
      expect(behavior.indexForValue(10, extent: 6), 5);
      expect(behavior.indexForValue(4, extent: 6), 2);
      expect(behavior.indexForValue(6, extent: 6), 3);
      expect(behavior.indexForValue(5, extent: 1), 0);

      final degenerate = RangeBehavior(value: 3, min: 3, max: 3);
      expect(degenerate.indexForValue(3, extent: 11), 0);

      final withCallback = RangeBehavior(
        value: 0,
        min: 0,
        max: 10,
        trackExtent: () => 11,
      );
      expect(withCallback.indexForValue(5), 5);
    });

    test('click helpers propose mapped values', () {
      final behavior = RangeBehavior(
        value: 0,
        min: 0,
        max: 10,
        trackExtent: () => 6,
      );
      expect(behavior.clickAt(2)?.value, 4);
      expect(behavior.value, 4);
      expect(behavior.clickAtFraction(0.5)?.value, 5);
      expect(behavior.value, 5);
      expect(behavior.clickAtFraction(-1)?.value, 0);
      expect(behavior.value, 0);
      expect(behavior.clickAtFraction(-1), isNull, reason: 'clamped at min');
    });
  });
}
