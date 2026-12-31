/// Bounded numeric range mechanics shared by TEA sliders and widget sliders.
///
/// {@category TUI}
library;

import 'dart:math' as math;

import '../key.dart';
import '../msg.dart';
import 'behavior.dart';

/// Proposal emitted by [RangeBehavior] when a user interaction changes its
/// value and no `onChanged` callback is supplied.
///
/// {@category TUI}
final class RangeChangedMsg extends Msg {
  /// Creates a value-change proposal.
  const RangeChangedMsg(this.value);

  /// Proposed snapped/clamped value.
  final double value;

  @override
  String toString() => 'RangeChangedMsg($value)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RangeChangedMsg && value == other.value;

  @override
  int get hashCode => value.hashCode;
}

/// Shared bounded range mechanics for sliders and single-value controls.
///
/// The behavior owns numeric mechanics only: bounds, clamping, snapping,
/// effective arrow/page increments, formatting, keyboard mapping, and pointer
/// fraction/track position to value conversion. It does not own layout: hosts
/// supply a track extent through the [trackExtent] callback or pass one to
/// [valueForLocalX]/[indexForValue].
///
/// ## Step vs snap interval
///
/// [step] is an absolute value delta (for example `4` over `0..10`).
/// [divisions] declares a count of equal intervals across the range and
/// resolves to a snap interval of `(max - min) / divisions` (for example 10
/// divisions over `0..1` snap on `0.1`). The two are mutually exclusive; both
/// snap to a grid anchored at [min], rounded with `round()` (half away from
/// zero), then clamped into `[min, max]`. [snapInterval] exposes the resolved
/// grid spacing. When neither is set, pointer/fraction input is continuous and
/// arrow keys step by one track cell (`range / (extent - 1)`, or `0` when no
/// usable extent exists).
///
/// [pageIncrement] is the PageUp/PageDown distance: an explicit [pageStep]
/// when supplied, otherwise `max(range / 10, snapInterval)` so paging always
/// moves at least one snap interval and roughly ten percent of the range.
///
/// ## Controlled mode
///
/// In uncontrolled mode ([controlled] false) user actions update [value]
/// immediately. In controlled mode the host owns the committed value: actions
/// compute a snapped proposal without mutating [value]; the host commits by
/// calling [setValue]. User actions report proposals through [onChanged] or,
/// when no callback is supplied, as `Emit(RangeChangedMsg)` effects on the
/// returned [Handled] result. [setValue] is the programmatic sync point and
/// never invokes [onChanged] or emits a proposal.
///
/// Keyboard handling preserves slider conventions: left/down decrement,
/// right/up increment, Home/End jump to bounds, and PageUp/PageDown move by
/// [pageIncrement] (PageUp increases). Modified and release keys bubble.
///
/// {@category TUI}
final class RangeBehavior implements KeyHandling, DisposableBehavior {
  /// Creates a bounded range behavior.
  ///
  /// [value] is snapped and clamped at construction. [step] and [divisions]
  /// are mutually exclusive snap-grid declarations; see the class docs.
  /// [pageStep] overrides the derived [pageIncrement]. [trackExtent] is an
  /// optional callback returning the host's track extent in cells; it is used
  /// for the arrow-step fallback and for [valueForLocalX]/[indexForValue]
  /// when no explicit `extent` argument is passed.
  RangeBehavior({
    double value = 0,
    this.min = 0,
    this.max = 1,
    this.step,
    this.divisions,
    this.pageStep,
    this.format,
    this.enabled = true,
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
       assert(pageStep == null || pageStep > 0) {
    _value = snapValue(value);
  }

  /// Lower bound.
  final double min;

  /// Upper bound.
  final double max;

  /// Optional absolute value step (snap grid and arrow increment).
  final double? step;

  /// Optional count of equal snap intervals across the range.
  ///
  /// Resolves to [snapInterval] `= range / divisions`. Mutually exclusive with
  /// [step].
  final int? divisions;

  /// Optional explicit PageUp/PageDown increment.
  final double? pageStep;

  /// Optional value formatter used by [formatValue].
  final String Function(double value)? format;

  /// Whether input changes are allowed.
  bool enabled;

  /// Whether the host owns the committed value.
  final bool controlled;

  /// Called with every changed proposal from user actions.
  ///
  /// Does not fire for programmatic [setValue]. When `null`, user actions
  /// report proposals as `Emit(RangeChangedMsg)` effects instead.
  final void Function(double value)? onChanged;

  /// Host-supplied track extent in cells, or `null` when the host passes an
  /// extent per call.
  final int Function()? trackExtent;

  late double _value;
  bool _disposed = false;

  /// Current snapped/clamped value.
  double get value => _value;

  /// Range width (`max - min`, never negative).
  double get range => max - min;

  /// Whether the behavior accepts input (`enabled && max > min`).
  bool get isEnabled => enabled && max > min;

  /// Whether this behavior has been disposed.
  bool get isDisposed => _disposed;

  /// Resolved snap-grid interval anchored at [min], or `null` when continuous.
  double? get snapInterval {
    final explicit = step;
    if (explicit != null && explicit > 0) return explicit;
    final count = divisions;
    if (count != null && count > 0 && range > 0) return range / count;
    return null;
  }

  /// Arrow-key movement distance.
  ///
  /// Uses the [step]/[divisions] snap interval when declared, otherwise one
  /// track cell (`range / (extent - 1)`); `0` when the range or extent cannot
  /// move.
  double get effectiveStep {
    final snap = snapInterval;
    if (snap != null && snap > 0) return snap;
    final extent = _extent(null);
    if (extent <= 1 || range <= 0) return 0;
    return range / (extent - 1);
  }

  /// Effective PageUp/PageDown increment.
  ///
  /// Explicit [pageStep] when supplied; otherwise `max(range / 10,
  /// snapInterval)` (or `range / 10` when continuous). `0` for an empty range.
  double get pageIncrement {
    final explicit = pageStep;
    if (explicit != null && explicit > 0) return explicit;
    if (range <= 0) return 0;
    final snap = snapInterval;
    final tenPercent = range / 10;
    if (snap != null && snap > tenPercent) return snap;
    return tenPercent;
  }

  /// Clamps [value] into `[min, max]`; degenerate ranges collapse to [min].
  double clampValue(double value) {
    if (max <= min) return min;
    return value.clamp(min, max).toDouble();
  }

  /// Clamps and snaps [value] to the grid anchored at [min].
  ///
  /// Rounding uses `round()` (half away from zero) on `(value - min) /
  /// snapInterval`, then clamps into bounds. No grid (continuous mode) or a
  /// degenerate range returns the clamped value unchanged.
  double snapValue(double value) {
    final clamped = clampValue(value);
    final interval = snapInterval;
    if (interval == null || interval <= 0 || range <= 0) return clamped;
    final snapped = ((clamped - min) / interval).round() * interval + min;
    return clampValue(snapped);
  }

  /// Value for normalized pointer [fraction] in `0..1`.
  ///
  /// Fractions below `0` clamp to [min], fractions above `1` clamp to [max],
  /// and the result is snapped through [snapValue]. NaN is treated as `0`
  /// (that is, [min]).
  double valueForFraction(double fraction) {
    if (range <= 0) return snapValue(min);
    final t = fraction.isNaN ? 0.0 : fraction.clamp(0.0, 1.0);
    return snapValue(min + range * t);
  }

  /// Normalized fraction in `0..1` for [value].
  ///
  /// Degenerate ranges return `0`. Out-of-range values clamp to the bounds.
  double fractionForValue(double value) {
    if (range <= 0) return 0;
    return ((clampValue(value) - min) / range).clamp(0.0, 1.0);
  }

  /// Value for track-local position [localX] across a track of [extent] cells.
  ///
  /// [localX] may be fractional (widget drag coordinates) or integer (cell
  /// clicks). Position `0` maps to [min], `extent - 1` maps to [max], values
  /// outside clamp to the track ends, and the result is snapped. A track with
  /// at most one cell or a degenerate range resolves to `snapValue(min)`.
  ///
  /// [extent] defaults to the [trackExtent] callback; when neither supplies an
  /// extent, the behavior uses `1`.
  double valueForLocalX(num localX, {int? extent}) {
    final cells = _extent(extent);
    if (cells <= 1 || range <= 0) return snapValue(min);
    final x = localX.clamp(0, cells - 1).toDouble();
    return valueForFraction(x / (cells - 1));
  }

  /// Track cell index for [value] across a track of [extent] cells.
  ///
  /// Mirrors slider thumb placement: rounds `fractionForValue(value) *
  /// (extent - 1)` and clamps into `0..extent - 1`. A one-cell track or a
  /// degenerate range returns `0`. [extent] defaults to [trackExtent], then
  /// `1`.
  int indexForValue(double value, {int? extent}) {
    final cells = _extent(extent);
    if (cells <= 1 || range <= 0) return 0;
    final normalized = fractionForValue(value);
    return (normalized * (cells - 1)).round().clamp(0, cells - 1);
  }

  /// Formats [value] with [format], falling back to trimmed numeric text.
  ///
  /// The fallback prints integral values without a decimal point and otherwise
  /// trims trailing zeros from at most three decimal places (matching the TEA
  /// slider display).
  String formatValue(double value) {
    final callback = format;
    if (callback != null) return callback(value);
    return defaultFormat(value);
  }

  /// Default numeric formatter used when [format] is `null`.
  static String defaultFormat(double value) {
    if (!value.isFinite) return value.toString();
    if (value == value.roundToDouble()) return value.toInt().toString();
    final fixed = value.toStringAsFixed(3);
    return fixed
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
  }

  /// Programmatic sync point: sets [value] to the snapped/clamped [next].
  ///
  /// Never invokes [onChanged] and never emits a proposal, in either
  /// controlled or uncontrolled mode. Returns whether the committed value
  /// changed.
  bool setValue(double next) {
    if (_disposed) return false;
    final snapped = snapValue(next);
    final changed = (snapped - _value).abs() >= _sameValueEpsilon;
    _value = snapped;
    return changed;
  }

  /// Proposes [next] as a user-driven change.
  ///
  /// Returns the proposal message, or `null` when disabled, disposed, or
  /// unchanged. In uncontrolled mode the behavior commits the snapped value;
  /// in controlled mode [value] stays unchanged until the host calls
  /// [setValue]. Invokes [onChanged] when supplied. Disabled behaviors reject
  /// proposals without mutating.
  RangeChangedMsg? proposeValue(double next) {
    if (_disposed || !isEnabled) return null;
    final snapped = snapValue(next);
    if ((snapped - _value).abs() < _sameValueEpsilon) return null;
    if (!controlled) _value = snapped;
    final proposal = RangeChangedMsg(snapped);
    onChanged?.call(snapped);
    return proposal;
  }

  /// Proposes one arrow step up.
  RangeChangedMsg? increment() => proposeValue(_value + effectiveStep);

  /// Proposes one arrow step down.
  RangeChangedMsg? decrement() => proposeValue(_value - effectiveStep);

  /// Proposes [min].
  RangeChangedMsg? goToMin() => proposeValue(min);

  /// Proposes [max].
  RangeChangedMsg? goToMax() => proposeValue(max);

  /// Proposes one page increment up.
  RangeChangedMsg? pageUp() => proposeValue(_value + pageIncrement);

  /// Proposes one page increment down.
  RangeChangedMsg? pageDown() => proposeValue(_value - pageIncrement);

  /// Proposes the value at track-local position [localX].
  RangeChangedMsg? clickAt(num localX, {int? extent}) =>
      proposeValue(valueForLocalX(localX, extent: extent));

  /// Proposes the value at normalized pointer fraction [fraction].
  RangeChangedMsg? clickAtFraction(double fraction) =>
      proposeValue(valueForFraction(fraction));

  @override
  DispatchResult onKey(KeyMsg msg, BehaviorContext context) {
    if (_disposed || !isEnabled || !context.isFocused) return const Bubble();
    final key = msg.key;
    if (key.isRelease) return const Bubble();
    if (key.ctrl || key.alt || key.meta || key.hyper || key.superKey) {
      return const Bubble();
    }
    final RangeChangedMsg? proposal;
    switch (key.type) {
      case KeyType.left:
      case KeyType.down:
        proposal = decrement();
      case KeyType.right:
      case KeyType.up:
        proposal = increment();
      case KeyType.home:
        proposal = goToMin();
      case KeyType.end:
        proposal = goToMax();
      case KeyType.pageUp:
        proposal = pageUp();
      case KeyType.pageDown:
        proposal = pageDown();
      default:
        return const Bubble();
    }
    if (proposal == null) return const Handled();
    context.requestRebuild();
    // F1 pattern: onChanged receives the proposal; without a callback, report
    // it as Emit(RangeChangedMsg) for the host to deliver. Programmatic
    // setValue never reaches this path.
    if (onChanged == null) {
      return Handled(effects: <BehaviorEffect>[Emit(proposal)]);
    }
    return const Handled();
  }

  /// Disposes the behavior; later operations are inert.
  @override
  void dispose() {
    _disposed = true;
  }

  int _extent(int? extent) {
    final resolved = extent ?? trackExtent?.call() ?? 1;
    return math.max(1, resolved);
  }
}

const double _sameValueEpsilon = 1e-9;
