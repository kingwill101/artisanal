part of 'selection.dart';

/// Receives selected plain text without terminal styling escapes.
typedef SelectionCallback = void Function(String text);

/// Manages text selection state independently of scroll.
///
/// Holds selection start/end coordinates, a selecting flag, and provides
/// methods for text extraction and highlighting. Used by both
/// [SelectableText] (per-widget) and [SelectionArea] (cross-widget).
class SelectionController {
  SelectionController({
    DateTime Function()? nowProvider,
    this.multiClickTimeout = const Duration(milliseconds: 500),
  }) : _nowProvider = nowProvider ?? (() => DateTime.now().toUtc());

  /// Start of selection in widget-local coordinates (column, line).
  ({int x, int y})? _selectionStart;

  /// End of selection in widget-local coordinates (column, line).
  ({int x, int y})? _selectionEnd;

  /// Whether a drag-selection is in progress.
  bool _selecting = false;

  /// Timestamp of the last click, for double-click word selection.
  DateTime? _lastClickTime;

  /// Position of the last click, for double-click detection.
  ({int x, int y})? _lastClickPos;

  /// Sequential click count at the last click position.
  int _lastClickCount = 0;

  final Map<Object, _SelectionParticipant> _participants =
      <Object, _SelectionParticipant>{};

  final Set<void Function()> _listeners = <void Function()>{};
  final Set<void Function()? Function()> _completionListeners = {};
  final DateTime Function() _nowProvider;

  /// Maximum spacing between clicks that still counts as sequential.
  final Duration multiClickTimeout;

  // ---- Public API ----

  /// The selection start point, or null.
  ({int x, int y})? get selectionStart => _selectionStart;

  /// The selection end point, or null.
  ({int x, int y})? get selectionEnd => _selectionEnd;

  /// Whether a selection is currently active.
  bool get hasSelection => _selectionStart != null && _selectionEnd != null;

  /// Whether a drag-selection is in progress.
  bool get selecting => _selecting;

  /// Whether any selectable fragments are registered with this controller.
  bool get hasParticipants => _participants.isNotEmpty;

  /// Registers a click at [position] and returns the sequential click count.
  int registerClick(({int x, int y}) position) {
    final now = _nowProvider();
    final isSequential =
        _lastClickTime != null &&
        now.difference(_lastClickTime!) < multiClickTimeout &&
        _lastClickPos == position;
    final count = isSequential ? math.min(_lastClickCount + 1, 3) : 1;
    _lastClickTime = now;
    _lastClickPos = position;
    _lastClickCount = count;
    return count;
  }

  /// Sets the selection and notifies listeners.
  void setSelection({
    required ({int x, int y}) start,
    required ({int x, int y}) end,
  }) {
    _selectionStart = start;
    _selectionEnd = end;
    _notifyListeners();
  }

  /// Clears the selection and notifies listeners.
  void clearSelection() {
    if (_selectionStart == null && _selectionEnd == null) return;
    _selectionStart = null;
    _selectionEnd = null;
    _selecting = false;
    _notifyListeners();
  }

  /// Adds a listener that is called when the selection changes.
  void addListener(void Function() listener) {
    _listeners.add(listener);
  }

  /// Removes a previously added listener.
  void removeListener(void Function() listener) {
    _listeners.remove(listener);
  }

  void _notifyListeners() {
    for (final listener in _listeners.toList()) {
      listener();
    }
  }

  void _notifySelectionEnd() {
    final callbacks = [
      for (final listener in _completionListeners.toList()) ?listener(),
    ];
    for (final callback in callbacks) {
      callback();
    }
  }

  /// Extracts the selected text from content [lines].
  String getSelectedText(List<String> lines) {
    return extractSelectedText(
      lines,
      selectionStart: _selectionStart,
      selectionEnd: _selectionEnd,
    );
  }

  /// Extracts the selected text across all registered participants.
  ///
  /// Registered fragments are joined in reading order: top-to-bottom and
  /// then
  /// left-to-right, matching the behavior we want for shared drag
  /// selection
  /// inside a [SelectionArea].
  String getSelectedRegisteredText() {
    if (!hasSelection || _participants.isEmpty) return '';

    final fragments = _participants.values.toList()
      ..sort((a, b) {
        final aOrigin = a.globalOrigin;
        final bOrigin = b.globalOrigin;
        final byY = aOrigin.y.compareTo(bOrigin.y);
        if (byY != 0) return byY;
        return aOrigin.x.compareTo(bOrigin.x);
      });

    final selected = <String>[];
    for (final fragment in fragments) {
      final text = _extractSelectedTextForParticipant(fragment);
      if (text.isNotEmpty) {
        selected.add(text);
      }
    }

    return selected.join('\n');
  }

