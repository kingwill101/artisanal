part of 'selection.dart';

/// How [WidgetApp] wires up text selection.
///
/// - [scopedOnly] preserves the existing widget-scoped selection behavior
///   (`SelectableText`, `SelectionArea`, scroll views).
/// - [global] adds renderer-wide cell drag selection for any text renderable
///   in the tree.
/// - [disabled] turns off text selection handling.
enum TextSelectionMode {
  /// Renderer-wide text selection owned by [WidgetApp].
  global,

  /// Existing widget-scoped selection only (default).
  scopedOnly,

  /// Disable text selection handling.
  disabled,
}

/// Provides the app-owned global [SelectionController] and active
/// [TextSelectionMode] to descendants.
///
/// Installed at the root by [WidgetApp]. The [controller] is non-null only
/// in [TextSelectionMode.global]; the other modes still expose their mode so
/// descendants can react to runtime selection-mode switches.
class GlobalSelectionScope extends InheritedWidget {
  GlobalSelectionScope({
    this.controller,
    this.mode = TextSelectionMode.scopedOnly,
    required super.child,
    super.key,
  });

  /// The global selection controller, or `null` outside global mode.
  final SelectionController? controller;

  /// The active app-level text selection mode.
  final TextSelectionMode mode;

  /// Returns the nearest global selection controller, if any.
  static SelectionController? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<GlobalSelectionScope>()
        ?.controller;
  }

  /// Returns the active app-level selection mode, or [TextSelectionMode.scopedOnly]
  /// when no scope is installed.
  static TextSelectionMode modeOf(BuildContext context) {
    return context
            .dependOnInheritedWidgetOfExactType<GlobalSelectionScope>()
            ?.mode ??
        TextSelectionMode.scopedOnly;
  }

  /// Returns the nearest global selection controller, or throws if the
  /// subtree is not running in [TextSelectionMode.global].
  static SelectionController of(BuildContext context) {
    final controller = maybeOf(context);
    if (controller == null) {
      throw StateError(
        'GlobalSelectionScope.of() called outside WidgetApp global selection mode.',
      );
    }
    return controller;
  }

  @override
  bool updateShouldNotify(covariant GlobalSelectionScope oldWidget) {
    return controller != oldWidget.controller || mode != oldWidget.mode;
  }
}

/// Whether text selection is disabled by the app-level selection scope.
bool textSelectionDisabledFor(BuildContext context) {
  return context.findAncestorWidgetOfExactType<GlobalSelectionScope>()?.mode ==
      TextSelectionMode.disabled;
}

/// Whether [element] is inside a [SelectionArea] subtree.
///
/// The nearest selection scope shadows global selection for that subtree.
bool selectionAreaShadowsElement(Element element) {
  Element? current = element;
  while (current != null) {
    if (current.widget is _SelectionScope) return true;
    current = current.parent;
  }
  return false;
}

class _GlobalTextSnapshot {
  _GlobalTextSnapshot({
    required this.renderObject,
    required this.originX,
    required this.originY,
    required this.contentOrigin,
    required this.lines,
    required this.baseSpans,
    required this.paintedSpans,
    this.highlightStyle,
    this.highlightRangesByLine,
  });

  final RenderObject renderObject;
  final int originX;
  final int originY;
  final SelectionPoint contentOrigin;
  final List<String> lines;
  final List<List<SelectionCellRange>> baseSpans;
  final List<List<SelectionCellRange>> paintedSpans;
  final Style? highlightStyle;
  final List<List<StyleRange>>? highlightRangesByLine;
  List<List<SelectionCellRange>> visibleSpans = const [];
}

final Map<String, List<SelectionCellRange>> _paintedRangeCache = {};

bool _isTransparentSpaceCell(Cell? cell) {
  if (cell == null || cell.isZero) return true;
  if (cell.content != ' ' || cell.width != 1) return false;
  if (cell.isEmpty) return true;
  final style = cell.style;
  final hasVisibleSpaceAttrs = (style.attrs & 32) != 0;
  return style.fg == null &&
      style.bg == null &&
      style.underlineColor == null &&
      style.underline == UnderlineStyle.none &&
      !hasVisibleSpaceAttrs &&
      cell.link.isZero;
}

