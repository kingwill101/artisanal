/// Dual-thumb range mechanics shared by range sliders.
///
/// {@category TUI}
library;

import 'dart:math' as math;

import '../key.dart';
import '../msg.dart';
import 'behavior.dart';
import 'range_behavior.dart';

/// Identifies one of the two thumbs owned by [DualRangeBehavior].
///
/// {@category TUI}
enum RangeThumb {
  /// The lower-value thumb (`start`).
  start,

  /// The upper-value thumb (`end`).
  end,
}

/// Proposal emitted by [DualRangeBehavior] when a user interaction changes
/// either thumb and no `onChanged` callback is supplied.
///
/// {@category TUI}
final class DualRangeChangedMsg extends Msg {
  /// Creates a dual-value change proposal.
  const DualRangeChangedMsg(this.start, this.end);

  /// Proposed snapped/clamped start value.
  final double start;

  /// Proposed snapped/clamped end value.
  final double end;

  @override
  String toString() => 'DualRangeChangedMsg($start, $end)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DualRangeChangedMsg && start == other.start && end == other.end;

  @override
  int get hashCode => Object.hash(start, end);
}

/// Dual-thumb bounded range mechanics for range sliders and paired controls.
///
/// Composes two [RangeBehavior] instances (one per thumb) for bounds, snapping,
/// effective increments, formatting, and track mapping, and owns the
/// dual-thumb rules that a single-value behavior cannot express:
///
/// - **Active thumb** ([activeThumb], default [RangeThumb.start]): pointer
///   clicks/drags and keyboard movement target one thumb at a time.
/// - **Nearest-thumb pointer selection** ([thumbForLocalX]): rounds the local
///   track coordinate, maps both thumbs to track cells, and picks the closer
///   thumb. Ties (including the midpoint between two equally distant thumbs)
///   select the start thumb. [clickAt] picks and activates the nearest thumb;
///   [beginDragAt]/[dragTo]/[endDrag] lock the thumb picked at drag start for
///   the whole drag, even if the pointer crosses the midpoint or the other
///   thumb.
/// - **Cross-clamp**: user proposals for a thumb ([proposeThumb] and every
///   pointer/key action) snap first, then clamp against the other thumb so
///   `start <= end` always holds. Start cannot pass end; end cannot pass start.
/// - **Midpoint-collapse normalization**: host-supplied or direct
///   [proposeValues]/[setValues] values that cross after snapping collapse
///   both thumbs to their snapped midpoint. This preserves the widget
///   `RangeSlider` quirk; crossed input is not sorted or one-sidedly clamped.
/// - **Key map** ([onKey]): `s` selects the start thumb and `e` selects the end
///   thumb (always consumed, no proposal); left/down, right/up, Home, and End
///   move the active thumb. A navigation key that produces no proposal (at a
///   bound or cross-clamped) bubbles, preserving the range slider's
///   non-consuming no-op. PageUp/PageDown and other keys bubble, as do modified,
///   release, blurred, and disabled keys; the key map matches the range slider
///   and does not add paging.
///
/// ## Controlled mode
///
/// Follows [RangeBehavior]: in uncontrolled mode ([controlled] false) user
/// actions commit both values immediately. In controlled mode the host owns
/// the committed pair: actions compute a normalized proposal without mutating
/// [start]/[end]; the host commits by calling [setValues]. Proposals report
/// through [onChanged] or, when no callback is supplied, as
/// `Emit(DualRangeChangedMsg)` effects on the returned [Handled] result.
/// Programmatic [setValues] is the silent sync point and never calls
/// [onChanged] or emits a proposal. No layout is owned: hosts supply a track
/// extent through [trackExtent] or pass one per call.
///
/// {@category TUI}
final class DualRangeBehavior implements KeyHandling, DisposableBehavior {
  /// Creates a dual-thumb range behavior.
  ///
  /// [start] and [end] are snapped and clamped at construction using the same
  /// normalization as the host widget: each thumb snaps independently, and
  /// crossed values collapse both thumbs to their snapped midpoint. [step] and
  /// [divisions] are mutually exclusive snap-grid declarations passed to both
  /// composed [RangeBehavior] instances. [trackExtent] is an optional callback
  /// returning the host's track extent in cells, used for arrow-step fallback
  /// and for track/local-x conversions when no explicit `extent` is passed.
  DualRangeBehavior({
    double start = 0,
    double end = 1,
    this.min = 0,
    this.max = 1,
    this.step,
    this.divisions,
    this.format,
    bool enabled = true,
    this.controlled = false,
    this.onChanged,
    this.trackExtent,
  }) : assert(max >= min),
       assert(step == null || step > 0),
       assert(divisions == null || divisions > 0),
       assert(
         step == null || divisions == null,
         'specify either step or divisions, not both',
       ),
       _enabled = enabled {
    _start = RangeBehavior(
      value: start,
      min: min,
      max: max,
      step: step,
      divisions: divisions,
      format: format,
      enabled: enabled,
      controlled: controlled,
      trackExtent: trackExtent,
    );
    _end = RangeBehavior(
      value: end,
      min: min,
      max: max,
      step: step,
      divisions: divisions,
      format: format,
      enabled: enabled,
      controlled: controlled,
      trackExtent: trackExtent,
    );
    final normalized = _normalize(_start.value, _end.value);
    _start.setValue(normalized.$1);
    _end.setValue(normalized.$2);
  }

