/// Clock-free motion primitives shared across Artisanal: damped springs,
/// timed transitions, and the cubic easings they use.
///
/// Motion objects are small stateful simulations. They never read the clock;
/// callers advance them with an explicit [Duration] via [Motion.update],
/// typically from a frame tick. This keeps motion deterministic in tests and
/// usable from both Bubble Tea models and the widget framework.
///
/// ```dart
/// final spring = SpringMotion(value: 0)..to(1);
/// while (spring.update(const Duration(milliseconds: 16))) {}
/// ```
///
/// {@category TUI}
library;

import 'dart:math' as math;

import 'harmonica.dart';

/// The integration sub-step used by [SpringMotion].
///
/// Each [SpringMotion.update] splits its frame delta into chunks of at most
/// this size before integrating, keeping the simulation stable across frame
/// rates.
const Duration springSubstep = Duration(milliseconds: 4);

/// The largest frame delta a [SpringMotion] simulates in one update.
///
/// Longer stalls (debugger pause, backgrounded terminal) are clamped to this
/// duration so a spring catches up gradually instead of jumping or exploding.
const Duration springMaxCatchUp = Duration(milliseconds: 64);

/// The identity easing (`p`).
///
/// Intended for `p` in `[0, 1]`.
double linear(double p) => p;

/// Cubic ease-in: `p^3`.
///
/// Intended for `p` in `[0, 1]`.
double easeIn(double p) => p * p * p;

/// Cubic ease-out: `1 - (1 - p)^3`.
///
/// Intended for `p` in `[0, 1]`.
double easeOut(double p) {
  final inverse = 1.0 - p;
  return 1.0 - inverse * inverse * inverse;
}

/// Cubic ease-in-out: accelerates until the midpoint, then decelerates.
///
/// Intended for `p` in `[0, 1]`.
double easeInOut(double p) {
  if (p < 0.5) return 4.0 * p * p * p;
  final inverse = -2.0 * p + 2.0;
  return 1.0 - (inverse * inverse * inverse) / 2.0;
}

/// A stateful, clock-free value simulation advanced by explicit time steps.
///
/// Implemented by [SpringMotion], [TransitionMotion], [DelayedMotion],
/// [SequenceMotion], [ParallelMotion], and [PingPongMotion]. The widget
/// framework's `AnimationController.animateWith` consumes any [Motion].
abstract interface class Motion {
  /// The current simulated value.
  double get value;

  /// The value the simulation is moving toward (or resting at).
  double get target;

  /// Whether the simulation still has work to do.
  bool get moving;

  /// Retargets the simulation to [target].
  ///
  /// Implementations preserve their character: a spring keeps its current
  /// velocity, while a transition restarts from its current [value].
  void to(double target);

  /// Snaps to [value] at rest (`target == value`, zero velocity).
  void set(double value);

  /// Advances the simulation by [dt] and returns whether it is still [moving].
  bool update(Duration dt);
}

/// A stateful damped spring simulation.
///
/// The simulation follows a mass-spring-damper:
/// `m x'' + c x' + k (x - target) = 0`, using [stiffness] (`k`), [damping]
/// (`c`), and [mass] (`m`). It delegates integration to the existing
/// [harmonica.Spring] parity integrator, converting parameters as
/// `ω = sqrt(stiffness / mass)` (radians/second) and
/// `ζ = damping / (2 * sqrt(stiffness * mass))` (damping ratio). That is the
/// same physical system solved analytically over each sub-step rather than
/// with explicit Euler, so it reuses the proven integrator while keeping the
/// same dt handling.
///
/// Each [update] simulates at most [springMaxCatchUp] and splits the delta
/// into sub-steps of [springSubstep]. When both velocity and remaining error
/// fall below [precision], the spring snaps to [target], zeroes velocity, and
/// stops ([moving] becomes false).
class SpringMotion implements Motion {
  /// Creates a spring at [value] (with optional [target] and [velocity]).
  ///
  /// Defaults match a slightly under-damped spring: stiffness `170`, damping
  /// `26`, mass `1`, settle [precision] `0.01`. When [target] differs from
  /// [value] (or [velocity] is non-zero) the spring starts moving.
  SpringMotion({
    double value = 0.0,
    double? target,
    double velocity = 0.0,
    this.stiffness = 170.0,
    this.damping = 26.0,
    this.mass = 1.0,
    this.precision = 0.01,
  }) : assert(mass > 0, 'mass must be positive'),
       assert(stiffness > 0, 'stiffness must be positive'),
       assert(damping >= 0, 'damping must not be negative'),
       assert(precision > 0, 'precision must be positive'),
       _value = value,
       _target = target ?? value,
       _velocity = velocity,
       _moving = velocity != 0.0 || (target ?? value) != value,
       _omega = math.sqrt(stiffness / mass),
       _zeta = damping / (2 * math.sqrt(stiffness * mass));

