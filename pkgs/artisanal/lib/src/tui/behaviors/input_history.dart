/// Headless input history navigation with draft preservation.
///
/// {@category TUI}
library;

import '../key.dart';
import '../msg.dart';
import 'behavior.dart';

/// Proposal emitted by [InputHistoryBehavior] when navigation selects a
/// history entry or restores the draft.
///
/// The behavior does not own the edited text. Hosts apply [text] to their
/// text editing model (for example `TextEditingBehavior.setText` or a callback)
/// and keep history browsing active until another proposal replaces it.
///
/// {@category TUI}
final class InputHistoryChangedMsg extends Msg {
  /// Creates a history navigation proposal.
  const InputHistoryChangedMsg({required this.text, this.index});

  /// Proposed input text.
  final String text;

  /// Index into [InputHistoryBehavior.entries] for a history entry, or `null`
  /// when restoring the preserved draft.
  final int? index;

  @override
  String toString() => 'InputHistoryChangedMsg(text: $text, index: $index)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is InputHistoryChangedMsg &&
          text == other.text &&
          index == other.index;

  @override
  int get hashCode => Object.hash(text, index);
}

/// Previous/next history navigation with draft preservation.
///
/// History entries are ordered oldest to newest. `up`/`previous` walks toward
/// older entries and `down`/`next` walks back toward the draft; leaving the
/// newest entry restores the draft captured when navigation started.
///
/// The behavior owns its entries (if constructed with them), active navigation
/// index, and captured draft. Host text is read through [currentText] so the
/// draft can be captured without coupling the behavior to a particular
/// editor. When [currentText] changes while a history entry is active (for
/// example the user edits a recalled entry), navigation resets and the new
/// text becomes the draft.
///
/// `up`/`down` without modifiers are handled while focused. With no entries
/// `up` bubbles; with no active history entry `down` bubbles so hosts can use
/// down for suggestions or cursor movement. Boundary navigation is consumed
/// without emitting a duplicate proposal.
///
/// {@category TUI}
final class InputHistoryBehavior implements KeyHandling, DisposableBehavior {
  /// Creates an input history behavior.
  ///
  /// [entries] are ordered oldest to newest and copied. [currentText] reads
  /// the host's current editing text for draft capture; when omitted the
  /// behavior preserves the last draft it captured (initially empty).
  /// [maxEntries] bounds retained history, dropping oldest entries.
  InputHistoryBehavior({
    Iterable<String> entries = const <String>[],
    String Function()? currentText,
    int? maxEntries,
  }) : assert(maxEntries == null || maxEntries > 0) {
    _entries = List<String>.of(entries, growable: true);
    _currentText = currentText;
    _maxEntries = maxEntries;
    _trimToMax();
  }

  late List<String> _entries;
  late final String Function()? _currentText;
  late final int? _maxEntries;
  int? _activeIndex;
  String _draft = '';
  bool _disposed = false;

  /// History entries in oldest-to-newest order (unmodifiable snapshot).
  List<String> get entries => List<String>.unmodifiable(_entries);

  /// Active history entry index, or `null` when not browsing history.
  int? get activeIndex => _activeIndex;

  /// Active history entry, or `null` when not browsing history.
  String? get activeEntry {
    final index = _activeIndex;
    if (index == null || index < 0 || index >= _entries.length) return null;
    return _entries[index];
  }

  /// Preserved draft captured when navigation entered the history.
  String get draft => _draft;

  /// Whether an older history entry is currently selected.
  bool get isBrowsing => _activeIndex != null;

  /// Maximum number of retained entries, or `null` when unbounded.
  int? get maxEntries => _maxEntries;

  /// Whether this behavior has been disposed.
  bool get isDisposed => _disposed;

  /// Records a submitted [entry] and exits history browsing.
  void record(String entry) {
    if (_disposed) return;
    _entries.add(entry);
    _trimToMax();
    _activeIndex = null;
    _draft = '';
  }

  /// Replaces the history with [entries] (oldest to newest) and exits
  /// browsing. The draft is cleared; the next navigation captures host text.
  void replaceEntries(Iterable<String> entries) {
    if (_disposed) return;
    _entries = List<String>.of(entries, growable: true);
    _trimToMax();
    _activeIndex = null;
    _draft = '';
  }

  /// Clears all entries, navigation state, and draft.
  void clear() {
    if (_disposed) return;
    _entries = <String>[];
    _activeIndex = null;
    _draft = '';
  }

  @override
  DispatchResult onKey(KeyMsg msg, BehaviorContext context) {
    if (_disposed || !context.isFocused) return const Bubble();
    final key = msg.key;
    if (key.isRelease || key.hasModifier) return const Bubble();
    switch (key.type) {
      case KeyType.up:
        return previous(context);
      case KeyType.down:
        return next(context);
      default:
        return const Bubble();
    }
  }

  /// Navigates to the previous (older) history entry.
  DispatchResult previous(BehaviorContext context) {
    if (_disposed || !context.isFocused) return const Bubble();
    if (_entries.isEmpty) return const Bubble();
    _syncWithHostText();
    if (_activeIndex == null) {
      _draft = _currentText?.call() ?? _draft;
      _activeIndex = _entries.length - 1;
    } else if (_activeIndex! > 0) {
      _activeIndex = _activeIndex! - 1;
    } else {
      // Already at the oldest entry: consume the key without re-proposing.
      return const Handled();
    }
    final index = _activeIndex!;
    return Handled(
      effects: <BehaviorEffect>[
        Emit(InputHistoryChangedMsg(text: _entries[index], index: index)),
      ],
    );
  }

  /// Navigates to the next (newer) entry, restoring the draft past the newest.
  DispatchResult next(BehaviorContext context) {
    if (_disposed || !context.isFocused) return const Bubble();
    _syncWithHostText();
    final active = _activeIndex;
    if (active == null) return const Bubble();
    if (active == _entries.length - 1) {
      _activeIndex = null;
      return Handled(
        effects: <BehaviorEffect>[Emit(InputHistoryChangedMsg(text: _draft))],
      );
    }
    _activeIndex = active + 1;
    final index = _activeIndex!;
    return Handled(
      effects: <BehaviorEffect>[
        Emit(InputHistoryChangedMsg(text: _entries[index], index: index)),
      ],
    );
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _activeIndex = null;
    _draft = '';
  }

  void _syncWithHostText() {
    final active = _activeIndex;
    final reader = _currentText;
    if (active == null || reader == null) return;
    if (active < 0 || active >= _entries.length) {
      _activeIndex = null;
      return;
    }
    final current = reader();
    if (current != _entries[active]) {
      // Host text changed while a history entry was active: treat it as the
      // new draft and leave history browsing instead of overwriting the edit.
      _activeIndex = null;
      _draft = current;
    }
  }

  void _trimToMax() {
    final max = _maxEntries;
    if (max == null || _entries.length <= max) return;
    _entries.removeRange(0, _entries.length - max);
  }
}
