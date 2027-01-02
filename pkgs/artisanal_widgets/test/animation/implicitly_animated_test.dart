import 'package:artisanal/runtime.dart'
    show Cmd, KeyMsg, Motion, Msg, SpringMotion;
import 'package:artisanal_widgets/widgets.dart'
    show
        AnimatedOpacity,
        AnimatedWidgetBaseState,
        BuildContext,
        Curve,
        Curves,
        ImplicitlyAnimatedWidget,
        MotionScope,
        State,
        StatefulWidget,
        Text,
        Tween,
        TweenVisitor,
        Widget;
import 'package:artisanal_widgets/testing.dart' show ManualClock, WidgetTester;
import 'package:artisanal_widgets/src/widgets/core/element.dart'
    show StatefulElement;
import 'package:test/test.dart';
import 'package:artisanal_widgets/src/widgets/core/element.dart';

void main() {
  group('ImplicitlyAnimatedWidget motion simulations', () {
    test('animates property changes with a spring and settles', () async {
      final tester = WidgetTester(screenWidth: 40, screenHeight: 3);
      try {
        await tester.pumpWidget(
          _ImplicitHost(
            motion: () => SpringMotion(stiffness: 170, damping: 22),
          ),
        );
        expect(tester.view, contains('value:0.000'));

        tester.sendKey('x');
        final state = _probeState(tester);
        expect(state.controller.isAnimating, isTrue);
        expect(tester.view, contains('value:0.000'));

        final clock = ManualClock();
        tester.sendAnimationTick(state.controller.id, clock.now);
        expect(tester.view, contains('value:0.000'));

        var ticks = 0;
        while (state.controller.isAnimating && ticks < 200) {
          tester.advanceAnimation(
            state.controller.id,
            clock,
            delta: const Duration(milliseconds: 16),
          );
          ticks++;
        }

        expect(ticks, greaterThan(0));
        expect(ticks, lessThan(200));
        expect(state.controller.isAnimating, isFalse);
        expect(tester.view, contains('value:1.000'));
      } finally {
        await tester.dispose();
      }
    });

    test('reduced motion snaps implicit changes without ticking', () async {
      final tester = WidgetTester(screenWidth: 40, screenHeight: 3);
      try {
        await tester.pumpWidget(
          MotionScope(
            enabled: false,
            child: _ImplicitHost(motion: () => SpringMotion()),
          ),
        );
        expect(tester.view, contains('value:0.000'));

        tester.sendKey('x');
        final state = _probeState(tester);
        expect(state.controller.disableAnimations, isTrue);
        expect(state.controller.isAnimating, isFalse);
        expect(tester.view, contains('value:1.000'));
      } finally {
        await tester.dispose();
      }
    });

    test('duration mode remains the default when motion is omitted', () async {
      final tester = WidgetTester(screenWidth: 40, screenHeight: 3);
      try {
        await tester.pumpWidget(_ImplicitHost());
        expect(tester.view, contains('value:0.000'));

        tester.sendKey('x');
        final state = _probeState(tester);
        expect(state.controller.isAnimating, isTrue);

        final clock = ManualClock();
        tester.sendAnimationTick(state.controller.id, clock.now);
        tester.advanceAnimation(
          state.controller.id,
          clock,
          delta: const Duration(milliseconds: 100),
        );
        expect(tester.view, contains('value:0.500'));

        tester.advanceAnimation(
          state.controller.id,
          clock,
          delta: const Duration(milliseconds: 100),
        );
        expect(tester.view, contains('value:1.000'));
        expect(state.controller.isAnimating, isFalse);
      } finally {
        await tester.dispose();
      }
    });

    test('multiple tweens animate together', () async {
      final tester = WidgetTester(screenWidth: 40, screenHeight: 3);
      try {
        await tester.pumpWidget(_TwoTweenProbe(width: 10, height: 2));
        expect(tester.view, contains('w:10.0 h:2.0'));

        await tester.pumpWidget(_TwoTweenProbe(width: 30, height: 6));
        final element =
            tester
                    .elementsWhere(
                      (element) =>
                          element is StatefulElement &&
                          element.state is AnimatedWidgetBaseState,
                    )
                    .single
                as StatefulElement;
        final state = element.state as AnimatedWidgetBaseState;
        expect(state.controller.isAnimating, isTrue);

        final clock = ManualClock();
        tester.sendAnimationTick(state.controller.id, clock.now);
        tester.advanceAnimation(
          state.controller.id,
          clock,
          delta: const Duration(milliseconds: 100),
        );
        // Halfway: both properties are midway through their tweens.
        expect(tester.view, contains('w:20.0'));
        expect(tester.view, contains('h:4.0'));
      } finally {
        await tester.dispose();
      }
    });

    test('duration changes sync to the controller', () async {
      final tester = WidgetTester(screenWidth: 40, screenHeight: 3);
      try {
        await tester.pumpWidget(_ImplicitHost());
        expect(
          _probeState(tester).controller.duration,
          const Duration(milliseconds: 200),
        );

        await tester.pumpWidget(
          _ImplicitHost(duration: const Duration(milliseconds: 400)),
        );
        expect(
          _probeState(tester).controller.duration,
          const Duration(milliseconds: 400),
        );
      } finally {
        await tester.dispose();
      }
    });

    test('curve applies to duration-driven changes', () async {
      final tester = WidgetTester(screenWidth: 40, screenHeight: 3);
      try {
        await tester.pumpWidget(_ImplicitHost(curve: Curves.easeInQuad));
        tester.sendKey('x');
        final state = _probeState(tester);
        expect(state.controller.isAnimating, isTrue);

        final clock = ManualClock();
        tester.sendAnimationTick(state.controller.id, clock.now);
        tester.advanceAnimation(
          state.controller.id,
          clock,
          delta: const Duration(milliseconds: 100),
        );
        // Halfway through an ease-in curve the value trails linear (0.500).
        expect(state.controller.value, lessThan(0.4));

        tester.advanceAnimation(
          state.controller.id,
          clock,
          delta: const Duration(milliseconds: 100),
        );
        expect(tester.view, contains('value:1.000'));
      } finally {
        await tester.dispose();
      }
    });

    test(
      'a single property change schedules its own animation ticks',
      () async {
        final tester = WidgetTester(screenWidth: 40, screenHeight: 3);
        try {
          await tester.pumpWidget(_ImplicitHost());
          tester.sendKey('x');

          final deadline = DateTime.now().add(const Duration(seconds: 2));
          while (!tester.view.contains('value:1.000') &&
              DateTime.now().isBefore(deadline)) {
            await Future<void>.delayed(const Duration(milliseconds: 10));
            tester.pump();
          }
          expect(tester.view, contains('value:1.000'));
        } finally {
          await tester.dispose();
        }
      },
    );
    test(
      'AnimatedOpacity animates toward its target and snaps reduced',
      () async {
        final tester = WidgetTester(screenWidth: 20, screenHeight: 5);
        addTearDown(tester.dispose);
        Widget opacityHost(double value) => AnimatedOpacity(
          opacity: value,
          duration: const Duration(milliseconds: 200),
          child: Text('x'),
        );
        await tester.pumpWidget(opacityHost(0.0));
        await tester.pumpWidget(opacityHost(1.0));

        final element =
            tester
                    .elementsWhere(
                      (element) =>
                          element is StatefulElement &&
                          element.state is AnimatedWidgetBaseState,
                    )
                    .single
                as StatefulElement;
        final state = element.state as AnimatedWidgetBaseState;
        expect(state.controller.isAnimating, isTrue);

        final clock = ManualClock();
        tester.sendAnimationTick(state.controller.id, clock.now);
        tester.advanceAnimation(
          state.controller.id,
          clock,
          delta: const Duration(milliseconds: 100),
        );
        expect(state.controller.value, closeTo(0.5, 0.01));

        tester.advanceAnimation(
          state.controller.id,
          clock,
          delta: const Duration(milliseconds: 100),
        );
        expect(state.controller.value, 1.0);
      },
    );

    test('AnimatedOpacity snaps under reduced motion', () async {
      final tester = WidgetTester(screenWidth: 20, screenHeight: 5);
      addTearDown(tester.dispose);
      Widget host(double value) => MotionScope(
        enabled: false,
        child: AnimatedOpacity(
          opacity: value,
          duration: const Duration(seconds: 5),
          child: Text('x'),
        ),
      );
      await tester.pumpWidget(host(0.0));
      await tester.pumpWidget(host(1.0));
      final element =
          tester
                  .elementsWhere(
                    (element) =>
                        element is StatefulElement &&
                        element.state is AnimatedWidgetBaseState,
                  )
                  .single
              as StatefulElement;
      final state = element.state as AnimatedWidgetBaseState;
      expect(state.controller.disableAnimations, isTrue);
      expect(state.controller.value, 1.0);
      expect(state.controller.isAnimating, isFalse);
    });
  });
}

