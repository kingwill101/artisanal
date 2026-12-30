/// Deterministic game simulation helpers: camera, fixed-step loop, and body
/// collision against a tilemap.
///
/// This is the simulation half of the game helpers. Drawing lives in
/// `ultraviolet` (`Sprite`, `Tilemap`, `drawSprite`, `drawTilemap`); here we
/// only mutate plain Dart state, never read a clock, open a terminal, or touch
/// rendering. The shared [Tilemap] data model is consumed from the public
/// `ultraviolet/core.dart` entrypoint so both halves agree on tile glyphs,
/// solidity, and the outside-map-is-solid rule without duplicating it.
///
/// ```dart
/// final fixed = FixedStep((seconds) {
///   moveBody(map, player, vx * seconds, vy * seconds);
/// });
/// final result = fixed.advance(frameDelta);
/// final drawX = lerp(previousX, player.x, result.alpha);
/// ```
///
/// {@category TUI}
library;

import 'dart:math' as math;

import 'package:ultraviolet/core.dart' show Tilemap;

/// A mutable axis-aligned box measured in cells.
///
/// Coordinates and size may be fractional so bodies can move at sub-cell
/// speeds and come to rest flush against tile edges. Keep speed and other
/// entity state beside the [Body] rather than in it: [moveBody] only changes
/// [x] and [y].
///
/// {@category TUI}
final class Body {
  /// Creates a body at ([x], [y]) with [width] × [height] cells.
  Body({
    required this.x,
    required this.y,
    required this.width,
    required this.height,
  });

  /// Left edge in cells.
  double x;

  /// Top edge in cells.
  double y;

  /// Width in cells.
  double width;

  /// Height in cells.
  double height;

  /// Right edge in cells ([x] + [width]).
  double get right => x + width;

  /// Bottom edge in cells ([y] + [height]).
  double get bottom => y + height;
}

/// Bit flags returned by [moveBody] naming the sides a body hit.
///
/// Test with bitwise AND: `if (hit & Hit.bottom != 0)` means the body is
/// standing on a solid tile.
///
/// {@category TUI}
abstract final class Hit {
  /// Stopped moving left.
  static const int left = 1;

  /// Stopped moving right.
  static const int right = 2;

  /// Stopped moving up.
  static const int top = 4;

  /// Stopped moving down.
  static const int bottom = 8;
}

/// The camera's view of a tilemap: the map cell shown at the top-left of the
/// game area.
///
/// Coordinates are whole cells because [drawTilemap] paints cell-aligned
/// tiles; [follow] rounds after clamping. The camera never reads the clock and
/// holds no viewport size — the caller passes the current view size each time,
/// which keeps resize handling explicit and deterministic.
///
/// {@category TUI}
final class Camera {
  /// Creates a camera looking at map cell ([x], [y]).
  Camera({this.x = 0, this.y = 0});

  /// Map column shown at the left edge of the view.
  int x;

  /// Map row shown at the top edge of the view.
  int y;

  /// Centres the target at ([x], [y]) inside a view of [columns] × [rows]
  /// cells, clamped so the view stays inside [map].
  ///
  /// A view larger than the map pins the camera to the top-left (0, 0).
  /// Non-finite target coordinates leave the camera where it was, which keeps
  /// a momentary bad physics value from teleporting the view.
  void follow(double x, double y, int columns, int rows, Tilemap map) {
    if (!x.isFinite || !y.isFinite) return;
    this.x = _clamp(
      x - columns / 2,
      0,
      (map.columns - columns).toDouble(),
    ).round();
    this.y = _clamp(y - rows / 2, 0, (map.rows - rows).toDouble()).round();
  }
}

double _clamp(double value, double low, double high) =>
    high < low ? 0 : math.max(low, math.min(high, value));

/// Callback invoked once per fixed simulation tick with the fixed step size
/// in seconds.
///
/// {@category TUI}
typedef FixedStepTick = void Function(double seconds);

