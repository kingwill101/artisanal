import 'dart:convert';

import '../ansi.dart' show Ansi;
import '../unicode/grapheme.dart' as uni;
import 'ansi.dart' show UvAnsi;
import 'event.dart';
import 'key.dart';
import 'mouse.dart';

/// Encodes [Key], [KeyEvent], and [MouseEvent] values into terminal input
/// bytes, the inverse direction of [EventDecoder].
///
/// The encoder chooses canonical xterm sequences whenever those decode back to
/// the requested key or mouse event under [EventDecoder]:
///
/// - printable characters -> UTF-8; ASCII lowercase letters with Shift ->
///   uppercase UTF-8;
/// - Ctrl on ASCII `a-z`, space, and `\ ] ^ _` -> the corresponding C0 byte
///   (for example `ctrl+c` -> `0x03`), optionally `ESC`-prefixed for Alt;
/// - Alt on printable characters -> `ESC` prefix;
/// - Enter, Tab, Backspace, Escape -> `0x0d`, `0x09`, `0x7f`, `0x1b`;
///   Shift+Tab -> `CSI Z`;
/// - arrows, Home/End, Begin -> `CSI A/B/C/D/H/F/E` with `CSI 1;<mod>` forms;
/// - Insert/Delete/PgUp/PgDown -> `CSI 2/3/5/6 [;<mod>] ~`;
/// - F1-F4 unmodified -> SS3 `ESC O P/Q/R/S`; F1-F20 with modifiers -> tilde
///   form (modified F3 avoids xterm's `CSI R` cursor-report ambiguity);
///   F5-F20 -> tilde `15,17..21,23..26,28,29,31..34`.
///
/// Kitty CSI-u (`CSI code[:shifted[:base]];mod[:type][;text]u`) is used only
/// when the requested [Key] shape cannot be preserved by the legacy bytes:
/// Shift on non-letter printable keys, shifted/base code fields, Meta/Super/
/// Hyper on character keys, Ctrl combinations whose control byte is ambiguous
/// under the default [LegacyKeyEncoding] (`ctrl+i`, `ctrl+j`, `ctrl+m`, and
/// non-letter Ctrl symbols), key repeat/release, and F21-F35 (which have no
/// xterm sequence accepted by [EventDecoder]).
///
/// The encoder never negotiates terminal modes; it only produces bytes. A live
/// terminal emits Kitty CSI-u only after the application enables keyboard
/// enhancements, and SGR mouse reports only after the application enables
/// mouse reporting, so tests sending these bytes directly do not need a mode
/// handshake, while a real application must request the corresponding mode.
///
/// Unsupported shapes throw [ArgumentError] instead of being silently
/// mangled: lock modifiers (`capsLock`, `numLock`, `scrollLock`), keypad or
/// media keys, modifier-only keys, `keyFind`/`keySelect`, F36-F63,
/// multi-grapheme `keyExtended` text, non-printable `shiftedCode`/`baseCode`,
/// and mouse buttons/modifiers that SGR cannot round-trip.
final class EventEncoder {
  /// Creates a stateless encoder.
  const EventEncoder();

  /// Encodes [key] as a key press, or a key repeat when [Key.isRepeat] is set.
  List<int> encodeKey(Key key) =>
      _encodeKey(key, eventType: key.isRepeat ? 2 : null);

  /// Encodes a [KeyEvent], emitting a Kitty CSI-u release for
  /// [KeyReleaseEvent] and a press/repeat for [KeyPressEvent].
  List<int> encodeKeyEvent(KeyEvent event) {
    final key = event.key();
    if (event is KeyReleaseEvent) return _encodeKey(key, eventType: 3);
    return _encodeKey(key, eventType: key.isRepeat ? 2 : null);
  }

