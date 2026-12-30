import 'package:artisanal/editor_core.dart' show EditorCommandIds;

/// Editing modes owned by the Artisanal Editor application.
enum ModalEditingMode { normal, insert, visual, visualLine, operatorPending }

const _maximumCommandCount = 9999;

/// One command invocation emitted by [ModalEditingController].
final class ModalCommandInvocation {
  const ModalCommandInvocation(this.commandId);

  final String commandId;

  @override
  bool operator ==(Object other) =>
      other is ModalCommandInvocation && other.commandId == commandId;

  @override
  int get hashCode => commandId.hashCode;
}

/// App-interpreted register commands emitted by [ModalEditingController].
///
/// These are not `EditorCommandIds`: yanking needs document access
/// the pure key-state machine does not have, so the editor app
/// intercepts them, updates the controller's register, and performs
/// the text operation itself.
abstract final class ModalCommandIds {
  /// Yank whole line(s) (count-aware).
  static const yankLine = 'modal.yankLine';

  /// Yank from cursor to the end of the word(s) to the right.
  static const yankWordRight = 'modal.yankWordRight';

  /// Yank from the start of the word(s) to the left to the cursor.
  static const yankWordLeft = 'modal.yankWordLeft';

  /// Yank from line start to the cursor.
  static const yankLineLeft = 'modal.yankLineLeft';

  /// Yank from the cursor to line end.
  static const yankLineRight = 'modal.yankLineRight';

  /// Yank the visual selection.
  static const yankSelection = 'modal.yankSelection';

  /// Put the register after the cursor (or below for linewise).
  static const putAfter = 'modal.putAfter';

  /// Put the register before the cursor (or above for linewise).
  static const putBefore = 'modal.putBefore';

  /// Replace the visual selection with the register.
  static const putReplaceSelection = 'modal.putReplaceSelection';

  /// Builds a text-object command id:
  /// `modal.textObject:<operator>:<kind>:<count>` where operator is
  /// `d`, `c`, `y`, or `v` (visual select) and kind is `iw`, `aw`,
  /// `i"`, `a"`, `i'`, `a'`, `` i` ``, `` a` ``, `i(`, `a(`, `i[`,
  /// `a[`, `i{`, or `a{`. The editor app resolves the range against
  /// the document; the pure key-state machine has no document.
  static String textObject(String operator, String kind, int count) =>
      'modal.textObject:$operator:$kind:$count';

  /// Collapse every selection to its end (Helix `A` append prep).
  static const collapseSelectionEnds = 'modal.collapseSelectionEnds';

  /// Collapse every selection to its start (Helix `I` prepend prep).
  static const collapseSelectionStarts = 'modal.collapseSelectionStarts';

  /// Align selection ends into columns (Helix `&`).
  static const alignSelections = 'modal.alignSelections';

  /// Trim whitespace from selection edges (Helix `_`).
  static const trimSelections = 'modal.trimSelections';

  /// Collapse each selection to a cursor (Helix `;`).
  static const collapseSelections = 'modal.collapseSelections';

  /// Keep only the primary selection (Helix `,`).
  static const keepPrimarySelection = 'modal.keepPrimarySelection';

  /// Builds a bracket-motion command id (`modal.motion:<name>`)
  /// for the `]`/`[` families: nextFunction, prevFunction,
  /// nextParagraph, prevParagraph, nextDiagnostic, prevDiagnostic.
  static String motion(String name) => 'modal.motion:$name';

  /// Parses a motion command id, or null when not one.
  static String? parseMotion(String commandId) => commandId.startsWith(
    'modal.motion:',
  )
      ? commandId.substring('modal.motion:'.length)
      : null;

  /// Builds a surround command id:
  /// `modal.surround:<op>:<chars>` where op is `add` (chars = the
  /// pair char to insert), `delete` (chars = pair type to remove,
  /// or empty for innermost any), or `replace` (chars = old+new
  /// pair chars, or a single new char with empty old meaning any).
  static String surround(String op, String chars) =>
      'modal.surround:$op:$chars';

  /// Parses a surround command id, or null when not one.
  static ({String op, String chars})? parseSurround(String commandId) {
    const prefix = 'modal.surround:';
    if (!commandId.startsWith(prefix)) return null;
    final parts = commandId.substring(prefix.length).split(':');
    if (parts.length != 2) return null;
    return (op: parts[0], chars: parts[1]);
  }