/// A fixed-timestep accumulator for deterministic game updates.
///
/// The simulation advances in constant [stepSeconds] increments whatever the
/// frame rate, and [alpha] says how far the renderer is between the previous
/// and current tick for [lerp] interpolation. Time is always supplied by the
/// caller through [advance], never read from the clock, so tests can drive an
/// exact frame sequence.
///
/// Each [advance] call caps the elapsed time it accepts at [maxCatchUpMs]
/// (250 ms by default): after a stall or debugger pause the game slows for a
/// moment instead of firing hundreds of ticks at once. The cap is per call, so
/// a paused game should stop calling [advance] and call [reset] before it
/// resumes; otherwise the paused interval is deliberately caught up, limited
/// to one cap.
///
/// {@category TUI}
final class FixedStep {
  /// Creates a fixed-step loop running [tick] at [rate] ticks per second.
  ///
  /// [rate] is clamped to `(0, 1000]`; non-positive or non-finite values fall
  /// back to 60 Hz. [maxCatchUp] defaults to 250 ms and is clamped between one
  /// step and 1000 steps; a negative value falls back to 250 ms. These bounds
  /// mirror the reference game helpers so a bad option cannot spin the loop
  /// forever in one frame.
  factory FixedStep(
    FixedStepTick tick, {
    double rate = 60,
    Duration maxCatchUp = const Duration(milliseconds: 250),
  }) {
    final perSecond = (rate.isFinite && rate > 0)
        ? math.min(rate, 1000.0)
        : 60.0;
    final stepMs = 1000 / math.max(1.0, perSecond);
    final wanted = maxCatchUp.isNegative
        ? 250.0
        : maxCatchUp.inMicroseconds / 1000.0;
    final most = math.max(stepMs, math.min(wanted, stepMs * _maxTicks));
    return FixedStep._(tick, perSecond, stepMs, most);
  }

  FixedStep._(this.tick, this.rate, this.stepMs, this.maxCatchUpMs);

  /// Upper bound on ticks run by a single [advance] call, as in the reference
  /// loop; protects against a callback that re-enters or an extreme rate.
  static const int _maxTicks = 1000;

  /// Callback run once per fixed tick.
  final FixedStepTick tick;

  /// Effective ticks per second after clamping [rate].
  final double rate;

  /// Fixed tick length in milliseconds.
  final double stepMs;

  /// Effective per-call catch-up cap in milliseconds.
  final double maxCatchUpMs;

  int _ticks = 0;
  double _owed = 0;
  double _alpha = 0;

  /// Fixed tick length in seconds, passed to [tick].
  double get stepSeconds => stepMs / 1000;

  /// Total ticks run so far (not reset by [reset]).
  int get ticks => _ticks;

  /// Interpolation progress between the previous tick and the next, in
  /// `[0, 1)`, as of the last [advance].
  double get alpha => _alpha;

  /// Adds [elapsed] time to the accumulator, runs the resulting fixed ticks,
  /// and returns `(steps, alpha)` for this call.
  ///
  /// [steps] is the number of ticks run by this call (also added to [ticks]);
  /// [alpha] equals the updated [alpha] for convenient rendering. Negative
  /// durations add no time. Interpolation uses `lerp(previous, current, alpha)`
  /// where `previous` and `current` are the simulation states captured before
  /// and after the most recent tick.
  ({int steps, double alpha}) advance(Duration elapsed) {
    final elapsedMs = elapsed.inMicroseconds / 1000.0;
    _owed += math.min(maxCatchUpMs, math.max(0.0, elapsedMs));
    var ran = 0;
    while (_owed >= stepMs && ran < _maxTicks) {
      _owed -= stepMs;
      ran++;
      _ticks++;
      tick(stepSeconds);
    }
    // If the tick cap was hit, drop any remaining backlog instead of carrying
    // it to the next frame; alpha stays in [0, 1).
    if (_owed >= stepMs) _owed = 0;
    _alpha = _owed / stepMs;
    return (steps: ran, alpha: _alpha);
  }

  /// Drops pending accumulated time and resets [alpha] to zero, e.g. before
  /// resuming after a pause. [ticks] keeps its running total.
  void reset() {
    _owed = 0;
    _alpha = 0;
  }
}

// A tiny hair under a cell edge: a box whose edge is exactly on a cell's edge
// does not occupy the neighbouring cell. Keeps flush collision and `touches`
// edge cases stable in floating point.
const double _edge = 1e-6;

// Longest single collision sub-step in cells. Capping a move at half a cell
// means even a very fast body tests at least one intermediate position per
// cell, so it cannot tunnel through a one-cell-thick wall.
const double _reach = 0.5;

bool _isFiniteBody(Body body) =>
    body.x.isFinite &&
    body.y.isFinite &&
    body.width.isFinite &&
    body.height.isFinite;

