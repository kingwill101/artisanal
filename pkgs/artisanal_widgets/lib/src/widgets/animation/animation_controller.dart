import 'package:artisanal/runtime.dart' show Cmd, Motion;

import 'package:listen/listen.dart';

import 'animation.dart';
import 'animation_tick.dart';
import 'curves.dart';

/// A TEA-native animation controller.
///
/// Unlike Flutter's `AnimationController` which relies on `SchedulerBinding`
/// and `Ticker` for frame scheduling, this controller integrates with the
/// TEA (The Elm Architecture) message loop used by artisanal.
///
/// ## How it works
///
/// 1. Calling [forward], [reverse], [animateTo], or [repeat] returns a [Cmd]
///    that schedules the first animation frame tick via `Cmd.tick`.
/// 2. When the tick fires, the TEA loop delivers an [AnimationTickMsg] to
///    `State.handleUpdate` (or [AnimationMixin] handles it automatically).
/// 3. The handler calls [processTick] with the message's timestamp.
/// 4. [processTick] updates [value] and [status], notifies listeners, and
///    returns another [Cmd] to schedule the next tick — or `null` if done.
/// 5. The animation self-terminates by not returning a [Cmd] when complete.
///
/// For physics-driven motion such as springs, pass a core `Motion`
/// (`SpringMotion` or `TransitionMotion`) to [animateWith]. The controller
/// then advances the simulation by the elapsed time between ticks instead of
/// interpolating a fixed duration.
///
/// ## Usage
///
/// ```dart
/// class _MyState extends State<MyWidget> with AnimationMixin {
///   late AnimationController _controller;
///
///   @override
///   void initState() {
///     super.initState();
///     _controller = createAnimationController(
///       duration: const Duration(milliseconds: 300),
///     );
///     _controller.addListener(() => setState(() {}));
///   }
///
///   @override
///   Cmd? handleInit() => _controller.forward();
///
///   @override
///   Widget build(BuildContext context) {
///     return Opacity(opacity: _controller.value, child: widget.child);
///   }
/// }
/// ```
class AnimationController extends Animation<double> with ChangeNotifier {
  /// Creates an animation controller.
  ///
  /// - [value]: initial value. Defaults to [lowerBound].
  /// - [duration]: the length of this animation when going forward.
  /// - [reverseDuration]: the length of this animation when going in reverse.
  ///   Defaults to [duration] when null.
  /// - [lowerBound] / [upperBound]: the range of values this animation spans.
  /// - [fps]: target frame rate for animation ticks. Higher values produce
  ///   smoother animation at the cost of more TEA messages.
  /// - [id]: an identity object used to match [AnimationTickMsg]s to this
  ///   controller. Auto-generated if not provided.
  AnimationController({
    double? value,
    this.duration,
    this.reverseDuration,
    this.lowerBound = 0.0,
    this.upperBound = 1.0,
    this.fps = 30,
    Object? id,
  }) : _id = id ?? Object() {
    _value = value ?? lowerBound;
    _status = AnimationStatus.dismissed;
  }

  // ── Identity ──────────────────────────────────────────────────────────────

  final Object _id;

  bool _disableAnimations = false;
  int _tickGeneration = 0;

  /// The unique identity of this controller, used to match tick messages.
  Object get id => _id;

  /// Whether transitions complete immediately and repeating motion stops.
  bool get disableAnimations => _disableAnimations;

  @override
  bool get isAnimating => _suspendedRepeat == null && super.isAnimating;

  /// Applies a reduced-motion policy and returns a command to resume a
  /// suspended repeating animation when motion is restored.
  Cmd? setMotionPolicy(bool disableAnimations) {
    if (_disableAnimations == disableAnimations) return null;
    _invalidatePendingTicks();
    _disableAnimations = disableAnimations;
    if (disableAnimations) {
      if (_repeating) {
        final repeat = _repeatSettings!;
        _suspendedRepeat = (
          min: repeat.min,
          max: repeat.max,
          reverse: repeat.reverse,
          period: repeat.period,
          curve: repeat.curve,
          target: _targetValue,
          direction: _status,
        );
        _repeatSettings = null;
        _repeating = false;
        _resumeRepeatPending = false;
        notifyListeners();
      } else if (isAnimating) {
        _simulation?.set(_targetValue);
        _clearSimulation();
        _value = _targetValue;
        _completeAnimation();
      }
      return null;
    }

    final repeat = _suspendedRepeat;
    _suspendedRepeat = null;
    if (repeat == null) return null;
    if (repeat.period != null) duration = repeat.period;
    _repeatSettings = (
      min: repeat.min,
      max: repeat.max,
      reverse: repeat.reverse,
      period: repeat.period,
      curve: repeat.curve,
    );
    _startValue = _value;
    _targetValue = repeat.target;
    _curve = repeat.curve;
    _startTime = null;
    _reverseOnRepeat = repeat.reverse;
    _repeating = true;
    _resumeRepeatPending = true;
    _status = repeat.direction;
    _notifyStatusListeners();
    notifyListeners();
    return _scheduleTick();
  }

