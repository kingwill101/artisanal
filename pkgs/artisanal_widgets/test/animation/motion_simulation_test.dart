import 'package:artisanal/runtime.dart' show Cmd;
import 'package:artisanal_widgets/testing.dart' show ManualClock, WidgetTester;
import 'package:artisanal_widgets/widgets.dart';
import 'package:test/test.dart';

void main() {
  group('AnimationController.animateWith', () {
    test('advances a SpringMotion simulation and completes at rest', () {
      final motion = SpringMotion(value: 0.0);
      final controller = AnimationController(fps: 60);
      addTearDown(controller.dispose);
      var notifications = 0;
      controller.addListener(() => notifications++);

      final cmd = controller.animateWith(motion..to(1.0));
      expect(cmd, isA<Cmd>());
      expect(controller.value, 0.0);
      expect(controller.status, AnimationStatus.forward);
      expect(controller.isAnimating, isTrue);

      final start = DateTime(2026, 1, 1);
      expect(controller.processTick(start), isNotNull);
      // The first tick establishes the time origin (zero dt).
      expect(controller.value, 0.0);

      var now = start;
      var steps = 0;
      while (controller.isAnimating) {
        now = now.add(const Duration(milliseconds: 16));
        final next = controller.processTick(now);
        steps++;
        if (steps > 200) fail('spring animation did not settle');
        if (controller.isAnimating) {
          expect(next, isNotNull);
        } else {
          expect(next, isNull);
        }
      }

      expect(steps, greaterThan(0));
      expect(controller.value, 1.0);
      expect(controller.status, AnimationStatus.completed);
      expect(notifications, greaterThan(0));
      expect(
        controller.processTick(now.add(const Duration(milliseconds: 16))),
        isNull,
      );
    });

    test('drives a TransitionMotion over its duration', () {
      final motion = TransitionMotion(
        value: 0.0,
        duration: const Duration(milliseconds: 100),
        easing: linear,
      )..to(1.0);
      final controller = AnimationController();
      addTearDown(controller.dispose);

      expect(controller.animateWith(motion), isA<Cmd>());

      final start = DateTime(2026, 1, 1);
      expect(controller.processTick(start), isNotNull);
      expect(controller.value, 0.0);

      expect(
        controller.processTick(start.add(const Duration(milliseconds: 50))),
        isNotNull,
      );
      expect(controller.value, closeTo(0.5, 1e-9));
      expect(controller.isAnimating, isTrue);

      expect(
        controller.processTick(start.add(const Duration(milliseconds: 100))),
        isNull,
      );
      expect(controller.value, 1.0);
      expect(controller.status, AnimationStatus.completed);
      expect(controller.isAnimating, isFalse);
    });

    test('honors reduced motion by snapping simulations to target', () {
      final motion = SpringMotion(value: 0.0)..to(1.0);
      final controller = AnimationController();
      addTearDown(controller.dispose);
      controller.setMotionPolicy(true);

      expect(controller.animateWith(motion), isA<Cmd>());
      expect(controller.value, 1.0);
      expect(controller.isAnimating, isFalse);
      expect(controller.status, AnimationStatus.completed);
      expect(motion.value, 1.0);
      expect(motion.moving, isFalse);
    });

    test('snaps an active simulation when motion is disabled mid-run', () {
      final motion = SpringMotion(value: 0.0)..to(1.0);
      final controller = AnimationController(fps: 60);
      addTearDown(controller.dispose);
      controller.animateWith(motion);

      final start = DateTime(2026, 1, 1);
      controller.processTick(start);
      controller.processTick(start.add(const Duration(milliseconds: 32)));
      expect(controller.value, greaterThan(0.0));
      expect(controller.value, lessThan(1.0));
      expect(controller.isAnimating, isTrue);

      controller.setMotionPolicy(true);
      expect(controller.value, 1.0);
      expect(motion.value, 1.0);
      expect(controller.isAnimating, isFalse);
      expect(controller.status, AnimationStatus.completed);
      expect(
        controller.processTick(start.add(const Duration(milliseconds: 48))),
        isNull,
      );
    });

    test('stop ends the simulation without advancing it further', () {
      final motion = SpringMotion(value: 0.0)..to(1.0);
      final controller = AnimationController(fps: 60);
      addTearDown(controller.dispose);
      controller.animateWith(motion);

      final start = DateTime(2026, 1, 1);
      controller.processTick(start);
      controller.processTick(start.add(const Duration(milliseconds: 32)));
      final stoppedAt = controller.value;
      expect(stoppedAt, greaterThan(0.0));

      controller.stop();
      expect(controller.isAnimating, isFalse);
      expect(
        controller.processTick(start.add(const Duration(milliseconds: 48))),
        isNull,
      );
      expect(controller.value, stoppedAt);
      expect(motion.value, stoppedAt);
    });

    test('duration-based playback replaces the simulation', () {
      final motion = SpringMotion(value: 0.0)..to(1.0);
      final controller = AnimationController(
        duration: const Duration(milliseconds: 100),
        fps: 60,
      );
      addTearDown(controller.dispose);
      controller.animateWith(motion);

      final start = DateTime(2026, 1, 1);
      controller.processTick(start);
      controller.processTick(start.add(const Duration(milliseconds: 16)));
      final valueAtSwitch = controller.value;
      expect(valueAtSwitch, greaterThan(0.0));

      controller.animateTo(0.0);
      final t1 = start.add(const Duration(milliseconds: 32));
      expect(controller.processTick(t1), isNotNull);
      expect(controller.value, valueAtSwitch);
      expect(
        controller.processTick(t1.add(const Duration(milliseconds: 50))),
        isNotNull,
      );
      expect(controller.value, closeTo(valueAtSwitch * 0.5, 1e-9));
      expect(motion.value, valueAtSwitch);
    });

    test('clamps the simulation target to controller bounds', () {
      final motion = SpringMotion(value: 1.0)..to(3.0);
      final controller = AnimationController(lowerBound: 0.0, upperBound: 2.0);
      addTearDown(controller.dispose);

      controller.animateWith(motion);
      expect(controller.value, 1.0);
      expect(motion.target, 2.0);
      expect(controller.status, AnimationStatus.forward);
    });
  });

  test('animateWith drives a spring-animated widget to rest', () async {
    final tester = WidgetTester(screenWidth: 40, screenHeight: 3);
    final clock = ManualClock();
    try {
      await tester.pumpWidget(_SpringMotionWidget());
      expect(tester.view, contains('value:0.000 moving'));

      tester.sendAnimationTick(
        _SpringMotionWidgetState.controllerId,
        clock.now,
      );
      expect(tester.view, contains('value:0.000 moving'));

      var ticks = 0;
      while (ticks < 120 && !tester.view.contains('rest')) {
        tester.advanceAnimation(
          _SpringMotionWidgetState.controllerId,
          clock,
          delta: const Duration(milliseconds: 16),
        );
        ticks++;
      }

      expect(ticks, greaterThan(0));
      expect(ticks, lessThan(120));
      expect(tester.view, contains('value:1.000 rest'));
    } finally {
      await tester.dispose();
    }
  });
}

class _SpringMotionWidget extends StatefulWidget {
  _SpringMotionWidget();

  @override
  State<_SpringMotionWidget> createState() => _SpringMotionWidgetState();
}

class _SpringMotionWidgetState extends State<_SpringMotionWidget>
    with AnimationMixin {
  static const controllerId = 'spring-motion-widget';

  late final AnimationController _controller;
  late final SpringMotion _motion;

  @override
  void initState() {
    super.initState();
    _controller = createAnimationController(fps: 60, id: controllerId);
    _motion = SpringMotion(value: 0.0);
    _controller.addListener(() => setState(() {}));
  }

  @override
  Cmd? handleInit() {
    _motion.to(1.0);
    return _controller.animateWith(_motion);
  }

  @override
  Widget build(BuildContext context) => Text(
    'value:${_controller.value.toStringAsFixed(3)} '
    '${_controller.isAnimating ? 'moving' : 'rest'}',
  );
}
