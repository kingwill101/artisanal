import 'package:artisanal/style.dart';

import '../terminal/ansi.dart';
import 'cmd.dart';
import 'key.dart';
import 'msg.dart';

/// Help information for a key binding.
///
/// Contains the key representation and description for display in help views.
class Help {
  const Help({this.key = '', this.desc = ''});

  /// The key representation (e.g., "↑/k", "ctrl+c").
  final String key;

  /// Description of what the key does (e.g., "move up", "quit").
  final String desc;

  /// Returns true if this help has content.
  bool get hasContent => key.isNotEmpty || desc.isNotEmpty;
}

/// A key binding that maps keys to actions with optional help text.
///
/// Key bindings are the foundation of TUI keyboard navigation. They allow
/// you to define which keys trigger which actions, and provide help text
/// for user documentation.
///
/// ## Example
///
/// ```dart
/// final upBinding = KeyBinding(
///   keys: ['up', 'k'],
///   help: Help(key: '↑/k', desc: 'move up'),
/// );
///
/// final quitBinding = KeyBinding(
///   keys: ['q', 'ctrl+c'],
///   help: Help(key: 'q', desc: 'quit'),
/// );
/// ```
class KeyBinding {
  /// Creates a new key binding.
  KeyBinding({
    List<String>? keys,
    Help? help,
    this._disabled = false,
    this.handler,
    this.action,
  }) : keys = keys ?? [],
       help = help ?? const Help();

  /// Creates a key binding with the given keys.
  factory KeyBinding.withKeys(List<String> keys) {
    return KeyBinding(keys: keys);
  }

  /// Creates a key binding with keys and help text.
  factory KeyBinding.withHelp(List<String> keys, String keyText, String desc) {
    return KeyBinding(
      keys: keys,
      help: Help(key: keyText, desc: desc),
    );
  }

  /// Optional handler invoked when this binding is activated.
  ///
  /// Used by [activate] to produce a [Cmd] when the binding matches a key.
  /// When `null`, [activate] returns `null` even if the key matches.
  final Cmd? Function()? handler;

  /// Widget-level callback invoked when this binding is intercepted.
  ///
  /// Used by [KeyMap.intercept] for direct side effects in StatefulWidget
  /// states. When `null`, [intercept] skips this binding.
  final void Function()? action;

  /// Returns `true` if this binding is enabled and [msg] matches its keys.
  bool matches(KeyMsg msg) => enabled && keyMatches(msg.key, [this]);

  /// Attempts to activate this binding for [msg].
  ///
  /// Returns the result of [handler] when the binding is enabled and the
  /// key matches [msg], or `null` otherwise.
  Cmd? activate(KeyMsg msg) {
    if (!enabled || handler == null) return null;
    if (!matches(msg)) return null;
    return handler!();
  }

  /// The keys that trigger this binding.
  List<String> keys;

  /// The help information for this binding.
  Help help;

  bool _disabled;

  /// Sets the help text for this binding.
  void setHelp(String key, String desc) {
    help = Help(key: key, desc: desc);
  }

  /// Whether this binding is enabled.
  ///
  /// Disabled bindings won't be activated and won't show up in help.
  bool get enabled => !_disabled && keys.isNotEmpty;

  /// Enables or disables this binding.
  set enabled(bool value) => _disabled = !value;

  /// Disables this binding.
  void disable() => _disabled = true;

  /// Enables this binding.
  void enable() => _disabled = false;

  /// Removes the keys and help from this binding, effectively nullifying it.
  void unbind() {
    keys = [];
    help = const Help();
  }
}

