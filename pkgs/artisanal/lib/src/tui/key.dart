/// TUI keyboard input parsing.
///
/// This module provides keyboard input parsing for the TUI runtime.
/// Key types and constants are imported from the shared terminal module.
///
/// ## Migration
///
/// The `Key`, `KeyType`, and `Keys` types are now defined in the shared
/// terminal module. This file re-exports them for backward compatibility.
///
/// New code should import from the terminal module:
/// ```dart
/// import 'package:artisanal/src/terminal/terminal.dart';
/// ```
library;

import 'dart:convert';

import '../terminal/keys.dart';
import 'msg.dart';

import 'package:ultraviolet/unicode.dart' as uni;

/// Re-export key types from the shared terminal module
export '../terminal/keys.dart' show Key, KeyType, Keys;

/// Result of parsing input bytes.
sealed class ParseResult {}

/// A key was parsed.
class KeyResult extends ParseResult {
  KeyResult(this.key);
  final Key key;
}

/// A message was parsed (e.g., mouse event, focus event).
class MsgResult extends ParseResult {
  MsgResult(this.msg);
  final Msg msg;
}

/// Parses raw terminal input bytes into [Key] objects and [Msg] objects.
///
/// This class handles the complexity of ANSI escape sequences,
/// control characters, multi-byte UTF-8 characters, and mouse events.
///
/// ## Streaming and flush contract
///
/// [parseAll] buffers incomplete escape/UTF-8 prefixes across chunks and
/// returns no result for them. In particular a buffer ending on a lone ESC
/// waits for the next chunk instead of emitting [KeyType.escape], because the
/// next byte may complete an Alt+key or a CSI/SS3 sequence. Call [flush] from
/// the escape-timeout path (or on EOF) to resolve a pending lone ESC into
/// [KeyType.escape]. [clear] discards pending bytes without emitting anything.
///
/// Legacy-vs-UV parity notes are documented on the paste and mouse parsers
/// below: this parser is intentionally a smaller state machine than the UV
/// event decoder and is not unified with it in this slice. It handles only
/// 7-bit ESC-prefixed CSI/SS3/X10/SGR input (no 8-bit C1 introducers,
/// DCS/kitty keyboard protocols, or most terminal report events), which remain
/// UV-decoder-only. OSC strings are skipped without emitting keys, and cursor
/// position reports emit [CursorPositionMsg], mirroring the UV decoder.
class KeyParser {
  /// Buffer for incomplete escape sequences and input bytes.
  final List<int> _buffer = [];

  /// Extra results queued by a parse step that yields more than one result
  /// (the ambiguous modified-F3/cursor-position-report CSI `R` case).
  final List<ParseResult> _pendingResults = [];

  /// Timeout duration for escape sequences.
  ///
  /// Retained for compatibility with hosts that call [flush] from their own
  /// timer; [Program] schedules [flush] using `ProgramConfig.inputTimeout`
  /// for both this parser and the UV decoder path.
  static const escapeTimeout = Duration(milliseconds: 50);

  /// Whether buffered incomplete input (including an open bracketed paste)
  /// awaits more bytes. Hosts schedule [flush] when this is true.
  bool get hasPending => _buffer.isNotEmpty || _inBracketedPaste;

  /// Whether we're currently in a bracketed paste.
  bool _inBracketedPaste = false;

  /// Raw bytes for bracketed paste content, decoded as UTF-8 when the paste
  /// ends (mirrors the UV stream parser; per-byte `writeCharCode` would
  /// mangle multi-byte characters into Latin-1).
  final List<int> _pasteBytes = [];

  /// Parses a list of input bytes into Key objects.
  ///
  /// Returns a list of parsed keys. May return an empty list if
  /// the input is an incomplete escape sequence.
  List<Key> parse(List<int> bytes) {
    final results = parseAll(bytes);
    return results.whereType<KeyResult>().map((r) => r.key).toList();
  }