  /// Builds a set-mark command id (`modal.setMark:<char>`).
  static String setMark(String mark) => 'modal.setMark:$mark';

  /// Builds a goto-mark command id (`modal.gotoMark:<char>`).
  static String gotoMark(String mark) => 'modal.gotoMark:$mark';

  /// Parses a mark command id into (kind, mark), or null.
  static ({String kind, String mark})? parseMarkCommand(String commandId) {
    for (final (prefix, kind) in [
      ('modal.setMark:', 'set'),
      ('modal.gotoMark:', 'goto'),
    ]) {
      if (commandId.startsWith(prefix)) {
        final mark = commandId.substring(prefix.length);
        return mark.length == 1 ? (kind: kind, mark: mark) : null;
      }
    }
    return null;
  }

  /// Parses a text-object command id built by [textObject], or
  /// returns null when [commandId] is not one.
  static ({String operator, String kind, int count})? parseTextObject(
    String commandId,
  ) {
    const prefix = 'modal.textObject:';
    if (!commandId.startsWith(prefix)) return null;
    final parts = commandId.substring(prefix.length).split(':');
    if (parts.length != 3) return null;
    final count = int.tryParse(parts[2]);
    if (count == null) return null;
    return (operator: parts[0], kind: parts[1], count: count);
  }

  /// All register command ids.
  static const all = <String>{
    yankLine,
    yankWordRight,
    yankWordLeft,
    yankLineLeft,
    yankLineRight,
    yankSelection,
    putAfter,
    putBefore,
    putReplaceSelection,
  };
}

/// Result of resolving an editor key.
final class ModalEditingResult {
  const ModalEditingResult({
    required this.handled,
    required this.mode,
    this.commands = const [],
  });

  final bool handled;
  final ModalEditingMode mode;
  final List<ModalCommandInvocation> commands;
}

/// Application-owned Vim-style key state.
///
/// The Artisanal packages provide commands and editing primitives. This class
/// deliberately stays in the product because mode semantics and key choices
/// are editor policy.
final class ModalEditingController {
  ModalEditingMode _mode = ModalEditingMode.normal;
  String? _prefix;
  String? _operator;
  int _count = 0;
  int _operatorCount = 1;
  String _registerText = '';
  bool _registerLinewise = false;

  /// Last yanked text (unnamed register, per buffer).
  String get registerText => _registerText;

  /// Whether the register holds whole line(s).
  bool get registerLinewise => _registerLinewise;

  /// Stores yanked [text] in the register.
  void setRegister(String text, {required bool linewise}) {
    _registerText = text;
    _registerLinewise = linewise;
  }

  ModalEditingMode get mode => _mode;

  String get modeLabel => switch (_mode) {
    ModalEditingMode.normal => 'NORMAL',
    ModalEditingMode.insert => 'INSERT',
    ModalEditingMode.visual => 'VISUAL',
    ModalEditingMode.visualLine => 'V-LINE',
    ModalEditingMode.operatorPending => pendingKeys.toUpperCase(),
  };

  String get pendingKeys {
    final output = StringBuffer();
    if (_operator != null && _operatorCount > 1) {
      output.write(_operatorCount);
    } else if (_count > 0) {
      output.write(_count);
    }
    output.write(_operator ?? '');
    if (_operator != null && _operatorCount > 1 && _count > 0) {
      output.write(_count);
    }
    final prefix = _prefix;
    if (prefix != null && prefix.startsWith('surround:')) {
      final parts = prefix.split(':');
      output.write('s');
      if (parts.length > 2) output.write(parts[2]);
    } else {
      output.write(prefix ?? '');
    }
    return output.toString();
  }

