/// Minimal render objects for layout/pipeline experimentation.
library;

import 'dart:math' as math;

import 'render_object.dart';
import '../layout/enums.dart'
    show Axis, CrossAxisAlignment, FlexFit, MainAxisAlignment, MainAxisSize;
import '../layout/geometry.dart' show BoxConstraints, Size, Offset;

import 'package:artisanal/style.dart'
    show Layout, Style, HorizontalAlign, VerticalAlign;
import 'package:artisanal/runtime.dart' show TuiTrace, TraceTag;

/// Produces text after accounting for the width available during layout
/// and the ambient background brightness at layout time.
typedef ConstrainedTextBuilder = String Function(
  int maxWidth,
  bool hasDarkBackground,
);

class _RenderChildPaintCache {
  const _RenderChildPaintCache({required this.text, required this.size});

  final String text;
  final Size size;
}

/// Renders a text string with constraints.
class RenderText extends RenderBox {
  RenderText({
    required this.text,
    this.softWrap = true,
    this.constrainedTextBuilder,
    this.textBuilder,
    this.ellipsizeToConstraint = false,
  });

  String text;
  bool softWrap;

  /// Rebuilds [text] for the ambient brightness at layout time.
  ///
  /// Widgets whose styles contain adaptive colors set this so the first
  /// paint resolves brightness from the mounted element chain instead of
  /// the value captured at create/update time.
  String Function(bool hasDarkBackground)? textBuilder;

  /// When true, lines wider than the allocated width are truncated
  /// with an ellipsis at paint time instead of hard-clipped. Set
  /// by [Text] for ellipsis overflow without an explicit maxWidth,
  /// so flex-allocated widths ellipsize titles/labels correctly.
  bool ellipsizeToConstraint;

  /// Optional renderer for text whose structure must be rebuilt around
  /// wrapped content, such as a [Style] border or padding box.
  ConstrainedTextBuilder? constrainedTextBuilder;

  /// Text after wrapping to constraint width (computed during layout).
  String? _wrappedText;
  String? _lastText;
  bool? _lastSoftWrap;
  int? _lastWrapWidth;
  ConstrainedTextBuilder? _lastConstrainedTextBuilder;
  int? _cachedTextWidth;
  int? _cachedTextHeight;

  @override
  void layout(BoxConstraints constraints) {
    super.layout(constraints);

    final builder = textBuilder;
    if (builder != null) {
      final built = builder(brightnessOf(this));
      if (built != text) text = built;
    }

    // Wrap text to the constraint width when softWrap is enabled and the
    // width is bounded.  Without this, long text would be silently clipped
    // during paint() instead of reflowing to multiple lines.
    final wrapWidth = softWrap && constraints.hasBoundedWidth
        ? constraints.maxWidth.toInt()
        : null;
    if (_wrappedText == null ||
        _lastText != text ||
        _lastSoftWrap != softWrap ||
        _lastWrapWidth != wrapWidth ||
        _lastConstrainedTextBuilder != constrainedTextBuilder) {
      if (wrapWidth != null && wrapWidth > 0) {
        _wrappedText =
            constrainedTextBuilder?.call(wrapWidth, brightnessOf(this)) ??
            Layout.wrapLines(text, wrapWidth);
      } else {
        _wrappedText = text;
      }
      _lastText = text;
      _lastSoftWrap = softWrap;
      _lastWrapWidth = wrapWidth;
      _lastConstrainedTextBuilder = constrainedTextBuilder;
      _cachedTextWidth = Layout.getWidth(_wrappedText!);
      _cachedTextHeight = Layout.getHeight(_wrappedText!);
    }

    final width = (_cachedTextWidth ?? Layout.getWidth(_wrappedText!))
        .toDouble();
    final height = (_cachedTextHeight ?? Layout.getHeight(_wrappedText!))
        .toDouble();
    size = constraints.constrain(Size(width, height));
  }

