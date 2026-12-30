/// Helpers for partitioning a terminal [Rectangle] into view regions.
///
/// {@category Ultraviolet}
/// {@subCategory Layout}
///
/// Use [splitRect] (or `Rectangle.split`) for multi-part splits with
/// [SplitSize] specs supporting cells, percentages, grow shares, min/max
/// limits, and gaps. Use [splitHorizontal] and [splitVertical] to split a base
/// [Rectangle] into two panes. The size of the first pane is controlled by a
/// constraint: either [Fixed] for an absolute cell width/height or [Percent]
/// for proportional sizing; the second pane gets the remainder. For
/// convenience, use [ratio] as syntactic sugar for [Percent].
///
/// - [Fixed]: absolute cells (clamped to available space)
/// - [Percent]: percentage of the available dimension (0–100)
///
/// {@macro artisanal_uv_concept_overview}
/// {@macro artisanal_uv_renderer_overview}
/// {@macro artisanal_uv_events_overview}
/// {@macro artisanal_uv_performance_tips}
/// {@macro artisanal_uv_compatibility}
///
/// Example:
/// ```dart
/// // Base area (80x24 terminal cells).
/// final area = rect(0, 0, 80, 24);
///
/// // Left 20 columns; right gets the remainder.
/// final cols = splitHorizontal(area, const Fixed(20));
/// final left = cols.left;
/// final right = cols.right;
///
/// // Top 30% rows; bottom gets the remainder.
/// final rows = splitVertical(area, const Percent(30));
/// final top = rows.top;
/// final bottom = rows.bottom;
/// ```
library;

import 'dart:math' as math;

import 'geometry.dart';

/// Internal candidate data for stable fractional allocation.
final class _LargestRemainderCandidate {
  _LargestRemainderCandidate(this.index, this.remainder, this.previous);

  final int index;
  final int remainder;
  final int previous;
}

/// Layout constraints.
///
abstract interface class Constraint {
  int apply(int size);
}

/// A constraint that represents a percentage of the available size.
///
final class Percent implements Constraint {
  const Percent(this.value);

  final int value;

  @override
  int apply(int size) {
    if (value < 0) return 0;
    if (value > 100) return size;
    return (size * value) ~/ 100;
  }
}

/// Syntactic sugar for [Percent].
///
Percent ratio(int numerator, int denominator) {
  if (denominator == 0) return const Percent(0);
  return Percent((numerator * 100) ~/ denominator);
}

/// Splits [size] cells across [weights] using Largest Remainder Method.
///
/// The return values always sum to [size] and each segment receives:
/// - floor(size * weight / totalWeight) cells initially
/// - remaining cells distributed by descending fractional remainder
///
/// If multiple segments have equal remainder, ties prefer the segment that had
/// more cells on the previous frame for stable rendering across repeated
/// layouts.
List<int> splitByLargestRemainder(
  int size,
  List<int> weights, {
  List<int> previous = const [],
}) {
  final result = List<int>.filled(weights.length, 0);
  if (size <= 0 || weights.isEmpty) return result;

  var totalWeight = 0;
  final normalizedWeights = List<int>.filled(weights.length, 0);
  for (var i = 0; i < weights.length; i++) {
    final weight = weights[i];
    final clampedWeight = weight < 0 ? 0 : weight;
    normalizedWeights[i] = clampedWeight;
    totalWeight += clampedWeight;
  }

  if (totalWeight <= 0) return result;

  var floorSum = 0;
  final candidates = <_LargestRemainderCandidate>[];

  for (var i = 0; i < normalizedWeights.length; i++) {
    final weighted = size * normalizedWeights[i];
    final base = weighted ~/ totalWeight;
    final remainder = weighted % totalWeight;
    result[i] = base;
    floorSum += base;

    final previousShare = i < previous.length ? previous[i] : 0;
    candidates.add(_LargestRemainderCandidate(i, remainder, previousShare));
  }

  var remaining = size - floorSum;
  if (remaining <= 0) return result;

  candidates.sort((a, b) {
    if (a.remainder != b.remainder) return b.remainder - a.remainder;
    if (a.previous != b.previous) return b.previous - a.previous;
    return a.index - b.index;
  });

  for (var i = 0; i < remaining; i++) {
    result[candidates[i].index]++;
  }

  return result;
}