/// Returns the cell ranges a styled line actually paints.
///
/// Mirrors `drawStyledContent`'s rule that unstyled single-width spaces
/// remain transparent instead of overwriting cells underneath.
List<SelectionCellRange> _paintedCellRangesForLine(String line) {
  final cached = _paintedRangeCache[line];
  if (cached != null) return cached;
  final width = Style.visibleLength(Style.stripAnsi(line));
  if (width <= 0) {
    const ranges = <SelectionCellRange>[];
    _cachePaintedRanges(line, ranges);
    return ranges;
  }
  if (!line.contains(' ') && !line.contains('\t')) {
    final ranges = <SelectionCellRange>[(start: 0, end: width)];
    _cachePaintedRanges(line, ranges);
    return ranges;
  }

  final styled = StyledString(line);
  final bounds = styled.bounds();
  final ranges = <SelectionCellRange>[];
  if (bounds.width > 0 && bounds.height > 0) {
    final canvas = Canvas(bounds.width, bounds.height);
    styled.draw(canvas, canvas.bounds());
    int? runStart;
    for (var x = 0; x < bounds.width; x++) {
      final cell = canvas.cellAt(x, 0);
      final painted = !_isTransparentSpaceCell(cell);
      if (painted) {
        runStart ??= x;
      } else if (runStart != null) {
        ranges.add((start: runStart, end: x));
        runStart = null;
      }
    }
    if (runStart != null) {
      ranges.add((start: runStart, end: bounds.width));
    }
  }
  final result = List<SelectionCellRange>.unmodifiable(ranges);
  _cachePaintedRanges(line, result);
  return result;
}

void _cachePaintedRanges(String line, List<SelectionCellRange> ranges) {
  if (_paintedRangeCache.length >= 512) {
    _paintedRangeCache.remove(_paintedRangeCache.keys.first);
  }
  _paintedRangeCache[line] = ranges;
}

/// Returns the screen-space bounds that clip [ro]'s paint output.
({int left, int top, int right, int bottom}) _globalClipBoundsFor(
  RenderObject ro,
) {
  var left = -1 << 30;
  var top = -1 << 30;
  var right = 1 << 30;
  var bottom = 1 << 30;

  void intersect(
    double clipLeft,
    double clipTop,
    double clipRight,
    double clipBottom,
  ) {
    final leftEdge = clipLeft.isFinite ? clipLeft.ceil() : -1 << 30;
    final rightEdge = clipRight.isFinite ? clipRight.floor() : 1 << 30;
    final topEdge = clipTop.isFinite ? clipTop.ceil() : -1 << 30;
    final bottomEdge = clipBottom.isFinite ? clipBottom.floor() : 1 << 30;
    left = math.max(left, leftEdge);
    right = math.min(right, rightEdge);
    top = math.max(top, topEdge);
    bottom = math.min(bottom, bottomEdge);
  }

  RenderObject? root = ro;
  while (root?.parent != null) {
    root = root!.parent;
  }
  if (root != null && root.size.width.isFinite && root.size.height.isFinite) {
    final rootLeft = _renderObjectGlobalX(root);
    final rootTop = _renderObjectClipScreenTop(root);
    intersect(
      rootLeft,
      rootTop,
      rootLeft + root.size.width,
      rootTop + root.size.height,
    );
  }

  RenderObject? current = ro.parent;
  while (current != null) {
    final clipBounds = current.descendantClipBounds;
    if (clipBounds != null) {
      final clipLeft = _renderObjectGlobalX(current);
      final clipTop = _renderObjectClipScreenTop(current);
      intersect(
        clipLeft + clipBounds.left,
        clipTop + clipBounds.top,
        clipLeft + clipBounds.right,
        clipTop + clipBounds.bottom,
      );
    }
    current = current.parent;
  }

  return (left: left, top: top, right: right, bottom: bottom);
}

