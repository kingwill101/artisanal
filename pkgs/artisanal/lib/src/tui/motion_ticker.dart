/// TEA tick adapter for driving a clock-free [Motion] in immediate-mode
/// applications such as [FrameView] models.
///
/// A [Motion] never reads the clock; callers advance it with explicit elapsed
/// time. In a TEA model the natural place to do that is a message tick.
/// [MotionTicker] owns that loop: it schedules [Cmd.tick] frames tagged with
/// the ticker identity and generation, advances the motion by the elapsed
/// time between tick timestamps, and stops scheduling once the motion settles.
///
/// [Program]'s global frame-tick timer is not a substitute: it runs while the
/// program lives rather than while a particular motion is moving, and shares
/// one tick stream across the whole model. A per-motion ticker keeps looping
/// only while its simulation is active and lets stale ticks be discarded
/// after retargeting.
///
/// ```dart
/// final ticker = MotionTicker(SpringMotion(value: 0.0));
///
/// // Retarget and return the command from update/init:
/// Cmd? retarget(double target) => ticker.to(target);
///
/// // Forward ticks from update:
/// (Model, Cmd?) update(Msg msg) {
///   if (msg is MotionTickMsg) return (this, ticker.handleTick(msg));
///   ...
/// }
/// ```
///
/// {@category TUI}
library;

import 'cmd.dart';
import 'motion.dart';
import 'msg.dart';

/// Message delivered on each frame of a [MotionTicker]'s tick loop.
class MotionTickMsg extends Msg {
  const MotionTickMsg(this.motionId, this.time, {this.generation});

  /// Identifies the [MotionTicker] that scheduled this tick.
  final Object motionId;

  /// Wall-clock time of the tick, used to compute elapsed simulation time.
  final DateTime time;

  /// Identifies the ticker run that scheduled this tick.
  ///
  /// Retargeting or restarting invalidates earlier runs so stale ticks are
  /// ignored. Manually-created ticks may omit it.
  final int? generation;

  @override
  String toString() => 'MotionTickMsg($motionId, $time, $generation)';
}

/// Drives a [Motion] from TEA ticks until it settles.
///
/// Create one ticker per animated value and keep it with the model or service
/// that owns the motion. Retarget with [to] and return the resulting [Cmd];
/// forward [MotionTickMsg]s to [handleTick] from `update`. The first tick
/// establishes the time origin (zero delta), matching
/// `AnimationController.animateWith`; each later tick advances the motion by
/// the elapsed time between tick timestamps. When the simulation settles,
/// [handleTick] returns `null`, so no further ticks are scheduled.
class MotionTicker {
  /// Creates a ticker for [motion].
  ///
  /// [fps] controls the tick interval. [id] identifies this ticker's ticks; a
  /// fresh unique object is used when omitted.
  MotionTicker(this.motion, {this.fps = 60, Object? id})
    : assert(fps > 0, 'fps must be positive'),
      _id = id ?? Object();

  /// The simulation advanced by this ticker.
  final Motion motion;

  /// Target ticks per second while the motion is moving.
  final int fps;

  final Object _id;
  int _generation = 0;
  DateTime? _lastTick;

  /// Identifies this ticker in [MotionTickMsg.motionId].
  Object get id => _id;

  /// Generation of the current tick chain.
  ///
  /// Incremented by [to] and [start]; ticks carrying an older generation are
  /// ignored.
  int get generation => _generation;

  Duration get _frameDuration =>
      Duration(microseconds: (Duration.microsecondsPerSecond / fps).round());

  /// Starts (or restarts) ticking an already-moving [motion].
  ///
  /// Returns the first tick [Cmd], or `null` when the motion is already at
  /// rest. Restarting invalidates any in-flight tick chain.
  Cmd? start() {
    _generation++;
    _lastTick = null;
    if (!motion.moving) return null;
    return _schedule();
  }

  /// Retargets [motion] to [target] and starts a fresh tick chain.
  ///
  /// Returns the first tick [Cmd], or `null` when the motion is already at
  /// [target] (or snaps there synchronously, such as a zero-duration
  /// transition).
  Cmd? to(double target) {
    _generation++;
    _lastTick = null;
    motion.to(target);
    if (!motion.moving) return null;
    return _schedule();
  }

  /// Advances [motion] for a tick delivered by this ticker.
  ///
  /// Returns the next tick [Cmd] while the motion is still moving, or `null`
  /// when it settles or when [msg] is stale (wrong ticker identity or
  /// generation).
  Cmd? handleTick(MotionTickMsg msg) {
    if (msg.motionId != _id) return null;
    if (msg.generation != null && msg.generation != _generation) return null;
    if (!motion.moving) return null;

    final last = _lastTick;
    var dt = last == null ? Duration.zero : msg.time.difference(last);
    if (dt.isNegative) dt = Duration.zero;
    _lastTick = msg.time;

    if (!motion.update(dt)) return null;
    return _schedule();
  }

  Cmd _schedule() {
    final generation = _generation;
    final id = _id;
    return Cmd.tick(
      _frameDuration,
      (time) => MotionTickMsg(id, time, generation: generation),
    );
  }
}