  /// Parses input bytes and returns all results (keys and messages).
  List<ParseResult> parseAll(List<int> bytes) {
    _buffer.addAll(bytes);
    final results = <ParseResult>[];

    while (_buffer.isNotEmpty) {
      // If we're in a bracketed paste, handle that specially
      if (_inBracketedPaste) {
        final result = _parseBracketedPaste();
        if (result == null) {
          // Need more data for paste
          break;
        }
        results.add(result);
        continue;
      }

      // OSC strings carry no keys for this parser; consume terminated ones
      // silently and wait out unterminated ones (a lone ESC ] flushes to
      // Alt+] like the UV decoder, see flush()).
      final osc = _consumeOscIfPresent();
      if (osc == _OscStatus.consumed) continue;
      if (osc == _OscStatus.incomplete) break;

      final result = _parseNext();
      if (result == null) {
        // Incomplete sequence, wait for more input
        break;
      }
      results.add(result);
      if (_pendingResults.isNotEmpty) {
        results.addAll(_pendingResults);
        _pendingResults.clear();
      }
    }

    return results;
  }

  /// Resolves buffered incomplete input on escape timeout or EOF.
  ///
  /// A pending lone ESC is emitted as [KeyType.escape]. An unterminated
  /// bracketed paste emits a best-effort [PasteMsg] containing the bytes
  /// received so far (matching the UV decoder's expired-paste behavior).
  /// Other incomplete prefixes (partial CSI/SS3, truncated UTF-8) cannot be
  /// decoded and are discarded.
  List<ParseResult> flush() {
    final results = <ParseResult>[];
    if (_inBracketedPaste) {
      _pasteBytes.addAll(_buffer);
      _buffer.clear();
      _inBracketedPaste = false;
      final content = utf8.decode(_pasteBytes, allowMalformed: true);
      _pasteBytes.clear();
      results.add(MsgResult(PasteMsg(content)));
      return results;
    }
    if (_buffer.length == 1 && _buffer[0] == 0x1b) {
      _buffer.clear();
      results.add(KeyResult(const Key(KeyType.escape)));
      return results;
    }
    // A lone ESC ] on timeout is Alt+] (the UV decoder's OSC shortcut says
    // the same); a longer unterminated OSC is dropped silently.
    if (_buffer.length == 2 && _buffer[0] == 0x1b && _buffer[1] == 0x5d) {
      _buffer.clear();
      results.add(
        KeyResult(const Key(KeyType.runes, runes: [0x5d], alt: true)),
      );
      return results;
    }
    _buffer.clear();
    _pendingResults.clear();
    return results;
  }

  /// Clears any buffered input.
  void clear() {
    _buffer.clear();
    _pendingResults.clear();
    _inBracketedPaste = false;
    _pasteBytes.clear();
  }

  /// Consumes a terminated OSC string (`ESC ] ... BEL|ST`) from the buffer
  /// without emitting a result.
  _OscStatus _consumeOscIfPresent() {
    if (_buffer.length < 2 || _buffer[0] != 0x1b || _buffer[1] != 0x5d) {
      return _OscStatus.notOsc;
    }
    for (var i = 2; i < _buffer.length; i++) {
      final b = _buffer[i];
      if (b == 0x07 || b == 0x9c) {
        // BEL or 8-bit ST terminator.
        _buffer.removeRange(0, i + 1);
        return _OscStatus.consumed;
      }
      if (b == 0x1b) {
        if (i + 1 >= _buffer.length) return _OscStatus.incomplete;
        if (_buffer[i + 1] == 0x5c) {
          // ST (ESC \) terminator.
          _buffer.removeRange(0, i + 2);
          return _OscStatus.consumed;
        }
        // A fresh escape ends the unterminated OSC; leave it for parsing.
        _buffer.removeRange(0, i);
        return _OscStatus.consumed;
      }
    }
    return _OscStatus.incomplete;
  }

  /// Parses the next item from the buffer.
  ///
  /// Returns null if the buffer contains an incomplete sequence.
  ParseResult? _parseNext() {
    if (_buffer.isEmpty) return null;

    final firstByte = _buffer[0];

    // Check for escape sequence
    if (firstByte == 0x1b) {
      return _parseEscapeSequence();
    }

    // Control characters (0x00-0x1f, except 0x1b which is escape)
    if (firstByte < 0x20) {
      _buffer.removeAt(0);
      return KeyResult(_parseControlChar(firstByte));
    }

    // DEL character (0x7f) - usually backspace
    if (firstByte == 0x7f) {
      _buffer.removeAt(0);
      return KeyResult(const Key(KeyType.backspace));
    }

    // Regular character or UTF-8 sequence
    final key = _parseUtf8Cluster(0);
    if (key == null) return null;
    return KeyResult(key);
  }