  /// Extracts the selected text for a single registered [owner].
  ///
  /// Returns `''` when [owner] is not registered or its visible range does
  /// not intersect the current selection. Global participants use this so
  /// widget callbacks respect viewport clipping and occlusion.
  String getSelectedTextForParticipant(Object owner) {
    if (!hasSelection) return '';
    final fragment = _participants[owner];
    if (fragment == null) return '';
    return _extractSelectedTextForParticipant(fragment);
  }

  String _extractSelectedTextForParticipant(_SelectionParticipant fragment) {
    final origin = fragment.globalOrigin;
    final localStart = (
      x: _selectionStart!.x - origin.x,
      y: _selectionStart!.y - origin.y,
    );
    final localEnd = (
      x: _selectionEnd!.x - origin.x,
      y: _selectionEnd!.y - origin.y,
    );
    return extractSelectedTextWithVisibility(
      fragment.getContentLines(),
      selectionStart: localStart,
      selectionEnd: localEnd,
      visibleRanges: fragment.visibleSpans,
    );
  }

  _RegisteredSelectionTarget? _snapGlobalPointToRegisteredRow(
    SelectionPoint point, {
    bool preferContainment = false,
  }) {
    _RegisteredSelectionTarget? best;
    var bestDistanceY = 1 << 30;
    var bestDistanceX = 1 << 30;
    var bestContained = false;

    for (final fragment in _participants.values) {
      final origin = fragment.globalOrigin;
      final lines = fragment.getContentLines();
      final rowRanges = fragment.visibleSpans;
      for (var localY = 0; localY < lines.length; localY++) {
        final rowY = origin.y + localY;
        final distanceY = (point.y - rowY).abs();
        if (distanceY > bestDistanceY) continue;

        final line = Style.stripAnsi(lines[localY]);
        final maxX = Style.visibleLength(line);
        final ranges = rowRanges != null && localY < rowRanges.length
            ? rowRanges[localY]
            : null;
        final cells = ranges ?? <SelectionCellRange>[(start: 0, end: maxX)];
        for (final range in cells) {
          final rangeStart = range.start.clamp(0, maxX);
          final rangeEnd = range.end.clamp(rangeStart, maxX);
          if (rangeEnd < rangeStart) continue;
          final rangeGlobalStart = origin.x + rangeStart;
          final rangeGlobalEnd = origin.x + rangeEnd;
          final snappedGlobalX = point.x.clamp(
            rangeGlobalStart,
            rangeGlobalEnd,
          );
          final contained =
              preferContainment &&
              point.x >= rangeGlobalStart &&
              point.x < rangeGlobalEnd;
          final distanceX = contained ? 0 : (point.x - snappedGlobalX).abs();
          final effectiveX = contained ? point.x : snappedGlobalX;
          final target = _RegisteredSelectionTarget(
            globalPoint: (x: effectiveX, y: rowY),
            localX: effectiveX - origin.x,
            localY: localY,
            lines: lines,
          );

          final isBetter =
              best == null ||
              distanceY < bestDistanceY ||
              (distanceY == bestDistanceY &&
                  (contained && !bestContained ||
                      (contained == bestContained &&
                          (distanceX < bestDistanceX ||
                              (distanceX == bestDistanceX &&
                                  (target.globalPoint.y < best.globalPoint.y ||
                                      (target.globalPoint.y ==
                                              best.globalPoint.y &&
                                          target.globalPoint.x <
                                              best.globalPoint.x)))))));
          if (isBetter) {
            best = target;
            bestDistanceY = distanceY;
            bestDistanceX = distanceX;
            bestContained = contained;
          }
        }
      }
    }

    return best;
  }

  void _registerParticipant(_SelectionParticipant participant) {
    _participants[participant.owner] = participant;
  }

  void _unregisterParticipant(Object owner) {
    _participants.remove(owner);
  }

  /// Registers a text fragment for selection extraction.
  ///
  /// [getGlobalOrigin] returns the fragment's current screen-space origin and
  /// [getContentLines] returns its styled lines. Used by global text
  /// selection, where participants are generated from the render tree.
  void registerParticipant({
    required Object owner,
    required SelectionPoint Function() getGlobalOrigin,
    required List<String> Function() getContentLines,
    List<List<SelectionCellRange>>? Function()? getVisibleSpans,
  }) {
    _registerParticipant(
      _SelectionParticipant(
        owner: owner,
        getGlobalOrigin: getGlobalOrigin,
        getContentLines: getContentLines,
        getVisibleSpans: getVisibleSpans,
      ),
    );
  }