  ModalEditingResult handle(String chord) {
    if (chord == 'escape') {
      final wasVisual =
          _mode == ModalEditingMode.visual ||
          _mode == ModalEditingMode.visualLine;
      _reset();
      return _result(
        true,
        commands: wasVisual
            ? const [ModalCommandInvocation(EditorCommandIds.clearSelection)]
            : const [],
      );
    }

    if (chord == 'ctrl+z') {
      return _historyCommand(EditorCommandIds.undo);
    }
    if (chord == 'ctrl+r') {
      return _historyCommand(EditorCommandIds.redo);
    }
    if (_mode == ModalEditingMode.insert) return _result(false);
    if (_isModified(chord)) {
      return _result(false);
    }
    if (_mode == ModalEditingMode.operatorPending) {
      return _handleOperator(chord);
    }
    if (_mode == ModalEditingMode.visual ||
        _mode == ModalEditingMode.visualLine) {
      return _handleVisual(chord);
    }
    return _handleNormal(chord);
  }

  ModalEditingResult _handleNormal(String chord) {
    if (_acceptCount(chord)) return _result(true);

    if (_prefix != null) {
      final prefix = _prefix;
      if (prefix == 'm' && chord.length == 1) {
        _prefix = null;
        _count = 0;
        return _result(
          true,
          commands: [ModalCommandInvocation(ModalCommandIds.setMark(chord))],
        );
      }
      if (prefix == "'" && chord.length == 1) {
        _prefix = null;
        _count = 0;
        return _result(
          true,
          commands: [ModalCommandInvocation(ModalCommandIds.gotoMark(chord))],
        );
      }
      if ((prefix == ']' || prefix == '[') && chord.length == 1) {
        _prefix = null;
        _count = 0;
        final forward = prefix == ']';
        final name = switch (chord) {
          'm' => forward ? 'nextFunction' : 'prevFunction',
          'o' => forward ? 'nextBlock' : 'prevBlock',
          'p' => forward ? 'nextParagraph' : 'prevParagraph',
          'd' => forward ? 'nextDiagnostic' : 'prevDiagnostic',
          _ => null,
        };
        return name == null
            ? _result(true)
            : _result(true, commands: [
                ModalCommandInvocation(ModalCommandIds.motion(name)),
              ]);
      }
      _prefix = null;
      if (prefix == 'g' && chord == 'g') {
        return _commands(EditorCommandIds.cursorDocumentStart);
      }
      _count = 0;
      return _result(true);
    }
    if (chord == 'g') {
      _prefix = chord;
      return _result(true);
    }
    if (chord == 'm' ||
        chord == "'" ||
        chord == ']' ||
        chord == '[' ||
        chord == 'z') {
      _prefix = chord;
      return _result(true);
    }
    if (chord == 'd' || chord == 'c' || chord == 'y') {
      _operator = chord;
      _operatorCount = _takeCount();
      _mode = ModalEditingMode.operatorPending;
      return _result(true);
    }

    final count = _takeCount();
    return switch (chord) {
      'i' => _enterInsert(),
      'a' => _enterInsert(
        commandId: EditorCommandIds.cursorRight,
        repeat: count,
      ),
      'I' => _enterInsert(commandId: EditorCommandIds.cursorLineStart),
      'A' => _enterInsert(commandId: EditorCommandIds.cursorLineEnd),
      'o' => _enterInsertWith([
        const ModalCommandInvocation(EditorCommandIds.cursorLineEnd),
        const ModalCommandInvocation(EditorCommandIds.insertLineBreak),
      ]),
      'O' => _enterInsertWith([
        const ModalCommandInvocation(EditorCommandIds.cursorLineStart),
        const ModalCommandInvocation(EditorCommandIds.insertLineBreak),
        const ModalCommandInvocation(EditorCommandIds.cursorUp),
      ]),
      'v' => _enterVisual(),
      'V' => _enterVisualLine(),
      'h' || 'left' => _commands(EditorCommandIds.cursorLeft, repeat: count),
      'j' || 'down' => _commands(EditorCommandIds.cursorDown, repeat: count),
      'k' || 'up' => _commands(EditorCommandIds.cursorUp, repeat: count),
      'l' || 'right' => _commands(EditorCommandIds.cursorRight, repeat: count),
      'w' || 'e' => _commands(EditorCommandIds.cursorWordRight, repeat: count),
      'b' => _commands(EditorCommandIds.cursorWordLeft, repeat: count),
      '0' || 'home' => _commands(EditorCommandIds.cursorLineStart),
      r'$' || 'end' => _commands(EditorCommandIds.cursorLineEnd),
      'G' => _commands(EditorCommandIds.cursorDocumentEnd),
      'x' || 'delete' => _commands(EditorCommandIds.deleteRight, repeat: count),
      'X' ||
      'backspace' => _commands(EditorCommandIds.deleteLeft, repeat: count),
      'D' => _commands(EditorCommandIds.deleteLineRight),
      'C' => _enterInsert(commandId: EditorCommandIds.deleteLineRight),
      'p' => _commands(ModalCommandIds.putAfter, repeat: count),
      'P' => _commands(ModalCommandIds.putBefore, repeat: count),
      'n' => _commands(EditorCommandIds.nextSearchMatch, repeat: count),
      'N' => _commands(EditorCommandIds.previousSearchMatch, repeat: count),
      'u' => _commands(EditorCommandIds.undo, repeat: count),
      'J' => _commands(EditorCommandIds.joinLines, repeat: count),
      '>' => _commands(EditorCommandIds.indentLines, repeat: count),
      '<' => _commands(EditorCommandIds.outdentLines, repeat: count),
      _ => _result(true),
    };
  }

