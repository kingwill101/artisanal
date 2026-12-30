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

/// Provides the app-owned global [SelectionController] to descendants.
///
/// Installed at the root by [WidgetApp] when `textSelectionMode` is
/// [TextSelectionMode.global], or with `mode: TextSelectionMode.disabled` to
/// suppress the existing scoped selection surfaces.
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

List<String> _textRenderObjectLines(RenderObject ro) {
  return ro.paint().split('\n');
}

SelectionPoint _textRenderObjectGlobalOrigin(RenderObject ro) {
  return (
    x: _renderObjectGlobalX(ro).toInt(),
    y: _renderObjectGlobalY(ro).toInt(),
  );
}

/// Republishes the laid-out text renderables in [root] into [controller].
///
/// Runs each frame only in global selection mode. Renderables inside a
/// [SelectionArea] are skipped so the area's own controller shadows global
/// selection for its subtree. Entries in [managedOwners] that are no longer
/// mounted are unregistered from [controller].
void syncGlobalSelectionParticipants({
  required SelectionController controller,
  required Element root,
  required Set<Object> managedOwners,
}) {
  final seen = <RenderObject>{};

  void visit(Element element) {
    if (element.widget is _SelectionScope) return;
    if (element is RenderObjectElement) {
      final ro = element.renderObject;
      if (ro is RenderText ||
          (ro is RenderSelectableText && ro.participatesInGlobalSelection)) {
        seen.add(ro);
        controller._registerParticipant(
          _SelectionParticipant(
            owner: ro,
            getGlobalOrigin: () => _textRenderObjectGlobalOrigin(ro),
            getContentLines: () => _textRenderObjectLines(ro),
          ),
        );
      }
    }
    for (final child in element.children) {
      visit(child);
    }
  }

  visit(root);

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
/// the mounted tree, falling back to the current global theme.
Style resolveSelectionHighlightStyleForTree(Element root) {
  Theme? found;
  void visit(Element element) {
    if (found != null) return;
    final widget = element.widget;
    if (widget is ThemeScope) {
      found = widget.theme;
      return;
    }
    for (final child in element.children) {
      visit(child);
      if (found != null) return;
    }
  }

  visit(root);
  return selectionHighlightStyleForTheme(found ?? currentTheme);
}

List<StyleRange> _mergeStyleRanges(List<StyleRange> ranges) {
  if (ranges.length <= 1) return ranges;
  ranges.sort((a, b) {
    final byStart = a.start.compareTo(b.start);
    return byStart != 0 ? byStart : a.end.compareTo(b.end);
  });
  final merged = <StyleRange>[];
  for (final range in ranges) {
    if (range.end <= range.start) continue;
    if (merged.isEmpty || range.start > merged.last.end) {
      merged.add(range);
      continue;
    }
    final last = merged.removeLast();
    merged.add(
      StyleRange(
        math.min(last.start, range.start),
        math.max(last.end, range.end),
        last.style,
      ),
    );
  }
  return merged;
}

/// Applies selection highlighting to final frame [lines] for the global
/// selection tracked by [controller].
///
/// Ranges are computed from the registered participants' visible text so
/// blank space and shadowed [SelectionArea] content are not painted over.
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
      final globalStartX = origin.x + startX;
      final globalEndX = origin.x + endX;
      if (globalEndX <= 0) continue;
      rangesByRow
          .putIfAbsent(globalY, () => <StyleRange>[])
          .add(
            StyleRange(math.max(0, globalStartX), globalEndX, highlightStyle),
          );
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
    final merged = _mergeStyleRanges(clipped);
    if (merged.isEmpty) continue;
    result[row] = line.contains('\x1b')
        ? overlayBackgroundRangesPreservingAnsi(line, merged)
        : styleRanges(line, merged);
  }
  return result;
}
