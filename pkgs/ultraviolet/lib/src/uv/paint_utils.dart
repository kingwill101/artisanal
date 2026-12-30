/// Internal normalization helpers shared by draw painters.
///
/// Not exported from the package barrels.
library;

/// Validates explicit bounds and computes the effective normalization range
/// for a sequence of numeric values.
///
/// Explicit [min]/[max] bounds must be finite and ordered when both are given.
/// Missing values and non-finite values are ignored. When only one explicit
/// bound is supplied, the other is taken from the data unless that would invert
/// the range. With no finite data the range defaults to `0..1`.
({double min, double max}) resolveValueRange(
  Iterable<num?> values, {
  double? min,
  double? max,
}) {
  if (min != null && !min.isFinite) {
    throw ArgumentError.value(min, 'min', 'must be finite');
  }
  if (max != null && !max.isFinite) {
    throw ArgumentError.value(max, 'max', 'must be finite');
  }
  if (min != null && max != null && min > max) {
    throw ArgumentError('min must be less than or equal to max');
  }

  var dataMin = double.infinity;
  var dataMax = double.negativeInfinity;
  var hasFinite = false;
  for (final raw in values) {
    if (raw == null) continue;
    final value = raw.toDouble();
    if (!value.isFinite) continue;
    hasFinite = true;
    if (value < dataMin) dataMin = value;
    if (value > dataMax) dataMax = value;
  }

  if (min != null && max != null) {
    return (min: min, max: max);
  }
  if (min != null) {
    return (min: min, max: hasFinite && dataMax >= min ? dataMax : min);
  }
  if (max != null) {
    return (min: hasFinite && dataMin <= max ? dataMin : max, max: max);
  }
  if (hasFinite) {
    return (min: dataMin, max: dataMax);
  }
  return (min: 0, max: 1);
}

/// Normalizes [value] into `[0, 1]`, or returns `null` for gaps.
///
/// `null` and non-finite values are gaps. Values outside the range are clamped
/// to its edges. A flat range (`max <= min`) maps finite values to `0.0`.
double? normalizeValue(num? value, double min, double max) {
  if (value == null) return null;
  final number = value.toDouble();
  if (!number.isFinite) return null;
  final range = max - min;
  if (range <= 0) return 0.0;
  final normalized = (number - min) / range;
  if (normalized < 0) return 0.0;
  if (normalized > 1) return 1.0;
  return normalized;
}