/// Whether two bodies share any area.
///
/// Boxes that only touch at an edge or corner do not overlap, matching the
/// strict rectangle rule used by the reference game helpers.
///
/// {@category TUI}
bool overlaps(Body a, Body b) =>
    a.x < b.x + b.width &&
    b.x < a.x + a.width &&
    a.y < b.y + b.height &&
    b.y < a.y + a.height;

bool _blocked(Tilemap map, Body box) {
  final left = (box.x + _edge).floor();
  final right = (box.x + box.width - _edge).floor();
  final top = (box.y + _edge).floor();
  final bottom = (box.y + box.height - _edge).floor();
  // A zero-width/height box covers no cell and passes through the map.
  if (left > right || top > bottom) return false;
  if (!(left >= 0 && top >= 0 && right < map.columns && bottom < map.rows)) {
    return true;
  }
  for (var y = top; y <= bottom; y++) {
    for (var x = left; x <= right; x++) {
      if (map.isSolid(x, y)) return true;
    }
  }
  return false;
}

/// Moves [body] by [dx] across and then [dy] down, stopping flush against
/// solid tiles and returning the sides it hit as [Hit] bit flags.
///
/// The axes resolve separately (X then Y), so a body pushed diagonally against
/// a wall slides along it instead of sticking. Movement is split into sub-steps
/// of at most half a cell ([_reach]) so high-speed bodies cannot tunnel through
/// thin walls; on contact the body snaps flush to the blocking cell edge. The
/// map edge behaves like a wall because outside the map is solid. A body or
/// move with non-finite values is ignored (the body stays put and nothing is
/// reported).
///
/// {@category TUI}
int moveBody(Tilemap map, Body body, double dx, double dy) {
  if (!_isFiniteBody(body)) return 0;
  var hit = 0;
  for (var axis = 0; axis < 2; axis++) {
    final across = axis == 0;
    var remaining = across ? dx : dy;
    if (!remaining.isFinite) continue;
    // Bound the number of sub-steps: maps are finite, so after enough half-cell
    // steps any remainder is applied in one go. Normal movement never reaches
    // this path, and blocked movement stops on the first contact.
    var strides = 2 * (across ? map.columns : map.rows) + 4;
    while (remaining != 0) {
      final step = strides-- > 0
          ? math.max(-_reach, math.min(_reach, remaining))
          : remaining;
      remaining -= step;
      if (across) {
        body.x += step;
      } else {
        body.y += step;
      }
      if (!_blocked(map, body)) continue;
      // Snap to the blocking cell edge on the axis that collided.
      if (across) {
        body.x = step > 0
            ? (body.x + body.width - _edge).floor() - body.width
            : (body.x + _edge).floor() + 1;
        hit |= step > 0 ? Hit.right : Hit.left;
      } else {
        body.y = step > 0
            ? (body.y + body.height - _edge).floor() - body.height
            : (body.y + _edge).floor() + 1;
        hit |= step > 0 ? Hit.bottom : Hit.top;
      }
      remaining = 0;
    }
  }
  return hit;
}

/// Whether any cell under [box] holds the tile character [key].
///
/// Handy for pickups and hazards: `touches(map, player, '*')`. As in
/// [moveBody], a box edge exactly on a cell boundary does not reach into the
/// neighbouring cell. Passing an empty key also matches outside the map, since
/// [Tilemap.tileAt] reports `''` there.
///
/// {@category TUI}
bool touches(Tilemap map, Body box, String key) {
  if (!_isFiniteBody(box)) return false;
  final left = (box.x + _edge).floor();
  final right = (box.x + box.width - _edge).floor();
  final top = (box.y + _edge).floor();
  final bottom = (box.y + box.height - _edge).floor();
  if (!(left <= right && top <= bottom)) return false;
  if (key.isEmpty &&
      (left < 0 || top < 0 || right >= map.columns || bottom >= map.rows)) {
    return true;
  }
  final fromX = math.max(0, left);
  final toX = math.min(map.columns - 1, right);
  final fromY = math.max(0, top);
  final toY = math.min(map.rows - 1, bottom);
  for (var y = fromY; y <= toY; y++) {
    for (var x = fromX; x <= toX; x++) {
      if (map.tileAt(x, y) == key) return true;
    }
  }
  return false;
}

/// Linear interpolation from [from] to [to] by [amount].
///
/// [amount] is normally [FixedStep.alpha] (0 to 1) to draw a body between its
/// previous and current tick positions. No clamping is applied, matching the
/// reference helper.
///
/// {@category TUI}
double lerp(double from, double to, double amount) =>
    from + (to - from) * amount;