  // ── Configuration ─────────────────────────────────────────────────────────

  /// The lowest value this animation can have.
  final double lowerBound;

  /// The highest value this animation can have.
  final double upperBound;

  /// The length of time this animation should last when going forward.
  Duration? duration;

  /// The length of time this animation should last when going in reverse.
  ///
  /// If null, [duration] is used instead.
  Duration? reverseDuration;

  /// Target frame rate for animation ticks (frames per second).
  final int fps;

  /// The duration between consecutive animation frames.
  Duration get _frameDuration =>
      Duration(microseconds: (1000000 / fps).round());

  // ── State ─────────────────────────────────────────────────────────────────

  double _value = 0.0;
  AnimationStatus _status = AnimationStatus.dismissed;
  final List<AnimationStatusListener> _statusListeners = [];

  DateTime? _startTime;
  double _startValue = 0.0;
  double _targetValue = 1.0;
  Curve _curve = Curves.linear;
  bool _repeating = false;
  bool _reverseOnRepeat = false;
  ({double min, double max, bool reverse, Duration? period, Curve curve})?
  _repeatSettings;
  ({
    double min,
    double max,
    bool reverse,
    Duration? period,
    Curve curve,
    double target,
    AnimationStatus direction,
  })?
  _suspendedRepeat;
  bool _resumeRepeatPending = false;
  Motion? _simulation;
  DateTime? _simulationLastTime;

  @override
  double get value => _value;

  @override
  AnimationStatus get status => _status;

  @override
  void addStatusListener(AnimationStatusListener listener) =>
      _statusListeners.add(listener);

  @override
  void removeStatusListener(AnimationStatusListener listener) =>
      _statusListeners.remove(listener);

  // ── API: Start / Stop ─────────────────────────────────────────────────────

  /// Starts animating forward (toward [upperBound]).
  ///
  /// Returns a [Cmd] that schedules the first animation frame tick.
  /// The hosting State must return this Cmd from `handleInit` or
  /// `handleUpdate`.
  ///
  /// If [from] is provided the controller jumps to that value before
  /// animating. The optional [curve] defaults to [Curves.linear].
  ///
  /// When [duration] is `null` or `Duration.zero`, the animation completes
  /// synchronously and [processTick] is not required.
  Cmd forward({double? from, Curve curve = Curves.linear}) {
    _invalidatePendingTicks();
    _clearSimulation();
    if (from != null) _value = from.clamp(lowerBound, upperBound);
    _targetValue = upperBound;
    _startValue = _value;
    _curve = curve;
    _status = AnimationStatus.forward;
    _startTime = null;
    _repeating = false;
    _repeatSettings = null;
    _suspendedRepeat = null;
    _resumeRepeatPending = false;
    _notifyStatusListeners();
    if (_disableAnimations || duration == null || duration == Duration.zero) {
      _value = _targetValue;
      _completeAnimation();
      return Cmd.none();
    }
    return _scheduleTick();
  }

  /// Starts animating backward (toward [lowerBound]).
  ///
  /// Returns a [Cmd] that schedules the first animation frame tick.
  ///
  /// When [reverseDuration] (or [duration]) is `null` or `Duration.zero`,
  /// the animation completes synchronously and [processTick] is not required.
  Cmd reverse({double? from, Curve curve = Curves.linear}) {
    _invalidatePendingTicks();
    _clearSimulation();
    if (from != null) _value = from.clamp(lowerBound, upperBound);
    _targetValue = lowerBound;
    _startValue = _value;
    _curve = curve;
    _status = AnimationStatus.reverse;
    _startTime = null;
    _repeating = false;
    _repeatSettings = null;
    _suspendedRepeat = null;
    _resumeRepeatPending = false;
    _notifyStatusListeners();
    final activeDuration = _activeDuration;
    if (_disableAnimations ||
        activeDuration == null ||
        activeDuration == Duration.zero) {
      _value = _targetValue;
      _completeAnimation();
      return Cmd.none();
    }
    return _scheduleTick();
  }

