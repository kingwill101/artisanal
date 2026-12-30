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
/// Implemented by [SpringMotion] and [TransitionMotion]. The widget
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