  /// Parses an escape sequence.
  ParseResult? _parseEscapeSequence() {
    if (_buffer.length < 2) {
      // Wait for the next byte: ESC may start a split CSI/SS3 sequence, a
      // split Alt+UTF-8 character, or be a lone Escape key. Program calls
      // flush() after inputTimeout to resolve a pending lone ESC.
      return null;
    }

    final secondByte = _buffer[1];

    // CSI sequence: ESC [
    if (secondByte == 0x5b) {
      // '['
      return _parseCsiSequence();
    }

    // SS3 sequence: ESC O (function keys on some terminals)
    if (secondByte == 0x4f) {
      // 'O'
      return _parseSs3Sequence();
    }

    // Alt+key: ESC followed by a regular character
    if (secondByte >= 0x20 && secondByte < 0x7f) {
      _buffer.removeRange(0, 2);
      return KeyResult(Key(KeyType.runes, runes: [secondByte], alt: true));
    }

    // Alt+UTF-8 sequence: ESC followed by a UTF-8 character/grapheme cluster.
    if (secondByte >= 0x80) {
      final key = _parseUtf8Cluster(1);
      if (key == null) return null;
      final text = key.char ?? String.fromCharCodes(key.runes);
      _buffer.removeRange(0, 1 + utf8.encode(text).length);
      return KeyResult(key.copyWith(alt: true));
    }

    // Unknown escape sequence - just return the ESC key
    _buffer.removeAt(0);
    return KeyResult(const Key(KeyType.escape));
  }

  /// Parses a CSI (Control Sequence Introducer) sequence.
  ///
  /// CSI sequences start with ESC [ and are used for cursor keys,
  /// function keys, mouse events, etc.
  ParseResult? _parseCsiSequence() {
    // X10 mouse: ESC [ M followed by 3 raw payload bytes (Cb Cx Cy). 'M'
    // (0x4d) is also a CSI final byte, so handle the fixed 6-byte frame before
    // the generic final-byte scan; otherwise split X10 reports would stop at
    // 'M' and leak the payload bytes as ordinary key presses.
    if (_buffer.length >= 3 && _buffer[2] == 0x4d) {
      if (_buffer.length < 6) return null;
      final x10 = _buffer.sublist(0, 6);
      _buffer.removeRange(0, 6);
      return _parseX10Mouse(x10);
    }

    // Find the end of the sequence
    // CSI sequences end with a byte in range 0x40-0x7e
    int? endIndex;
    for (var i = 2; i < _buffer.length; i++) {
      final b = _buffer[i];
      if (b >= 0x40 && b <= 0x7e) {
        endIndex = i;
        break;
      }
    }

    if (endIndex == null) {
      // Incomplete sequence
      return null;
    }

    // Extract the sequence
    final sequence = _buffer.sublist(0, endIndex + 1);
    _buffer.removeRange(0, endIndex + 1);

    // Check for mouse events
    // SGR mouse: ESC [ < ... m or ESC [ < ... M
    if (sequence.length >= 4 && sequence[2] == 0x3c) {
      // '<'
      return _parseSgrMouse(sequence);
    }

    // Bracketed paste start: ESC [ 200 ~
    if (_matchSequence(sequence, [0x1b, 0x5b, 0x32, 0x30, 0x30, 0x7e])) {
      _inBracketedPaste = true;
      _pasteBytes.clear();
      return _parseBracketedPaste();
    }

    // Focus events: ESC [ I (focus in) or ESC [ O (focus out)
    if (sequence.length == 3) {
      if (sequence[2] == 0x49) {
        // 'I' - focus in
        return MsgResult(const FocusMsg(true));
      }
      if (sequence[2] == 0x4f) {
        // 'O' - focus out
        return MsgResult(const FocusMsg(false));
      }
    }

    // Cursor position report: ESC [ row ; col R (or ESC [ ? row ; col R).
    // Bare ESC [ R is F3 on some terminals and stays a key below. A report
    // in row 1 with a modifier-sized column is ambiguous with modified F3;
    // mirror the UV decoder and emit both results for that shape.
    if (sequence.last == 0x52) {
      final cpr = _cursorPositionResult(sequence);
      if (cpr != null) return cpr;
    }

    // Parse the sequence for key information
    return KeyResult(_interpretCsiSequence(sequence));
  }