  @override
  String paint() {
    final wrapped = _wrappedText ?? text;
    final maxW = size.width.toInt();
    final textW = identical(wrapped, _wrappedText)
        ? (_cachedTextWidth ?? Layout.getWidth(wrapped))
        : Layout.getWidth(wrapped);
    if (textW <= maxW) return wrapped;
    // Clip lines that exceed the constrained width. With
    // ellipsizeToConstraint the clip appends an ellipsis (the
    // widget asked for ellipsis overflow); otherwise it is a hard
    // truncation, mirroring Flutter's behaviour where paint output
    // is clipped to the widget's reported size.
    final tail = ellipsizeToConstraint ? '...' : '';
    return wrapped
        .split('\n')
        .map((l) => Layout.truncate(l, maxW, ellipsis: tail))
        .join('\n');
  }
}

/// A flex layout along a single [Axis].
///
/// [RenderRow] and [RenderColumn] are thin subclasses that fix
/// [direction] to horizontal and vertical respectively.
class RenderFlex extends RenderBox {
  /// Creates a flex render object along [direction].
  RenderFlex({
    required this.direction,
    this.gap = 0,
    this.mainAxisAlignment = MainAxisAlignment.start,
    this.crossAxisAlignment = CrossAxisAlignment.start,
    this.mainAxisSize = MainAxisSize.min,
    this.mainAxisExtent,
    this.crossAxisExtent,
  });

  /// The axis along which children are laid out.
  Axis direction;

  /// Fixed spacing inserted between adjacent children.
  int gap;

  /// Main-axis alignment used when there is remaining space.
  MainAxisAlignment mainAxisAlignment;

  /// Cross-axis alignment for child placement.
  CrossAxisAlignment crossAxisAlignment;

  /// Whether to use intrinsic main-axis extent or fill available extent.
  MainAxisSize mainAxisSize;

  /// Optional explicit extent override on the main axis.
  int? mainAxisExtent;

  /// Optional explicit extent override on the cross axis.
  int? crossAxisExtent;

  bool get _isHorizontal => direction == Axis.horizontal;

  /// Trace span prefix, kept axis-specific so trace output is unchanged.
  String get _traceName => _isHorizontal ? 'RenderRow' : 'RenderColumn';

  double _mainOf(Size size) => _isHorizontal ? size.width : size.height;

  double _crossOf(Size size) => _isHorizontal ? size.height : size.width;

  BoxConstraints _constraints({
    required double mainMin,
    required double mainMax,
    required double crossMin,
    required double crossMax,
  }) => _isHorizontal
      ? BoxConstraints(
          minWidth: mainMin,
          maxWidth: mainMax,
          minHeight: crossMin,
          maxHeight: crossMax,
        )
      : BoxConstraints(
          minWidth: crossMin,
          maxWidth: crossMax,
          minHeight: mainMin,
          maxHeight: mainMax,
        );

  Offset _offset(double main, double cross) =>
      _isHorizontal ? Offset(main, cross) : Offset(cross, main);

  int _safeInt(double value) =>
      value.isNaN || value.isInfinite ? 0 : value.toInt();

  final Map<RenderObject, _RenderChildPaintCache> _childPaintCache =
      <RenderObject, _RenderChildPaintCache>{};

  bool _shouldLayoutChild(RenderObject child, BoxConstraints next) {
    return child.paintDirty || child.constraints != next;
  }

  String _paintChild(RenderObject child) {
    final cached = _childPaintCache[child];
    if (cached != null && !child.paintDirty && cached.size == child.size) {
      return cached.text;
    }
    final painted = child.paint();
    _childPaintCache[child] = _RenderChildPaintCache(
      text: painted,
      size: child.size,
    );
    return painted;
  }

  void _pruneChildPaintCache() {
    if (_childPaintCache.isEmpty) return;
    final live = children.toSet();
    _childPaintCache.removeWhere((child, _) => !live.contains(child));
  }