/// Checks if a key message matches any of the given bindings.
///
/// This is the primary way to check if user input matches a key binding.
///
/// ## Example
///
/// ```dart
/// final keyMap = MyKeyMap();
///
/// (Model, Cmd?) update(Msg msg) {
///   return switch (msg) {
///     KeyMsg(:final key) when keyMatches(key, keyMap.up) =>
///       (moveUp(), null),
///     KeyMsg(:final key) when keyMatches(key, keyMap.down) =>
///       (moveDown(), null),
///     KeyMsg(:final key) when keyMatches(key, keyMap.quit) =>
///       (this, Cmd.quit()),
///     _ => (this, null),
///   };
/// }
/// ```
bool keyMatches(Key key, List<KeyBinding> bindings) {
  final keyStr = key.toString();
  // Extract the key name from Key(...) format
  final keyName = keyStr.startsWith('Key(') && keyStr.endsWith(')')
      ? keyStr.substring(4, keyStr.length - 1)
      : keyStr;
  final caseSensitiveRunes =
      key.type == KeyType.runes &&
      !key.ctrl &&
      !key.alt &&
      !key.meta &&
      !key.hyper &&
      !key.superKey;
  final keyNameCmp = caseSensitiveRunes ? keyName : keyName.toLowerCase();
  final keyStrCmp = caseSensitiveRunes ? keyStr : keyStr.toLowerCase();
  final canonicalKey = _canonicalKey(key);

  for (final binding in bindings) {
    if (!binding.enabled) continue;
    for (final k in binding.keys) {
      // Shortcut-string specs use the canonical base + modifier comparison
      // (modifier order, case, named-key aliases, uppercase-as-shift). Opaque
      // legacy specs (e.g. `Key(Up)`) keep the original string/alias path.
      final parsed = tryParseShortcutKey(k);
      if (parsed != null) {
        if (canonicalKey == parsed) return true;
        continue;
      }

      // For character keys (runes), match case-sensitively
      // For other keys, match case-insensitively
      final kCmp = caseSensitiveRunes ? k : k.toLowerCase();
      final matches = keyNameCmp == kCmp || keyStrCmp == kCmp;
      if (matches) return true;

      // Handle special aliases (e.g., ' ' for space and 'pgup' for Page Up).
      if (_keyMatchesAlias(key, k)) return true;
    }
  }
  return false;
}

/// Shared alias table for shortcut parsing and legacy alias matching.
const Map<String, KeyType> _keyTypeAliases = {
  'enter': KeyType.enter,
  'return': KeyType.enter,
  'esc': KeyType.escape,
  'escape': KeyType.escape,
  'tab': KeyType.tab,
  'space': KeyType.space,
  'spacebar': KeyType.space,
  'backspace': KeyType.backspace,
  'bs': KeyType.backspace,
  'delete': KeyType.delete,
  'del': KeyType.delete,
  'insert': KeyType.insert,
  'ins': KeyType.insert,
  'up': KeyType.up,
  'down': KeyType.down,
  'left': KeyType.left,
  'right': KeyType.right,
  'arrowup': KeyType.up,
  'arrowdown': KeyType.down,
  'arrowleft': KeyType.left,
  'arrowright': KeyType.right,
  'home': KeyType.home,
  'end': KeyType.end,
  'pgup': KeyType.pageUp,
  'pageup': KeyType.pageUp,
  'page-up': KeyType.pageUp,
  'pgdown': KeyType.pageDown,
  'pgdn': KeyType.pageDown,
  'pagedown': KeyType.pageDown,
  'page-down': KeyType.pageDown,
};

final Map<String, KeyType> _keyTypesByName = {
  for (final type in KeyType.values) type.name.toLowerCase(): type,
};

/// Maps unmodified binding aliases to their corresponding key.
bool _keyMatchesAlias(Key key, String alias) {
  if (key.hasModifier) return false;
  switch (key.type) {
    case KeyType.space:
      if (alias == ' ') return true;
    case KeyType.tab:
      if (alias == '\t') return true;
    case KeyType.enter:
      if (alias == '\n' || alias == '\r') return true;
    case KeyType.escape:
      if (alias == Ansi.escape) return true;
    default:
      break;
  }
  final mapped = _keyTypeAliases[alias.toLowerCase()];
  return mapped != null && key.type == mapped;
}

/// Normalizes [key] into its canonical base-key-plus-modifiers form.
///
/// ASCII letter runes are lowercased and uppercase implies Shift, so a decoder
/// that reports an uppercase glyph without the Shift flag still matches
/// `shift+g`/`G` while `g` remains distinct. Raw space/control runes fold onto
/// their canonical [KeyType] (`space`, `tab`, `enter`, `escape`, `backspace`).
/// Release/repeat flags are ignored (as in [Key.==]).
///
/// D4 input-parity note: layout independence is limited to ASCII case and
/// named-key aliases because `artisanal.Key` (and the UV adapter) drops
/// physical `baseCode`/`shiftedCode` information, so shifted symbols and
/// non-Latin layouts cannot be matched independent of keyboard layout here.
Key _canonicalKey(Key key) {
  var type = key.type;
  var runes = key.runes;
  var shift = key.shift;

  if (type == KeyType.runes && runes.length == 1) {
    final r = runes.single;
    if (r == 0x20) {
      type = KeyType.space;
      runes = const [];
    } else if (r >= 0x41 && r <= 0x5A) {
      runes = [r + 0x20];
      shift = true;
    } else if (r >= 0x61 && r <= 0x7A) {
      runes = [r];
    } else {
      switch (r) {
        case 0x09:
          type = KeyType.tab;
          runes = const [];
        case 0x0A:
        case 0x0D:
          type = KeyType.enter;
          runes = const [];
        case 0x1B:
          type = KeyType.escape;
          runes = const [];
        case 0x7F:
        case 0x08:
          type = KeyType.backspace;
          runes = const [];
      }
    }
  }

  return Key(
    type,
    runes: type == KeyType.runes ? List<int>.unmodifiable(runes) : const [],
    ctrl: key.ctrl,
    alt: key.alt,
    shift: shift,
    meta: key.meta,
    hyper: key.hyper,
    superKey: key.superKey,
  );
}