/// Screen-space top of [ro] without applying [ro]'s own scroll offset.
double _renderObjectClipScreenTop(RenderObject ro) {
  var y = 0.0;
  RenderObject? current = ro;
  while (current != null) {
    y += current.offset.dy;
    if (!identical(current, ro)) {
      y += current.descendantPaintOffset.dy;
      y -= _renderObjectScrollYOffset(current);
    }
    final parent = current.parent;
    if (parent is RenderListViewport) {
      y += parent.contentOffsetForChild(current) ?? 0;
    }
    current = parent;
  }
  return y;
}

List<SelectionCellRange> _mergeCellRanges(List<SelectionCellRange> ranges) {
  if (ranges.length <= 1) return ranges;
  final sorted = List<SelectionCellRange>.from(ranges)
    ..sort((a, b) {
      final byStart = a.start.compareTo(b.start);
      return byStart != 0 ? byStart : a.end.compareTo(b.end);
    });
  final merged = <SelectionCellRange>[];
  for (final range in sorted) {
    if (range.end <= range.start) continue;
    if (merged.isEmpty || range.start > merged.last.end) {
      merged.add(range);
      continue;
    }
    final last = merged.removeLast();
    merged.add((
      start: math.min(last.start, range.start),
      end: math.max(last.end, range.end),
    ));
  }
  return merged;
}

List<SelectionCellRange> _subtractCellRangeList(
  List<SelectionCellRange> raw,
  List<SelectionCellRange> covered,
) {
  if (raw.isEmpty) return const [];
  if (covered.isEmpty) return raw;
  final result = <SelectionCellRange>[];
  for (final range in raw) {
    result.addAll(_subtractCellRanges(range, covered));
  }
  return result;
}

List<SelectionCellRange> _subtractCellRanges(
  SelectionCellRange raw,
  List<SelectionCellRange> covered,
) {
  if (raw.end <= raw.start) return const [];
  var cursor = raw.start;
  final visible = <SelectionCellRange>[];
  for (final block in covered) {
    if (block.end <= cursor) continue;
    if (block.start >= raw.end) break;
    if (block.start > cursor) {
      visible.add((start: cursor, end: math.min(block.start, raw.end)));
    }
    cursor = math.max(cursor, block.end);
    if (cursor >= raw.end) break;
  }
  if (cursor < raw.end) {
    visible.add((start: cursor, end: raw.end));
  }
  return visible;
}

bool _isGlobalSelectableTextRender(RenderObject ro) {
  return ro is RenderText ||
      (ro is RenderSelectableText && ro.participatesInGlobalSelection);
}

_GlobalTextSnapshot? _snapshotGlobalText(RenderObject ro) {
  final rawLines = ro.paint().split('\n');
  if (rawLines.isEmpty) return null;
  final rawOriginX = _renderObjectGlobalX(ro).toInt();
  final rawOriginY = _renderObjectGlobalY(ro).toInt();
  final clip = _globalClipBoundsFor(ro);
  final visibleStart = math.max(0, clip.top - rawOriginY);
  final visibleEnd = math.min(rawLines.length, clip.bottom - rawOriginY);
  if (visibleEnd <= visibleStart) return null;

  final originY = rawOriginY + visibleStart;
  final localClipLeft = clip.left - rawOriginX;
  final localClipRight = clip.right - rawOriginX;
  final lines = rawLines.sublist(visibleStart, visibleEnd);
  final baseSpans = <List<SelectionCellRange>>[];
  final paintedSpans = <List<SelectionCellRange>>[];
  for (final line in lines) {
    final width = Style.visibleLength(Style.stripAnsi(line));
    final start = math.max(0, localClipLeft);
    final end = math.min(width, localClipRight);
    baseSpans.add(
      end > start ? <SelectionCellRange>[(start: start, end: end)] : const [],
    );
    final painted = <SelectionCellRange>[];
    if (end > start) {
      for (final range in _paintedCellRangesForLine(line)) {
        final clippedStart = math.max(start, range.start);
        final clippedEnd = math.min(end, range.end);
        if (clippedEnd > clippedStart) {
          painted.add((start: clippedStart, end: clippedEnd));
        }
      }
    }
    paintedSpans.add(painted);
  }
  Style? highlightStyle;
  List<List<StyleRange>>? highlightRangesByLine;
  if (ro is RenderSelectableText) {
    highlightStyle = ro.selectionHighlightStyle;
    final rawRanges = ro.selectionHighlightRangesByLine;
    if (rawRanges != null) {
      highlightRangesByLine = List<List<StyleRange>>.unmodifiable([
        for (var y = visibleStart; y < visibleEnd; y++)
          y < rawRanges.length
              ? List<StyleRange>.unmodifiable(rawRanges[y])
              : const <StyleRange>[],
      ]);
    }
  }
  return _GlobalTextSnapshot(
    renderObject: ro,
    originX: rawOriginX,
    originY: originY,
    contentOrigin: (x: rawOriginX, y: rawOriginY),
    lines: List<String>.unmodifiable(lines),
    baseSpans: baseSpans,
    paintedSpans: paintedSpans,
    highlightStyle: highlightStyle,
    highlightRangesByLine: highlightRangesByLine,
  );
}