  @override
  void layout(BoxConstraints constraints) {
    final traceLayout =
        TuiTrace.enabled && TuiTrace.isTagEnabled(TraceTag.layout);
    final span = traceLayout
        ? TuiTrace.begin(
            '$_traceName.layout',
            tag: TraceTag.layout,
            extra: 'children=${children.length}',
          )
        : null;
    super.layout(constraints);
    constraints = _resolveFlexConstraints(
      constraints,
      width: _isHorizontal ? mainAxisExtent : crossAxisExtent,
      height: _isHorizontal ? crossAxisExtent : mainAxisExtent,
    );
    final isStretch = crossAxisAlignment == CrossAxisAlignment.stretch;
    final mainBounded = _isHorizontal
        ? constraints.hasBoundedWidth
        : constraints.hasBoundedHeight;
    final mainMax = _isHorizontal
        ? constraints.maxWidth
        : constraints.maxHeight;
    final crossMin = _isHorizontal
        ? constraints.minHeight
        : constraints.minWidth;
    final crossMax = _isHorizontal
        ? constraints.maxHeight
        : constraints.maxWidth;

    // --- Two-pass flex layout (mirrors Flutter's RenderFlex) ---
    //
    // Pass 1: Layout non-flex children to determine how much space is left
    // for flex children.  Use loose cross constraints initially; stretch
    // is applied in a final pass once the resolved cross size is known.

    final layoutChildren = children.toList();
    final flexData = layoutChildren.map(_flexDataFor).toList();
    final totalFlex = flexData.fold<int>(0, (sum, f) => sum + f.flex);
    // Column-only assert (former RenderColumn behavior, preserved):
    // tight flex under unbounded height is a programming error. Row
    // deliberately tolerates it (StatusBar's measuring pass lays out
    // tight-flex children under unbounded width) — do not generalize.
    assert(() {
      final hasTightFlex = flexData.any(
        (f) => f.flex > 0 && f.fit == FlexFit.tight,
      );
      if (!_isHorizontal && hasTightFlex && !mainBounded) {
        throw AssertionError(
          '$_traceName has non-zero flex children with unbounded '
          '${_isHorizontal ? 'width' : 'height'} constraints. '
          'Use MainAxisSize.min, wrap in a bounded parent, or switch flex children to loose fit.',
        );
      }
      return true;
    }());
    final gapTotal = layoutChildren.length > 1
        ? gap * (layoutChildren.length - 1).toDouble()
        : 0.0;

    var nonFlexMain = 0.0;
    var crossExtent = 0.0;
    for (var i = 0; i < layoutChildren.length; i++) {
      if (flexData[i].flex > 0) continue;
      final childConstraints = _constraints(
        mainMin: 0,
        mainMax: mainBounded ? double.infinity : mainMax,
        crossMin: 0,
        crossMax: crossMax,
      );
      if (_shouldLayoutChild(layoutChildren[i], childConstraints)) {
        layoutChildren[i].layout(childConstraints);
      }
      nonFlexMain += _mainOf(layoutChildren[i].size);
      crossExtent = math.max(crossExtent, _crossOf(layoutChildren[i].size));
    }

    // Pass 2: Distribute remaining space among flex children.
    if (totalFlex > 0 && mainBounded) {
      final available = math.max(0.0, mainMax - nonFlexMain - gapTotal);
      final allocations = _allocateFlexSpace(available.toInt(), flexData);
      for (var i = 0; i < layoutChildren.length; i++) {
        final data = flexData[i];
        if (data.flex <= 0) continue;
        final alloc = allocations[i].toDouble();
        final childConstraints = data.fit == FlexFit.tight
            ? _constraints(
                mainMin: alloc,
                mainMax: alloc,
                crossMin: 0,
                crossMax: crossMax,
              )
            : _constraints(
                mainMin: 0,
                mainMax: alloc,
                crossMin: 0,
                crossMax: crossMax,
              );
        if (_shouldLayoutChild(layoutChildren[i], childConstraints)) {
          layoutChildren[i].layout(childConstraints);
        }
        crossExtent = math.max(crossExtent, _crossOf(layoutChildren[i].size));
      }
    } else {
      // No flex or unbounded — layout flex children with loose constraints.
      for (var i = 0; i < layoutChildren.length; i++) {
        if (flexData[i].flex <= 0) continue;
        final childConstraints = _constraints(
          mainMin: 0,
          mainMax: mainBounded ? double.infinity : mainMax,
          crossMin: 0,
          crossMax: crossMax,
        );
        if (_shouldLayoutChild(layoutChildren[i], childConstraints)) {
          layoutChildren[i].layout(childConstraints);
        }
        crossExtent = math.max(crossExtent, _crossOf(layoutChildren[i].size));
      }
    }

    // Resolve cross size: max(constraints.minCross, maxChildCross).
    // This matches Flutter's RenderFlex cross-axis resolution.
    final crossSize = math.max(crossMin, crossExtent);

    // Pass 3 (stretch only): Re-layout children that need to match the
    // resolved cross size.  This is necessary because the initial passes
    // used loose cross constraints to discover the natural cross extent.
    if (isStretch) {
      for (var i = 0; i < layoutChildren.length; i++) {
        final child = layoutChildren[i];
        if (_crossOf(child.size) == crossSize) continue;
        final prevConstraints = child.constraints;
        final stretchConstraints = _constraints(
          mainMin: _isHorizontal
              ? prevConstraints.minWidth
              : prevConstraints.minHeight,
          mainMax: _isHorizontal
              ? prevConstraints.maxWidth
              : prevConstraints.maxHeight,
          crossMin: crossSize,
          crossMax: crossSize,
        );
        if (_shouldLayoutChild(child, stretchConstraints)) {
          child.layout(stretchConstraints);
        }
      }
    }

    final contentMain =
        layoutChildren.fold<double>(0, (sum, c) => sum + _mainOf(c.size)) +
        gapTotal;
    final contentCross = isStretch ? crossSize : crossExtent;

    final resolvedMain = mainAxisSize == MainAxisSize.max
        ? (mainAxisExtent?.toDouble() ?? (mainBounded ? mainMax : contentMain))
        : contentMain;
    final resolvedCross = crossAxisExtent?.toDouble() ?? contentCross;

    size = constraints.constrain(
      _isHorizontal
          ? Size(resolvedMain, resolvedCross)
          : Size(resolvedCross, resolvedMain),
    );

    // Compute child offsets matching the paint layout logic.
    _computeChildOffsets(layoutChildren);
    if (span != null) {
      span.end(extra: 'size=${size.width.toInt()}x${size.height.toInt()}');
    }
  }