_ImplicitProbeState _probeState(WidgetTester tester) {
  final element =
      tester
              .elementsWhere(
                (element) =>
                    element is StatefulElement &&
                    element.state is _ImplicitProbeState,
              )
              .single
          as StatefulElement;
  return element.state as _ImplicitProbeState;
}

class _ImplicitHost extends StatefulWidget {
  _ImplicitHost({this.motion, this.duration, this.curve});

  final Motion Function()? motion;
  final Duration? duration;
  final Curve? curve;

  @override
  State<_ImplicitHost> createState() => _ImplicitHostState();
}

class _ImplicitHostState extends State<_ImplicitHost> {
  double _target = 0.0;

  @override
  Cmd? handleUpdate(Msg msg) {
    if (msg is KeyMsg) {
      if (msg.key.char == 'x') {
        setState(() => _target = 1.0);
      } else if (msg.key.char == 'y') {
        setState(() => _target = 0.0);
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) => _ImplicitProbe(
    target: _target,
    duration: widget.duration ?? const Duration(milliseconds: 200),
    curve: widget.curve,
    motion: widget.motion,
  );
}

class _ImplicitProbe extends ImplicitlyAnimatedWidget {
  _ImplicitProbe({
    required this.target,
    required super.duration,
    super.curve,
    super.motion,
  });

  final double target;

  @override
  AnimatedWidgetBaseState<_ImplicitProbe> createState() =>
      _ImplicitProbeState();
}

class _TwoTweenProbe extends ImplicitlyAnimatedWidget {
  _TwoTweenProbe({required this.width, required this.height})
    : super(duration: const Duration(milliseconds: 200));

  final double width;
  final double height;

  @override
  AnimatedWidgetBaseState<_TwoTweenProbe> createState() =>
      _TwoTweenProbeState();
}

class _TwoTweenProbeState extends AnimatedWidgetBaseState<_TwoTweenProbe> {
  Tween<double>? _widthTween;
  Tween<double>? _heightTween;

  @override
  void forEachTween(TweenVisitor visitor) {
    _widthTween = visitor(
      _widthTween,
      widget.width,
      (value) => Tween<double>(begin: value as double, end: value),
    ) as Tween<double>?;
    _heightTween = visitor(
      _heightTween,
      widget.height,
      (value) => Tween<double>(begin: value as double, end: value),
    ) as Tween<double>?;
  }

  @override
  Widget build(BuildContext context) {
    final wv = _widthTween?.evaluate(controller) ?? widget.width;
    final hv = _heightTween?.evaluate(controller) ?? widget.height;
    return Text('w:${wv.toStringAsFixed(1)} h:${hv.toStringAsFixed(1)}');
  }
}

class _ImplicitProbeState extends AnimatedWidgetBaseState<_ImplicitProbe> {
  Tween<double>? _value;

  @override
  void forEachTween(TweenVisitor visitor) {
    _value = visitor(
      _value,
      widget.target,
      (value) => Tween<double>(begin: value as double, end: value),
    ) as Tween<double>?;
  }

  @override
  Widget build(BuildContext context) {
    final value = _value?.evaluate(controller) ?? widget.target;
    return Text('value:${value.toStringAsFixed(3)}');
  }
}