bool _parseModifierTokens(String source, Set<String> out) {
  if (source.isEmpty) return false;
  for (final raw in source.split('+')) {
    final token = raw.trim().toLowerCase();
    switch (token) {
      case 'ctrl':
      case 'control':
        out.add('ctrl');
      case 'alt':
      case 'opt':
      case 'option':
        out.add('alt');
      case 'shift':
        out.add('shift');
      case 'meta':
      case 'cmd':
      case 'command':
        out.add('meta');
      case 'hyper':
        out.add('hyper');
      case 'super':
      case 'superkey':
      case 'win':
      case 'windows':
        out.add('super');
      default:
        return false;
    }
  }
  return true;
}

final Map<String, Key?> _shortcutParseCache = <String, Key?>{};

/// Parses a shortcut string into the canonical [Key] used for comparison.
///
/// Supports `ctrl+k`, `shift+tab`, `enter`, `f5`, `ctrl+shift+p`, aliases such
/// as `esc`/`escape`, `pgup`/`pageup`, and literal `++` forms. Modifier order
/// and name case are normalized; uppercase ASCII key letters imply Shift.
/// Returns `null` when [shortcut] is empty or invalid.
Key? tryParseShortcutKey(String shortcut) {
  if (_shortcutParseCache.containsKey(shortcut)) {
    return _shortcutParseCache[shortcut];
  }
  final parsed = _parseShortcutKey(shortcut);
  _shortcutParseCache[shortcut] = parsed;
  return parsed;
}

/// Like [tryParseShortcutKey], but throws [FormatException] when invalid.
Key parseShortcutKey(String shortcut) {
  final key = tryParseShortcutKey(shortcut);
  if (key == null) throw FormatException('Invalid shortcut', shortcut);
  return key;
}

Key? _parseShortcutKey(String shortcut) {
  if (shortcut.isEmpty) return null;

  // A single whitespace/control character is itself a key (` `, `\t`, ...);
  // only multi-character specs are trimmed.
  final spec = shortcut.runes.length == 1 ? shortcut : shortcut.trim();
  if (spec.isEmpty) return null;

  final modifiers = <String>{};
  late String keyToken;

  if (spec == '+') {
    keyToken = '+';
  } else if (spec.endsWith('++')) {
    // `ctrl++` / `shift+ctrl++`: the trailing '+' is the literal key.
    keyToken = '+';
    var modPart = spec.substring(0, spec.length - 2);
    if (modPart.endsWith('+')) {
      modPart = modPart.substring(0, modPart.length - 1);
    }
    if (!_parseModifierTokens(modPart, modifiers)) return null;
  } else {
    final plus = spec.lastIndexOf('+');
    if (plus < 0) {
      keyToken = spec;
    } else {
      final modPart = spec.substring(0, plus);
      keyToken = spec.substring(plus + 1);
      if (!_parseModifierTokens(modPart, modifiers)) return null;
    }
  }

  if (keyToken.runes.length != 1) keyToken = keyToken.trim();
  if (keyToken.isEmpty) return null;

  final ctrl = modifiers.contains('ctrl');
  final alt = modifiers.contains('alt');
  final shift = modifiers.contains('shift');
  final meta = modifiers.contains('meta');
  final hyper = modifiers.contains('hyper');
  final superKey = modifiers.contains('super');

  final lower = keyToken.toLowerCase();
  if (lower == 'backtab') {
    return Key(
      KeyType.tab,
      ctrl: ctrl,
      alt: alt,
      shift: true,
      meta: meta,
      hyper: hyper,
      superKey: superKey,
    );
  }

  final named = _keyTypeAliases[lower] ?? _keyTypesByName[lower];
  if (named != null && named != KeyType.runes && named != KeyType.unknown) {
    return Key(
      named,
      ctrl: ctrl,
      alt: alt,
      shift: shift,
      meta: meta,
      hyper: hyper,
      superKey: superKey,
    );
  }

  final runes = keyToken.runes.toList(growable: false);
  if (runes.length != 1) return null;

  // Reuse the same key normalization for characters so aliases like ' ' `\t`,
  // control runes, and uppercase-as-shift behave identically on both sides.
  final base = _canonicalKey(Key(KeyType.runes, runes: [runes.single]));
  return Key(
    base.type,
    runes: base.runes,
    ctrl: ctrl,
    alt: alt,
    shift: shift || base.shift,
    meta: meta,
    hyper: hyper,
    superKey: superKey,
  );
}