  void _computeChildOffsets(List<RenderObject> layoutChildren) {
    if (layoutChildren.isEmpty) return;
    final mainSize = _mainOf(size);
    // Generalized from the former RenderColumn-only guard.
    if (mainSize.isNaN || mainSize.isInfinite) return;

    final maxMain = mainSize.toInt();
    // Layout is the single source of child extents. Reallocating after a loose
    // child shrink-wraps can move later layoutChildren away from their painted cells.
    final childMains = layoutChildren.map((c) => _mainOf(c.size)).toList();

    // Compute main-axis spacing.
    final totalMain = childMains.fold<double>(0, (s, m) => s + m);
    final mainExtra = math.max(
      0.0,
      maxMain - totalMain - gap * (layoutChildren.length - 1),
    );
    final spacing = _computeSpacing(
      layoutChildren.length,
      gap,
      mainExtra.toInt(),
      mainAxisAlignment,
    );

    // Compute cross-axis offsets per child.
    final maxCross = _safeInt(_crossOf(size));

    var mainPos = spacing.leading.toDouble();
    for (var i = 0; i < layoutChildren.length; i++) {
      final child = layoutChildren[i];
      final childCross = _crossOf(child.size);

      final crossOffset = switch (crossAxisAlignment) {
        CrossAxisAlignment.start => 0.0,
        CrossAxisAlignment.end => maxCross - childCross,
        CrossAxisAlignment.center => (maxCross - childCross) / 2,
        CrossAxisAlignment.stretch => 0.0,
      };

      child.offset = _offset(mainPos, crossOffset);

      mainPos += childMains[i];
      if (i < spacing.between.length) {
        mainPos += spacing.between[i];
      }
    }
  }