  /// Animates to [target] with optional [duration] and [curve] overrides.
  ///
  /// Returns a [Cmd] that schedules the first animation frame tick.
  Cmd animateTo(
    double target, {
    Duration? duration,
    Curve curve = Curves.linear,
  }) {
    _invalidatePendingTicks();
    _clearSimulation();
    _targetValue = target.clamp(lowerBound, upperBound);
    _startValue = _value;
    _curve = curve;
    if (duration != null) this.duration = duration;
    _status = target >= _value
        ? AnimationStatus.forward
        : AnimationStatus.reverse;
    _startTime = null;
    _repeating = false;
    _repeatSettings = null;
    _suspendedRepeat = null;
    _resumeRepeatPending = false;
    _notifyStatusListeners();
    if (_disableAnimations) {
      _value = _targetValue;
      _completeAnimation();
      return Cmd.none();
    }
    return _scheduleTick();
  }

  /// Animates backward to [target] with optional [duration] and [curve]
  /// overrides.
  ///
  /// This is the reverse counterpart of [animateTo]. Returns a [Cmd] that
  /// schedules the first animation frame tick.
  Cmd animateBack(
    double target, {
    Duration? duration,
    Curve curve = Curves.linear,
  }) {
    _invalidatePendingTicks();
    _clearSimulation();
    _targetValue = target.clamp(lowerBound, upperBound);
    _startValue = _value;
    _curve = curve;
    if (duration != null) {
      reverseDuration = duration;
    }
    _status = target <= _value
        ? AnimationStatus.reverse
        : AnimationStatus.forward;
    _startTime = null;
    _repeating = false;
    _repeatSettings = null;
    _suspendedRepeat = null;
    _resumeRepeatPending = false;
    _notifyStatusListeners();
    if (_disableAnimations) {
      _value = _targetValue;
      _completeAnimation();
      return Cmd.none();
    }
    return _scheduleTick();
  }

  /// Drives this controller from a [Motion] simulation.
  ///
  /// The controller adopts [motion]'s current value and target, then advances
  /// the simulation on each frame tick using the time elapsed since the
  /// previous tick. The simulation target is clamped to [lowerBound] and
  /// [upperBound] (a clamped target is reported back through `motion.to`).
  ///
  /// The first tick delivered by [processTick] establishes the time origin
  /// (zero delta), matching the duration-based playback methods. While the
  /// simulation reports `moving`, another tick is scheduled at [fps]. When it
  /// settles, the controller value follows the simulation's final value and
  /// the animation completes.
  ///
  /// When animations are disabled (`setMotionPolicy(true)` or reduced motion),
  /// the simulation snaps to its target and completes immediately. Calling
  /// [forward], [reverse], [animateTo], [animateBack], [repeat], [stop], or
  /// [reset] ends the simulation.
  ///
  /// Returns a [Cmd] that schedules the first frame tick, or [Cmd.none] when
  /// the simulation is already at rest or animations are disabled.
  Cmd animateWith(Motion motion) {
    _invalidatePendingTicks();
    _clearSimulation();
    _repeating = false;
    _repeatSettings = null;
    _suspendedRepeat = null;
    _resumeRepeatPending = false;
    _startTime = null;

    final clampedTarget = motion.target.clamp(lowerBound, upperBound);
    if (clampedTarget != motion.target) {
      motion.to(clampedTarget);
    }

    final previousValue = _value;
    _value = motion.value;
    _targetValue = clampedTarget;
    _status = _targetValue >= _value
        ? AnimationStatus.forward
        : AnimationStatus.reverse;
    _notifyStatusListeners();

    if (_disableAnimations) {
      motion.set(_targetValue);
      _value = motion.value;
      _completeAnimation();
      return Cmd.none();
    }
    if (!motion.moving) {
      _completeAnimation();
      return Cmd.none();
    }

    _simulation = motion;
    _simulationLastTime = null;
    if (_value != previousValue) notifyListeners();
    return _scheduleTick();
  }

