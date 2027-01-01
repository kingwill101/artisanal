import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:ultraviolet/ultraviolet.dart' show Ansi;

class InputEncoder {
  static List<int> encodeSpecialKey(LogicalKeyboardKey key) {
    return _specialKeySequences[key]?.codeUnits ?? <int>[];
  }

  static bool isPrintable(String? character) {
    if (character == null || character.isEmpty) return false;
    final codeUnit = character.codeUnitAt(0);
    return codeUnit >= 0x20 && codeUnit != 0x7f;
  }

  static List<int> encodePrintable(String character) {
    return utf8.encode(character);
  }

  static List<int> encodeSgrMouse({
    required int x,
    required int y,
    required int button,
    required bool press,
    bool motion = false,
    bool shift = false,
    bool alt = false,
    bool ctrl = false,
  }) {
    var b = button;
    if (shift) b |= 4;
    if (alt) b |= 8;
    if (ctrl) b |= 16;
    if (motion) b |= 32;

    return Ansi.mouseSgr(b, x + 1, y + 1, release: !press).codeUnits;
  }

  static final _specialKeySequences = <LogicalKeyboardKey, String>{
    LogicalKeyboardKey.escape: Ansi.escape,
    LogicalKeyboardKey.enter: '\r',
    LogicalKeyboardKey.backspace: '\x7f',
    LogicalKeyboardKey.tab: '\t',
    LogicalKeyboardKey.arrowUp: Ansi.cursorUp,
    LogicalKeyboardKey.arrowDown: Ansi.cursorDown,
    LogicalKeyboardKey.arrowRight: Ansi.cursorRight,
    LogicalKeyboardKey.arrowLeft: Ansi.cursorLeft,
    LogicalKeyboardKey.home: Ansi.cursorHome,
    LogicalKeyboardKey.end: Ansi.csiSequence('', 'F'),
    LogicalKeyboardKey.delete: Ansi.csiSequence('3', '~'),
    LogicalKeyboardKey.insert: Ansi.csiSequence('2', '~'),
    LogicalKeyboardKey.pageUp: Ansi.csiSequence('5', '~'),
    LogicalKeyboardKey.pageDown: Ansi.csiSequence('6', '~'),
    LogicalKeyboardKey.f1: Ansi.ss3Sequence('P'),
    LogicalKeyboardKey.f2: Ansi.ss3Sequence('Q'),
    LogicalKeyboardKey.f3: Ansi.ss3Sequence('R'),
    LogicalKeyboardKey.f4: Ansi.ss3Sequence('S'),
    LogicalKeyboardKey.f5: Ansi.csiSequence('15', '~'),
    LogicalKeyboardKey.f6: Ansi.csiSequence('17', '~'),
    LogicalKeyboardKey.f7: Ansi.csiSequence('18', '~'),
    LogicalKeyboardKey.f8: Ansi.csiSequence('19', '~'),
    LogicalKeyboardKey.f9: Ansi.csiSequence('20', '~'),
    LogicalKeyboardKey.f10: Ansi.csiSequence('21', '~'),
    LogicalKeyboardKey.f11: Ansi.csiSequence('23', '~'),
    LogicalKeyboardKey.f12: Ansi.csiSequence('24', '~'),
  };
}