  /// Parses a cursor position report out of a CSI `R` [sequence], or null
  /// when the parameters are not a two-part `row;col` report.
  ParseResult? _cursorPositionResult(List<int> sequence) {
    var paramsStr = String.fromCharCodes(
      sequence.sublist(2, sequence.length - 1),
    );
    final privateReport = paramsStr.startsWith('?');
    if (privateReport) paramsStr = paramsStr.substring(1);
    final parts = paramsStr.split(';');
    if (parts.length != 2) return null;
    final row = int.tryParse(parts[0]);
    final col = int.tryParse(parts[1]);
    if (row == null || col == null || row < 1 || col < 1) return null;

    final msg = MsgResult(CursorPositionMsg(col - 1, row - 1));
    final modBits = col - 1;
    if (!privateReport && row == 1 && modBits <= 0x0f) {
      _pendingResults.add(msg);
      return KeyResult(
        Key(
          KeyType.f3,
          shift: modBits & 1 != 0,
          alt: modBits & 2 != 0,
          ctrl: modBits & 4 != 0,
          meta: modBits & 8 != 0,
        ),
      );
    }
    return msg;
  }

  /// Parses X10 mouse protocol: ESC [ M Cb Cx Cy
  ///
  /// D4 input-parity note (intentional legacy-vs-UV differences, not
  /// unified here): legacy X10 decodes only the basic 2-bit button mask; it
  /// has no add-bit (button4/5, 0x80), reports wheel scrolls as
  /// [MouseAction.press] with a wheel button, and treats bit 0x20 motion as
  /// motion except on wheel. The wheel button decode itself matches UV
  /// (64/65/66/67 = up/down/left/right). UV additionally decodes button4/5
  /// and reports wheel events as `MouseWheelEvent` (adapter maps them to
  /// [MouseAction.wheel]).
  ParseResult _parseX10Mouse(List<int> sequence) {
    if (sequence.length < 6) {
      return KeyResult(const Key(KeyType.unknown));
    }

    final cb = sequence[3] - 32;
    final cx = sequence[4] - 33;
    final cy = sequence[5] - 33;

    final (button, action) = _decodeX10Button(cb);

    return MsgResult(
      MouseMsg(
        x: cx,
        y: cy,
        button: button,
        action: action,
        ctrl: (cb & 0x10) != 0,
        alt: (cb & 0x08) != 0,
        shift: (cb & 0x04) != 0,
      ),
    );
  }

  /// Decodes X10 mouse button byte.
  (MouseButton, MouseAction) _decodeX10Button(int cb) {
    final buttonBits = cb & 0x03;
    final motion = (cb & 0x20) != 0;
    final wheel = (cb & 0x40) != 0;

    if (wheel) {
      // SGR/X10 wheel buttons 64/65/66/67 are up/down/left/right.
      return (
        switch (buttonBits) {
          0 => MouseButton.wheelUp,
          1 => MouseButton.wheelDown,
          2 => MouseButton.wheelLeft,
          _ => MouseButton.wheelRight,
        },
        MouseAction.press,
      );
    }

    final button = switch (buttonBits) {
      0 => MouseButton.left,
      1 => MouseButton.middle,
      2 => MouseButton.right,
      3 => MouseButton.none,
      _ => MouseButton.none,
    };

    final action = motion
        ? MouseAction.motion
        : (buttonBits == 3 ? MouseAction.release : MouseAction.press);

    return (button, action);
  }

  /// Parses SGR mouse protocol: ESC [ < Pb ; Px ; Py m/M
  ParseResult _parseSgrMouse(List<int> sequence) {
    // Skip ESC [ <
    final params = String.fromCharCodes(
      sequence.sublist(3, sequence.length - 1),
    );
    final parts = params.split(';');

    if (parts.length < 3) {
      return KeyResult(const Key(KeyType.unknown));
    }

    final cb = int.tryParse(parts[0]) ?? 0;
    final cx = (int.tryParse(parts[1]) ?? 1) - 1;
    final cy = (int.tryParse(parts[2]) ?? 1) - 1;

    final isRelease = sequence.last == 0x6d; // 'm' for release, 'M' for press

    final (button, action) = _decodeSgrButton(cb, isRelease);

    return MsgResult(
      MouseMsg(
        x: cx,
        y: cy,
        button: button,
        action: action,
        ctrl: (cb & 0x10) != 0,
        alt: (cb & 0x08) != 0,
        shift: (cb & 0x04) != 0,
      ),
    );
  }

