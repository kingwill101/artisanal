import 'package:artisanal/runtime.dart' show MouseAction, MouseButton, MouseMsg;
import 'package:artisanal/terminal.dart';
import 'package:ultraviolet/ultraviolet.dart' as uv;

import 'virtual_terminal.dart' show TerminalMouseTracking;

const _kittyDisambiguate = Ansi.kittyDisambiguateEscapeCodes;
const _kittyReportEvents = Ansi.kittyReportEventTypes;
const _kittyReportAll = Ansi.kittyReportAllKeysAsEscapeCodes;

/// Unmodified xterm sequence forms for one Ultraviolet key code.
final class _KeySequences {
  const _KeySequences({this.csiFinal, this.csiTilde, this.ss3});

  /// Single-letter CSI form such as `ESC [ A`.
  final String? csiFinal;

  /// Tilde CSI form such as `ESC [ 5 ~`.
  final String? csiTilde;

  /// SS3 form such as `ESC O A`.
  final String? ss3;
}

/// Reverse lookup derived from Ultraviolet's decoder key table.
final Map<int, _KeySequences> _reverseKeyTable = _buildReverseKeyTable();

Map<int, _KeySequences> _buildReverseKeyTable() {
  final table = uv.buildKeysTable(const uv.LegacyKeyEncoding(), 'xterm');
  final csiFinal = <int, String>{};
  final csiTilde = <int, String>{};
  final ss3 = <int, String>{};

  for (final entry in table.entries) {
    final sequence = entry.key;
    final key = entry.value;
    if (key.mod != 0) continue;
    if (sequence.startsWith('${Ansi.escape}O') && sequence.length == 3) {
      ss3.putIfAbsent(key.code, () => sequence);
    } else if (sequence.startsWith(Ansi.csi)) {
      if (sequence.endsWith('~')) {
        csiTilde.putIfAbsent(key.code, () => sequence);
      } else if (sequence.length == 3) {
        csiFinal.putIfAbsent(key.code, () => sequence);
      }
    }
  }

  final reverse = <int, _KeySequences>{};
  for (final code in {...csiFinal.keys, ...csiTilde.keys, ...ss3.keys}) {
    reverse[code] = _KeySequences(
      csiFinal: csiFinal[code],
      csiTilde: csiTilde[code],
      ss3: ss3[code],
    );
  }
  return reverse;
}

int? _keyCodeForType(KeyType type) => switch (type) {
  KeyType.up => uv.keyUp,
  KeyType.down => uv.keyDown,
  KeyType.right => uv.keyRight,
  KeyType.left => uv.keyLeft,
  KeyType.home => uv.keyHome,
  KeyType.end => uv.keyEnd,
  KeyType.pageUp => uv.keyPgUp,
  KeyType.pageDown => uv.keyPgDown,
  KeyType.delete => uv.keyDelete,
  KeyType.insert => uv.keyInsert,
  KeyType.f1 => uv.keyF1,
  KeyType.f2 => uv.keyF2,
  KeyType.f3 => uv.keyF3,
  KeyType.f4 => uv.keyF4,
  KeyType.f5 => uv.keyF5,
  KeyType.f6 => uv.keyF6,
  KeyType.f7 => uv.keyF7,
  KeyType.f8 => uv.keyF8,
  KeyType.f9 => uv.keyF9,
  KeyType.f10 => uv.keyF10,
  KeyType.f11 => uv.keyF11,
  KeyType.f12 => uv.keyF12,
  _ => null,
};

/// Encodes Artisanal key events as terminal input.
abstract final class TerminalInputEncoder {
  /// Encodes [key] using conventional xterm sequences.
  static String encode(
    Key key, {
    bool applicationCursorKeys = false,
    int keyboardEnhancementFlags = 0,
  }) {
    final reportEvents = keyboardEnhancementFlags & _kittyReportEvents != 0;
    final reportAll = keyboardEnhancementFlags & _kittyReportAll != 0;
    final legacyRelease =
        key.type == KeyType.enter ||
        key.type == KeyType.tab ||
        key.type == KeyType.backspace;
    if (key.isRelease && (!reportEvents || (!reportAll && legacyRelease))) {
      return '';
    }
    final disambiguate = keyboardEnhancementFlags & _kittyDisambiguate != 0;
    if (reportAll ||
        (disambiguate && _requiresKittyDisambiguation(key)) ||
        (reportEvents && (key.isRepeat || key.isRelease))) {
      return _encodeKittyKey(key, reportEvents: reportEvents);
    }
    if (key.type == KeyType.runes) {
      var value = String.fromCharCodes(key.runes);
      if (key.ctrl && value == ' ') {
        value = '\x00';
      } else if (key.ctrl && value.isNotEmpty) {
        final code = value.toUpperCase().codeUnitAt(0);
        if (code >= 64 && code <= 95) value = String.fromCharCode(code - 64);
      }
      return key.alt ? '${Ansi.escape}$value' : value;
    }
    return switch (key.type) {
      KeyType.enter => '\r',
      KeyType.tab => '\t',
      KeyType.backspace => '\x7f',
      KeyType.escape => Ansi.escape,
      KeyType.space => ' ',
      _ => _legacyNamedKeySequence(
        key.type,
        applicationCursorKeys: applicationCursorKeys,
      ),
    };
  }

