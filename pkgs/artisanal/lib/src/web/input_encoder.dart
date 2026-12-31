// Pure browser keyboard/paste translation for the web host.
//
// Kept free of `package:web` / `dart:js_interop` so the translation rules can
// be unit-tested on the Dart VM. `run_program_web.dart` adapts DOM
// KeyboardEvent fields into [BrowserKeyInput] and feeds the resulting bytes to
// the runtime.
//
// DOM key events are translated into ultraviolet [Key] values and byte
// production is delegated to [EventEncoder], so browser input shares the same
// canonical xterm/SS3/tilde/CSI-u encoding as the decoder's inverse. Paste
// framing stays local because ultraviolet does not encode pastes.
//
// Remaining gaps (intentional for phase 1; see browser_demos_spike.md):
// - Key-up/release events are not listened to; only keydown (including
//   repeats) produces input, so Kitty release/repeat flags are not emitted.
// - IME composition is skipped while `isComposing` is true; composition
//   commit text is not reconstructed and dead-key composition is left to the
//   browser (which usually only commits into editable elements, not a canvas).
// - Touch, pointer, and screen-reader interaction are not encoded here.
// - Shift is represented by the character itself for unmodified printable
//   keys (matching terminals); modified printable keys follow EventEncoder's
//   canonical encodings (base key plus modifier bits, or an ESC-prefixed
//   uppercase character where xterm defines it).
// - Clipboard paste relies on DOM `paste` events. Ctrl/Cmd+V therefore
//   pass through unencoded (null) so the browser fires `paste`; the async
//   Clipboard API is not read directly.
// - Browser-reserved shortcuts (e.g. Cmd+Q/W on macOS) may be handled by the
//   browser before reaching keydown.
library;

import 'dart:convert' show utf8;

import 'package:characters/characters.dart';
import 'package:ultraviolet/input.dart'
    show EventEncoder, Key, KeyMod, keyExtended, tryParseKey;

const EventEncoder _encoder = EventEncoder();

/// A platform-independent snapshot of a browser `keydown` event.
final class BrowserKeyInput {
  const BrowserKeyInput({
    required this.key,
    this.code = '',
    this.ctrl = false,
    this.alt = false,
    this.shift = false,
    this.meta = false,
    this.isComposing = false,
  });

  /// The DOM `KeyboardEvent.key` value (e.g. `'a'`, `'ArrowUp'`, `'😀'`).
  final String key;

  /// The DOM `KeyboardEvent.code` value (physical key, e.g. `'KeyA'`).
  final String code;

  final bool ctrl;
  final bool alt;
  final bool shift;

  /// Whether the browser Meta/Command/Windows key is held.
  ///
  /// Encoded as the TUI `Key.meta` modifier (Kitty modifier bit 32 / xterm
  /// modifier bit 8), not `superKey`.
  final bool meta;

  /// Whether an IME composition is in progress.
  final bool isComposing;
}

/// Encodes [event] as terminal input bytes, or returns null when the event is
/// not delivered to the terminal (modifier-only, composing, or unknown keys).
List<int>? encodeBrowserKey(BrowserKeyInput event) {
  if (event.isComposing) return null;
  final key = event.key;
  if (key.isEmpty) return null;
  if (_ignoredKeys.contains(key) || _modifierKeys.contains(key)) return null;

  // Ctrl/Cmd+V passes through to the browser so the DOM `paste` event fires
  // (the host's paste listener encodes it); encoding it as a key would
  // preventDefault the keydown and block real keyboard paste on a canvas.
  if ((event.ctrl || event.meta) && key.toLowerCase() == 'v') return null;

  final mod = _keyMod(event);
  if (key.characters.length == 1) {
    // Shift-only and unmodified printable keys travel as UTF-8 text, which
    // preserves case, symbols, and astral-plane characters / grapheme clusters.
    if ((mod & (KeyMod.ctrl | KeyMod.alt | KeyMod.meta)) == 0) {
      return _encodeKey(_printableKey(key));
    }
    // Modified printable keys use the physical base code point so layouts that
    // rewrite `event.key` (e.g. macOS Option+a -> "å") still send the
    // underlying key.
    return _encodeKey(Key(code: _baseCodepoint(event, key), mod: mod));
  }

  // Named DOM keys map through the shared keystroke token table; anything
  // outside the supported terminal key set is ignored.
  final token = _domKeyTokens[key];
  if (token == null) return null;
  final parsed = tryParseKey(token);
  if (parsed == null) return null;
  return _encodeKey(Key(code: parsed.code, mod: mod));
}

/// Encodes a UV [Key], treating unsupported shapes like any unmapped DOM key.
List<int>? _encodeKey(Key key) {
  try {
    return _encoder.encodeKey(key);
  } on ArgumentError {
    return null;
  }
}