  /// Decodes SGR mouse button byte.
  ///
  /// D4 input-parity note (intentional legacy-vs-UV differences, not
  /// unified here): legacy SGR maps only the 2-bit button mask to
  /// left/middle/right (3 becomes `none`) and reports wheel as
  /// [MouseAction.press]; it ignores SGR `M` motion on wheel buttons. The
  /// wheel button decode itself matches UV (64/65/66/67 =
  /// up/down/left/right). UV's shared `_decodeX10Button` also decodes
  /// add-bit buttons 4/5 and maps wheel events to [MouseAction.wheel]
  /// through `MouseWheelEvent`.
  (MouseButton, MouseAction) _decodeSgrButton(int cb, bool isRelease) {
    final buttonBits = cb & 0x03;
    final motion = (cb & 0x20) != 0;
    final wheel = (cb & 0x40) != 0;

    if (wheel) {
      // SGR/X10 wheel buttons 64/65/66/67 are up/down/left/right.
      return (
        switch (buttonBits) {
          0 => MouseButton.wheelUp,
          1 => MouseButton.wheelDown,
          2 => MouseButton.wheelLeft,
          _ => MouseButton.wheelRight,
        },
        MouseAction.press,
      );
    }

    final button = switch (buttonBits) {
      0 => MouseButton.left,
      1 => MouseButton.middle,
      2 => MouseButton.right,
      _ => MouseButton.none,
    };

    final action = isRelease
        ? MouseAction.release
        : (motion ? MouseAction.motion : MouseAction.press);

    return (button, action);
  }

  /// Parses bracketed paste content.
  ///
  /// The payload is accumulated as raw bytes and decoded as UTF-8 with
  /// malformed sequences replaced, mirroring the UV stream parser; it only
  /// recognizes the 7-bit `ESC [ 201 ~` end marker (not 8-bit CSI `0x9b`).
  /// Partial end-marker detection defers when fewer than 6 bytes remain and
  /// the buffer starts with ESC. On timeout, [flush] emits any accumulated
  /// paste content as a best-effort [PasteMsg], matching UV's expired paste.
  ParseResult? _parseBracketedPaste() {
    // Look for the end sequence: ESC [ 201 ~
    const endSeq = [0x1b, 0x5b, 0x32, 0x30, 0x31, 0x7e];

    while (_buffer.isNotEmpty) {
      // Check if buffer starts with end sequence
      if (_buffer.length >= endSeq.length) {
        var isEnd = true;
        for (var i = 0; i < endSeq.length; i++) {
          if (_buffer[i] != endSeq[i]) {
            isEnd = false;
            break;
          }
        }
        if (isEnd) {
          _buffer.removeRange(0, endSeq.length);
          _inBracketedPaste = false;
          final content = utf8.decode(_pasteBytes, allowMalformed: true);
          _pasteBytes.clear();
          return MsgResult(PasteMsg(content));
        }
      }

      // Check if we might have a partial end sequence
      if (_buffer.length < endSeq.length && _buffer[0] == 0x1b) {
        // Might be start of end sequence, need more data
        return null;
      }

      // Accumulate the raw byte; UTF-8 decoding happens at the end marker
      // so multi-byte characters split across chunks survive.
      _pasteBytes.add(_buffer.removeAt(0));
    }

    return null;
  }

  /// Checks if a sequence matches an expected pattern.
  bool _matchSequence(List<int> sequence, List<int> expected) {
    if (sequence.length != expected.length) return false;
    for (var i = 0; i < sequence.length; i++) {
      if (sequence[i] != expected[i]) return false;
    }
    return true;
  }