  /// Encodes [event] as an SGR (1006) mouse report.
  ///
  /// [Mouse.x] and [Mouse.y] are zero-based and encoded with `+1` on the wire,
  /// matching [EventDecoder]'s SGR parsing. Presses/motion/wheel use final byte
  /// `M`; [MouseReleaseEvent] uses `m`. Modifier bits follow the decoder's SGR
  /// layout (shift `4`, alt `8`, ctrl `16`). Mouse buttons that SGR cannot
  /// round-trip for the given event type, negative coordinates, and modifiers
  /// other than shift/alt/ctrl throw [ArgumentError] (or [RangeError]).
  List<int> encodeMouse(MouseEvent event) {
    final mouse = event.mouse();
    if (mouse.x < 0) {
      throw RangeError.range(mouse.x, 0, null, 'mouse.x');
    }
    if (mouse.y < 0) {
      throw RangeError.range(mouse.y, 0, null, 'mouse.y');
    }
    const allowedModifiers = KeyMod.shift | KeyMod.alt | KeyMod.ctrl;
    final unsupportedModifiers = mouse.mod & ~allowedModifiers;
    if (unsupportedModifiers != 0) {
      throw ArgumentError.value(
        mouse.mod,
        'mouse.mod',
        'SGR mouse reports only support shift, alt, and ctrl modifiers '
            '(unsupported bits 0x${unsupportedModifiers.toRadixString(16)}).',
      );
    }

    var cb = 0;
    var finalByte = 'M';
    switch (event) {
      case MouseWheelEvent():
        cb = _wheelButtonBits(mouse.button);
      case MouseMotionEvent():
        cb = _mouseButtonBits(mouse.button, allowNone: true) + 32;
      case MouseClickEvent():
        cb = _mouseButtonBits(mouse.button, allowNone: false);
      case MouseReleaseEvent():
        cb = _mouseButtonBits(mouse.button, allowNone: true);
        finalByte = 'm';
    }
    if ((mouse.mod & KeyMod.shift) != 0) cb += 4;
    if ((mouse.mod & KeyMod.alt) != 0) cb += 8;
    if ((mouse.mod & KeyMod.ctrl) != 0) cb += 16;
    return _ascii(
      Ansi.mouseSgr(cb, mouse.x + 1, mouse.y + 1, release: finalByte == 'm'),
    );
  }
}

const int _supportedKeyModifiers =
    KeyMod.shift |
    KeyMod.alt |
    KeyMod.ctrl |
    KeyMod.meta |
    KeyMod.hyper |
    KeyMod.superKey;

const List<int> _legacyFunctionKeyCodes = <int>[
  11,
  12,
  13,
  14,
  15,
  17,
  18,
  19,
  20,
  21,
  23,
  24,
  25,
  26,
  28,
  29,
  31,
  32,
  33,
  34,
];

List<int> _encodeKey(Key key, {int? eventType}) {
  final unsupportedModifiers = key.mod & ~_supportedKeyModifiers;
  if (unsupportedModifiers != 0) {
    throw ArgumentError.value(
      key.mod,
      'key.mod',
      'Unsupported modifier bits 0x${unsupportedModifiers.toRadixString(16)}; '
          'lock modifiers cannot be encoded.',
    );
  }
  if (eventType != null) return _encodeKittyKey(key, eventType: eventType);
  if (key.code == keyExtended) return _encodeExtendedTextKey(key);
  if (_isNamedSpecialCode(key.code)) return _encodeNamedSpecialKey(key);
  if (!_isPrintableCode(key.code)) {
    throw ArgumentError.value(
      key.code,
      'key.code',
      'Unsupported key code ${_describeCode(key)}.',
    );
  }
  return _encodeCharacterKey(key);
}

bool _isNamedSpecialCode(int code) =>
    code == keyEnter ||
    code == keyTab ||
    code == keyBackspace ||
    code == keyEscape ||
    code > keyExtended;

bool _isPrintableCode(int code) =>
    code >= 0x20 &&
    code <= 0x10ffff &&
    code != 0x7f &&
    !(code >= 0xd800 && code <= 0xdfff);

void _validatePrintableScalar(int code, String name) {
  if (!_isPrintableCode(code)) {
    throw ArgumentError.value(
      code,
      name,
      'Must be a printable Unicode scalar value.',
    );
  }
}