/// Checks if a key matches a single binding.
bool keyMatchesSingle(Key key, KeyBinding binding) {
  return keyMatches(key, [binding]);
}

/// Extension to check key matches more fluently.
extension KeyMatchExtension on Key {
  /// Returns true if this key matches any of the given bindings.
  bool matches(List<KeyBinding> bindings) => keyMatches(this, bindings);

  /// Returns true if this key matches the given binding.
  bool matchesSingle(KeyBinding binding) => keyMatchesSingle(this, binding);
}

/// Extension to check KeyMsg matches.
extension KeyMsgMatchExtension on KeyMsg {
  /// Returns true if this key message matches any of the given bindings.
  bool matches(List<KeyBinding> bindings) => keyMatches(key, bindings);

  /// Returns true if this key message matches the given binding.
  bool matchesSingle(KeyBinding binding) => keyMatchesSingle(key, binding);
}

/// A collection of key bindings forming a key map.
///
/// Use this to group related bindings for help views and dispatch. Handlers
/// are placed directly on each [KeyBinding] via the `handler` parameter.
///
/// ## Basic usage (subclass)
///
/// ```dart
/// class MyKeyMap extends KeyMap {
///   MyKeyMap() {
///     shortHelp = [up, down, quit];
///     fullHelp = [
///       [up, down],
///       [quit],
///     ];
///   }
///
///   final up = KeyBinding.withHelp(['up', 'k'], '↑/k', 'move up');
///   final down = KeyBinding.withHelp(['down', 'j'], '↓/j', 'move down');
///   final quit = KeyBinding.withHelp(['q', 'ctrl+c'], 'q', 'quit');
/// }
/// ```
///
/// ## With handlers
///
/// ```dart
/// class AppKeyMap extends KeyMap {
///   AppKeyMap() {
///     shortHelp = [quit, help];
///     fullHelp = [[quit], [help]];
///   }
///
///   final quit = KeyBinding(
///     keys: ['q'],
///     help: Help(key: 'q', desc: 'quit'),
///     handler: () => Cmd.quit(),
///   );
///   final help = KeyBinding(
///     keys: ['?'],
///     help: Help(key: '?', desc: 'toggle help'),
///     handler: () => Cmd.message(ToggleHelpMsg()),
///   );
/// }
/// ```
///
/// In your model:
/// ```dart
/// (Model, Cmd?) update(Msg msg) {
///   if (msg case KeyMsg()) {
///     final cmd = keyMap.handle(msg);
///     if (cmd != null) return (this, cmd);
///   }
///   return (this, null);
/// }
/// ```
class KeyMap {
  /// Creates a new key map.
  KeyMap({
    List<KeyBinding>? shortHelp,
    List<List<KeyBinding>>? fullHelp,
    this.chords,
  }) : shortHelp = shortHelp ?? [],
       fullHelp = fullHelp ?? [];

  /// Creates a key map with [bindings] set as both short and full help.
  ///
  /// Shorthand for:
  /// ```dart
  /// KeyMap(shortHelp: bindings, fullHelp: [bindings])
  /// ```
  factory KeyMap.simple(List<KeyBinding> bindings) {
    return KeyMap(shortHelp: bindings, fullHelp: [bindings]);
  }

  /// Bindings for the short help view.
  ///
  /// These are displayed in a single line at the bottom of the screen.
  List<KeyBinding> shortHelp;

  /// Bindings for the full help view, grouped by columns.
  ///
  /// Each inner list represents a column of help items.
  List<List<KeyBinding>> fullHelp;

  /// Optional multi-key chord bindings.
  ///
  /// Each entry defines a chord: a prefix keybinding followed by a
  /// continuation keybinding. Use [toChordBindings] to convert these
  /// into [KeyChordBinding] objects for [KeyChordInterceptor].
  ///
  /// ```dart
  /// chords = [
  ///   (prefix: ctrlX, key: sBinding, id: 'save'),
  ///   (prefix: ctrlX, key: qBinding, id: 'quit'),
  /// ];
  /// ```
  List<({KeyBinding prefix, KeyBinding key, String id})>? chords;