  /// Interprets a CSI sequence and returns the corresponding key.
  Key _interpretCsiSequence(List<int> sequence) {
    // Extract parameters and final byte
    final finalByte = sequence.last;
    final paramsBytes = sequence.sublist(2, sequence.length - 1);
    final paramsStr = String.fromCharCodes(paramsBytes);

    // Parse modifiers from parameters
    var ctrl = false;
    var alt = false;
    var shift = false;

    final parts = paramsStr.split(';');
    if (parts.length >= 2) {
      final modNum = int.tryParse(parts.last) ?? 1;
      // Modifier encoding: 1 + (shift ? 1 : 0) + (alt ? 2 : 0) + (ctrl ? 4 : 0)
      shift = (modNum - 1) & 1 != 0;
      alt = (modNum - 1) & 2 != 0;
      ctrl = (modNum - 1) & 4 != 0;
    }

    // Arrow keys: ESC [ A/B/C/D
    switch (finalByte) {
      case 0x41: // 'A' - Up
        return Key(KeyType.up, ctrl: ctrl, alt: alt, shift: shift);
      case 0x42: // 'B' - Down
        return Key(KeyType.down, ctrl: ctrl, alt: alt, shift: shift);
      case 0x43: // 'C' - Right
        return Key(KeyType.right, ctrl: ctrl, alt: alt, shift: shift);
      case 0x44: // 'D' - Left
        return Key(KeyType.left, ctrl: ctrl, alt: alt, shift: shift);
      case 0x48: // 'H' - Home
        return Key(KeyType.home, ctrl: ctrl, alt: alt, shift: shift);
      case 0x46: // 'F' - End
        return Key(KeyType.end, ctrl: ctrl, alt: alt, shift: shift);
      case 0x5a: // 'Z' - Shift+Tab (reverse tab)
        return const Key(KeyType.tab, shift: true);
      case 0x50: // 'P' - F1 (some terminals)
        return Key(KeyType.f1, ctrl: ctrl, alt: alt, shift: shift);
      case 0x51: // 'Q' - F2 (some terminals)
        return Key(KeyType.f2, ctrl: ctrl, alt: alt, shift: shift);
      case 0x52: // 'R' - F3 (some terminals)
        return Key(KeyType.f3, ctrl: ctrl, alt: alt, shift: shift);
      case 0x53: // 'S' - F4 (some terminals)
        return Key(KeyType.f4, ctrl: ctrl, alt: alt, shift: shift);
    }

    // Tilde sequences: ESC [ n ~
    if (finalByte == 0x7e) {
      // '~'
      final num = int.tryParse(parts.first) ?? 0;
      return switch (num) {
        1 => Key(KeyType.home, ctrl: ctrl, alt: alt, shift: shift),
        2 => Key(KeyType.insert, ctrl: ctrl, alt: alt, shift: shift),
        3 => Key(KeyType.delete, ctrl: ctrl, alt: alt, shift: shift),
        4 => Key(KeyType.end, ctrl: ctrl, alt: alt, shift: shift),
        5 => Key(KeyType.pageUp, ctrl: ctrl, alt: alt, shift: shift),
        6 => Key(KeyType.pageDown, ctrl: ctrl, alt: alt, shift: shift),
        7 => Key(KeyType.home, ctrl: ctrl, alt: alt, shift: shift),
        8 => Key(KeyType.end, ctrl: ctrl, alt: alt, shift: shift),
        // Function keys
        11 => Key(KeyType.f1, ctrl: ctrl, alt: alt, shift: shift),
        12 => Key(KeyType.f2, ctrl: ctrl, alt: alt, shift: shift),
        13 => Key(KeyType.f3, ctrl: ctrl, alt: alt, shift: shift),
        14 => Key(KeyType.f4, ctrl: ctrl, alt: alt, shift: shift),
        15 => Key(KeyType.f5, ctrl: ctrl, alt: alt, shift: shift),
        17 => Key(KeyType.f6, ctrl: ctrl, alt: alt, shift: shift),
        18 => Key(KeyType.f7, ctrl: ctrl, alt: alt, shift: shift),
        19 => Key(KeyType.f8, ctrl: ctrl, alt: alt, shift: shift),
        20 => Key(KeyType.f9, ctrl: ctrl, alt: alt, shift: shift),
        21 => Key(KeyType.f10, ctrl: ctrl, alt: alt, shift: shift),
        23 => Key(KeyType.f11, ctrl: ctrl, alt: alt, shift: shift),
        24 => Key(KeyType.f12, ctrl: ctrl, alt: alt, shift: shift),
        // Extended function keys F13-F20
        25 => Key(KeyType.f13, ctrl: ctrl, alt: alt, shift: shift),
        26 => Key(KeyType.f14, ctrl: ctrl, alt: alt, shift: shift),
        28 => Key(KeyType.f15, ctrl: ctrl, alt: alt, shift: shift),
        29 => Key(KeyType.f16, ctrl: ctrl, alt: alt, shift: shift),
        31 => Key(KeyType.f17, ctrl: ctrl, alt: alt, shift: shift),
        32 => Key(KeyType.f18, ctrl: ctrl, alt: alt, shift: shift),
        33 => Key(KeyType.f19, ctrl: ctrl, alt: alt, shift: shift),
        34 => Key(KeyType.f20, ctrl: ctrl, alt: alt, shift: shift),
        _ => const Key(KeyType.unknown),
      };
    }

    return const Key(KeyType.unknown);
  }