List<int> _encodeExtendedTextKey(Key key) {
  final text = key.text;
  final codePoints = uni.codePoints(text);
  if (codePoints.length < 2 || uni.graphemes(text).take(2).length != 1) {
    throw ArgumentError.value(
      text,
      'key.text',
      'keyExtended requires one grapheme cluster with at least two code '
          'points.',
    );
  }
  if (key.shiftedCode != 0 || key.baseCode != 0) {
    throw ArgumentError(
      'shiftedCode/baseCode are only supported on single-code-point keys.',
    );
  }
  if (key.mod == 0) return utf8.encode(text);
  if (key.mod == KeyMod.alt) return <int>[0x1b, ...utf8.encode(text)];
  throw ArgumentError.value(
    key.mod,
    'key.mod',
    'Unsupported modifiers for a keyExtended grapheme cluster.',
  );
}

List<int> _encodeCharacterKey(Key key) {
  final code = key.code;
  final char = String.fromCharCode(code);
  final mods = key.mod;
  final text = key.text;
  if (text.isNotEmpty && uni.codePoints(text).length != 1) {
    throw ArgumentError.value(
      text,
      'key.text',
      'Printable key text must be a single code point; use keyExtended for '
          'grapheme clusters.',
    );
  }

  if (key.baseCode != 0) return _encodeKittyKey(key);

  if (mods == 0) {
    if (key.shiftedCode != 0) return _encodeKittyKey(key);
    if (code >= 0x41 && code <= 0x5a) {
      // ASCII uppercase decodes as lowercase code + Shift; CSI-u keeps code.
      return _encodeKittyKey(key);
    }
    if (text.isNotEmpty && text != char) return _encodeKittyKey(key);
    return utf8.encode(char);
  }

  if (mods == KeyMod.shift) {
    if (code >= 0x61 && code <= 0x7a) {
      final upperCode = code - 0x20;
      final upper = String.fromCharCode(upperCode);
      if ((key.shiftedCode == 0 || key.shiftedCode == upperCode) &&
          (text.isEmpty || text == upper)) {
        return utf8.encode(upper);
      }
    }
    return _encodeKittyKey(key);
  }

  if (mods == KeyMod.alt) {
    if (key.shiftedCode != 0) return _encodeKittyKey(key);
    if (code >= 0x41 && code <= 0x5a) return _encodeKittyKey(key);
    if (text.isNotEmpty && text != char) return _encodeKittyKey(key);
    return <int>[0x1b, ...utf8.encode(char)];
  }

  if (mods == (KeyMod.alt | KeyMod.shift)) {
    if (code >= 0x61 && code <= 0x7a) {
      final upperCode = code - 0x20;
      final upper = String.fromCharCode(upperCode);
      if ((key.shiftedCode == 0 || key.shiftedCode == upperCode) &&
          (text.isEmpty || text == upper)) {
        return <int>[0x1b, ...utf8.encode(upper)];
      }
    }
    return _encodeKittyKey(key);
  }

  if (mods == KeyMod.ctrl || mods == (KeyMod.ctrl | KeyMod.alt)) {
    if (key.shiftedCode == 0 && text.isEmpty) {
      final byte = _legacyControlByte(code);
      if (byte != null) {
        if (mods == (KeyMod.ctrl | KeyMod.alt)) {
          return <int>[0x1b, byte];
        }
        return <int>[byte];
      }
    }
    return _encodeKittyKey(key);
  }

  return _encodeKittyKey(key);
}

int? _legacyControlByte(int code) {
  if (code >= 0x61 && code <= 0x7a) {
    // The default LegacyKeyEncoding decodes 0x09/0x0a/0x0d as Tab/Enter, so
    // ctrl+i, ctrl+j, and ctrl+m need CSI-u to round-trip.
    if (code == 0x69 || code == 0x6a || code == 0x6d) return null;
    return code & 0x1f;
  }
  if (code == keySpace) return 0x00;
  switch (code) {
    case 0x5c: // backslash
      return 0x1c;
    case 0x5d: // ]
      return 0x1d;
    case 0x5e: // ^
      return 0x1e;
    case 0x5f: // _
      return 0x1f;
  }
  return null;
}

