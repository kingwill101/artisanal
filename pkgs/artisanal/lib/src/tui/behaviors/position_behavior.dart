/// Pure popup placement math: anchor, desired size, bounds -> positioned rect.
///
/// Placement is host-agnostic and uses integer terminal cells with
/// inclusive-exclusive bounds, matching the renderer's coordinate model.
///
/// {@category TUI}
library;

import 'dart:math' as math;

/// Integer cell rectangle with inclusive top-left and exclusive bottom-right
/// corners: `[x, right) x [y, bottom)`.
///
/// {@category TUI}
final class PopupRect {
  /// Creates a rectangle at ([x], [y]) with [width] and [height] cells.
  const PopupRect({
    required this.x,
    required this.y,
    required this.width,
    required this.height,
  }) : assert(width >= 0, 'width must not be negative'),
       assert(height >= 0, 'height must not be negative');

  /// Creates a rectangle from left/top/right/bottom edges.
  const PopupRect.fromLTRB({
    required int left,
    required int top,
    required int right,
    required int bottom,
  }) : this(x: left, y: top, width: right - left, height: bottom - top);

  /// Left edge (column).
  final int x;

  /// Top edge (row).
  final int y;

  /// Width in cells.
  final int width;

  /// Height in cells.
  final int height;

  /// Exclusive right edge.
  int get right => x + width;

  /// Exclusive bottom edge.
  int get bottom => y + height;

  /// Whether cell ([px], [py]) lies inside this rectangle.
  bool contains(int px, int py) =>
      px >= x && px < right && py >= y && py < bottom;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PopupRect &&
          x == other.x &&
          y == other.y &&
          width == other.width &&
          height == other.height;

  @override
  int get hashCode => Object.hash(x, y, width, height);

  @override
  String toString() => 'PopupRect($x, $y, ${width}x$height)';
}

/// Preferred side of the anchor for a popup.
///
/// {@category TUI}
enum PopupSide {
  /// Below the anchor.
  below,

  /// Above the anchor.
  above,

  /// To the right of the anchor.
  right,

  /// To the left of the anchor.
  left,
}

/// Cross-axis alignment of a popup relative to its anchor.
///
/// For [PopupSide.below]/[PopupSide.above] alignment runs horizontally; for
/// [PopupSide.right]/[PopupSide.left] it runs vertically.
///
/// {@category TUI}
enum PopupAlign {
  /// Align the leading edge with the anchor's leading edge.
  start,

  /// Center on the anchor.
  center,

  /// Align the trailing edge with the anchor's trailing edge.
  end,
}

/// Result of placing a popup: final [rect] plus placement evidence.
///
/// {@category TUI}
final class PopupPlacement {
  /// Creates a placement result.
  const PopupPlacement({
    required this.rect,
    required this.side,
    required this.align,
    required this.flipped,
    required this.clamped,
    required this.fitted,
  });

  /// Final rectangle within (or clamped to) the bounds.
  final PopupRect rect;

  /// Side actually used.
  final PopupSide side;

  /// Cross-axis alignment requested for the placement.
  final PopupAlign align;

  /// Whether [side] differs from the first preferred side (a flip).
  final bool flipped;

  /// Whether the rect position was clamped into the bounds.
  final bool clamped;

  /// Whether the desired size was shrunk to fit the bounds.
  final bool fitted;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PopupPlacement &&
          rect == other.rect &&
          side == other.side &&
          align == other.align &&
          flipped == other.flipped &&
          clamped == other.clamped &&
          fitted == other.fitted;

  @override
  int get hashCode => Object.hash(rect, side, align, flipped, clamped, fitted);

  @override
  String toString() =>
      'PopupPlacement($rect, side: $side, align: $align, '
      'flipped: $flipped, clamped: $clamped, fitted: $fitted)';
}

/// Places a popup rect beside an anchor within bounds.
///
/// Preferences are tried in order: [sidePreference], then [alignment],
/// [offset], [fit], and [clamp]. The first side whose candidate rect fits
/// inside bounds wins; otherwise the first preferred side is used and, when
/// [clamp] is true, the position is clamped into bounds. When [fit] is true
/// the desired size is shrunk to the bounds first.
///
/// This class is pure and has no host state; hosts call [place] whenever an
/// anchor, content size, or viewport changes.
///
/// {@category TUI}
final class PositionBehavior {
  /// Creates placement preferences.
  const PositionBehavior({
    this.sidePreference = const <PopupSide>[
      PopupSide.below,
      PopupSide.above,
      PopupSide.right,
      PopupSide.left,
    ],
    this.alignment = PopupAlign.start,
    this.offset = 0,
    this.fit = true,
    this.clamp = true,
  }) : assert(offset >= 0, 'offset must not be negative');