  /// Spring stiffness (`k`).
  final double stiffness;

  /// Damping coefficient (`c`).
  final double damping;

  /// Inertial mass (`m`).
  final double mass;

  /// Settle threshold applied to both velocity and distance to [target].
  final double precision;

  final double _omega;
  final double _zeta;
  double _value;
  double _target;
  double _velocity;
  bool _moving;

  late final Spring _substepSpring = Spring(
    springSubstep.inMicroseconds / Duration.microsecondsPerSecond,
    _omega,
    _zeta,
  );

  @override
  double get value => _value;

  @override
  double get target => _target;

  /// Current velocity in value units per second.
  double get velocity => _velocity;

  @override
  bool get moving => _moving;

  @override
  void to(double target) {
    _target = target;
    _moving = _velocity != 0.0 || _value != _target;
  }

  @override
  void set(double value) {
    _value = value;
    _target = value;
    _velocity = 0.0;
    _moving = false;
  }

  @override
  bool update(Duration dt) {
    if (!_moving) return false;
    var remainingUs = dt.inMicroseconds;
    if (remainingUs <= 0) return true;
    final maxUs = springMaxCatchUp.inMicroseconds;
    if (remainingUs > maxUs) remainingUs = maxUs;

    final substepUs = springSubstep.inMicroseconds;
    while (remainingUs > 0) {
      final stepUs = remainingUs < substepUs ? remainingUs : substepUs;
      final integrator = stepUs == substepUs
          ? _substepSpring
          : Spring(stepUs / Duration.microsecondsPerSecond, _omega, _zeta);
      final (nextValue, nextVelocity) = integrator.update(
        _value,
        _velocity,
        _target,
      );
      _value = nextValue;
      _velocity = nextVelocity;
      remainingUs -= stepUs;
    }

    if (_velocity.abs() < precision && (_value - _target).abs() < precision) {
      _value = _target;
      _velocity = 0.0;
      _moving = false;
    }
    return _moving;
  }

  @override
  String toString() =>
      'SpringMotion(value: ${_value.toStringAsFixed(3)}, '
      'target: ${_target.toStringAsFixed(3)}, '
      'velocity: ${_velocity.toStringAsFixed(3)}, moving: $_moving)';
}

/// A stateful timed transition between values.
///
/// A transition eases from its current value to [target] over [duration] using
/// [easing]. Calling [to] again restarts the transition from the currently
/// displayed [value] with a fresh [duration]. Calling [set] snaps to rest.
///
/// A transition never overshoots its configured [duration]; a very large
/// `dt` simply completes it at [target].
class TransitionMotion implements Motion {
  /// Creates a transition starting at [value].
  ///
  /// Defaults to a 250 ms cubic ease-out. When [target] differs from [value]
  /// the transition starts moving; a zero [duration] snaps immediately.
  TransitionMotion({
    double value = 0.0,
    double? target,
    this.duration = const Duration(milliseconds: 250),
    this.easing = easeOut,
  }) : assert(!duration.isNegative, 'duration must not be negative'),
       _value = value,
       _target = target ?? value,
       _startValue = value,
       _elapsed = Duration.zero,
       _moving = false {
    if ((target ?? value) != value) {
      if (duration == Duration.zero) {
        _value = _target;
      } else {
        _moving = true;
      }
    }
  }