/// Splits [area] into horizontal segments using stable largest-remainder sizing.
///
/// Use [previousAllocations] to stabilize ties across consecutive layout frames.
({List<Rectangle> columns}) splitHorizontalByLargestRemainder(
  Rectangle area,
  List<int> weights, {
  List<int> previousAllocations = const [],
}) {
  final widths = splitByLargestRemainder(
    area.width,
    weights,
    previous: previousAllocations,
  );

  var x = area.minX;
  final columns = <Rectangle>[];
  for (final width in widths) {
    columns.add(
      Rectangle(minX: x, minY: area.minY, maxX: x + width, maxY: area.maxY),
    );
    x += width;
  }

  return (columns: columns);
}

/// Splits [area] into vertical segments using stable largest-remainder sizing.
///
/// Use [previousAllocations] to stabilize ties across consecutive layout frames.
({List<Rectangle> rows}) splitVerticalByLargestRemainder(
  Rectangle area,
  List<int> weights, {
  List<int> previousAllocations = const [],
}) {
  final heights = splitByLargestRemainder(
    area.height,
    weights,
    previous: previousAllocations,
  );

  var y = area.minY;
  final rows = <Rectangle>[];
  for (final height in heights) {
    rows.add(
      Rectangle(minX: area.minX, minY: y, maxX: area.maxX, maxY: y + height),
    );
    y += height;
  }

  return (rows: rows);
}

/// A constraint that represents a fixed size.
///
final class Fixed implements Constraint {
  const Fixed(this.value);

  final int value;

  @override
  int apply(int size) {
    if (value < 0) return 0;
    if (value > size) return size;
    return value;
  }
}

/// Splits [area] vertically into top/bottom.
///
({Rectangle top, Rectangle bottom}) splitVertical(
  Rectangle area,
  Constraint c,
) {
  final height = (c.apply(area.height) < area.height)
      ? c.apply(area.height)
      : area.height;
  final top = Rectangle(
    minX: area.minX,
    minY: area.minY,
    maxX: area.maxX,
    maxY: area.minY + height,
  );
  final bottom = Rectangle(
    minX: area.minX,
    minY: area.minY + height,
    maxX: area.maxX,
    maxY: area.maxY,
  );
  return (top: top, bottom: bottom);
}

/// Splits [area] horizontally into left/right.
///
({Rectangle left, Rectangle right}) splitHorizontal(
  Rectangle area,
  Constraint c,
) {
  final width = (c.apply(area.width) < area.width)
      ? c.apply(area.width)
      : area.width;
  final left = Rectangle(
    minX: area.minX,
    minY: area.minY,
    maxX: area.minX + width,
    maxY: area.maxY,
  );
  final right = Rectangle(
    minX: area.minX + width,
    minY: area.minY,
    maxX: area.maxX,
    maxY: area.maxY,
  );
  return (left: left, right: right);
}

/// Direction used by [splitRect].
///
/// The direction names describe the shape of the resulting parts, matching
/// CSS-style rows and columns.
enum SplitDirection {
  /// Horizontal bands stacked top to bottom.
  rows,

  /// Vertical bands placed left to right.
  columns,
}

/// Requested size for one part in [splitRect].
///
/// Resolution order is fixed:
/// 1. Gaps are removed from the available axis first.
/// 2. Parts with [cells] take that many cells.
/// 3. Parts with [percent] take that percentage of the gap-adjusted axis.
/// 4. Parts with [grow] divide the remaining space by weight.
///
/// [cells] takes precedence over [percent] when both are set, and [grow] adds
/// a share on top of either. [min] and [max] clamp the allocated size. Use
/// [SplitSize.cells], [SplitSize.percent], and [SplitSize.grow] for concise
/// declarations, or [SplitSize.number] for the numeric shorthand where a
/// non-negative value is cells and a negative value is a grow share.
final class SplitSize {
  /// Creates a size specification with any combination of sizing fields.
  const SplitSize({
    this.cells,
    this.percent,
    this.grow = 0,
    this.min = 0,
    this.max,
  });

  /// A fixed number of cells.
  const SplitSize.cells(int cells, {int grow = 0, int min = 0, int? max})
    : this(cells: cells, grow: grow, min: min, max: max);

  /// A percentage of the gap-adjusted available axis.
  const SplitSize.percent(int percent, {int grow = 0, int min = 0, int? max})
    : this(percent: percent, grow: grow, min: min, max: max);

  /// A weighted share of the space left after cells and percentages.
  const SplitSize.grow(int grow, {int min = 0, int? max})
    : this(grow: grow, min: min, max: max);

  /// Numeric shorthand: non-negative values are cells, negative values grow.
  factory SplitSize.number(int value) =>
      value >= 0 ? SplitSize.cells(value) : SplitSize.grow(-value);

  /// Exact cell count, or `null` when this part is percentage/grow sized.
  final int? cells;