  /// Lower bound shared by both thumbs.
  final double min;

  /// Upper bound shared by both thumbs.
  final double max;

  /// Optional absolute value step (snap grid and arrow increment).
  final double? step;

  /// Optional count of equal snap intervals across the range.
  ///
  /// Resolves to [snapInterval] `= range / divisions`. Mutually exclusive with
  /// [step].
  final int? divisions;

  /// Optional value formatter used by [formatValue].
  final String Function(double value)? format;

  /// Whether the host owns the committed value pair.
  final bool controlled;

  /// Called with every changed proposal from user actions.
  ///
  /// Receives both proposed values in `start, end` order. Does not fire for
  /// programmatic [setValues]. When `null`, user actions report proposals as
  /// `Emit(DualRangeChangedMsg)` effects instead.
  final void Function(double start, double end)? onChanged;

  /// Host-supplied track extent in cells, or `null` when the host passes an
  /// extent per call.
  final int Function()? trackExtent;

  late final RangeBehavior _start;
  late final RangeBehavior _end;
  bool _enabled;
  bool _disposed = false;
  RangeThumb _activeThumb = RangeThumb.start;
  RangeThumb? _dragThumb;

  /// Whether input changes are allowed.
  bool get enabled => _enabled;

  set enabled(bool value) {
    _enabled = value;
    _start.enabled = value;
    _end.enabled = value;
  }

  /// Current snapped/clamped start value.
  double get start => _start.value;

  /// Current snapped/clamped end value.
  double get end => _end.value;

  /// Thumb targeted by keyboard input and highlighted by hosts.
  RangeThumb get activeThumb => _activeThumb;

  /// Thumb locked for an in-progress drag, or `null` outside a drag.
  RangeThumb? get dragThumb => _dragThumb;

  /// Range width (`max - min`, never negative).
  double get range => max - min;

  /// Whether the behavior accepts input (`enabled && max > min`).
  bool get isEnabled => _enabled && max > min;

  /// Whether this behavior has been disposed.
  bool get isDisposed => _disposed;

  /// Resolved snap-grid interval anchored at [min], or `null` when continuous.
  double? get snapInterval => _start.snapInterval;

  /// Arrow-key movement distance.
  ///
  /// Uses [step]/[divisions] when declared, otherwise one track cell
  /// (`range / (extent - 1)`); `0` when the range or extent cannot move.
  double get effectiveStep => _start.effectiveStep;

  /// Clamps [value] into `[min, max]`; degenerate ranges collapse to [min].
  double clampValue(double value) => _start.clampValue(value);

  /// Clamps and snaps [value] to the grid anchored at [min].
  double snapValue(double value) => _start.snapValue(value);

  /// Value for normalized pointer [fraction] in `0..1`.
  double valueForFraction(double fraction) => _start.valueForFraction(fraction);

  /// Normalized fraction in `0..1` for [value].
  double fractionForValue(double value) => _start.fractionForValue(value);