  /// Sides to try in order; empty falls back to [PopupSide.below].
  final List<PopupSide> sidePreference;

  /// Cross-axis alignment relative to the anchor.
  final PopupAlign alignment;

  /// Gap in cells between the anchor and the popup.
  final int offset;

  /// Whether to shrink the desired size to the bounds.
  final bool fit;

  /// Whether to clamp a non-fitting position into the bounds.
  final bool clamp;

  /// Computes a placement for a popup of [width] x [height] anchored at
  /// [anchor] inside [bounds].
  PopupPlacement place({
    required PopupRect anchor,
    required int width,
    required int height,
    required PopupRect bounds,
  }) {
    if (width < 0) {
      throw ArgumentError.value(width, 'width', 'must not be negative');
    }
    if (height < 0) {
      throw ArgumentError.value(height, 'height', 'must not be negative');
    }

    final w = fit ? math.min(width, bounds.width) : width;
    final h = fit ? math.min(height, bounds.height) : height;
    final fitted = w != width || h != height;
    final sides = sidePreference.isEmpty
        ? const <PopupSide>[PopupSide.below]
        : sidePreference;
    final primary = sides.first;

    for (final side in sides) {
      final candidate = _candidateFor(side, anchor, w, h);
      if (_fits(candidate.x, candidate.y, w, h, bounds)) {
        return PopupPlacement(
          rect: PopupRect(x: candidate.x, y: candidate.y, width: w, height: h),
          side: side,
          align: alignment,
          flipped: side != primary,
          clamped: false,
          fitted: fitted,
        );
      }
    }

    final candidate = _candidateFor(primary, anchor, w, h);
    var x = candidate.x;
    var y = candidate.y;
    var clamped = false;
    if (clamp) {
      // When the popup itself is larger than the bounds, keep its left/top
      // edge at the bounds origin rather than inverting the clamp range.
      final spareW = bounds.width - w;
      final spareH = bounds.height - h;
      final maxX = bounds.x + (spareW > 0 ? spareW : 0);
      final maxY = bounds.y + (spareH > 0 ? spareH : 0);
      final clampedX = _clamp(x, bounds.x, maxX);
      final clampedY = _clamp(y, bounds.y, maxY);
      clamped = clampedX != x || clampedY != y;
      x = clampedX;
      y = clampedY;
    }
    return PopupPlacement(
      rect: PopupRect(x: x, y: y, width: w, height: h),
      side: primary,
      align: alignment,
      flipped: false,
      clamped: clamped,
      fitted: fitted,
    );
  }

  ({int x, int y}) _candidateFor(
    PopupSide side,
    PopupRect anchor,
    int w,
    int h,
  ) {
    return switch (side) {
      PopupSide.below => (x: _alignX(anchor, w), y: anchor.bottom + offset),
      PopupSide.above => (x: _alignX(anchor, w), y: anchor.y - offset - h),
      PopupSide.right => (x: anchor.right + offset, y: _alignY(anchor, h)),
      PopupSide.left => (x: anchor.x - offset - w, y: _alignY(anchor, h)),
    };
  }

  int _alignX(PopupRect anchor, int w) => switch (alignment) {
    PopupAlign.start => anchor.x,
    PopupAlign.center => anchor.x + ((anchor.width - w) / 2).floor(),
    PopupAlign.end => anchor.right - w,
  };

  int _alignY(PopupRect anchor, int h) => switch (alignment) {
    PopupAlign.start => anchor.y,
    PopupAlign.center => anchor.y + ((anchor.height - h) / 2).floor(),
    PopupAlign.end => anchor.bottom - h,
  };

  bool _fits(int x, int y, int w, int h, PopupRect bounds) =>
      x >= bounds.x &&
      y >= bounds.y &&
      x + w <= bounds.right &&
      y + h <= bounds.bottom;

  int _clamp(int value, int min, int max) {
    if (value < min) return min;
    if (value > max) return max;
    return value;
  }
}