  /// Percentage of the gap-adjusted axis, or `null` when unused.
  ///
  /// Ignored when [cells] is set.
  final int? percent;

  /// Relative share of the space left after cells and percentages.
  ///
  /// A grow share can be combined with [cells] or [percent].
  final int grow;

  /// Smallest size this part may receive, in cells.
  final int min;

  /// Largest size this part may receive, in cells, or `null` for unbounded.
  final int? max;
}

/// Splits [area] into parts along [direction] using [sizes].
///
/// Gaps are removed from the available axis first: each of the `n - 1` gaps
/// consumes [gap] cells. Fixed [SplitSize.cells] parts and
/// [SplitSize.percent] parts are sized against that gap-adjusted axis, then
/// [SplitSize.grow] parts divide what remains by weight using deterministic
/// largest-remainder rounding. Results are clamped to each part's
/// [SplitSize.min]/[SplitSize.max] and the total is clamped to [area]; when
/// parts overflow, the last parts shrink first. Each returned rectangle spans
/// the full cross axis of [area] and the returned list has the same length as
/// [sizes].
///
/// A negative [gap] throws an [ArgumentError]. Non-positive area extents
/// produce empty parts anchored at the area origin, and an empty [sizes] list
/// returns an empty list.
List<Rectangle> splitRect(
  Rectangle area,
  SplitDirection direction,
  List<SplitSize> sizes, {
  int gap = 0,
}) {
  if (gap < 0) {
    throw ArgumentError.value(gap, 'gap', 'must not be negative');
  }
  if (sizes.isEmpty) return const <Rectangle>[];

  final vertical = direction == SplitDirection.rows;
  final total = math.max(0, vertical ? area.height : area.width);
  final cross = math.max(0, vertical ? area.width : area.height);
  final count = sizes.length;
  final available = math.max(0, total - gap * (count - 1));

  final mins = List<int>.filled(count, 0);
  final maxes = List<int?>.filled(count, null);
  final weights = List<int>.filled(count, 0);
  final percents = List<int>.filled(count, 0);
  final partSizes = List<int>.filled(count, 0);
  var percentTotal = 0;

  for (var index = 0; index < count; index++) {
    final size = sizes[index];
    final min = size.min < 0 ? 0 : size.min;
    final max = size.max == null ? null : math.max(min, size.max!);
    mins[index] = min;
    maxes[index] = max;
    weights[index] = size.grow < 0 ? 0 : size.grow;

    if (size.cells != null) {
      final cells = size.cells! < 0 ? 0 : size.cells!;
      partSizes[index] = _clampSplitSize(cells, min, max);
    } else if (size.percent != null) {
      final percent = size.percent! < 0 ? 0 : size.percent!;
      percents[index] = percent;
      percentTotal += percent;
      partSizes[index] = _clampSplitSize(
        (available * percent) ~/ 100,
        min,
        max,
      );
    } else {
      partSizes[index] = 0;
    }
  }

  var used = 0;
  for (final size in partSizes) {
    used += size;
  }
  if (used < available) {
    final growIndices = <int>[];
    for (var index = 0; index < count; index++) {
      if (weights[index] > 0) growIndices.add(index);
    }
    if (growIndices.isNotEmpty) {
      _growSplitParts(partSizes, weights, maxes, growIndices, available - used);
    } else if (percentTotal >= 100) {
      var left = available - used;
      var moved = true;
      while (left > 0 && moved) {
        moved = false;
        for (var index = count - 1; index >= 0 && left > 0; index--) {
          final max = maxes[index];
          if (percents[index] > 0 && (max == null || partSizes[index] < max)) {
            partSizes[index]++;
            left--;
            moved = true;
          }
        }
      }
    }
  }

  for (var index = 0; index < count; index++) {
    partSizes[index] = _clampSplitSize(
      partSizes[index],
      mins[index],
      maxes[index],
    );
  }

  var usedTotal = 0;
  for (final size in partSizes) {
    usedTotal += size;
  }
  var excess = usedTotal - available;
  for (var index = count - 1; index >= 0 && excess > 0; index--) {
    final room = partSizes[index] - mins[index];
    if (room <= 0) continue;
    final take = room < excess ? room : excess;
    partSizes[index] -= take;
    excess -= take;
  }

  final result = <Rectangle>[];
  var cursor = 0;
  for (var index = 0; index < count; index++) {
    final start = cursor < total ? cursor : total;
    final length = math.min(partSizes[index], total - start);
    if (vertical) {
      result.add(
        Rectangle(
          minX: area.minX,
          minY: area.minY + start,
          maxX: area.minX + cross,
          maxY: area.minY + start + length,
        ),
      );
    } else {
      result.add(
        Rectangle(
          minX: area.minX + start,
          minY: area.minY,
          maxX: area.minX + start + length,
          maxY: area.minY + cross,
        ),
      );
    }
    cursor = start + length + gap;
  }
  return result;
}