  /// How long a retargeted transition takes to reach [target].
  final Duration duration;

  /// Easing applied to normalized progress in `[0, 1]`.
  final double Function(double) easing;

  double _value;
  double _target;
  double _startValue;
  Duration _elapsed;
  bool _moving;

  @override
  double get value => _value;

  @override
  double get target => _target;

  @override
  bool get moving => _moving;

  @override
  void to(double target) {
    _target = target;
    _startValue = _value;
    _elapsed = Duration.zero;
    if (duration == Duration.zero) {
      _value = _target;
      _moving = false;
    } else {
      _moving = _value != _target;
    }
  }

  @override
  void set(double value) {
    _value = value;
    _target = value;
    _startValue = value;
    _elapsed = Duration.zero;
    _moving = false;
  }

  @override
  bool update(Duration dt) {
    if (!_moving) return false;
    if (dt.isNegative || dt == Duration.zero) return true;
    _elapsed += dt;

    final totalUs = duration.inMicroseconds;
    if (totalUs <= 0) {
      _value = _target;
      _moving = false;
      return false;
    }

    final progress = (_elapsed.inMicroseconds / totalUs).clamp(0.0, 1.0);
    _value = _startValue + (_target - _startValue) * easing(progress);
    if (progress >= 1.0) {
      _value = _target;
      _moving = false;
    }
    return _moving;
  }

  @override
  String toString() =>
      'TransitionMotion(value: ${_value.toStringAsFixed(3)}, '
      'target: ${_target.toStringAsFixed(3)}, moving: $_moving)';
}

/// A [Motion] that waits [delay] before forwarding time to [inner].
///
/// [value], [target], and the underlying simulation delegate to [inner];
/// [update] first consumes [delay], then carries any remaining `dt` into
/// [inner] in the same call. [set] clears the pending delay and snaps the
/// inner motion; [to] restarts the delay before the inner motion runs
/// toward its new target.
class DelayedMotion implements Motion {
  /// Creates a delayed motion wrapping [inner].
  DelayedMotion(this.inner, {required this.delay})
    : assert(!delay.isNegative, 'delay must not be negative'),
      _remaining = delay;

  /// The wrapped simulation.
  final Motion inner;

  /// How long to wait before [inner] starts advancing.
  final Duration delay;

  Duration _remaining;

  /// Remaining delay before [inner] starts advancing.
  Duration get remainingDelay => _remaining;

  @override
  double get value => inner.value;

  @override
  double get target => inner.target;

  @override
  bool get moving => _remaining > Duration.zero || inner.moving;

  @override
  void to(double target) {
    _remaining = delay;
    inner.to(target);
  }

  @override
  void set(double value) {
    _remaining = Duration.zero;
    inner.set(value);
  }

  @override
  bool update(Duration dt) {
    if (dt.isNegative) dt = Duration.zero;
    if (_remaining > Duration.zero) {
      if (dt < _remaining) {
        _remaining -= dt;
        return true;
      }
      dt -= _remaining;
      _remaining = Duration.zero;
    }
    return inner.update(dt);
  }

  @override
  String toString() => 'DelayedMotion(remaining: $_remaining, inner: $inner)';
}

/// A [Motion] that runs [steps] one after another.
///
/// [value] and [target] delegate to the current step (a sequence has no
/// single scalar value of its own; use [values] for all of them). When a
/// step completes inside [update], the next step is started in the same
/// call with `Duration.zero` so it registers its start without consuming
/// time meant for the completed step. [to] resets to the first step and
/// retargets every step; [set] snaps every step and rewinds. With
/// [repeat], completing the last step wraps to the first, retargeting each
/// step at the target it was first given.
class SequenceMotion implements Motion {
  /// Creates a sequence over [steps] (copied).
  SequenceMotion(List<Motion> steps, {this.repeat = false})
    : _steps = List<Motion>.unmodifiable(steps),
      _repeatTargets = [for (final step in steps) step.target],
      _initialValues = [for (final step in steps) step.value] {
    _running = _steps.any((step) => step.moving);
  }

