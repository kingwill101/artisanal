import 'package:ultraviolet/core.dart' as ultraviolet;

import 'view.dart';

/// Axis used by [FrameLayout.split].
enum FrameAxis {
  /// Divide the area into left-to-right columns.
  horizontal,

  /// Divide the area into top-to-bottom rows.
  vertical,
}

/// Space removed from the edges of a [FrameArea] before layout.
final class FrameInsets {
  /// Creates explicit edge insets.
  const FrameInsets({
    this.left = 0,
    this.top = 0,
    this.right = 0,
    this.bottom = 0,
  }) : assert(left >= 0),
       assert(top >= 0),
       assert(right >= 0),
       assert(bottom >= 0);

  /// Creates equal insets on every edge.
  const FrameInsets.all(int value)
    : assert(value >= 0),
      left = value,
      top = value,
      right = value,
      bottom = value;

  /// Left inset in cells.
  final int left;

  /// Top inset in cells.
  final int top;

  /// Right inset in cells.
  final int right;

  /// Bottom inset in cells.
  final int bottom;
}

/// A requested size along one axis of a [FrameLayout].
///
/// Constraints support optional [min]/[max] limits and a [grow] weight that
/// adds a share of the leftover space on top of a length or percentage.
sealed class FrameConstraint {
  const FrameConstraint({this.grow = 0, this.min = 0, this.max})
    : assert(grow >= 0),
      assert(min >= 0),
      assert(max == null || max >= min);

  /// Relative share of space left after fixed sizes and percentages.
  final int grow;

  /// Smallest size this constraint may receive, in cells.
  final int min;

  /// Largest size this constraint may receive, in cells, or `null`.
  final int? max;
}

/// A fixed number of terminal cells.
final class FrameLength extends FrameConstraint {
  /// Creates a fixed-length constraint.
  const FrameLength(this.cells, {super.grow, super.min, super.max})
    : assert(cells >= 0);

  /// Requested cells.
  final int cells;
}

/// A percentage of the axis left after gaps.
final class FramePercentage extends FrameConstraint {
  /// Creates a percentage constraint between zero and 100.
  const FramePercentage(this.percent, {super.grow, super.min, super.max})
    : assert(percent >= 0 && percent <= 100);

  /// Requested percentage.
  final int percent;
}

/// A weighted share of space left after fixed sizes and percentages.
final class FrameFill extends FrameConstraint {
  /// Creates a weighted fill constraint.
  const FrameFill([int flex = 1]) : this._(flex, 0, null);

  /// Creates a weighted fill constraint with minimum and maximum limits.
  const FrameFill.bounded({int flex = 1, int min = 0, int? max})
    : this._(flex, min, max);

  const FrameFill._(this.flex, int min, int? max)
    : assert(flex > 0),
      super(grow: flex, min: min, max: max);

  /// Relative share of remaining cells.
  final int flex;
}

/// Pure helpers for splitting terminal frame areas.
///
/// Gaps are removed from the available axis first. Fixed lengths take their
/// cells and percentages take that percentage of the gap-adjusted axis;
/// fills then divide what remains. Limits clamp each part, and if parts
/// overflow the available space, the later parts shrink first. Allocation is
/// delegated to Ultraviolet's [ultraviolet.splitRect] so frame layout and
/// rectangle geometry share one algorithm. Weighted-fill rounding remainders
/// are assigned deterministically in declaration order.
abstract final class FrameLayout {
  /// Splits [area] into left-to-right columns.
  static List<FrameArea> horizontal(
    FrameArea area,
    List<FrameConstraint> constraints, {
    int gap = 0,
    FrameInsets insets = const FrameInsets(),
  }) => split(
    area,
    constraints,
    axis: FrameAxis.horizontal,
    gap: gap,
    insets: insets,
  );

  /// Splits [area] into top-to-bottom rows.
  static List<FrameArea> vertical(
    FrameArea area,
    List<FrameConstraint> constraints, {
    int gap = 0,
    FrameInsets insets = const FrameInsets(),
  }) => split(
    area,
    constraints,
    axis: FrameAxis.vertical,
    gap: gap,
    insets: insets,
  );

  /// Splits [area] along [axis].
  static List<FrameArea> split(
    FrameArea area,
    List<FrameConstraint> constraints, {
    required FrameAxis axis,
    int gap = 0,
    FrameInsets insets = const FrameInsets(),
  }) {
    if (gap < 0) {
      throw ArgumentError.value(gap, 'gap', 'must not be negative');
    }
    if (constraints.isEmpty) return const <FrameArea>[];

    final inner = _inset(area, insets);
    final sizes = <ultraviolet.SplitSize>[
      for (final constraint in constraints)
        switch (constraint) {
          FrameLength(:final cells, :final grow, :final min, :final max) =>
            ultraviolet.SplitSize(cells: cells, grow: grow, min: min, max: max),
          FramePercentage(
            :final percent,
            :final grow,
            :final min,
            :final max,
          ) =>
            ultraviolet.SplitSize(
              percent: percent,
              grow: grow,
              min: min,
              max: max,
            ),
          FrameFill(:final flex, :final min, :final max) =>
            ultraviolet.SplitSize(grow: flex, min: min, max: max),
        },
    ];
    final parts = ultraviolet.splitRect(
      ultraviolet.Rectangle(
        minX: inner.x,
        minY: inner.y,
        maxX: inner.right,
        maxY: inner.bottom,
      ),
      axis == FrameAxis.horizontal
          ? ultraviolet.SplitDirection.columns
          : ultraviolet.SplitDirection.rows,
      sizes,
      gap: gap,
    );
    return List<FrameArea>.generate(
      parts.length,
      (index) => _fromUltraviolet(parts[index]),
      growable: false,
    );
  }

  static FrameArea _inset(FrameArea area, FrameInsets insets) {
    return area.inset(
      left: insets.left,
      top: insets.top,
      right: insets.right,
      bottom: insets.bottom,
    );
  }

  static FrameArea _fromUltraviolet(ultraviolet.Rectangle area) {
    return FrameArea(area.minX, area.minY, area.width, area.height);
  }
}