  ModalEditingResult _handleVisual(String chord) {
    if (_acceptCount(chord)) return _result(true);
    if (_prefix == 'i' || _prefix == 'a') {
      final kind = _textObjectKind(_prefix!, chord);
      _prefix = null;
      if (kind == null) return _result(true);
      return _result(true, commands: [
        ModalCommandInvocation(
          ModalCommandIds.textObject('v', kind, _takeCount()),
        ),
      ]);
    }
    if (chord == 'i' || chord == 'a') {
      _prefix = chord;
      return _result(true);
    }
    if (_prefix == 'ms' || _prefix == 'mr') {
      final op = _prefix == 'ms' ? 'add' : 'replace';
      _prefix = null;
      _reset();
      if (chord.length != 1) return _result(true);
      return _result(true, commands: [
        ModalCommandInvocation(ModalCommandIds.surround(op, chord)),
        const ModalCommandInvocation(EditorCommandIds.clearSelection),
      ]);
    }
    if (_prefix == 'm') {
      _prefix = null;
      if (chord == 's' || chord == 'r') {
        _prefix = 'm$chord';
        return _result(true);
      }
      if (chord == 'd') {
        _reset();
        return _result(true, commands: [
          ModalCommandInvocation(ModalCommandIds.surround('delete', '')),
          const ModalCommandInvocation(EditorCommandIds.clearSelection),
        ]);
      }
      return _result(true);
    }
    if (chord == 'm') {
      _prefix = 'm';
      return _result(true);
    }
    if ((_prefix == ']' || _prefix == '[') && chord.length == 1) {
      final forward = _prefix == ']';
      _prefix = null;
      final name = switch (chord) {
        'm' => forward ? 'nextFunction' : 'prevFunction',
        'o' => forward ? 'nextBlock' : 'prevBlock',
        'p' => forward ? 'nextParagraph' : 'prevParagraph',
        'd' => forward ? 'nextDiagnostic' : 'prevDiagnostic',
        _ => null,
      };
      return name == null
          ? _result(true)
          : _result(true, commands: [
              ModalCommandInvocation(ModalCommandIds.motion(name)),
            ]);
    }
    if (chord == ']' || chord == '[') {
      _prefix = chord;
      return _result(true);
    }
    if (chord == 'v' || chord == 'V') {
      _reset();
      return _commands(EditorCommandIds.clearSelection);
    }

    final count = _takeCount();
    if (chord == 'd' || chord == 'x') {
      _reset();
      return _commands(EditorCommandIds.deleteRight);
    }
    if (chord == 'c') {
      _mode = ModalEditingMode.insert;
      return _commands(EditorCommandIds.deleteRight);
    }
    if (chord == 'y') {
      _reset();
      return _commands(ModalCommandIds.yankSelection);
    }
    if (chord == 'p') {
      _reset();
      return _commands(ModalCommandIds.putReplaceSelection, repeat: count);
    }
    if (chord == 'C') {
      return _commands(EditorCommandIds.addCursorBelow, repeat: count);
    }
    if (chord == 'A') {
      _mode = ModalEditingMode.insert;
      return _result(true, commands: [
        const ModalCommandInvocation(ModalCommandIds.collapseSelectionEnds),
      ]);
    }
    if (chord == 'I') {
      _mode = ModalEditingMode.insert;
      return _result(true, commands: [
        const ModalCommandInvocation(ModalCommandIds.collapseSelectionStarts),
      ]);
    }
    if (chord == '&' || chord == '_' || chord == ';' || chord == ',') {
      final commandId = switch (chord) {
        '&' => ModalCommandIds.alignSelections,
        '_' => ModalCommandIds.trimSelections,
        ';' => ModalCommandIds.collapseSelections,
        _ => ModalCommandIds.keepPrimarySelection,
      };
      return _result(true, commands: [ModalCommandInvocation(commandId)]);
    }

    final commandId = switch (chord) {
      'h' || 'left' => EditorCommandIds.selectLeft,
      'j' || 'down' => EditorCommandIds.selectDown,
      'k' || 'up' => EditorCommandIds.selectUp,
      'l' || 'right' => EditorCommandIds.selectRight,
      'w' || 'e' => EditorCommandIds.selectWordRight,
      'b' => EditorCommandIds.selectWordLeft,
      '0' || 'home' => EditorCommandIds.selectLineStart,
      r'$' || 'end' => EditorCommandIds.selectLineEnd,
      'G' => EditorCommandIds.selectDocumentEnd,
      'n' => EditorCommandIds.nextSearchMatch,
      'N' => EditorCommandIds.previousSearchMatch,
      _ => null,
    };
    if (commandId == null) return _result(true);

    return _result(
      true,
      commands: [
        for (var index = 0; index < count; index++)
          ModalCommandInvocation(commandId),
        if (_mode == ModalEditingMode.visualLine)
          const ModalCommandInvocation(EditorCommandIds.selectLine),
      ],
    );
  }