  /// Repeats the animation indefinitely between [min] and [max].
  ///
  /// If [reverse] is true, alternates direction each cycle (ping-pong).
  /// Otherwise the value jumps back to [min] at the end of each cycle.
  ///
  /// Returns a [Cmd] that schedules the first animation frame tick.
  Cmd repeat({
    double? min,
    double? max,
    bool reverse = false,
    Duration? period,
    Curve curve = Curves.linear,
  }) {
    _invalidatePendingTicks();
    _clearSimulation();
    final lo = min ?? lowerBound;
    final hi = max ?? upperBound;
    if (period != null) duration = period;
    final request = (
      min: lo,
      max: hi,
      reverse: reverse,
      period: period,
      curve: curve,
    );
    _value = lo;
    _startValue = lo;
    _targetValue = hi;
    _curve = curve;
    _startTime = null;
    _reverseOnRepeat = reverse;
    _resumeRepeatPending = false;
    if (_disableAnimations) {
      _repeatSettings = null;
      _suspendedRepeat = (
        min: lo,
        max: hi,
        reverse: reverse,
        period: period,
        curve: curve,
        target: hi,
        direction: AnimationStatus.forward,
      );
      _targetValue = hi;
      _repeating = false;
      _status = AnimationStatus.dismissed;
      notifyListeners();
      _notifyStatusListeners();
      return Cmd.none();
    }
    _repeatSettings = request;
    _suspendedRepeat = null;
    _status = AnimationStatus.forward;
    _repeating = true;
    _notifyStatusListeners();
    return _scheduleTick();
  }

  /// Stops the animation at its current value.
  ///
  /// After calling stop, [processTick] becomes a no-op and the next
  /// [AnimationTickMsg] will not schedule another tick — the animation
  /// self-terminates.
  ///
  /// If [canceled] is false (the default), the status is set to
  /// [AnimationStatus.completed] or [AnimationStatus.dismissed] depending
  /// on the current value. If [canceled] is true the status is set based on
  /// the most recent direction.
  void stop({bool canceled = false}) {
    _invalidatePendingTicks();
    _clearSimulation();
    _repeating = false;
    if (!isAnimating) {
      final suspended = _suspendedRepeat;
      _repeatSettings = null;
      _suspendedRepeat = null;
      _resumeRepeatPending = false;
      if (suspended != null) {
        _status = canceled
            ? suspended.direction == AnimationStatus.forward
                  ? AnimationStatus.dismissed
                  : AnimationStatus.completed
            : _value >= upperBound
            ? AnimationStatus.completed
            : AnimationStatus.dismissed;
        _notifyStatusListeners();
      }
      return;
    }
    _repeatSettings = null;
    _suspendedRepeat = null;
    _resumeRepeatPending = false;
    if (canceled) {
      _status = _status == AnimationStatus.forward
          ? AnimationStatus.dismissed
          : AnimationStatus.completed;
    } else {
      _status = _value >= upperBound
          ? AnimationStatus.completed
          : AnimationStatus.dismissed;
    }
    _notifyStatusListeners();
  }

  /// Resets the animation to [lowerBound] with [AnimationStatus.dismissed].
  void reset() {
    _invalidatePendingTicks();
    _clearSimulation();
    _value = lowerBound;
    _status = AnimationStatus.dismissed;
    _startTime = null;
    _repeating = false;
    _repeatSettings = null;
    _suspendedRepeat = null;
    _resumeRepeatPending = false;
    notifyListeners();
    _notifyStatusListeners();
  }

  /// Releases resources held by this controller.
  ///
  /// After calling dispose the controller must not be used.
  @override
  void dispose() {
    _invalidatePendingTicks();
    _clearSimulation();
    // Clear value listeners first via super.dispose() so a failed dispose
    // (e.g. dispose() called from a value listener during notifyListeners(),
    // which package:listen rejects) leaves _statusListeners intact.
    super.dispose(); // ChangeNotifier.dispose clears value listeners
    _statusListeners.clear();
  }

  // ── API: Process Frame Ticks ──────────────────────────────────────────────