  @override
  String paint() {
    if (children.isEmpty) return '';
    final tracePaint =
        TuiTrace.enabled && TuiTrace.isTagEnabled(TraceTag.paint);
    final span = tracePaint
        ? TuiTrace.begin(
            '$_traceName.paint',
            tag: TraceTag.paint,
            extra: 'children=${children.length}',
          )
        : null;
    _pruneChildPaintCache();
    final blocks = children.map(_paintChild).toList(growable: false);
    final flexData = children.map(_flexDataFor).toList(growable: false);
    final maxMain = _safeInt(_mainOf(size));
    final maxCross = _safeInt(_crossOf(size));
    final childMains = children
        .map((c) => _safeInt(_mainOf(c.size)))
        .toList(growable: false);
    final childCrosses = children
        .map((c) => _safeInt(_crossOf(c.size)))
        .toList(growable: false);

    final totalFlex = flexData.fold<int>(0, (sum, f) => sum + f.flex);
    final adjusted = List<String>.of(blocks, growable: false);
    final adjustedMains = List<int>.of(childMains, growable: false);

    if (totalFlex > 0) {
      for (var i = 0; i < adjusted.length; i++) {
        final data = flexData[i];
        if (data.flex <= 0 || data.fit == FlexFit.loose) continue;

        final target = childMains[i];
        var block = adjusted[i];
        if (_isHorizontal) {
          if (Layout.getWidth(block) > target) {
            block = Layout.truncateLines(block, target, ellipsis: '');
          }
          adjusted[i] = Layout.place(
            width: target,
            height: childCrosses[i],
            horizontal: HorizontalAlign.left,
            vertical: VerticalAlign.top,
            content: block,
          );
        } else {
          if (Layout.getHeight(block) > target) {
            block = Layout.truncateHeight(block, target);
          }
          adjusted[i] = Layout.place(
            width: childCrosses[i],
            height: target,
            horizontal: HorizontalAlign.left,
            vertical: VerticalAlign.top,
            content: block,
          );
        }
        adjustedMains[i] = target;
      }
    }

    final aligned = <String>[];
    if (_isHorizontal) {
      final vAlign = switch (crossAxisAlignment) {
        CrossAxisAlignment.start => VerticalAlign.top,
        CrossAxisAlignment.center => VerticalAlign.center,
        CrossAxisAlignment.end => VerticalAlign.bottom,
        CrossAxisAlignment.stretch => VerticalAlign.top,
      };

      for (var i = 0; i < adjusted.length; i++) {
        final block = adjusted[i];
        final childCross = childCrosses[i];
        if (vAlign == VerticalAlign.top && childCross == maxCross) {
          aligned.add(block);
        } else {
          aligned.add(
            Layout.place(
              width: adjustedMains[i],
              height: maxCross,
              horizontal: HorizontalAlign.left,
              vertical: vAlign,
              content: block,
            ),
          );
        }
      }
    } else {
      final hAlign = switch (crossAxisAlignment) {
        CrossAxisAlignment.start => HorizontalAlign.left,
        CrossAxisAlignment.center => HorizontalAlign.center,
        CrossAxisAlignment.end => HorizontalAlign.right,
        CrossAxisAlignment.stretch => HorizontalAlign.left,
      };

      for (var i = 0; i < adjusted.length; i++) {
        final block = adjusted[i];
        final childCross = childCrosses[i];
        if (hAlign == HorizontalAlign.left && childCross == maxCross) {
          aligned.add(block);
        } else {
          aligned.add(
            Layout.place(
              width: maxCross,
              height: adjustedMains[i],
              horizontal: hAlign,
              vertical: VerticalAlign.top,
              content: block,
            ),
          );
        }
      }
    }

    final totalMain =
        adjustedMains.fold<int>(0, (sum, m) => sum + m) +
        gap * (children.length - 1);
    final extra = math.max(0, maxMain - totalMain);
    final spacing = _computeSpacing(
      children.length,
      gap,
      extra,
      mainAxisAlignment,
    );

    final result = Layout.place(
      width: _isHorizontal ? maxMain : maxCross,
      height: _isHorizontal ? maxCross : maxMain,
      horizontal: HorizontalAlign.left,
      vertical: VerticalAlign.top,
      content: _isHorizontal
          ? _joinHorizontalWithSpacing(aligned, spacing)
          : _joinVerticalWithSpacing(aligned, spacing),
    );
    if (span != null) {
      span.end(extra: 'size=${size.width.toInt()}x${size.height.toInt()}');
    }
    return result;
  }
}