  /// Parses an SS3 sequence (ESC O).
  ParseResult? _parseSs3Sequence() {
    if (_buffer.length < 3) {
      return null;
    }

    final thirdByte = _buffer[2];
    _buffer.removeRange(0, 3);

    return KeyResult(switch (thirdByte) {
      0x41 => const Key(KeyType.up), // 'A'
      0x42 => const Key(KeyType.down), // 'B'
      0x43 => const Key(KeyType.right), // 'C'
      0x44 => const Key(KeyType.left), // 'D'
      0x48 => const Key(KeyType.home), // 'H'
      0x46 => const Key(KeyType.end), // 'F'
      0x50 => const Key(KeyType.f1), // 'P'
      0x51 => const Key(KeyType.f2), // 'Q'
      0x52 => const Key(KeyType.f3), // 'R'
      0x53 => const Key(KeyType.f4), // 'S'
      _ => const Key(KeyType.unknown),
    });
  }

  /// Parses a control character.
  Key _parseControlChar(int byte) {
    return switch (byte) {
      0x00 => const Key(KeyType.runes, runes: [0x20], ctrl: true), // Ctrl+Space
      0x01 => const Key(KeyType.runes, runes: [0x61], ctrl: true), // Ctrl+A
      0x02 => const Key(KeyType.runes, runes: [0x62], ctrl: true), // Ctrl+B
      0x03 => const Key(KeyType.runes, runes: [0x63], ctrl: true), // Ctrl+C
      0x04 => const Key(KeyType.runes, runes: [0x64], ctrl: true), // Ctrl+D
      0x05 => const Key(KeyType.runes, runes: [0x65], ctrl: true), // Ctrl+E
      0x06 => const Key(KeyType.runes, runes: [0x66], ctrl: true), // Ctrl+F
      0x07 => const Key(
        KeyType.runes,
        runes: [0x67],
        ctrl: true,
      ), // Ctrl+G (bell)
      0x08 => const Key(KeyType.backspace), // Ctrl+H (backspace)
      0x09 => const Key(KeyType.tab), // Ctrl+I (tab)
      0x0a => const Key(KeyType.enter), // Ctrl+J (newline)
      0x0b => const Key(KeyType.runes, runes: [0x6b], ctrl: true), // Ctrl+K
      0x0c => const Key(KeyType.runes, runes: [0x6c], ctrl: true), // Ctrl+L
      0x0d => const Key(KeyType.enter), // Ctrl+M (carriage return)
      0x0e => const Key(KeyType.runes, runes: [0x6e], ctrl: true), // Ctrl+N
      0x0f => const Key(KeyType.runes, runes: [0x6f], ctrl: true), // Ctrl+O
      0x10 => const Key(KeyType.runes, runes: [0x70], ctrl: true), // Ctrl+P
      0x11 => const Key(KeyType.runes, runes: [0x71], ctrl: true), // Ctrl+Q
      0x12 => const Key(KeyType.runes, runes: [0x72], ctrl: true), // Ctrl+R
      0x13 => const Key(KeyType.runes, runes: [0x73], ctrl: true), // Ctrl+S
      0x14 => const Key(KeyType.runes, runes: [0x74], ctrl: true), // Ctrl+T
      0x15 => const Key(KeyType.runes, runes: [0x75], ctrl: true), // Ctrl+U
      0x16 => const Key(KeyType.runes, runes: [0x76], ctrl: true), // Ctrl+V
      0x17 => const Key(KeyType.runes, runes: [0x77], ctrl: true), // Ctrl+W
      0x18 => const Key(KeyType.runes, runes: [0x78], ctrl: true), // Ctrl+X
      0x19 => const Key(KeyType.runes, runes: [0x79], ctrl: true), // Ctrl+Y
      0x1a => const Key(KeyType.runes, runes: [0x7a], ctrl: true), // Ctrl+Z
      // Many terminals encode Ctrl+/ (Ctrl+_) as US (0x1F).
      0x1f => const Key(KeyType.runes, runes: [0x2f], ctrl: true),
      _ => const Key(KeyType.unknown),
    };
  }