  static String _legacyNamedKeySequence(
    KeyType type, {
    required bool applicationCursorKeys,
  }) {
    final code = _keyCodeForType(type);
    if (code == null) return '';
    final sequences = _reverseKeyTable[code];
    if (sequences == null) return '';
    return switch (type) {
      KeyType.up ||
      KeyType.down ||
      KeyType.right ||
      KeyType.left ||
      KeyType.home ||
      KeyType.end =>
        (applicationCursorKeys ? sequences.ss3 : sequences.csiFinal) ?? '',
      KeyType.f1 ||
      KeyType.f2 ||
      KeyType.f3 ||
      KeyType.f4 => sequences.ss3 ?? '',
      KeyType.pageUp ||
      KeyType.pageDown ||
      KeyType.delete ||
      KeyType.insert ||
      KeyType.f5 ||
      KeyType.f6 ||
      KeyType.f7 ||
      KeyType.f8 ||
      KeyType.f9 ||
      KeyType.f10 ||
      KeyType.f11 ||
      KeyType.f12 => sequences.csiTilde ?? '',
      _ => '',
    };
  }

  static bool _requiresKittyDisambiguation(Key key) {
    if (key.type == KeyType.runes) {
      return key.ctrl || key.alt || key.meta || key.hyper || key.superKey;
    }
    if (key.type == KeyType.space) {
      return key.ctrl || key.alt || key.meta || key.hyper || key.superKey;
    }
    return key.type != KeyType.enter &&
        key.type != KeyType.tab &&
        key.type != KeyType.backspace &&
        key.type != KeyType.space;
  }

  static String _encodeKittyKey(Key key, {required bool reportEvents}) {
    final modifier = _modifierField(key, reportEvents: reportEvents);
    if (key.type == KeyType.runes && key.runes.isNotEmpty) {
      return modifier == '1'
          ? Ansi.csiSequence('${key.runes.first}', 'u')
          : Ansi.csiSequence('${key.runes.first};$modifier', 'u');
    }

    final codePoint = switch (key.type) {
      KeyType.enter => 13,
      KeyType.tab => 9,
      KeyType.backspace => 127,
      KeyType.escape => 27,
      KeyType.space => 32,
      _ => null,
    };
    if (codePoint != null) {
      return modifier == '1'
          ? Ansi.csiSequence('$codePoint', 'u')
          : Ansi.csiSequence('$codePoint;$modifier', 'u');
    }

    final code = _keyCodeForType(key.type);
    if (code == null) return '';
    final sequences = _reverseKeyTable[code];
    if (sequences == null) return '';

    final csiFinal = sequences.csiFinal;
    if (csiFinal != null) {
      final finalByte = csiFinal[csiFinal.length - 1];
      return modifier == '1'
          ? csiFinal
          : Ansi.csiSequence('1;$modifier', finalByte);
    }

    final csiTilde = sequences.csiTilde;
    if (csiTilde != null) {
      final number = csiTilde.substring(2, csiTilde.length - 1);
      return modifier == '1'
          ? csiTilde
          : Ansi.csiSequence('$number;$modifier', '~');
    }
    return '';
  }

  static String _modifierField(Key key, {required bool reportEvents}) {
    final modifier =
        1 +
        (key.shift ? 1 : 0) +
        (key.alt ? 2 : 0) +
        (key.ctrl ? 4 : 0) +
        (key.superKey ? 8 : 0) +
        (key.hyper ? 16 : 0) +
        (key.meta ? 32 : 0);
    if (!reportEvents || (!key.isRepeat && !key.isRelease)) {
      return '$modifier';
    }
    return '$modifier:${key.isRelease ? 3 : 2}';
  }

  /// Encodes a pointer event using the mouse protocol requested by the child.
  static String encodeMouse(
    MouseMsg event, {
    required int x,
    required int y,
    required TerminalMouseTracking tracking,
    required bool sgrCoordinates,
    required bool urxvtCoordinates,
  }) {
    if (tracking == TerminalMouseTracking.none) return '';
    if (event.action == MouseAction.motion) {
      if (tracking == TerminalMouseTracking.button) return '';
      if (tracking == TerminalMouseTracking.drag &&
          event.button == MouseButton.none) {
        return '';
      }
    }

    var button = switch (event.button) {
      MouseButton.left => 0,
      MouseButton.middle => 1,
      MouseButton.right => 2,
      MouseButton.wheelUp => 64,
      MouseButton.wheelDown => 65,
      MouseButton.wheelLeft => 66,
      MouseButton.wheelRight => 67,
      _ => 3,
    };
    if (event.action == MouseAction.motion) button += 32;
    if (event.shift) button += 4;
    if (event.alt) button += 8;
    if (event.ctrl) button += 16;

    final column = x.clamp(0, 9998) + 1;
    final row = y.clamp(0, 9998) + 1;
    if (sgrCoordinates) {
      return Ansi.mouseSgr(
        button,
        column,
        row,
        release: event.action == MouseAction.release,
      );
    }
    if (urxvtCoordinates) return Ansi.mouseUrxvt(button, column, row);
    if (column > 223 || row > 223 || button > 223) return '';
    return String.fromCharCodes([
      0x1b,
      0x5b,
      0x4d,
      button + 32,
      column + 32,
      row + 32,
    ]);
  }
}
