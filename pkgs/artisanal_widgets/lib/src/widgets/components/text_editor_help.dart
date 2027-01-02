part of 'text_editor.dart';

class _TextEditorHelpKeyMap extends KeyMap {
  _TextEditorHelpKeyMap(
    this.base, {
    this.saveBinding,
    this.searchBinding,
    this.gotoBinding,
    this.searchNextBinding,
    this.searchPreviousBinding,
    this.searchCloseBinding,
    this.nextDiagnosticBinding,
    this.previousDiagnosticBinding,
    this.gotoApplyBinding,
    this.gotoCloseBinding,
    this.searchActive = false,
    this.gotoActive = false,
    this.indentBinding,
    this.outdentBinding,
    this.joinLinesBinding,
    this.splitLineBinding,
    this.extraBindings = const [],
  }) {
    shortHelp = _buildShortHelp();
    fullHelp = _buildFullHelp();
  }

  final KeyMap base;
  final KeyBinding? saveBinding;
  final KeyBinding? searchBinding;
  final KeyBinding? gotoBinding;
  final KeyBinding? searchNextBinding;
  final KeyBinding? searchPreviousBinding;
  final KeyBinding? searchCloseBinding;
  final KeyBinding? nextDiagnosticBinding;
  final KeyBinding? previousDiagnosticBinding;
  final KeyBinding? gotoApplyBinding;
  final KeyBinding? gotoCloseBinding;
  final bool searchActive;
  final bool gotoActive;
  final KeyBinding? indentBinding;
  final KeyBinding? outdentBinding;
  final KeyBinding? joinLinesBinding;
  final KeyBinding? splitLineBinding;
  final List<KeyBinding> extraBindings;

  List<KeyBinding> _buildShortHelp() {
    if (base is! TextAreaKeyMap) {
      final bindings = base.shortHelp;
      return [
        ?saveBinding,
        ?searchBinding,
        ?gotoBinding,
        if (searchActive && searchNextBinding != null) searchNextBinding!,
        if (searchActive && searchPreviousBinding != null)
          searchPreviousBinding!,
        if (searchActive && searchCloseBinding != null) searchCloseBinding!,
        ?nextDiagnosticBinding,
        ?previousDiagnosticBinding,
        if (gotoActive && gotoApplyBinding != null) gotoApplyBinding!,
        if (gotoActive && gotoCloseBinding != null) gotoCloseBinding!,
        ?indentBinding,
        ?outdentBinding,
        ?joinLinesBinding,
        ?splitLineBinding,
        ...extraBindings,
        ...bindings,
      ];
    }

    final textAreaKeyMap = base as TextAreaKeyMap;
    return [
      ?saveBinding,
      ?searchBinding,
      ?gotoBinding,
      if (searchActive && searchNextBinding != null) searchNextBinding!,
      if (searchActive && searchPreviousBinding != null) searchPreviousBinding!,
      if (searchActive && searchCloseBinding != null) searchCloseBinding!,
      ?nextDiagnosticBinding,
      ?previousDiagnosticBinding,
      if (gotoActive && gotoApplyBinding != null) gotoApplyBinding!,
      if (gotoActive && gotoCloseBinding != null) gotoCloseBinding!,
      ?indentBinding,
      ?outdentBinding,
      ?joinLinesBinding,
      ?splitLineBinding,
      ...extraBindings,
      textAreaKeyMap.selectAll,
      textAreaKeyMap.selectLine,
      textAreaKeyMap.undo,
      textAreaKeyMap.redo,
      textAreaKeyMap.insertNewline,
      textAreaKeyMap.wordBackward,
      textAreaKeyMap.wordForward,
      textAreaKeyMap.linePrevious,
      textAreaKeyMap.lineNext,
    ];
  }

  List<List<KeyBinding>> _buildFullHelp() {
    final groups = [...base.fullHelp];
    final editorBindings = <KeyBinding>[
      ?saveBinding,
      ?searchBinding,
      ?gotoBinding,
      if (searchActive && searchNextBinding != null) searchNextBinding!,
      if (searchActive && searchPreviousBinding != null) searchPreviousBinding!,
      if (searchActive && searchCloseBinding != null) searchCloseBinding!,
      ?nextDiagnosticBinding,
      ?previousDiagnosticBinding,
      if (gotoActive && gotoApplyBinding != null) gotoApplyBinding!,
      if (gotoActive && gotoCloseBinding != null) gotoCloseBinding!,
      ?indentBinding,
      ?outdentBinding,
      ?joinLinesBinding,
      ?splitLineBinding,
      ...extraBindings,
    ];
    if (editorBindings.isNotEmpty) {
      groups.insert(0, editorBindings);
    }
    return groups;
  }
}