/// A horizontal row layout.
class RenderRow extends RenderFlex {
  /// Creates a horizontal flex render object.
  RenderRow({
    super.gap = 0,
    super.mainAxisAlignment = MainAxisAlignment.start,
    super.crossAxisAlignment = CrossAxisAlignment.start,
    super.mainAxisSize = MainAxisSize.min,
    super.mainAxisExtent,
    super.crossAxisExtent,
  }) : super(direction: Axis.horizontal);
}

/// A vertical column layout.
class RenderColumn extends RenderFlex {
  /// Creates a vertical flex render object.
  RenderColumn({
    super.gap = 0,
    super.mainAxisAlignment = MainAxisAlignment.start,
    super.crossAxisAlignment = CrossAxisAlignment.start,
    super.mainAxisSize = MainAxisSize.min,
    super.mainAxisExtent,
    super.crossAxisExtent,
  }) : super(direction: Axis.vertical);
}

BoxConstraints _resolveFlexConstraints(
  BoxConstraints parent, {
  int? width,
  int? height,
}) {
  return BoxConstraints(
    minWidth: width?.toDouble() ?? 0,
    maxWidth: width?.toDouble() ?? double.infinity,
    minHeight: height?.toDouble() ?? 0,
    maxHeight: height?.toDouble() ?? double.infinity,
  ).enforce(parent);
}

/// Allocates integer cells to tight children using rounded cumulative
/// boundaries after reserving loose children's existing floored share caps.
/// All-tight layouts consume the complete budget. Loose children may use less
/// than their caps; that unused capacity is not redistributed during paint.
List<int> _allocateFlexSpace(int available, List<FlexParentData> data) {
  final allocations = List<int>.filled(data.length, 0);
  if (available <= 0) return allocations;

  final totalFlex = data.fold<int>(
    0,
    (sum, item) =>
        sum + (item.flex > 0 && item.fit == FlexFit.tight ? item.flex : 0),
  );
  final allFlex = data.fold<int>(
    0,
    (sum, item) => sum + math.max(0, item.flex),
  );
  if (allFlex <= 0) return allocations;
  var looseBudget = 0;
  for (var i = 0; i < data.length; i++) {
    final item = data[i];
    if (item.flex > 0 && item.fit == FlexFit.loose) {
      allocations[i] = available * item.flex ~/ allFlex;
      looseBudget += allocations[i];
    }
  }
  if (totalFlex <= 0) return allocations;
  final tightBudget = available - looseBudget;

  var cumulativeFlex = 0;
  var assigned = 0;
  var lastTight = -1;
  for (var i = 0; i < data.length; i++) {
    final item = data[i];
    if (item.flex <= 0 || item.fit != FlexFit.tight) continue;
    lastTight = i;
    cumulativeFlex += item.flex;
    final boundary = (tightBudget * cumulativeFlex / totalFlex).round();
    allocations[i] = boundary - assigned;
    assigned = boundary;
  }
  // Keep the invariant explicit in case rounding behavior changes.
  allocations[lastTight] += tightBudget - assigned;
  return allocations;
}

