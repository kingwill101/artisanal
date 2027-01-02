// Builtin Motions — every core Motion type demonstrated side by side.
//
// Each lane is driven by an AnimationController.animateWith(motion) (the
// last lane by an AnimationTimeline.pulse built on PingPongMotion):
//   1 TransitionMotion (linear)
//   2 TransitionMotion (easeInOut)
//   3 SpringMotion (overshoot allowed: upperBound 1.5)
//   4 DelayedMotion wrapping a transition
//   5 SequenceMotion (three transitions in order)
//   6 ParallelMotion (three transitions together)
//   7 PingPongMotion (out / hold / back / rest, repeating)
//   8 AnimationTimeline.pulse (PingPongMotion via a timeline step)
//
// Keys: space replay all, 1-8 replay one lane, r toggle reduced motion
// (MotionScope snaps one-shots and freezes repeats), q quit.
//
// Run with: dart run example/motions/main.dart

import 'package:artisanal/runtime.dart' show Cmd, KeyMsg, Msg, ParallelCmd;
import 'package:artisanal/tui.dart' as tui;
import 'package:artisanal_widgets/widgets.dart' as w;

void main() async {
  await tui.runProgram(
    w.WidgetApp(MotionsDemo()),
    options: [.fullScreen(), .noMouse()],
  );
}

/// Showcase of the builtin core motions.
class MotionsDemo extends w.StatefulWidget {
  MotionsDemo({super.key});

  /// Controller ids, stable for tests that drive manual ticks.
  static const linearId = 'motions-linear';
  static const easeId = 'motions-ease-in-out';
  static const springId = 'motions-spring';
  static const delayedId = 'motions-delayed';
  static const sequenceId = 'motions-sequence';
  static const parallelId = 'motions-parallel';
  static const pingPongId = 'motions-ping-pong';
  static const pulseId = 'motions-timeline-pulse';

  @override
  w.State<MotionsDemo> createState() => MotionsDemoState();
}

/// State for [MotionsDemo]. Public so tests can inspect controllers.
class MotionsDemoState extends w.State<MotionsDemo> with w.AnimationMixin {
  late final w.AnimationController _linear;
  late final w.AnimationController _ease;
  late final w.AnimationController _spring;
  late final w.AnimationController _delayed;
  late final w.AnimationController _sequence;
  late final w.AnimationController _parallel;
  late final w.AnimationController _pingPong;
  late final w.AnimationController _pulse;
  late final w.AnimationTimeline _timeline;

  w.SequenceMotion? _sequenceMotion;
  w.ParallelMotion? _parallelMotion;
  bool _reduced = false;

  /// Whether the reduced-motion toggle is on.
  bool get reduceMotion => _reduced;

  /// The timeline driving the pulse lane.
  w.AnimationTimeline get timeline => _timeline;

  /// Controller for a lane index (1-8).
  w.AnimationController controllerFor(int lane) => switch (lane) {
    1 => _linear,
    2 => _ease,
    3 => _spring,
    4 => _delayed,
    5 => _sequence,
    6 => _parallel,
    7 => _pingPong,
    _ => _pulse,
  };

  static w.TransitionMotion _transition(
    Duration duration, {
    double Function(double)? easing,
  }) =>
      w.TransitionMotion(duration: duration, easing: easing ?? w.linear)
        ..to(1.0);

  Cmd _playLane(int lane) {
    switch (lane) {
      case 1:
        return _linear.animateWith(
          _transition(const Duration(milliseconds: 600)),
        );
      case 2:
        return _ease.animateWith(
          _transition(const Duration(milliseconds: 600), easing: w.easeInOut),
        );
      case 3:
        return _spring.animateWith(w.SpringMotion()..to(1.0));
      case 4:
        return _delayed.animateWith(
          w.DelayedMotion(
            _transition(const Duration(milliseconds: 400)),
            delay: const Duration(milliseconds: 300),
          ),
        );
      case 5:
        final motion = w.SequenceMotion([
          _transition(const Duration(milliseconds: 200)),
          _transition(const Duration(milliseconds: 200)),
          _transition(const Duration(milliseconds: 200)),
        ])..to(1.0);
        _sequenceMotion = motion;
        return _sequence.animateWith(motion);
      case 6:
        final motion = w.ParallelMotion([
          _transition(const Duration(milliseconds: 300)),
          _transition(const Duration(milliseconds: 600)),
          _transition(const Duration(milliseconds: 900)),
        ])..to(1.0);
        _parallelMotion = motion;
        return _parallel.animateWith(motion);
      case 7:
        return _pingPong.animateWith(
          w.PingPongMotion(
            _transition(const Duration(milliseconds: 400)),
            hold: const Duration(milliseconds: 200),
            rest: const Duration(milliseconds: 200),
            repeat: true,
          ),
        );
      default:
        _timeline.reset();
        return _timeline.start() ?? Cmd.none();
    }
  }