  /// The component simulations, in order.
  final List<Motion> _steps;

  /// Whether the sequence restarts after the last step completes.
  final bool repeat;

  final List<double> _repeatTargets;
  final List<double> _initialValues;
  int _currentIndex = 0;
  bool _running = false;

  /// All step simulations, in order.
  List<Motion> get steps => _steps;

  /// Current values of every step, in order.
  List<double> get values => [for (final step in _steps) step.value];

  /// Index of the currently running step, or [steps.length] when finished.
  int get currentIndex => _currentIndex;

  // Finished sequences rest at the last step: _currentIndex may equal
  // _steps.length, so clamp instead of indexing past the end.
  int get _activeIndex =>
      _currentIndex < _steps.length ? _currentIndex : _steps.length - 1;

  @override
  double get value => _steps.isEmpty ? 0.0 : _steps[_activeIndex].value;

  @override
  double get target => _steps.isEmpty ? 0.0 : _steps[_activeIndex].target;

  @override
  bool get moving =>
      _running && _currentIndex < _steps.length && _steps[_currentIndex].moving;

  @override
  void to(double target) {
    _currentIndex = 0;
    _running = true;
    for (var i = 0; i < _steps.length; i++) {
      _repeatTargets[i] = target;
      _steps[i].to(target);
    }
  }

  @override
  void set(double value) {
    _currentIndex = 0;
    _running = false;
    for (final step in _steps) {
      step.set(value);
    }
  }

  @override
  bool update(Duration dt) {
    if (!_running || _currentIndex >= _steps.length) return false;
    if (_steps[_currentIndex].update(dt)) return true;
    // Current step finished within this update: advance (wrapping when
    // repeating) and prime the next step with a zero step.
    _currentIndex += 1;
    if (_currentIndex >= _steps.length) {
      if (!repeat) {
        _running = false;
        return false;
      }
      _currentIndex = 0;
      for (var i = 0; i < _steps.length; i++) {
        _steps[i]
          ..set(_initialValues[i])
          ..to(_repeatTargets[i]);
      }
    }
    _steps[_currentIndex].update(Duration.zero);
    return moving;
  }

  @override
  String toString() =>
      'SequenceMotion(index: $_currentIndex/${_steps.length}, '
      'repeat: $repeat, moving: $moving)';
}

/// A [Motion] that advances all [children] together.
///
/// [value] and [target] delegate to the first child (a parallel group has
/// no single scalar value of its own; use [values]). [to] and [set]
/// broadcast to every child.
class ParallelMotion implements Motion {
  /// Creates a parallel group over [children] (copied).
  ParallelMotion(List<Motion> children)
    : _children = List<Motion>.unmodifiable(children);

  /// The component simulations.
  final List<Motion> _children;

  /// All component simulations.
  List<Motion> get children => _children;

  /// Current values of every child, in order.
  List<double> get values => [for (final child in _children) child.value];

  @override
  double get value => _children.isEmpty ? 0.0 : _children.first.value;

  @override
  double get target => _children.isEmpty ? 0.0 : _children.first.target;

  @override
  bool get moving => _children.any((child) => child.moving);

  @override
  void to(double target) {
    for (final child in _children) {
      child.to(target);
    }
  }

  @override
  void set(double value) {
    for (final child in _children) {
      child.set(value);
    }
  }

  @override
  bool update(Duration dt) {
    var anyMoving = false;
    for (final child in _children) {
      anyMoving = child.update(dt) || anyMoving;
    }
    return anyMoving;
  }

  @override
  String toString() =>
      'ParallelMotion(children: ${_children.length}, moving: $moving)';
}