  /// Removes a participant previously added with [registerParticipant].
  void unregisterParticipant(Object owner) => _unregisterParticipant(owner);

  /// Whether [owner] is currently registered as a participant.
  bool hasParticipant(Object owner) => _participants.containsKey(owner);

  /// Snaps [point] to the nearest registered participant row.
  SelectionPoint? snapToParticipantRow(SelectionPoint point) {
    return _snapGlobalPointToRegisteredRow(point)?.globalPoint;
  }

  /// Starts a global drag selection at [start].
  ///
  /// When [extend] is true and a selection already exists, the existing
  /// selection start stays anchored and [start] becomes the new endpoint.
  void beginGlobalDragSelection(SelectionPoint start, {bool extend = false}) {
    if (extend && _selectionStart != null) {
      _selectionEnd = start;
    } else {
      _selectionStart = start;
      _selectionEnd = start;
    }
    _selecting = true;
    _notifyListeners();
  }

  /// Updates the endpoint of an active global drag selection.
  void updateGlobalDragSelection(SelectionPoint end) {
    if (!_selecting || _selectionStart == null) return;
    if (_selectionEnd == end) return;
    _selectionEnd = end;
    _notifyListeners();
  }

  /// Completes an active global drag selection and notifies completion
  /// listeners.
  void finishGlobalDragSelection() {
    final wasSelecting = _selecting;
    _selecting = false;
    _notifyListeners();
    if (wasSelecting) {
      _notifySelectionEnd();
    }
  }

  /// Selects the word at [point] (double-click) and completes the selection.
  bool selectGlobalWordAt(SelectionPoint point) {
    final target = _snapGlobalPointToRegisteredRow(
      point,
      preferContainment: true,
    );
    if (target == null) return false;
    final plain = Style.stripAnsi(target.lines[target.localY]);
    final charIndex = selectionCellColumnToCharIndex(plain, target.localX);
    final (startChar, endChar) = findWordAt(
      target.lines,
      charIndex,
      target.localY,
    );
    final startX = selectionCharIndexToCellColumn(plain, startChar);
    final endX = selectionCharIndexToCellColumn(plain, endChar);
    _selectionStart = (
      x: target.globalPoint.x - target.localX + startX,
      y: target.globalPoint.y,
    );
    _selectionEnd = (
      x: target.globalPoint.x - target.localX + endX,
      y: target.globalPoint.y,
    );
    _selecting = false;
    _notifyListeners();
    _notifySelectionEnd();
    return true;
  }

  /// Selects the full line at [point] (triple-click) and completes the
  /// selection.
  bool selectGlobalLineAt(SelectionPoint point) {
    final target = _snapGlobalPointToRegisteredRow(
      point,
      preferContainment: true,
    );
    if (target == null) return false;
    final (startX, endX) = findLineAt(target.lines, target.localY);
    _selectionStart = (
      x: target.globalPoint.x - target.localX + startX,
      y: target.globalPoint.y,
    );
    _selectionEnd = (
      x: target.globalPoint.x - target.localX + endX,
      y: target.globalPoint.y,
    );
    _selecting = false;
    _notifyListeners();
    _notifySelectionEnd();
    return true;
  }
}

class _SelectionParticipant {
  const _SelectionParticipant({
    required this.owner,
    required this.getGlobalOrigin,
    required this.getContentLines,
    this.getVisibleSpans,
    this.contentOrigin,
    this.highlightStyle,
    this.highlightRangesByLine,
  });

  final Object owner;
  final SelectionPoint Function() getGlobalOrigin;
  final List<String> Function() getContentLines;
  final List<List<SelectionCellRange>>? Function()? getVisibleSpans;

  /// Unclipped content origin in screen coordinates, used to detect scroll
  /// movement even when clipping cancels the visible slice's translation.
  final SelectionPoint? contentOrigin;

  /// Optional widget-local selection highlight style overriding the app
  /// theme style for this participant's cells.
  final Style? highlightStyle;

  /// Optional per-line selection style overrides (for example rich-text
  /// spans), in the participant's visible line coordinates.
  final List<List<StyleRange>>? highlightRangesByLine;

  SelectionPoint get globalOrigin => getGlobalOrigin();
  List<List<SelectionCellRange>>? get visibleSpans => getVisibleSpans?.call();
}

class _RegisteredSelectionTarget {
  const _RegisteredSelectionTarget({
    required this.globalPoint,
    required this.localX,
    required this.localY,
    required this.lines,
  });

  final SelectionPoint globalPoint;
  final int localX;
  final int localY;
  final List<String> lines;
}