/// Parent-data used by flex containers for each child render object.
class FlexParentData {
  /// Creates flex parent data.
  const FlexParentData({required this.flex, required this.fit});

  /// Flex factor used to divide remaining main-axis space.
  final int flex;

  /// Fit behavior when a positive [flex] is provided.
  final FlexFit fit;
}

FlexParentData _flexDataFor(RenderObject child) {
  final data = child.parentData;
  if (data is FlexParentData) return data;
  return const FlexParentData(flex: 0, fit: FlexFit.loose);
}

class _FlexSpacing {
  _FlexSpacing(this.leading, this.between, this.trailing);

  final int leading;
  final List<int> between;
  final int trailing;
}

_FlexSpacing _computeSpacing(
  int count,
  int baseGap,
  int extra,
  MainAxisAlignment alignment,
) {
  if (count <= 1) {
    return _FlexSpacing(0, const [], 0);
  }

  switch (alignment) {
    case MainAxisAlignment.start:
      return _FlexSpacing(0, List.filled(count - 1, baseGap), 0);
    case MainAxisAlignment.end:
      return _FlexSpacing(extra, List.filled(count - 1, baseGap), 0);
    case MainAxisAlignment.center:
      final lead = extra ~/ 2;
      return _FlexSpacing(lead, List.filled(count - 1, baseGap), extra - lead);
    case MainAxisAlignment.spaceBetween:
      final total = baseGap * (count - 1) + extra;
      final base = count > 1 ? total ~/ (count - 1) : 0;
      final leftover = count > 1 ? total % (count - 1) : 0;
      final gaps = List<int>.generate(
        count - 1,
        (i) => base + (i < leftover ? 1 : 0),
      );
      return _FlexSpacing(0, gaps, 0);
    case MainAxisAlignment.spaceAround:
      final total = baseGap * (count - 1) + extra;
      final base = total ~/ count;
      final leftover = total % count;
      final leading = base ~/ 2;
      final trailing = base - leading;
      final gaps = List<int>.generate(
        count - 1,
        (i) => base + (i < leftover ? 1 : 0),
      );
      return _FlexSpacing(leading, gaps, trailing);
    case MainAxisAlignment.spaceEvenly:
      final total = baseGap * (count - 1) + extra;
      final base = total ~/ (count + 1);
      final leftover = total % (count + 1);
      final leading = base + (leftover > 0 ? 1 : 0);
      final gaps = List<int>.generate(
        count - 1,
        (i) => base + (i + 1 < leftover ? 1 : 0),
      );
      final trailing = base + (leftover > count ? 1 : 0);
      return _FlexSpacing(leading, gaps, trailing);
  }
}

String _joinHorizontalWithSpacing(List<String> blocks, _FlexSpacing spacing) {
  if (blocks.isEmpty) return '';
  final spaced = <String>[];
  if (spacing.leading > 0) {
    spaced.add(' ' * spacing.leading);
  }

  for (var i = 0; i < blocks.length; i++) {
    spaced.add(blocks[i]);
    if (i < spacing.between.length && spacing.between[i] > 0) {
      spaced.add(' ' * spacing.between[i]);
    }
  }

  if (spacing.trailing > 0) {
    spaced.add(' ' * spacing.trailing);
  }

  return Layout.joinHorizontal(VerticalAlign.top, spaced, gap: 0);
}

String _joinVerticalWithSpacing(List<String> blocks, _FlexSpacing spacing) {
  if (blocks.isEmpty) return '';
  final spaced = <String>[];
  if (spacing.leading > 0) {
    spaced.add(List.filled(spacing.leading, '').join('\n'));
  }

  for (var i = 0; i < blocks.length; i++) {
    spaced.add(blocks[i]);
    if (i < spacing.between.length && spacing.between[i] > 0) {
      spaced.add(List.filled(spacing.between[i], '').join('\n'));
    }
  }

  if (spacing.trailing > 0) {
    spaced.add(List.filled(spacing.trailing, '').join('\n'));
  }

  return spaced.join('\n');
}