List<int> _encodeNamedSpecialKey(Key key) {
  if (key.text.isNotEmpty) {
    throw ArgumentError.value(
      key.text,
      'key.text',
      'Named key ${_describeCode(key)} must have empty text.',
    );
  }
  if (key.shiftedCode != 0 || key.baseCode != 0) {
    throw ArgumentError(
      'shiftedCode/baseCode are only supported on printable key codes.',
    );
  }
  final mods = key.mod;
  switch (key.code) {
    case keyEnter:
      if (mods == 0) return const <int>[0x0d];
      if (mods == KeyMod.alt) return const <int>[0x1b, 0x0d];
      return _encodeKittyKey(key);
    case keyTab:
      if (mods == 0) return const <int>[0x09];
      if (mods == KeyMod.shift) return _ascii(UvAnsi.cursorBackwardTab(1));
      if (mods == KeyMod.alt) return const <int>[0x1b, 0x09];
      return _encodeKittyKey(key);
    case keyBackspace:
      if (mods == 0) return const <int>[0x7f];
      if (mods == KeyMod.alt) return const <int>[0x1b, 0x7f];
      return _encodeKittyKey(key);
    case keyEscape:
      if (mods == 0) return const <int>[0x1b];
      return _encodeKittyKey(key);
    case keyUp:
      return _cursorKeySequence('A', mods);
    case keyDown:
      return _cursorKeySequence('B', mods);
    case keyRight:
      return _cursorKeySequence('C', mods);
    case keyLeft:
      return _cursorKeySequence('D', mods);
    case keyHome:
      return _cursorKeySequence('H', mods);
    case keyEnd:
      return _cursorKeySequence('F', mods);
    case keyBegin:
      return _cursorKeySequence('E', mods);
    case keyInsert:
      return _tildeKeySequence(2, mods);
    case keyDelete:
      return _tildeKeySequence(3, mods);
    case keyPgUp:
      return _tildeKeySequence(5, mods);
    case keyPgDown:
      return _tildeKeySequence(6, mods);
  }

  final functionOffset = key.code - keyF1;
  if (functionOffset >= 0 && functionOffset < 4) {
    if (mods == 0) {
      return _ascii(
        Ansi.ss3Sequence(String.fromCharCode(0x50 + functionOffset)),
      );
    }
    return _tildeKeySequence(_legacyFunctionKeyCodes[functionOffset], mods);
  }
  if (functionOffset >= 4 && functionOffset < 20) {
    return _tildeKeySequence(_legacyFunctionKeyCodes[functionOffset], mods);
  }
  if (functionOffset >= 20 && functionOffset < 35) {
    return _encodeKittyKey(key);
  }
  throw ArgumentError.value(
    key.code,
    'key.code',
    'Key ${_describeCode(key)} has no supported terminal encoding.',
  );
}

List<int> _encodeKittyKey(Key key, {int? eventType}) {
  final code = key.code;
  final isPrintable = _isPrintableCode(code);
  final int kittyCode;
  if (isPrintable) {
    kittyCode = code;
  } else {
    final special = _kittySpecialCodepoint(code);
    if (special == null) {
      throw ArgumentError.value(
        code,
        'key.code',
        'Key ${_describeCode(key)} has no supported CSI-u encoding.',
      );
    }
    if (key.text.isNotEmpty) {
      throw ArgumentError.value(
        key.text,
        'key.text',
        'Named key ${_describeCode(key)} must have empty text.',
      );
    }
    if (key.shiftedCode != 0 || key.baseCode != 0) {
      throw ArgumentError(
        'shiftedCode/baseCode are only supported on printable key codes.',
      );
    }
    kittyCode = special;
  }

  var param0 = '$kittyCode';
  if (key.shiftedCode != 0 || key.baseCode != 0) {
    if (key.shiftedCode != 0) {
      _validatePrintableScalar(key.shiftedCode, 'key.shiftedCode');
    }
    if (key.baseCode != 0) {
      _validatePrintableScalar(key.baseCode, 'key.baseCode');
    }
    if (key.baseCode != 0) {
      param0 = '$kittyCode:${key.shiftedCode}:${key.baseCode}';
    } else {
      param0 = '$kittyCode:${key.shiftedCode}';
    }
  }

  var modField = '${_kittyModifierBits(key.mod) + 1}';
  if (eventType != null) modField = '$modField:$eventType';
  var textField = '';
  if (key.text.isNotEmpty) {
    final codePoints = uni.codePoints(key.text);
    if (codePoints.length != 1) {
      throw ArgumentError.value(
        key.text,
        'key.text',
        'CSI-u text must be a single code point.',
      );
    }
    textField = ';${codePoints.single}';
  }
  return _ascii(Ansi.csiSequence('$param0;$modField$textField', 'u'));
}