/// A [Motion] that bounces [inner] between its start value and a target:
/// leg out, [hold], leg back, [rest], optionally repeating.
///
/// [to] captures the current [value] as the origin and runs [inner] to the
/// given target; completion of that leg starts the [hold] countdown, then
/// [inner] runs back to the origin, then the [rest] countdown. With
/// [repeat] the cycle loops; without it the motion ends at the origin
/// after [rest]. [set] snaps [inner] and ends the cycle.
class PingPongMotion implements Motion {
  /// Creates a ping-pong motion wrapping [inner].
  ///
  /// If [inner] is already moving at construction, the first leg runs
  /// toward [inner.target] from the inner motion's current value.
  PingPongMotion(
    this.inner, {
    this.hold = Duration.zero,
    this.rest = Duration.zero,
    this.repeat = false,
  }) : assert(!hold.isNegative, 'hold must not be negative'),
       assert(!rest.isNegative, 'rest must not be negative'),
       _origin = inner.value,
       _destination = inner.target {
    if (inner.moving) _phase = _PingPongPhase.outLeg;
  }

  /// The wrapped simulation driving each leg.
  final Motion inner;

  /// Pause at the destination between the out and back legs.
  final Duration hold;

  /// Pause at the origin after the back leg, before repeating.
  final Duration rest;

  /// Whether the cycle repeats.
  final bool repeat;

  double _origin;
  double _destination;
  _PingPongPhase _phase = _PingPongPhase.done;
  Duration _phaseRemaining = Duration.zero;

  @override
  double get value => inner.value;

  @override
  double get target => switch (_phase) {
    _PingPongPhase.outLeg => _destination,
    _PingPongPhase.hold ||
    _PingPongPhase.backLeg ||
    _PingPongPhase.rest => _origin,
    _PingPongPhase.done => inner.target,
  };

  @override
  bool get moving => _phase != _PingPongPhase.done || inner.moving;

  @override
  void to(double target) {
    _origin = inner.value;
    _destination = target;
    _phase = _PingPongPhase.outLeg;
    _phaseRemaining = Duration.zero;
    inner.to(target);
  }

  @override
  void set(double value) {
    _phase = _PingPongPhase.done;
    _phaseRemaining = Duration.zero;
    _origin = value;
    _destination = value;
    inner.set(value);
  }

  @override
  bool update(Duration dt) {
    if (dt.isNegative) dt = Duration.zero;
    switch (_phase) {
      case _PingPongPhase.done:
        return inner.update(dt);
      case _PingPongPhase.outLeg:
        if (inner.update(dt)) return true;
        return _enterHoldOrBack(dt);
      case _PingPongPhase.backLeg:
        if (inner.update(dt)) return true;
        return _enterRestOrDone(dt);
      case _PingPongPhase.hold:
        if (!_consumePhaseTime(dt)) return true;
        _phase = _PingPongPhase.backLeg;
        inner.to(_origin);
        return inner.update(Duration.zero) || moving;
      case _PingPongPhase.rest:
        if (!_consumePhaseTime(dt)) return true;
        if (!repeat) {
          _phase = _PingPongPhase.done;
          return false;
        }
        _phase = _PingPongPhase.outLeg;
        inner.to(_destination);
        return inner.update(Duration.zero) || moving;
    }
  }

  bool _enterHoldOrBack(Duration dt) {
    if (hold > Duration.zero) {
      _phase = _PingPongPhase.hold;
      _phaseRemaining = hold;
      return true;
    }
    _phase = _PingPongPhase.backLeg;
    inner.to(_origin);
    return inner.update(Duration.zero) || moving;
  }

  bool _enterRestOrDone(Duration dt) {
    if (rest > Duration.zero) {
      _phase = _PingPongPhase.rest;
      _phaseRemaining = rest;
      return true;
    }
    if (repeat) {
      _phase = _PingPongPhase.outLeg;
      inner.to(_destination);
      return inner.update(Duration.zero) || moving;
    }
    _phase = _PingPongPhase.done;
    return false;
  }

  /// Counts a hold/rest phase down; returns true when it has elapsed.
  bool _consumePhaseTime(Duration dt) {
    if (dt >= _phaseRemaining) {
      _phaseRemaining = Duration.zero;
      return true;
    }
    _phaseRemaining -= dt;
    return false;
  }

  @override
  String toString() =>
      'PingPongMotion(phase: ${_phase.name}, value: $value, '
      'origin: $_origin, destination: $_destination, moving: $moving)';
}

enum _PingPongPhase { outLeg, hold, backLeg, rest, done }