  Cmd _playAll() =>
      ParallelCmd([for (var lane = 1; lane <= 8; lane++) _playLane(lane)]);

  @override
  void initState() {
    super.initState();
    void listen(w.AnimationController controller) => controller.addListener(() {
      if (mounted) setState(() {});
    });
    _linear = createAnimationController(id: MotionsDemo.linearId);
    _ease = createAnimationController(id: MotionsDemo.easeId);
    _spring = createAnimationController(
      upperBound: 1.5,
      id: MotionsDemo.springId,
    );
    _delayed = createAnimationController(id: MotionsDemo.delayedId);
    _sequence = createAnimationController(id: MotionsDemo.sequenceId);
    _parallel = createAnimationController(id: MotionsDemo.parallelId);
    _pingPong = createAnimationController(id: MotionsDemo.pingPongId);
    // The pulse lane is driven by the timeline, so its controller is
    // deliberately NOT registered with the mixin (the timeline forwards
    // its ticks itself; registering both would double-process them).
    _pulse =
        w.AnimationController(
          duration: const Duration(milliseconds: 500),
          id: MotionsDemo.pulseId,
        )..addListener(() {
          if (mounted) setState(() {});
        });
    _timeline = w.AnimationTimeline.pulse(
      controller: _pulse,
      hold: const Duration(milliseconds: 200),
      rest: const Duration(milliseconds: 200),
      repeat: true,
    );
    for (final controller in [
      _linear,
      _ease,
      _spring,
      _delayed,
      _sequence,
      _parallel,
      _pingPong,
    ]) {
      listen(controller);
    }
  }

  @override
  Cmd? handleInit() => _playAll();

  @override
  Cmd? handleUpdate(Msg msg) {
    if (msg is w.AnimationTickMsg && msg.controllerId == _pulse.id) {
      return _timeline.handleMessage(msg);
    }
    if (msg is KeyMsg) {
      final char = msg.key.char;
      if (char == 'q') return Cmd.quit();
      if (char == 'r') {
        setState(() => _reduced = !_reduced);
        schedule(_timeline.setMotionPolicy(_reduced) ?? Cmd.none());
        return null;
      }
      if (char == ' ') return _playAll();
      final lane = char == null ? null : int.tryParse(char);
      if (lane != null && lane >= 1 && lane <= 8) return _playLane(lane);
    }
    return super.handleUpdate(msg);
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  static String _bar(double value, [int width = 36]) {
    final filled = (value.clamp(0.0, 1.0) * width).round();
    return '${'█' * filled}${'░' * (width - filled)}';
  }

  static String _fallback(double value) => value.toStringAsFixed(2);

  w.Widget _lane(String label, w.AnimationController controller) {
    return w.Text(
      '${label.padRight(22)} ${_bar(controller.value)} '
      '${_fallback(controller.value)}',
    );
  }

  w.Widget _multiLane(String label, List<double> values) {
    final bars = values.map((v) => _bar(v, 12)).join(' ');
    return w.Text('${label.padRight(22)} $bars');
  }

  @override
  w.Widget build(w.BuildContext context) {
    return w.MotionScope(
      enabled: !_reduced,
      child: w.Column(
        gap: 1,
        children: [
          w.Text('Builtin Motions'),
          w.Text(
            'space replay all · 1-8 replay lane · r reduced motion: '
            '${_reduced ? 'on' : 'off'} · q quit',
          ),
          _lane('1 linear', _linear),
          _lane('2 easeInOut', _ease),
          _lane('3 spring', _spring),
          _lane('4 delayed 300ms', _delayed),
          _multiLane('5 sequence', _sequenceMotion?.values ?? const []),
          _multiLane('6 parallel', _parallelMotion?.values ?? const []),
          _lane('7 ping-pong', _pingPong),
          _lane('8 timeline pulse', _pulse),
        ],
      ),
    );
  }
}