int? _kittySpecialCodepoint(int code) {
  switch (code) {
    case keyEnter:
      return 13;
    case keyTab:
      return 9;
    case keyBackspace:
      return 127;
    case keyEscape:
      return 27;
    case keyInsert:
      return 57348;
    case keyDelete:
      return 57349;
    case keyLeft:
      return 57350;
    case keyRight:
      return 57351;
    case keyUp:
      return 57352;
    case keyDown:
      return 57353;
    case keyPgUp:
      return 57354;
    case keyPgDown:
      return 57355;
    case keyHome:
      return 57356;
    case keyEnd:
      return 57357;
  }
  if (code >= keyF1 && code <= keyF35) {
    return 57364 + (code - keyF1);
  }
  return null;
}

List<int> _cursorKeySequence(String finalByte, int mods) {
  if (mods == 0) return _ascii(Ansi.csiSequence('', finalByte));
  return _ascii(
    Ansi.csiSequence('1;${_xtermModifierBits(mods) + 1}', finalByte),
  );
}

List<int> _tildeKeySequence(int code, int mods) {
  if (mods == 0) return _ascii(Ansi.csiSequence('$code', '~'));
  return _ascii(Ansi.csiSequence('$code;${_xtermModifierBits(mods) + 1}', '~'));
}

int _xtermModifierBits(int mod) {
  var bits = 0;
  if ((mod & KeyMod.shift) != 0) bits |= 1;
  if ((mod & KeyMod.alt) != 0) bits |= 2;
  if ((mod & KeyMod.ctrl) != 0) bits |= 4;
  if ((mod & KeyMod.meta) != 0) bits |= 8;
  if ((mod & KeyMod.superKey) != 0) bits |= 16;
  if ((mod & KeyMod.hyper) != 0) bits |= 32;
  return bits;
}

int _kittyModifierBits(int mod) {
  var bits = 0;
  if ((mod & KeyMod.shift) != 0) bits |= 1;
  if ((mod & KeyMod.alt) != 0) bits |= 2;
  if ((mod & KeyMod.ctrl) != 0) bits |= 4;
  if ((mod & KeyMod.superKey) != 0) bits |= 8;
  if ((mod & KeyMod.hyper) != 0) bits |= 16;
  if ((mod & KeyMod.meta) != 0) bits |= 32;
  return bits;
}

int _mouseButtonBits(int button, {required bool allowNone}) {
  switch (button) {
    case MouseButton.left:
      return 0;
    case MouseButton.middle:
      return 1;
    case MouseButton.right:
      return 2;
    case MouseButton.none:
      if (!allowNone) {
        throw ArgumentError.value(
          button,
          'mouse.button',
          'Button none encodes as a release in SGR; use a MouseReleaseEvent.',
        );
      }
      return 3;
    case MouseButton.backward:
      return 128;
    case MouseButton.forward:
      return 129;
    case MouseButton.button10:
      return 130;
    case MouseButton.button11:
      return 131;
    default:
      throw ArgumentError.value(
        button,
        'mouse.button',
        'Unsupported mouse button for SGR encoding.',
      );
  }
}

int _wheelButtonBits(int button) {
  if (button >= MouseButton.wheelUp && button <= MouseButton.wheelRight) {
    return 64 + (button - MouseButton.wheelUp);
  }
  throw ArgumentError.value(
    button,
    'mouse.button',
    'MouseWheelEvent requires wheelUp, wheelDown, wheelLeft, or wheelRight.',
  );
}

String _describeCode(Key key) =>
    '0x${key.code.toRadixString(16)} (${Key(code: key.code).keystroke()})';

List<int> _ascii(String value) => value.codeUnits;