  /// Returns the first enabled [KeyBinding] that matches [msg], or `null`.
  ///
  /// Useful when you need to dispatch stateful actions in `update()` based
  /// on which binding matched:
  ///
  /// ```dart
  /// final binding = keyMap.firstMatch(msg);
  /// if (binding == keyMap.up) { _cursorUp(); }
  /// else if (binding == keyMap.down) { _cursorDown(); }
  /// ```
  KeyBinding? firstMatch(KeyMsg msg) {
    for (final binding in shortHelp) {
      if (binding.matches(msg)) return binding;
    }
    return null;
  }

  /// Returns `true` if a matching binding's [KeyBinding.action] was called.
  ///
  /// Iterates [shortHelp], invokes [KeyBinding.action] on the first enabled
  /// binding that matches [msg]. Returns `true` if consumed. Designed for
  /// use in widget `handleIntercept`:
  ///
  /// ```dart
  /// @override
  /// bool handleIntercept(Msg msg) {
  ///   if (msg is KeyMsg && keyMap.intercept(msg)) return true;
  ///   return super.handleIntercept(msg);
  /// }
  /// ```
  bool intercept(KeyMsg msg) {
    for (final binding in shortHelp) {
      if (!binding.matches(msg)) continue;
      if (binding.action != null) {
        binding.action!();
        return true;
      }
    }
    return false;
  }

  /// Returns the command from the first matching handler, or `null`.
  ///
  /// Iterates [shortHelp] calling [KeyBinding.activate] on each. Returns
  /// the first non-null result. If no binding matches, or none have a
  /// handler registered, returns `null`.
  ///
  /// This is the primary entry point for dispatch:
  ///
  /// ```dart
  /// final cmd = keyMap.handle(msg);
  /// if (cmd != null) return (this, cmd);
  /// ```
  Cmd? handle(KeyMsg msg) {
    for (final binding in shortHelp) {
      final cmd = binding.activate(msg);
      if (cmd != null) return cmd;
    }
    return null;
  }
}

/// Commonly used key bindings for navigation.
class CommonKeyBindings {
  CommonKeyBindings._();

  /// Up navigation (↑ or k).
  static final up = KeyBinding.withHelp(['up', 'k'], '${Arrows.up}/k', 'up');

  /// Down navigation (↓ or j).
  static final down = KeyBinding.withHelp(
    ['down', 'j'],
    '${Arrows.down}/j',
    'down',
  );

  /// Left navigation (← or h).
  static final left = KeyBinding.withHelp(
    ['left', 'h'],
    '${Arrows.left}/h',
    'left',
  );

  /// Right navigation (→ or l).
  static final right = KeyBinding.withHelp(
    ['right', 'l'],
    '${Arrows.right}/l',
    'right',
  );

  /// Enter/confirm.
  static final enter = KeyBinding.withHelp(
    ['enter'],
    KeyboardChars.enter,
    'confirm',
  );

  /// Escape/cancel.
  static final escape = KeyBinding.withHelp(['esc'], 'esc', 'cancel');

  /// Quit (q or Ctrl+C).
  static final quit = KeyBinding.withHelp(['q', 'ctrl+c'], 'q', 'quit');

  /// Page up.
  static final pageUp = KeyBinding.withHelp(['pgup', 'b'], 'pgup', 'page up');

  /// Page down.
  static final pageDown = KeyBinding.withHelp(
    ['pgdown', 'f', ' '],
    'pgdn',
    'page down',
  );

  /// Go to top (home or g).
  static final gotoTop = KeyBinding.withHelp(['home', 'g'], 'g', 'go to top');

  /// Go to bottom (end or G).
  static final gotoBottom = KeyBinding.withHelp(
    ['end', 'G'],
    'G',
    'go to bottom',
  );

  /// Tab to next.
  static final tab = KeyBinding.withHelp(['tab'], 'tab', 'next');

  /// Shift+Tab to previous.
  static final shiftTab = KeyBinding.withHelp(
    ['shift+tab'],
    'shift+tab',
    'previous',
  );

  /// Help toggle (?).
  static final help = KeyBinding.withHelp(['?'], '?', 'help');

  /// Filter (/).
  static final filter = KeyBinding.withHelp(['/'], '/', 'filter');
}