  /// Parses a single UTF-8 grapheme cluster starting at [startIndex].
  ///
  /// Returns null if more bytes are required. Streaming note: matches the UV
  /// decoder in emitting a cluster as soon as one complete code point is
  /// buffered; a multi-codepoint grapheme cluster (ZWJ sequence, combining
  /// marks) split across chunks is emitted as separate keys unless the whole
  /// cluster arrives in one chunk.
  Key? _parseUtf8Cluster(int startIndex) {
    if (_buffer.length <= startIndex) return null;

    final firstByte = _buffer[startIndex] & 0xff;
    if (firstByte < 0x80) {
      // Fast path: single-byte ASCII.
      if (startIndex == 0) _buffer.removeAt(0);
      if (firstByte == 0x20) return const Key(KeyType.space);
      return Key(KeyType.runes, runes: [firstByte]);
    }

    // Decode runes until we can determine the first grapheme cluster boundary.
    var offset = startIndex;
    final sb = StringBuffer();

    while (offset < _buffer.length) {
      final decoded = _decodeOneRuneAt(_buffer, offset);
      if (!decoded.ok) {
        if (decoded.consumed == 0) return null; // incomplete
        if (startIndex == 0) _buffer.removeAt(0);
        return const Key(KeyType.unknown);
      }

      offset += decoded.consumed;
      sb.writeCharCode(decoded.rune);

      final s = sb.toString();
      final it = uni.graphemes(s).iterator;
      if (!it.moveNext()) continue;
      final firstCluster = it.current;
      if (it.moveNext()) {
        final bytesConsumed = utf8.encode(firstCluster).length;
        if (startIndex == 0) _buffer.removeRange(0, bytesConsumed);
        return Key(KeyType.runes, runes: uni.codePoints(firstCluster));
      }
    }

    // Only one grapheme cluster in the available buffer.
    final cluster = sb.toString();
    if (startIndex == 0) _buffer.removeRange(0, offset - startIndex);
    return Key(KeyType.runes, runes: uni.codePoints(cluster));
  }
}

/// Outcome of [_consumeOscIfPresent] (kept private so [ParseResult] stays
/// the only public result type).
enum _OscStatus { notOsc, consumed, incomplete }

({int consumed, int rune, bool ok}) _decodeOneRuneAt(List<int> buf, int start) {
  if (start >= buf.length) return (consumed: 0, rune: 0, ok: false);
  final b0 = buf[start] & 0xff;
  if (b0 < 0x80) return (consumed: 1, rune: b0, ok: true);

  int need;
  int min;
  int rune;
  if ((b0 & 0xE0) == 0xC0) {
    need = 2;
    min = 0x80;
    rune = b0 & 0x1F;
  } else if ((b0 & 0xF0) == 0xE0) {
    need = 3;
    min = 0x800;
    rune = b0 & 0x0F;
  } else if ((b0 & 0xF8) == 0xF0) {
    need = 4;
    min = 0x10000;
    rune = b0 & 0x07;
  } else {
    return (consumed: 1, rune: b0, ok: false);
  }

  if (start + need > buf.length) return (consumed: 0, rune: 0, ok: false);

  for (var i = 1; i < need; i++) {
    final bx = buf[start + i] & 0xff;
    if ((bx & 0xC0) != 0x80) return (consumed: 1, rune: b0, ok: false);
    rune = (rune << 6) | (bx & 0x3F);
  }

  if (rune < min) return (consumed: 1, rune: b0, ok: false);
  if (rune > 0x10ffff) return (consumed: 1, rune: b0, ok: false);
  if (rune >= 0xD800 && rune <= 0xDFFF) {
    return (consumed: 1, rune: b0, ok: false);
  }

  return (consumed: need, rune: rune, ok: true);
}
