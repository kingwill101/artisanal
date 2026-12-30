// Pure browser keyboard/paste encoder for the web host.
//
// Kept free of `package:web` / `dart:js_interop` so the encoding rules can be
// unit-tested on the Dart VM. `run_program_web.dart` adapts DOM KeyboardEvent
// fields into [BrowserKeyInput] and feeds the resulting bytes to the runtime.
//
// Encoding targets the Ultraviolet event decoder (`UvTuiInputParser`), which
// is the default `ProgramOptions.useUltravioletInputDecoder: true` path.
//
// Remaining gaps (intentional for phase 1; see browser_demos_spike.md):
// - Key-up/release events are not listened to; only keydown (including
//   repeats) produces input, so Kitty release/repeat flags are not emitted.
// - IME composition is skipped while `isComposing` is true; composition
//   commit text is not reconstructed and dead-key composition is left to the
//   browser (which usually only commits into editable elements, not a canvas).
// - Touch, pointer, and screen-reader interaction are not encoded here.
// - Shift is represented by the character itself for unmodified printable
//   keys (matching terminals); for modified printable keys the TUI key adapter
//   collapses shift into the printable rune, so Shift+Ctrl+letter cannot carry
//   a distinct shift flag.
// - Clipboard paste relies on DOM `paste` events. Ctrl/Cmd+V therefore
//   pass through unencoded (null) so the browser fires `paste`; the async
//   Clipboard API is not read directly.
// - Browser-reserved shortcuts (e.g. Cmd+Q/W on macOS) may be handled by the
//   browser before reaching keydown.
library;

import 'dart:convert' show utf8;

import 'package:characters/characters.dart';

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

  final mods = _Modifiers.of(event);
  final special = _encodeSpecialKey(key, mods);
  if (special != null) return special;

  // DOM printable keys are a single grapheme cluster. Anything else is a
  // named key we do not map (e.g. "BrowserBack", "MediaPlayPause").
  if (key.characters.length != 1) return null;

  // Shift-only and unmodified printable keys travel as UTF-8 text, which
  // preserves case, symbols, and astral-plane characters / grapheme clusters.
  if (!mods.ctrl && !mods.alt && !mods.meta) {
    return utf8.encode(key);
  }

  // Modified printable keys use CSI u (Kitty keyboard protocol), which the
  // UV decoder understands for arbitrary Unicode code points and modifiers.
  final codepoint = _baseCodepoint(event, key);
  return _ascii('\x1b[$codepoint;${1 + mods.kittyBits}u');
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

final class _Modifiers {
  const _Modifiers({
    required this.shift,
    required this.alt,
    required this.ctrl,
    required this.meta,
  });

  factory _Modifiers.of(BrowserKeyInput event) => _Modifiers(
    shift: event.shift,
    alt: event.alt,
    ctrl: event.ctrl,
    meta: event.meta,
  );

  final bool shift;
  final bool alt;
  final bool ctrl;
  final bool meta;

  bool get any => shift || alt || ctrl || meta;

  /// XTerm modifier parameter bits: 1=shift, 2=alt, 4=ctrl, 8=meta.
  int get xtermBits =>
      (shift ? 1 : 0) | (alt ? 2 : 0) | (ctrl ? 4 : 0) | (meta ? 8 : 0);

  /// Kitty modifier bits: 1=shift, 2=alt, 4=ctrl, 8=super, 32=meta.
  int get kittyBits =>
      (shift ? 1 : 0) | (alt ? 2 : 0) | (ctrl ? 4 : 0) | (meta ? 32 : 0);
}

List<int>? _encodeSpecialKey(String key, _Modifiers mods) {
  switch (key) {
    case 'Enter':
      return mods.any ? _csiU(13, mods) : const [0x0d];
    case 'Backspace':
      return mods.any ? _csiU(127, mods) : const [0x7f];
    case 'Escape':
      return mods.any ? _csiU(27, mods) : const [0x1b];
    case 'Tab':
      if (!mods.any) return const [0x09];
      // Shift+Tab is the conventional reverse-tab sequence. Other modifier
      // combinations use CSI u so Tab stays distinguishable from Ctrl+I.
      if (mods.shift && !mods.alt && !mods.ctrl && !mods.meta) {
        return _ascii('\x1b[Z');
      }
      return _csiU(9, mods);
  }

  const csiFinalKeys = <String, String>{
    'ArrowUp': 'A',
    'ArrowDown': 'B',
    'ArrowRight': 'C',
    'ArrowLeft': 'D',
    'Home': 'H',
    'End': 'F',
  };
  if (csiFinalKeys[key] case final finalByte?) {
    if (!mods.any) return _ascii('\x1b[$finalByte');
    return _ascii('\x1b[1;${1 + mods.xtermBits}$finalByte');
  }

  const tildeKeys = <String, int>{
    'Insert': 2,
    'Delete': 3,
    'PageUp': 5,
    'PageDown': 6,
    'F5': 15,
    'F6': 17,
    'F7': 18,
    'F8': 19,
    'F9': 20,
    'F10': 21,
    'F11': 23,
    'F12': 24,
    'F13': 25,
    'F14': 26,
    'F15': 28,
    'F16': 29,
    'F17': 31,
    'F18': 32,
    'F19': 33,
    'F20': 34,
  };
  if (tildeKeys[key] case final code?) {
    if (!mods.any) return _ascii('\x1b[$code~');
    return _ascii('\x1b[$code;${1 + mods.xtermBits}~');
  }

  const ss3Keys = <String, String>{'F1': 'P', 'F2': 'Q', 'F3': 'R', 'F4': 'S'};
  if (ss3Keys[key] case final finalByte?) {
    if (!mods.any) return _ascii('\x1bO$finalByte');
    return _ascii('\x1b[1;${1 + mods.xtermBits}$finalByte');
  }

  return null;
}

List<int> _csiU(int codepoint, _Modifiers mods) =>
    _ascii('\x1b[$codepoint;${1 + mods.kittyBits}u');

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

List<int> _ascii(String value) => value.codeUnits;