  /// Value for track-local position [localX] across a track of [extent] cells.
  double valueForLocalX(num localX, {int? extent}) =>
      _start.valueForLocalX(localX, extent: extent);

  /// Track cell index for [value] across a track of [extent] cells.
  int indexForValue(double value, {int? extent}) =>
      _start.indexForValue(value, extent: extent);

  /// Formats [value] with [format], falling back to trimmed numeric text.
  String formatValue(double value) => _start.formatValue(value);

  /// Default numeric formatter used when [format] is `null`.
  static String defaultFormat(double value) =>
      RangeBehavior.defaultFormat(value);

  /// Picks the thumb nearest to track-local position [localX].
  ///
  /// Rounds [localX], clamps it into the track extent, compares distances to
  /// each thumb's cell index, and selects start on ties (including an exact
  /// midpoint). This mirrors the range slider's pointer picking.
  RangeThumb thumbForLocalX(num localX, {int? extent}) {
    final cells = _extent(extent);
    final x = localX.round().clamp(0, cells - 1);
    final startIndex = indexForValue(start, extent: cells);
    final endIndex = indexForValue(end, extent: cells);
    final distToStart = (x - startIndex).abs();
    final distToEnd = (x - endIndex).abs();
    return distToStart <= distToEnd ? RangeThumb.start : RangeThumb.end;
  }

  /// Selects [thumb] as active; returns whether the active thumb changed.
  bool selectThumb(RangeThumb thumb) {
    if (_disposed) return false;
    if (_activeThumb == thumb) return false;
    _activeThumb = thumb;
    return true;
  }

  /// Programmatic sync point: sets both thumbs to [startValue]/[endValue].
  ///
  /// Normalizes like the constructor (snap, clamp, midpoint collapse) and
  /// never invokes [onChanged] or emits a proposal, in either mode. Returns
  /// whether either committed value changed. Inert after [dispose].
  bool setValues(double startValue, double endValue) {
    if (_disposed) return false;
    final normalized = _normalize(startValue, endValue);
    final startChanged = _start.setValue(normalized.$1);
    final endChanged = _end.setValue(normalized.$2);
    return startChanged || endChanged;
  }

  /// Proposes both values as a user-driven change.
  ///
  /// Values are snapped/clamped independently and crossed values collapse to
  /// their snapped midpoint. Returns `null` when disabled, disposed, or
  /// unchanged. In uncontrolled mode the behavior commits both values; in
  /// controlled mode [start]/[end] stay unchanged until the host calls
  /// [setValues]. Invokes [onChanged] when supplied.
  DualRangeChangedMsg? proposeValues(double startValue, double endValue) {
    if (_disposed || !isEnabled) return null;
    final normalized = _normalize(startValue, endValue);
    final nextStart = normalized.$1;
    final nextEnd = normalized.$2;
    if ((nextStart - start).abs() < _sameValueEpsilon &&
        (nextEnd - end).abs() < _sameValueEpsilon) {
      return null;
    }
    if (!controlled) {
      _start.setValue(nextStart);
      _end.setValue(nextEnd);
    }
    final proposal = DualRangeChangedMsg(nextStart, nextEnd);
    onChanged?.call(nextStart, nextEnd);
    return proposal;
  }

  /// Proposes [value] for [thumb], clamping the snapped result against the
  /// other thumb so `start <= end` holds.
  DualRangeChangedMsg? proposeThumb(RangeThumb thumb, double value) {
    if (_disposed || !isEnabled) return null;
    final snapped = snapValue(value);
    final double nextStart;
    final double nextEnd;
    if (thumb == RangeThumb.start) {
      nextStart = math.min(snapped, end);
      nextEnd = end;
    } else {
      nextStart = start;
      nextEnd = math.max(snapped, start);
    }
    return proposeValues(nextStart, nextEnd);
  }

  /// Picks the nearest thumb to [localX], activates it, and proposes moving it
  /// to the mapped track value.
  DualRangeChangedMsg? clickAt(num localX, {int? extent}) {
    if (_disposed || !isEnabled) return null;
    final thumb = thumbForLocalX(localX, extent: extent);
    _activeThumb = thumb;
    return proposeThumb(thumb, valueForLocalX(localX, extent: extent));
  }