  ModalEditingResult _handleOperator(String chord) {
    if (_acceptCount(chord)) return _result(true);

    final activeOperator = _operator;
    // Surround: `ys<char>` adds around the word, `ds<char>` deletes
    // the surrounding pair, `cs<old><new>` changes it.
    if (_prefix != null && _prefix!.startsWith('surround:')) {
      final parts = _prefix!.split(':');
      final surOperator = parts[1];
      if (surOperator == 'c' && parts.length == 2) {
        _prefix = 'surround:c:$chord';
        return _result(true);
      }
      _prefix = null;
      _takeCount();
      _reset();
      final surOp = switch (surOperator) {
        'y' => 'add',
        'd' => 'delete',
        _ => 'replace',
      };
      final chars = surOperator == 'c' ? '${parts[2]}$chord' : chord;
      return _result(true, commands: [
        ModalCommandInvocation(ModalCommandIds.surround(surOp, chars)),
      ]);
    }
    if (_prefix == null && chord == 's') {
      _prefix = 'surround:$activeOperator';
      return _result(true);
    }
    // Text objects: `diw`, `ca"`, `yi{`, … — `i`/`a` arms the
    // object kind, the next key resolves it. Counts multiply like
    // other motions (2diw, d2iw).
    if (_prefix == 'i' || _prefix == 'a') {
      final kind = _textObjectKind(_prefix!, chord);
      final repeat = (_operatorCount * _takeCount()).clamp(
        1,
        _maximumCommandCount,
      );
      _reset(
        mode: activeOperator == 'c' && kind != null
            ? ModalEditingMode.insert
            : ModalEditingMode.normal,
      );
      if (kind == null) return _result(true);
      return _result(true, commands: [
        ModalCommandInvocation(
          ModalCommandIds.textObject(activeOperator!, kind, repeat),
        ),
      ]);
    }
    if (chord == 'i' || chord == 'a') {
      _prefix = chord;
      return _result(true);
    }

    final repeat = (_operatorCount * _takeCount()).clamp(
      1,
      _maximumCommandCount,
    );
    if (activeOperator == 'y') {
      final yankId = switch (chord) {
        'y' => ModalCommandIds.yankLine,
        'w' || 'e' => ModalCommandIds.yankWordRight,
        'b' => ModalCommandIds.yankWordLeft,
        '0' || 'home' => ModalCommandIds.yankLineLeft,
        r'$' || 'end' => ModalCommandIds.yankLineRight,
        _ => null,
      };
      _reset();
      return yankId == null ? _result(true) : _commands(yankId, repeat: repeat);
    }
    final commandId = switch (chord) {
      'd' when activeOperator == 'd' => EditorCommandIds.deleteLine,
      'c' when activeOperator == 'c' => EditorCommandIds.deleteLine,
      'w' || 'e' => EditorCommandIds.deleteWordRight,
      'b' => EditorCommandIds.deleteWordLeft,
      '0' || 'home' => EditorCommandIds.deleteLineLeft,
      r'$' || 'end' => EditorCommandIds.deleteLineRight,
      _ => null,
    };
    final enterInsert = activeOperator == 'c' && commandId != null;
    _reset(
      mode: enterInsert ? ModalEditingMode.insert : ModalEditingMode.normal,
    );
    return commandId == null
        ? _result(true)
        : _commands(commandId, repeat: repeat);
  }