/// Republishes the laid-out text renderables in [root] into [controller].
///
/// Runs each frame only in global selection mode. Renderables inside a
/// [SelectionArea] are skipped so the area's own controller shadows global
/// selection for its subtree. Each participant's lines are clipped to ancestor
/// viewport bounds, and cells covered by later-painted text are excluded from
/// snapping, extraction, and highlighting. Entries in [managedOwners] that are
/// no longer mounted (or no longer visible) are unregistered from
/// [controller].
void syncGlobalSelectionParticipants({
  required SelectionController controller,
  required Element root,
  required Set<Object> managedOwners,
}) {
  final entries = <_GlobalTextSnapshot>[];

  void visit(Element element) {
    if (element.widget is _SelectionScope) return;
    if (element is RenderObjectElement) {
      final ro = element.renderObject;
      if (_isGlobalSelectableTextRender(ro)) {
        final snapshot = _snapshotGlobalText(ro);
        if (snapshot != null) entries.add(snapshot);
      }
    }
    for (final child in element.children) {
      visit(child);
    }
  }

  visit(root);

  // Paint order is traversal order: later entries paint over earlier ones.
  // Only cells actually painted by an entry occlude cells beneath it;
  // transparent unstyled spaces let lower text show through.
  final totalPaintedByRow = <int, List<SelectionCellRange>>{};
  for (final entry in entries) {
    for (var y = 0; y < entry.paintedSpans.length; y++) {
      final painted = entry.paintedSpans[y];
      if (painted.isEmpty) continue;
      final globalY = entry.originY + y;
      totalPaintedByRow[globalY] = _mergeCellRanges([
        ...?totalPaintedByRow[globalY],
        for (final span in painted)
          (start: entry.originX + span.start, end: entry.originX + span.end),
      ]);
    }
  }

  final laterPaintedByRow = <int, List<SelectionCellRange>>{};
  final claimedUnpaintedByRow = <int, List<SelectionCellRange>>{};
  for (var i = entries.length - 1; i >= 0; i--) {
    final entry = entries[i];
    final visibleRows = <List<SelectionCellRange>>[];
    var hasVisibleText = false;

    for (var y = 0; y < entry.lines.length; y++) {
      final globalY = entry.originY + y;
      final laterPainted =
          laterPaintedByRow[globalY] ?? const <SelectionCellRange>[];
      final totalPainted =
          totalPaintedByRow[globalY] ?? const <SelectionCellRange>[];
      final claimed =
          claimedUnpaintedByRow[globalY] ?? const <SelectionCellRange>[];

      final paintedGlobal = <SelectionCellRange>[
        for (final span in entry.paintedSpans[y])
          (start: entry.originX + span.start, end: entry.originX + span.end),
      ];
      final visiblePaintedGlobal = <SelectionCellRange>[];
      for (final span in paintedGlobal) {
        visiblePaintedGlobal.addAll(_subtractCellRanges(span, laterPainted));
      }

      final baseGlobal = <SelectionCellRange>[
        for (final span in entry.baseSpans[y])
          (start: entry.originX + span.start, end: entry.originX + span.end),
      ];
      final visibleUnpaintedGlobal = _subtractCellRangeList(
        _subtractCellRangeList(baseGlobal, totalPainted),
        claimed,
      );

      final visibleLocal = <SelectionCellRange>[
        for (final range in [
          ...visiblePaintedGlobal,
          ...visibleUnpaintedGlobal,
        ])
          (start: range.start - entry.originX, end: range.end - entry.originX),
      ];
      final mergedVisible = _mergeCellRanges(visibleLocal);
      visibleRows.add(mergedVisible);
      if (mergedVisible.isNotEmpty) hasVisibleText = true;

      if (visibleUnpaintedGlobal.isNotEmpty) {
        claimedUnpaintedByRow[globalY] = _mergeCellRanges([
          ...?claimedUnpaintedByRow[globalY],
          ...visibleUnpaintedGlobal,
        ]);
      }
    }

    for (var y = 0; y < entry.paintedSpans.length; y++) {
      final painted = entry.paintedSpans[y];
      if (painted.isEmpty) continue;
      final globalY = entry.originY + y;
      laterPaintedByRow[globalY] = _mergeCellRanges([
        ...?laterPaintedByRow[globalY],
        for (final span in painted)
          (start: entry.originX + span.start, end: entry.originX + span.end),
      ]);
    }

    entry.visibleSpans = hasVisibleText ? visibleRows : const [];
  }

  final previous = Map<Object, _SelectionParticipant>.from(
    controller._participants,
  );
  final seen = <RenderObject>{};
  for (final entry in entries) {
    if (entry.visibleSpans.isEmpty) continue;
    final ro = entry.renderObject;
    seen.add(ro);
    final origin = (x: entry.originX, y: entry.originY);
    final contentOrigin = entry.contentOrigin;
    final lines = entry.lines;
    final spans = entry.visibleSpans;
    controller._registerParticipant(
      _SelectionParticipant(
        owner: ro,
        getGlobalOrigin: () => origin,
        getContentLines: () => lines,
        getVisibleSpans: () => spans,
        contentOrigin: contentOrigin,
        highlightStyle: entry.highlightStyle,
        highlightRangesByLine: entry.highlightRangesByLine,
      ),
    );
  }

  var contentMoved = false;
  for (final entry in entries) {
    if (entry.visibleSpans.isEmpty) continue;
    final old = previous.remove(entry.renderObject);
    if (old == null) continue;
    final oldOrigin = old.globalOrigin;
    final oldContentOrigin = old.contentOrigin;
    if (oldOrigin.x != entry.originX ||
        oldOrigin.y != entry.originY ||
        (oldContentOrigin != null &&
            (oldContentOrigin.x != entry.contentOrigin.x ||
                oldContentOrigin.y != entry.contentOrigin.y))) {
      contentMoved = true;
    }
  }
  if (previous.isNotEmpty) {
    // A previously visible participant disappeared (scrolled out, clipped,
    // unmounted, or occluded).
    contentMoved = true;
  }
  if (contentMoved && controller.hasSelection) {
    controller.clearSelection();
  }

  for (final owner in managedOwners.toList()) {
    if (!seen.contains(owner)) {
      controller._unregisterParticipant(owner);
    }
  }
  managedOwners
    ..clear()
    ..addAll(seen);
}