  /// Processes a frame tick. Call this from `handleUpdate` when an
  /// [AnimationTickMsg] with a matching `controllerId` is received.
  ///
  /// Returns a [Cmd] to schedule the next tick if the animation is still
  /// running, or `null` if the animation has completed (or was stopped).
  Cmd? processTick(DateTime now, {int? generation}) {
    if (generation != null && generation != _tickGeneration) return null;
    if (!isAnimating) return null;

    final simulation = _simulation;
    if (simulation != null) {
      final last = _simulationLastTime;
      var dt = last == null ? Duration.zero : now.difference(last);
      if (dt.isNegative) dt = Duration.zero;
      _simulationLastTime = now;
      final stillMoving = simulation.update(dt);
      _value = simulation.value;
      if (!stillMoving) {
        _clearSimulation();
        _completeAnimation();
        return null;
      }
      notifyListeners();
      return _scheduleTick();
    }

    // Record the start time on the very first tick.
    _startTime ??= now;
    final elapsed = now.difference(_startTime!);
    final totalDuration = _activeDuration;

    // Zero or null duration → jump to target immediately.
    if (totalDuration == null || totalDuration == Duration.zero) {
      _value = _targetValue;
      _completeAnimation();
      return null;
    }

    // Compute normalized time progress [0.0, 1.0].
    final t = (elapsed.inMicroseconds / totalDuration.inMicroseconds).clamp(
      0.0,
      1.0,
    );

    // Apply curve and interpolate.
    final curvedT = _curve.transform(t);
    _value = _startValue + (_targetValue - _startValue) * curvedT;

    if (t >= 1.0) {
      // Animation segment is complete.
      _value = _targetValue;

      if (_repeating) {
        return _handleRepeatCycle();
      }

      _completeAnimation();
      return null;
    }

    // Still animating — notify and schedule next tick.
    notifyListeners();
    return _scheduleTick();
  }

  // ── Internals ─────────────────────────────────────────────────────────────

  /// Returns the active duration based on the current direction.
  Duration? get _activeDuration {
    if (_status == AnimationStatus.reverse && reverseDuration != null) {
      return reverseDuration;
    }
    return duration;
  }

  /// Marks the current animation segment as complete and notifies listeners.
  void _completeAnimation() {
    _status = _targetValue >= upperBound
        ? AnimationStatus.completed
        : AnimationStatus.dismissed;
    notifyListeners();
    _notifyStatusListeners();
  }

  /// Handles the transition between repeat cycles.
  ///
  /// If [_reverseOnRepeat] is true, swaps direction (ping-pong). Otherwise
  /// jumps back to [_startValue] for another forward cycle.
  ///
  /// Returns a [Cmd] to schedule the next tick.
  Cmd? _handleRepeatCycle() {
    if (_resumeRepeatPending) {
      _resumeRepeatPending = false;
      final repeat = _repeatSettings!;
      if (_reverseOnRepeat) {
        _startValue = _targetValue;
        _targetValue = _targetValue == repeat.max ? repeat.min : repeat.max;
        _status = _status == AnimationStatus.forward
            ? AnimationStatus.reverse
            : AnimationStatus.forward;
      } else {
        _value = repeat.min;
        _startValue = repeat.min;
        _targetValue = repeat.max;
        _status = AnimationStatus.forward;
      }
      _startTime = null;
      notifyListeners();
      _notifyStatusListeners();
      return _scheduleTick();
    }
    if (_reverseOnRepeat) {
      // Swap direction.
      final tmp = _startValue;
      _startValue = _targetValue;
      _targetValue = tmp;
      _status = _status == AnimationStatus.forward
          ? AnimationStatus.reverse
          : AnimationStatus.forward;
    } else {
      // Jump back to start for another forward cycle.
      _value = _startValue;
    }
    _startTime = null; // Reset for next cycle.
    notifyListeners();
    _notifyStatusListeners();
    return _scheduleTick();
  }

  void _invalidatePendingTicks() {
    _tickGeneration++;
  }

  void _clearSimulation() {
    _simulation = null;
    _simulationLastTime = null;
  }

  /// Creates a [Cmd.tick] that will produce an [AnimationTickMsg] after
  /// one frame duration.
  Cmd _scheduleTick() {
    final generation = _tickGeneration;
    return Cmd.tick(
      _frameDuration,
      (time) => AnimationTickMsg(_id, time, generation: generation),
    );
  }

  AnimationStatus? _lastReportedStatus;

  /// Notifies status listeners only when the status actually changes.
  void _notifyStatusListeners() {
    if (_status == _lastReportedStatus) return;
    _lastReportedStatus = _status;
    for (final listener in List<AnimationStatusListener>.of(_statusListeners)) {
      listener(_status);
    }
  }

  @override
  String toString() =>
      'AnimationController#${_id.hashCode}'
      '(value: ${_value.toStringAsFixed(3)}, status: $_status)';
}
