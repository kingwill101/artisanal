import 'package:artisanal/tui.dart'
    show MotionTickMsg, MotionTicker, SpringMotion, TransitionMotion;
import 'package:test/test.dart';

void main() {
  group('MotionTicker', () {
    test('drives a spring to rest and then stops scheduling ticks', () {
      final motion = SpringMotion(value: 0.0);
      final ticker = MotionTicker(motion, fps: 60);

      final first = ticker.to(1.0);
      expect(first, isNotNull);
      expect(motion.moving, isTrue);

      var time = DateTime(2026, 1, 1);
      // The first tick establishes the time origin (zero delta).
      expect(
        ticker.handleTick(
          MotionTickMsg(ticker.id, time, generation: ticker.generation),
        ),
        isNotNull,
      );
      expect(motion.value, 0.0);

      var steps = 0;
      while (motion.moving) {
        time = time.add(const Duration(milliseconds: 16));
        final next = ticker.handleTick(
          MotionTickMsg(ticker.id, time, generation: ticker.generation),
        );
        steps++;
        if (steps > 200) fail('spring did not settle');
        if (motion.moving) {
          expect(next, isNotNull);
        } else {
          expect(next, isNull);
        }
      }

      expect(steps, greaterThan(0));
      expect(motion.value, 1.0);
      expect(motion.moving, isFalse);
      expect(
        ticker.handleTick(
          MotionTickMsg(
            ticker.id,
            time.add(const Duration(milliseconds: 16)),
            generation: ticker.generation,
          ),
        ),
        isNull,
      );
    });

    test('ignores ticks from an older generation after retargeting', () {
      final motion = SpringMotion(value: 0.0);
      final ticker = MotionTicker(motion, fps: 60);
      ticker.to(1.0);
      final oldGeneration = ticker.generation;

      var time = DateTime(2026, 1, 1);
      ticker.handleTick(
        MotionTickMsg(ticker.id, time, generation: oldGeneration),
      );
      time = time.add(const Duration(milliseconds: 16));
      ticker.handleTick(
        MotionTickMsg(ticker.id, time, generation: oldGeneration),
      );
      final valueBeforeRetarget = motion.value;
      expect(valueBeforeRetarget, greaterThan(0.0));

      final cmd = ticker.to(0.0);
      expect(cmd, isNotNull);
      expect(ticker.generation, greaterThan(oldGeneration));

      // A tick from the previous chain must not advance the new motion.
      expect(
        ticker.handleTick(
          MotionTickMsg(
            ticker.id,
            time.add(const Duration(milliseconds: 16)),
            generation: oldGeneration,
          ),
        ),
        isNull,
      );
      expect(motion.value, valueBeforeRetarget);
      expect(motion.target, 0.0);
    });

    test('ignores ticks addressed to another ticker', () {
      final motion = SpringMotion(value: 0.0);
      final ticker = MotionTicker(motion);
      ticker.to(1.0);

      expect(
        ticker.handleTick(
          MotionTickMsg(
            'another-ticker',
            DateTime(2026, 1, 1),
            generation: ticker.generation,
          ),
        ),
        isNull,
      );
      expect(motion.value, 0.0);
    });

    test('start returns null at rest and ticks an already-moving motion', () {
      final atRest = MotionTicker(SpringMotion(value: 2.0));
      expect(atRest.start(), isNull);

      final moving = MotionTicker(SpringMotion(value: 0.0, target: 1.0));
      expect(moving.start(), isNotNull);
    });

    test('returns null when a zero-duration transition snaps to target', () {
      final motion = TransitionMotion(value: 0.0, duration: Duration.zero);
      final ticker = MotionTicker(motion);

      expect(ticker.to(1.0), isNull);
      expect(motion.value, 1.0);
      expect(motion.moving, isFalse);
    });

    test('tick Cmd carries the ticker identity and generation', () async {
      final ticker = MotionTicker(SpringMotion(value: 0.0), fps: 1000);
      final cmd = ticker.to(1.0);
      expect(cmd, isNotNull);

      final msg = await cmd!.execute();
      expect(msg, isA<MotionTickMsg>());
      final tick = msg! as MotionTickMsg;
      expect(tick.motionId, ticker.id);
      expect(tick.generation, ticker.generation);
    });
  });
}