/// Whether [localX]/[localY] lands on a visible cell of [ro]'s text.
///
/// A Text render object can be wider/taller than its content when constrained
/// by a parent; presses in the empty remainder are not text hits.
bool selectionPointHitsText(RenderObject ro, double localX, double localY) {
  if (ro is! RenderText && ro is! RenderSelectableText) return false;
  final lines = ro.paint().split('\n');
  final row = localY.floor();
  if (row < 0 || row >= lines.length) return false;
  final width = Style.visibleLength(Style.stripAnsi(lines[row]));
  if (width <= 0) return false;
  final col = localX.floor();
  return col >= 0 && col < width;
}

/// Resolves the selection highlight style from the nearest [ThemeScope] in
/// the mounted tree, falling back to an adaptive theme. Ambient
/// [MediaQuery] brightness, when present in the tree, wins.
Style resolveSelectionHighlightStyleForTree(Element root) {
  Theme? found;
  bool? mediaDark;
  void visit(Element element) {
    final widget = element.widget;
    if (mediaDark == null && widget is MediaQuery) {
      mediaDark = widget.data.hasDarkBackground;
    }
    if (found == null && widget is ThemeScope) {
      found = widget.theme;
    }
    for (final child in element.children) {
      visit(child);
    }
  }

  visit(root);
  final theme = found ?? Theme.adaptive();
  final dark = mediaDark;
  return selectionHighlightStyleForTheme(
    dark == null ? theme : theme.withHasDarkBackground(dark),
  );
}