  /// Starts a drag at [localX]: picks and activates the nearest thumb, locks
  /// that thumb for subsequent [dragTo] calls, and proposes its mapped value.
  DualRangeChangedMsg? beginDragAt(num localX, {int? extent}) {
    if (_disposed || !isEnabled) return null;
    final thumb = thumbForLocalX(localX, extent: extent);
    _activeThumb = thumb;
    _dragThumb = thumb;
    return proposeThumb(thumb, valueForLocalX(localX, extent: extent));
  }

  /// Continues the active drag at [localX] using the thumb locked by
  /// [beginDragAt] (falling back to [activeThumb] outside a drag).
  DualRangeChangedMsg? dragTo(num localX, {int? extent}) {
    if (_disposed || !isEnabled) return null;
    final thumb = _dragThumb ?? _activeThumb;
    return proposeThumb(thumb, valueForLocalX(localX, extent: extent));
  }

  /// Ends an in-progress drag, releasing the locked thumb.
  void endDrag() {
    _dragThumb = null;
  }

  /// Proposes one arrow step up for the active thumb.
  DualRangeChangedMsg? increment() =>
      proposeThumb(_activeThumb, _activeValue + effectiveStep);

  /// Proposes one arrow step down for the active thumb.
  DualRangeChangedMsg? decrement() =>
      proposeThumb(_activeThumb, _activeValue - effectiveStep);

  /// Proposes [min] for the active thumb (cross-clamped by the other thumb).
  DualRangeChangedMsg? goToMin() => proposeThumb(_activeThumb, min);

  /// Proposes [max] for the active thumb (cross-clamped by the other thumb).
  DualRangeChangedMsg? goToMax() => proposeThumb(_activeThumb, max);

  double get _activeValue => _activeThumb == RangeThumb.start ? start : end;

  @override
  DispatchResult onKey(KeyMsg msg, BehaviorContext context) {
    if (_disposed || !isEnabled || !context.isFocused) return const Bubble();
    final key = msg.key;
    if (key.isRelease) return const Bubble();
    if (key.ctrl || key.alt || key.meta || key.hyper || key.superKey) {
      return const Bubble();
    }
    if (key.char == 's') {
      final changed = selectThumb(RangeThumb.start);
      if (changed) context.requestRebuild();
      return const Handled();
    }
    if (key.char == 'e') {
      final changed = selectThumb(RangeThumb.end);
      if (changed) context.requestRebuild();
      return const Handled();
    }
    final thumb = _activeThumb;
    final double current = thumb == RangeThumb.start ? start : end;
    final double next;
    switch (key.type) {
      case KeyType.left:
      case KeyType.down:
        next = current - effectiveStep;
      case KeyType.right:
      case KeyType.up:
        next = current + effectiveStep;
      case KeyType.home:
        next = min;
      case KeyType.end:
        next = max;
      default:
        return const Bubble();
    }
    final proposal = proposeThumb(thumb, next);
    // Preserved RangeSlider semantics: a no-op navigation key bubbles instead
    // of being consumed (s/e selection keys above are always consumed).
    if (proposal == null) return const Bubble();
    context.requestRebuild();
    // F1 pattern: onChanged receives the proposal; without a callback, report
    // it as Emit(DualRangeChangedMsg) for the host to deliver. Programmatic
    // setValues never reaches this path.
    if (onChanged == null) {
      return Handled(effects: <BehaviorEffect>[Emit(proposal)]);
    }
    return const Handled();
  }

  /// Disposes the behavior and its composed range behaviors; later operations
  /// are inert.
  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _start.dispose();
    _end.dispose();
  }

  (double, double) _normalize(double startValue, double endValue) {
    var s = snapValue(startValue);
    var e = snapValue(endValue);
    if (s > e) {
      // Preserved RangeSlider quirk: crossed values collapse both thumbs to
      // the snapped midpoint instead of sorting or one-sided clamping.
      final mid = snapValue((s + e) / 2);
      s = mid;
      e = mid;
    }
    return (s, e);
  }

  int _extent(int? extent) {
    final resolved = extent ?? trackExtent?.call() ?? 1;
    return math.max(1, resolved);
  }
}

const double _sameValueEpsilon = 1e-9;