/// Splits this rectangle into parts along [direction].
///
/// Convenience wrapper for [splitRect].
extension RectangleSplit on Rectangle {
  /// Splits this rectangle using [sizes] and an optional [gap] between parts.
  List<Rectangle> split(
    SplitDirection direction,
    List<SplitSize> sizes, {
    int gap = 0,
  }) => splitRect(this, direction, sizes, gap: gap);
}

int _clampSplitSize(int value, int min, int? max) {
  var result = value < min ? min : value;
  if (max != null && result > max) result = max;
  return result;
}

void _growSplitParts(
  List<int> sizes,
  List<int> weights,
  List<int?> maxes,
  List<int> indices,
  int amount,
) {
  var pool = amount;
  while (pool > 0) {
    final active = <int>[];
    final activeWeights = <int>[];
    for (final index in indices) {
      final max = maxes[index];
      if (weights[index] > 0 && (max == null || sizes[index] < max)) {
        active.add(index);
        activeWeights.add(weights[index]);
      }
    }
    if (active.isEmpty) return;

    final shares = splitByLargestRemainder(pool, activeWeights);
    var given = 0;
    var capped = false;
    for (var slot = 0; slot < active.length; slot++) {
      final index = active[slot];
      final max = maxes[index];
      var take = shares[slot];
      if (max != null) {
        final room = max - sizes[index];
        if (take > room) {
          take = room;
          capped = true;
        }
      }
      if (take < 0) take = 0;
      sizes[index] += take;
      given += take;
    }
    pool -= given;
    if (!capped) return;
  }
}

/// Returns a new [Rectangle] centered within [area] with [width] and [height].
///
Rectangle centerRect(Rectangle area, int width, int height) {
  final centerX = area.minX + area.width ~/ 2;
  final centerY = area.minY + area.height ~/ 2;
  final minX = centerX - width ~/ 2;
  final minY = centerY - height ~/ 2;
  return rect(minX, minY, width, height);
}

/// Returns a new [Rectangle] at the top-left of [area] with [width] and [height].
///
Rectangle topLeftRect(Rectangle area, int width, int height) {
  return rect(area.minX, area.minY, width, height).intersect(area);
}

/// Returns a new [Rectangle] at the top-center of [area] with [width] and [height].
///
Rectangle topCenterRect(Rectangle area, int width, int height) {
  final centerX = area.minX + area.width ~/ 2;
  final minX = centerX - width ~/ 2;
  return rect(minX, area.minY, width, height).intersect(area);
}

/// Returns a new [Rectangle] at the top-right of [area] with [width] and [height].
///
Rectangle topRightRect(Rectangle area, int width, int height) {
  return rect(area.maxX - width, area.minY, width, height).intersect(area);
}

/// Returns a new [Rectangle] at the right-center of [area] with [width] and [height].
///
Rectangle rightCenterRect(Rectangle area, int width, int height) {
  final centerY = area.minY + area.height ~/ 2;
  final minY = centerY - height ~/ 2;
  return rect(area.maxX - width, minY, width, height).intersect(area);
}

/// Returns a new [Rectangle] at the left-center of [area] with [width] and [height].
///
Rectangle leftCenterRect(Rectangle area, int width, int height) {
  final centerY = area.minY + area.height ~/ 2;
  final minY = centerY - height ~/ 2;
  return rect(area.minX, minY, width, height).intersect(area);
}

/// Returns a new [Rectangle] at the bottom-left of [area] with [width] and [height].
///
Rectangle bottomLeftRect(Rectangle area, int width, int height) {
  return rect(area.minX, area.maxY - height, width, height).intersect(area);
}

/// Returns a new [Rectangle] at the bottom-center of [area] with [width] and [height].
///
Rectangle bottomCenterRect(Rectangle area, int width, int height) {
  final centerX = area.minX + area.width ~/ 2;
  final minX = centerX - width ~/ 2;
  return rect(minX, area.maxY - height, width, height).intersect(area);
}

/// Returns a new [Rectangle] at the bottom-right of [area] with [width] and [height].
///
Rectangle bottomRightRect(Rectangle area, int width, int height) {
  return rect(
    area.maxX - width,
    area.maxY - height,
    width,
    height,
  ).intersect(area);
}