/// DOM modifier booleans as an ultraviolet [KeyMod] bitmask.
int _keyMod(BrowserKeyInput event) =>
    (event.shift ? KeyMod.shift : 0) |
    (event.alt ? KeyMod.alt : 0) |
    (event.ctrl ? KeyMod.ctrl : 0) |
    (event.meta ? KeyMod.meta : 0);

/// Supported DOM `KeyboardEvent.key` names as ultraviolet key tokens.
const Map<String, String> _domKeyTokens = <String, String>{
  'Enter': 'enter',
  'Tab': 'tab',
  'Backspace': 'backspace',
  'Escape': 'escape',
  'ArrowUp': 'up',
  'ArrowDown': 'down',
  'ArrowLeft': 'left',
  'ArrowRight': 'right',
  'Home': 'home',
  'End': 'end',
  'Insert': 'insert',
  'Delete': 'delete',
  'PageUp': 'pgup',
  'PageDown': 'pgdown',
  'F1': 'f1',
  'F2': 'f2',
  'F3': 'f3',
  'F4': 'f4',
  'F5': 'f5',
  'F6': 'f6',
  'F7': 'f7',
  'F8': 'f8',
  'F9': 'f9',
  'F10': 'f10',
  'F11': 'f11',
  'F12': 'f12',
  'F13': 'f13',
  'F14': 'f14',
  'F15': 'f15',
  'F16': 'f16',
  'F17': 'f17',
  'F18': 'f18',
  'F19': 'f19',
  'F20': 'f20',
};

/// Builds the UV key for an unmodified or shift-only printable DOM key.
Key _printableKey(String key) {
  final runes = key.runes;
  if (runes.length != 1) return Key(code: keyExtended, text: key);
  final cp = runes.single;
  if (cp >= 0x41 && cp <= 0x5a) {
    // ASCII uppercase decodes as lowercase + Shift; keep the same canonical
    // lowercase code so EventEncoder emits UTF-8 instead of CSI-u.
    return Key(code: cp + 0x20, mod: KeyMod.shift, shiftedCode: cp, text: key);
  }
  return Key(code: cp, text: key);
}

/// Encodes pasted text for the terminal input stream.
///
/// When [bracketedPaste] is true the payload is wrapped in bracketed-paste
/// markers (`ESC[200~` ... `ESC[201~`), which the runtime turns into a single
/// `PasteMsg`. Otherwise the raw UTF-8 text is emitted as ordinary key input.
List<int> encodeBrowserPaste(String text, {bool bracketedPaste = true}) {
  final payload = utf8.encode(text);
  if (!bracketedPaste) return payload;
  return <int>[
    0x1b, 0x5b, 0x32, 0x30, 0x30, 0x7e, // ESC [ 2 0 0 ~
    ...payload,
    0x1b, 0x5b, 0x32, 0x30, 0x31, 0x7e, // ESC [ 2 0 1 ~
  ];
}

const Set<String> _modifierKeys = {
  'Shift',
  'Control',
  'Alt',
  'AltGraph',
  'Meta',
  'Super',
  'Hyper',
  'OS',
  'Fn',
  'FnLock',
  'CapsLock',
  'NumLock',
  'ScrollLock',
  'Symbol',
  'SymbolLock',
};

const Set<String> _ignoredKeys = {'Dead', 'Unidentified', 'Process', 'Compose'};

/// Resolves the base code point for a modified printable key.
///
/// Physical key codes are preferred for ASCII letters/digits/punctuation so
/// layouts like macOS Option (which rewrites `event.key`) still send the
/// underlying key (Option+a -> Alt+a, not Alt+å).
int _baseCodepoint(BrowserKeyInput event, String key) {
  final code = event.code;
  if (code.length == 4 && code.startsWith('Key')) {
    final upper = code.codeUnitAt(3);
    if (upper >= 0x41 && upper <= 0x5a) return upper | 0x20;
  }
  if (code.length == 6 && code.startsWith('Digit')) {
    final digit = code.codeUnitAt(5);
    if (digit >= 0x30 && digit <= 0x39) return digit;
  }
  const codePoints = <String, int>{
    'Space': 0x20,
    'Minus': 0x2d,
    'Equal': 0x3d,
    'BracketLeft': 0x5b,
    'BracketRight': 0x5d,
    'Backslash': 0x5c,
    'IntlBackslash': 0x5c,
    'Semicolon': 0x3b,
    'Quote': 0x27,
    'Backquote': 0x60,
    'Comma': 0x2c,
    'Period': 0x2e,
    'Slash': 0x2f,
  };
  if (codePoints[code] case final cp?) return cp;

  final first = key.runes.first;
  if (first >= 0x41 && first <= 0x5a) return first + 0x20;
  return first;
}