List<StyleRange> _normalizeStyleRanges(List<StyleRange> ranges) {
  if (ranges.isEmpty) return const [];
  ranges.sort((a, b) {
    final byStart = a.start.compareTo(b.start);
    return byStart != 0 ? byStart : a.end.compareTo(b.end);
  });
  final normalized = <StyleRange>[];
  var cursor = 0;
  for (final range in ranges) {
    final start = math.max(range.start, cursor);
    if (range.end <= start) continue;
    normalized.add(StyleRange(start, range.end, range.style));
    cursor = range.end;
  }
  return normalized;
}

void _addGlobalHighlightRange(
  Map<int, List<StyleRange>> rangesByRow, {
  required int globalY,
  required int originX,
  required int localStart,
  required int localEnd,
  required Style style,
}) {
  if (localEnd <= localStart) return;
  final globalStartX = originX + localStart;
  final globalEndX = originX + localEnd;
  if (globalEndX <= 0) return;
  rangesByRow
      .putIfAbsent(globalY, () => <StyleRange>[])
      .add(StyleRange(math.max(0, globalStartX), globalEndX, style));
}

/// Applies selection highlighting to final frame [lines] for the global
/// selection tracked by [controller].
///
/// Ranges are computed from the registered participants' visible text so
/// blank space and shadowed [SelectionArea] content are not painted over.
/// Widget-local highlight styles and rich-text span overrides win over the
/// app-level [highlightStyle].
List<String> applyGlobalSelectionHighlighting(
  List<String> lines,
  SelectionController controller, {
  required Style highlightStyle,
}) {
  final selectionStart = controller._selectionStart;
  final selectionEnd = controller._selectionEnd;
  if (selectionStart == null || selectionEnd == null) return lines;
  if (lines.isEmpty) return lines;

  final rangesByRow = <int, List<StyleRange>>{};
  for (final fragment in controller._participants.values) {
    final origin = fragment.globalOrigin;
    final contentLines = fragment.getContentLines();
    if (contentLines.isEmpty) continue;

    final localStart = (
      x: selectionStart.x - origin.x,
      y: selectionStart.y - origin.y,
    );
    final localEnd = (
      x: selectionEnd.x - origin.x,
      y: selectionEnd.y - origin.y,
    );
    final startY = math.min(localStart.y, localEnd.y);
    final endY = math.max(localStart.y, localEnd.y);
    if (endY < 0 || startY >= contentLines.length) continue;

    final clampedStartY = startY.clamp(0, contentLines.length - 1);
    final clampedEndY = endY.clamp(0, contentLines.length - 1);
    final visibleRanges = fragment.visibleSpans;
    final participantStyle = fragment.highlightStyle ?? highlightStyle;
    final lineRanges = fragment.highlightRangesByLine;
    for (var y = clampedStartY; y <= clampedEndY; y++) {
      final globalY = origin.y + y;
      if (globalY < 0 || globalY >= lines.length) continue;
      final maxX = Style.visibleLength(Style.stripAnsi(contentLines[y]));
      int startX;
      int endX;
      if (startY == endY) {
        startX = math.min(localStart.x, localEnd.x);
        endX = math.max(localStart.x, localEnd.x);
      } else if (y == startY) {
        startX = localStart.y < localEnd.y ? localStart.x : localEnd.x;
        endX = maxX;
      } else if (y == endY) {
        startX = 0;
        endX = localStart.y < localEnd.y ? localEnd.x : localStart.x;
      } else {
        startX = 0;
        endX = maxX;
      }
      startX = startX.clamp(0, maxX);
      endX = endX.clamp(0, maxX);
      if (startX >= endX) continue;
      final spans = visibleRanges != null && y < visibleRanges.length
          ? visibleRanges[y]
          : null;
      final segments = spans == null
          ? <SelectionCellRange>[(start: startX, end: endX)]
          : [
              for (final span in spans)
                (
                  start: math.max(startX, span.start),
                  end: math.min(endX, span.end),
                ),
            ];
      final lineOverrides = lineRanges != null && y < lineRanges.length
          ? lineRanges[y]
          : const <StyleRange>[];
      final sortedOverrides = lineOverrides.length > 1
          ? (List<StyleRange>.of(lineOverrides)..sort((a, b) {
              final byStart = a.start.compareTo(b.start);
              return byStart != 0 ? byStart : a.end.compareTo(b.end);
            }))
          : lineOverrides;
      for (final segment in segments) {
        if (segment.end <= segment.start) continue;
        if (sortedOverrides.isEmpty) {
          _addGlobalHighlightRange(
            rangesByRow,
            globalY: globalY,
            originX: origin.x,
            localStart: segment.start,
            localEnd: segment.end,
            style: participantStyle,
          );
          continue;
        }
        var cursor = segment.start;
        for (final override in sortedOverrides) {
          if (override.end <= cursor || override.start >= segment.end) {
            continue;
          }
          final overrideStart = math.max(cursor, override.start);
          final overrideEnd = math.min(segment.end, override.end);
          if (overrideStart > cursor) {
            _addGlobalHighlightRange(
              rangesByRow,
              globalY: globalY,
              originX: origin.x,
              localStart: cursor,
              localEnd: overrideStart,
              style: participantStyle,
            );
          }
          _addGlobalHighlightRange(
            rangesByRow,
            globalY: globalY,
            originX: origin.x,
            localStart: overrideStart,
            localEnd: overrideEnd,
            style: override.style,
          );
          cursor = overrideEnd;
          if (cursor >= segment.end) break;
        }
        if (cursor < segment.end) {
          _addGlobalHighlightRange(
            rangesByRow,
            globalY: globalY,
            originX: origin.x,
            localStart: cursor,
            localEnd: segment.end,
            style: participantStyle,
          );
        }
      }
    }
  }

  if (rangesByRow.isEmpty) return lines;

  final result = List<String>.from(lines);
  for (final entry in rangesByRow.entries) {
    final row = entry.key;
    final line = result[row];
    final lineWidth = Style.visibleLength(Style.stripAnsi(line));
    if (lineWidth <= 0) continue;
    final clipped = <StyleRange>[
      for (final range in entry.value)
        if (math.min(range.end, lineWidth) > math.max(range.start, 0))
          StyleRange(
            range.start.clamp(0, lineWidth),
            range.end.clamp(0, lineWidth),
            range.style,
          ),
    ];
    final normalized = _normalizeStyleRanges(clipped);
    if (normalized.isEmpty) continue;
    // Restyle the selected cells with the full selection style. The
    // background-preserving overlay skips cells that already carry a
    // background (for example panel/card containers), which makes global
    // selection invisible in styled layouts.
    result[row] = styleRanges(line, normalized);
  }
  return result;
}
