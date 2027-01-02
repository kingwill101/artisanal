import 'dart:math' as math;

import 'package:artisanal/tui.dart'
    show
        DelayedMotion,
        Motion,
        ParallelMotion,
        PingPongMotion,
        SequenceMotion,
        Spring,
        SpringMotion,
        TransitionMotion,
        easeIn,
        easeInOut,
        easeOut,
        linear,
        springMaxCatchUp,
        springSubstep;
import 'package:test/test.dart';

void main() {
  group('SpringMotion', () {
    test('starts at rest and ignores updates while still', () {
      final motion = SpringMotion(value: 2.0);
      expect(motion.value, 2.0);
      expect(motion.target, 2.0);
      expect(motion.velocity, 0.0);
      expect(motion.moving, isFalse);

      expect(motion.update(const Duration(milliseconds: 16)), isFalse);
      expect(motion.value, 2.0);
      expect(motion.velocity, 0.0);
    });

    test('settles at target with default tuning', () {
      final motion = SpringMotion(value: 0.0)..to(1.0);
      expect(motion.target, 1.0);
      expect(motion.moving, isTrue);

      var steps = 0;
      while (motion.moving) {
        motion.update(const Duration(milliseconds: 16));
        steps++;
        if (steps > 200) fail('spring did not settle within 200 frames');
      }

      expect(steps, greaterThan(0));
      expect(motion.value, 1.0);
      expect(motion.velocity, 0.0);
    });

    test('overshoots at low damping and still settles', () {
      final motion = SpringMotion(value: 0.0, stiffness: 170.0, damping: 5.0)
        ..to(1.0);

      var maxValue = 0.0;
      var steps = 0;
      while (motion.moving) {
        motion.update(const Duration(milliseconds: 16));
        maxValue = math.max(maxValue, motion.value);
        steps++;
        if (steps > 500) fail('under-damped spring did not settle');
      }

      expect(maxValue, greaterThan(1.0));
      expect(motion.value, 1.0);
      expect(motion.velocity, 0.0);
    });

    test('retarget preserves velocity and momentum', () {
      final motion = SpringMotion(value: 0.0)..to(1.0);
      for (var i = 0; i < 5; i++) {
        motion.update(const Duration(milliseconds: 16));
      }
      final valueBefore = motion.value;
      final velocityBefore = motion.velocity;
      expect(valueBefore, greaterThan(0.0));
      expect(valueBefore, lessThan(1.0));
      expect(velocityBefore, greaterThan(0.0));

      motion.to(0.0);
      expect(motion.target, 0.0);
      expect(motion.value, valueBefore);
      expect(motion.velocity, velocityBefore);
      expect(motion.moving, isTrue);

      // Momentum carries the value one more sub-step before turning around.
      motion.update(springSubstep);
      expect(motion.velocity, greaterThan(0.0));
      expect(motion.value, greaterThan(valueBefore));
    });

    test('set snaps to rest and stops updating', () {
      final motion = SpringMotion(value: 0.0)..to(1.0);
      motion.update(const Duration(milliseconds: 32));

      motion.set(0.4);
      expect(motion.value, 0.4);
      expect(motion.target, 0.4);
      expect(motion.velocity, 0.0);
      expect(motion.moving, isFalse);
      expect(motion.update(const Duration(milliseconds: 16)), isFalse);
      expect(motion.value, 0.4);
    });

    test('splits updates into sub-steps', () {
      final whole = SpringMotion(value: 0.0)..to(1.0);
      final stepped = SpringMotion(value: 0.0)..to(1.0);

      whole.update(const Duration(milliseconds: 16));
      for (var i = 0; i < 4; i++) {
        stepped.update(springSubstep);
      }

      expect(whole.value, closeTo(stepped.value, 1e-12));
      expect(whole.velocity, closeTo(stepped.velocity, 1e-12));
    });

    test('clamps huge dt to the catch-up limit', () {
      final huge = SpringMotion(value: 0.0)..to(1.0);
      final reference = SpringMotion(value: 0.0)..to(1.0);

      expect(huge.update(const Duration(seconds: 10)), isTrue);
      reference.update(springMaxCatchUp);

      expect(huge.value, closeTo(reference.value, 1e-12));
      expect(huge.velocity, closeTo(reference.velocity, 1e-12));
      expect(huge.value, lessThan(1.0));
      expect(huge.moving, isTrue);

      // A second huge delta is clamped again rather than completing instantly.
      huge.update(const Duration(seconds: 10));
      reference.update(springMaxCatchUp);
      expect(huge.value, closeTo(reference.value, 1e-12));
    });

    test('zero and negative dt do not advance the simulation', () {
      final motion = SpringMotion(value: 0.0)..to(1.0);
      motion.update(const Duration(milliseconds: 16));
      final value = motion.value;
      final velocity = motion.velocity;

      expect(motion.update(Duration.zero), isTrue);
      expect(motion.value, value);
      expect(motion.velocity, velocity);

      expect(motion.update(const Duration(milliseconds: -8)), isTrue);
      expect(motion.value, value);
      expect(motion.velocity, velocity);
    });

    test('converts stiffness, damping, and mass to harmonica parameters', () {
      const stiffness = 170.0;
      const damping = 26.0;
      const mass = 1.0;
      final motion = SpringMotion(
        value: 0.0,
        stiffness: stiffness,
        damping: damping,
        mass: mass,
      )..to(1.0);

      motion.update(springSubstep);

      final omega = math.sqrt(stiffness / mass);
      final zeta = damping / (2 * math.sqrt(stiffness * mass));
      final (expectedValue, expectedVelocity) = Spring(
        springSubstep.inMicroseconds / Duration.microsecondsPerSecond,
        omega,
        zeta,
      ).update(0.0, 0.0, 1.0);

      expect(motion.value, closeTo(expectedValue, 1e-12));
      expect(motion.velocity, closeTo(expectedVelocity, 1e-12));
    });

    test('scaling stiffness, damping, and mass preserves the motion', () {
      final base = SpringMotion(value: 0.0)..to(1.0);
      final scaled = SpringMotion(
        value: 0.0,
        stiffness: 170.0 * 4,
        damping: 26.0 * 4,
        mass: 4.0,
      )..to(1.0);

      for (var i = 0; i < 5; i++) {
        base.update(const Duration(milliseconds: 16));
        scaled.update(const Duration(milliseconds: 16));
        expect(scaled.value, closeTo(base.value, 1e-9));
        expect(scaled.velocity, closeTo(base.velocity, 1e-9));
      }
    });

    test('implements Motion', () {
      final Motion motion = SpringMotion(value: 0.0)..to(1.0);
      expect(motion, isA<SpringMotion>());
      expect(motion.moving, isTrue);
    });
  });

  group('TransitionMotion', () {
    test('starts at rest and ignores updates while still', () {
      final motion = TransitionMotion(value: 1.5);
      expect(motion.value, 1.5);
      expect(motion.target, 1.5);
      expect(motion.moving, isFalse);
      expect(motion.update(const Duration(milliseconds: 16)), isFalse);
      expect(motion.value, 1.5);
    });

    test('runs over the duration and snaps at the end', () {
      final motion = TransitionMotion(
        value: 0.0,
        duration: const Duration(milliseconds: 100),
        easing: linear,
      )..to(1.0);

      expect(motion.update(const Duration(milliseconds: 25)), isTrue);
      expect(motion.value, closeTo(0.25, 1e-12));
      expect(motion.update(const Duration(milliseconds: 25)), isTrue);
      expect(motion.value, closeTo(0.5, 1e-12));
      expect(motion.update(const Duration(milliseconds: 50)), isFalse);
      expect(motion.value, 1.0);
      expect(motion.moving, isFalse);
    });

    test('uses easeOut by default over 250 ms', () {
      final motion = TransitionMotion(value: 0.0)..to(1.0);
      motion.update(const Duration(milliseconds: 125));
      expect(motion.value, closeTo(0.875, 1e-12));
      expect(motion.moving, isTrue);
      motion.update(const Duration(milliseconds: 125));
      expect(motion.value, 1.0);
      expect(motion.moving, isFalse);
    });

    test('retargets from the current value with a fresh duration', () {
      final motion = TransitionMotion(
        value: 0.0,
        duration: const Duration(milliseconds: 100),
        easing: linear,
      )..to(1.0);

      motion.update(const Duration(milliseconds: 40));
      expect(motion.value, closeTo(0.4, 1e-12));

      motion.to(0.0);
      expect(motion.value, closeTo(0.4, 1e-12));
      expect(motion.target, 0.0);
      expect(motion.moving, isTrue);

      motion.update(const Duration(milliseconds: 50));
      expect(motion.value, closeTo(0.2, 1e-12));
      expect(motion.moving, isTrue);

      motion.update(const Duration(milliseconds: 50));
      expect(motion.value, 0.0);
      expect(motion.moving, isFalse);
    });

    test('huge dt completes at the target', () {
      final motion = TransitionMotion(
        value: 0.0,
        duration: const Duration(milliseconds: 100),
      )..to(1.0);
      expect(motion.update(const Duration(seconds: 30)), isFalse);
      expect(motion.value, 1.0);
    });

    test('set snaps to rest', () {
      final motion = TransitionMotion(value: 0.0)..to(1.0);
      motion.update(const Duration(milliseconds: 50));
      motion.set(0.3);
      expect(motion.value, 0.3);
      expect(motion.target, 0.3);
      expect(motion.moving, isFalse);
      expect(motion.update(const Duration(milliseconds: 16)), isFalse);
    });

    test('zero duration snaps immediately when retargeted', () {
      final motion = TransitionMotion(value: 0.0, duration: Duration.zero);
      motion.to(1.0);
      expect(motion.value, 1.0);
      expect(motion.target, 1.0);
      expect(motion.moving, isFalse);
      expect(motion.update(const Duration(milliseconds: 16)), isFalse);
    });

    test('constructor target starts a transition', () {
      final motion = TransitionMotion(
        value: 0.0,
        target: 1.0,
        duration: const Duration(milliseconds: 100),
        easing: linear,
      );
      expect(motion.moving, isTrue);
      motion.update(const Duration(milliseconds: 100));
      expect(motion.value, 1.0);
      expect(motion.moving, isFalse);
    });

    test('implements Motion', () {
      final Motion motion = TransitionMotion(value: 0.0)..to(1.0);
      expect(motion, isA<TransitionMotion>());
      expect(motion.moving, isTrue);
    });
  });

  group('easings', () {
    test('linear is the identity', () {
      expect(linear(0.0), 0.0);
      expect(linear(0.25), 0.25);
      expect(linear(1.0), 1.0);
    });

    test('easeIn is cubic', () {
      expect(easeIn(0.0), 0.0);
      expect(easeIn(0.5), 0.125);
      expect(easeIn(1.0), 1.0);
    });

    test('easeOut is cubic', () {
      expect(easeOut(0.0), 0.0);
      expect(easeOut(0.5), 0.875);
      expect(easeOut(1.0), 1.0);
    });

    test('easeInOut is cubic on both halves', () {
      expect(easeInOut(0.0), 0.0);
      expect(easeInOut(0.25), 0.0625);
      expect(easeInOut(0.5), 0.5);
      expect(easeInOut(0.75), 0.9375);
      expect(easeInOut(1.0), 1.0);
    });

    test('cubic easings are monotonic over the unit interval', () {
      for (final easing in [linear, easeIn, easeOut, easeInOut]) {
        var previous = easing(0.0);
        for (var i = 1; i <= 20; i++) {
          final current = easing(i / 20);
          expect(current, greaterThanOrEqualTo(previous));
          previous = current;
        }
      }
    });
  });
  group('DelayedMotion', () {
    test('gates the inner motion until the delay elapses', () {
      final motion = DelayedMotion(
        TransitionMotion(
          duration: const Duration(milliseconds: 100),
          easing: linear,
        ),
        delay: const Duration(milliseconds: 50),
      )..to(1.0);
      expect(motion.moving, isTrue);
      expect(motion.update(const Duration(milliseconds: 25)), isTrue);
      expect(motion.value, 0.0);
      expect(motion.remainingDelay, const Duration(milliseconds: 25));
      motion.update(const Duration(milliseconds: 25));
      expect(motion.value, 0.0);
      motion.update(const Duration(milliseconds: 50));
      expect(motion.value, 0.5);
      expect(motion.update(const Duration(milliseconds: 50)), isFalse);
      expect(motion.value, 1.0);
    });

    test('set clears the pending delay', () {
      final motion = DelayedMotion(
        TransitionMotion(duration: const Duration(milliseconds: 100)),
        delay: const Duration(seconds: 5),
      )..to(1.0);
      motion.set(0.25);
      expect(motion.remainingDelay, Duration.zero);
      expect(motion.value, 0.25);
      expect(motion.moving, isFalse);
    });
  });

  group('SequenceMotion', () {
    TransitionMotion step() => TransitionMotion(
      duration: const Duration(milliseconds: 100),
      easing: linear,
    );

    test('runs steps in order and reports the current index', () {
      final motion = SequenceMotion([step(), step()])..to(1.0);
      expect(motion.currentIndex, 0);
      motion.update(const Duration(milliseconds: 100));
      expect(motion.values, [1.0, 0.0]);
      expect(motion.currentIndex, 1);
      expect(motion.update(const Duration(milliseconds: 100)), isFalse);
      expect(motion.values, [1.0, 1.0]);
      expect(motion.currentIndex, 2);
    });

    test('value and target read the last step after finishing', () {
      final motion = SequenceMotion([step(), step()])..to(1.0);
      motion.update(const Duration(milliseconds: 100));
      expect(motion.update(const Duration(milliseconds: 100)), isFalse);
      expect(motion.currentIndex, 2);
      // Regression: value/target indexed _steps[_currentIndex] without a
      // finished-state guard, throwing RangeError when a non-repeating
      // sequence completed (crashed the motions example via
      // AnimationController.processTick).
      expect(motion.value, 1.0);
      expect(motion.target, 1.0);
      expect(motion.moving, isFalse);
    });

    test('repeat wraps to the first step with initial targets', () {
      final motion = SequenceMotion([step()], repeat: true)..to(1.0);
      motion.update(const Duration(milliseconds: 100));
      // The completed cycle wraps immediately: the step restarts from its
      // initial value toward its target within the same update.
      expect(motion.moving, isTrue);
      expect(motion.currentIndex, 0);
      expect(motion.value, 0.0);
      motion.update(const Duration(milliseconds: 50));
      expect(motion.value, 0.5);
    });

    test('set rewinds every step', () {
      final motion = SequenceMotion([step(), step()])..to(1.0);
      motion.update(const Duration(milliseconds: 100));
      motion.set(0.0);
      expect(motion.currentIndex, 0);
      expect(motion.values, [0.0, 0.0]);
      expect(motion.moving, isFalse);
    });
  });

  group('ParallelMotion', () {
    test('advances all children together', () {
      final motion = ParallelMotion([
        TransitionMotion(
          duration: const Duration(milliseconds: 100),
          easing: linear,
        ),
        TransitionMotion(
          duration: const Duration(milliseconds: 200),
          easing: linear,
        ),
      ])..to(1.0);
      expect(motion.update(const Duration(milliseconds: 100)), isTrue);
      expect(motion.values, [1.0, 0.5]);
      expect(motion.update(const Duration(milliseconds: 100)), isFalse);
      expect(motion.values, [1.0, 1.0]);
    });
  });

  group('PingPongMotion', () {
    PingPongMotion pingPong({bool repeat = false}) => PingPongMotion(
      TransitionMotion(
        duration: const Duration(milliseconds: 100),
        easing: linear,
      ),
      hold: const Duration(milliseconds: 50),
      rest: const Duration(milliseconds: 50),
      repeat: repeat,
    )..to(1.0);

    test('runs out, holds, returns, rests, then ends at the origin', () {
      final motion = pingPong();
      motion.update(const Duration(milliseconds: 100));
      expect(motion.value, 1.0);
      expect(motion.moving, isTrue);
      motion.update(const Duration(milliseconds: 50));
      expect(motion.value, 1.0);
      motion.update(const Duration(milliseconds: 100));
      expect(motion.value, 0.0);
      expect(motion.update(const Duration(milliseconds: 50)), isFalse);
      expect(motion.value, 0.0);
      expect(motion.moving, isFalse);
    });

    test('repeat cycles back to the destination', () {
      final motion = pingPong(repeat: true);
      motion.update(const Duration(milliseconds: 100));
      motion.update(const Duration(milliseconds: 50));
      motion.update(const Duration(milliseconds: 100));
      motion.update(const Duration(milliseconds: 50));
      expect(motion.moving, isTrue);
      motion.update(const Duration(milliseconds: 50));
      expect(motion.value, 0.5);
    });

    test('set snaps to rest immediately', () {
      final motion = pingPong();
      motion.update(const Duration(milliseconds: 50));
      motion.set(0.75);
      expect(motion.value, 0.75);
      expect(motion.moving, isFalse);
      expect(motion.update(const Duration(milliseconds: 100)), isFalse);
    });
  });
}