  /// Resolves a text-object kind from its inner/outer prefix (`i`
  /// or `a`) and the object key, normalizing bracket aliases
  /// (`b` → `(`, `B` → `{`, closing brackets → their opener).
  /// Returns null for unsupported object keys.
  static String? _textObjectKind(String innerOuter, String chord) {
    final base = switch (chord) {
      'w' => 'w',
      's' => 's',
      'p' => 'p',
      't' => 't',
      '"' || "'" || '`' => chord,
      '(' || ')' || 'b' => '(',
      '[' || ']' => '[',
      '{' || '}' || 'B' => '{',
      _ => null,
    };
    return base == null ? null : '$innerOuter$base';
  }

  ModalEditingResult _enterInsert({String? commandId, int repeat = 1}) {
    _mode = ModalEditingMode.insert;
    return commandId == null
        ? _result(true)
        : _commands(commandId, repeat: repeat);
  }

  ModalEditingResult _enterInsertWith(List<ModalCommandInvocation> commands) {
    _mode = ModalEditingMode.insert;
    return _result(true, commands: commands);
  }

  ModalEditingResult _enterVisual() {
    _mode = ModalEditingMode.visual;
    return _result(true);
  }

  ModalEditingResult _enterVisualLine() {
    _mode = ModalEditingMode.visualLine;
    return _commands(EditorCommandIds.selectLine);
  }

  bool _acceptCount(String chord) {
    if (chord.length != 1) return false;
    final digit = int.tryParse(chord);
    if (digit == null || (digit == 0 && _count == 0)) return false;
    _count = ((_count * 10) + digit).clamp(0, _maximumCommandCount);
    return true;
  }

  int _takeCount() {
    final result = _count < 1 ? 1 : _count;
    _count = 0;
    return result;
  }

  bool _isModified(String chord) =>
      chord.startsWith('ctrl+') ||
      chord.startsWith('alt+') ||
      chord.startsWith('meta+') ||
      chord.startsWith('super+');

  ModalEditingResult _historyCommand(String commandId) {
    final clearSelection =
        _mode == ModalEditingMode.visual ||
        _mode == ModalEditingMode.visualLine;
    _reset(
      mode: _mode == ModalEditingMode.insert
          ? ModalEditingMode.insert
          : ModalEditingMode.normal,
    );
    return _result(
      true,
      commands: [
        ModalCommandInvocation(commandId),
        if (clearSelection)
          const ModalCommandInvocation(EditorCommandIds.clearSelection),
      ],
    );
  }

  ModalEditingResult _commands(String commandId, {int repeat = 1}) {
    final boundedRepeat = repeat.clamp(1, _maximumCommandCount);
    return _result(
      true,
      commands: [
        for (var index = 0; index < boundedRepeat; index++)
          ModalCommandInvocation(commandId),
      ],
    );
  }

  ModalEditingResult _result(
    bool handled, {
    List<ModalCommandInvocation> commands = const [],
  }) {
    return ModalEditingResult(
      handled: handled,
      mode: _mode,
      commands: List.unmodifiable(commands),
    );
  }

  void _reset({ModalEditingMode mode = ModalEditingMode.normal}) {
    _mode = mode;
    _prefix = null;
    _operator = null;
    _count = 0;
    _operatorCount = 1;
  }
}
