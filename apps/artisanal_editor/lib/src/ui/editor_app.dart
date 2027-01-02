import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:artisanal/editor_core.dart'
    show
        EditorCommandDispatchResult,
        EditorCommandIds,
        TextDiagnosticRange,
        TextDiagnosticSeverity,
        TextDocument,
        TextPosition,
        TextSearchQuery,
        TextLineDecoration,
        TextDecorationRange,
        TextSelectionRange,
        TextSelectionSet,
        textSearchMatchDecorationKey;
import 'package:artisanal/bubbles.dart'
    show
        TextAreaCompletionErrorMsg,
        TextAreaCompletionMsg,
        TreeItem,
        TreeModel,
        TreeRow;
import 'package:artisanal/runtime.dart' as runtime;
import 'package:artisanal/style.dart'
    show
        Arrows,
        BlockShades,
        Border,
        Circles,
        DotChars,
        EllipsisChars,
        PanelBoxChars,
        StatusChars,
        Triangles;
import 'package:artisanal/terminal.dart' show Key, KeyType;
import 'package:artisanal/tui.dart' show CommandPaletteItem;
import 'package:artisanal_widgets/app.dart' as app;
import 'package:artisanal_widgets/editors.dart' as editors;
import 'package:artisanal_widgets/widgets.dart' as w;
import 'package:artisanal_pty/widgets.dart' as pty_widgets;
import 'package:path/path.dart' as p;
import 'package:pty2/pty2.dart' show PseudoTerminal;

import '../git/editor_git_service.dart';
import '../debug/editor_debug_service.dart';
import '../settings/editor_settings.dart';
import '../syntax/tree_sitter_navigation.dart';
import '../lsp/editor_language_service.dart';
import '../modal/modal_editing.dart' show ModalCommandIds, ModalEditingMode;
import '../navigation/editor_router.dart';
import '../navigation/editor_shortcuts.dart';
import '../workspace/editor_file_repository.dart';
import '../workspace/editor_workspace.dart';
import 'package:artisanal_widgets/themes.dart' show PresetThemes;

Future<void> runEditorApp(EditorWorkspace workspace) {
  final hub = runtime.KeymapHub();
  return app.runWidgetApp(
    app.ArtisanalApp(
      title: 'Artisanal Editor',
      home: EditorScreen(workspace: workspace, hub: hub),
      theme: PresetThemes.ayu(),
    ),
    options: [
      .filter(_editorInputFilter),
      .sendSuspendSignal(false),
      .intercept(hub),
    ],
  );
}

runtime.Msg? _editorInputFilter(runtime.Model _, runtime.Msg message) {
  return remapEditorInput(message);
}

/// Reclaims the runtime suspend message as the editor's `Ctrl+Z` key.
runtime.Msg remapEditorInput(runtime.Msg message) {
  if (message is runtime.SuspendMsg) {
    return const runtime.KeyMsg(Key(KeyType.runes, runes: [0x7a], ctrl: true));
  }
  return message;
}

final class _BufferOpened extends runtime.Msg {
  _BufferOpened(this.buffer);

  final EditorBuffer buffer;
}

final class _Saved extends runtime.Msg {
  _Saved(this.path);

  final String path;
}

final class _SavedAndClosed extends runtime.Msg {
  _SavedAndClosed(this.buffer);

  final EditorBuffer buffer;
}

enum _DirtyCloseAction { save, discard }

final class _DirtyCloseResolved extends runtime.Msg {
  _DirtyCloseResolved(this.buffer, this.action);

  final EditorBuffer buffer;
  final _DirtyCloseAction? action;
}

enum _QuitAction { saveAll, discardAll }

final class _QuitResolved extends runtime.Msg {
  const _QuitResolved(this.action);

  final _QuitAction? action;
}

final class _QuitAfterSave extends runtime.Msg {
  const _QuitAfterSave();
}

/// `:wq` saved [buffer]: close it when other buffers remain,
/// otherwise quit the app.
final class _ExWqDone extends runtime.Msg {
  _ExWqDone(this.buffer);

  final EditorBuffer buffer;
}

final class _DebugStarted extends runtime.Msg {
  _DebugStarted(this.service);

  final EditorDebugService service;
}

final class _DebugFailed extends runtime.Msg {
  _DebugFailed(this.error);

  final Object error;
}

final class _DebugSessionEventMsg extends runtime.Msg {
  _DebugSessionEventMsg(this.event);

  final DebugSessionEvent event;
}

/// Fetched stopped-state snapshot: thread, stack frames, and the
/// top frame's local variables.
final class _DebugStoppedData extends runtime.Msg {
  const _DebugStoppedData({
    required this.threadId,
    required this.reason,
    required this.frames,
    required this.variables,
    this.watchValues = const {},
    this.threads = const [],
    this.activeFrameId,
  });

  final int? threadId;
  final String? reason;
  final List<DebugStackFrame> frames;
  final List<DebugVariable> variables;
  final Map<String, String> watchValues;
  final List<DebugThread> threads;
  final int? activeFrameId;
}

final class _DebugExceptionsToggled extends runtime.Msg {
  const _DebugExceptionsToggled(this.enabled);

  final bool enabled;
}

final class _DebugRestartFallback extends runtime.Msg {
  _DebugRestartFallback(this.service);

  final EditorDebugService service;
}

final class _DebugRestarted extends runtime.Msg {
  const _DebugRestarted();
}

final class _DebugVarsExpanded extends runtime.Msg {
  _DebugVarsExpanded(this.reference, this.variables);

  final int reference;
  final List<DebugVariable> variables;
}

final class _HighlightIdle extends runtime.Msg {
  _HighlightIdle(this.buffer, this.offset, this.generation);

  final EditorBuffer buffer;
  final int offset;
  final int generation;
}

final class _HighlightLoaded extends runtime.Msg {
  _HighlightLoaded(this.buffer, this.offset, this.ranges);

  final EditorBuffer buffer;
  final int offset;
  final List<TextDecorationRange> ranges;
}

final class _MotionTarget extends runtime.Msg {
  _MotionTarget(this.buffer, this.offset);

  final EditorBuffer buffer;
  final int offset;
}

final class _SyntaxInfoLoaded extends runtime.Msg {
  _SyntaxInfoLoaded(this.info);

  final String info;
}

final class _TsSubstituteDone extends runtime.Msg {
  _TsSubstituteDone(this.buffer, this.ranges, this.replacement, this.kind);

  final EditorBuffer buffer;
  final List<TreeSitterNodeRange> ranges;
  final String replacement;
  final String kind;
}

final class _SyntaxNodeSelected extends runtime.Msg {
  _SyntaxNodeSelected(this.buffer, this.range);

  final EditorBuffer buffer;
  final TreeSitterNodeRange range;
}

final class _SyntaxNavFailed extends runtime.Msg {
  const _SyntaxNavFailed();
}

final class _MacroReplayStart extends runtime.Msg {
  _MacroReplayStart(this.name);

  final String name;
}

final class _MouseHoverIdle extends runtime.Msg {
  _MouseHoverIdle(this.buffer, this.line, this.column, this.generation);

  final EditorBuffer buffer;
  final int line;
  final int column;
  final int generation;
}

final class _DebugWatchesUpdated extends runtime.Msg {
  const _DebugWatchesUpdated(this.values);

  final Map<String, String> values;
}

final class _JumpedLocation extends runtime.Msg {
  _JumpedLocation(this.buffer, this.line, this.column);

  final EditorBuffer buffer;
  final int line;
  final int column;
}

final class _DebugJumped extends runtime.Msg {
  _DebugJumped(this.buffer, this.line, this.column);

  final EditorBuffer buffer;
  final int line;
  final int column;
}

final class _DebugStepped extends runtime.Msg {
  const _DebugStepped();
}

final class _DebugBreakpointsSynced extends runtime.Msg {
  const _DebugBreakpointsSynced();
}

final class _DebugSessionEnded extends runtime.Msg {
  const _DebugSessionEnded();
}

final class _ShellFilterResult extends runtime.Msg {
  _ShellFilterResult(
    this.buffer,
    this.startLine,
    this.endLine,
    this.output,
    this.exitCode,
  );

  final EditorBuffer buffer;
  final int startLine;
  final int endLine;
  final String output;
  final int exitCode;
}

final class _GitDiffLoaded extends runtime.Msg {
  _GitDiffLoaded(this.path, this.diff);

  final String path;
  final String diff;
}

final class _GitStatusLoaded extends runtime.Msg {
  _GitStatusLoaded(this.status, {this.activity});

  final EditorGitStatus status;
  final String? activity;
}

final class _GitStatusFailed extends runtime.Msg {
  _GitStatusFailed(this.error);

  final Object error;
}

final class _EditorFailure extends runtime.Msg {
  _EditorFailure(this.error);

  final Object error;
}

final class _WorkspaceChanged extends runtime.Msg {
  _WorkspaceChanged(this.event);

  final EditorWorkspaceEvent event;
}

/// A definition jump resolved: [buffer] is null when no definition
/// was found (distinguished from an open failure, which uses
/// [_EditorFailure]).
/// Asks the shell to focus the workspace-search field next cycle
/// (focusing synchronously from `_showSearch` would be denied by the
/// navigator focus trap because the field has not registered yet).
final class _SearchFocusRequest extends runtime.Msg {
  const _SearchFocusRequest();
}

/// Focuses the editor pane next cycle (with retries): after a
/// buffer switch the new pane's focus node may not be registered
/// yet when the open completes, so a synchronous request is lost
/// and keyboard input stays gated out.
final class _EditorFocusRequest extends runtime.Msg {
  const _EditorFocusRequest([this.attempts = 0]);

  final int attempts;
}

final class _ExFocusRequest extends runtime.Msg {
  const _ExFocusRequest([this.attempts = 0]);

  final int attempts;
}

/// A `:split <path>` / `:vsplit <path>` open completed: split the
/// focused pane and show [buffer] in the new leaf.
final class _SplitOpened extends runtime.Msg {
  _SplitOpened(this.buffer, {required this.sideBySide, this.restorePath});

  final EditorBuffer buffer;
  final bool sideBySide;

  /// Buffer path the previously focused pane showed before the
  /// open retargeted the workspace-active buffer (and with it the
  /// focused pane, via the build-time sync). Restored onto that
  /// pane so the split shows old | new, not new | new.
  final String? restorePath;
}

/// One node of the recursive editor split tree. A leaf shows one
/// buffer; a branch arranges two subtrees side by side
/// ([_SplitBranch.sideBySide]) or stacked.
sealed class _SplitNode {
  _SplitNode(this.id);

  final String id;
}

final class _SplitLeaf extends _SplitNode {
  _SplitLeaf(super.id, {this.bufferPath});

  /// Workspace path shown in this leaf; null resolves to the
  /// workspace-active buffer at build time.
  String? bufferPath;
}

final class _SplitBranch extends _SplitNode {
  _SplitBranch(
    super.id, {
    required this.sideBySide,
    required this.first,
    required this.second,
  });

  final bool sideBySide;
  _SplitNode first;
  _SplitNode second;

  /// First child's extent in cells; null means half the available
  /// extent along [sideBySide]'s axis.
  int? firstExtent;
}

final class _FilePromptFocusRequest extends runtime.Msg {
  const _FilePromptFocusRequest([this.attempts = 0]);

  final int attempts;
}

final class _FileRenamed extends runtime.Msg {
  _FileRenamed(this.buffer, this.oldPath, {this.message});

  final EditorBuffer buffer;
  final String oldPath;

  /// Overrides the default 'Renamed to …' activity text.
  final String? message;
}

final class _FileDeleted extends runtime.Msg {
  _FileDeleted(this.buffer);

  final EditorBuffer buffer;
}

final class _BufferSearchFocusRequest extends runtime.Msg {
  const _BufferSearchFocusRequest();
}

final class _RenameFocusRequest extends runtime.Msg {
  const _RenameFocusRequest([this.attempts = 0]);

  final int attempts;
}

final class _RenameApplied extends runtime.Msg {
  _RenameApplied(this.appliedEdits, this.skippedFileOps);

  final int appliedEdits;
  final int skippedFileOps;
}

final class _DocumentSymbolsLoaded extends runtime.Msg {
  _DocumentSymbolsLoaded(this.symbols);

  final List<EditorSearchMatch> symbols;
}

final class _ReferencesLoaded extends runtime.Msg {
  _ReferencesLoaded(this.references);

  final List<EditorSearchMatch> references;
}

final class _DocumentFormatted extends runtime.Msg {
  _DocumentFormatted(this.appliedEdits);

  final int appliedEdits;
}

final class _SignatureHelpLoaded extends runtime.Msg {
  _SignatureHelpLoaded(this.help, this.generation);

  final EditorLanguageSignatureHelp? help;
  final int generation;
}

final class _CodeActionsLoaded extends runtime.Msg {
  _CodeActionsLoaded(this.actions);

  final List<EditorLanguageCodeAction> actions;
}

final class _CodeActionApplied extends runtime.Msg {
  _CodeActionApplied(this.appliedEdits, this.skippedFileOps);

  final int appliedEdits;
  final int skippedFileOps;
}

final class _DefinitionOpened extends runtime.Msg {
  _DefinitionOpened(this.buffer, this.offset);

  final EditorBuffer? buffer;
  final int offset;
}

/// Call-hierarchy results flattened for the search/results panel.
final class _CallHierarchyShown extends runtime.Msg {
  _CallHierarchyShown(this.matches, this.direction);

  final List<EditorSearchMatch> matches;
  final EditorCallHierarchyDirection direction;
}

final class _HoverLoaded extends runtime.Msg {
  _HoverLoaded({
    required this.path,
    required this.cursorOffset,
    required this.hover,
  });

  final String path;
  final int cursorOffset;
  final EditorLanguageHover? hover;
}

enum _FilePromptMode {
  create,
  rename,
  commit,
  conditionalBreakpoint,
  logPoint,
  watch,
  selectRegex,
  splitRegex,
  macroRecord,
  macroReplay,
  tsSubstitute,
}

enum _DeleteFileAction { delete }

enum _PaletteAction {
  save,
  newFile,
  renameFile,
  deleteFile,
  saveAndClose,
  close,
  nextBuffer,
  previousBuffer,
  undo,
  redo,
  nextProblem,
  previousProblem,
  hover,
  goToDefinition,
  goToDeclaration,
  goToTypeDefinition,
  goToImplementation,
  callHierarchyIncoming,
  callHierarchyOutgoing,
  toggleFold,
  foldAll,
  unfoldAll,
  codeActions,
  findReferences,
  formatDocument,
  renameSymbol,
  documentSymbols,
  problemsPanel,
  outputPanel,
  gitPanel,
  gitRefresh,
  gitStageAll,
  gitCommit,
  openSettings,
  runCurrentFile,
  debugStart,
  debugStop,
  debugStepOver,
  debugStepIn,
  debugStepOut,
  toggleBreakpoint,
  conditionalBreakpoint,
  logPoint,
  addWatch,
  jumpBack,
  jumpForward,
  recordMacro,
  replayMacro,
  toggleExceptions,
  restartDebugging,
  inspectSyntaxNode,
  syntaxSubtree,
  tsSubstitute,
  newTerminal,
  closeTerminal,
  toggleExplorer,
  togglePanel,
  toggleTerminal,
  searchWorkspace,
  toggleMarkdownPreview,
  splitRight,
  splitDown,
  closePane,
  onlyPane,
  nextPane,
  previousPane,
}

final class _OpenFileAction {
  const _OpenFileAction(this.file);

  final EditorFileEntry file;
}

final class _JumpAction {
  const _JumpAction(this.index);

  final int index;
}

final class _MarkAction {
  const _MarkAction(this.name);

  final String name;
}

final class _ProblemAction {
  const _ProblemAction(this.buffer, this.diagnostic);

  final EditorBuffer buffer;
  final TextDiagnosticRange diagnostic;
}

final class _InlineDiagnosticShown extends runtime.Msg {
  const _InlineDiagnosticShown();
}

final class _InlineDiagnostic {
  const _InlineDiagnostic({
    required this.path,
    required this.diagnostic,
    required this.line,
    required this.column,
  });

  final String path;
  final TextDiagnosticRange diagnostic;

  /// Zero-based document line of the diagnostic start.
  final int line;

  /// Zero-based grapheme column of the diagnostic start.
  final int column;
}

final class _EditorTerminalSession {
  const _EditorTerminalSession({required this.id, required this.pty});

  final int id;
  final PseudoTerminal pty;

  String get label => 'Terminal $id';
  String get focusId => 'terminal:$id';
}

/// Starts an integrated terminal rooted at [workingDirectory].
typedef EditorTerminalStarter = PseudoTerminal Function(
  String workingDirectory,
);

class EditorScreen extends w.StatefulWidget {
  EditorScreen({
    required this.workspace,
    this.terminalStarter = _startWorkspaceTerminal,
    this.hub,
    super.key,
  });

  final EditorWorkspace workspace;

  /// Surface-first keymap hub hosting the editor's shortcut surfaces.
  ///
  /// Production runs install the same hub as the program interceptor
  /// (see [runEditorApp]); hosts that pump the screen without a
  /// program (tests) still get scoped surfaces and fall back to raw
  /// key resolution in [_EditorScreenState.handleIntercept].
  final runtime.KeymapHub? hub;

  /// Creates the shell process when the terminal panel is first opened.
  final EditorTerminalStarter terminalStarter;

  @override
  w.State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends w.State<EditorScreen> {
  final w.FocusController _focus = w.FocusController();
  final Map<String, _EditorScrollController> _editorScrollControllers = {};
  final Set<String> _hiddenMarkdownPreviews = {};
  final List<_EditorTerminalSession> _terminals = [];
  final Set<PseudoTerminal> _ownedTerminals = {};
  late TreeModel<EditorFileEntry?> _fileTree;
  Object? _terminalFailure;
  int _nextTerminalId = 1;
  int? _explorerWidth;
  int _bottomPanelHeight = 10;
  String _activity = 'Ready';
  EditorLanguageHover? _hover;
  String? _syntaxInfo;
  EditorBuffer? _hoverBuffer;

  /// Offset the current hover popup is anchored to.
  int? _hoverOffset;

  /// Memoized status-line subtree, keyed by every value it
  /// renders. Rebuilding it on unrelated state changes repainted
  /// the whole status row (visible flash on clicks).
  String? _statusLineCacheKey;
  w.Widget? _statusLineCacheWidget;

  /// Fallback listenable for the status line when no buffer is
  /// open (never notified; buffer-open rebuilds re-subscribe).
  final w.ValueNotifier<int> _statusFallback = w.ValueNotifier<int>(0);

  /// Memoized markdown preview subtree: rebuilding + laying out
  /// the full rendered document on every keystroke dominated
  /// frame time while the preview was open (see trace analysis:
  /// 93x66 preview column layout on every Down-arrow frame).
  /// Returning the identical widget instance lets the element
  /// tree skip the subtree when nothing it depends on changed.
  String? _markdownPreviewCachePath;
  String? _markdownPreviewCacheText;
  int _markdownPreviewCacheWidth = -1;
  String? _markdownPreviewCacheTheme;
  w.Widget? _markdownPreviewCacheWidget;
  int _hoverGeneration = 0;
  Future<TreeSitterNavigator>? _navigatorFuture;
  int _highlightGeneration = 0;
  final List<({String path, int line, int column})> _jumplist = [];
  int _jumpIndex = -1;
  final Map<String, ({String path, int line, int column})> _marks = {};
  String? _messageOverride;
  final Map<String, List<Key>> _macros = {};
  String? _macroRecording;
  bool _macroNamePending = false;
  bool _macroReplayPending = false;
  bool _replayingMacro = false;
  int? _highlightOffset;
  int? _mouseHoverOffset;
  List<EditorLanguageCodeAction>? _codeActions;
  int _codeActionIndex = 0;
  List<EditorSearchMatch>? _references;
  int _referenceIndex = 0;
  List<EditorSearchMatch>? _documentSymbols;
  int _documentSymbolIndex = 0;
  EditorLanguageSignatureHelp? _signatureHelp;
  int _signatureGeneration = 0;
  int _signatureDocOffset = 0;
  bool _renameOpen = false;
  final editors.TextEditingController _renameController =
      editors.TextEditingController();
  bool _bufferSearchOpen = false;
  final editors.TextEditingController _bufferSearchController =
      editors.TextEditingController();
  bool _filePromptOpen = false;
  _FilePromptMode _filePromptMode = _FilePromptMode.create;
  final editors.TextEditingController _filePromptController =
      editors.TextEditingController();
  bool _exPromptOpen = false;
  bool _settingsOpen = false;
  int _settingsIndex = 0;
  bool _windowCommandPending = false;
  EditorSettings _settings = const EditorSettings();
  EditorDebugService? _debugService;
  bool _debugStarting = false;
  final Map<String, Set<int>> _breakpoints = {};
  final Map<String, String> _bpConditions = {};
  final Map<String, String> _bpLogMessages = {};
  final List<String> _watches = [];
  Map<String, String> _watchValues = {};
  final Map<int, List<DebugVariable>> _debugVarChildren = {};
  final Set<int> _expandedVarRefs = {};
  String? _debugError;
  int? _debugThreadId;
  String? _debugStopReason;
  List<DebugStackFrame> _debugFrames = const [];
  List<DebugThread> _debugThreads = const [];
  int? _debugFrameId;

  /// Depth index of the active frame. Frame ids from the Dart
  /// adapter are not stable across stackTrace calls, so the
  /// selection is tracked by depth instead.
  int _debugFrameIndex = 0;
  bool _debugExceptionsEnabled = false;
  List<DebugVariable> _debugVariables = const [];
  final List<String> _debugOutput = [];
  EditorGitStatus? _gitStatus;
  String? _gitDiffPath;
  String? _gitDiffText;
  String? _gitError;
  bool _gitLoading = false;
  _SplitNode _splitRoot = _SplitLeaf('leaf-0');
  String _focusedSplitId = 'leaf-0';
  Set<String>? _pushedVisiblePaths;
  int _splitSequence = 1; // 0 is taken by the initial leaf-0
  final Map<String, int> _splitAvailable = {};
  final editors.TextEditingController _exPromptController =
      editors.TextEditingController();
  _InlineDiagnostic? _inlineDiagnostic;
  EditorBuffer? _closingDirtyBuffer;
  bool _quitConfirmationOpen = false;
  bool _lastTerminalFocus = false;
  final editors.TextEditingController _searchController =
      editors.TextEditingController();
  List<EditorSearchMatch> _searchResults = const [];
  String _searchQuery = '';
  int _searchGeneration = 0;
  int _searchSelection = 0;

  /// Navigator 2.0 delegate: the single source of truth for palette,
  /// explorer, and bottom-panel visibility (see [EditorRouteConfig]).
  late final EditorRouterDelegate _router = EditorRouterDelegate(
    workbenchBuilder: _buildWorkbench,
  );

  late final runtime.KeymapHub _hub = widget.hub ?? runtime.KeymapHub();

  EditorRouteConfig get _config => _router.currentConfiguration;
  bool get _paletteOpen => _config.paletteOpen;
  bool get _explorerVisible => _config.explorerVisible;
  bool get _panelVisible => _config.panelVisible;
  int get _panelIndex => _config.panelIndex;

  void _updateConfig(EditorRouteConfig config) {
    _router.updateConfiguration(config);
  }

  bool get _dialogOpen => _closingDirtyBuffer != null || _quitConfirmationOpen;

  /// Bindings live on the app surface right now: none while a modal
  /// dialog owns the keyboard, palette-toggle only while the palette
  /// is open (it owns all other keys), otherwise the full chrome set.
  /// The hub surface and the raw-key fallback share this gating.
  List<runtime.ShortcutBinding> get _activeAppBindings {
    if (_dialogOpen) return const [];
    if (_paletteOpen) {
      return [
        runtime.ShortcutBinding(
          id: EditorActionIds.paletteToggle,
          keys: ['ctrl+p'],
          description: 'command palette',
          group: 'Editor',
        ),
      ];
    }
    return editorAppBindings;
  }

  /// Executes one chrome action by id (hub action or fallback).
  runtime.Cmd _executeAction(String id) {
    if (_dialogOpen) return runtime.Cmd.none();
    return switch (id) {
      EditorActionIds.paletteToggle => _openPalette(),
      EditorActionIds.explorerToggle => _toggleExplorer(),
      EditorActionIds.panelToggle => _togglePanel(),
      EditorActionIds.terminalToggle => _toggleTerminal(),
      EditorActionIds.markdownPreviewToggle => _toggleMarkdownPreview(),
      EditorActionIds.fileSave => _save(),
      EditorActionIds.bufferClose => _closeActive(),
      EditorActionIds.bufferNext => _activateBuffer(backwards: false),
      EditorActionIds.bufferPrevious => _activateBuffer(backwards: true),
      EditorActionIds.problemNext => _selectProblem(backwards: false),
      EditorActionIds.problemPrevious => _selectProblem(backwards: true),
      EditorActionIds.appQuit => _requestQuit(),
      EditorActionIds.searchWorkspace => _showSearch(),
      EditorActionIds.codeActions => _requestCodeActions(),
      EditorActionIds.findReferences => _requestReferences(),
      EditorActionIds.formatDocument => _formatDocument(),
      EditorActionIds.renameSymbol => _startRename(),
      EditorActionIds.documentSymbols => _requestDocumentSymbols(),
      EditorActionIds.terminalClose => _closeTerminal(),
      EditorActionIds.debugStartContinue => _debugStartContinue(),
      EditorActionIds.debugStop => _stopDebugging(),
      EditorActionIds.debugStepOver => _debugStep('next'),
      EditorActionIds.debugStepIn => _debugStep('stepIn'),
      EditorActionIds.debugStepOut => _debugStep('stepOut'),
      EditorActionIds.toggleBreakpoint => _toggleBreakpoint(),
      EditorActionIds.jumpBack => _jumpBy(-1),
      EditorActionIds.jumpForward => _jumpBy(1),
      _ => runtime.Cmd.none(),
    };
  }

  final Map<String, String> _palettePreviewCache = {};

  String _previewTextFor(String path) {
    final cached = _palettePreviewCache[path];
    if (cached != null) return cached;
    final buffer = _bufferForCanonicalPath(path);
    final String text;
    if (buffer != null) {
      text = buffer.controller.text;
    } else {
      try {
        text = File(path).readAsStringSync();
      } catch (_) {
        return '';
      }
    }
    _palettePreviewCache[path] = text;
    return text;
  }

  w.Widget? _palettePreview(CommandPaletteItem item) {
    final payload = item.payload;
    final (String path, int line)? target = switch (payload) {
      _OpenFileAction(:final file) => (file.path, 1),
      _JumpAction(:final index) =>
        (index >= 0 && index < _jumplist.length)
            ? (_jumplist[index].path, _jumplist[index].line)
            : null,
      _MarkAction(:final name) =>
        _marks[name] == null ? null : (_marks[name]!.path, _marks[name]!.line),
      _ => null,
    };
    if (target == null) return null;
    final (path, line) = target;
    final text = _previewTextFor(path);
    if (text.isEmpty) return null;
    final lines = text.split('\n');
    final start = (line - 3).clamp(0, lines.length - 1);
    final slice = lines.skip(start).take(18);
    final theme = w.ThemeScope.of(context);
    return w.Column(
      gap: 0,
      crossAxisAlignment: w.CrossAxisAlignment.stretch,
      children: [
        w.Text(p.basename(path), style: theme.titleSmall),
        for (final (index, sliceLine) in slice.indexed)
          w.Text(
            start + index + 1 == line ? '${Triangles.right} $sliceLine' : '  $sliceLine',
            style: theme.bodySmall,
            softWrap: false,
            overflow: w.TextOverflow.ellipsis,
          ),
      ],
    );
  }

  runtime.Cmd _jumpToIndex(int index) {
    if (index < 0 || index >= _jumplist.length) return runtime.Cmd.none();
    _jumpIndex = index;
    final entry = _jumplist[index];
    return _jumpToLocation(
      entry.path,
      entry.line,
      entry.column,
      pushCurrent: false,
    );
  }

  runtime.Cmd _gotoMark(String name) {
    final mark = _marks[name];
    if (mark == null) {
      setState(() => _activity = 'Mark not set: $name');
      return runtime.Cmd.none();
    }
    return _jumpToLocation(mark.path, mark.line, mark.column);
  }

  runtime.Cmd _openPalette() {
    _palettePreviewCache.clear();
    _updateConfig(_config.copyWith(paletteOpen: true));
    setState(() {
      _hover = null;
      _activity = 'COMMAND PALETTE';
    });
    return runtime.Cmd.none();
  }

  EditorWorkspace get _workspace => widget.workspace;
  EditorBuffer? get _buffer => _workspace.activeBuffer;
  bool get _terminalPanelSelected => _config.terminalSelected;
  bool get _terminalHasFocus =>
      _focus.focusedId?.startsWith('terminal:') ?? false;
  _EditorTerminalSession? get _activeTerminal {
    final index = _config.terminalIndex;
    return index >= 0 && index < _terminals.length ? _terminals[index] : null;
  }

  /// Dismisses the inline diagnostic detail, removing its virtual
  /// lines from the owning buffer's model. Virtual lines scroll
  /// with the document, so no scroll-time dismissal is needed.
  void _dismissInlineDiagnostic() {
    final inline = _inlineDiagnostic;
    if (inline == null) return;
    _inlineDiagnostic = null;
    for (final buffer in _workspace.openBuffers) {
      if (buffer.file.path == inline.path) {
        buffer.controller.clearVirtualLines(inline.line);
        break;
      }
    }
  }

  void _onFocusChanged() {
    // Mount/unmount the terminal shortcut surface with terminal focus.
    if (!mounted) return;
    final terminalFocus = _terminalHasFocus;
    if (terminalFocus == _lastTerminalFocus) return;
    _lastTerminalFocus = terminalFocus;
    setState(() {});
  }

  void _trackPty(PseudoTerminal pty) {
    _ownedTerminals.add(pty);
    unawaited(
      pty.exitCode.then<void>(
        (_) => _ownedTerminals.remove(pty),
        onError: (Object _, StackTrace _) => _ownedTerminals.remove(pty),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _settings = EditorSettings.load(EditorSettings.pathFor(_workspace.root));
    _workspace.inlayHintsEnabled = _settings.showInlayHints;
    _fileTree = TreeModel(items: _buildFileTree(_workspace.files));
    _lastTerminalFocus = _terminalHasFocus;
    _focus.addListener(_onFocusChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disableAnimations = w.MediaQuery.disableAnimationsOf(context);
    for (final controller in _editorScrollControllers.values) {
      controller.disableAnimations = disableAnimations;
    }
  }

  @override
  runtime.Cmd? handleInit() {
    return runtime.Cmd.listen<EditorWorkspaceEvent>(
      _workspace.events,
      onData: _WorkspaceChanged.new,
    );
  }

  @override
  void dispose() {
    _statusFallback.dispose();
    _focus.removeListener(_onFocusChanged);
    _searchController.dispose();
    _renameController.dispose();
    _bufferSearchController.dispose();
    _filePromptController.dispose();
    _exPromptController.dispose();
    for (final pty in List<PseudoTerminal>.of(_ownedTerminals)) {
      unawaited(_stopPty(pty));
    }
    _ownedTerminals.clear();
    _terminals.clear();
    for (final controller in _editorScrollControllers.values) {
      controller.dispose();
    }
    _editorScrollControllers.clear();
    _workspace.dispose();
    super.dispose();
  }

  @override
  runtime.Cmd? handleIntercept(runtime.Msg message) {
    if (_closingDirtyBuffer != null || _quitConfirmationOpen) return null;
    if (message is runtime.InterruptMsg) return _requestQuit();
    if (message is! runtime.KeyMsg) return null;
    if (_paletteOpen) return null;

    final key = message.key;
    if (_focus.isFocused('workspace-search', searchPath: true) &&
        key.type == KeyType.escape) {
      _focus.requestFocus('editor');
      return runtime.Cmd.none();
    }
    if (_focus.isFocused('workspace-search', searchPath: true)) {
      // The search field owns the keyboard (like the palette field);
      // without this the modal editor would also process the keys.
      // Arrows move the result selection, Enter opens it.
      if (key.type == KeyType.down && _searchResults.isNotEmpty) {
        setState(
          () => _searchSelection = (_searchSelection + 1).clamp(
            0,
            _searchResults.length - 1,
          ),
        );
        return runtime.Cmd.none();
      }
      if (key.type == KeyType.up && _searchResults.isNotEmpty) {
        setState(
          () => _searchSelection = (_searchSelection - 1).clamp(
            0,
            _searchResults.length - 1,
          ),
        );
        return runtime.Cmd.none();
      }
      if (key.type == KeyType.enter && _searchResults.isNotEmpty) {
        final index = _searchSelection.clamp(0, _searchResults.length - 1);
        return _openSearchMatch(_searchResults[index]);
      }
      return null;
    }
    if (_bufferSearchOpen) {
      if (key.type == KeyType.escape) {
        setState(() => _bufferSearchOpen = false);
        _focus.requestFocus('editor');
        return runtime.Cmd.none();
      }
      if (key.type == KeyType.enter) {
        final query = _bufferSearchController.text.trim();
        setState(() => _bufferSearchOpen = false);
        _focus.requestFocus('editor');
        if (query.isNotEmpty) _startBufferSearch(query);
        return runtime.Cmd.none();
      }
      return null;
    }
    if (_filePromptOpen) {
      if (key.type == KeyType.escape) {
        setState(() => _filePromptOpen = false);
        _focus.requestFocus('editor');
        return runtime.Cmd.none();
      }
      if (key.type == KeyType.enter) {
        final path = _filePromptController.text.trim();
        setState(() => _filePromptOpen = false);
        _focus.requestFocus('editor');
        if (path.isEmpty) return runtime.Cmd.none();
        return _submitFilePrompt(path);
      }
      return null;
    }
    if (_exPromptOpen) {
      if (key.type == KeyType.escape) {
        setState(() => _exPromptOpen = false);
        _focus.requestFocus('editor');
        return runtime.Cmd.none();
      }
      if (key.type == KeyType.enter) {
        final input = _exPromptController.text.trim();
        setState(() => _exPromptOpen = false);
        _focus.requestFocus('editor');
        if (input.isEmpty) return runtime.Cmd.none();
        return _submitExCommand(input);
      }
      return null;
    }
    if (_renameOpen) {
      if (key.type == KeyType.escape) {
        setState(() => _renameOpen = false);
        _focus.requestFocus('editor');
        return runtime.Cmd.none();
      }
      if (key.type == KeyType.enter) {
        final name = _renameController.text.trim();
        setState(() => _renameOpen = false);
        _focus.requestFocus('editor');
        if (name.isEmpty) return runtime.Cmd.none();
        return _applyRename(name);
      }
      // The rename field owns all other keys.
      return null;
    }
    if (_settingsOpen) {
      switch (key.type) {
        case KeyType.up:
          setState(() => _settingsIndex = (_settingsIndex + 3) % 4);
          return runtime.Cmd.none();
        case KeyType.down:
          setState(() => _settingsIndex = (_settingsIndex + 1) % 4);
          return runtime.Cmd.none();
        case KeyType.enter:
          return _applySettingsItem(_settingsIndex);
        case KeyType.escape:
          setState(() => _settingsOpen = false);
          _focus.requestFocus('editor');
          return runtime.Cmd.none();
        default:
          // Any other key dismisses the popup and is processed
          // normally below.
          setState(() => _settingsOpen = false);
      }
    }
    // Macro record/replay arms (normal mode). Recorded keys are
    // captured below before normal dispatch; replay re-dispatches
    // them through this same intercept.
    if (_macroNamePending) {
      _macroNamePending = false;
      final ch = key.char;
      if (!key.ctrl &&
          !key.alt &&
          !key.meta &&
          ch != null &&
          ch.length == 1 &&
          RegExp(r'[a-z]').hasMatch(ch)) {
        _macroRecording = ch;
        _macros[ch] = [];
        setState(() => _activity = 'Recording macro @$ch${EllipsisChars.horizontal}');
        return runtime.Cmd.none();
      }
    }
    if (_macroReplayPending) {
      _macroReplayPending = false;
      final ch = key.char;
      if (!key.ctrl &&
          !key.alt &&
          !key.meta &&
          ch != null &&
          ch.length == 1 &&
          RegExp(r'[a-z]').hasMatch(ch)) {
        return _replayMacro(ch);
      }
    }
    final macroNormalMode = _buffer?.modal.mode == ModalEditingMode.normal;
    final plainKey = !key.ctrl && !key.alt && !key.meta && !key.superKey;
    if (macroNormalMode && !_replayingMacro && plainKey) {
      if (_macroRecording != null && key.char == 'q') {
        final name = _macroRecording;
        _macroRecording = null;
        setState(() => _activity = 'Macro recorded: @$name');
        return runtime.Cmd.none();
      }
      if (_macroRecording == null && key.char == 'q') {
        _macroNamePending = true;
        setState(() => _activity = 'Record macro: register?');
        return runtime.Cmd.none();
      }
      if (_macroRecording == null && key.char == 'Q') {
        _macroReplayPending = true;
        setState(() => _activity = 'Replay macro: register?');
        return runtime.Cmd.none();
      }
    }
    if (_macroRecording != null && !_replayingMacro) {
      _macros[_macroRecording!]?.add(key);
    }
    if (_terminalHasFocus) {
      // Fallback for hosts without a hub interceptor; in production
      // the terminal shortcut surface claims these keys first.
      if (_isControlCharacter(key, 'd')) return _closeTerminal();
      if (_isControlCharacter(key, '`')) return _toggleTerminal();
      return null;
    }
    if (_inlineDiagnostic != null) {
      _dismissInlineDiagnostic();
      setState(() {});
      if (key.type == KeyType.escape) return runtime.Cmd.none();
    }
    // Vim window commands: Ctrl+W is a prefix (s/v split, c/q close
    // pane, o only, h/j/k/l/w move between panes). Close-buffer
    // moved to Ctrl+Shift+W to free the chord.
    if (_windowCommandPending) {
      _windowCommandPending = false;
      final command = switch (key.char) {
        's' => () => _splitPane(sideBySide: false),
        'v' => () => _splitPane(sideBySide: true),
        'c' || 'q' => _closePane,
        'o' => _onlyPane,
        'h' || 'k' => () => _focusAdjacentPane(-1),
        'j' || 'l' || 'w' => () => _focusAdjacentPane(1),
        '+' => () => _resizeFocusedPane(stacked: true, delta: 1),
        '-' => () => _resizeFocusedPane(stacked: true, delta: -1),
        '>' => () => _resizeFocusedPane(stacked: false, delta: 1),
        '<' => () => _resizeFocusedPane(stacked: false, delta: -1),
        '=' => _equalizePanes,
        _ => null,
      };
      if (command != null) return command();
      setState(
        () => _activity = key.type == KeyType.escape
            ? 'Window command cancelled'
            : 'Unknown window command',
      );
      return runtime.Cmd.none();
    }
    if (_isControlCharacter(key, 'w') && !key.shift) {
      _windowCommandPending = true;
      setState(
        () => _activity = 'Ctrl+W  ${DotChars.bullet}  s/v split, c close, o only, hjkl panes',
      );
      return runtime.Cmd.none();
    }
    // Chrome chords resolve through the same binding table that feeds
    // the KeymapHub surfaces. This is the fallback path for hosts that
    // dispatch raw keys without installing the hub as interceptor
    // (tests); production keys arrive as KeymapActionMsg instead.
    final actionId = editorActionForKey(key, _activeAppBindings);
    if (actionId != null) return _executeAction(actionId);
    if (_signatureHelp != null) {
      if (key.type == KeyType.escape) {
        setState(() => _signatureHelp = null);
        return runtime.Cmd.none();
      }
      if (key.type == KeyType.up || key.type == KeyType.down) {
        // Scroll the signature documentation instead of moving the
        // cursor while the popup is open.
        final docLines = _wrapSignatureDoc(
          _signatureHelp!.active?.documentation ?? '',
          58,
        );
        final maxOffset = docLines.length > 8 ? docLines.length - 8 : 0;
        setState(
          () => _signatureDocOffset =
              (_signatureDocOffset + (key.type == KeyType.down ? 1 : -1)).clamp(
                0,
                maxOffset,
              ),
        );
        return runtime.Cmd.none();
      }
      if (key.type == KeyType.backspace ||
          key.type == KeyType.delete ||
          key.type == KeyType.enter ||
          key.type == KeyType.left ||
          key.type == KeyType.right ||
          key.type == KeyType.home ||
          key.type == KeyType.end) {
        // Editing/moving context changed: dismiss so stale help
        // for a deleted call never lingers. The key still applies.
        setState(() => _signatureHelp = null);
      }
    }
    if ((_hover != null || _syntaxInfo != null) && key.type == KeyType.escape) {
      setState(() {
        _hover = null;
        _syntaxInfo = null;
      });
      return runtime.Cmd.none();
    }
    final buffer = _buffer;
    if (buffer == null || !_focus.isFocused('editor', searchPath: true)) {
      return null;
    }
    if (_documentSymbols != null) {
      final symbols = _documentSymbols!;
      switch (key.type) {
        case KeyType.up:
          setState(
            () => _documentSymbolIndex = (_documentSymbolIndex - 1).clamp(
              0,
              symbols.length - 1,
            ),
          );
        case KeyType.down:
          setState(
            () => _documentSymbolIndex = (_documentSymbolIndex + 1).clamp(
              0,
              symbols.length - 1,
            ),
          );
        case KeyType.enter:
          final match = symbols[_documentSymbolIndex];
          setState(() => _documentSymbols = null);
          return _openSearchMatch(match);
        case KeyType.escape:
          setState(() => _documentSymbols = null);
        default:
          break;
      }
      return runtime.Cmd.none();
    }
    if (_references != null) {
      final references = _references!;
      switch (key.type) {
        case KeyType.up:
          setState(
            () => _referenceIndex = (_referenceIndex - 1).clamp(
              0,
              references.length - 1,
            ),
          );
        case KeyType.down:
          setState(
            () => _referenceIndex = (_referenceIndex + 1).clamp(
              0,
              references.length - 1,
            ),
          );
        case KeyType.enter:
          final match = references[_referenceIndex];
          setState(() => _references = null);
          return _openSearchMatch(match);
        case KeyType.escape:
          setState(() => _references = null);
        default:
          break;
      }
      return runtime.Cmd.none();
    }
    if (_codeActions != null) {
      final actions = _codeActions!;
      switch (key.type) {
        case KeyType.up:
          setState(
            () => _codeActionIndex = (_codeActionIndex - 1).clamp(
              0,
              actions.length - 1,
            ),
          );
        case KeyType.down:
          setState(
            () => _codeActionIndex = (_codeActionIndex + 1).clamp(
              0,
              actions.length - 1,
            ),
          );
        case KeyType.enter:
          return _applyCodeAction(actions[_codeActionIndex]);
        case KeyType.escape:
          setState(() => _codeActions = null);
        default:
          break;
      }
      return runtime.Cmd.none();
    }
    if (buffer.controller.model.completionVisible &&
        _isCompletionNavigationKey(key)) {
      switch (key.type) {
        case KeyType.up:
          buffer.controller.moveCompletion(-1);
        case KeyType.down:
          buffer.controller.moveCompletion(1);
        case KeyType.tab || KeyType.enter:
          buffer.controller.acceptCompletion();
        case KeyType.escape:
          buffer.controller.cancelCompletions();
        default:
          break;
      }
      setState(() {});
      return runtime.Cmd.none();
    }
    if (_isCompletionShortcut(key)) {
      final provider = buffer.completionProvider;
      if (provider == null) {
        setState(() => _activity = 'No completion provider for this buffer');
        return runtime.Cmd.none();
      }
      setState(() {
        _hover = null;
        _activity = 'COMPLETION  ${DotChars.bullet}  ${Arrows.up}/${Arrows.down} select, enter accept, esc dismiss';
      });
      // Manual completion resolves $CLIPBOARD via the terminal
      // (OSC 52); auto-triggers below stay on the fast path.
      return buffer.controller.requestCompletions(
        provider,
        osc52Clipboard: true,
      );
    }
    // Insert-mode auto-triggers. KeyMsg dispatch is one-winner
    // bottom-up, so handleUpdate never sees these keys once the
    // editor inserts them; insert the character here first, then
    // request with the cursor after it.
    final triggerChar = key.char;
    if (buffer.modal.mode == ModalEditingMode.insert &&
        triggerChar != null &&
        triggerChar.length == 1) {
      if (triggerChar == '(' || triggerChar == ',') {
        buffer.controller.dispatch(
          EditorCommandIds.insertText,
          argument: triggerChar,
        );
        return _requestSignatureHelp(buffer);
      }
      final provider = buffer.completionProvider;
      if (provider != null &&
          !buffer.controller.model.completionVisible &&
          (_isIdentifierGrapheme(triggerChar) || triggerChar == '.')) {
        buffer.controller.dispatch(
          EditorCommandIds.insertText,
          argument: triggerChar,
        );
        setState(() {
          _hover = null;
          _activity = 'COMPLETION  ${DotChars.bullet}  ${Arrows.up}/${Arrows.down} select, enter accept, esc dismiss';
        });
        return buffer.controller.requestCompletions(provider);
      }
    }
    final chord = _normalizeKey(key);
    if (chord == null) return null;
    // Tree-sitter structural navigation (Helix Alt-h/l/j/k + arrows).
    if (key.alt &&
        !key.ctrl &&
        !key.meta &&
        buffer.modal.mode != ModalEditingMode.insert) {
      final nav = switch (key.type) {
        KeyType.up => TreeSitterNav.parent,
        KeyType.down => TreeSitterNav.child,
        KeyType.left => TreeSitterNav.previousSibling,
        KeyType.right => TreeSitterNav.nextSibling,
        _ => switch (key.char?.toLowerCase()) {
          'h' => TreeSitterNav.expand,
          'l' => TreeSitterNav.shrink,
          'j' => TreeSitterNav.nextSibling,
          'k' => TreeSitterNav.previousSibling,
          _ => null,
        },
      };
      if (nav != null) return _syntaxNavigate(buffer, nav);
    }
    if (chord == 'K' && buffer.modal.mode == ModalEditingMode.normal) {
      return _requestHover(buffer);
    }
    if (chord == 'd' &&
        buffer.modal.pendingKeys == 'g' &&
        buffer.modal.mode == ModalEditingMode.normal) {
      // Consume the pending `g` prefix (a no-op modal result), then
      // jump to the symbol definition like Vim's `gd`.
      buffer.modal.handle(chord);
      return _requestDefinition(buffer);
    }
    if ((chord == 'D' || chord == 't' || chord == 'i') &&
        buffer.modal.pendingKeys == 'g' &&
        buffer.modal.mode == ModalEditingMode.normal) {
      // Helix-style goto family: gD declaration, gt type
      // definition, gi implementation.
      buffer.modal.handle(chord);
      return switch (chord) {
        'D' => _requestGotoLocation(
          buffer,
          () => _workspace.requestDeclaration(buffer),
          'Requesting declaration${EllipsisChars.horizontal}',
        ),
        't' => _requestGotoLocation(
          buffer,
          () => _workspace.requestTypeDefinition(buffer),
          'Requesting type definition${EllipsisChars.horizontal}',
        ),
        _ => _requestGotoLocation(
          buffer,
          () => _workspace.requestImplementation(buffer),
          'Requesting implementation${EllipsisChars.horizontal}',
        ),
      };
    }
    if (chord == 'r' &&
        buffer.modal.pendingKeys == 'g' &&
        buffer.modal.mode == ModalEditingMode.normal) {
      buffer.modal.handle(chord);
      return _requestReferences();
    }
    if (buffer.modal.pendingKeys == 'z' &&
        buffer.modal.mode == ModalEditingMode.normal) {
      // Vim fold family: za toggle, zc close, zo open, zM/zR all.
      final foldCommand = switch (chord) {
        'a' => (EditorCommandIds.toggleFold, 'Fold toggled'),
        'c' => (EditorCommandIds.collapseFold, 'Fold closed'),
        'o' => (EditorCommandIds.expandFold, 'Fold opened'),
        'M' => (EditorCommandIds.foldAll, 'All folds closed'),
        'R' => (EditorCommandIds.unfoldAll, 'All folds opened'),
        _ => null,
      };
      if (foldCommand != null) {
        buffer.modal.handle(chord);
        return _foldCommand(buffer, foldCommand.$1, foldCommand.$2);
      }
    }
    if (chord == '/' && buffer.modal.mode == ModalEditingMode.normal) {
      return _openBufferSearch();
    }
    if (chord == ':' && buffer.modal.mode == ModalEditingMode.normal) {
      return _openExPrompt();
    }
    if (chord == 'ctrl+d') {
      return _selectNextOccurrence(buffer);
    }
    if (chord == 'alt+c') {
      _addCursorWithSelection(buffer, below: false);
      setState(() {});
      return runtime.Cmd.none();
    }
    if (chord == 'alt+-') {
      return _mergeSelections(buffer);
    }
    if (chord == 'alt+(') {
      return _rotateSelectionContents(buffer, forward: false);
    }
    if (chord == 'alt+)') {
      return _rotateSelectionContents(buffer, forward: true);
    }
    final inVisual =
        buffer.modal.mode == ModalEditingMode.visual ||
        buffer.modal.mode == ModalEditingMode.visualLine;
    // (Not while a surround `m` prefix is armed in the modal.)
    final surroundArmed = buffer.modal.pendingKeys.endsWith('m');
    if (inVisual && chord == 's' && !surroundArmed) {
      return _openFilePrompt(_FilePromptMode.selectRegex);
    }
    if (inVisual && chord == 'S' && !surroundArmed) {
      return _openFilePrompt(_FilePromptMode.splitRegex);
    }
    final result = buffer.modal.handle(chord);
    if (!result.handled) return null;
    final handledRegisterCommands = <String>{};
    runtime.Cmd? pendingCmd;
    for (final command in result.commands) {
      final motion = ModalCommandIds.parseMotion(command.commandId);
      final surround = ModalCommandIds.parseSurround(command.commandId);
      final markCommand = ModalCommandIds.parseMarkCommand(command.commandId);
      final textObject = ModalCommandIds.parseTextObject(command.commandId);
      if (motion != null) {
        pendingCmd = _handleMotion(buffer, motion);
      } else if (surround != null) {
        _handleSurround(buffer, surround.op, surround.chars);
      } else if (markCommand != null) {
        pendingCmd = _handleMarkCommand(buffer, markCommand);
      } else if (textObject != null) {
        _handleTextObject(
          buffer,
          operator: textObject.operator,
          kind: textObject.kind,
          count: textObject.count,
        );
      } else if (_isSelectionCommand(command.commandId)) {
        _handleSelectionCommand(buffer, command.commandId);
      } else if (ModalCommandIds.all.contains(command.commandId)) {
        // Register commands repeat per count in the list; handle
        // once with the total count.
        if (!handledRegisterCommands.add(command.commandId)) continue;
        final count = result.commands
            .where((c) => c.commandId == command.commandId)
            .length;
        _handleRegisterCommand(buffer, command.commandId, count);
      } else if (command.commandId == EditorCommandIds.addCursorBelow) {
        _addCursorWithSelection(buffer, below: true);
      } else {
        buffer.controller.dispatch(command.commandId);
      }
    }
    setState(() {
      _hover = null;
      if (buffer.modal.mode != ModalEditingMode.insert) {
        _signatureHelp = null;
      }
      _activity =
          _messageOverride ??
          (buffer.modal.pendingKeys.isEmpty
              ? buffer.modal.modeLabel
              : buffer.modal.pendingKeys);
      _messageOverride = null;
    });
    return pendingCmd ??
        (buffer.modal.mode == ModalEditingMode.insert
            ? runtime.Cmd.none()
            : _scheduleHighlight(buffer));
  }

  @override
  runtime.Cmd? handleUpdate(runtime.Msg message) {
    if (message is _EditorAnimateTickMsg &&
        _editorScrollControllers.values.contains(message.controller)) {
      return message.controller.handleAnimateTick(message);
    }
    if (message is runtime.MouseMsg && _signatureHelp != null) {
      setState(() => _signatureHelp = null);
    }
    if (message is runtime.MouseMsg &&
        message.action == runtime.MouseAction.press) {
      final buffer = _buffer;
      if (buffer != null) return _scheduleHighlight(buffer);
    }
    switch (message) {
      case _BufferOpened(:final buffer):
        _dismissInlineDiagnostic();
        setState(() {
          _hover = null;
          _signatureHelp = null;
          _workspace.activate(buffer);
          _activity = 'Opened ${buffer.file.relativePath}';
        });
        _applyBreakpointDecorations();
        return runtime.Cmd.delayed(
          Duration.zero,
          () => const _EditorFocusRequest(),
        );
      case _SplitOpened(:final buffer, :final sideBySide, :final restorePath):
        final restoreLeaf = _findSplitLeaf(_splitRoot, _focusedSplitId);
        if (restoreLeaf != null && restorePath != null) {
          restoreLeaf.bufferPath = restorePath;
        }
        _workspace.activate(buffer);
        return _splitPane(sideBySide: sideBySide, path: buffer.file.path);
      case _Saved(:final path):
        setState(() => _activity = 'Saved $path');
        // Saves change the working tree: refresh git status so
        // the panel and counts stay current.
        return _refreshGit();
      case _SavedAndClosed(:final buffer):
        setState(() {
          _workspace.close(buffer);
          _disposeBufferUi(buffer);
          _activity = 'Saved and closed ${buffer.file.name}';
        });
        return runtime.Cmd.delayed(
          Duration.zero,
          () => const _EditorFocusRequest(),
        );
      case _DirtyCloseResolved(:final buffer, :final action):
        if (!identical(_closingDirtyBuffer, buffer)) {
          return runtime.Cmd.none();
        }
        setState(() => _closingDirtyBuffer = null);
        switch (action) {
          case _DirtyCloseAction.save:
            return _saveAndClose(buffer);
          case _DirtyCloseAction.discard:
            setState(() {
              _workspace.close(buffer);
              _disposeBufferUi(buffer);
              _activity = 'Discarded changes and closed ${buffer.file.name}';
            });
            return runtime.Cmd.delayed(
              Duration.zero,
              () => const _EditorFocusRequest(),
            );
          case null:
            setState(() => _activity = 'Kept ${buffer.file.name} open');
            _focus.requestFocus('editor');
        }
      case _QuitResolved(:final action):
        setState(() => _quitConfirmationOpen = false);
        switch (action) {
          case _QuitAction.saveAll:
            setState(() => _activity = 'Saving modified buffers${EllipsisChars.horizontal}');
            return runtime.Cmd.perform(
              _saveDirtyBuffersForQuit,
              onSuccess: (_) => const _QuitAfterSave(),
              onError: (error, _) => _EditorFailure(error),
            );
          case _QuitAction.discardAll:
            return _shutdownAndQuit();
          case null:
            setState(() => _activity = 'Quit cancelled');
            _focus.requestFocus('editor');
            return runtime.Cmd.none();
        }
      case _QuitAfterSave():
        return _shutdownAndQuit();
      case _ExWqDone(:final buffer):
        if (_workspace.openBuffers.length > 1) {
          setState(() {
            _workspace.close(buffer);
            _disposeBufferUi(buffer);
            _activity = 'Saved and closed ${buffer.file.name}';
          });
          return runtime.Cmd.delayed(
            Duration.zero,
            () => const _EditorFocusRequest(),
          );
        }
        return _shutdownAndQuit();
      case _DebugStarted(:final service):
        if (identical(_debugService, service)) {
          // Protocol-level restart on the same session: the event
          // listener below is already active.
          setState(() {
            _debugStarting = false;
            _debugError = null;
            _activity = 'Debugging${EllipsisChars.horizontal}';
          });
          return runtime.Cmd.none();
        }
        _debugService = service;
        setState(() {
          _debugStarting = false;
          _debugError = null;
          _activity = 'Debugging${EllipsisChars.horizontal}';
        });
        return runtime.Cmd.listen<DebugSessionEvent>(
          service.events,
          onData: _DebugSessionEventMsg.new,
        );
      case _DebugFailed(:final error):
        setState(() {
          _debugError = '$error';
          _debugStarting = false;
          _debugService = null;
          _activity = 'Debug error: $error';
        });
        return runtime.Cmd.none();
      case _DebugSessionEventMsg(:final event):
        return _handleDebugEvent(event);
      case _DebugStoppedData(
        :final threadId,
        :final reason,
        :final frames,
        :final variables,
        :final watchValues,
        :final threads,
        :final activeFrameId,
      ):
        setState(() {
          _debugThreadId = threadId;
          _debugStopReason = reason;
          _debugFrames = frames;
          _debugVariables = variables;
          _debugThreads = threads;
          _debugFrameId = activeFrameId;
          _debugVarChildren.clear();
          _expandedVarRefs.clear();
          _watchValues = watchValues;
          _activity = 'Stopped${reason == null ? '' : ' ($reason)'}';
        });
        if (frames.isNotEmpty &&
            (activeFrameId == null || activeFrameId == frames.first.id)) {
          return _debugJumpToFrame(frames.first);
        }
        return runtime.Cmd.none();
      case _DebugExceptionsToggled(:final enabled):
        setState(() {
          _debugExceptionsEnabled = enabled;
          _activity = 'Exception breakpoints ${enabled ? 'on' : 'off'}';
        });
        return runtime.Cmd.none();
      case _DebugRestartFallback(:final service):
        if (identical(_debugService, service)) {
          _debugService = null;
        }
        unawaited(service.dispose());
        _clearDebugSessionState();
        return _startDebugging();
      case _DebugRestarted():
        _clearDebugSessionState();
        return _startDebugging();
      case _JumpedLocation(:final buffer, :final line, :final column):
        setState(() {
          _workspace.activate(buffer);
          buffer.controller.setCursor(
            (line - 1).clamp(0, buffer.controller.document.lineCount - 1),
            (column - 1).clamp(0, 1 << 30),
          );
          _hover = null;
        });
        return runtime.Cmd.delayed(
          Duration.zero,
          () => const _EditorFocusRequest(),
        );
      case _DebugJumped(:final buffer, :final line, :final column):
        _pushJump();
        setState(() {
          _workspace.activate(buffer);
          buffer.controller.setCursor(
            (line - 1).clamp(0, buffer.controller.document.lineCount - 1),
            (column - 1).clamp(0, 1 << 30),
          );
          _hover = null;
        });
        _applyStopDecoration(buffer, line - 1);
        return runtime.Cmd.delayed(
          Duration.zero,
          () => const _EditorFocusRequest(),
        );
      case _DebugVarsExpanded(:final reference, :final variables):
        setState(() => _debugVarChildren[reference] = variables);
        return runtime.Cmd.none();
      case _DebugWatchesUpdated(:final values):
        setState(() => _watchValues = values);
        return runtime.Cmd.none();
      case _HighlightIdle(:final buffer, :final offset, :final generation):
        if (!buffer.canSyncLanguageDocument ||
            generation != _highlightGeneration ||
            !identical(buffer, _buffer) ||
            buffer.controller.model.cursorOffset != offset) {
          return runtime.Cmd.none();
        }
        return runtime.Cmd.perform(
          () async {
            final locations = await _workspace.requestReferenceLocations(
              buffer,
            );
            final document = buffer.controller.document;
            final ranges = <TextDecorationRange>[];
            for (final location in locations.take(100)) {
              if (p.canonicalize(location.path) !=
                  p.canonicalize(buffer.file.path)) {
                continue;
              }
              final locationOffset = editorOffsetForLanguagePosition(
                document,
                location.line,
                location.character,
              );
              final range = _wordAtOffset(document, locationOffset);
              if (range == null || range.$1 >= range.$2) continue;
              ranges.add(
                TextDecorationRange(
                  startOffset: range.$1,
                  endOffset: range.$2,
                  styleKey: textSearchMatchDecorationKey,
                ),
              );
            }
            return _HighlightLoaded(buffer, offset, ranges);
          },
          onSuccess: (loaded) => loaded,
          onError: (error, _) => _HighlightLoaded(buffer, offset, const []),
        );
      case _HighlightLoaded(:final buffer, :final offset, :final ranges):
        if (identical(buffer, _buffer) &&
            buffer.controller.model.cursorOffset == offset) {
          buffer.controller.setDecorationLayer(
            'references',
            ranges,
            priority: 50,
          );
        }
        return runtime.Cmd.none();
      case _MouseHoverIdle(
        :final buffer,
        :final line,
        :final column,
        :final generation,
      ):
        if (!buffer.canSyncLanguageDocument ||
            generation != _hoverGeneration ||
            !identical(_bufferForPath(buffer.file.path), buffer)) {
          return runtime.Cmd.none();
        }
        final document = buffer.controller.document;
        final offset = document.offsetForPosition(
          TextPosition(
            line: line.clamp(0, document.lineCount - 1),
            column: column.clamp(
              0,
              document.lineLength(line.clamp(0, document.lineCount - 1)),
            ),
          ),
        );
        _mouseHoverOffset = offset;
        return _requestHoverAt(buffer, offset);
      case _SyntaxNodeSelected(:final buffer, :final range):
        final document = buffer.controller.document;
        final start = document.positionForOffset(range.startOffset);
        final end = document.positionForOffset(range.endOffset);
        if (buffer.modal.mode == ModalEditingMode.normal) {
          buffer.modal.handle('v');
        }
        buffer.controller.setSelection(
          baseLine: start.line,
          baseColumn: start.column,
          extentLine: end.line,
          extentColumn: end.column,
        );
        final snippet = document.text
            .substring(range.startOffset, range.endOffset)
            .replaceAll('\n', '\\n');
        final shown = snippet.length > 24
            ? '${snippet.substring(0, 24)}${EllipsisChars.horizontal}'
            : snippet;
        setState(() {
          _hover = null;
          _activity =
              'Node: ${range.kind} @${buffer.file.relativePath}:'
              '${start.line + 1}:${start.column + 1}-'
              '${end.line + 1}:${end.column + 1} "$shown"';
        });
        return runtime.Cmd.none();
      case _SyntaxNavFailed():
        setState(() => _activity = 'No syntax node');
        return runtime.Cmd.none();
      case _MacroReplayStart(:final name):
        final keys = _macros[name] ?? const <Key>[];
        _replayingMacro = true;
        try {
          final cmds = <runtime.Cmd>[];
          for (final recordedKey in List<Key>.of(keys)) {
            final msg = runtime.KeyMsg(recordedKey);
            final cmd = handleIntercept(msg);
            if (cmd != null) {
              cmds.add(cmd);
            } else {
              // Declined by the intercept (e.g. insert-mode text):
              // offer it to the focused subtree directly.
              context.dispatchToSubtree(msg);
            }
          }
          _messageOverride = 'Played macro @$name';
          setState(() {});
          return cmds.isEmpty ? runtime.Cmd.none() : runtime.Cmd.batch(cmds);
        } finally {
          _replayingMacro = false;
        }
      case _MotionTarget(:final buffer, :final offset):
        final document = buffer.controller.document;
        final position = document.positionForOffset(
          offset.clamp(0, document.length),
        );
        final mode = buffer.modal.mode;
        if (mode == ModalEditingMode.visual ||
            mode == ModalEditingMode.visualLine) {
          final base = buffer.controller.model.selectionBase;
          buffer.controller.setSelection(
            baseLine: base?.line ?? position.line,
            baseColumn: base?.column ?? position.column,
            extentLine: position.line,
            extentColumn: position.column,
          );
        } else {
          buffer.controller.setCursor(position.line, position.column);
        }
        setState(() {});
        return runtime.Cmd.none();
      case _SyntaxInfoLoaded(:final info):
        setState(() {
          _syntaxInfo = info;
          _activity = 'Syntax tree';
        });
        return runtime.Cmd.none();
      case _TsSubstituteDone(
        :final buffer,
        :final ranges,
        :final replacement,
        :final kind,
      ):
        if (ranges.isEmpty) {
          setState(() => _activity = 'No $kind nodes found');
          return runtime.Cmd.none();
        }
        // Apply node replacements back-to-front as local range
        // edits in one transaction — flattening the whole
        // document here froze multi-MB buffers.
        buffer.controller.model.editTransaction((model) {
          for (final range in ranges.reversed) {
            final length = model.document.length;
            model.replaceTextRange(
              startOffset: range.startOffset.clamp(0, length),
              endOffset: range.endOffset.clamp(0, length),
              replacement: replacement,
            );
          }
        });
        buffer.controller.notifyModelChanged();
        final first = ranges.first;
        final position = buffer.controller.document.positionForOffset(
          first.startOffset,
        );
        buffer.controller.setCursor(position.line, position.column);
        setState(
          () => _activity =
              'Substituted ${ranges.length} $kind node(s) with "$replacement"',
        );
        return runtime.Cmd.none();
      case _DebugStepped():
        setState(() {});
        return runtime.Cmd.none();
      case _DebugBreakpointsSynced():
        setState(() {});
        return runtime.Cmd.none();
      case _DebugSessionEnded():
        _clearDebugSessionState();
        setState(() => _activity = 'Debug session stopped');
        return runtime.Cmd.none();
      case _ShellFilterResult(
        :final buffer,
        :final startLine,
        :final endLine,
        :final output,
        :final exitCode,
      ):
        if (exitCode != 0) {
          setState(() => _activity = 'Shell command failed (exit $exitCode)');
          return runtime.Cmd.none();
        }
        final lines = buffer.controller.text.split('\n');
        final replacement = output.endsWith('\n')
            ? output.substring(0, output.length - 1).split('\n')
            : output.split('\n');
        // Keep the phantom final line from a trailing newline.
        final effectiveEnd =
            lines.isNotEmpty &&
                lines.last.isEmpty &&
                endLine >= lines.length - 1
            ? lines.length - 1
            : endLine + 1;
        lines.replaceRange(
          startLine,
          effectiveEnd.clamp(startLine + 1, lines.length),
          replacement,
        );
        buffer.controller.text = lines.join('\n');
        buffer.controller.setCursor(startLine, 0);
        setState(() => _activity = 'Shell filter applied');
        return runtime.Cmd.none();
      case _GitDiffLoaded(:final path, :final diff):
        setState(() {
          _gitDiffPath = path;
          _gitDiffText = diff;
        });
        return runtime.Cmd.none();
      case _GitStatusLoaded(:final status, :final activity):
        setState(() {
          _gitStatus = status;
          _gitError = null;
          _gitLoading = false;
          if (activity != null) _activity = activity;
          _fileTree = TreeModel(
            items: _buildFileTree(_workspace.files, gitIcons: _gitIcons()),
          );
        });
      case _GitStatusFailed(:final error):
        setState(() {
          _gitError = '$error';
          _gitLoading = false;
        });
      case _EditorFailure(:final error):
        setState(() {
          _closingDirtyBuffer = null;
          _quitConfirmationOpen = false;
          _activity = 'Error: $error';
        });
      case _WorkspaceChanged(:final event):
        setState(() {
          if (event.filesChanged) {
            _fileTree = TreeModel(items: _buildFileTree(_workspace.files));
          }
          if (event.message case final message?) {
            _activity = message;
          }
        });
      case TextAreaCompletionMsg():
        setState(() {
          if (_buffer?.controller.model.completionVisible != true) {
            _activity = 'No completions found';
          }
        });
      case TextAreaCompletionErrorMsg(:final error):
        setState(() => _activity = 'Completion failed: $error');
      case runtime.KeymapActionMsg(:final id):
        return _executeAction(id);
      case _SignatureHelpLoaded(:final help, :final generation):
        if (generation != _signatureGeneration) {
          return runtime.Cmd.none();
        }
        setState(() {
          _signatureHelp = help;
          _signatureDocOffset = 0;
        });
      case _InlineDiagnosticShown():
        setState(() {});
        return runtime.Cmd.none();
      case _EditorFocusRequest(:final attempts):
        // requestFocus returns false both when the editor already
        // has focus (success — stop, or late retries would steal
        // focus back from prompts opened meanwhile) and when a
        // trap denies the request (retry). Distinguish via the
        // currently focused id: never steal from an open prompt's
        // field either.
        final promptHasFocus =
            (_exPromptOpen && _focus.focusedId == 'ex-input') ||
            (_filePromptOpen && _focus.focusedId == 'file-prompt-input') ||
            (_renameOpen && _focus.focusedId == 'rename-input') ||
            (_bufferSearchOpen && _focus.focusedId == 'buffer-search-input');
        if (_focus.focusedId == 'editor' || promptHasFocus) {
          return runtime.Cmd.none();
        }
        if (_focus.requestFocus('editor') || attempts >= 20) {
          return runtime.Cmd.none();
        }
        return runtime.Cmd.delayed(
          const Duration(milliseconds: 16),
          () => _EditorFocusRequest(attempts + 1),
        );
      case _ExFocusRequest(:final attempts):
        // A retry landing after the prompt closed must not steal
        // focus to the unmounted field (that would leave the editor
        // unfocused and gate out further keys).
        if (!_exPromptOpen) return runtime.Cmd.none();
        if (_focus.requestFocus('ex-input') || attempts >= 10) {
          return runtime.Cmd.none();
        }
        return runtime.Cmd.delayed(
          const Duration(milliseconds: 16),
          () => _ExFocusRequest(attempts + 1),
        );
      case _FilePromptFocusRequest(:final attempts):
        // The palette's focus trap may still be tearing down when
        // this fires (prompt opened from the palette): retry a few
        // frames until the request is accepted. A retry landing
        // after the prompt closed must not steal focus either.
        if (!_filePromptOpen) return runtime.Cmd.none();
        if (_focus.requestFocus('file-prompt-input') || attempts >= 10) {
          return runtime.Cmd.none();
        }
        return runtime.Cmd.delayed(
          const Duration(milliseconds: 16),
          () => _FilePromptFocusRequest(attempts + 1),
        );
      case _FileRenamed(:final buffer, :final oldPath, :final message):
        final scroll = _editorScrollControllers.remove(oldPath);
        if (scroll != null) {
          _editorScrollControllers[buffer.file.path] = scroll;
        }
        if (_hiddenMarkdownPreviews.remove(oldPath)) {
          _hiddenMarkdownPreviews.add(buffer.file.path);
        }
        setState(
          () => _activity = message ?? 'Renamed to ${buffer.file.relativePath}',
        );
        _focus.requestFocus('editor');
      case _FileDeleted(:final buffer):
        _disposeBufferUi(buffer);
        setState(() => _activity = 'Deleted ${buffer.file.relativePath}');
        _focus.requestFocus('editor');
      case _BufferSearchFocusRequest():
        _focus.requestFocus('buffer-search-input');
        return runtime.Cmd.none();
      case _RenameFocusRequest(:final attempts):
        if (_focus.requestFocus('rename-input') || attempts >= 10) {
          return runtime.Cmd.none();
        }
        return runtime.Cmd.delayed(
          const Duration(milliseconds: 16),
          () => _RenameFocusRequest(attempts + 1),
        );
      case _RenameApplied(:final appliedEdits, :final skippedFileOps):
        setState(
          () => _activity = appliedEdits == 0
              ? 'Rename produced no edits'
              : 'Renamed symbol ($appliedEdits edits)'
                    '${skippedFileOps > 0 ? '; $skippedFileOps file operations skipped' : ''}',
        );
      case _DocumentSymbolsLoaded(:final symbols):
        if (symbols.isEmpty) {
          setState(() => _activity = 'No symbols in document');
          return runtime.Cmd.none();
        }
        setState(() {
          _documentSymbols = symbols;
          _documentSymbolIndex = 0;
          _activity =
              'DOCUMENT SYMBOLS (${symbols.length})  ${DotChars.bullet}  ${Arrows.up}/${Arrows.down} select, enter jump, esc dismiss';
        });
      case _ReferencesLoaded(:final references):
        if (references.isEmpty) {
          setState(() => _activity = 'No references found');
          return runtime.Cmd.none();
        }
        setState(() {
          _references = references;
          _referenceIndex = 0;
          _activity =
              'REFERENCES (${references.length})  ${DotChars.bullet}  ${Arrows.up}/${Arrows.down} select, enter jump, esc dismiss';
        });
      case _DocumentFormatted(:final appliedEdits):
        setState(
          () => _activity = appliedEdits == 0
              ? 'Nothing to format'
              : 'Formatted document ($appliedEdits edits)',
        );
      case _CodeActionsLoaded(:final actions):
        if (actions.isEmpty) {
          setState(() => _activity = 'No code actions available');
          return runtime.Cmd.none();
        }
        setState(() {
          _codeActions = actions;
          _codeActionIndex = actions.indexWhere((a) => a.isPreferred);
          if (_codeActionIndex < 0) _codeActionIndex = 0;
          _activity = 'CODE ACTIONS  ${DotChars.bullet}  ${Arrows.up}/${Arrows.down} select, enter apply, esc dismiss';
        });
      case _CodeActionApplied(:final appliedEdits, :final skippedFileOps):
        setState(
          () => _activity =
              'Applied code action ($appliedEdits edits)'
              '${skippedFileOps > 0 ? '; $skippedFileOps file operations skipped' : ''}',
        );
      case _SearchFocusRequest():
        _focus.requestFocus('workspace-search');
        return runtime.Cmd.none();
      case _DefinitionOpened(:final buffer, :final offset):
        if (buffer == null) {
          setState(() => _activity = 'No definition found');
          return runtime.Cmd.none();
        }
        final position = buffer.controller.document.positionForOffset(offset);
        _pushJump();
        setState(() {
          _workspace.activate(buffer);
          buffer.controller.setCursor(position.line, position.column);
          _hover = null;
          _activity =
              '${buffer.file.relativePath}:${position.line + 1}:${position.column + 1}';
        });
        return runtime.Cmd.delayed(
          Duration.zero,
          () => const _EditorFocusRequest(),
        );
      case _CallHierarchyShown(:final matches, :final direction):
        final label = direction == EditorCallHierarchyDirection.incoming
            ? 'Callers'
            : 'Callees';
        if (matches.isEmpty) {
          setState(() => _activity = 'No $label found');
          return runtime.Cmd.none();
        }
        _updateConfig(_config.showPanel(EditorPanel.search));
        setState(() {
          _searchResults = matches;
          _activity = '$label  ${DotChars.bullet}  ${matches.length} found';
        });
        return runtime.Cmd.delayed(
          Duration.zero,
          () => const _SearchFocusRequest(),
        );
      case _HoverLoaded(:final path, :final cursorOffset, :final hover):
        final buffer = _bufferForPath(path);
        if (buffer == null ||
            (buffer.controller.model.cursorOffset != cursorOffset &&
                _mouseHoverOffset != cursorOffset)) {
          return runtime.Cmd.none();
        }
        _hoverBuffer = buffer;
        _hoverOffset = cursorOffset;
        setState(() {
          _hover = hover;
          _activity = hover == null
              ? 'No hover information'
              : 'HOVER  ${DotChars.bullet}  Esc dismisses';
        });
      default:
        return null;
    }
    return runtime.Cmd.none();
  }

  runtime.Cmd _open(EditorFileEntry file) {
    return runtime.Cmd.perform(
      () => _workspace.open(file),
      onSuccess: _BufferOpened.new,
      onError: (error, _) => _EditorFailure(error),
    );
  }

  runtime.Cmd _save() {
    final path = _buffer?.file.relativePath ?? 'buffer';
    setState(() => _activity = 'Saving $path${EllipsisChars.horizontal}');
    return runtime.Cmd.perform(
      _workspace.saveActive,
      onSuccess: (_) => _Saved(path),
      onError: (error, _) => _EditorFailure(error),
    );
  }

  runtime.Cmd _saveAll() {
    setState(() => _activity = 'Saving all buffers${EllipsisChars.horizontal}');
    return runtime.Cmd.perform(
      _workspace.saveAll,
      onSuccess: (_) => _Saved('all buffers'),
      onError: (error, _) => _EditorFailure(error),
    );
  }

  runtime.Cmd _saveAsActive(String path) {
    final buffer = _buffer;
    if (buffer == null) {
      setState(() => _activity = 'No active buffer');
      return runtime.Cmd.none();
    }
    final oldPath = buffer.file.path;
    return runtime.Cmd.perform(
      () async {
        await _workspace.saveAs(buffer, path);
        return buffer;
      },
      onSuccess: (_) =>
          _FileRenamed(buffer, oldPath, message: 'Saved as $path'),
      onError: (error, _) => _EditorFailure(error),
    );
  }

  /// Debounces a document-highlight refresh for [buffer]'s
  /// cursor position; clears stale highlights immediately when
  /// the cursor moved.
  runtime.Cmd _scheduleHighlight(EditorBuffer buffer) {
    final offset = buffer.controller.model.cursorOffset;
    if (offset != _highlightOffset) {
      _highlightOffset = offset;
      buffer.controller.setDecorationLayer('references', const []);
    }
    final generation = ++_highlightGeneration;
    if (!buffer.canSyncLanguageDocument) return runtime.Cmd.none();
    return runtime.Cmd.delayed(
      const Duration(milliseconds: 400),
      () => _HighlightIdle(buffer, offset, generation),
    );
  }

  w.Widget _buildSyntaxInfoPopup(w.BuildContext context, String info) {
    final theme = w.ThemeScope.of(context);
    return w.Container(
      key: const w.ValueKey('syntax-info-popup'),
      foreground: theme.border,
      decoration: w.BoxDecoration(color: theme.surface, border: Border.normal),
      padding: const w.EdgeInsets.symmetric(horizontal: 1, vertical: 1),
      child: w.Column(
        gap: 0,
        crossAxisAlignment: w.CrossAxisAlignment.stretch,
        children: [
          w.Text('SYNTAX TREE', style: theme.titleSmall),
          for (final line in info.split('\n'))
            w.Text(line, style: theme.bodySmall, softWrap: false),
          w.Text('esc close', style: theme.labelSmall),
        ],
      ),
    );
  }

  Future<TreeSitterNavigator> _navigator() =>
      _navigatorFuture ??= TreeSitterNavigator.initialize();

  runtime.Cmd _showSyntaxSubtree() {
    final buffer = _buffer;
    if (buffer == null) return runtime.Cmd.none();
    final model = buffer.controller.model;
    final document = buffer.controller.document;
    final int selectionStart;
    final int selectionEnd;
    if (model.hasSelection) {
      final base = document.offsetForPosition(
        TextPosition(
          line: model.selectionBase!.line,
          column: model.selectionBase!.column,
        ),
      );
      final extent = document.offsetForPosition(
        TextPosition(
          line: model.selectionExtent!.line,
          column: model.selectionExtent!.column,
        ),
      );
      selectionStart = base < extent ? base : extent;
      selectionEnd = base < extent ? extent : base;
    } else {
      selectionStart = model.cursorOffset;
      selectionEnd = model.cursorOffset;
    }
    return runtime.Cmd.perform(
      () async {
        final navigator = await _navigator();
        final description = await navigator.describeSubtree(
          languageId: buffer.file.language,
          document: document,
          selectionStart: selectionStart,
          selectionEnd: selectionEnd,
        );
        return description ?? '';
      },
      onSuccess: (info) =>
          info.isEmpty ? const _SyntaxNavFailed() : _SyntaxInfoLoaded(info),
      onError: (error, _) => _EditorFailure(error),
    );
  }

  runtime.Cmd _inspectSyntaxNode() {
    final buffer = _buffer;
    if (buffer == null) return runtime.Cmd.none();
    return _syntaxNavigate(buffer, TreeSitterNav.expand);
  }

  runtime.Cmd _treeSitterSubstitute(String kind, String replacement) {
    final buffer = _buffer;
    if (buffer == null) return runtime.Cmd.none();
    final document = buffer.controller.document;
    return runtime.Cmd.perform(
      () async {
        final navigator = await _navigator();
        return navigator.nodesOfKind(
          languageId: buffer.file.language,
          document: document,
          matches: (nodeKind) => nodeKind == kind,
        );
      },
      onSuccess: (ranges) =>
          _TsSubstituteDone(buffer, ranges, replacement, kind),
      onError: (error, _) => _EditorFailure(error),
    );
  }

  runtime.Cmd _treeSitterSubstituteFromInput(String input) {
    final trimmed = input.trim();
    final splitAt = trimmed.indexOf(RegExp(r'\s'));
    if (splitAt < 0) {
      setState(() => _activity = 'Usage: tssub <kind> <replacement>');
      return runtime.Cmd.none();
    }
    return _treeSitterSubstitute(
      trimmed.substring(0, splitAt),
      trimmed.substring(splitAt).trim(),
    );
  }

  runtime.Cmd _syntaxNavigate(EditorBuffer buffer, TreeSitterNav op) {
    final model = buffer.controller.model;
    final document = buffer.controller.document;
    final int selectionStart;
    final int selectionEnd;
    if (model.hasSelection) {
      final base = document.offsetForPosition(
        TextPosition(
          line: model.selectionBase!.line,
          column: model.selectionBase!.column,
        ),
      );
      final extent = document.offsetForPosition(
        TextPosition(
          line: model.selectionExtent!.line,
          column: model.selectionExtent!.column,
        ),
      );
      selectionStart = base < extent ? base : extent;
      selectionEnd = base < extent ? extent : base;
    } else {
      selectionStart = model.cursorOffset;
      selectionEnd = model.cursorOffset;
    }
    final navigatorFuture = _navigator();
    return runtime.Cmd.perform(
      () async {
        final navigator = await navigatorFuture;
        return navigator.navigate(
          languageId: buffer.file.language,
          document: document,
          selectionStart: selectionStart,
          selectionEnd: selectionEnd,
          operation: op,
        );
      },
      onSuccess: (range) => range == null
          ? const _SyntaxNavFailed()
          : _SyntaxNodeSelected(buffer, range),
      onError: (error, _) => _EditorFailure(error),
    );
  }

  runtime.Cmd _replayMacro(String name) {
    final keys = _macros[name];
    if (keys == null || keys.isEmpty) {
      setState(() => _activity = 'Macro not set: @$name');
      return runtime.Cmd.none();
    }
    // Deferred: dispatching recorded keys re-enters the element
    // tree, which must not happen from inside intercept handling.
    return runtime.Cmd.delayed(Duration.zero, () => _MacroReplayStart(name));
  }

  runtime.Cmd _scheduleMouseHover(EditorBuffer buffer, int line, int column) {
    final generation = ++_hoverGeneration;
    if (!buffer.canSyncLanguageDocument) return runtime.Cmd.none();
    return runtime.Cmd.delayed(
      const Duration(milliseconds: 350),
      () => _MouseHoverIdle(buffer, line, column, generation),
    );
  }

  runtime.Cmd _requestHover(EditorBuffer buffer) =>
      _requestHoverAt(buffer, buffer.controller.model.cursorOffset);

  runtime.Cmd _requestHoverAt(EditorBuffer buffer, int offset) {
    _hoverBuffer = buffer;
    if (buffer.controller.model.completionVisible) {
      buffer.controller.cancelCompletions();
    }
    // While stopped in the debugger, hover evaluates the
    // identifier at the position in the top frame instead of
    // asking the language server.
    final debugService = _debugService;
    if (debugService != null &&
        _debugStopReason != null &&
        _debugFrames.isNotEmpty) {
      final word = _identifierAtOffset(buffer, offset);
      if (word == null) {
        setState(() => _activity = 'No identifier at cursor');
        return runtime.Cmd.none();
      }
      setState(() {
        _hover = null;
        _activity = 'Evaluating $word${EllipsisChars.horizontal}';
      });
      final frameId = _debugFrames.first.id;
      return runtime.Cmd.perform(
        () => debugService.evaluate(word, frameId),
        onSuccess: (value) => _HoverLoaded(
          path: buffer.file.path,
          cursorOffset: offset,
          hover: EditorLanguageHover(contents: '$word = $value'),
        ),
        onError: (error, _) => _EditorFailure(error),
      );
    }
    setState(() {
      _hover = null;
      _activity = 'Requesting hover${EllipsisChars.horizontal}';
    });
    return runtime.Cmd.perform(
      () => _workspace.requestHoverAt(buffer, offset),
      onSuccess: (hover) => _HoverLoaded(
        path: buffer.file.path,
        cursorOffset: offset,
        hover: hover,
      ),
      onError: (error, _) => _EditorFailure(error),
    );
  }

  runtime.Cmd _requestActiveDefinition() {
    final buffer = _buffer;
    return buffer == null ? runtime.Cmd.none() : _requestDefinition(buffer);
  }

  runtime.Cmd _requestDefinition(EditorBuffer buffer) => _requestGotoLocation(
    buffer,
    () => _workspace.requestDefinition(buffer),
    'Requesting definition${EllipsisChars.horizontal}',
  );

  /// Shared flow for single-target goto requests (definition,
  /// declaration, type definition, implementation): request the
  /// location, open it, push a jumplist entry via
  /// [_DefinitionOpened].
  runtime.Cmd _requestGotoLocation(
    EditorBuffer buffer,
    Future<EditorLanguageLocation?> Function() request,
    String activity,
  ) {
    if (buffer.controller.model.completionVisible) {
      buffer.controller.cancelCompletions();
    }
    setState(() {
      _hover = null;
      _activity = activity;
    });
    return runtime.Cmd.perform(
      () async {
        final location = await request();
        if (location == null) return (null, 0);
        final (target, offset) = await _workspace.openLocation(location);
        return (target, offset);
      },
      onSuccess: (result) => _DefinitionOpened(result.$1, result.$2),
      onError: (error, _) => _EditorFailure(error),
    );
  }

  runtime.Cmd _requestActiveGoto(
    Future<EditorLanguageLocation?> Function(EditorBuffer buffer) request,
    String activity,
  ) {
    final buffer = _buffer;
    return buffer == null
        ? runtime.Cmd.none()
        : _requestGotoLocation(buffer, () => request(buffer), activity);
  }

  /// Anchors a popup at [offset]'s visual position in [buffer]:
  /// just below the anchor line, or above it when the popup
  /// (estimated [popupHeight] rows) would overflow the pane.
  ({int left, int top}) _popupAnchor(
    EditorBuffer buffer,
    int offset,
    int popupHeight,
    int paneHeight, {
    int popupWidth = 40,
  }) {
    final visual = buffer.controller.model.visualPositionForOffset(offset);
    final row = visual?.row ?? 0;
    var column = visual?.column ?? (7 + buffer.controller.column);
    // Keep the popup inside the pane horizontally (clamped to
    // the left edge when the pane is narrower than the popup).
    final paneWidth = buffer.controller.model.width;
    if (paneWidth > 0) {
      final maxLeft = paneWidth - popupWidth;
      column = column > maxLeft ? (maxLeft < 0 ? 0 : maxLeft) : column;
    }
    if (column < 0) column = 0;
    final below = row + 1;
    final top = below + popupHeight > paneHeight && row - popupHeight >= 0
        ? row - popupHeight
        : below;
    return (left: column, top: top < 0 ? 0 : top);
  }

  /// Dispatches a fold [commandId] on [buffer] and reports the
  /// outcome in the activity line.
  runtime.Cmd _foldCommand(
    EditorBuffer buffer,
    String commandId,
    String label,
  ) {
    final result = buffer.controller.dispatch(commandId);
    setState(
      () => _activity = result == EditorCommandDispatchResult.handled
          ? label
          : 'No fold here',
    );
    return runtime.Cmd.none();
  }

  runtime.Cmd _foldActiveCommand(String commandId, String label) {
    final buffer = _buffer;
    return buffer == null
        ? runtime.Cmd.none()
        : _foldCommand(buffer, commandId, label);
  }

  /// Loads the call hierarchy at the cursor and presents the
  /// flattened matches in the search/results panel.
  runtime.Cmd _requestCallHierarchy(EditorCallHierarchyDirection direction) {
    final buffer = _buffer;
    if (buffer == null) return runtime.Cmd.none();
    setState(() => _activity = 'Loading call hierarchy${EllipsisChars.horizontal}');
    return runtime.Cmd.perform(
      () => _workspace.requestCallHierarchyMatches(buffer, direction),
      onSuccess: (matches) => _CallHierarchyShown(matches, direction),
      onError: (error, _) => _EditorFailure(error),
    );
  }

  runtime.Cmd _showSearch() {
    _updateConfig(_config.showPanel(EditorPanel.search));
    setState(() => _activity = 'SEARCH WORKSPACE  ${DotChars.bullet}  type to search');
    return runtime.Cmd.delayed(
      Duration.zero,
      () => const _SearchFocusRequest(),
    );
  }

  void _onSearchChanged(String value) {
    final generation = ++_searchGeneration;
    setState(() => _searchQuery = value);
    if (value.trim().isEmpty) {
      setState(() => _searchResults = const []);
      return;
    }
    unawaited(_runSearch(value, generation));
  }

  Future<void> _runSearch(String query, int generation) async {
    try {
      final results = await _workspace.search(query);
      if (!mounted || generation != _searchGeneration) return;
      setState(() {
        _searchResults = results;
        _searchSelection = 0;
      });
    } on Object catch (error) {
      if (!mounted || generation != _searchGeneration) return;
      setState(() => _activity = 'Search failed: $error');
    }
  }

  runtime.Cmd _openSearchMatch(EditorSearchMatch match) {
    return runtime.Cmd.perform(
      () => _workspace.openMatch(match),
      onSuccess: (result) => _DefinitionOpened(result.$1, result.$2),
      onError: (error, _) => _EditorFailure(error),
    );
  }

  runtime.Cmd _requestCodeActions() {
    final buffer = _buffer;
    if (buffer == null) return runtime.Cmd.none();
    if (buffer.controller.model.completionVisible) {
      buffer.controller.cancelCompletions();
    }
    setState(() {
      _references = null;
      _hover = null;
      _activity = 'Requesting code actions${EllipsisChars.horizontal}';
    });
    return runtime.Cmd.perform(
      () => _workspace.requestCodeActions(buffer),
      onSuccess: _CodeActionsLoaded.new,
      onError: (error, _) => _EditorFailure(error),
    );
  }

  runtime.Cmd _applyCodeAction(EditorLanguageCodeAction action) {
    setState(() => _codeActions = null);
    return runtime.Cmd.perform(
      () async {
        var applied = 0;
        var skipped = 0;
        final edit = action.edit;
        if (edit != null) {
          final result = await _workspace.applyWorkspaceEdit(edit);
          applied = result.applied;
          skipped = result.skippedFileOps;
        }
        final command = action.command;
        if (command != null) {
          await _workspace.executeCodeActionCommand(command);
        }
        return (applied, skipped);
      },
      onSuccess: (result) => _CodeActionApplied(result.$1, result.$2),
      onError: (error, _) => _EditorFailure(error),
    );
  }

  runtime.Cmd _requestReferences() {
    final buffer = _buffer;
    if (buffer == null) return runtime.Cmd.none();
    setState(() {
      _codeActions = null;
      _hover = null;
      _activity = 'Requesting references${EllipsisChars.horizontal}';
    });
    return runtime.Cmd.perform(
      () => _workspace.requestReferences(buffer),
      onSuccess: _ReferencesLoaded.new,
      onError: (error, _) => _EditorFailure(error),
    );
  }

  runtime.Cmd _formatDocument() {
    final buffer = _buffer;
    if (buffer == null) return runtime.Cmd.none();
    return runtime.Cmd.perform(
      () => _workspace.formatDocument(buffer),
      onSuccess: _DocumentFormatted.new,
      onError: (error, _) => _EditorFailure(error),
    );
  }

  runtime.Cmd _startRename() {
    final buffer = _buffer;
    if (buffer == null) return runtime.Cmd.none();
    _renameController.text = _wordAtCursor(buffer);
    setState(() {
      _renameOpen = true;
      _filePromptOpen = false;
      _references = null;
      _documentSymbols = null;
      _codeActions = null;
      _activity = 'RENAME SYMBOL  ${DotChars.bullet}  enter apply, esc cancel';
    });
    return runtime.Cmd.delayed(
      Duration.zero,
      () => const _RenameFocusRequest(),
    );
  }

  String _wordAtCursor(EditorBuffer buffer) {
    final document = buffer.controller.document;
    final line = buffer.controller.line;
    final column = buffer.controller.column.clamp(
      0,
      document.lineGraphemesAt(line).length,
    );
    final graphemes = document.lineGraphemesAt(line);
    bool isIdent(int i) =>
        i >= 0 && i < graphemes.length && _isIdentifierGrapheme(graphemes[i]);
    var start = column;
    while (isIdent(start - 1)) {
      start--;
    }
    var end = column;
    while (isIdent(end)) {
      end++;
    }
    return graphemes.sublist(start, end).join();
  }

  bool _isIdentifierGrapheme(String grapheme) {
    if (grapheme.length != 1) return false;
    final code = grapheme.codeUnitAt(0);
    return (code >= 0x41 && code <= 0x5a) || // A-Z
        (code >= 0x61 && code <= 0x7a) || // a-z
        (code >= 0x30 && code <= 0x39) || // 0-9
        code == 0x5f || // _
        code == 0x24; // $
  }

  runtime.Cmd _applyRename(String newName) {
    final buffer = _buffer;
    if (buffer == null) return runtime.Cmd.none();
    return runtime.Cmd.perform(
      () async {
        final edit = await _workspace.renameSymbol(buffer, newName);
        if (edit == null) return (0, 0);
        final result = await _workspace.applyWorkspaceEdit(edit);
        return (result.applied, result.skippedFileOps);
      },
      onSuccess: (result) => _RenameApplied(result.$1, result.$2),
      onError: (error, _) => _EditorFailure(error),
    );
  }

  runtime.Cmd _requestDocumentSymbols() {
    final buffer = _buffer;
    if (buffer == null) return runtime.Cmd.none();
    setState(() {
      _references = null;
      _codeActions = null;
      _hover = null;
      _activity = 'Requesting document symbols${EllipsisChars.horizontal}';
    });
    return runtime.Cmd.perform(
      () => _workspace.documentSymbols(buffer),
      onSuccess: _DocumentSymbolsLoaded.new,
      onError: (error, _) => _EditorFailure(error),
    );
  }

  runtime.Cmd _requestSignatureHelp(EditorBuffer buffer) {
    final generation = ++_signatureGeneration;
    return runtime.Cmd.perform(
      () => _workspace.requestSignatureHelp(buffer),
      onSuccess: (help) => _SignatureHelpLoaded(help, generation),
      onError: (error, _) => _SignatureHelpLoaded(null, generation),
    );
  }

  /// Interprets modal register commands (yank/put) against [buffer].
  void _handleRegisterCommand(
    EditorBuffer buffer,
    String commandId,
    int count,
  ) {
    final modal = buffer.modal;
    final document = buffer.controller.document;
    final model = buffer.controller.model;
    final cursorOffset = model.cursorOffset;
    switch (commandId) {
      case ModalCommandIds.yankLine:
        final start = buffer.controller.line;
        final end = (start + count - 1).clamp(start, document.lineCount - 1);
        modal.setRegister(
          [for (var line = start; line <= end; line++) document.lineAt(line)]
              .join('\n'),
          linewise: true,
        );
      case ModalCommandIds.yankWordRight:
        final end = _wordRightOffset(document, cursorOffset, count);
        modal.setRegister(
          document.textInRange(startOffset: cursorOffset, endOffset: end),
          linewise: false,
        );
      case ModalCommandIds.yankWordLeft:
        final start = _wordLeftOffset(document, cursorOffset, count);
        modal.setRegister(
          document.textInRange(startOffset: start, endOffset: cursorOffset),
          linewise: false,
        );
      case ModalCommandIds.yankLineLeft:
        final line = buffer.controller.line;
        modal.setRegister(
          document.lineGraphemesAt(line).take(buffer.controller.column).join(),
          linewise: false,
        );
      case ModalCommandIds.yankLineRight:
        final line = buffer.controller.line;
        modal.setRegister(
          document.lineGraphemesAt(line).skip(buffer.controller.column).join(),
          linewise: false,
        );
      case ModalCommandIds.yankSelection:
        modal.setRegister(buffer.controller.selectedText, linewise: false);
      case ModalCommandIds.putAfter:
        _putRegister(buffer, after: true, count: count);
      case ModalCommandIds.putBefore:
        _putRegister(buffer, after: false, count: count);
      case ModalCommandIds.putReplaceSelection:
        _putReplaceSelection(buffer, count);
    }
  }

  void _putRegister(
    EditorBuffer buffer, {
    required bool after,
    required int count,
  }) {
    final modal = buffer.modal;
    final text = modal.registerText;
    if (text.isEmpty) return;
    final document = buffer.controller.document;
    if (modal.registerLinewise) {
      final inserted = text.split('\n');
      final repeated = [for (var i = 0; i < count; i++) ...inserted];
      final insertedText = repeated.join('\n');
      final at = after
          ? (buffer.controller.line + 1).clamp(0, document.lineCount)
          : buffer.controller.line.clamp(0, document.lineCount - 1);
      // Insert whole lines: before line `at`, or appended after
      // the last line. Local range edit — splitting/joining the
      // whole document here froze multi-MB buffers on paste.
      final payload = at >= document.lineCount
          ? '\n$insertedText'
          : '$insertedText\n';
      final insertOffset = at >= document.lineCount
          ? document.length
          : document.lineStartOffset(at);
      buffer.controller.model.replaceTextRange(
        startOffset: insertOffset,
        endOffset: insertOffset,
        replacement: payload,
      );
      buffer.controller.notifyModelChanged();
      final newLineCount = buffer.controller.document.lineCount;
      buffer.controller.setCursor(at.clamp(0, newLineCount - 1), 0);
      return;
    }
    final repeated = List.filled(count, text).join();
    var offset = buffer.controller.model.cursorOffset;
    if (after && offset < document.length) offset++;
    // Range-local insert at the cursor (prefix before `offset`
    // is unchanged, so its position is valid after the edit too).
    final position = document.positionForOffset(offset);
    buffer.controller.model.replaceTextRange(
      startOffset: offset,
      endOffset: offset,
      replacement: repeated,
    );
    buffer.controller.notifyModelChanged();
    buffer.controller.setCursor(position.line, position.column);
  }

  void _putReplaceSelection(EditorBuffer buffer, int count) {
    final modal = buffer.modal;
    final text = modal.registerText;
    if (text.isEmpty) return;
    final model = buffer.controller.model;
    if (!model.hasSelection) {
      _putRegister(buffer, after: true, count: count);
      return;
    }
    final document = buffer.controller.document;
    final base = model.selectionBase!;
    final extent = model.selectionExtent!;
    final startOffset = document.offsetForPosition(
      TextPosition(line: base.line, column: base.column),
    );
    final endOffset = document.offsetForPosition(
      TextPosition(line: extent.line, column: extent.column),
    );
    final lo = startOffset < endOffset ? startOffset : endOffset;
    final hi = startOffset < endOffset ? endOffset : startOffset;
    final position = document.positionForOffset(lo);
    buffer.controller.model.replaceTextRange(
      startOffset: lo,
      endOffset: hi,
      replacement: List.filled(count, text).join(),
    );
    buffer.controller.notifyModelChanged();
    buffer.controller.setCursor(position.line, position.column);
  }

  static bool _isSelectionCommand(String commandId) => const {
    ModalCommandIds.collapseSelectionEnds,
    ModalCommandIds.collapseSelectionStarts,
    ModalCommandIds.alignSelections,
    ModalCommandIds.trimSelections,
    ModalCommandIds.collapseSelections,
    ModalCommandIds.keepPrimarySelection,
  }.contains(commandId);

  void _handleSelectionCommand(EditorBuffer buffer, String commandId) {
    final model = buffer.controller.model;
    final selections = model.selections;
    final ranges = selections.ranges;
    void apply(List<TextSelectionRange> next, {int? primaryOffset}) {
      buffer.controller.setSelections(
        TextSelectionSet(
          next,
          primaryOffset: primaryOffset ?? selections.primary?.activeOffset,
        ),
      );
    }

    switch (commandId) {
      case ModalCommandIds.collapseSelectionEnds:
        apply([
          for (final range in ranges)
            TextSelectionRange(
              startOffset: range.endOffset,
              endOffset: range.endOffset,
            ),
        ]);
      case ModalCommandIds.collapseSelectionStarts:
        apply([
          for (final range in ranges)
            TextSelectionRange(
              startOffset: range.startOffset,
              endOffset: range.startOffset,
            ),
        ]);
      case ModalCommandIds.collapseSelections:
        buffer.controller.setSelections(selections.collapseEach());
      case ModalCommandIds.keepPrimarySelection:
        final primary = selections.primary;
        if (primary != null) apply([primary]);
      case ModalCommandIds.trimSelections:
        final document = buffer.controller.document;
        apply([for (final range in ranges) _trimmedRange(document, range)]);
      case ModalCommandIds.alignSelections:
        _alignSelections(buffer, ranges);
    }
  }

  TextSelectionRange _trimmedRange(
    TextDocument document,
    TextSelectionRange range,
  ) {
    var start = range.startOffset.clamp(0, document.length);
    var end = range.endOffset.clamp(start, document.length);
    // Only the selection edges are read (bounded by the range),
    // never the whole document.
    bool isBlankAt(int index) {
      final grapheme = document.graphemeAt(index);
      return grapheme == ' ' || grapheme == '\t';
    }

    while (start < end && isBlankAt(start)) {
      start++;
    }
    while (end > start && isBlankAt(end - 1)) {
      end--;
    }
    return TextSelectionRange(
      startOffset: start,
      endOffset: end,
      isReversed: range.isReversed,
    );
  }

  void _alignSelections(EditorBuffer buffer, List<TextSelectionRange> ranges) {
    if (ranges.length < 2) return;
    final document = buffer.controller.document;
    int endColumn(TextSelectionRange range) =>
        document.positionForOffset(range.endOffset).column;
    final maxColumn = ranges.map(endColumn).reduce((a, b) => a > b ? a : b);
    final inserts = <int, int>{};
    for (final range in ranges) {
      final missing = maxColumn - endColumn(range);
      if (missing > 0) inserts[range.endOffset] = missing;
    }
    if (inserts.isEmpty) return;
    // Insert padding back-to-front as local range edits in one
    // transaction; earlier offsets stay valid while applying.
    buffer.controller.model.editTransaction((model) {
      for (final range in ranges.reversed) {
        final missing = inserts[range.endOffset] ?? 0;
        if (missing > 0) {
          model.replaceTextRange(
            startOffset: range.endOffset,
            endOffset: range.endOffset,
            replacement: ' ' * missing,
          );
        }
      }
    });
    buffer.controller.notifyModelChanged();
    var cumulative = 0;
    final newRanges = <TextSelectionRange>[];
    for (final range in ranges) {
      final missing = inserts[range.endOffset] ?? 0;
      newRanges.add(
        TextSelectionRange(
          startOffset: range.startOffset + cumulative,
          endOffset: range.endOffset + cumulative + missing,
          isReversed: range.isReversed,
        ),
      );
      cumulative += missing;
    }
    buffer.controller.setSelections(
      TextSelectionSet(
        newRanges,
        primaryOffset: buffer.controller.model.selections.primary?.activeOffset,
      ),
    );
    _messageOverride = 'Aligned ${ranges.length} selections';
  }

  /// Duplicates the primary selection onto the line below/above
  /// (Helix `C` / `Alt+C`), preserving its columns. The model's
  /// addCursorVertically only copies the cursor position.
  void _addCursorWithSelection(EditorBuffer buffer, {required bool below}) {
    final model = buffer.controller.model;
    final primary = model.selections.primary;
    if (primary == null) return;
    final document = buffer.controller.document;
    final start = document.positionForOffset(primary.startOffset);
    final end = document.positionForOffset(primary.endOffset);
    final targetLine = start.line + (below ? 1 : -1);
    if (targetLine < 0 || targetLine >= document.lineCount) return;
    final lineLength = document.lineLength(targetLine);
    final newStart = document.offsetForPosition(
      TextPosition(line: targetLine, column: start.column.clamp(0, lineLength)),
    );
    final newEnd = document.offsetForPosition(
      TextPosition(line: targetLine, column: end.column.clamp(0, lineLength)),
    );
    buffer.controller.setSelections(
      model.selections.add(
        TextSelectionRange.directional(
          anchorOffset: newStart,
          activeOffset: newEnd,
        ),
      ),
    );
  }

  runtime.Cmd _mergeSelections(EditorBuffer buffer) {
    final ranges = buffer.controller.model.selections.ranges;
    if (ranges.length < 2) return runtime.Cmd.none();
    final primary = buffer.controller.model.selections.primary!;
    final start = ranges.first.startOffset;
    final end = ranges.last.endOffset;
    buffer.controller.setSelections(
      TextSelectionSet([
        TextSelectionRange.directional(
          anchorOffset: primary.isReversed ? end : start,
          activeOffset: primary.isReversed ? start : end,
        ),
      ]),
    );
    _messageOverride = 'Merged ${ranges.length} selections';
    setState(() {});
    return runtime.Cmd.none();
  }

  runtime.Cmd _rotateSelectionContents(
    EditorBuffer buffer, {
    required bool forward,
  }) {
    final ranges = buffer.controller.model.selections.ranges;
    if (ranges.length < 2) return runtime.Cmd.none();
    final document = buffer.controller.document;
    // Only the selection contents are read (bounded by the
    // ranges); replacements apply back-to-front so earlier
    // offsets stay valid.
    final texts = [
      for (final range in ranges)
        document.graphemesInRange(
          startOffset: range.startOffset,
          endOffset: range.endOffset,
        ),
    ];
    final rotated = [
      for (var i = 0; i < texts.length; i++)
        texts[(i + (forward ? texts.length - 1 : 1)) % texts.length],
    ];
    buffer.controller.model.editTransaction((model) {
      for (var i = ranges.length - 1; i >= 0; i--) {
        model.replaceTextRange(
          startOffset: ranges[i].startOffset,
          endOffset: ranges[i].endOffset,
          replacement: rotated[i].join(),
        );
      }
    });
    buffer.controller.notifyModelChanged();
    final newRanges = <TextSelectionRange>[];
    var delta = 0;
    for (var i = 0; i < ranges.length; i++) {
      final newStart = ranges[i].startOffset + delta;
      delta += rotated[i].length - texts[i].length;
      newRanges.add(
        TextSelectionRange(
          startOffset: newStart,
          endOffset: newStart + rotated[i].length,
          isReversed: ranges[i].isReversed,
        ),
      );
    }
    buffer.controller.setSelections(TextSelectionSet(newRanges));
    _messageOverride = 'Rotated selection contents';
    setState(() {});
    return runtime.Cmd.none();
  }

  runtime.Cmd _selectNextOccurrence(EditorBuffer buffer) {
    final model = buffer.controller.model;
    if (!model.hasSelection) {
      final document = buffer.controller.document;
      final range = _wordAtOffset(document, model.cursorOffset);
      if (range == null || range.$1 >= range.$2) {
        _messageOverride = 'No word at cursor';
        setState(() {});
        return runtime.Cmd.none();
      }
      final start = document.positionForOffset(range.$1);
      final end = document.positionForOffset(range.$2);
      buffer.controller.setSelection(
        baseLine: start.line,
        baseColumn: start.column,
        extentLine: end.line,
        extentColumn: end.column,
      );
    }
    buffer.controller.dispatch(EditorCommandIds.addNextOccurrence);
    setState(() {});
    return runtime.Cmd.none();
  }

  /// Selects regex matches inside the current selections (`s` in
  /// visual mode, Helix `select_regex`), or splits each selection
  /// into pieces between matches (`S`, Helix `split_selection`).
  /// With no selection the whole document is the scope.
  runtime.Cmd _applyRegexSelection(String pattern, {required bool split}) {
    final buffer = _buffer;
    if (buffer == null) return runtime.Cmd.none();
    final RegExp regex;
    try {
      regex = RegExp(pattern);
    } on FormatException catch (error) {
      _messageOverride = 'Invalid regex: ${error.message}';
      setState(() {});
      return runtime.Cmd.none();
    }
    final document = buffer.controller.document;
    final hasSelection = buffer.controller.model.hasSelection;
    final scopes = hasSelection
        ? buffer.controller.model.selections.ranges
        : [TextSelectionRange(startOffset: 0, endOffset: document.length)];

    // UTF-16 <-> grapheme conversion without a whole-document
    // grapheme table (that table alone needed gigabytes on
    // multi-MB buffers). Selection scopes convert through a
    // scope-local table; the whole-document scope converts
    // through a per-line UTF-16 prefix built once on demand.
    Int32List? utf16LineStarts;
    Int32List utf16LineStartTable() {
      final existing = utf16LineStarts;
      if (existing != null) return existing;
      final prefix = Int32List(document.lineCount + 1);
      var total = 0;
      for (var i = 0; i < document.lineCount; i++) {
        prefix[i] = total;
        total += document.lineAt(i).length + 1;
      }
      prefix[document.lineCount] = document.lineCount == 0 ? 0 : total - 1;
      utf16LineStarts = prefix;
      return prefix;
    }

    int graphemeForUtf16(int utf16) {
      final prefix = utf16LineStartTable();
      var lo = 0;
      var hi = document.lineCount - 1;
      if (hi < 0) return 0;
      while (lo < hi) {
        final mid = (lo + hi + 1) ~/ 2;
        if (prefix[mid] <= utf16) {
          lo = mid;
        } else {
          hi = mid - 1;
        }
      }
      final inLine = utf16 - prefix[lo];
      var graphemes = 0;
      var units = 0;
      for (final grapheme in document.lineGraphemesAt(lo)) {
        if (units + grapheme.length > inLine) break;
        units += grapheme.length;
        graphemes++;
      }
      return document.lineStartOffset(lo) + graphemes;
    }

    int binarySearchOffset(Int32List offsets, int utf16) {
      var lo = 0;
      var hi = offsets.length - 1;
      while (lo < hi) {
        final mid = (lo + hi + 1) ~/ 2;
        if (offsets[mid] <= utf16) {
          lo = mid;
        } else {
          hi = mid - 1;
        }
      }
      return lo;
    }

    final result = <TextSelectionRange>[];
    for (final scope in scopes) {
      final slice = document.textInRange(
        startOffset: scope.startOffset,
        endOffset: scope.endOffset,
      );
      final int Function(int sliceUtf16) toGrapheme;
      if (hasSelection) {
        final scopeGraphemes = document.graphemesInRange(
          startOffset: scope.startOffset,
          endOffset: scope.endOffset,
        );
        final offsets = Int32List(scopeGraphemes.length + 1);
        for (var i = 0; i < scopeGraphemes.length; i++) {
          offsets[i + 1] = offsets[i] + scopeGraphemes[i].length;
        }
        toGrapheme = (u) => scope.startOffset + binarySearchOffset(offsets, u);
      } else {
        toGrapheme = graphemeForUtf16;
      }
      final matches = regex.allMatches(slice).toList();
      if (!split) {
        for (final match in matches) {
          if (match.end == match.start) continue;
          result.add(
            TextSelectionRange(
              startOffset: toGrapheme(match.start),
              endOffset: toGrapheme(match.end),
            ),
          );
        }
      } else {
        var cursor = scope.startOffset;
        for (final match in matches) {
          final matchStart = toGrapheme(match.start);
          final matchEnd = toGrapheme(match.end);
          if (matchStart > cursor) {
            result.add(
              TextSelectionRange(startOffset: cursor, endOffset: matchStart),
            );
          }
          cursor = matchEnd;
        }
        if (cursor < scope.endOffset) {
          result.add(
            TextSelectionRange(startOffset: cursor, endOffset: scope.endOffset),
          );
        }
      }
    }
    if (result.isEmpty) {
      _messageOverride = 'No matches';
      setState(() {});
      return runtime.Cmd.none();
    }
    buffer.controller.setSelections(TextSelectionSet(result));
    _messageOverride = split
        ? 'Split into ${result.length} selections'
        : 'Selected ${result.length} matches';
    setState(() {});
    return runtime.Cmd.none();
  }

  runtime.Cmd _handleMotion(EditorBuffer buffer, String name) {
    switch (name) {
      case 'nextDiagnostic':
        return _selectProblem(backwards: false);
      case 'prevDiagnostic':
        return _selectProblem(backwards: true);
      case 'nextParagraph':
      case 'prevParagraph':
        final forward = name == 'nextParagraph';
        final document = buffer.controller.document;
        final startLine = buffer.controller.line;
        bool isBlank(int line) =>
            line < 0 ||
            line >= document.lineCount ||
            document.lineAt(line).trim().isEmpty;
        var target = startLine;
        if (forward) {
          target = document.lineCount - 1;
          for (var line = startLine + 1; line < document.lineCount; line++) {
            if (isBlank(line)) {
              target = line;
              break;
            }
          }
        } else {
          target = 0;
          for (var line = startLine - 1; line >= 0; line--) {
            if (isBlank(line)) {
              target = line;
              break;
            }
          }
        }
        final offset = document.offsetForPosition(
          TextPosition(line: target, column: 0),
        );
        return _motionTo(buffer, offset);
      case 'nextFunction':
      case 'prevFunction':
      case 'nextBlock':
      case 'prevBlock':
        final forward = name.startsWith('next');
        final matches = (name == 'nextBlock' || name == 'prevBlock')
            ? TreeSitterNavigator.isBlockNodeKind
            : TreeSitterNavigator.isCallableDeclarationKind;
        final fromOffset = buffer.controller.model.cursorOffset;
        final navigatorFuture = _navigatorFuture ??=
            TreeSitterNavigator.initialize();
        final document = buffer.controller.document;
        return runtime.Cmd.perform(
          () async {
            final navigator = await navigatorFuture;
            return navigator.findNamed(
              languageId: buffer.file.language,
              document: document,
              fromOffset: fromOffset,
              forward: forward,
              matches: matches,
            );
          },
          onSuccess: (range) {
            return range == null
                ? const _SyntaxNavFailed()
                : _MotionTarget(buffer, range.startOffset);
          },
          onError: (error, _) => _EditorFailure(error),
        );
      default:
        return runtime.Cmd.none();
    }
  }

  runtime.Cmd _motionTo(EditorBuffer buffer, int offset) {
    final mode = buffer.modal.mode;
    final isVisual =
        mode == ModalEditingMode.visual || mode == ModalEditingMode.visualLine;
    if (!isVisual) _pushJump();
    return runtime.Cmd.delayed(
      Duration.zero,
      () => _MotionTarget(buffer, offset),
    );
  }

  ({String open, String close})? _surroundPair(String ch) => switch (ch) {
    '(' || ')' => (open: '(', close: ')'),
    '[' || ']' => (open: '[', close: ']'),
    '{' || '}' => (open: '{', close: '}'),
    '<' || '>' => (open: '<', close: '>'),
    '"' || "'" || '`' => (open: ch, close: ch),
    _ => null,
  };

  String? _surroundBaseFor(String ch) => switch (ch) {
    '(' || ')' => '(',
    '[' || ']' => '[',
    '{' || '}' => '{',
    '"' || "'" || '`' => ch,
    't' => 't',
    _ => null,
  };

  /// Finds the innermost surrounding pair around [center] among
  /// brackets, quotes, and tags. When [typeChar] is given, only
  /// pairs of that kind qualify. Returns (outerStart, outerEnd,
  /// innerStart, innerEnd) grapheme ranges.
  (int, int, int, int)? _findSurroundingPair(
    EditorBuffer buffer,
    int center,
    String? typeChar,
  ) {
    final document = buffer.controller.document;
    final candidates = <(int, int, int, int)>[];
    void consider(String? outerKind, (int, int)? Function(bool inner) resolve) {
      if (typeChar != null && outerKind != typeChar) return;
      final outer = resolve(false);
      final inner = resolve(true);
      if (outer == null || inner == null) return;
      if (outer.$1 <= center && center < outer.$2) {
        candidates.add((outer.$1, outer.$2, inner.$1, inner.$2));
      }
    }

    for (final base in ['(', '[', '{']) {
      consider(
        base,
        (inner) => _windowedTextObject(
          document,
          center,
          (window, local) => _bracketTextObject(window, local, base, inner, 1),
        ),
      );
    }
    for (final quote in ['"', "'", '`']) {
      consider(
        quote,
        (inner) => _quoteTextObject(buffer, center, quote, inner, 1),
      );
    }
    consider(
      't',
      (inner) => _windowedTextObject(
        document,
        center,
        (window, local) => _tagTextObject(window, local, inner, 1),
      ),
    );
    if (candidates.isEmpty) return null;
    candidates.sort((a, b) => (a.$2 - a.$1).compareTo(b.$2 - b.$1));
    return candidates.first;
  }

  /// Replaces grapheme range [start, end) with [replacement] and
  /// places the cursor at [start] (plus [cursorAdvance] graphemes).
  void _replaceGraphemeRange(
    EditorBuffer buffer,
    int start,
    int end,
    String replacement, {
    int cursorAdvance = 0,
  }) {
    buffer.controller.model.replaceTextRange(
      startOffset: start,
      endOffset: end,
      replacement: replacement,
    );
    buffer.controller.notifyModelChanged();
    final position = buffer.controller.document.positionForOffset(
      (start + cursorAdvance).clamp(0, buffer.controller.document.length),
    );
    buffer.controller.setCursor(position.line, position.column);
  }

  /// Applies a surround command (`ys<char>`, `ds<char>`,
  /// `cs<old><new>`, visual `ms`/`md`/`mr`).
  void _handleSurround(EditorBuffer buffer, String op, String chars) {
    final model = buffer.controller.model;
    final document = buffer.controller.document;
    final selectionRange = model.hasSelection
        ? (
            mathMin(
              document.offsetForPosition(
                TextPosition(
                  line: model.selectionBase!.line,
                  column: model.selectionBase!.column,
                ),
              ),
              document.offsetForPosition(
                TextPosition(
                  line: model.selectionExtent!.line,
                  column: model.selectionExtent!.column,
                ),
              ),
            ),
            mathMax(
              document.offsetForPosition(
                TextPosition(
                  line: model.selectionBase!.line,
                  column: model.selectionBase!.column,
                ),
              ),
              document.offsetForPosition(
                TextPosition(
                  line: model.selectionExtent!.line,
                  column: model.selectionExtent!.column,
                ),
              ),
            ),
          )
        : null;
    switch (op) {
      case 'add':
        final pair = chars.length == 1 ? _surroundPair(chars) : null;
        if (pair == null) {
          _messageOverride = 'Invalid surround character: $chars';
          return;
        }
        final range =
            selectionRange ?? _wordAtOffset(document, model.cursorOffset);
        if (range == null || range.$1 >= range.$2) {
          _messageOverride = 'Nothing to surround';
          return;
        }
        final inner = document.textInRange(
          startOffset: range.$1,
          endOffset: range.$2,
        );
        _replaceGraphemeRange(
          buffer,
          range.$1,
          range.$2,
          '${pair.open}$inner${pair.close}',
          cursorAdvance: pair.open.length,
        );
        _messageOverride = 'Surrounded with ${pair.open}${pair.close}';
      case 'delete' || 'replace':
        final isReplace = op == 'replace';
        final oldChar = isReplace && chars.length == 2 ? chars[0] : null;
        final newChar = isReplace ? chars[chars.length - 1] : null;
        final newPair = newChar == null ? null : _surroundPair(newChar);
        if (isReplace && newPair == null) {
          _messageOverride = 'Invalid surround character: $newChar';
          return;
        }
        final center = selectionRange == null
            ? model.cursorOffset
            : (selectionRange.$1 + selectionRange.$2) ~/ 2;
        final pair = _findSurroundingPair(
          buffer,
          center,
          oldChar == null ? null : _surroundBaseFor(oldChar),
        );
        if (pair == null) {
          _messageOverride = 'No surrounding pair found';
          return;
        }
        final inner = document.textInRange(
          startOffset: pair.$3,
          endOffset: pair.$4,
        );
        _replaceGraphemeRange(
          buffer,
          pair.$1,
          pair.$2,
          '${newPair?.open ?? ''}$inner${newPair?.close ?? ''}',
          cursorAdvance: newPair?.open.length ?? 0,
        );
        _messageOverride = isReplace
            ? 'Surrounding changed to ${newPair!.open}${newPair.close}'
            : 'Removed surrounding pair';
    }
  }

  int mathMin(int a, int b) => a < b ? a : b;
  int mathMax(int a, int b) => a > b ? a : b;

  /// Records the current cursor location in the jumplist
  /// (called before jumps so Ctrl+O returns here).
  void _pushJump() {
    final buffer = _buffer;
    if (buffer == null) return;
    final entry = (
      path: buffer.file.path,
      line: buffer.controller.line + 1,
      column: buffer.controller.column + 1,
    );
    if (_jumpIndex >= 0 &&
        _jumpIndex < _jumplist.length &&
        _jumplist[_jumpIndex] == entry) {
      return;
    }
    _jumplist.removeRange(_jumpIndex + 1, _jumplist.length);
    _jumplist.add(entry);
    _jumpIndex = _jumplist.length - 1;
    if (_jumplist.length > 100) {
      _jumplist.removeAt(0);
      _jumpIndex--;
    }
  }

  runtime.Cmd _jumpBy(int delta) {
    final target = _jumpIndex + delta;
    if (target < 0 || target >= _jumplist.length) {
      _messageOverride = delta < 0 ? 'No older jump' : 'No newer jump';
      setState(() {});
      return runtime.Cmd.none();
    }
    _jumpIndex = target;
    final entry = _jumplist[target];
    return _jumpToLocation(
      entry.path,
      entry.line,
      entry.column,
      pushCurrent: false,
    );
  }

  runtime.Cmd _jumpToLocation(
    String path,
    int line,
    int column, {
    bool pushCurrent = true,
  }) {
    if (pushCurrent) _pushJump();
    final existing = _bufferForCanonicalPath(path);
    return runtime.Cmd.perform(
      () async => existing ?? await _workspace.openPath(path),
      onSuccess: (buffer) => _JumpedLocation(buffer, line, column),
      onError: (error, _) => _EditorFailure(error),
    );
  }

  runtime.Cmd _handleMarkCommand(
    EditorBuffer buffer,
    ({String kind, String mark}) command,
  ) {
    if (command.kind == 'set') {
      _marks[command.mark] = (
        path: buffer.file.path,
        line: buffer.controller.line + 1,
        column: buffer.controller.column + 1,
      );
      _messageOverride =
          'Mark ${command.mark} set at ${buffer.file.relativePath}:${buffer.controller.line + 1}';
      return runtime.Cmd.none();
    }
    final mark = _marks[command.mark];
    if (mark == null) {
      _messageOverride = 'Mark not set: ${command.mark}';
      return runtime.Cmd.none();
    }
    return _jumpToLocation(mark.path, mark.line, mark.column);
  }

  /// Applies a modal text object (`diw`, `ci"`, `yi(`, `vaw`, …)
  /// resolved by [_textObjectRange]: yanks, deletes/changes, or
  /// visually selects the range.
  void _handleTextObject(
    EditorBuffer buffer, {
    required String operator,
    required String kind,
    required int count,
  }) {
    final range = _textObjectRange(buffer, kind, count);
    if (range == null) return;
    final (start, end) = range;
    final document = buffer.controller.document;
    final clampedStart = start.clamp(0, document.length);
    final clampedEnd = end.clamp(clampedStart, document.length);
    switch (operator) {
      case 'y':
        buffer.modal.setRegister(
          document.textInRange(
            startOffset: clampedStart,
            endOffset: clampedEnd,
          ),
          linewise: false,
        );
      case 'v':
        final startPos = document.positionForOffset(clampedStart);
        final endPos = document.positionForOffset(clampedEnd);
        buffer.controller.setSelection(
          baseLine: startPos.line,
          baseColumn: startPos.column,
          extentLine: endPos.line,
          extentColumn: endPos.column,
        );
      case 'd' || 'c':
        if (clampedStart == clampedEnd) return;
        final position = document.positionForOffset(clampedStart);
        buffer.controller.model.replaceTextRange(
          startOffset: clampedStart,
          endOffset: clampedEnd,
        );
        buffer.controller.notifyModelChanged();
        buffer.controller.setCursor(position.line, position.column);
    }
  }

  /// Resolves a text-object kind to a grapheme range
  /// `[start, end)` at the cursor, or null when no object applies.
  (int, int)? _textObjectRange(EditorBuffer buffer, String kind, int count) {
    final document = buffer.controller.document;
    if (document.length == 0 || kind.length != 2) return null;
    final cursor = buffer.controller.model.cursorOffset.clamp(
      0,
      document.length,
    );
    final inner = kind.startsWith('i');
    // Every object resolves locally: words/quotes within the
    // cursor line, sentences/paragraphs via document line
    // offsets, brackets/tags within a bounded grapheme window.
    return switch (kind.substring(1)) {
      'w' => _wordRangeAt(document, cursor, inner, count),
      '"' ||
      "'" ||
      '`' => _quoteTextObject(buffer, cursor, kind.substring(1), inner, count),
      't' => _windowedTextObject(
        document,
        cursor,
        (window, local) => _tagTextObject(window, local, inner, count),
      ),
      's' ||
      'p' => _blockTextObject(buffer, cursor, kind.substring(1), inner, count),
      '(' || '[' || '{' => _windowedTextObject(
        document,
        cursor,
        (window, local) =>
            _bracketTextObject(window, local, kind.substring(1), inner, count),
      ),
      _ => null,
    };
  }

  /// Sentence (`s`) and paragraph (`p`) text objects, resolved
  /// over the blank-line-delimited paragraph containing the cursor.
  (int, int)? _blockTextObject(
    EditorBuffer buffer,
    int cursor,
    String base,
    bool inner,
    int count,
  ) {
    final document = buffer.controller.document;
    final lineCount = document.lineCount;
    if (lineCount == 0) return null;
    int lineStart(int line) =>
        document.lineStartOffset(line.clamp(0, lineCount - 1));
    int lineEnd(int line) =>
        document.lineEndOffset(line.clamp(0, lineCount - 1));

    bool isBlank(int line) =>
        line < 0 || line >= lineCount || document.lineAt(line).trim().isEmpty;

    final cursorLine = document
        .positionForOffset(cursor.clamp(0, document.length))
        .line
        .clamp(0, lineCount - 1);
    var startLine = cursorLine;
    var endLine = cursorLine;
    if (!isBlank(cursorLine)) {
      while (startLine > 0 && !isBlank(startLine - 1)) {
        startLine--;
      }
      while (endLine < lineCount - 1 && !isBlank(endLine + 1)) {
        endLine++;
      }
      // A count extends over following paragraphs.
      var remaining = count;
      while (remaining > 1) {
        var probe = endLine + 1;
        while (probe < lineCount && isBlank(probe)) {
          probe++;
        }
        if (probe >= lineCount) break;
        endLine = probe;
        while (endLine < lineCount - 1 && !isBlank(endLine + 1)) {
          endLine++;
        }
        remaining--;
      }
    }

    final paragraphStart = lineStart(startLine);
    final paragraphEnd = lineEnd(endLine);
    if (base == 'p') {
      if (inner) return (paragraphStart, paragraphEnd);
      // Outer includes one adjacent blank line (following if
      // present, else preceding), like Vim's ap.
      if (endLine + 1 < lineCount && isBlank(endLine + 1)) {
        final outerEnd = endLine + 2 < lineCount
            ? document.lineStartOffset(endLine + 2)
            : document.length;
        return (paragraphStart, outerEnd);
      }
      if (isBlank(startLine - 1)) {
        return (lineStart(startLine - 1), paragraphEnd);
      }
      return (paragraphStart, paragraphEnd);
    }

    // Sentences within the paragraph: boundaries after [.!?]
    // followed by whitespace. The scan is bounded to a window
    // around the cursor for very large paragraphs (a blank-line
    // free multi-MB file is one giant paragraph); sentences at
    // the window edges may be truncated there.
    const maxScanGraphemes = 400000;
    final scanStart = paragraphEnd - paragraphStart > maxScanGraphemes
        ? mathMax(paragraphStart, cursor - maxScanGraphemes ~/ 2)
        : paragraphStart;
    final scanEnd = paragraphEnd - paragraphStart > maxScanGraphemes
        ? mathMin(paragraphEnd, scanStart + maxScanGraphemes)
        : paragraphEnd;
    final segment = document.graphemesInRange(
      startOffset: scanStart,
      endOffset: scanEnd,
    );
    final localCursor = cursor - scanStart;
    final sentences = <(int, int)>[];
    var sentenceStart = 0;
    while (sentenceStart < segment.length &&
        (segment[sentenceStart] == ' ' || segment[sentenceStart] == '\t')) {
      sentenceStart++;
    }
    var i = sentenceStart;
    while (i < segment.length) {
      final grapheme = segment[i];
      if (grapheme == '.' || grapheme == '!' || grapheme == '?') {
        final after = i + 1;
        if (after >= segment.length ||
            segment[after] == ' ' ||
            segment[after] == '\t' ||
            segment[after] == '\n') {
          sentences.add((sentenceStart, after));
          var next = after;
          while (next < segment.length &&
              (segment[next] == ' ' || segment[next] == '\t')) {
            next++;
          }
          sentenceStart = next;
          i = next;
          continue;
        }
      }
      i++;
    }
    if (sentenceStart < segment.length) {
      sentences.add((sentenceStart, segment.length));
    }
    if (sentences.isEmpty) return (paragraphStart, paragraphEnd);

    var chosen = sentences.indexWhere(
      (sentence) => sentence.$1 <= localCursor && localCursor < sentence.$2,
    );
    if (chosen < 0) {
      chosen = sentences.indexWhere((sentence) => sentence.$1 > localCursor);
    }
    if (chosen < 0) chosen = sentences.length - 1;
    final expanded = (chosen + count - 1).clamp(0, sentences.length - 1);
    final start = scanStart + sentences[chosen].$1;
    final end = scanStart + sentences[expanded].$2;
    if (inner) return (start, end);
    // Outer: trailing spaces/tabs within the paragraph, else
    // leading ones (indices local to the scanned segment).
    final localEnd = sentences[expanded].$2;
    var extended = localEnd;
    while (extended < segment.length &&
        (segment[extended] == ' ' || segment[extended] == '\t')) {
      extended++;
    }
    if (extended > localEnd) return (start, scanStart + extended);
    var extendedStart = sentences[chosen].$1;
    while (extendedStart > 0 &&
        (segment[extendedStart - 1] == ' ' ||
            segment[extendedStart - 1] == '\t')) {
      extendedStart--;
    }
    return (scanStart + extendedStart, end);
  }

  /// Tag text objects (`it`/`at`): innermost `<name>…</name>`
  /// pair around the cursor, matched by tag name with a stack.
  (int, int)? _tagTextObject(
    List<String> flat,
    int cursor,
    bool inner,
    int count,
  ) {
    bool isNameChar(String grapheme) {
      if (grapheme.length != 1) return false;
      final code = grapheme.codeUnitAt(0);
      return (code >= 0x41 && code <= 0x5a) ||
          (code >= 0x61 && code <= 0x7a) ||
          (code >= 0x30 && code <= 0x39) ||
          code == 0x2d ||
          code == 0x5f ||
          code == 0x3a;
    }

    // (openStart, openEnd, closeStart, closeEnd)
    final pairs = <(int, int, int, int)>[];
    final stack = <({String name, int start, int end})>[];
    var i = 0;
    while (i < flat.length) {
      if (flat[i] != '<') {
        i++;
        continue;
      }
      var j = i + 1;
      final closing = j < flat.length && flat[j] == '/';
      if (closing) j++;
      final nameStart = j;
      while (j < flat.length && isNameChar(flat[j])) {
        j++;
      }
      if (j == nameStart) {
        i++;
        continue;
      }
      var k = j;
      while (k < flat.length && flat[k] != '>') {
        k++;
      }
      if (k >= flat.length) break;
      final name = flat.sublist(nameStart, j).join();
      if (closing) {
        for (var depth = stack.length - 1; depth >= 0; depth--) {
          if (stack[depth].name == name) {
            final open = stack[depth];
            pairs.add((open.start, open.end, i, k + 1));
            stack.removeRange(depth, stack.length);
            break;
          }
        }
      } else if (!(k > j && flat[k - 1] == '/')) {
        stack.add((name: name, start: i, end: k + 1));
      }
      i = k + 1;
    }
    if (pairs.isEmpty) return null;
    final containing =
        pairs.where((pair) => pair.$1 <= cursor && cursor < pair.$4).toList()
          ..sort((a, b) => (a.$4 - a.$1).compareTo(b.$4 - b.$1));
    final (int, int, int, int) chosen;
    if (containing.isNotEmpty) {
      chosen = containing[(count - 1).clamp(0, containing.length - 1)];
    } else {
      final upcoming = pairs.where((pair) => pair.$1 > cursor).toList()
        ..sort((a, b) => a.$1.compareTo(b.$1));
      if (upcoming.isEmpty) return null;
      chosen = upcoming.first;
    }
    return inner ? (chosen.$2, chosen.$3) : (chosen.$1, chosen.$4);
  }

  /// Bounded grapheme window around [centerOffset] for
  /// bracket/tag scans: ±2000 logical lines around the cursor
  /// (the whole document when smaller). Bracket/tag pairs
  /// spanning more than the window are not found on very large
  /// documents — a bounded degradation replacing whole-document
  /// flattening (gigabytes of grapheme objects) on every
  /// text-object/surround invocation.
  ({List<String> graphemes, int base}) _graphemeWindow(
    TextDocument document,
    int centerOffset,
  ) {
    final center = centerOffset.clamp(0, document.length);
    final position = document.positionForOffset(center);
    const linesAround = 2000;
    final startLine = (position.line - linesAround).clamp(
      0,
      document.lineCount,
    );
    final endLine = (position.line + linesAround + 1).clamp(
      startLine,
      document.lineCount,
    );
    final start = startLine >= document.lineCount
        ? document.length
        : document.lineStartOffset(startLine);
    final end = endLine >= document.lineCount
        ? document.length
        : document.lineStartOffset(endLine);
    return (
      graphemes: document.graphemesInRange(startOffset: start, endOffset: end),
      base: start,
    );
  }

  /// Runs a window-based resolver (bracket/tag text objects)
  /// and translates its result to absolute document offsets.
  (int, int)? _windowedTextObject(
    TextDocument document,
    int cursor,
    (int, int)? Function(List<String> window, int localCursor) resolve,
  ) {
    final window = _graphemeWindow(document, cursor);
    final range = resolve(window.graphemes, cursor - window.base);
    if (range == null) return null;
    return (range.$1 + window.base, range.$2 + window.base);
  }

  /// Word text object resolved within the cursor's logical line
  /// (word objects never cross a newline), preserving the
  /// end-of-document/end-of-line behavior of the flat version.
  (int, int)? _wordRangeAt(
    TextDocument document,
    int cursor,
    bool inner,
    int count,
  ) {
    if (document.length == 0) return null;
    final at = document.positionForOffset(cursor.clamp(0, document.length));
    final lineStart = document.lineStartOffset(at.line);
    final lineLength = document.lineLength(at.line);
    if (at.column >= lineLength && at.line < document.lineCount - 1) {
      // Cursor on the newline grapheme itself: empty range there,
      // matching the flat implementation.
      return (lineStart + lineLength, lineStart + lineLength);
    }
    final range = _wordTextObject(
      document.lineGraphemesAt(at.line),
      at.column,
      inner,
      count,
    );
    if (range == null) return null;
    return (lineStart + range.$1, lineStart + range.$2);
  }

  // An inner word cannot cross a newline. Read only its logical line,
  // preserving the previous end-of-document and newline behavior.
  (int, int)? _wordAtOffset(TextDocument document, int offset) {
    if (document.length == 0) return null;
    final at = document.positionForOffset(offset.clamp(0, document.length - 1));
    if (at.column == document.lineLength(at.line)) return null;
    final range = _wordTextObject(
      document.lineGraphemesAt(at.line),
      at.column,
      true,
      1,
    );
    if (range == null) return null;
    final start = document.lineStartOffset(at.line);
    return (start + range.$1, start + range.$2);
  }

  (int, int)? _wordTextObject(
    List<String> flat,
    int cursor,
    bool inner,
    int count,
  ) {
    final at = cursor >= flat.length ? flat.length - 1 : cursor;
    if (flat[at] == '\n') return (at, at);
    final cls = _graphemeClass(flat[at]);
    var start = at;
    var end = at + 1;
    while (start > 0 &&
        _graphemeClass(flat[start - 1]) == cls &&
        flat[start - 1] != '\n') {
      start--;
    }
    while (end < flat.length &&
        _graphemeClass(flat[end]) == cls &&
        flat[end] != '\n') {
      end++;
    }
    // A count expands over following separator + word runs
    // (2diw deletes two words).
    var remaining = count;
    while (remaining > 1) {
      var next = end;
      while (next < flat.length &&
          _graphemeClass(flat[next]) == 0 &&
          flat[next] != '\n') {
        next++;
      }
      if (next >= flat.length || flat[next] == '\n') break;
      final nextClass = _graphemeClass(flat[next]);
      while (next < flat.length &&
          _graphemeClass(flat[next]) == nextClass &&
          flat[next] != '\n') {
        next++;
      }
      end = next;
      remaining--;
    }
    if (!inner) {
      var extended = end;
      while (extended < flat.length &&
          (flat[extended] == ' ' || flat[extended] == '\t')) {
        extended++;
      }
      if (extended > end) {
        end = extended;
      } else {
        while (start > 0 &&
            (flat[start - 1] == ' ' || flat[start - 1] == '\t')) {
          start--;
        }
      }
    }
    return (start, end);
  }

  // Quote objects are line-local: read only the cursor line's
  // graphemes instead of the whole document.
  (int, int)? _quoteTextObject(
    EditorBuffer buffer,
    int cursor,
    String quote,
    bool inner,
    int count,
  ) {
    final document = buffer.controller.document;
    final line = buffer.controller.line;
    final graphemes = document.lineGraphemesAt(line);
    final positions = <int>[];
    for (var i = 0; i < graphemes.length; i++) {
      if (graphemes[i] == quote && !(i > 0 && graphemes[i - 1] == '\\')) {
        positions.add(i);
      }
    }
    if (positions.length < 2) return null;
    final localCursor = cursor - document.lineStartOffset(line);
    final pairCount = positions.length ~/ 2;
    int? chosen;
    for (var pair = 0; pair < pairCount; pair++) {
      if (positions[pair * 2] <= localCursor &&
          localCursor <= positions[pair * 2 + 1]) {
        chosen = pair;
        break;
      }
    }
    // Not inside a pair: jump to the next quoted string on the line.
    chosen ??= switch (positions.indexWhere((p) => p > localCursor)) {
      final index when index >= 0 => index ~/ 2,
      _ => null,
    };
    if (chosen == null) return null;
    final expanded = (chosen + count - 1).clamp(0, pairCount - 1);
    final open = positions[expanded * 2];
    final close = positions[expanded * 2 + 1];
    final lineStart = document.lineStartOffset(line);
    return inner
        ? (lineStart + open + 1, lineStart + close)
        : (lineStart + open, lineStart + close + 1);
  }

  (int, int)? _bracketTextObject(
    List<String> flat,
    int cursor,
    String open,
    bool inner,
    int count,
  ) {
    final close = switch (open) {
      '(' => ')',
      '[' => ']',
      _ => '}',
    };
    final stack = <int>[];
    final pairs = <(int, int)>[];
    for (var i = 0; i < flat.length; i++) {
      if (flat[i] == open) {
        stack.add(i);
      } else if (flat[i] == close && stack.isNotEmpty) {
        pairs.add((stack.removeLast(), i));
      }
    }
    if (pairs.isEmpty) return null;
    final containing =
        pairs.where((pair) => pair.$1 <= cursor && cursor <= pair.$2).toList()
          ..sort((a, b) => (a.$2 - a.$1).compareTo(b.$2 - b.$1));
    final int pairOpen;
    final int pairClose;
    if (containing.isNotEmpty) {
      (pairOpen, pairClose) =
          containing[(count - 1).clamp(0, containing.length - 1)];
    } else {
      final upcoming = pairs.where((pair) => pair.$1 > cursor).toList()
        ..sort((a, b) => a.$1.compareTo(b.$1));
      if (upcoming.isEmpty) return null;
      (pairOpen, pairClose) = upcoming.first;
    }
    return inner ? (pairOpen + 1, pairClose) : (pairOpen, pairClose + 1);
  }

  int _wordRightOffset(TextDocument document, int from, int count) {
    var offset = from.clamp(0, document.length);
    for (var i = 0; i < count; i++) {
      while (offset < document.length &&
          _graphemeClass(document.graphemeAt(offset)!) == 0) {
        offset++;
      }
      if (offset >= document.length) break;
      final cls = _graphemeClass(document.graphemeAt(offset)!);
      while (offset < document.length &&
          _graphemeClass(document.graphemeAt(offset)!) == cls) {
        offset++;
      }
    }
    return offset;
  }

  int _wordLeftOffset(TextDocument document, int from, int count) {
    var offset = from.clamp(0, document.length);
    for (var i = 0; i < count; i++) {
      while (offset > 0 &&
          _graphemeClass(document.graphemeAt(offset - 1)!) == 0) {
        offset--;
      }
      if (offset <= 0) break;
      final cls = _graphemeClass(document.graphemeAt(offset - 1)!);
      while (offset > 0 &&
          _graphemeClass(document.graphemeAt(offset - 1)!) == cls) {
        offset--;
      }
    }
    return offset;
  }

  int _graphemeClass(String grapheme) {
    if (grapheme == ' ' || grapheme == '\t' || grapheme == '\n') return 0;
    if (grapheme.length == 1) {
      final code = grapheme.codeUnitAt(0);
      if ((code >= 0x41 && code <= 0x5a) ||
          (code >= 0x61 && code <= 0x7a) ||
          (code >= 0x30 && code <= 0x39) ||
          code == 0x5f ||
          code == 0x24) {
        return 1;
      }
    }
    return 2;
  }

  runtime.Cmd _openBufferSearch() {
    final buffer = _buffer;
    if (buffer == null) return runtime.Cmd.none();
    _bufferSearchController.text =
        buffer.controller.model.searchQuery?.pattern ?? '';
    setState(() {
      _bufferSearchOpen = true;
      _filePromptOpen = false;
      _references = null;
      _documentSymbols = null;
      _codeActions = null;
      _activity = 'SEARCH  ${DotChars.bullet}  enter search, esc cancel';
    });
    return runtime.Cmd.delayed(
      Duration.zero,
      () => const _BufferSearchFocusRequest(),
    );
  }

  void _startBufferSearch(String query) {
    final buffer = _buffer;
    if (buffer == null) return;
    final model = buffer.controller.model;
    final cursor = model.cursorOffset;
    model.startSearch(TextSearchQuery(pattern: query, caseSensitive: false));
    final matches = model.searchMatches;
    if (matches.isEmpty) {
      setState(() => _activity = 'No matches for "$query"');
      return;
    }
    // Advance to the first match at or after the original cursor.
    var guard = matches.length;
    while (guard-- > 0) {
      final active = model.activeSearchMatch;
      if (active != null && active.startOffset >= cursor) break;
      if (!model.selectSearchMatch(forward: true)) break;
    }
    setState(
      () => _activity =
          '${matches.length} match${matches.length == 1 ? '' : 'es'} for "$query"',
    );
  }

  runtime.Cmd _armMacroRecording(String name) {
    final trimmed = name.trim();
    if (trimmed.length != 1 || !RegExp(r'[a-z]').hasMatch(trimmed)) {
      setState(() => _activity = 'Register must be a-z');
      return runtime.Cmd.none();
    }
    _macroRecording = trimmed;
    _macros[trimmed] = [];
    setState(() => _activity = 'Recording macro @$trimmed${EllipsisChars.horizontal}');
    return runtime.Cmd.none();
  }

  runtime.Cmd _openFilePrompt(_FilePromptMode mode) {
    final buffer = _buffer;
    if ((mode == _FilePromptMode.rename ||
            mode == _FilePromptMode.conditionalBreakpoint ||
            mode == _FilePromptMode.logPoint ||
            mode == _FilePromptMode.selectRegex ||
            mode == _FilePromptMode.splitRegex) &&
        buffer == null) {
      setState(() => _activity = 'No active buffer');
      return runtime.Cmd.none();
    }
    _filePromptController.text = mode == _FilePromptMode.rename
        ? buffer!.file.relativePath
        : '';
    setState(() {
      _filePromptMode = mode;
      _filePromptOpen = true;
      _renameOpen = false;
      _bufferSearchOpen = false;
      _activity = switch (mode) {
        _FilePromptMode.create => 'NEW FILE  ${DotChars.bullet}  enter create, esc cancel',
        _FilePromptMode.rename => 'RENAME FILE  ${DotChars.bullet}  enter apply, esc cancel',
        _FilePromptMode.commit => 'GIT COMMIT  ${DotChars.bullet}  enter commit, esc cancel',
        _FilePromptMode.conditionalBreakpoint =>
          'CONDITIONAL BREAKPOINT  ${DotChars.bullet}  enter condition, esc cancel',
        _FilePromptMode.logPoint =>
          'LOGPOINT  ${DotChars.bullet}  enter log message, esc cancel',
        _FilePromptMode.watch => 'ADD WATCH  ${DotChars.bullet}  enter expression, esc cancel',
        _FilePromptMode.selectRegex =>
          'SELECT REGEX  ${DotChars.bullet}  enter pattern, esc cancel',
        _FilePromptMode.splitRegex =>
          'SPLIT REGEX  ${DotChars.bullet}  enter pattern, esc cancel',
        _FilePromptMode.macroRecord =>
          'RECORD MACRO  ${DotChars.bullet}  enter register, esc cancel',
        _FilePromptMode.macroReplay =>
          'REPLAY MACRO  ${DotChars.bullet}  enter register, esc cancel',
        _FilePromptMode.tsSubstitute =>
          'TREE-SITTER SUBSTITUTE  ${DotChars.bullet}  enter kind + replacement, esc cancel',
      };
    });
    return runtime.Cmd.delayed(
      Duration.zero,
      () => const _FilePromptFocusRequest(),
    );
  }

  runtime.Cmd _submitFilePrompt(String path) {
    return switch (_filePromptMode) {
      _FilePromptMode.create => runtime.Cmd.perform(
        () async {
          final entry = await _workspace.createFile(path);
          return _workspace.open(entry);
        },
        onSuccess: _BufferOpened.new,
        onError: (error, _) => _EditorFailure(error),
      ),
      _FilePromptMode.rename => _renameActiveFile(path),
      _FilePromptMode.commit => _commitGit(path),
      _FilePromptMode.conditionalBreakpoint => _toggleBreakpointAt(
        _buffer!.file.path,
        _buffer!.controller.line + 1,
        condition: path,
      ),
      _FilePromptMode.logPoint => _toggleBreakpointAt(
        _buffer!.file.path,
        _buffer!.controller.line + 1,
        logMessage: path,
      ),
      _FilePromptMode.watch => _addWatch(path),
      _FilePromptMode.selectRegex => _applyRegexSelection(path, split: false),
      _FilePromptMode.splitRegex => _applyRegexSelection(path, split: true),
      _FilePromptMode.macroRecord => _armMacroRecording(path),
      _FilePromptMode.macroReplay => _replayMacro(path.trim()),
      _FilePromptMode.tsSubstitute => _treeSitterSubstituteFromInput(path),
    };
  }

  runtime.Cmd _renameActiveFile(String path) {
    final buffer = _buffer;
    if (buffer == null) return runtime.Cmd.none();
    final oldPath = buffer.file.path;
    return runtime.Cmd.perform(
      () async {
        await _workspace.renameFile(buffer, path);
        return buffer;
      },
      onSuccess: (_) => _FileRenamed(buffer, oldPath),
      onError: (error, _) => _EditorFailure(error),
    );
  }

  runtime.Cmd _requestDeleteFile() {
    final buffer = _buffer;
    if (buffer == null) return runtime.Cmd.none();
    final decision = w.showDialog<_DeleteFileAction>(
      context: context,
      barrierDismissible: true,
      builder: (_) => _DeleteConfirmDialog(file: buffer.file),
    );
    return runtime.Cmd.perform(
      () async {
        final action = await decision;
        if (action != _DeleteFileAction.delete) return false;
        await _workspace.deleteFile(buffer.file);
        return true;
      },
      onSuccess: (deleted) => deleted
          ? _FileDeleted(buffer)
          : _WorkspaceChanged(const EditorWorkspaceEvent()),
      onError: (error, _) => _EditorFailure(error),
    );
  }

  runtime.Cmd _openSettings() {
    setState(() {
      _settingsOpen = true;
      _settingsIndex = 0;
      _exPromptOpen = false;
      _filePromptOpen = false;
      _renameOpen = false;
      _bufferSearchOpen = false;
      _activity = 'SETTINGS  ${DotChars.bullet}  ${Arrows.up}${Arrows.down} select, enter apply, esc close';
    });
    return runtime.Cmd.none();
  }

  runtime.Cmd _applySettingsItem(int index) {
    switch (index) {
      case 0:
        final next = !_settings.showLineNumbers;
        return _applySettings(
          _settings.copyWith(showLineNumbers: next),
          activity: 'Line numbers ${next ? 'on' : 'off'}',
        );
      case 1:
        final next = !_settings.softWrap;
        return _applySettings(
          _settings.copyWith(softWrap: next),
          activity: 'Soft wrap ${next ? 'on' : 'off'}',
        );
      case 3:
        final next = !_settings.showInlayHints;
        return _setInlayHintsEnabled(next);
      case 2:
        final names = PresetThemes.names;
        final current = names.indexWhere(
          (name) => name.toLowerCase() == _settings.theme.toLowerCase(),
        );
        final next = names[(current + 1) % names.length];
        return _applySettings(
          _settings.copyWith(theme: next),
          activity: 'Theme: $next',
        );
      default:
        return runtime.Cmd.none();
    }
  }

  /// Resolves an ex range spec to 0-based inclusive line bounds.
  (int, int)? _resolveExRange(String? first, String? second) {
    final buffer = _buffer;
    if (buffer == null) return null;
    final lastLine = buffer.controller.document.lineCount - 1;
    int lineFor(String spec) =>
        spec == '%' ? -1 : (int.parse(spec) - 1).clamp(0, lastLine);
    if (first == '%' || second == '%') return (0, lastLine);
    if (first == null) {
      final current = buffer.controller.line.clamp(0, lastLine);
      return (current, current);
    }
    final start = lineFor(first);
    if (second == null) return (start, start);
    final end = lineFor(second);
    return start <= end ? (start, end) : (end, start);
  }

  runtime.Cmd _exRangeDelete(String? first, String? second) {
    final buffer = _buffer;
    final range = _resolveExRange(first, second);
    if (buffer == null || range == null) return runtime.Cmd.none();
    final lines = buffer.controller.text.split('\n');
    final (start, end) = range;
    lines.removeRange(start, (end + 1).clamp(start + 1, lines.length));
    if (lines.isEmpty) lines.add('');
    buffer.controller.text = lines.join('\n');
    buffer.controller.setCursor(start.clamp(0, lines.length - 1), 0);
    setState(() => _activity = 'Deleted ${end - start + 1} line(s)');
    return runtime.Cmd.none();
  }

  runtime.Cmd _exSubstitute(String? first, String? second, String rest) {
    final buffer = _buffer;
    final range = _resolveExRange(first, second);
    if (buffer == null || range == null) return runtime.Cmd.none();
    final delimiter = rest[1];
    final parts = rest.substring(2).split(delimiter);
    if (parts.length < 2) {
      setState(() => _activity = 'Invalid substitute: $rest');
      return runtime.Cmd.none();
    }
    final pattern = parts[0];
    final replacement = parts[1];
    final global = parts.length > 2 && parts[2].contains('g');
    final RegExp regex;
    try {
      regex = RegExp(pattern);
    } on FormatException catch (error) {
      setState(() => _activity = 'Invalid pattern: ${error.message}');
      return runtime.Cmd.none();
    }
    final lines = buffer.controller.text.split('\n');
    final (start, end) = range;
    var substitutions = 0;
    var touchedLines = 0;
    String expand(Match match) =>
        replacement.replaceAll('&', match.group(0) ?? '');
    for (var line = start; line <= end && line < lines.length; line++) {
      final original = lines[line];
      final updated = global
          ? original.replaceAllMapped(regex, (match) {
              substitutions++;
              return expand(match);
            })
          : original.replaceFirstMapped(regex, (match) {
              substitutions++;
              return expand(match);
            });
      if (updated != original) {
        lines[line] = updated;
        touchedLines++;
      }
    }
    buffer.controller.text = lines.join('\n');
    setState(
      () =>
          _activity = '$substitutions substitution(s) on $touchedLines line(s)',
    );
    return runtime.Cmd.none();
  }

  runtime.Cmd _setInlayHintsEnabled(bool enabled) {
    _workspace.inlayHintsEnabled = enabled;
    final cmd = _applySettings(
      _settings.copyWith(showInlayHints: enabled),
      activity: 'Inlay hints ${enabled ? 'on' : 'off'}',
    );
    if (!enabled) {
      for (final buffer in _workspace.openBuffers) {
        buffer.controller.setInlineVirtualLayer('inlay', const []);
      }
    } else {
      for (final buffer in _workspace.openBuffers) {
        unawaited(_workspace.refreshInlayHints(buffer));
      }
    }
    return cmd;
  }

  /// Runs [command] in the terminal panel (:!cmd).
  runtime.Cmd _runShellCommand(String command) {
    if (_terminals.isEmpty) {
      _newTerminal();
      if (_terminalFailure != null || _terminals.isEmpty) {
        setState(() => _activity = 'Unable to start terminal');
        return runtime.Cmd.none();
      }
    }
    final terminal = _activeTerminal ?? _terminals.last;
    final index = _terminals.indexOf(terminal);
    terminal.pty.write('$command\n');
    _updateConfig(
      _config.showPanel(EditorPanel.terminal, terminalIndex: index),
    );
    setState(() => _activity = 'Ran: $command');
    _focus.requestFocus(terminal.focusId);
    return runtime.Cmd.none();
  }

  /// Pipes the ex range through a shell command (:2,4!cmd).
  runtime.Cmd _exFilter(String? first, String? second, String command) {
    final buffer = _buffer;
    final range = _resolveExRange(first, second);
    if (buffer == null || range == null) return runtime.Cmd.none();
    final lines = buffer.controller.text.split('\n');
    final (startLine, endLine) = range;
    final input = lines
        .sublist(startLine, (endLine + 1).clamp(startLine + 1, lines.length))
        .join('\n');
    setState(() => _activity = 'Filtering through: $command');
    return runtime.Cmd.perform(
      () async {
        final process = await Process.start('sh', ['-c', command]);
        process.stdin.write(input.endsWith('\n') ? input : '$input\n');
        await process.stdin.close();
        final output = await process.stdout.transform(utf8.decoder).join();
        final code = await process.exitCode;
        return (output, code);
      },
      onSuccess: (result) =>
          _ShellFilterResult(buffer, startLine, endLine, result.$1, result.$2),
      onError: (error, _) => _EditorFailure(error),
    );
  }

  /// Sorts lines in the ex range (:sort with r/everse, u/unique).
  runtime.Cmd _exSort(String? first, String? second, String flags) {
    final buffer = _buffer;
    final range = _resolveExRange(first ?? '%', second ?? '%');
    if (buffer == null || range == null) return runtime.Cmd.none();
    final lines = buffer.controller.text.split('\n');
    final (rawStart, rawEnd) = range;
    // A trailing newline produces a phantom empty final line in
    // the split; exclude it from sorting.
    final total = lines.isNotEmpty && lines.last.isEmpty
        ? lines.length - 1
        : lines.length;
    if (total <= 0) return runtime.Cmd.none();
    final startLine = rawStart.clamp(0, total - 1);
    final endLine = rawEnd.clamp(startLine, total - 1);
    final slice = lines.sublist(startLine, endLine + 1)
      ..sort((a, b) => flags.contains('r') ? b.compareTo(a) : a.compareTo(b));
    final sorted = flags.contains('u')
        ? [
            for (var i = 0; i < slice.length; i++)
              if (i == 0 || slice[i] != slice[i - 1]) slice[i],
          ]
        : slice;
    lines.replaceRange(startLine, endLine + 1, sorted);
    buffer.controller.text = lines.join('\n');
    buffer.controller.setCursor(startLine, 0);
    setState(() => _activity = 'Sorted ${slice.length} line(s)');
    return runtime.Cmd.none();
  }

  runtime.Cmd _openExPrompt() {
    _exPromptController.text = '';
    setState(() {
      _exPromptOpen = true;
      _filePromptOpen = false;
      _renameOpen = false;
      _bufferSearchOpen = false;
      _activity = 'EX COMMAND  ${DotChars.bullet}  enter run, esc cancel';
    });
    return runtime.Cmd.delayed(Duration.zero, () => const _ExFocusRequest());
  }

  /// Executes an ex command line: w, q, qa, wq, q!, qa!, e [path],
  /// set number/nonumber, noh.
  runtime.Cmd _submitExCommand(String input) {
    // Range forms first: `2,4d`, `%d`, `s/a/b/`, `2,4s/a/b/g`.
    final rangeMatch = RegExp(r'^(\d+|%)?(?:,(\d+|%))?\s*(.*)$')
        .firstMatch(input.trim());
    final rest = rangeMatch?.group(3) ?? '';
    if (rangeMatch != null &&
        (rangeMatch.group(1) != null || rangeMatch.group(2) != null)) {
      if (rest == 'd') {
        return _exRangeDelete(rangeMatch.group(1), rangeMatch.group(2));
      }
    }
    if (rest.startsWith('!')) {
      final shellCommand = rest.substring(1).trim();
      if (shellCommand.isEmpty) return runtime.Cmd.none();
      if (rangeMatch?.group(1) != null) {
        return _exFilter(
          rangeMatch!.group(1),
          rangeMatch.group(2),
          shellCommand,
        );
      }
      return _runShellCommand(shellCommand);
    }
    if (rest == 'sort' || rest.startsWith('sort ')) {
      return _exSort(
        rangeMatch?.group(1),
        rangeMatch?.group(2),
        rest.substring(4).trim(),
      );
    }
    if (rest.startsWith('s') &&
        rest.length > 2 &&
        !RegExp(r'[A-Za-z0-9]').hasMatch(rest[1])) {
      return _exSubstitute(rangeMatch?.group(1), rangeMatch?.group(2), rest);
    }
    final parts = input
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return runtime.Cmd.none();
    final command = parts.first;
    final arg = parts.length > 1 ? parts.sublist(1).join(' ') : '';
    switch (command) {
      case 'w':
        return _save();
      case 'wa':
        return _saveAll();
      case 'saveas':
        if (arg.isEmpty) {
          setState(() => _activity = 'Usage: saveas <path>');
          return runtime.Cmd.none();
        }
        return _saveAsActive(arg);
      case 'q':
        // Close the active buffer; quit the app when it is the last.
        if (_workspace.openBuffers.length > 1) return _closeActive();
        return _requestQuit();
      case 'qa':
        return _requestQuit();
      case 'q!' || 'qa!':
        return _shutdownAndQuit();
      case 'wq':
        final buffer = _workspace.activeBuffer;
        if (buffer == null) {
          setState(() => _activity = 'No active buffer');
          return runtime.Cmd.none();
        }
        return runtime.Cmd.perform(
          () async {
            await _workspace.saveActive();
            return buffer;
          },
          onSuccess: _ExWqDone.new,
          onError: (error, _) => _EditorFailure(error),
        );
      case 'e':
        final target = arg.isEmpty ? _workspace.activeBuffer?.file.path : arg;
        if (target == null || target.isEmpty) {
          setState(() => _activity = 'No file specified');
          return runtime.Cmd.none();
        }
        return runtime.Cmd.perform(
          () => _workspace.openPath(target),
          onSuccess: _BufferOpened.new,
          onError: (error, _) => _EditorFailure(error),
        );
      case 'split' || 'sp':
        return _exSplit(arg, sideBySide: false);
      case 'vsplit' || 'vsp':
        return _exSplit(arg, sideBySide: true);
      case 'only':
        return _onlyPane();
      case 'close':
        return _closePane();
      case 'set':
        return _submitSetCommand(arg);
      case 'pwd':
        setState(() => _activity = _workspace.root);
        return runtime.Cmd.none();
      case 'run':
        return _runCurrentFile();
      case 'debug':
        return _debugStartContinue();
      case 'Git':
        return _showGitPanel();
      case 'ts-subtree' || 'tree-sitter-subtree':
        return _showSyntaxSubtree();
      case 'tssub':
        if (arg.isEmpty) {
          setState(() => _activity = 'Usage: tssub <kind> <replacement>');
          return runtime.Cmd.none();
        }
        return _treeSitterSubstituteFromInput(arg);
      case 'GitCommit':
        return arg.isEmpty
            ? _openFilePrompt(_FilePromptMode.commit)
            : _commitGit(arg);
      case 'noh' || 'nohlsearch':
        _buffer?.controller.model.closeSearch();
        setState(() => _activity = 'Search highlights cleared');
        return runtime.Cmd.none();
      default:
        setState(() => _activity = 'Unknown command: $command');
        return runtime.Cmd.none();
    }
  }

  runtime.Cmd _exSplit(String arg, {required bool sideBySide}) {
    if (arg.isEmpty) return _splitPane(sideBySide: sideBySide);
    // Capture the focused pane's buffer now: opening the target
    // activates it in the workspace, and the build-time focused-
    // leaf sync would retarget the old pane to it before
    // _SplitOpened runs.
    final restorePath =
        _findSplitLeaf(_splitRoot, _focusedSplitId)?.bufferPath ??
        _buffer?.file.path;
    return runtime.Cmd.perform(
      () => _workspace.openPath(arg),
      onSuccess: (buffer) => _SplitOpened(
        buffer,
        sideBySide: sideBySide,
        restorePath: restorePath,
      ),
      onError: (error, _) => _EditorFailure(error),
    );
  }

  runtime.Cmd _applySettings(EditorSettings next, {required String activity}) {
    setState(() {
      _settings = next;
      _activity = activity;
    });
    // Fire-and-forget persistence (best-effort).
    unawaited(_settings.save(EditorSettings.pathFor(_workspace.root)));
    return runtime.Cmd.none();
  }

  runtime.Cmd _submitSetCommand(String arg) {
    if (arg.startsWith('debugadapter ')) {
      final command = arg.substring('debugadapter '.length).trim();
      if (command.isEmpty) {
        setState(() => _activity = 'Usage: set debugadapter <command>');
        return runtime.Cmd.none();
      }
      return _applySettings(
        _settings.copyWith(debugAdapter: command),
        activity: 'Debug adapter: $command',
      );
    }
    if (arg.startsWith('theme ')) {
      final name = arg.substring(6).trim();
      final canonical = PresetThemes.names.where(
        (candidate) => candidate.toLowerCase() == name.toLowerCase(),
      );
      if (canonical.isEmpty) {
        setState(() => _activity = 'Unknown theme: $name');
        return runtime.Cmd.none();
      }
      return _applySettings(
        _settings.copyWith(theme: canonical.first),
        activity: 'Theme: ${canonical.first}',
      );
    }
    switch (arg) {
      case 'inlayhints':
        return _setInlayHintsEnabled(true);
      case 'noinlayhints':
        return _setInlayHintsEnabled(false);
      case 'number':
        return _applySettings(
          _settings.copyWith(showLineNumbers: true),
          activity: 'set number',
        );
      case 'nonumber':
        return _applySettings(
          _settings.copyWith(showLineNumbers: false),
          activity: 'set nonumber',
        );
      case 'wrap':
        return _applySettings(
          _settings.copyWith(softWrap: true),
          activity: 'set wrap',
        );
      case 'nowrap':
        return _applySettings(
          _settings.copyWith(softWrap: false),
          activity: 'set nowrap',
        );
      default:
        setState(() => _activity = 'Unknown option: set $arg');
        return runtime.Cmd.none();
    }
  }

  List<CommandPaletteItem> _paletteItems() {
    return [
      const CommandPaletteItem(
        id: 'file.save',
        label: 'Save File',
        description: 'Write the active buffer to disk',
        shortcut: 'Ctrl+S',
        group: 'File',
        tags: ['write', 'persist'],
        payload: _PaletteAction.save,
      ),
      const CommandPaletteItem(
        id: 'file.new',
        label: 'New File...',
        description: 'Create a file in the workspace and open it',
        group: 'File',
        tags: ['create', 'add'],
        payload: _PaletteAction.newFile,
      ),
      const CommandPaletteItem(
        id: 'file.rename',
        label: 'Rename File...',
        description: 'Rename the active buffer file on disk',
        group: 'File',
        tags: ['move', 'rename'],
        payload: _PaletteAction.renameFile,
      ),
      const CommandPaletteItem(
        id: 'file.delete',
        label: 'Delete File...',
        description: 'Delete the active buffer file from disk',
        group: 'File',
        tags: ['remove', 'delete'],
        payload: _PaletteAction.deleteFile,
      ),
      const CommandPaletteItem(
        id: 'file.close',
        label: 'Close File',
        description: 'Close the active clean buffer',
        shortcut: 'Ctrl+W',
        group: 'File',
        tags: ['buffer', 'tab'],
        payload: _PaletteAction.close,
      ),
      const CommandPaletteItem(
        id: 'file.saveAndClose',
        label: 'Save and Close File',
        description: 'Save the active buffer, then close it',
        group: 'File',
        tags: ['write', 'buffer', 'tab'],
        payload: _PaletteAction.saveAndClose,
      ),
      const CommandPaletteItem(
        id: 'buffer.next',
        label: 'Next Buffer',
        shortcut: 'Ctrl+Tab',
        group: 'Navigation',
        tags: ['tab', 'file'],
        payload: _PaletteAction.nextBuffer,
      ),
      const CommandPaletteItem(
        id: 'buffer.previous',
        label: 'Previous Buffer',
        shortcut: 'Ctrl+Shift+Tab',
        group: 'Navigation',
        tags: ['tab', 'file'],
        payload: _PaletteAction.previousBuffer,
      ),
      const CommandPaletteItem(
        id: 'edit.undo',
        label: 'Undo',
        shortcut: 'u / Ctrl+Z',
        group: 'Edit',
        payload: _PaletteAction.undo,
      ),
      const CommandPaletteItem(
        id: 'edit.redo',
        label: 'Redo',
        shortcut: 'Ctrl+R',
        group: 'Edit',
        payload: _PaletteAction.redo,
      ),
      const CommandPaletteItem(
        id: 'problem.next',
        label: 'Next Problem',
        shortcut: 'F8',
        group: 'Diagnostics',
        tags: ['diagnostic', 'error', 'warning'],
        payload: _PaletteAction.nextProblem,
      ),
      const CommandPaletteItem(
        id: 'problem.previous',
        label: 'Previous Problem',
        shortcut: 'Shift+F8',
        group: 'Diagnostics',
        tags: ['diagnostic', 'error', 'warning'],
        payload: _PaletteAction.previousProblem,
      ),
      const CommandPaletteItem(
        id: 'language.hover',
        label: 'Show Hover Documentation',
        shortcut: 'K',
        group: 'Language',
        tags: ['lsp', 'type', 'documentation'],
        payload: _PaletteAction.hover,
      ),
      const CommandPaletteItem(
        id: 'language.definition',
        label: 'Go to Definition',
        shortcut: 'gd',
        group: 'Language',
        tags: ['lsp', 'navigation', 'symbol'],
        payload: _PaletteAction.goToDefinition,
      ),
      const CommandPaletteItem(
        id: 'language.declaration',
        label: 'Go to Declaration',
        shortcut: 'gD',
        group: 'Language',
        tags: ['lsp', 'navigation', 'symbol'],
        payload: _PaletteAction.goToDeclaration,
      ),
      const CommandPaletteItem(
        id: 'language.typeDefinition',
        label: 'Go to Type Definition',
        shortcut: 'gt',
        group: 'Language',
        tags: ['lsp', 'navigation', 'symbol'],
        payload: _PaletteAction.goToTypeDefinition,
      ),
      const CommandPaletteItem(
        id: 'language.implementation',
        label: 'Go to Implementation',
        shortcut: 'gi',
        group: 'Language',
        tags: ['lsp', 'navigation', 'symbol'],
        payload: _PaletteAction.goToImplementation,
      ),
      const CommandPaletteItem(
        id: 'language.callHierarchyIncoming',
        label: 'Call Hierarchy: Incoming Calls',
        group: 'Language',
        tags: ['lsp', 'navigation', 'callers', 'hierarchy'],
        payload: _PaletteAction.callHierarchyIncoming,
      ),
      const CommandPaletteItem(
        id: 'language.callHierarchyOutgoing',
        label: 'Call Hierarchy: Outgoing Calls',
        group: 'Language',
        tags: ['lsp', 'navigation', 'callees', 'hierarchy'],
        payload: _PaletteAction.callHierarchyOutgoing,
      ),
      const CommandPaletteItem(
        id: 'view.toggleFold',
        label: 'Toggle Fold',
        shortcut: 'za',
        group: 'View',
        tags: ['fold', 'collapse', 'expand'],
        payload: _PaletteAction.toggleFold,
      ),
      const CommandPaletteItem(
        id: 'view.foldAll',
        label: 'Fold All',
        shortcut: 'zM',
        group: 'View',
        tags: ['fold', 'collapse'],
        payload: _PaletteAction.foldAll,
      ),
      const CommandPaletteItem(
        id: 'view.unfoldAll',
        label: 'Unfold All',
        shortcut: 'zR',
        group: 'View',
        tags: ['fold', 'expand'],
        payload: _PaletteAction.unfoldAll,
      ),
      const CommandPaletteItem(
        id: 'language.codeActions',
        label: 'Code Actions',
        shortcut: 'Ctrl+.',
        group: 'Language',
        tags: ['lsp', 'quickfix', 'refactor'],
        payload: _PaletteAction.codeActions,
      ),
      const CommandPaletteItem(
        id: 'language.references',
        label: 'Find References',
        shortcut: 'gr',
        group: 'Language',
        tags: ['lsp', 'navigation', 'symbol'],
        payload: _PaletteAction.findReferences,
      ),
      const CommandPaletteItem(
        id: 'language.format',
        label: 'Format Document',
        shortcut: 'Shift+Alt+F',
        group: 'Language',
        tags: ['lsp', 'format', 'style'],
        payload: _PaletteAction.formatDocument,
      ),
      const CommandPaletteItem(
        id: 'language.rename',
        label: 'Rename Symbol',
        shortcut: 'F2',
        group: 'Language',
        tags: ['lsp', 'rename', 'symbol'],
        payload: _PaletteAction.renameSymbol,
      ),
      const CommandPaletteItem(
        id: 'language.symbols',
        label: 'Document Symbols',
        shortcut: 'Ctrl+Shift+O',
        group: 'Language',
        tags: ['lsp', 'outline', 'navigation'],
        payload: _PaletteAction.documentSymbols,
      ),
      const CommandPaletteItem(
        id: 'view.problems',
        label: 'Show Problems Panel',
        group: 'View',
        tags: ['diagnostics', 'errors', 'warnings'],
        payload: _PaletteAction.problemsPanel,
      ),
      const CommandPaletteItem(
        id: 'view.output',
        label: 'Show Output Panel',
        group: 'View',
        tags: ['logs', 'lsp'],
        payload: _PaletteAction.outputPanel,
      ),
      const CommandPaletteItem(
        id: 'view.git',
        label: 'Show Git Panel',
        description: 'Working-tree status for the workspace repository',
        group: 'Git',
        tags: ['vcs', 'status', 'source control'],
        payload: _PaletteAction.gitPanel,
      ),
      const CommandPaletteItem(
        id: 'git.refresh',
        label: 'Git: Refresh Status',
        group: 'Git',
        tags: ['vcs', 'status'],
        payload: _PaletteAction.gitRefresh,
      ),
      const CommandPaletteItem(
        id: 'git.stageAll',
        label: 'Git: Stage All Changes',
        description: 'git add -A in the workspace root',
        group: 'Git',
        tags: ['vcs', 'add', 'index'],
        payload: _PaletteAction.gitStageAll,
      ),
      const CommandPaletteItem(
        id: 'git.commit',
        label: 'Git: Commit Staged Changes${EllipsisChars.horizontal}',
        description: 'Commit the index with a message prompt',
        group: 'Git',
        tags: ['vcs', 'commit', 'save'],
        payload: _PaletteAction.gitCommit,
      ),
      const CommandPaletteItem(
        id: 'view.settings',
        label: 'Open Settings',
        description: 'Line numbers, soft wrap, and theme preferences',
        group: 'View',
        tags: ['preferences', 'options', 'theme'],
        payload: _PaletteAction.openSettings,
      ),
      const CommandPaletteItem(
        id: 'run.currentFile',
        label: 'Run Current File',
        description: 'dart run the active buffer in the terminal panel',
        group: 'Run',
        tags: ['execute', 'dart', 'terminal'],
        payload: _PaletteAction.runCurrentFile,
      ),
      const CommandPaletteItem(
        id: 'debug.start',
        label: 'Start Debugging',
        description: 'Launch the active file under the Dart debug adapter (F5 continues)',
        shortcut: 'F5',
        group: 'Run',
        tags: ['dap', 'breakpoint', 'debug'],
        payload: _PaletteAction.debugStart,
      ),
      const CommandPaletteItem(
        id: 'debug.stop',
        label: 'Stop Debugging',
        shortcut: 'Shift+F5',
        group: 'Run',
        tags: ['dap', 'disconnect'],
        payload: _PaletteAction.debugStop,
      ),
      const CommandPaletteItem(
        id: 'debug.stepOver',
        label: 'Debug: Step Over',
        shortcut: 'F10',
        group: 'Run',
        tags: ['dap', 'step'],
        payload: _PaletteAction.debugStepOver,
      ),
      const CommandPaletteItem(
        id: 'debug.stepIn',
        label: 'Debug: Step Into',
        shortcut: 'F11',
        group: 'Run',
        tags: ['dap', 'step'],
        payload: _PaletteAction.debugStepIn,
      ),
      const CommandPaletteItem(
        id: 'debug.stepOut',
        label: 'Debug: Step Out',
        shortcut: 'Shift+F11',
        group: 'Run',
        tags: ['dap', 'step'],
        payload: _PaletteAction.debugStepOut,
      ),
      const CommandPaletteItem(
        id: 'debug.toggleBreakpoint',
        label: 'Toggle Breakpoint',
        shortcut: 'Ctrl+Shift+B',
        group: 'Run',
        tags: ['dap', 'breakpoint'],
        payload: _PaletteAction.toggleBreakpoint,
      ),
      const CommandPaletteItem(
        id: 'debug.conditionalBreakpoint',
        label: 'Toggle Conditional Breakpoint${EllipsisChars.horizontal}',
        description: 'Breakpoint that only stops when the condition holds',
        group: 'Run',
        tags: ['dap', 'breakpoint', 'condition'],
        payload: _PaletteAction.conditionalBreakpoint,
      ),
      const CommandPaletteItem(
        id: 'debug.logPoint',
        label: 'Toggle Logpoint${EllipsisChars.horizontal}',
        description: 'Breakpoint that logs a message instead of stopping',
        group: 'Run',
        tags: ['dap', 'breakpoint', 'log'],
        payload: _PaletteAction.logPoint,
      ),
      const CommandPaletteItem(
        id: 'debug.addWatch',
        label: 'Debug: Add Watch Expression${EllipsisChars.horizontal}',
        description: 'Evaluate an expression at every stop',
        group: 'Run',
        tags: ['dap', 'watch', 'evaluate'],
        payload: _PaletteAction.addWatch,
      ),
      const CommandPaletteItem(
        id: 'nav.jumpBack',
        label: 'Jump Back',
        shortcut: 'Ctrl+O',
        group: 'Navigation',
        tags: ['jumplist', 'back', 'return'],
        payload: _PaletteAction.jumpBack,
      ),
      const CommandPaletteItem(
        id: 'nav.jumpForward',
        label: 'Jump Forward',
        shortcut: 'Alt+I',
        group: 'Navigation',
        tags: ['jumplist', 'forward'],
        payload: _PaletteAction.jumpForward,
      ),
      const CommandPaletteItem(
        id: 'edit.recordMacro',
        label: 'Record Macro${EllipsisChars.horizontal}',
        description: 'Record keystrokes into a register (q<reg> to stop)',
        group: 'Edit',
        tags: ['macro', 'record', 'q'],
        payload: _PaletteAction.recordMacro,
      ),
      const CommandPaletteItem(
        id: 'edit.replayMacro',
        label: 'Replay Macro${EllipsisChars.horizontal}',
        description: 'Replay a recorded macro register (Q<reg>)',
        group: 'Edit',
        tags: ['macro', 'replay', 'Q'],
        payload: _PaletteAction.replayMacro,
      ),
      const CommandPaletteItem(
        id: 'debug.toggleExceptions',
        label: 'Debug: Toggle Exception Breakpoints',
        group: 'Run',
        tags: ['dap', 'exceptions', 'breakpoint'],
        payload: _PaletteAction.toggleExceptions,
      ),
      const CommandPaletteItem(
        id: 'debug.restart',
        label: 'Restart Debugging',
        group: 'Run',
        tags: ['dap', 'restart', 'relaunch'],
        payload: _PaletteAction.restartDebugging,
      ),
      const CommandPaletteItem(
        id: 'syntax.inspect',
        label: 'Inspect Syntax Node',
        description: 'Select and describe the syntax node at the cursor',
        group: 'Syntax',
        tags: ['tree-sitter', 'node', 'inspect'],
        payload: _PaletteAction.inspectSyntaxNode,
      ),
      const CommandPaletteItem(
        id: 'syntax.subtree',
        label: 'Show Syntax Subtree',
        description: 'Display the smallest subtree spanning the selection',
        group: 'Syntax',
        tags: ['tree-sitter', 'subtree', 'ts-subtree'],
        payload: _PaletteAction.syntaxSubtree,
      ),
      const CommandPaletteItem(
        id: 'syntax.substitute',
        label: 'Tree-Sitter Substitute${EllipsisChars.horizontal}',
        description: 'Replace every node of a kind with text',
        group: 'Syntax',
        tags: ['tree-sitter', 'substitute', 'tssub', 'replace'],
        payload: _PaletteAction.tsSubstitute,
      ),
      const CommandPaletteItem(
        id: 'view.search',
        label: 'Search Workspace Text',
        shortcut: 'Ctrl+Shift+F',
        group: 'View',
        tags: ['find', 'grep', 'text'],
        payload: _PaletteAction.searchWorkspace,
      ),
      const CommandPaletteItem(
        id: 'view.toggleExplorer',
        label: 'Toggle Explorer',
        description: 'Show or hide the workspace file tree',
        shortcut: 'Ctrl+B',
        group: 'View',
        tags: ['files', 'sidebar', 'neo-tree'],
        payload: _PaletteAction.toggleExplorer,
      ),
      const CommandPaletteItem(
        id: 'view.togglePanel',
        label: 'Toggle Bottom Panel',
        description: 'Show or hide Problems and Output',
        shortcut: 'Ctrl+J',
        group: 'View',
        tags: ['problems', 'output', 'drawer'],
        payload: _PaletteAction.togglePanel,
      ),
      CommandPaletteItem(
        id: 'view.toggleTerminal',
        label: _panelVisible && _terminalPanelSelected
            ? 'Hide Integrated Terminal'
            : 'Show Integrated Terminal',
        description: 'Open or hide the persistent workspace shell',
        shortcut: 'Ctrl+`',
        group: 'View',
        tags: const ['shell', 'pty', 'console'],
        payload: _PaletteAction.toggleTerminal,
      ),
      const CommandPaletteItem(
        id: 'terminal.new',
        label: 'New Terminal',
        description: 'Start another shell in the current workspace',
        group: 'Terminal',
        tags: ['shell', 'pty', 'instance'],
        payload: _PaletteAction.newTerminal,
      ),
      if (_activeTerminal != null)
        const CommandPaletteItem(
          id: 'terminal.close',
          label: 'Close Active Terminal',
          description: 'Terminate and remove the selected shell',
          group: 'Terminal',
          tags: ['shell', 'kill', 'instance'],
          payload: _PaletteAction.closeTerminal,
        ),
      if (_buffer case final buffer? when _isMarkdown(buffer))
        CommandPaletteItem(
          id: 'view.toggleMarkdownPreview',
          label: _showsMarkdownPreview(buffer)
              ? 'Hide Markdown Preview'
              : 'Show Markdown Preview',
          description: 'Toggle the rendered preview beside the active editor',
          shortcut: 'Ctrl+Shift+V',
          group: 'View',
          tags: const ['markdown', 'preview', 'split'],
          payload: _PaletteAction.toggleMarkdownPreview,
        ),
      const CommandPaletteItem(
        id: 'pane.splitRight',
        label: 'Split Editor Right',
        description: 'Open a vertical split beside the focused pane',
        group: 'Pane',
        tags: ['vsplit', 'window', 'side'],
        payload: _PaletteAction.splitRight,
      ),
      const CommandPaletteItem(
        id: 'pane.splitDown',
        label: 'Split Editor Down',
        description: 'Open a horizontal split below the focused pane',
        group: 'Pane',
        tags: ['split', 'window', 'below'],
        payload: _PaletteAction.splitDown,
      ),
      const CommandPaletteItem(
        id: 'pane.close',
        label: 'Close Pane',
        description: 'Close the focused pane (buffer stays open)',
        group: 'Pane',
        tags: ['window', 'unsplit'],
        payload: _PaletteAction.closePane,
      ),
      const CommandPaletteItem(
        id: 'pane.only',
        label: 'Close Other Panes',
        description: 'Keep only the focused pane',
        group: 'Pane',
        tags: ['only', 'window'],
        payload: _PaletteAction.onlyPane,
      ),
      const CommandPaletteItem(
        id: 'pane.next',
        label: 'Focus Next Pane',
        group: 'Pane',
        tags: ['window', 'focus'],
        payload: _PaletteAction.nextPane,
      ),
      const CommandPaletteItem(
        id: 'pane.previous',
        label: 'Focus Previous Pane',
        group: 'Pane',
        tags: ['window', 'focus'],
        payload: _PaletteAction.previousPane,
      ),
      for (final problem in _paletteProblems())
        CommandPaletteItem(
          id:
              'problem:${problem.buffer.file.path}:'
              '${problem.diagnostic.startOffset}',
          label:
              problem.diagnostic.message ??
              problem.diagnostic.code ??
              'Diagnostic',
          description: _problemLocation(problem.buffer, problem.diagnostic),
          group: 'Problems',
          tags: [
            problem.buffer.file.name,
            problem.diagnostic.source ?? '',
            problem.diagnostic.severity.name,
          ],
          payload: problem,
        ),
      for (final file in _workspace.files.take(500))
        CommandPaletteItem(
          id: 'open:${file.path}',
          label: file.relativePath,
          description: 'Open file',
          group: 'Files',
          tags: ['open', file.name, file.language],
          payload: _OpenFileAction(file),
        ),
      for (final buffer in _workspace.openBuffers)
        CommandPaletteItem(
          id: 'buffer:${buffer.file.path}',
          label: buffer.file.relativePath,
          description: buffer.isDirty
              ? 'Open buffer (modified)'
              : 'Open buffer',
          group: 'Buffers',
          tags: ['buffer', 'tab', buffer.file.name],
          payload: _OpenFileAction(buffer.file),
        ),
      for (var i = _jumplist.length - 1; i >= 0; i--)
        CommandPaletteItem(
          id: 'jump:$i',
          label:
              '${p.basename(_jumplist[i].path)}:${_jumplist[i].line}:${_jumplist[i].column}',
          description: 'Jump list entry',
          group: 'Jump List',
          tags: ['jump', 'history', 'ctrl+o'],
          payload: _JumpAction(i),
        ),
      for (final mark in _marks.entries)
        CommandPaletteItem(
          id: 'mark:${mark.key}',
          label:
              "'${mark.key}  ${p.basename(mark.value.path)}:${mark.value.line}",
          description: 'Go to mark',
          group: 'Marks',
          tags: ['mark', mark.key],
          payload: _MarkAction(mark.key),
        ),
    ];
  }

  Iterable<_ProblemAction> _paletteProblems() sync* {
    var count = 0;
    for (final buffer in _workspace.openBuffers) {
      for (final diagnostic in buffer.controller.diagnostics) {
        yield _ProblemAction(buffer, diagnostic);
        count++;
        if (count >= 200) return;
      }
    }
  }

  runtime.Cmd _dismissPalette() {
    _palettePreviewCache.clear();
    _updateConfig(_config.copyWith(paletteOpen: false));
    setState(() => _activity = 'Ready');
    _focus.requestFocus('editor');
    return runtime.Cmd.none();
  }

  runtime.Cmd? _selectPaletteItem(CommandPaletteItem item) {
    final payload = item.payload;
    _palettePreviewCache.clear();
    _updateConfig(_config.copyWith(paletteOpen: false));
    _focus.requestFocus('editor');
    return switch (payload) {
      _OpenFileAction(:final file) => _open(file),
      _JumpAction(:final index) => _jumpToIndex(index),
      _MarkAction(:final name) => _gotoMark(name),
      _ProblemAction() => _openProblem(payload),
      _PaletteAction.save => _save(),
      _PaletteAction.newFile => _openFilePrompt(_FilePromptMode.create),
      _PaletteAction.renameFile => _openFilePrompt(_FilePromptMode.rename),
      _PaletteAction.deleteFile => _requestDeleteFile(),
      _PaletteAction.saveAndClose => _saveAndCloseActive(),
      _PaletteAction.close => _closeActive(),
      _PaletteAction.nextBuffer => _activateBuffer(backwards: false),
      _PaletteAction.previousBuffer => _activateBuffer(backwards: true),
      _PaletteAction.undo => _dispatchEditorCommand(
        EditorCommandIds.undo,
        'Undo',
      ),
      _PaletteAction.redo => _dispatchEditorCommand(
        EditorCommandIds.redo,
        'Redo',
      ),
      _PaletteAction.nextProblem => _selectProblem(backwards: false),
      _PaletteAction.previousProblem => _selectProblem(backwards: true),
      _PaletteAction.hover => _requestActiveHover(),
      _PaletteAction.goToDefinition => _requestActiveDefinition(),
      _PaletteAction.goToDeclaration => _requestActiveGoto(
        _workspace.requestDeclaration,
        'Requesting declaration${EllipsisChars.horizontal}',
      ),
      _PaletteAction.goToTypeDefinition => _requestActiveGoto(
        _workspace.requestTypeDefinition,
        'Requesting type definition${EllipsisChars.horizontal}',
      ),
      _PaletteAction.goToImplementation => _requestActiveGoto(
        _workspace.requestImplementation,
        'Requesting implementation${EllipsisChars.horizontal}',
      ),
      _PaletteAction.callHierarchyIncoming => _requestCallHierarchy(
        EditorCallHierarchyDirection.incoming,
      ),
      _PaletteAction.callHierarchyOutgoing => _requestCallHierarchy(
        EditorCallHierarchyDirection.outgoing,
      ),
      _PaletteAction.toggleFold => _foldActiveCommand(
        EditorCommandIds.toggleFold,
        'Fold toggled',
      ),
      _PaletteAction.foldAll => _foldActiveCommand(
        EditorCommandIds.foldAll,
        'All folds closed',
      ),
      _PaletteAction.unfoldAll => _foldActiveCommand(
        EditorCommandIds.unfoldAll,
        'All folds opened',
      ),
      _PaletteAction.codeActions => _requestCodeActions(),
      _PaletteAction.findReferences => _requestReferences(),
      _PaletteAction.formatDocument => _formatDocument(),
      _PaletteAction.renameSymbol => _startRename(),
      _PaletteAction.documentSymbols => _requestDocumentSymbols(),
      _PaletteAction.problemsPanel => _showPanel(
        EditorPanel.problems,
        'Problems panel',
      ),
      _PaletteAction.outputPanel => _showPanel(
        EditorPanel.output,
        'Output panel',
      ),
      _PaletteAction.gitPanel => _showGitPanel(),
      _PaletteAction.gitRefresh => _refreshGit(),
      _PaletteAction.gitStageAll => _stageAllGit(),
      _PaletteAction.gitCommit => _openFilePrompt(_FilePromptMode.commit),
      _PaletteAction.openSettings => _openSettings(),
      _PaletteAction.runCurrentFile => _runCurrentFile(),
      _PaletteAction.debugStart => _debugStartContinue(),
      _PaletteAction.debugStop => _stopDebugging(),
      _PaletteAction.debugStepOver => _debugStep('next'),
      _PaletteAction.debugStepIn => _debugStep('stepIn'),
      _PaletteAction.debugStepOut => _debugStep('stepOut'),
      _PaletteAction.toggleBreakpoint => _toggleBreakpoint(),
      _PaletteAction.conditionalBreakpoint => _openFilePrompt(
        _FilePromptMode.conditionalBreakpoint,
      ),
      _PaletteAction.logPoint => _openFilePrompt(_FilePromptMode.logPoint),
      _PaletteAction.addWatch => _openFilePrompt(_FilePromptMode.watch),
      _PaletteAction.jumpBack => _jumpBy(-1),
      _PaletteAction.jumpForward => _jumpBy(1),
      _PaletteAction.recordMacro => _openFilePrompt(
        _FilePromptMode.macroRecord,
      ),
      _PaletteAction.replayMacro => _openFilePrompt(
        _FilePromptMode.macroReplay,
      ),
      _PaletteAction.toggleExceptions => _toggleExceptionBreakpoints(),
      _PaletteAction.restartDebugging => _restartDebugging(),
      _PaletteAction.inspectSyntaxNode => _inspectSyntaxNode(),
      _PaletteAction.syntaxSubtree => _showSyntaxSubtree(),
      _PaletteAction.tsSubstitute => _openFilePrompt(
        _FilePromptMode.tsSubstitute,
      ),
      _PaletteAction.newTerminal => _newTerminal(),
      _PaletteAction.closeTerminal => _closeTerminal(),
      _PaletteAction.toggleExplorer => _toggleExplorer(),
      _PaletteAction.togglePanel => _togglePanel(),
      _PaletteAction.toggleTerminal => _toggleTerminal(),
      _PaletteAction.searchWorkspace => _showSearch(),
      _PaletteAction.toggleMarkdownPreview => _toggleMarkdownPreview(),
      _PaletteAction.splitRight => _splitPane(sideBySide: true),
      _PaletteAction.splitDown => _splitPane(sideBySide: false),
      _PaletteAction.closePane => _closePane(),
      _PaletteAction.onlyPane => _onlyPane(),
      _PaletteAction.nextPane => _focusAdjacentPane(1),
      _PaletteAction.previousPane => _focusAdjacentPane(-1),
      _ => runtime.Cmd.none(),
    };
  }

  runtime.Cmd _openProblem(_ProblemAction problem) {
    final position = problem.buffer.controller.document.positionForOffset(
      problem.diagnostic.startOffset,
    );
    _pushJump();
    _updateConfig(_config.showPanel(EditorPanel.problems));
    _dismissInlineDiagnostic();
    setState(() {
      _workspace.activate(problem.buffer);
      problem.buffer.controller.setCursor(position.line, position.column);
      _activity = _problemLocation(problem.buffer, problem.diagnostic);
    });
    _focus.requestFocus('editor');
    return runtime.Cmd.none();
  }

  String _problemLocation(EditorBuffer buffer, TextDiagnosticRange diagnostic) {
    final position = buffer.controller.document.positionForOffset(
      diagnostic.startOffset,
    );
    return '${buffer.file.relativePath}:'
        '${position.line + 1}:${position.column + 1}';
  }

  runtime.Cmd _requestActiveHover() {
    final buffer = _buffer;
    return buffer == null ? runtime.Cmd.none() : _requestHover(buffer);
  }

  runtime.Cmd _saveAndCloseActive() {
    final buffer = _buffer;
    if (buffer == null) {
      setState(() => _activity = 'No active buffer');
      return runtime.Cmd.none();
    }
    return _saveAndClose(buffer);
  }

  runtime.Cmd _saveAndClose(EditorBuffer buffer) {
    setState(() => _activity = 'Saving ${buffer.file.relativePath}${EllipsisChars.horizontal}');
    return runtime.Cmd.perform(
      () async {
        await _workspace.save(buffer);
        if (buffer.isDirty) {
          throw StateError(
            '${buffer.file.name} changed while saving; it remains open.',
          );
        }
        return buffer;
      },
      onSuccess: _SavedAndClosed.new,
      onError: (error, _) => _EditorFailure(error),
    );
  }

  runtime.Cmd _closeActive() {
    final active = _buffer;
    return active == null ? _closeMissingBuffer() : _closeBuffer(active);
  }

  runtime.Cmd _closeMissingBuffer() {
    setState(() => _activity = 'No active buffer');
    return runtime.Cmd.none();
  }

  runtime.Cmd _closeBuffer(EditorBuffer buffer) {
    if (!buffer.isDirty) {
      setState(() {
        _workspace.close(buffer);
        _disposeBufferUi(buffer);
        _activity = 'Closed ${buffer.file.name}';
      });
      // The next buffer's pane may not be registered yet; focus on
      // the next cycle with retries (see _EditorFocusRequest).
      return runtime.Cmd.delayed(
        Duration.zero,
        () => const _EditorFocusRequest(),
      );
    }

    setState(() {
      _workspace.activate(buffer);
      _closingDirtyBuffer = buffer;
      _hover = null;
      _activity = '${buffer.file.name} has unsaved changes';
    });
    final decision = w.showDialog<_DirtyCloseAction>(
      context: context,
      barrierDismissible: true,
      builder: (_) => _DirtyBufferDialog(fileName: buffer.file.name),
    );
    return runtime.Cmd.perform(
      () => decision,
      onSuccess: (action) => _DirtyCloseResolved(buffer, action),
      onError: (error, _) => _EditorFailure(error),
    );
  }

  runtime.Cmd _activateBuffer({required bool backwards}) {
    setState(() {
      _hover = null;
      _workspace.activateNext(backwards: backwards);
      _activity = backwards ? 'Previous buffer' : 'Next buffer';
    });
    _focus.requestFocus('editor');
    return runtime.Cmd.none();
  }

  runtime.Cmd _dispatchEditorCommand(String commandId, String label) {
    final result = _buffer?.controller.dispatch(commandId);
    setState(() => _activity = result == null ? 'No active buffer' : label);
    return runtime.Cmd.none();
  }

  runtime.Cmd _selectProblem({required bool backwards}) {
    final controller = _buffer?.controller;
    final selected = backwards
        ? controller?.selectPreviousDiagnostic() ?? false
        : controller?.selectNextDiagnostic() ?? false;
    setState(() {
      _activity = selected
          ? backwards
                ? 'Selected previous problem'
                : 'Selected next problem'
          : 'No problems in active buffer';
    });
    return runtime.Cmd.none();
  }

  runtime.Cmd _showPanel(EditorPanel panel, String activity) {
    _updateConfig(_config.showPanel(panel));
    setState(() => _activity = activity);
    return runtime.Cmd.none();
  }

  static const _gitService = EditorGitService();

  /// Relative path -> one-letter git status code for explorer icons.
  Map<String, String> _gitIcons() {
    final icons = <String, String>{};
    for (final entry in _gitStatus?.entries ?? const <EditorGitEntry>[]) {
      icons[entry.path] = entry.code;
      icons[entry.path.replaceAll('/', r'\')] = entry.code;
    }
    return icons;
  }

  runtime.Cmd _refreshGit() {
    setState(() => _gitLoading = true);
    return runtime.Cmd.perform(
      () => _gitService.status(_workspace.root),
      onSuccess: _GitStatusLoaded.new,
      onError: (error, _) => _GitStatusFailed(error),
    );
  }

  runtime.Cmd _showGitPanel() {
    _updateConfig(_config.showPanel(EditorPanel.git));
    setState(() => _activity = 'Git panel');
    return _refreshGit();
  }

  runtime.Cmd _stageAllGit() {
    setState(() => _activity = 'Staging all changes${EllipsisChars.horizontal}');
    return runtime.Cmd.perform(
      () async {
        final status = await _gitService.stageAll(_workspace.root);
        return status;
      },
      onSuccess: (status) =>
          _GitStatusLoaded(status, activity: 'Staged all changes'),
      onError: (error, _) => _GitStatusFailed(error),
    );
  }

  runtime.Cmd _commitGit(String message) {
    if (message.isEmpty) return runtime.Cmd.none();
    setState(() => _activity = 'Committing${EllipsisChars.horizontal}');
    return runtime.Cmd.perform(
      () => _gitService.commit(_workspace.root, message),
      onSuccess: (status) =>
          _GitStatusLoaded(status, activity: 'Committed: $message'),
      onError: (error, _) => _GitStatusFailed(error),
    );
  }

  static const _debugVarPageSize = 25;

  String? _identifierAtOffset(EditorBuffer buffer, int offset) {
    final document = buffer.controller.document;
    final range = _wordAtOffset(document, offset);
    if (range == null) return null;
    final (start, end) = range;
    if (start >= end) return null;
    final word = document.textInRange(startOffset: start, endOffset: end);
    if (word.isEmpty || _graphemeClass(word[0]) == 0) {
      return null;
    }
    return word;
  }

  runtime.Cmd _loadMoreDebugVars(int reference) {
    final service = _debugService;
    if (service == null) return runtime.Cmd.none();
    final start = _debugVarChildren[reference]?.length ?? 0;
    return runtime.Cmd.perform(
      () =>
          service.variables(reference, start: start, count: _debugVarPageSize),
      onSuccess: (variables) {
        final existing = _debugVarChildren[reference] ?? const [];
        return _DebugVarsExpanded(reference, [...existing, ...variables]);
      },
      onError: (error, _) => _EditorFailure(error),
    );
  }

  runtime.Cmd _toggleVarExpansion(DebugVariable variable) {
    final reference = variable.variablesReference;
    if (reference <= 0) return runtime.Cmd.none();
    if (_expandedVarRefs.remove(reference)) {
      setState(() {});
      return runtime.Cmd.none();
    }
    setState(() => _expandedVarRefs.add(reference));
    final cached = _debugVarChildren[reference];
    if (cached != null) return runtime.Cmd.none();
    final service = _debugService;
    if (service == null) return runtime.Cmd.none();
    return runtime.Cmd.perform(
      () => service.variables(reference, count: _debugVarPageSize),
      onSuccess: (variables) => _DebugVarsExpanded(reference, variables),
      onError: (error, _) => _EditorFailure(error),
    );
  }

  List<({DebugVariable? variable, int depth, int? moreReference})>
  _flattenDebugVars(List<DebugVariable> variables, int depth) => [
    for (final variable in variables) ...[
      (variable: variable, depth: depth, moreReference: null),
      if (_expandedVarRefs.contains(variable.variablesReference)) ...[
        ..._flattenDebugVars(
          _debugVarChildren[variable.variablesReference] ?? const [],
          depth + 1,
        ),
        if ((_debugVarChildren[variable.variablesReference] ?? const [])
                    .length %
                _debugVarPageSize ==
            0)
          (
            variable: null,
            depth: depth + 1,
            moreReference: variable.variablesReference,
          ),
      ],
    ],
  ];

  runtime.Cmd _showGitDiff(EditorGitEntry entry) {
    return runtime.Cmd.perform(
      () => _gitService.diffFor(
        _workspace.root,
        entry.path,
        untracked: entry.isUntracked,
      ),
      onSuccess: (diff) => _GitDiffLoaded(entry.path, diff),
      onError: (error, _) => _GitStatusFailed(error),
    );
  }

  runtime.Cmd _openGitEntry(EditorGitEntry entry) {
    return runtime.Cmd.perform(
      () => _workspace.openPath(entry.path),
      onSuccess: _BufferOpened.new,
      onError: (error, _) => _EditorFailure(error),
    );
  }

  runtime.Cmd _showDebugPanel() {
    _updateConfig(_config.showPanel(EditorPanel.debug));
    setState(() => _activity = 'Debug panel');
    return runtime.Cmd.none();
  }

  runtime.Cmd _debugStartContinue() {
    if (_debugService != null && _debugStopReason != null) {
      return _debugStep('continue');
    }
    if (_debugService != null || _debugStarting) {
      setState(() => _activity = 'Debug session already running');
      return runtime.Cmd.none();
    }
    return _startDebugging();
  }

  runtime.Cmd _startDebugging() {
    final buffer = _buffer;
    if (buffer == null) {
      setState(() => _activity = 'No active buffer to debug');
      return runtime.Cmd.none();
    }
    final languageSettings = _settings.languages[buffer.file.language];
    final adapterCommand =
        languageSettings?.debugAdapter ?? _settings.debugAdapter;
    final launchArguments =
        languageSettings?.debugLaunchArguments ?? const <String, Object?>{};
    final launchType = launchArguments['type'];
    final adapterId = launchType is String && launchType.isNotEmpty
        ? launchType
        : 'dart';
    final parts = adapterCommand
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .toList();
    final command = parts.isEmpty ? 'dart' : parts.first;
    final args = parts.length > 1 ? parts.sublist(1) : const ['debug_adapter'];
    _updateConfig(_config.showPanel(EditorPanel.debug));
    setState(() {
      _debugStarting = true;
      _debugError = null;
      _debugOutput.clear();
      _activity = 'Starting debugger${EllipsisChars.horizontal}';
    });
    final programPath = buffer.file.path;
    final root = _workspace.root;
    return runtime.Cmd.perform(
      () async {
        final service = await EditorDebugService.start(
          command: command,
          args: args,
        );
        try {
          await service.initialize(adapterId: adapterId);
          unawaited(
            service
                .launch(
                  program: programPath,
                  cwd: root,
                  stopOnEntry: false,
                  extraArguments: launchArguments,
                )
                .then((_) {}, onError: (_, _) {}),
          );
          await service.waitForInitialized();
          final snapshot = {
            for (final entry in _breakpoints.entries)
              entry.key: entry.value.toList(),
          };
          for (final entry in snapshot.entries) {
            await service.setBreakpoints(
              entry.key,
              entry.value,
              conditions: _bpDetailsFor(entry.key, entry.value, _bpConditions),
              logMessages: _bpDetailsFor(
                entry.key,
                entry.value,
                _bpLogMessages,
              ),
            );
          }
          await service.configurationDone();
          if (_debugExceptionsEnabled &&
              service.exceptionBreakpointFilters.isNotEmpty) {
            await service.setExceptionBreakpoints(
              service.exceptionBreakpointFilters,
            );
          }
          return service;
        } catch (_) {
          await service.dispose();
          rethrow;
        }
      },
      onSuccess: _DebugStarted.new,
      onError: (error, _) => _DebugFailed(error),
    );
  }

  runtime.Cmd _fetchStoppedSnapshot(int? threadHint, String? reason) {
    final service = _debugService;
    if (service == null) return runtime.Cmd.none();
    return runtime.Cmd.perform(
      () async {
        var threads = const <DebugThread>[];
        try {
          threads = await service.threads();
        } catch (_) {
          // Thread list is decorative when unavailable.
        }
        var threadId = threadHint;
        if (threadId == null && threads.isNotEmpty) {
          threadId = threads.first.id;
        }
        if (threadId == null) {
          return _DebugStoppedData(
            threadId: null,
            reason: reason,
            frames: const [],
            variables: const [],
            threads: threads,
          );
        }
        final frames = await service.stackTrace(threadId);
        final activeFrameId = frames.isEmpty
            ? null
            : frames[_debugFrameIndex.clamp(0, frames.length - 1)].id;
        var variables = const <DebugVariable>[];
        var watchValues = const <String, String>{};
        if (activeFrameId != null) {
          // Merge every scope (Locals, Parameters, Globals…) so
          // parameters are visible alongside locals.
          final scopes = await service.scopes(activeFrameId);
          final seenNames = <String>{};
          final merged = <DebugVariable>[];
          for (final scope in scopes) {
            for (final variable in await service.variables(
              scope.variablesReference,
            )) {
              if (seenNames.add(variable.name)) merged.add(variable);
            }
          }
          variables = merged;
          watchValues = await _evaluateWatches(service, activeFrameId);
        }
        return _DebugStoppedData(
          threadId: threadId,
          reason: reason,
          frames: frames,
          variables: variables,
          watchValues: watchValues,
          threads: threads,
          activeFrameId: activeFrameId,
        );
      },
      onSuccess: (data) => data,
      onError: (error, _) {
        return _DebugStoppedData(
          threadId: threadHint,
          reason: reason,
          frames: const [],
          variables: const [],
        );
      },
    );
  }

  runtime.Cmd _switchThread(int threadId) {
    _debugFrameId = null;
    _debugFrameIndex = 0;
    setState(() => _debugThreadId = threadId);
    return _fetchStoppedSnapshot(threadId, 'thread switch');
  }

  runtime.Cmd _switchFrame(int frameIndex) {
    _debugFrameIndex = frameIndex;
    return _fetchStoppedSnapshot(_debugThreadId, 'frame switch');
  }

  runtime.Cmd _toggleExceptionBreakpoints() {
    final service = _debugService;
    if (service == null) {
      setState(() => _activity = 'No debug session');
      return runtime.Cmd.none();
    }
    final enabled = !_debugExceptionsEnabled;
    final filters = enabled
        ? service.exceptionBreakpointFilters
        : const <String>[];
    return runtime.Cmd.perform(
      () => service.setExceptionBreakpoints(filters),
      onSuccess: (_) => _DebugExceptionsToggled(enabled),
      onError: (error, _) => _EditorFailure(error),
    );
  }

  runtime.Cmd _restartDebugging() {
    final service = _debugService;
    if (service == null) return _startDebugging();
    if (!service.supportsRestartRequest) {
      _debugService = null;
      return runtime.Cmd.perform(
        () async {
          await service.disconnect();
          await service.dispose();
          return true;
        },
        onSuccess: (_) => const _DebugRestarted(),
        onError: (error, _) => const _DebugRestarted(),
      );
    }
    setState(() => _activity = 'Restarting${EllipsisChars.horizontal}');
    return runtime.Cmd.perform(
      () async {
        await service.restart();
        await service.waitForInitialized();
        final snapshot = {
          for (final entry in _breakpoints.entries)
            entry.key: entry.value.toList(),
        };
        for (final entry in snapshot.entries) {
          await service.setBreakpoints(
            entry.key,
            entry.value,
            conditions: _bpDetailsFor(entry.key, entry.value, _bpConditions),
            logMessages: _bpDetailsFor(entry.key, entry.value, _bpLogMessages),
          );
        }
        if (_debugExceptionsEnabled &&
            service.exceptionBreakpointFilters.isNotEmpty) {
          await service.setExceptionBreakpoints(
            service.exceptionBreakpointFilters,
          );
        }
        await service.configurationDone();
        return service;
      },
      onSuccess: _DebugStarted.new,
      onError: (error, _) => _DebugRestartFallback(service),
    );
  }

  runtime.Cmd _handleDebugEvent(DebugSessionEvent event) {
    switch (event.kind) {
      case DebugEventKind.stopped:
        setState(() {
          _debugThreadId = event.threadId;
          _debugStopReason = event.reason;
          _debugFrameId = null;
          _debugFrameIndex = 0;
        });
        return _fetchStoppedSnapshot(event.threadId, event.reason);
      case DebugEventKind.continued:
        _clearStoppedState();
        setState(() => _activity = 'Running${EllipsisChars.horizontal}');
        return runtime.Cmd.none();
      case DebugEventKind.output:
        setState(() {
          for (final line in (event.output ?? '').split('\n')) {
            if (line.isNotEmpty) _debugOutput.add(line);
          }
          if (_debugOutput.length > 50) {
            _debugOutput.removeRange(0, _debugOutput.length - 50);
          }
        });
        return runtime.Cmd.none();
      case DebugEventKind.exited:
        setState(
          () => _debugOutput.add('Exited with code ${event.exitCode ?? '?'}'),
        );
        return runtime.Cmd.none();
      case DebugEventKind.terminated:
        final dying = _debugService;
        _debugService = null;
        if (dying != null) unawaited(dying.dispose());
        _clearDebugSessionState();
        setState(() => _activity = 'Debug session ended');
        return runtime.Cmd.none();
      case DebugEventKind.breakpoint:
        _applyBreakpointDecorations();
        setState(() {});
        return runtime.Cmd.none();
      case DebugEventKind.initialized:
      case DebugEventKind.thread:
        return runtime.Cmd.none();
    }
  }

  void _clearStoppedState() {
    _debugStopReason = null;
    _debugFrames = const [];
    _debugThreads = const [];
    _debugFrameId = null;
    _debugFrameIndex = 0;
    _debugVariables = const [];
    _debugVarChildren.clear();
    _expandedVarRefs.clear();
    _clearStopDecorations();
  }

  void _clearDebugSessionState() {
    _debugService = null;
    _debugThreadId = null;
    _clearStoppedState();
  }

  runtime.Cmd _debugStep(String kind) {
    final service = _debugService;
    final threadId = _debugThreadId;
    if (service == null || threadId == null) {
      setState(() => _activity = 'No stopped debug session');
      return runtime.Cmd.none();
    }
    return runtime.Cmd.perform(
      () async {
        switch (kind) {
          case 'continue':
            await service.continueThread(threadId);
          case 'next':
            await service.stepOver(threadId);
          case 'stepIn':
            await service.stepIn(threadId);
          case 'stepOut':
            await service.stepOut(threadId);
          case 'pause':
            await service.pause(threadId);
        }
        return true;
      },
      onSuccess: (_) => const _DebugStepped(),
      onError: (error, _) => _EditorFailure(error),
    );
  }

  runtime.Cmd _stopDebugging() {
    final service = _debugService;
    if (service == null) {
      setState(() => _activity = 'No debug session');
      return runtime.Cmd.none();
    }
    _debugService = null;
    return runtime.Cmd.perform(
      () async {
        await service.disconnect();
        await service.dispose();
        return true;
      },
      onSuccess: (_) => const _DebugSessionEnded(),
      onError: (error, _) => const _DebugSessionEnded(),
    );
  }

  runtime.Cmd _toggleBreakpoint() {
    final buffer = _buffer;
    if (buffer == null) {
      setState(() => _activity = 'No active buffer');
      return runtime.Cmd.none();
    }
    return _toggleBreakpointAt(buffer.file.path, buffer.controller.line + 1);
  }

  static String _bpKey(String path, int line) => '$path:$line';

  static Map<int, String> _bpDetailsFor(
    String path,
    Iterable<int> lines,
    Map<String, String> details,
  ) => {for (final line in lines) line: ?details[_bpKey(path, line)]};

  runtime.Cmd _syncBreakpointsFor(String path) {
    final service = _debugService;
    if (service == null) return runtime.Cmd.none();
    final lines = _breakpoints[path] ?? const <int>{};
    return runtime.Cmd.perform(
      () => service.setBreakpoints(
        path,
        lines,
        conditions: _bpDetailsFor(path, lines, _bpConditions),
        logMessages: _bpDetailsFor(path, lines, _bpLogMessages),
      ),
      onSuccess: (_) => const _DebugBreakpointsSynced(),
      onError: (error, _) => _EditorFailure(error),
    );
  }

  runtime.Cmd _toggleBreakpointAt(
    String path,
    int line, {
    String? condition,
    String? logMessage,
  }) {
    final cond = (condition != null && condition.isNotEmpty) ? condition : null;
    final log = (logMessage != null && logMessage.isNotEmpty)
        ? logMessage
        : null;
    var added = false;
    var converted = false;
    setState(() {
      final key = _bpKey(path, line);
      final lines = _breakpoints.putIfAbsent(path, () => <int>{});
      final exists = lines.contains(line);
      final hasSameDetail = cond != null
          ? _bpConditions.containsKey(key)
          : log != null
          ? _bpLogMessages.containsKey(key)
          : false;
      if (exists && (cond != null || log != null) && !hasSameDetail) {
        // Convert a plain (or other-kind) breakpoint in place
        // instead of toggling it off.
        if (cond != null) {
          _bpConditions[key] = cond;
          _bpLogMessages.remove(key);
        }
        if (log != null) {
          _bpLogMessages[key] = log;
          _bpConditions.remove(key);
        }
        added = true;
        converted = true;
      } else {
        added = lines.add(line);
        if (!added) {
          lines.remove(line);
          _bpConditions.remove(key);
          _bpLogMessages.remove(key);
        } else {
          if (cond != null) _bpConditions[key] = cond;
          if (log != null) _bpLogMessages[key] = log;
        }
      }
      if (lines.isEmpty) _breakpoints.remove(path);
      _activity = converted
          ? '${cond != null ? 'Conditional breakpoint' : 'Logpoint'} at ${p.basename(path)}:$line'
          : '${added ? 'Breakpoint' : 'Removed breakpoint'} at ${p.basename(path)}:$line';
    });
    _applyBreakpointDecorations();
    return _syncBreakpointsFor(path);
  }

  Future<Map<String, String>> _evaluateWatches(
    EditorDebugService service,
    int frameId,
  ) async {
    final values = <String, String>{};
    for (final expression in _watches) {
      try {
        values[expression] = await service.evaluate(expression, frameId);
      } catch (_) {
        values[expression] = '<error>';
      }
    }
    return values;
  }

  runtime.Cmd _evaluateWatchesNow() {
    final service = _debugService;
    if (service == null || _debugFrames.isEmpty) return runtime.Cmd.none();
    final frameId = _debugFrames.first.id;
    return runtime.Cmd.perform(
      () => _evaluateWatches(service, frameId),
      onSuccess: _DebugWatchesUpdated.new,
      onError: (error, _) => _EditorFailure(error),
    );
  }

  runtime.Cmd _addWatch(String expression) {
    final trimmed = expression.trim();
    if (trimmed.isEmpty) return runtime.Cmd.none();
    setState(() {
      if (!_watches.contains(trimmed)) _watches.add(trimmed);
      _activity = 'Watch added: $trimmed';
    });
    return _evaluateWatchesNow();
  }

  void _applyBreakpointDecorations() {
    for (final buffer in _workspace.openBuffers) {
      final lines = _breakpoints[buffer.file.path] ?? const <int>{};
      buffer.controller.setLineDecorationLayer('debug-breakpoints', [
        for (final line in lines)
          TextLineDecoration(
            lineIndex: line - 1,
            styleKey: 'debugBreakpoint',
            lineNumberMarker: Circles.filled,
          ),
      ], priority: 100);
    }
  }

  void _applyStopDecoration(EditorBuffer buffer, int lineIndex) {
    for (final candidate in _workspace.openBuffers) {
      candidate.controller.setLineDecorationLayer(
        'debug-stop',
        identical(candidate, buffer)
            ? [
                TextLineDecoration(
                  lineIndex: lineIndex,
                  styleKey: 'debugStop',
                  lineNumberMarker: Triangles.right,
                ),
              ]
            : const [],
        priority: 200,
      );
    }
  }

  void _clearStopDecorations() {
    for (final buffer in _workspace.openBuffers) {
      buffer.controller.setLineDecorationLayer(
        'debug-stop',
        const [],
        priority: 200,
      );
    }
  }

  EditorBuffer? _bufferForCanonicalPath(String path) {
    final canonical = p.canonicalize(path);
    for (final buffer in _workspace.openBuffers) {
      if (p.canonicalize(buffer.file.path) == canonical) return buffer;
    }
    return null;
  }

  runtime.Cmd _debugJumpToFrame(DebugStackFrame frame) {
    final path = frame.sourcePath;
    final line = frame.line;
    if (path == null || line == null) return runtime.Cmd.none();
    final column = frame.column ?? 1;
    final existing = _bufferForCanonicalPath(path);
    return runtime.Cmd.perform(
      () async => existing ?? await _workspace.openPath(path),
      onSuccess: (buffer) => _DebugJumped(buffer, line, column),
      onError: (error, _) => _EditorFailure(error),
    );
  }

  /// Runs the active buffer with `dart run` in the terminal panel,
  /// starting a terminal first when needed.
  runtime.Cmd _runCurrentFile() {
    final buffer = _buffer;
    if (buffer == null) {
      setState(() => _activity = 'No active buffer to run');
      return runtime.Cmd.none();
    }
    if (_terminals.isEmpty) {
      _newTerminal();
      if (_terminalFailure != null || _terminals.isEmpty) {
        setState(() => _activity = 'Unable to start terminal');
        return runtime.Cmd.none();
      }
    }
    final terminal = _activeTerminal ?? _terminals.last;
    final index = _terminals.indexOf(terminal);
    final quoted = "'${buffer.file.relativePath.replaceAll("'", "'\\''")}'";
    terminal.pty.write('dart run $quoted\n');
    _updateConfig(
      _config.showPanel(EditorPanel.terminal, terminalIndex: index),
    );
    setState(() => _activity = 'Running ${buffer.file.name}${EllipsisChars.horizontal}');
    _focus.requestFocus(terminal.focusId);
    return runtime.Cmd.none();
  }

  runtime.Cmd _showTerminal() {
    if (_terminals.isEmpty) return _newTerminal();

    final terminal = _activeTerminal ?? _terminals.last;
    final index = _terminals.indexOf(terminal);
    _updateConfig(
      _config.showPanel(EditorPanel.terminal, terminalIndex: index),
    );
    setState(() => _activity = terminal.label);
    _focus.requestFocus(terminal.focusId);
    return runtime.Cmd.none();
  }

  runtime.Cmd _newTerminal() {
    try {
      final pty = widget.terminalStarter(_workspace.root);
      _trackPty(pty);
      final terminal = _EditorTerminalSession(id: _nextTerminalId++, pty: pty);
      setState(() {
        _terminals.add(terminal);
        _terminalFailure = null;
        _activity = 'Started ${terminal.label}';
      });
      _updateConfig(
        _config.showPanel(
          EditorPanel.terminal,
          terminalIndex: _terminals.length - 1,
        ),
      );
      _focus.requestFocus(terminal.focusId);
    } catch (error) {
      _updateConfig(_config.showPanel(EditorPanel.terminal, terminalIndex: 0));
      setState(() {
        _terminalFailure = error;
        _activity = 'Unable to start terminal';
      });
      _focus.requestFocus('editor');
    }
    return runtime.Cmd.none();
  }

  runtime.Cmd _toggleTerminal() {
    if (_panelVisible && _terminalPanelSelected) return _hidePanel();
    return _showTerminal();
  }

  runtime.Cmd _restartTerminal() {
    final terminal = _activeTerminal;
    if (terminal == null) return _newTerminal();

    try {
      final pty = widget.terminalStarter(_workspace.root);
      _trackPty(pty);
      final replacement = _EditorTerminalSession(id: terminal.id, pty: pty);
      final index = _terminals.indexOf(terminal);
      unawaited(_stopPty(terminal.pty));
      setState(() {
        _terminals[index] = replacement;
        _terminalFailure = null;
        _activity = 'Restarted ${replacement.label}';
      });
      _focus.requestFocus(replacement.focusId);
    } catch (error) {
      setState(() {
        _terminalFailure = error;
        _activity = 'Unable to restart ${terminal.label}';
      });
    }
    return runtime.Cmd.none();
  }

  runtime.Cmd _closeTerminal() {
    final terminal = _activeTerminal;
    if (terminal == null) return _hidePanel();

    final closedIndex = _terminals.indexOf(terminal);
    unawaited(_stopPty(terminal.pty));
    setState(() {
      _terminals.removeAt(closedIndex);
      _terminalFailure = null;
      _activity = 'Closed ${terminal.label}';
    });
    if (_terminals.isEmpty) {
      _updateConfig(
        _config.copyWith(
          panel: EditorPanel.hidden,
          hiddenFrom: EditorPanel.output,
          terminalIndex: 0,
        ),
      );
    } else {
      _updateConfig(
        _config.showPanel(
          EditorPanel.terminal,
          terminalIndex: closedIndex.clamp(0, _terminals.length - 1),
        ),
      );
    }
    final next = _activeTerminal;
    _focus.requestFocus(next?.focusId ?? 'editor');
    return runtime.Cmd.none();
  }

  runtime.Cmd _requestQuit() {
    final dirtyCount = _workspace.openBuffers
        .where((buffer) => buffer.isDirty)
        .length;
    if (dirtyCount == 0) return _shutdownAndQuit();

    setState(() {
      _quitConfirmationOpen = true;
      _activity = '$dirtyCount modified buffer${dirtyCount == 1 ? "" : "s"}';
    });
    final decision = w.showDialog<_QuitAction>(
      context: context,
      barrierDismissible: true,
      builder: (_) => _QuitConfirmDialog(dirtyCount: dirtyCount),
    );
    return runtime.Cmd.perform(
      () => decision,
      onSuccess: (action) => _QuitResolved(action),
      onError: (error, _) => _EditorFailure(error),
    );
  }

  Future<void> _saveDirtyBuffersForQuit() async {
    final dirtyBuffers = _workspace.openBuffers
        .where((buffer) => buffer.isDirty)
        .toList(growable: false);
    for (final buffer in dirtyBuffers) {
      await _workspace.save(buffer);
    }
    if (_workspace.openBuffers.any((buffer) => buffer.isDirty)) {
      throw StateError('A buffer changed while saving; quit was cancelled.');
    }
  }

  runtime.Cmd _shutdownAndQuit() {
    final terminals = List<PseudoTerminal>.of(_ownedTerminals);
    final exits = [for (final pty in terminals) _stopPty(pty)];
    _updateConfig(_config.hidePanel());
    setState(() => _activity = 'Shutting down terminals${EllipsisChars.horizontal}');
    if (terminals.isEmpty) return runtime.Cmd.quit();

    return runtime.Cmd.perform(
      () => Future.wait(exits),
      onSuccess: (_) => const runtime.QuitMsg(),
      onError: (_, _) => const runtime.QuitMsg(),
    );
  }

  runtime.Cmd _toggleExplorer() {
    final visible = !_explorerVisible;
    _updateConfig(_config.copyWith(explorerVisible: visible));
    setState(() => _activity = visible ? 'Explorer shown' : 'Explorer hidden');
    _focus.requestFocus(visible ? 'explorer' : 'editor');
    return runtime.Cmd.none();
  }

  runtime.Cmd _togglePanel() {
    if (!_panelVisible && _terminalPanelSelected) return _showTerminal();
    return _panelVisible
        ? _hidePanel()
        : _showPanel(_config.hiddenFrom, 'Bottom panel');
  }

  runtime.Cmd _hidePanel() {
    _updateConfig(_config.hidePanel());
    setState(() => _activity = 'Bottom panel hidden');
    _focus.requestFocus('editor');
    return runtime.Cmd.none();
  }

  runtime.Cmd _toggleMarkdownPreview() {
    final buffer = _buffer;
    if (buffer == null || !_isMarkdown(buffer)) {
      setState(() => _activity = 'Markdown preview requires a Markdown buffer');
      return runtime.Cmd.none();
    }

    setState(() {
      if (_showsMarkdownPreview(buffer)) {
        _hiddenMarkdownPreviews.add(buffer.file.path);
        _activity = 'Markdown preview hidden';
      } else {
        _hiddenMarkdownPreviews.remove(buffer.file.path);
        _activity = 'Markdown preview shown';
      }
    });
    _focus.requestFocus('editor');
    return runtime.Cmd.none();
  }

  bool _isMarkdown(EditorBuffer buffer) => buffer.file.language == 'markdown';

  bool _showsMarkdownPreview(EditorBuffer buffer) =>
      _isMarkdown(buffer) &&
      !_hiddenMarkdownPreviews.contains(buffer.file.path);

  void _disposeBufferUi(EditorBuffer buffer) {
    _editorScrollControllers.remove(buffer.file.path)?.dispose();
    _hiddenMarkdownPreviews.remove(buffer.file.path);
  }

  @override
  w.Widget build(w.BuildContext context) {
    return w.KeymapHubScope(
      hub: _hub,
      child: w.MemoryRouteInformationProvider(
        initialRouteInformation: w.RouteInformation(uri: _config.toUri()),
        child: w.Router<EditorRouteConfig>(
          routerDelegate: _router,
          routeInformationParser: EditorRouteInformationParser(),
        ),
      ),
    );
  }

  /// App-surface custom handler: `?` opens the shortcuts sheet, but
  /// only in normal mode with the editor focused — in insert mode (or
  /// anywhere text is being typed) `?` is ordinary input. Fixed `?`
  /// bindings cannot express that, so help is claimed here instead of
  /// through the bindings engine.
  runtime.KeymapLayerResult _appSurfaceMessage(runtime.Msg msg) {
    if (msg is runtime.KeyMsg &&
        msg.key.type == KeyType.runes &&
        msg.key.char == '?' &&
        !_dialogOpen &&
        !_paletteOpen &&
        _buffer?.modal.mode == ModalEditingMode.normal &&
        _focus.isFocused('editor', searchPath: true)) {
      return runtime.KeymapLayerClaim(
        runtime.KeymapActionMsg(
          id: runtime.shortcutHelpActionId,
          surfaceId: 'editor-app',
          sequence: const ['?'],
          key: msg.key,
        ),
      );
    }
    return const runtime.KeymapLayerPass();
  }

  /// Terminal-surface custom handler: while a terminal is focused,
  /// claim every key unchanged so the app surface underneath never
  /// sees terminal input; the surface's bindings (ctrl+d / ctrl+`)
  /// still fire first. Passes everything while unfocused.
  runtime.KeymapLayerResult _terminalSurfaceMessage(runtime.Msg msg) {
    if (_terminalHasFocus && msg is runtime.KeyMsg) {
      return runtime.KeymapLayerClaim(msg);
    }
    return const runtime.KeymapLayerPass();
  }

  /// Workbench page content, built by [EditorRouterDelegate].
  w.Widget _buildWorkbench(w.BuildContext context) {
    final theme = w.ThemeScope.of(context);
    final workbench = w.Container(
      color: theme.background,
      child: w.LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth.isFinite
              ? constraints.maxWidth.toInt()
              : 100;
          final height = constraints.maxHeight.isFinite
              ? constraints.maxHeight.toInt()
              : 32;
          final showSidebar = _explorerVisible && width >= 56;
          final defaultExplorerWidth = width >= 110 ? 28 : 22;
          final explorerWidth = showSidebar
              ? (_explorerWidth ?? defaultExplorerWidth).clamp(16, width - 37)
              : 0;
          final editorWidth = showSidebar ? width - explorerWidth - 1 : width;
          final showPanel = _panelVisible && height >= 12;

          final editorArea = _buildEditorArea(
            context,
            availableWidth: editorWidth,
            availableHeight: (height - 1).clamp(1, height),
            showPanel: showPanel,
          );
          // Prompts overlay the whole workbench (not the editor
          // pane) so they mount even with no buffer open.
          final promptLeft = (showSidebar ? explorerWidth + 1 : 0) + 7;
          return w.Stack(
            fit: w.StackFit.expand,
            children: [
              w.Column(
                gap: 0,
                crossAxisAlignment: w.CrossAxisAlignment.stretch,
                children: [
                  w.Expanded(
                    child: showSidebar
                        ? w.ResizableSplitView(
                            key: const w.ValueKey('workbench-split'),
                            initialFirstExtent: explorerWidth,
                            firstExtent: explorerWidth,
                            minFirstExtent: 16,
                            minSecondExtent: 36,
                            onChanged: (extent) {
                              setState(() => _explorerWidth = extent);
                            },
                            separator: w.Container(
                              color: theme.resolvedSurfaceVariant,
                              child: w.Text(
                                PanelBoxChars.single.vertical,
                                style: theme.labelSmall.copy().foreground(
                                  theme.border,
                                ),
                              ),
                            ),
                            first: _buildExplorer(context, height: height - 1),
                            second: editorArea,
                          )
                        : editorArea,
                  ),
                  // Rebuilds from controller notifications
                  // (cursor/diagnostics/text) without going
                  // through whole-screen setState; the memoized
                  // builder still returns the identical widget
                  // when no status input changed.
                  w.ListenableBuilder(
                    listenable: _buffer?.controller ?? _statusFallback,
                    builder: (context, _) => _buildStatusLine(context),
                  ),
                ],
              ),
              if (_renameOpen)
                w.Positioned(
                  left: promptLeft,
                  top: 2,
                  child: _buildRenamePopup(context),
                ),
              if (_settingsOpen)
                w.Positioned(
                  left: promptLeft,
                  bottom: 3,
                  child: _buildSettingsPopup(context),
                ),
              if (_bufferSearchOpen)
                w.Positioned(
                  left: promptLeft,
                  bottom: 1,
                  child: _buildBufferSearchPrompt(context),
                ),
              if (_filePromptOpen)
                w.Positioned(
                  left: promptLeft,
                  top: 2,
                  child: _buildFilePrompt(context),
                ),
              if (_exPromptOpen)
                w.Positioned(
                  left: promptLeft,
                  bottom: 1,
                  child: _buildExPrompt(context),
                ),
            ],
          );
        },
      ),
    );
    // Inline diagnostic details render inside the editor pane
    // (see _buildEditablePane), anchored under the diagnostic line
    // instead of the workbench edge, so they never spill over the
    // explorer or Markdown preview panes.
    final content = workbench;
    final palette = w.CommandPalette(
      open: _paletteOpen,
      title: 'COMMAND PALETTE',
      hint: 'Type a command or file name',
      width: 64,
      maxHeight: 18,
      // Lazy: closed palette gets a constant empty list so edits do
      // not rebuild (and re-scan diagnostics for) up to 500 items.
      items: _paletteOpen ? _paletteItems() : const [],
      onDismiss: _dismissPalette,
      onSelect: _selectPaletteItem,
      previewBuilder: _palettePreview,
      child: content,
    );
    // Bottom surface: editor chrome. Mounted first, so surfaces
    // registered later (terminal) sit above it in the hub stack.
    final appSurface = w.ShortcutSurfaceScope(
      surfaceId: 'editor-app',
      bindings: _activeAppBindings,
      onMessage: _appSurfaceMessage,
      child: palette,
    );
    // Top surface for terminal input. Always mounted (bindings and
    // handler gate on focus) so toggling terminal focus never shifts
    // widget slots around the palette — that would remount the whole
    // workbench, stealing focus back to the editor's autofocus and
    // re-subscribing the terminal view to its PTY stream.
    return w.ThemeScope(
      theme: PresetThemes.byName(_settings.theme),
      child: w.ShortcutSurfaceScope(
        surfaceId: 'editor-terminal',
        bindings: _terminalHasFocus ? editorTerminalBindings : const [],
        onMessage: _terminalSurfaceMessage,
        child: appSurface,
      ),
    );
  }

  w.Widget _buildExplorer(w.BuildContext context, {required int height}) {
    final theme = w.ThemeScope.of(context);
    return w.LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.isFinite
            ? constraints.maxWidth.toInt()
            : 24;
        final activePath = _buffer?.file.path;
        return w.Container(
          color: theme.surface,
          child: w.Column(
            gap: 0,
            crossAxisAlignment: w.CrossAxisAlignment.stretch,
            children: [
              w.Container(
                padding: const w.EdgeInsets.symmetric(horizontal: 1),
                color: theme.surface,
                child: w.Row(
                  children: [
                    w.Text(
                      '◇',
                      style: theme.titleSmall.copy().foreground(theme.primary),
                    ),
                    w.SizedBox(width: 1),
                    w.Expanded(
                      child: w.Text(
                        p.basename(_workspace.root),
                        style: theme.titleSmall.copy().foreground(
                          theme.onSurface,
                        ),
                        softWrap: false,
                        overflow: w.TextOverflow.ellipsis,
                      ),
                    ),
                    w.Text('^B', style: theme.labelSmall),
                  ],
                ),
              ),
              w.Expanded(
                child: w.TreeView<EditorFileEntry?>.model(
                  key: const w.ValueKey('workspace-file-tree'),
                  model: _fileTree,
                  height: (height - 1).clamp(4, 80),
                  width: (width - 1).clamp(4, 200),
                  showScrollbar: true,
                  focusController: _focus,
                  focusId: 'explorer',
                  itemBuilder: (context, row) =>
                      _buildExplorerRow(context, row, activePath, width),
                  onActivated: (item) {
                    final file = item.value;
                    return file == null ? runtime.Cmd.none() : _open(file);
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  w.Widget _buildExplorerRow(
    w.BuildContext context,
    TreeRow<EditorFileEntry?> row,
    String? activePath,
    int width,
  ) {
    final theme = w.ThemeScope.of(context);
    final item = row.item;
    final file = item.value;
    final isDirectory = file == null;
    final isActive = file != null && activePath == file.path;
    final isOpen = file != null && _workspace.isOpenPath(file.path);
    final leading = isDirectory
        ? row.isExpanded
              ? '▾ '
              : '▸ '
        : isActive
        ? '${Circles.filled} '
        : '  ';
    final trailing = isDirectory
        ? ' ${item.children.length}'
        : isOpen
        ? '  ${Circles.filled}'
        : '';
    final line = '${row.prefix}${row.connector}$leading${item.label}$trailing';
    final visible = _panExplorerLine(
      line,
      _fileTree.horizontalOffset,
      (width - 2).clamp(4, 200),
    );
    return w.ListTile(
      key: w.ValueKey('explorer:${item.id}'),
      dense: true,
      selected: isActive,
      padding: w.EdgeInsets.zero,
      background: theme.surface,
      selectedBackground: theme.listRowSelectedBackground,
      foreground: isDirectory
          ? theme.primary
          : isOpen
          ? theme.onSurface
          : theme.resolvedOnSurfaceVariant,
      selectedForeground: theme.listRowSelectedForeground,
      titleStyle: isDirectory
          ? theme.labelMedium.copy().bold()
          : theme.bodyMedium,
      title: w.Text(
        visible,
        softWrap: false,
        overflow: w.TextOverflow.clip,
        maxWidth: (width - 2).clamp(4, 200),
      ),
    );
  }

  w.Widget _buildEditorArea(
    w.BuildContext context, {
    required int availableWidth,
    required int availableHeight,
    required bool showPanel,
  }) {
    final theme = w.ThemeScope.of(context);
    final separatorExtent = showPanel ? 1 : 0;
    final maximumPanelHeight = (availableHeight - 5 - separatorExtent).clamp(
      0,
      availableHeight,
    );
    final panelHeight = showPanel
        ? _bottomPanelHeight.clamp(5, maximumPanelHeight)
        : 0;
    final editorHeight = availableHeight - panelHeight - separatorExtent;
    final terminalHeight =
        (showPanel ? panelHeight - 1 : _bottomPanelHeight - 1).clamp(
          1,
          availableHeight,
        );

    return w.SizedBox(
      height: availableHeight,
      child: w.ResizableSplitView(
        key: const w.ValueKey('editor-bottom-panel-split'),
        axis: w.Axis.vertical,
        initialFirstExtent: editorHeight,
        firstExtent: editorHeight,
        minFirstExtent: 4,
        minSecondExtent: showPanel ? 5 : 0,
        separatorExtent: separatorExtent,
        separator: showPanel
            ? w.Container(
                key: const w.ValueKey('editor-bottom-divider'),
                color: theme.border,
                child: w.Text(
                  PanelBoxChars.heavy.horizontal,
                  style: theme.labelSmall.copy().foreground(theme.border),
                ),
              )
            : null,
        onChanged: showPanel
            ? (firstExtent) {
                setState(() {
                  _bottomPanelHeight =
                      availableHeight - firstExtent - separatorExtent;
                });
              }
            : null,
        first: w.LayoutBuilder(
          builder: (context, editorConstraints) {
            // The focused leaf always mirrors the workspace-active
            // buffer, so every activation path (tabs, explorer,
            // palette, definition jumps) retargets the focused
            // pane while unfocused panes keep their own buffers.
            final focusedLeaf = _findSplitLeaf(_splitRoot, _focusedSplitId);
            if (focusedLeaf != null && _buffer != null) {
              focusedLeaf.bufferPath = _buffer!.file.path;
            }
            _syncVisiblePaths();
            return _buildSplitTree(context, _splitRoot);
          },
        ),
        second: _buildBottomPanel(
          context,
          terminalWidth: availableWidth,
          terminalHeight: terminalHeight,
        ),
      ),
    );
  }

  /// Renders the recursive split tree rooted at [node]. Branches
  /// use [w.ResizableSplitView] with the extents persisted on the
  /// node by its `onChanged`.
  w.Widget _buildSplitTree(w.BuildContext context, _SplitNode node) {
    if (node is _SplitLeaf) {
      final focused = node.id == _focusedSplitId;
      final buffer = _bufferForPath(node.bufferPath) ?? _buffer;
      return w.LayoutBuilder(
        builder: (context, constraints) {
          final height = constraints.maxHeight.isFinite
              ? constraints.maxHeight.toInt()
              : 24;
          return _buildEditorContent(
            context,
            editorHeight: height.clamp(1, 100000),
            buffer: buffer,
            focused: focused,
            splitLeafId: node.id,
          );
        },
      );
    }
    final branch = node as _SplitBranch;
    return w.LayoutBuilder(
      builder: (context, constraints) {
        final available = branch.sideBySide
            ? constraints.maxWidth.toInt()
            : constraints.maxHeight.toInt();
        _splitAvailable[branch.id] = available;
        final minimum = branch.sideBySide ? 20 : 6;
        final extent = (branch.firstExtent ?? (available ~/ 2)).clamp(
          minimum,
          (available - minimum - 1).clamp(minimum, available),
        );
        return w.ResizableSplitView(
          key: w.ValueKey('split:${branch.id}'),
          axis: branch.sideBySide ? w.Axis.horizontal : w.Axis.vertical,
          initialFirstExtent: extent,
          firstExtent: extent,
          minFirstExtent: minimum,
          minSecondExtent: minimum,
          separator: w.Container(
            color: w.ThemeScope.of(context).border,
            child: w.Text(
              branch.sideBySide ? PanelBoxChars.single.vertical : PanelBoxChars.heavy.horizontal,
              style: w.ThemeScope.of(context).labelSmall,
            ),
          ),
          onChanged: (value) => setState(() => branch.firstExtent = value),
          first: _buildSplitTree(context, branch.first),
          second: _buildSplitTree(context, branch.second),
        );
      },
    );
  }

  EditorBuffer? _bufferForPath(String? path) {
    if (path == null) return null;
    for (final buffer in _workspace.openBuffers) {
      if (buffer.file.path == path) return buffer;
    }
    return null;
  }

  String _nextSplitId(String prefix) => '$prefix-${_splitSequence++}';

  /// Pushes the leaf-visible buffer paths to the workspace so
  /// background work is gated on shown, not just active. The
  /// framework has no post-frame hook, so a guarded microtask keeps
  /// signal-effect side effects (timer cancels, layer clears) out
  /// of build while still landing before any debounce timer fires.
  void _syncVisiblePaths() {
    final activePath = _buffer?.file.path;
    final visible = <String>{
      for (final leaf in _splitLeaves(_splitRoot))
        ?(leaf.bufferPath ?? activePath),
    };
    final pushed = _pushedVisiblePaths;
    if (pushed != null &&
        pushed.length == visible.length &&
        pushed.containsAll(visible)) {
      return;
    }
    _pushedVisiblePaths = visible;
    scheduleMicrotask(() {
      if (mounted) _workspace.setVisiblePaths(visible);
    });
  }

  List<_SplitLeaf> _splitLeaves(_SplitNode node) => switch (node) {
    _SplitLeaf leaf => [leaf],
    _SplitBranch branch => [
      ..._splitLeaves(branch.first),
      ..._splitLeaves(branch.second),
    ],
  };

  _SplitLeaf? _findSplitLeaf(_SplitNode node, String id) {
    for (final leaf in _splitLeaves(node)) {
      if (leaf.id == id) return leaf;
    }
    return null;
  }

  _SplitNode _replaceSplitLeaf(
    _SplitNode node,
    String id,
    _SplitNode Function(_SplitLeaf leaf) replacement,
  ) {
    if (node is _SplitLeaf) {
      return node.id == id ? replacement(node) : node;
    }
    final branch = node as _SplitBranch;
    branch.first = _replaceSplitLeaf(branch.first, id, replacement);
    branch.second = _replaceSplitLeaf(branch.second, id, replacement);
    return branch;
  }

  _SplitNode? _removeSplitLeaf(_SplitNode node, String id) {
    if (node is _SplitLeaf) return node.id == id ? null : node;
    final branch = node as _SplitBranch;
    branch.first = _removeSplitLeaf(branch.first, id) ?? branch.first;
    if (branch.first is _SplitLeaf && (branch.first as _SplitLeaf).id == id) {
      return branch.second;
    }
    final second = _removeSplitLeaf(branch.second, id);
    if (second == null) return branch.first;
    branch.second = second;
    if (branch.second is _SplitLeaf && (branch.second as _SplitLeaf).id == id) {
      return branch.first;
    }
    return branch;
  }

  /// Focuses the pane [leafId] (activating its buffer) and asks
  /// for the editor focus to be re-established next cycle.
  runtime.Cmd _focusSplitPane(String leafId) {
    final leaf = _findSplitLeaf(_splitRoot, leafId);
    if (leaf == null) return runtime.Cmd.none();
    setState(() => _focusedSplitId = leafId);
    final buffer = _bufferForPath(leaf.bufferPath);
    if (buffer != null && !identical(buffer, _buffer)) {
      _workspace.activate(buffer);
    }
    return runtime.Cmd.delayed(
      Duration.zero,
      () => const _EditorFocusRequest(),
    );
  }

  /// Splits the focused pane. The new pane starts with [path]'s
  /// buffer (or the focused pane's buffer) and takes focus.
  runtime.Cmd _splitPane({required bool sideBySide, String? path}) {
    final focused = _findSplitLeaf(_splitRoot, _focusedSplitId);
    if (focused == null) return runtime.Cmd.none();
    final bufferPath = path ?? focused.bufferPath ?? _buffer?.file.path;
    final leaf = _SplitLeaf(_nextSplitId('leaf'), bufferPath: bufferPath);
    setState(() {
      _splitRoot = _replaceSplitLeaf(
        _splitRoot,
        focused.id,
        (old) => _SplitBranch(
          _nextSplitId('split'),
          sideBySide: sideBySide,
          first: old,
          second: leaf,
        ),
      );
      _focusedSplitId = leaf.id;
      _activity = sideBySide ? 'Split right' : 'Split down';
    });
    return runtime.Cmd.delayed(
      Duration.zero,
      () => const _EditorFocusRequest(),
    );
  }

  /// Closes the focused pane (the buffer itself stays open).
  runtime.Cmd _closePane() {
    if (_splitRoot is _SplitLeaf) {
      setState(() => _activity = 'Cannot close the last pane');
      return runtime.Cmd.none();
    }
    final remaining = _removeSplitLeaf(_splitRoot, _focusedSplitId);
    if (remaining == null) return runtime.Cmd.none();
    setState(() {
      _splitRoot = remaining;
      _focusedSplitId = _splitLeaves(remaining).first.id;
      _activity = 'Closed pane';
    });
    final leaf = _findSplitLeaf(_splitRoot, _focusedSplitId);
    final buffer = _bufferForPath(leaf?.bufferPath);
    if (buffer != null) _workspace.activate(buffer);
    return runtime.Cmd.delayed(
      Duration.zero,
      () => const _EditorFocusRequest(),
    );
  }

  runtime.Cmd _onlyPane() {
    final focused = _findSplitLeaf(_splitRoot, _focusedSplitId);
    if (focused == null) return runtime.Cmd.none();
    setState(() {
      _splitRoot = focused;
      _activity = 'Only pane';
    });
    return runtime.Cmd.delayed(
      Duration.zero,
      () => const _EditorFocusRequest(),
    );
  }

  /// Moves pane focus by [step] in depth-first order.
  runtime.Cmd _focusAdjacentPane(int step) {
    final leaves = _splitLeaves(_splitRoot);
    if (leaves.length < 2) return runtime.Cmd.none();
    final index = leaves.indexWhere((leaf) => leaf.id == _focusedSplitId);
    final next = leaves[(index + step).clamp(0, leaves.length - 1)];
    if (next.id == _focusedSplitId) return runtime.Cmd.none();
    return _focusSplitPane(next.id);
  }

  /// Path of (branch, inFirst) steps from the root to the focused
  /// leaf, root-first; empty when the root itself is focused.
  List<({_SplitBranch branch, bool inFirst})> _splitPathToFocused() {
    List<({_SplitBranch branch, bool inFirst})>? walk(_SplitNode node) {
      if (node is _SplitLeaf) {
        return node.id == _focusedSplitId ? const [] : null;
      }
      final branch = node as _SplitBranch;
      final left = walk(branch.first);
      if (left != null) return [(branch: branch, inFirst: true), ...left];
      final right = walk(branch.second);
      if (right != null) return [(branch: branch, inFirst: false), ...right];
      return null;
    }

    return walk(_splitRoot) ?? const [];
  }

  /// Ctrl+W +/-/>/<: grow or shrink the focused pane along the
  /// nearest suitable ancestor branch by [delta] cells.
  runtime.Cmd _resizeFocusedPane({required bool stacked, required int delta}) {
    final path = _splitPathToFocused();
    for (final step in path.reversed) {
      final branch = step.branch;
      // Stacked branches (sideBySide=false) resize by height;
      // side-by-side branches resize by width.
      if (branch.sideBySide == stacked) continue;
      final available = _splitAvailable[branch.id] ?? 24;
      final minimum = branch.sideBySide ? 20 : 6;
      final maximum = (available - minimum - 1).clamp(minimum, available);
      final current = (branch.firstExtent ?? (available ~/ 2)).clamp(
        minimum,
        maximum,
      );
      final next = (step.inFirst ? current + delta : current - delta).clamp(
        minimum,
        maximum,
      );
      setState(() {
        branch.firstExtent = next;
        _activity = 'Pane resized ($next)';
      });
      return runtime.Cmd.none();
    }
    setState(
      () => _activity =
          'No ${stacked ? 'horizontal' : 'vertical'} split to resize',
    );
    return runtime.Cmd.none();
  }

  /// Ctrl+W =: clear stored extents so every branch halves evenly.
  runtime.Cmd _equalizePanes() {
    void clear(_SplitNode node) {
      if (node is _SplitBranch) {
        node.firstExtent = null;
        clear(node.first);
        clear(node.second);
      }
    }

    setState(() {
      clear(_splitRoot);
      _activity = 'Panes equalized';
    });
    return runtime.Cmd.none();
  }

  w.Widget _buildEditorContent(
    w.BuildContext context, {
    required int editorHeight,
    EditorBuffer? buffer,
    bool focused = true,
    String splitLeafId = 'leaf-0',
  }) {
    buffer ??= _buffer;
    if (buffer == null) {
      final theme = w.ThemeScope.of(context);
      return w.Center(
        child: w.Column(
          mainAxisSize: w.MainAxisSize.min,
          gap: 1,
          children: [
            w.Text(
              'ARTISANAL',
              style: theme.titleLarge.copy().foreground(theme.primary),
            ),
            w.Text('No open buffer', style: theme.bodyMedium),
            w.Text('Ctrl+P open file', style: theme.labelSmall),
          ],
        ),
      );
    }
    final leafBuffer = buffer;
    final contentHeight = (editorHeight - 1).clamp(1, editorHeight);
    final openBuffers = _workspace.openBuffers;
    final editorScroll = _editorScrollControllers.putIfAbsent(
      leafBuffer.file.path,
      () => _EditorScrollController(leafBuffer),
    )
      ..viewportExtent = (contentHeight - 3).clamp(1, contentHeight)
      ..disableAnimations = w.MediaQuery.disableAnimationsOf(context);

    return w.Column(
      gap: 0,
      crossAxisAlignment: w.CrossAxisAlignment.stretch,
      children: [
        _buildBufferTabs(context, openBuffers, leafBuffer),
        w.Container(
          height: contentHeight,
          child: w.LayoutBuilder(
            builder: (context, constraints) {
              final editorPane = _buildEditablePane(
                context,
                leafBuffer,
                editorScroll,
                contentHeight,
                focused: focused,
                splitLeafId: splitLeafId,
              );
              if (!_showsMarkdownPreview(leafBuffer)) return editorPane;

              final width = constraints.maxWidth.isFinite
                  ? constraints.maxWidth.toInt()
                  : 80;
              final initialEditorWidth = (width * 0.55).round();
              return w.ResizableSplitView(
                key: w.ValueKey(
                  'markdown-preview-split:${leafBuffer.file.path}',
                ),
                initialFirstExtent: initialEditorWidth,
                minFirstExtent: 32,
                minSecondExtent: 24,
                separator: w.Container(
                  color: w.ThemeScope.of(context).border,
                  child: w.Text(
                    PanelBoxChars.single.vertical,
                    style: w.ThemeScope.of(context).labelSmall,
                  ),
                ),
                first: editorPane,
                second: _buildMarkdownPreview(
                  context,
                  leafBuffer,
                  contentHeight,
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  w.Widget _buildEditablePane(
    w.BuildContext context,
    EditorBuffer buffer,
    _EditorScrollController editorScroll,
    int editorHeight, {
    bool focused = true,
    String splitLeafId = 'leaf-0',
  }) {
    // Popups anchor at the cursor (or hover target), below the
    // anchor line unless that would overflow the pane.
    final cursorOffset = buffer.controller.model.cursorOffset;
    final completionCount = buffer.controller.model.completionItems.length;
    final completionAnchor = _popupAnchor(
      buffer,
      cursorOffset,
      (completionCount > 10 ? 10 : completionCount) + 3,
      editorHeight,
      popupWidth: 42,
    );
    final simpleAnchor = _popupAnchor(buffer, cursorOffset, 6, editorHeight);
    final hoverAnchor = _popupAnchor(
      buffer,
      _hoverOffset ?? cursorOffset,
      _hover == null
          ? 6
          : _boundedHoverContents(_hover!.contents).split('\n').length + 3,
      editorHeight,
      popupWidth: 52,
    );
    return w.Stack(
      height: editorHeight,
      fit: w.StackFit.expand,
      children: [
        w.GestureDetector(
          // Tapping an unfocused pane focuses it (and activates its
          // buffer); tapping the focused pane reveals the inline
          // diagnostic at the position, as before.
          onTapUp: (details) => focused
              ? _showInlineDiagnostic(buffer)
              : _focusSplitPane(splitLeafId),
          child: w.Scrollbar(
            key: w.ValueKey('editor-scrollbar:${buffer.file.path}'),
            controller: editorScroll,
            overlay: true,
            enableHover: true,
            mouseWheelDelta: 3,
            zoneId: 'editor-scrollbar:${buffer.file.path}',
            child: editors.CodeEditor(
              key: w.ValueKey(buffer.file.path),
              title: buffer.file.relativePath,
              language: buffer.file.language,
              controller: buffer.controller,
              focusController: _focus,
              // Only the focused leaf owns the shared 'editor'
              // focus id that keyboard routing gates on; other
              // panes register under their own id.
              focusId: focused ? 'editor' : 'split-pane:$splitLeafId',
              autofocus: focused,
              height: editorHeight,
              showLineNumbers: _settings.showLineNumbers,
              showPreview: false,
              showHelpBar: false,
              showChrome: false,
              showDiagnosticBanner: false,
              softWrap: _settings.softWrap,
              showSaveStatus: false,
              // Tree-sitter (when active for this buffer) owns
              // highlighting; running CodeEditor's built-in session
              // too made colors flap between palettes per keystroke.
              syntaxHighlightingEnabled: !buffer.hasExternalSyntax,
              // No onChanged: the widget/controller listeners already
              // rebuild on notify, and passing a callback here made
              // TextArea materialize (join) the whole document text
              // on every keystroke to deliver it.
              onGutterTap: (line) =>
                  _toggleBreakpointAt(buffer.file.path, line + 1),
              onHoverPosition: (line, column) =>
                  _scheduleMouseHover(buffer, line, column),
              onContextMenu: (line, column) {
                final focusCmd = focused
                    ? runtime.Cmd.none()
                    : _focusSplitPane(splitLeafId);
                buffer.controller.setCursor(line, column);
                final actionsCmd = _requestCodeActions();
                return identical(focusCmd, runtime.Cmd.none())
                    ? actionsCmd
                    : runtime.Cmd.batch([focusCmd, actionsCmd]);
              },
              onSave: (_) => _save(),
            ),
          ),
        ),
        if (buffer.controller.model.completionVisible)
          w.Positioned(
            left: completionAnchor.left,
            top: completionAnchor.top,
            child: _buildCompletionPopup(context, buffer),
          ),
        if (_codeActions != null)
          w.Positioned(
            left: simpleAnchor.left,
            top: simpleAnchor.top,
            child: _buildCodeActionsPopup(context),
          ),
        if (_references != null)
          w.Positioned(
            left: simpleAnchor.left,
            top: simpleAnchor.top,
            child: _buildReferencesPopup(context),
          ),
        if (_documentSymbols != null)
          w.Positioned(
            left: simpleAnchor.left,
            top: simpleAnchor.top,
            child: _buildSymbolsPopup(context),
          ),
        // Rename/buffer-search/file prompts overlay the workbench
        // (see _buildWorkbench) so they mount even with no buffer.
        if (_hover case final hover? when identical(buffer, _hoverBuffer))
          w.Positioned(
            left: hoverAnchor.left,
            top: hoverAnchor.top,
            child: _buildHoverPopup(hover),
          ),
        if (_syntaxInfo case final info? when identical(buffer, _buffer))
          w.Positioned(
            left: simpleAnchor.left,
            top: simpleAnchor.top,
            child: _buildSyntaxInfoPopup(context, info),
          ),
        if (_signatureHelp?.active != null)
          w.Positioned(
            left: simpleAnchor.left,
            top: simpleAnchor.top,
            child: _buildSignaturePopup(context),
          ),
      ],
    );
  }

  w.Widget _buildMarkdownPreview(
    w.BuildContext context,
    EditorBuffer buffer,
    int editorHeight,
  ) {
    final theme = w.ThemeScope.of(context);
    return w.Container(
      color: theme.background,
      child: w.Column(
        gap: 0,
        crossAxisAlignment: w.CrossAxisAlignment.stretch,
        children: [
          w.Container(
            color: theme.resolvedSurfaceVariant,
            padding: const w.EdgeInsets.only(left: 1),
            child: w.Row(
              gap: 0,
              children: [
                w.Text('MARKDOWN PREVIEW', style: theme.labelSmall),
                w.Spacer(),
                w.GestureDetector(
                  key: w.ValueKey('close-markdown-preview:${buffer.file.path}'),
                  onTap: _toggleMarkdownPreview,
                  child: w.Container(
                    padding: const w.EdgeInsets.symmetric(horizontal: 1),
                    child: w.Text('×', style: theme.labelSmall),
                  ),
                ),
              ],
            ),
          ),
          w.Expanded(
            child: w.LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth.isFinite
                    ? constraints.maxWidth.toInt()
                    : 40;
                final height = constraints.maxHeight.isFinite
                    ? constraints.maxHeight.toInt()
                    : editorHeight - 1;
                final markdownWidth = width - 4;
                final text = buffer.controller.text;
                if (_markdownPreviewCacheWidget != null &&
                    _markdownPreviewCachePath == buffer.file.path &&
                    _markdownPreviewCacheText == text &&
                    _markdownPreviewCacheWidth == width &&
                    _markdownPreviewCacheTheme == _settings.theme) {
                  return _markdownPreviewCacheWidget!;
                }
                final built = w.ScrollArea(
                  key: w.ValueKey('markdown-preview:${buffer.file.path}'),
                  width: width,
                  height: height,
                  padding: const w.EdgeInsets.only(
                    left: 1,
                    top: 1,
                    right: 2,
                    bottom: 1,
                  ),
                  child: w.MarkdownText(
                    data: text,
                    maxWidth: markdownWidth < 48 ? 48 : markdownWidth,
                    softWrap: true,
                    textStyle: theme.bodyMedium.copy().foreground(
                      theme.onBackground,
                    ),
                  ),
                );
                _markdownPreviewCachePath = buffer.file.path;
                _markdownPreviewCacheText = text;
                _markdownPreviewCacheWidth = width;
                _markdownPreviewCacheTheme = _settings.theme;
                _markdownPreviewCacheWidget = built;
                return built;
              },
            ),
          ),
        ],
      ),
    );
  }

  runtime.Cmd _showInlineDiagnostic(EditorBuffer buffer) {
    final diagnostic = buffer.controller.activeDiagnostic;
    final hadInline = _inlineDiagnostic != null;
    _dismissInlineDiagnostic();
    if (diagnostic == null) {
      // No-op click: avoid a full workbench rebuild (which
      // repaints the status bar and reads as a flash).
      if (hadInline) setState(() {});
      return runtime.Cmd.none();
    }
    final position = buffer.controller.document.positionForOffset(
      diagnostic.startOffset,
    );
    buffer.controller.setVirtualLines(
      position.line,
      _inlineDiagnosticLines(diagnostic, position.column),
    );
    setState(() {
      _inlineDiagnostic = _InlineDiagnostic(
        path: buffer.file.path,
        diagnostic: diagnostic,
        line: position.line,
        column: position.column,
      );
      _activity = _problemLocation(buffer, diagnostic);
    });
    // The tap is handled mid-dispatch: descendant setState calls
    // from the controller notification can be consumed by the
    // in-progress update walk before the render object relayouts.
    // A follow-up message next cycle forces the repaint.
    return runtime.Cmd.delayed(
      Duration.zero,
      () => const _InlineDiagnosticShown(),
    );
  }

  /// Virtual lines for [diagnostic]: a connector row under the
  /// source line, aligned at [column], wrapping long messages.
  List<String> _inlineDiagnosticLines(
    TextDiagnosticRange diagnostic,
    int column,
  ) {
    final marker = switch (diagnostic.severity) {
      TextDiagnosticSeverity.error => '×',
      TextDiagnosticSeverity.warning => Triangles.up,
      TextDiagnosticSeverity.info => 'i',
      TextDiagnosticSeverity.hint => DotChars.middle,
    };
    final message =
        diagnostic.message ?? diagnostic.code ?? diagnostic.severity.name;
    final indent = ' ' * column;
    final wrapWidth = (72 - column - 3).clamp(16, 72);
    final wrapped = _wrapSignatureDoc('$marker $message', wrapWidth);
    return [
      for (var i = 0; i < wrapped.length; i++)
        '${i == 0 ? '$indent└─ ' : '$indent   '}${wrapped[i]}',
    ];
  }

  w.Widget _buildBufferTabs(
    w.BuildContext context,
    List<EditorBuffer> openBuffers,
    EditorBuffer activeBuffer,
  ) {
    final theme = w.ThemeScope.of(context);
    return w.Container(
      color: theme.background,
      child: w.Row(
        gap: 0,
        children: [
          for (final open in openBuffers)
            w.Container(
              key: w.ValueKey('buffer-tab:${open.file.path}'),
              color: identical(open, activeBuffer)
                  ? theme.resolvedSurfaceVariant
                  : theme.surface,
              child: w.Row(
                gap: 0,
                children: [
                  w.GestureDetector(
                    onTap: () {
                      setState(() {
                        _workspace.activate(open);
                        _hover = null;
                        _activity = 'Opened ${open.file.relativePath}';
                      });
                      _focus.requestFocus('editor');
                      return runtime.Cmd.none();
                    },
                    child: w.Container(
                      padding: const w.EdgeInsets.only(left: 1),
                      child: w.Row(
                        gap: 0,
                        children: [
                          w.Text(
                            identical(open, activeBuffer) ? BlockShades.left : ' ',
                            style: theme.labelMedium.copy().foreground(
                              theme.primary,
                            ),
                          ),
                          w.SizedBox(width: 1),
                          if (open.isDirty)
                            w.Text(
                              '${Circles.filled} ',
                              style: theme.labelSmall.copy().foreground(
                                theme.warning,
                              ),
                            ),
                          w.Text(
                            open.file.name,
                            style: identical(open, activeBuffer)
                                ? theme.titleSmall.copy().foreground(
                                    theme.onSurface,
                                  )
                                : theme.labelMedium,
                            softWrap: false,
                          ),
                        ],
                      ),
                    ),
                  ),
                  w.GestureDetector(
                    key: w.ValueKey('close-tab:${open.file.path}'),
                    onTap: () => _closeBuffer(open),
                    child: w.Container(
                      padding: const w.EdgeInsets.symmetric(horizontal: 1),
                      child: w.Text(
                        '×',
                        style: theme.labelMedium.copy().foreground(
                          identical(open, activeBuffer)
                              ? theme.onSurface
                              : theme.muted,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  w.Widget _buildCompletionPopup(w.BuildContext context, EditorBuffer buffer) {
    final theme = w.ThemeScope.of(context);
    final model = buffer.controller.model;
    final allItems = model.completionItems;
    // Window follows the selection so the current item stays in
    // view when navigating past the first screenful.
    const windowSize = 10;
    final selected = allItems.isEmpty
        ? 0
        : model.completionIndex.clamp(0, allItems.length - 1);
    final maxStart = allItems.length > windowSize
        ? allItems.length - windowSize
        : 0;
    final start = (selected - 4).clamp(0, maxStart);
    final end = (start + windowSize).clamp(0, allItems.length);
    final items = allItems.sublist(start, end);
    return w.Container(
      width: 42,
      foreground: theme.border,
      decoration: w.BoxDecoration(color: theme.surface, border: Border.normal),
      child: w.Column(
        gap: 0,
        crossAxisAlignment: w.CrossAxisAlignment.stretch,
        children: [
          w.Container(
            color: theme.resolvedSurfaceVariant,
            padding: const w.EdgeInsets.symmetric(horizontal: 1),
            child: w.Row(
              children: [
                w.Text('COMPLETIONS', style: theme.titleSmall),
                w.Spacer(),
                w.Text('esc close', style: theme.labelSmall),
              ],
            ),
          ),
          for (var index = start; index < end; index++)
            w.Container(
              color: index == selected
                  ? theme.listRowSelectedBackground
                  : theme.surface,
              padding: const w.EdgeInsets.symmetric(horizontal: 1),
              child: w.Text(
                '${index == selected ? "›" : " "} '
                '${items[index - start].label}'
                '${items[index - start].detail.isEmpty ? "" : "  ${items[index - start].detail}"}',
                style: index == selected
                    ? theme.bodyMedium.copy().foreground(
                        theme.listRowSelectedForeground,
                      )
                    : theme.bodyMedium,
                softWrap: false,
                overflow: w.TextOverflow.ellipsis,
                maxWidth: 38,
              ),
            ),
        ],
      ),
    );
  }

  w.Widget _buildCodeActionsPopup(w.BuildContext context) {
    final theme = w.ThemeScope.of(context);
    final actions = _codeActions!;
    return w.Container(
      width: 52,
      foreground: theme.border,
      decoration: w.BoxDecoration(color: theme.surface, border: Border.normal),
      child: w.Column(
        gap: 0,
        crossAxisAlignment: w.CrossAxisAlignment.stretch,
        children: [
          w.Container(
            color: theme.resolvedSurfaceVariant,
            padding: const w.EdgeInsets.symmetric(horizontal: 1),
            child: w.Row(
              children: [
                w.Text('CODE ACTIONS', style: theme.titleSmall),
                w.Spacer(),
                w.Text('esc close', style: theme.labelSmall),
              ],
            ),
          ),
          for (var index = 0; index < actions.length; index++)
            w.Container(
              color: index == _codeActionIndex
                  ? theme.listRowSelectedBackground
                  : theme.surface,
              padding: const w.EdgeInsets.symmetric(horizontal: 1),
              child: w.Text(
                '${index == _codeActionIndex ? "›" : " "} ${actions[index].title}',
                style: index == _codeActionIndex
                    ? theme.bodyMedium.copy().foreground(
                        theme.listRowSelectedForeground,
                      )
                    : theme.bodyMedium,
                softWrap: false,
                overflow: w.TextOverflow.ellipsis,
                maxWidth: 48,
              ),
            ),
        ],
      ),
    );
  }

  w.Widget _buildReferencesPopup(w.BuildContext context) {
    return _buildMatchPopup(
      context,
      title: 'REFERENCES',
      matches: _references!,
      selectedIndex: _referenceIndex,
      keyPrefix: 'reference-result',
      onSelect: (match) {
        setState(() => _references = null);
        return _openSearchMatch(match);
      },
    );
  }

  w.Widget _buildSymbolsPopup(w.BuildContext context) {
    return _buildMatchPopup(
      context,
      title: 'DOCUMENT SYMBOLS',
      matches: _documentSymbols!,
      selectedIndex: _documentSymbolIndex,
      keyPrefix: 'symbol-result',
      onSelect: (match) {
        setState(() => _documentSymbols = null);
        return _openSearchMatch(match);
      },
    );
  }

  /// Windowed match list popup shared by references and symbols.
  w.Widget _buildMatchPopup(
    w.BuildContext context, {
    required String title,
    required List<EditorSearchMatch> matches,
    required int selectedIndex,
    required String keyPrefix,
    required runtime.Cmd Function(EditorSearchMatch match) onSelect,
  }) {
    final theme = w.ThemeScope.of(context);
    const windowSize = 10;
    final maxStart = matches.length > windowSize
        ? matches.length - windowSize
        : 0;
    final start = (selectedIndex - 4).clamp(0, maxStart);
    final end = (start + windowSize).clamp(0, matches.length);
    return w.Container(
      width: 64,
      foreground: theme.border,
      decoration: w.BoxDecoration(color: theme.surface, border: Border.normal),
      child: w.Column(
        gap: 0,
        crossAxisAlignment: w.CrossAxisAlignment.stretch,
        children: [
          w.Container(
            color: theme.resolvedSurfaceVariant,
            padding: const w.EdgeInsets.symmetric(horizontal: 1),
            child: w.Row(
              children: [
                w.Text(title, style: theme.titleSmall),
                w.Spacer(),
                w.Text('esc close', style: theme.labelSmall),
              ],
            ),
          ),
          for (var i = start; i < end; i++)
            w.GestureDetector(
              key: w.ValueKey('$keyPrefix:$i'),
              onTap: () => onSelect(matches[i]),
              child: w.Container(
                color: i == selectedIndex
                    ? theme.listRowSelectedBackground
                    : theme.surface,
                padding: const w.EdgeInsets.symmetric(horizontal: 1),
                child: w.Text(
                  '${i == selectedIndex ? "›" : " "} '
                  '${matches[i].file.relativePath}:${matches[i].line + 1}:${matches[i].column + 1}  ${matches[i].lineText.trim()}',
                  style: i == selectedIndex
                      ? theme.bodyMedium.copy().foreground(
                          theme.listRowSelectedForeground,
                        )
                      : theme.bodyMedium,
                  softWrap: false,
                  overflow: w.TextOverflow.ellipsis,
                  maxWidth: 60,
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Visible documentation lines for the signature popup: wrapped
  /// to the popup width and windowed by [_signatureDocOffset]
  /// (↑/↓ scrolls while the popup is open).
  List<String> _signatureDocWindow(String doc) {
    final lines = _wrapSignatureDoc(doc.trim(), 58);
    if (lines.length <= 8) return lines;
    final start = _signatureDocOffset.clamp(0, lines.length - 8);
    return lines.sublist(start, start + 8);
  }

  w.Widget _buildSignaturePopup(w.BuildContext context) {
    final theme = w.ThemeScope.of(context);
    final signature = _signatureHelp!.active!;
    final activeParam = signature.activeParameter.clamp(
      0,
      signature.parameters.isEmpty ? 0 : signature.parameters.length - 1,
    );
    final paramLabel = signature.parameters.isEmpty
        ? null
        : signature.parameters[activeParam].label;
    final paramIndex = paramLabel == null || paramLabel.isEmpty
        ? -1
        : signature.label.indexOf(paramLabel, paramLabel.length);
    final labelSegments = paramIndex >= 0
        ? [
            signature.label.substring(0, paramIndex),
            paramLabel!,
            signature.label.substring(paramIndex + paramLabel.length),
          ]
        : [signature.label];
    return w.Container(
      width: 64,
      foreground: theme.border,
      decoration: w.BoxDecoration(color: theme.surface, border: Border.normal),
      child: w.Column(
        gap: 0,
        crossAxisAlignment: w.CrossAxisAlignment.stretch,
        children: [
          w.Container(
            color: theme.resolvedSurfaceVariant,
            padding: const w.EdgeInsets.symmetric(horizontal: 1),
            child: w.Row(
              children: [
                w.Text('SIGNATURE', style: theme.titleSmall),
                w.Spacer(),
                w.Text(
                  signature.documentation != null &&
                          _wrapSignatureDoc(
                                signature.documentation!.trim(),
                                58,
                              ).length >
                              8
                      ? '${Arrows.up}/${Arrows.down} scroll ${DotChars.bullet} esc close'
                      : 'esc close',
                  style: theme.labelSmall,
                ),
              ],
            ),
          ),
          w.Container(
            padding: const w.EdgeInsets.symmetric(horizontal: 1),
            child: w.Row(
              children: [
                for (var i = 0; i < labelSegments.length; i++)
                  w.Text(
                    labelSegments[i],
                    style: i == 1
                        ? theme.bodyMedium.copy().bold().foreground(
                            theme.primary,
                          )
                        : theme.bodyMedium,
                    softWrap: false,
                    overflow: w.TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
          if (signature.documentation case final doc?
              when doc.trim().isNotEmpty)
            for (final line in _signatureDocWindow(doc))
              w.Container(
                padding: const w.EdgeInsets.symmetric(horizontal: 1),
                child: w.Text(
                  line.isEmpty ? ' ' : line,
                  style: theme.bodySmall.copy().foreground(
                    theme.resolvedOnSurfaceVariant,
                  ),
                  softWrap: false,
                  overflow: w.TextOverflow.clip,
                  maxWidth: 60,
                ),
              ),
        ],
      ),
    );
  }

  w.Widget _buildRenamePopup(w.BuildContext context) {
    final theme = w.ThemeScope.of(context);
    return w.Container(
      width: 44,
      foreground: theme.border,
      decoration: w.BoxDecoration(color: theme.surface, border: Border.normal),
      child: w.Column(
        gap: 0,
        crossAxisAlignment: w.CrossAxisAlignment.stretch,
        children: [
          w.Container(
            color: theme.resolvedSurfaceVariant,
            padding: const w.EdgeInsets.symmetric(horizontal: 1),
            child: w.Row(
              children: [
                w.Text('RENAME SYMBOL', style: theme.titleSmall),
                w.Spacer(),
                w.Text('enter apply ${DotChars.bullet} esc cancel', style: theme.labelSmall),
              ],
            ),
          ),
          w.Container(
            padding: const w.EdgeInsets.symmetric(horizontal: 1),
            child: editors.TextField(
              key: const w.ValueKey('rename-symbol-field'),
              controller: _renameController,
              focusController: _focus,
              focusId: 'rename-input',
              width: 40,
            ),
          ),
        ],
      ),
    );
  }

  w.Widget _buildBufferSearchPrompt(w.BuildContext context) {
    final theme = w.ThemeScope.of(context);
    return w.Container(
      foreground: theme.border,
      decoration: w.BoxDecoration(color: theme.surface, border: Border.normal),
      padding: const w.EdgeInsets.symmetric(horizontal: 1),
      child: w.Row(
        children: [
          w.Text('/', style: theme.bodyMedium.copy().bold()),
          w.SizedBox(width: 1),
          editors.TextField(
            key: const w.ValueKey('buffer-search-field'),
            controller: _bufferSearchController,
            focusController: _focus,
            focusId: 'buffer-search-input',
            placeholder: 'search in buffer${EllipsisChars.horizontal}',
            width: 40,
          ),
        ],
      ),
    );
  }

  w.Widget _buildFilePrompt(w.BuildContext context) {
    final theme = w.ThemeScope.of(context);
    return w.Container(
      width: 52,
      foreground: theme.border,
      decoration: w.BoxDecoration(color: theme.surface, border: Border.normal),
      child: w.Column(
        gap: 0,
        crossAxisAlignment: w.CrossAxisAlignment.stretch,
        children: [
          w.Container(
            color: theme.resolvedSurfaceVariant,
            padding: const w.EdgeInsets.symmetric(horizontal: 1),
            child: w.Row(
              children: [
                w.Text(switch (_filePromptMode) {
                  _FilePromptMode.create => 'NEW FILE',
                  _FilePromptMode.rename => 'RENAME FILE',
                  _FilePromptMode.commit => 'GIT COMMIT',
                  _FilePromptMode.conditionalBreakpoint =>
                    'CONDITIONAL BREAKPOINT',
                  _FilePromptMode.logPoint => 'LOGPOINT',
                  _FilePromptMode.watch => 'ADD WATCH',
                  _FilePromptMode.selectRegex => 'SELECT REGEX',
                  _FilePromptMode.splitRegex => 'SPLIT REGEX',
                  _FilePromptMode.macroRecord => 'RECORD MACRO',
                  _FilePromptMode.macroReplay => 'REPLAY MACRO',
                  _FilePromptMode.tsSubstitute => 'TS SUBSTITUTE',
                }, style: theme.titleSmall),
                w.Spacer(),
                w.Text('esc cancel', style: theme.labelSmall),
              ],
            ),
          ),
          w.Container(
            padding: const w.EdgeInsets.symmetric(horizontal: 1),
            child: editors.TextField(
              key: const w.ValueKey('file-prompt-field'),
              controller: _filePromptController,
              focusController: _focus,
              focusId: 'file-prompt-input',
              placeholder: switch (_filePromptMode) {
                _FilePromptMode.commit => 'commit message${EllipsisChars.horizontal}',
                _FilePromptMode.conditionalBreakpoint =>
                  'condition, e.g. x > 10${EllipsisChars.horizontal}',
                _FilePromptMode.logPoint => 'log message, e.g. x is {x}${EllipsisChars.horizontal}',
                _FilePromptMode.watch => 'expression, e.g. x + 1${EllipsisChars.horizontal}',
                _FilePromptMode.selectRegex => 'regex, e.g. foo|bar${EllipsisChars.horizontal}',
                _FilePromptMode.splitRegex =>
                  'split regex, e.g. \\s+${EllipsisChars.horizontal}',
                _FilePromptMode.macroRecord => 'register letter (a-z)${EllipsisChars.horizontal}',
                _FilePromptMode.macroReplay => 'register letter (a-z)${EllipsisChars.horizontal}',
                _FilePromptMode.tsSubstitute =>
                  'kind + replacement, e.g. identifier renamed${EllipsisChars.horizontal}',
                _ => 'path in workspace${EllipsisChars.horizontal}',
              },
              width: 48,
            ),
          ),
        ],
      ),
    );
  }

  w.Widget _buildSettingsPopup(w.BuildContext context) {
    final theme = w.ThemeScope.of(context);
    final rows = <(String, String)>[
      ('Line numbers', _settings.showLineNumbers ? 'on' : 'off'),
      ('Soft wrap', _settings.softWrap ? 'on' : 'off'),
      ('Theme', _settings.theme),
      ('Inlay hints', _settings.showInlayHints ? 'on' : 'off'),
    ];
    return w.Container(
      key: const w.ValueKey('settings-popup'),
      foreground: theme.border,
      decoration: w.BoxDecoration(color: theme.surface, border: Border.normal),
      padding: const w.EdgeInsets.symmetric(horizontal: 1, vertical: 1),
      child: w.Column(
        gap: 0,
        crossAxisAlignment: w.CrossAxisAlignment.stretch,
        children: [
          w.Text('SETTINGS', style: theme.titleSmall),
          for (var i = 0; i < rows.length; i++)
            w.Text(
              '${i == _settingsIndex ? '▸' : ' '} ${rows[i].$1}: ${rows[i].$2}',
              style: i == _settingsIndex
                  ? theme.bodyMedium.copy().bold()
                  : theme.bodyMedium,
              softWrap: false,
            ),
          w.Text(
            '${Arrows.up}${Arrows.down} select ${DotChars.bullet} enter apply ${DotChars.bullet} esc close',
            style: theme.labelSmall,
          ),
        ],
      ),
    );
  }

  w.Widget _buildExPrompt(w.BuildContext context) {
    final theme = w.ThemeScope.of(context);
    return w.Container(
      foreground: theme.border,
      decoration: w.BoxDecoration(color: theme.surface, border: Border.normal),
      padding: const w.EdgeInsets.symmetric(horizontal: 1),
      child: w.Row(
        children: [
          w.Text(':', style: theme.bodyMedium.copy().bold()),
          w.SizedBox(width: 1),
          editors.TextField(
            key: const w.ValueKey('ex-command-field'),
            controller: _exPromptController,
            focusController: _focus,
            focusId: 'ex-input',
            placeholder: 'w ${DotChars.bullet} q ${DotChars.bullet} wq ${DotChars.bullet} e <path> ${DotChars.bullet} set number',
            width: 44,
          ),
        ],
      ),
    );
  }

  w.Widget _buildHoverPopup(EditorLanguageHover hover) {
    return w.Builder(
      builder: (context) {
        final theme = w.ThemeScope.of(context);
        return w.Container(
          width: 52,
          foreground: theme.border,
          decoration: w.BoxDecoration(
            color: theme.surface,
            border: Border.normal,
          ),
          child: w.Column(
            gap: 0,
            crossAxisAlignment: w.CrossAxisAlignment.stretch,
            children: [
              w.Container(
                color: theme.resolvedSurfaceVariant,
                padding: const w.EdgeInsets.symmetric(horizontal: 1),
                child: w.Row(
                  children: [
                    w.Text('HOVER', style: theme.titleSmall),
                    w.Spacer(),
                    w.Text('esc close', style: theme.labelSmall),
                  ],
                ),
              ),
              w.Padding(
                padding: const w.EdgeInsets.symmetric(horizontal: 1),
                child: w.MarkdownText(
                  data: _boundedHoverContents(hover.contents),
                  maxWidth: 48,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  w.Widget _buildBottomPanel(
    w.BuildContext context, {
    required int terminalWidth,
    required int terminalHeight,
  }) {
    final theme = w.ThemeScope.of(context);
    final tabs = <w.TabItem>[
      const w.TabItem('Problems'),
      const w.TabItem('Output'),
      const w.TabItem('Search'),
      const w.TabItem('Git'),
      const w.TabItem('Debug'),
      if (_terminals.isEmpty)
        const w.TabItem('Terminal')
      else
        for (final terminal in _terminals) w.TabItem(terminal.label),
    ];
    return w.Container(
      key: const w.ValueKey('bottom-panel'),
      color: theme.surface,
      child: w.Column(
        gap: 0,
        crossAxisAlignment: w.CrossAxisAlignment.stretch,
        children: [
          w.Row(
            gap: 0,
            children: [
              w.Tabs(
                tabs: tabs,
                index: _panelIndex,
                onChanged: (index) {
                  if (index == 3) return _showGitPanel();
                  if (index == 4) return _showDebugPanel();
                  if (index >= 5) {
                    if (_terminals.isEmpty) return _newTerminal();
                    final terminal = _terminals[index - 5];
                    _updateConfig(
                      _config.showPanel(
                        EditorPanel.terminal,
                        terminalIndex: index - 5,
                      ),
                    );
                    setState(() => _activity = terminal.label);
                    _focus.requestFocus(terminal.focusId);
                    return runtime.Cmd.none();
                  }
                  if (index == 2) return _showSearch();
                  _updateConfig(
                    _config.showPanel(
                      index == 0 ? EditorPanel.problems : EditorPanel.output,
                    ),
                  );
                  setState(
                    () => _activity = index == 0
                        ? 'Problems panel'
                        : 'Output panel',
                  );
                  _focus.requestFocus('editor');
                  return runtime.Cmd.none();
                },
              ),
              w.Spacer(),
              w.GestureDetector(
                key: const w.ValueKey('new-terminal'),
                onTap: _newTerminal,
                child: w.Container(
                  padding: const w.EdgeInsets.symmetric(horizontal: 1),
                  child: w.Text('+', style: theme.labelMedium),
                ),
              ),
              if (_activeTerminal != null) ...[
                w.GestureDetector(
                  key: const w.ValueKey('restart-terminal'),
                  onTap: _restartTerminal,
                  child: w.Container(
                    padding: const w.EdgeInsets.symmetric(horizontal: 1),
                    child: w.Text('↻', style: theme.labelMedium),
                  ),
                ),
                w.GestureDetector(
                  key: const w.ValueKey('close-terminal'),
                  onTap: _closeTerminal,
                  child: w.Container(
                    padding: const w.EdgeInsets.symmetric(horizontal: 1),
                    child: w.Text('⊗', style: theme.labelMedium),
                  ),
                ),
              ],
              w.GestureDetector(
                key: const w.ValueKey('close-bottom-panel'),
                onTap: _hidePanel,
                child: w.Container(
                  padding: const w.EdgeInsets.symmetric(horizontal: 1),
                  child: w.Text('×', style: theme.labelMedium),
                ),
              ),
            ],
          ),
          w.Expanded(
            child: w.Stack(
              fit: w.StackFit.expand,
              children: [
                _EditorPanelPage(
                  key: const w.ValueKey('problems-panel-page'),
                  active: _panelIndex == 0,
                  child: _buildProblems(context),
                ),
                _EditorPanelPage(
                  key: const w.ValueKey('output-panel-page'),
                  active: _panelIndex == 1,
                  child: w.Container(
                    padding: const w.EdgeInsets.symmetric(horizontal: 1),
                    child: w.Column(
                      gap: 0,
                      crossAxisAlignment: w.CrossAxisAlignment.stretch,
                      children: [
                        for (final line in _workspace.outputLines.reversed.take(
                          3,
                        ))
                          w.Text(
                            line,
                            style: theme.bodySmall,
                            softWrap: false,
                            overflow: w.TextOverflow.ellipsis,
                          ),
                        if (_workspace.outputLines.isEmpty)
                          w.Text(_activity, style: theme.bodySmall),
                      ],
                    ),
                  ),
                ),
                _EditorPanelPage(
                  key: const w.ValueKey('search-panel-page'),
                  active: _panelIndex == 2,
                  child: _buildSearchPanel(
                    context,
                    maxRows: (terminalHeight - 2).clamp(1, 100),
                  ),
                ),
                _EditorPanelPage(
                  key: const w.ValueKey('git-panel-page'),
                  active: _panelIndex == 3,
                  child: _buildGitPanel(context, maxRows: terminalHeight),
                ),
                _EditorPanelPage(
                  key: const w.ValueKey('debug-panel-page'),
                  active: _panelIndex == 4,
                  child: _buildDebugPanel(context, maxRows: terminalHeight),
                ),
                if (_terminals.isEmpty)
                  _EditorPanelPage(
                    key: const w.ValueKey('terminal-panel-failure-page'),
                    active: _terminalPanelSelected,
                    child: _buildTerminalFailure(context),
                  )
                else
                  for (var index = 0; index < _terminals.length; index++)
                    _EditorPanelPage(
                      key: w.ValueKey(
                        'terminal-panel-page:${_terminals[index].id}',
                      ),
                      active: _panelIndex == index + 5,
                      keepMounted: true,
                      child: _buildTerminal(
                        _terminals[index],
                        width: terminalWidth,
                        height: terminalHeight,
                      ),
                    ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  w.Widget _debugButton(
    w.BuildContext context,
    String label,
    String keyId,
    runtime.Cmd Function() onTap,
  ) {
    final theme = w.ThemeScope.of(context);
    return w.GestureDetector(
      key: w.ValueKey(keyId),
      onTap: onTap,
      child: w.Container(
        padding: const w.EdgeInsets.symmetric(horizontal: 1),
        child: w.Text(label, style: theme.labelMedium),
      ),
    );
  }

  w.Widget _buildDebugPanel(w.BuildContext context, {required int maxRows}) {
    final theme = w.ThemeScope.of(context);
    final sessionActive = _debugService != null || _debugStarting;
    final stopped = _debugStopReason != null;
    final breakpointRows =
        <({String path, int line})>[
          for (final entry in _breakpoints.entries)
            for (final line in entry.value) (path: entry.key, line: line),
        ]..sort(
          (a, b) => a.path != b.path
              ? a.path.compareTo(b.path)
              : a.line.compareTo(b.line),
        );
    return w.Container(
      key: const w.ValueKey('debug-panel'),
      padding: const w.EdgeInsets.symmetric(horizontal: 1),
      child: w.Column(
        gap: 0,
        crossAxisAlignment: w.CrossAxisAlignment.stretch,
        children: [
          w.Row(
            gap: 0,
            children: [
              _debugButton(
                context,
                sessionActive ? '${Triangles.right} Continue' : '${Triangles.right} Start',
                'debug-start',
                _debugStartContinue,
              ),
              _debugButton(
                context,
                'Step Over',
                'debug-step-over',
                () => _debugStep('next'),
              ),
              _debugButton(
                context,
                'Step Into',
                'debug-step-in',
                () => _debugStep('stepIn'),
              ),
              _debugButton(
                context,
                'Step Out',
                'debug-step-out',
                () => _debugStep('stepOut'),
              ),
              _debugButton(
                context,
                'Pause',
                'debug-pause',
                () => _debugStep('pause'),
              ),
              _debugButton(context, 'Stop', 'debug-stop', _stopDebugging),
              _debugButton(
                context,
                'Exceptions: ${_debugExceptionsEnabled ? 'on' : 'off'}',
                'debug-exceptions',
                _toggleExceptionBreakpoints,
              ),
              w.Spacer(),
              w.Text(
                stopped
                    ? 'Stopped ($_debugStopReason)'
                    : sessionActive
                    ? 'Running'
                    : 'Not running',
                style: theme.bodySmall.copy().foreground(
                  stopped ? theme.warning : theme.muted,
                ),
              ),
            ],
          ),
          if (_debugError != null)
            w.Text(
              'Debug error: $_debugError',
              style: theme.bodySmall.copy().foreground(theme.error),
              softWrap: false,
              overflow: w.TextOverflow.ellipsis,
            ),
          if (!sessionActive && breakpointRows.isEmpty && _debugOutput.isEmpty)
            w.Text(
              'Toggle a breakpoint (Ctrl+Shift+B), then Start Debugging (F5).',
              style: theme.bodySmall,
            ),
          if (_debugVariables.isNotEmpty) ...[
            w.Text('VARIABLES', style: theme.labelMedium),
            for (final row in _flattenDebugVars(_debugVariables, 0).take(12))
              if (row.variable != null)
                w.GestureDetector(
                  key: w.ValueKey(
                    'debug-var:${row.variable!.variablesReference}:${row.variable!.name}',
                  ),
                  onTap: () => _toggleVarExpansion(row.variable!),
                  child: w.Text(
                    '${'  ' * row.depth}'
                    '${row.variable!.variablesReference > 0 ? (_expandedVarRefs.contains(row.variable!.variablesReference) ? '▾ ' : '▸ ') : '  '}'
                    '${row.variable!.name} = ${row.variable!.value}',
                    style: theme.bodySmall,
                    softWrap: false,
                    overflow: w.TextOverflow.ellipsis,
                  ),
                )
              else
                w.GestureDetector(
                  key: w.ValueKey('debug-var-more:${row.moreReference}'),
                  onTap: () => _loadMoreDebugVars(row.moreReference!),
                  child: w.Text(
                    '${'  ' * row.depth}${EllipsisChars.horizontal} more',
                    style: theme.bodySmall.copy().foreground(theme.primary),
                  ),
                ),
          ],
          if (_watches.isNotEmpty) ...[
            w.Text('WATCH', style: theme.labelMedium),
            for (final expression in _watches.take(6))
              w.GestureDetector(
                key: w.ValueKey('debug-watch:$expression'),
                onTap: () {
                  setState(() {
                    _watches.remove(expression);
                    _watchValues.remove(expression);
                  });
                  return runtime.Cmd.none();
                },
                child: w.Text(
                  '$expression = ${_watchValues[expression] ?? '—'}',
                  style: theme.bodySmall,
                  softWrap: false,
                  overflow: w.TextOverflow.ellipsis,
                ),
              ),
          ],
          if (_debugThreads.length > 1) ...[
            w.Text('THREADS', style: theme.labelMedium),
            for (final thread in _debugThreads.take(5))
              w.GestureDetector(
                key: w.ValueKey('debug-thread:${thread.id}'),
                onTap: () => _switchThread(thread.id),
                child: w.Text(
                  '${thread.id == _debugThreadId ? '▶' : ' '} ${thread.name}',
                  style: theme.bodySmall,
                  softWrap: false,
                  overflow: w.TextOverflow.ellipsis,
                ),
              ),
          ],
          if (_debugFrames.isNotEmpty) ...[
            w.Text('CALL STACK', style: theme.labelMedium),
            for (final (frameIndex, frame) in _debugFrames.take(5).indexed)
              w.GestureDetector(
                key: w.ValueKey('debug-frame:${frame.id}'),
                onTap: () => frameIndex == 0
                    ? _debugJumpToFrame(frame)
                    : _switchFrame(frameIndex),
                child: w.Text(
                  '${frame.id == _debugFrameId ? '▶' : ' '} ${frame.name}  ${frame.sourcePath == null ? '' : '${p.basename(frame.sourcePath!)}:${frame.line ?? '?'}:${frame.column ?? '?'}'}',
                  style: theme.bodySmall,
                  softWrap: false,
                  overflow: w.TextOverflow.ellipsis,
                ),
              ),
          ],
          if (breakpointRows.isNotEmpty) ...[
            w.Text('BREAKPOINTS', style: theme.labelMedium),
            for (final bp in breakpointRows.take(5))
              w.GestureDetector(
                key: w.ValueKey('debug-bp:${bp.path}:${bp.line}'),
                onTap: () => _toggleBreakpointAt(bp.path, bp.line),
                child: w.Text(
                  '${Circles.filled} ${p.relative(bp.path, from: _workspace.root)}:${bp.line}',
                  style: theme.bodySmall.copy().foreground(theme.error),
                  softWrap: false,
                  overflow: w.TextOverflow.ellipsis,
                ),
              ),
          ],
          if (_debugOutput.isNotEmpty) ...[
            w.Text('OUTPUT', style: theme.labelMedium),
            for (final line in _debugOutput.reversed.take(4))
              w.Text(
                line,
                style: theme.bodySmall,
                softWrap: false,
                overflow: w.TextOverflow.ellipsis,
              ),
          ],
        ],
      ),
    );
  }

  w.Widget _buildGitPanel(w.BuildContext context, {required int maxRows}) {
    final theme = w.ThemeScope.of(context);
    final status = _gitStatus;
    final header = w.Row(
      gap: 0,
      children: [
        w.Text(
          status?.branch == null ? '⎇ detached' : '⎇ ${status!.branch}',
          style: theme.labelMedium.copy().foreground(theme.primary),
        ),
        w.SizedBox(width: 2),
        if (status != null && !status.isClean)
          w.Text(
            '${status.stagedCount} staged ${DotChars.middle} ${status.modifiedCount} modified ${DotChars.middle} ${status.untrackedCount} untracked',
            style: theme.bodySmall,
          ),
        w.Spacer(),
        w.GestureDetector(
          key: const w.ValueKey('git-stage-all'),
          onTap: _stageAllGit,
          child: w.Container(
            padding: const w.EdgeInsets.symmetric(horizontal: 1),
            child: w.Text('Stage All', style: theme.labelMedium),
          ),
        ),
        w.GestureDetector(
          key: const w.ValueKey('git-refresh'),
          onTap: _refreshGit,
          child: w.Container(
            padding: const w.EdgeInsets.symmetric(horizontal: 1),
            child: w.Text('↻', style: theme.labelMedium),
          ),
        ),
      ],
    );
    final w.Widget body;
    if (_gitDiffText != null) {
      body = w.Column(
        gap: 0,
        crossAxisAlignment: w.CrossAxisAlignment.stretch,
        children: [
          w.GestureDetector(
            key: const w.ValueKey('git-diff-back'),
            onTap: () {
              setState(() {
                _gitDiffPath = null;
                _gitDiffText = null;
              });
              return runtime.Cmd.none();
            },
            child: w.Text(
              '${Arrows.left} back to status  ${DotChars.bullet}  ${_gitDiffPath ?? ''}',
              style: theme.labelMedium,
            ),
          ),
          w.GitDiffViewer(
            diff: _gitDiffText!,
            height: (maxRows - 3).clamp(1, 100),
            handleKeys: false,
          ),
        ],
      );
    } else if (_gitError != null) {
      body = w.Text(
        'Git error: $_gitError',
        style: theme.bodySmall.copy().foreground(theme.error),
        softWrap: false,
        overflow: w.TextOverflow.ellipsis,
      );
    } else if (status == null) {
      body = w.Text(
        _gitLoading ? 'Loading git status${EllipsisChars.horizontal}' : 'No git status yet',
        style: theme.bodySmall,
      );
    } else if (status.isClean) {
      body = w.Text(
        '${StatusChars.check} Working tree clean',
        style: theme.bodySmall.copy().foreground(theme.success),
      );
    } else {
      body = w.Column(
        gap: 0,
        crossAxisAlignment: w.CrossAxisAlignment.stretch,
        children: [
          for (final entry in status.entries.take(maxRows.clamp(1, 100)))
            w.GestureDetector(
              key: w.ValueKey('git-entry:${entry.path}'),
              onTap: () => _openGitEntry(entry),
              child: w.Row(
                gap: 0,
                children: [
                  w.Text(
                    '${entry.staged}${entry.unstaged}',
                    style: theme.bodySmall.copy().foreground(
                      switch (entry.code) {
                        'A' => theme.success,
                        'D' || 'U' => theme.error,
                        'R' => theme.resolvedInfo,
                        _ => entry.isUntracked ? theme.muted : theme.warning,
                      },
                    ),
                  ),
                  w.SizedBox(width: 1),
                  w.Text(
                    entry.originalPath == null
                        ? entry.path
                        : '${entry.originalPath} ${Arrows.right} ${entry.path}',
                    style: theme.bodySmall,
                    softWrap: false,
                    overflow: w.TextOverflow.ellipsis,
                  ),
                  w.Spacer(),
                  w.GestureDetector(
                    key: w.ValueKey('git-diff:${entry.path}'),
                    onTap: () => _showGitDiff(entry),
                    child: w.Container(
                      padding: const w.EdgeInsets.symmetric(horizontal: 1),
                      child: w.Text('diff', style: theme.labelSmall),
                    ),
                  ),
                ],
              ),
            ),
        ],
      );
    }
    return w.Container(
      key: const w.ValueKey('git-panel'),
      padding: const w.EdgeInsets.symmetric(horizontal: 1),
      child: w.Column(
        gap: 0,
        crossAxisAlignment: w.CrossAxisAlignment.stretch,
        children: [header, body],
      ),
    );
  }

  w.Widget _buildSearchPanel(w.BuildContext context, {required int maxRows}) {
    final theme = w.ThemeScope.of(context);
    final results = _searchResults;
    return w.Container(
      key: const w.ValueKey('workspace-search-panel'),
      padding: const w.EdgeInsets.symmetric(horizontal: 1),
      child: w.Column(
        gap: 0,
        crossAxisAlignment: w.CrossAxisAlignment.stretch,
        children: [
          editors.TextField(
            key: const w.ValueKey('workspace-search-field'),
            controller: _searchController,
            focusController: _focus,
            focusId: 'workspace-search',
            placeholder: 'Search workspace text${EllipsisChars.horizontal}',
            width: 60,
            onChanged: _onSearchChanged,
          ),
          if (_searchQuery.trim().isNotEmpty && results.isEmpty)
            w.Text(
              'No matches for "${_searchQuery.trim()}"',
              style: theme.bodySmall,
            )
          else
            for (var i = 0; i < results.length && i < maxRows; i++)
              w.GestureDetector(
                key: w.ValueKey('search-result:$i'),
                onTap: () => _openSearchMatch(results[i]),
                child: w.Container(
                  color: i == _searchSelection
                      ? theme.listRowSelectedBackground
                      : null,
                  padding: const w.EdgeInsets.symmetric(horizontal: 1),
                  child: w.Text(
                    '${results[i].file.relativePath}:${results[i].line + 1}:${results[i].column + 1}  ${results[i].lineText.trim()}',
                    style: i == _searchSelection
                        ? theme.bodySmall.copy().foreground(
                            theme.listRowSelectedForeground,
                          )
                        : theme.bodySmall,
                    softWrap: false,
                    overflow: w.TextOverflow.ellipsis,
                  ),
                ),
              ),
          if (results.length > maxRows)
            w.Text(
              '${EllipsisChars.horizontal} ${results.length - maxRows} more matches',
              style: theme.bodySmall.copy().foreground(
                theme.resolvedOnSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }

  w.Widget _buildTerminal(
    _EditorTerminalSession terminal, {
    required int width,
    required int height,
  }) {
    return pty_widgets.PseudoTerminalView(
      key: w.ValueKey('integrated-terminal:${terminal.id}'),
      pty: terminal.pty,
      width: width,
      height: height,
      focusController: _focus,
      focusId: terminal.focusId,
      autofocus: false,
      quitOnExit: false,
    );
  }

  w.Widget _buildTerminalFailure(w.BuildContext context) {
    final theme = w.ThemeScope.of(context);
    return w.Container(
      padding: const w.EdgeInsets.symmetric(horizontal: 1),
      child: w.Column(
        gap: 0,
        crossAxisAlignment: w.CrossAxisAlignment.start,
        children: [
          w.Text(
            'Unable to start the workspace shell.',
            style: theme.bodyMedium.copy().foreground(theme.error),
          ),
          if (_terminalFailure case final error?)
            w.Text(
              '$error',
              style: theme.bodySmall,
              softWrap: true,
              overflow: w.TextOverflow.ellipsis,
            ),
        ],
      ),
    );
  }

  w.Widget _buildProblems(w.BuildContext context) {
    final theme = w.ThemeScope.of(context);
    final problems = <({EditorBuffer buffer, TextDiagnosticRange diagnostic})>[
      for (final buffer in _workspace.openBuffers)
        for (final diagnostic in buffer.controller.diagnostics)
          (buffer: buffer, diagnostic: diagnostic),
    ];
    if (problems.isEmpty) {
      return w.Container(
        padding: const w.EdgeInsets.symmetric(horizontal: 1),
        child: w.Text(
          '${StatusChars.check} No problems detected',
          style: theme.bodySmall.copy().foreground(theme.success),
        ),
      );
    }

    return w.Container(
      padding: const w.EdgeInsets.symmetric(horizontal: 1),
      child: w.Column(
        gap: 0,
        crossAxisAlignment: w.CrossAxisAlignment.stretch,
        children: [
          for (final item in problems.take(3))
            _problemRow(context, item.buffer, item.diagnostic),
        ],
      ),
    );
  }

  w.Widget _problemRow(
    w.BuildContext context,
    EditorBuffer buffer,
    TextDiagnosticRange diagnostic,
  ) {
    final theme = w.ThemeScope.of(context);
    final position = buffer.controller.document.positionForOffset(
      diagnostic.startOffset,
    );
    final marker = switch (diagnostic.severity) {
      TextDiagnosticSeverity.error => StatusChars.x,
      TextDiagnosticSeverity.warning => Triangles.up,
      TextDiagnosticSeverity.info => Circles.filled,
      TextDiagnosticSeverity.hint => DotChars.middle,
    };
    final color = switch (diagnostic.severity) {
      TextDiagnosticSeverity.error => theme.error,
      TextDiagnosticSeverity.warning => theme.warning,
      TextDiagnosticSeverity.info => theme.resolvedInfo,
      TextDiagnosticSeverity.hint => theme.muted,
    };
    return w.ListTile(
      dense: true,
      padding: const w.EdgeInsets.symmetric(horizontal: 1),
      background: theme.surface,
      foreground: theme.onSurface,
      leading: w.Text(marker, style: theme.bodyMedium.copy().foreground(color)),
      title: diagnostic.message ?? diagnostic.code ?? 'Problem',
      titleStyle: theme.bodySmall,
      trailing: w.Text(
        '${buffer.file.name}:${position.line + 1}:${position.column + 1}',
        style: theme.labelSmall,
      ),
      onTap: () {
        setState(() => _workspace.activate(buffer));
        buffer.controller.setCursor(position.line, position.column);
        _focus.requestFocus('editor');
        return null;
      },
    );
  }

  w.Widget _buildStatusLine(w.BuildContext context) {
    final theme = w.ThemeScope.of(context);
    final buffer = _buffer;
    final diagnostics = buffer?.controller.diagnostics ?? const [];
    final errors = diagnostics
        .where((item) => item.severity == TextDiagnosticSeverity.error)
        .length;
    final warnings = diagnostics
        .where((item) => item.severity == TextDiagnosticSeverity.warning)
        .length;
    final mode = _terminalHasFocus
        ? 'TERMINAL'
        : buffer?.modal.modeLabel ?? 'NORMAL';
    final modeColor = _terminalHasFocus
        ? theme.secondary
        : switch (buffer?.modal.mode) {
            ModalEditingMode.insert => theme.success,
            ModalEditingMode.visual ||
            ModalEditingMode.visualLine => theme.secondary,
            ModalEditingMode.operatorPending => theme.warning,
            ModalEditingMode.normal || null => theme.primary,
          };
    final cacheKey = [
      mode,
      _activity,
      p.basename(_workspace.root),
      buffer?.file.relativePath,
      errors,
      warnings,
      _workspace.languageReady,
      buffer?.controller.line,
      buffer?.controller.column,
      buffer?.file.language,
      _terminalHasFocus,
      _settings.theme,
    ].join('\u0000');
    if (_statusLineCacheWidget != null && _statusLineCacheKey == cacheKey) {
      return _statusLineCacheWidget!;
    }
    final built = w.StatusLine(
      left: [
        w.StatusItem.widget(
          w.Container(
            color: modeColor,
            padding: const w.EdgeInsets.symmetric(horizontal: 1),
            child: w.Text(
              mode,
              style: theme.labelMedium.copy().foreground(theme.background),
            ),
          ),
        ),
        w.StatusItem.text(_activity),
        w.StatusItem.text(p.basename(_workspace.root)),
      ],
      center: [if (buffer != null) w.StatusItem.text(buffer.file.relativePath)],
      right: [
        if (errors > 0)
          w.StatusItem.widget(
            w.Text(
              '${StatusChars.x} $errors',
              style: theme.labelSmall.copy().foreground(theme.error),
            ),
          ),
        if (warnings > 0)
          w.StatusItem.widget(
            w.Text(
              '${Triangles.up} $warnings',
              style: theme.labelSmall.copy().foreground(theme.warning),
            ),
          ),
        w.StatusItem.text(_workspace.languageReady ? 'LSP ready' : 'LSP idle'),
        if (buffer != null)
          w.StatusItem.text(
            'Ln ${buffer.controller.line + 1}, '
            'Col ${buffer.controller.column + 1}',
          ),
        w.StatusItem.text(buffer?.file.language ?? 'text'),
        const w.StatusItem.text('UTF-8'),
      ],
      background: theme.surface,
      foreground: theme.muted,
      separator: ' ${PanelBoxChars.single.vertical} ',
    );
    _statusLineCacheKey = cacheKey;
    _statusLineCacheWidget = built;
    return built;
  }
}

final class _EditorPanelPage extends w.StatelessWidget {
  _EditorPanelPage({
    required this.active,
    required this.child,
    this.keepMounted = false,
    super.key,
  });

  final bool active;
  final w.Widget child;

  /// Terminal views must stay mounted while inactive (their PTY
  /// subscription/scrollback lives in the widget); other pages
  /// unmount when inactive.
  final bool keepMounted;

  @override
  w.Widget build(w.BuildContext context) {
    // Inactive pages must not paint: a 0×0 SizedBox still lets
    // children lay out and paint at full size (no clipping), which
    // garbles whichever page was active underneath the stack.
    // Kept-mounted pages (terminals) therefore sit BELOW later
    // pages in the stack so the active page paints over them.
    // The SizedBox wrapper stays in every state so kept-mounted
    // children retain their element across active/inactive
    // transitions (returning the child directly remounts it).
    // Inactive pages are wrapped in IgnorePointer: under the
    // Stack's tight constraints even a shrink() SizedBox lays out
    // at full panel size and would otherwise intercept hit-testing
    // before the active page beneath it in the stack.
    if (!active && !keepMounted) {
      return w.IgnorePointer(ignoring: true, child: w.SizedBox.shrink());
    }
    return w.IgnorePointer(
      ignoring: !active,
      child: w.SizedBox(
        width: active ? null : 0,
        height: active ? null : 0,
        // Kept-mounted inactive pages must not paint: a 0x0 box
        // alone does not clip children that report their own
        // size (terminals), which then paint over earlier pages
        // in the stack. ClipRect(0, 0) suppresses their paint
        // while keeping the subtree mounted. The wrapper is
        // unconditional so toggling active never remounts the
        // child (terminal views own single-subscription streams).
        child: w.ClipRect(
          width: active ? null : 0,
          height: active ? null : 0,
          child: child,
        ),
      ),
    );
  }
}

final class _ChoiceAction<T> {
  const _ChoiceAction({
    required this.label,
    required this.description,
    required this.value,
    this.destructive = false,
  });

  final String label;
  final String description;
  final T value;
  final bool destructive;
}

/// Modal choice dialog: title, bold heading, message, and a list of
/// actions navigable with arrows/enter/esc (shared by the
/// dirty-buffer close and quit confirmations).
final class _ChoiceDialog<T> extends w.StatefulWidget {
  _ChoiceDialog({
    required this.title,
    required this.heading,
    required this.message,
    required this.actions,
    required this.keyPrefix,
    super.key,
  });

  final String title;
  final String heading;
  final String message;
  final List<_ChoiceAction<T>> actions;
  final String keyPrefix;

  @override
  w.State<_ChoiceDialog<T>> createState() => _ChoiceDialogState<T>();
}

final class _ChoiceDialogState<T> extends w.State<_ChoiceDialog<T>> {
  int _selectedIndex = 0;

  @override
  runtime.Cmd? handleIntercept(runtime.Msg message) {
    if (message case runtime.KeyMsg(:final key)) {
      switch (key.type) {
        case KeyType.escape:
          _finish(null);
          return runtime.Cmd.none();
        case KeyType.enter:
          _finish(widget.actions[_selectedIndex].value);
          return runtime.Cmd.none();
        case KeyType.up || KeyType.left:
          _move(-1);
          return runtime.Cmd.none();
        case KeyType.down || KeyType.right || KeyType.tab:
          _move(1);
          return runtime.Cmd.none();
        default:
          return null;
      }
    }
    return null;
  }

  void _move(int delta) {
    setState(() {
      _selectedIndex =
          (_selectedIndex + delta + widget.actions.length) %
          widget.actions.length;
    });
  }

  void _finish(T? value) {
    w.Navigator.of(context).pop(value);
  }

  @override
  w.Widget build(w.BuildContext context) {
    final theme = w.ThemeScope.of(context);
    return w.SizedBox(
      width: 58,
      height: 12,
      child: w.Container(
        foreground: theme.highlight,
        decoration: w.BoxDecoration(
          color: theme.surface,
          border: Border.normal,
        ),
        padding: const w.EdgeInsets.all(1),
        child: w.Column(
          gap: 0,
          crossAxisAlignment: w.CrossAxisAlignment.stretch,
          children: [
            w.Row(
              children: [
                w.Text(
                  widget.title,
                  style: theme.titleSmall.copy().foreground(theme.warning),
                ),
                w.Spacer(),
                w.Text('esc keep editing', style: theme.labelSmall),
              ],
            ),
            w.SizedBox(height: 1),
            w.Text(
              widget.heading,
              style: theme.bodyMedium.copy().bold(),
              softWrap: false,
            ),
            w.Text(widget.message, style: theme.bodySmall, softWrap: false),
            w.SizedBox(height: 1),
            for (var i = 0; i < widget.actions.length; i++)
              _buildAction(i, widget.actions[i]),
            w.Spacer(),
            w.Text('${Arrows.up}${Arrows.down} choose   enter confirm', style: theme.labelSmall),
          ],
        ),
      ),
    );
  }

  w.Widget _buildAction(int index, _ChoiceAction<T> action) {
    final theme = w.ThemeScope.of(context);
    final selected = index == _selectedIndex;
    final foreground = action.destructive && !selected
        ? theme.error
        : selected
        ? theme.listRowSelectedForeground
        : theme.onSurface;
    final labelWidth = widget.actions
        .map((a) => a.label.length)
        .fold<int>(0, (max, length) => length > max ? length : max);
    return w.GestureDetector(
      onTap: () {
        _finish(action.value);
        return null;
      },
      onEnter: (_) {
        if (_selectedIndex != index) {
          setState(() => _selectedIndex = index);
        }
        return null;
      },
      child: w.Container(
        key: w.ValueKey('${widget.keyPrefix}:$index'),
        color: selected ? theme.listRowSelectedBackground : theme.surface,
        padding: const w.EdgeInsets.symmetric(horizontal: 1),
        child: w.Row(
          children: [
            w.Text(
              selected ? '›' : ' ',
              style: theme.bodyMedium.copy().foreground(
                selected ? theme.primary : theme.muted,
              ),
            ),
            w.SizedBox(width: 1),
            w.SizedBox(
              width: labelWidth + 1,
              child: w.Text(
                action.label,
                style: theme.bodyMedium.copy().foreground(foreground),
                softWrap: false,
              ),
            ),
            w.Text(
              action.description,
              style: theme.labelSmall.copy().foreground(
                selected ? theme.listRowSelectedForeground : theme.muted,
              ),
              softWrap: false,
            ),
          ],
        ),
      ),
    );
  }
}

final class _DirtyBufferDialog extends w.StatelessWidget {
  _DirtyBufferDialog({required this.fileName});

  final String fileName;

  @override
  w.Widget build(w.BuildContext context) {
    return _ChoiceDialog<_DirtyCloseAction?>(
      title: 'UNSAVED CHANGES',
      heading: fileName,
      message: 'This buffer has changes that have not been saved.',
      keyPrefix: 'dirty-close-action',
      actions: const [
        _ChoiceAction(
          label: 'Save and close',
          description: 'write changes to disk',
          value: _DirtyCloseAction.save,
        ),
        _ChoiceAction(
          label: 'Discard changes',
          description: 'close without saving',
          value: _DirtyCloseAction.discard,
          destructive: true,
        ),
        _ChoiceAction(
          label: 'Keep editing',
          description: 'return to the buffer',
          value: null,
        ),
      ],
    );
  }
}

final class _DeleteConfirmDialog extends w.StatelessWidget {
  _DeleteConfirmDialog({required this.file});

  final EditorFileEntry file;

  @override
  w.Widget build(w.BuildContext context) {
    return _ChoiceDialog<_DeleteFileAction?>(
      title: 'DELETE FILE',
      heading: file.relativePath,
      message: 'This file will be permanently deleted from disk.',
      keyPrefix: 'delete-action',
      actions: const [
        _ChoiceAction(
          label: 'Delete file',
          description: 'remove from disk',
          value: _DeleteFileAction.delete,
          destructive: true,
        ),
        _ChoiceAction(
          label: 'Keep file',
          description: 'return to the editor',
          value: null,
        ),
      ],
    );
  }
}

final class _QuitConfirmDialog extends w.StatelessWidget {
  _QuitConfirmDialog({required this.dirtyCount});

  final int dirtyCount;

  @override
  w.Widget build(w.BuildContext context) {
    return _ChoiceDialog<_QuitAction?>(
      title: 'UNSAVED CHANGES',
      heading: 'Save changes before quitting?',
      message:
          '$dirtyCount modified buffer${dirtyCount == 1 ? "" : "s"} '
          'have unsaved changes.',
      keyPrefix: 'quit-action',
      actions: const [
        _ChoiceAction(
          label: 'Save all and quit',
          description: 'write changes to disk',
          value: _QuitAction.saveAll,
        ),
        _ChoiceAction(
          label: 'Discard all and quit',
          description: 'close without saving',
          value: _QuitAction.discardAll,
          destructive: true,
        ),
        _ChoiceAction(
          label: 'Keep editing',
          description: 'return to the editor',
          value: null,
        ),
      ],
    );
  }
}

/// Scrollbar/wheel controller over the editor viewport.
///
/// Wheel and scrollbar drags scroll the *view* (the model's
/// `viewportStartRow`), not the cursor — the cursor keeps its
/// document position and may scroll off-screen, matching VS Code /
/// Vim mouse-wheel behavior. Cursor movements still reveal the
/// cursor through the model's sync path (`followCursor` is false on
/// editor buffers, so rendering paints the scrolled viewport).
/// Word-wraps [text] into lines of at most [width] columns
/// (long words are hard-split), preserving blank lines.
List<String> _wrapSignatureDoc(String text, int width) {
  final lines = <String>[];
  for (final paragraph in text.split('\n')) {
    if (paragraph.trim().isEmpty) {
      lines.add('');
      continue;
    }
    var current = '';
    for (final word in paragraph.split(' ')) {
      if (word.isEmpty) continue;
      var rest = word;
      while (rest.length > width) {
        if (current.isNotEmpty) {
          lines.add(current);
          current = '';
        }
        lines.add(rest.substring(0, width));
        rest = rest.substring(width);
      }
      final candidate = current.isEmpty ? rest : '$current $rest';
      if (candidate.length > width) {
        lines.add(current);
        current = rest;
      } else {
        current = candidate;
      }
    }
    lines.add(current);
  }
  return lines;
}

/// Message delivered on each frame of a [_EditorScrollController.animateTo]
/// animation.
final class _EditorAnimateTickMsg extends runtime.Msg {
  const _EditorAnimateTickMsg(
    this.controller,
    this.time, {
    required this.generation,
  });

  final _EditorScrollController controller;
  final DateTime time;
  final int generation;
}

/// In-flight [_EditorScrollController.animateTo] animation state.
final class _EditorScrollAnimation {
  _EditorScrollAnimation({
    required this.from,
    required this.to,
    required this.generation,
    required this.duration,
    required this.curve,
  });

  final int from;
  final int to;
  final int generation;
  final Duration duration;
  final w.Curve curve;
  DateTime? start;
}

final class _EditorScrollController extends w.ScrollController {
  _EditorScrollController(this.buffer);

  final EditorBuffer buffer;
  final Set<void Function()> _listeners = {};

  /// When true, [animateTo] snaps instantly instead of animating.
  ///
  /// The host sets this from the ambient reduced-motion policy.
  bool disableAnimations = false;

  _EditorScrollAnimation? _animation;
  int _animationGeneration = 0;
  @override
  int viewportExtent = 1;

  @override
  int get contentExtent => buffer.controller.model.lineCount;

  @override
  int get maxOffset {
    final extent = contentExtent - viewportExtent;
    return extent > 0 ? extent : 0;
  }

  @override
  int get offset =>
      buffer.controller.model.viewportStartRow.clamp(0, maxOffset);

  @override
  double get scrollPercent => maxOffset == 0 ? 0 : offset / maxOffset;

  @override
  bool jumpTo(int offset) {
    _cancelAnimation();
    return _jumpToInternal(offset);
  }

  bool _jumpToInternal(int offset) {
    final target = offset.clamp(0, maxOffset);
    final model = buffer.controller.model;
    if (target == model.viewportStartRow) return false;
    final previous = model.viewportStartRow;
    final trace =
        runtime.TuiTrace.enabled &&
            runtime.TuiTrace.isTagEnabled(runtime.TraceTag.scroll)
        ? runtime.TuiTrace.begin(
            'editor_scroll',
            tag: runtime.TraceTag.scroll,
            extra: 'path=${buffer.file.relativePath} from=$previous to=$target',
          )
        : null;
    try {
      model.scrollToRow(target);
      // The scrollbar only repaints itself on scroll; the editor
      // lines are sliced by the viewport in the child's paint, so
      // publish the change for a repaint.
      buffer.controller.notifyModelChanged();
      for (final listener in _listeners.toList(growable: false)) {
        listener();
      }
    } finally {
      trace?.end();
    }
    return true;
  }

  @override
  bool scrollBy(int delta) => jumpTo(offset + delta);

  /// Animates the offset to [target], clamped to the scroll range.
  ///
  /// Returns the first tick [runtime.Cmd] to schedule, or null when the
  /// offset snaps immediately. A host must forward [_EditorAnimateTickMsg]s
  /// to [handleAnimateTick] for the animation to advance.
  @override
  runtime.Cmd? animateTo(
    int target, {
    Duration duration = const Duration(milliseconds: 200),
    w.Curve curve = w.Curves.easeOut,
  }) {
    final clamped = target.clamp(0, maxOffset);
    if (disableAnimations || duration <= Duration.zero || clamped == offset) {
      jumpTo(clamped);
      return null;
    }
    final generation = ++_animationGeneration;
    _animation = _EditorScrollAnimation(
      from: offset,
      to: clamped,
      generation: generation,
      duration: duration,
      curve: curve,
    );
    return _scheduleAnimateTick(generation);
  }

  /// Advances an in-flight [animateTo] animation for [msg].
  runtime.Cmd? handleAnimateTick(_EditorAnimateTickMsg msg) {
    final animation = _animation;
    if (animation == null ||
        !identical(msg.controller, this) ||
        msg.generation != animation.generation) {
      return null;
    }
    final start = animation.start ??= msg.time;
    final progress = animation.duration == Duration.zero
        ? 1.0
        : (msg.time.difference(start).inMicroseconds /
                  animation.duration.inMicroseconds)
              .clamp(0.0, 1.0);
    final value = progress >= 1.0
        ? animation.to
        : (animation.from +
                  (animation.to - animation.from) *
                      animation.curve.transform(progress))
              .round();
    _jumpToInternal(value);
    if (progress < 1.0) return _scheduleAnimateTick(animation.generation);
    _animation = null;
    return null;
  }

  runtime.Cmd _scheduleAnimateTick(int generation) {
    return runtime.Cmd.tick(
      const Duration(milliseconds: 16),
      (time) => _EditorAnimateTickMsg(this, time, generation: generation),
    );
  }

  void _cancelAnimation() {
    _animation = null;
    _animationGeneration++;
  }

  @override
  void addListener(void Function() listener) {
    _listeners.add(listener);
  }

  @override
  void removeListener(void Function() listener) {
    _listeners.remove(listener);
  }

  void dispose() {
    _cancelAnimation();
    _listeners.clear();
  }
}

final class _FileTreeBuilderNode {
  _FileTreeBuilderNode({
    required this.name,
    required this.relativePath,
    this.file,
  });

  final String name;
  final String relativePath;
  EditorFileEntry? file;
  final List<_FileTreeBuilderNode> children = [];

  bool get isDirectory => file == null;
}

List<TreeItem<EditorFileEntry?>> _buildFileTree(
  Iterable<EditorFileEntry> files, {
  Map<String, String> gitIcons = const {},
}) {
  final roots = <_FileTreeBuilderNode>[];
  for (final file in files) {
    final parts = p
        .split(p.normalize(file.relativePath))
        .where((part) => part != '.' && part.isNotEmpty)
        .toList(growable: false);
    var siblings = roots;
    final pathParts = <String>[];
    for (var index = 0; index < parts.length; index++) {
      final name = parts[index];
      pathParts.add(name);
      final relativePath = p.joinAll(pathParts);
      final isFile = index == parts.length - 1;
      var node = siblings
          .where((candidate) => candidate.name == name)
          .firstOrNull;
      if (node == null) {
        node = _FileTreeBuilderNode(
          name: name,
          relativePath: relativePath,
          file: isFile ? file : null,
        );
        siblings.add(node);
      } else if (isFile) {
        node.file = file;
      }
      siblings = node.children;
    }
  }
  _sortFileTree(roots);
  return _freezeFileTree(roots, gitIcons);
}

void _sortFileTree(List<_FileTreeBuilderNode> nodes) {
  nodes.sort((left, right) {
    if (left.isDirectory != right.isDirectory) {
      return left.isDirectory ? -1 : 1;
    }
    return left.name.toLowerCase().compareTo(right.name.toLowerCase());
  });
  for (final node in nodes) {
    _sortFileTree(node.children);
  }
}

List<TreeItem<EditorFileEntry?>> _freezeFileTree(
  List<_FileTreeBuilderNode> nodes,
  Map<String, String> gitIcons,
) {
  return [
    for (final node in nodes)
      TreeItem<EditorFileEntry?>(
        id: node.relativePath,
        label: node.name,
        value: node.file,
        icon: node.file == null ? null : gitIcons[node.relativePath],
        children: _freezeFileTree(node.children, gitIcons),
        initiallyExpanded: false,
      ),
  ];
}

String _panExplorerLine(String line, int offset, int width) {
  if (width <= 0 || line.isEmpty) return '';
  final start = offset.clamp(0, line.length);
  final end = (start + width).clamp(start, line.length);
  return line.substring(start, end);
}

String _boundedHoverContents(String contents) {
  const maxLines = 12;
  const maxCharacters = 2000;
  final boundedCharacters = contents.length <= maxCharacters
      ? contents
      : '${contents.substring(0, maxCharacters)}${EllipsisChars.horizontal}';
  final lines = boundedCharacters.split('\n');
  return lines.length <= maxLines
      ? boundedCharacters
      : '${lines.take(maxLines).join('\n')}\n${EllipsisChars.horizontal}';
}

({String executable, List<String> arguments}) _defaultShell() {
  if (Platform.isWindows) {
    return (
      executable: Platform.environment['COMSPEC'] ?? 'powershell.exe',
      arguments: const [],
    );
  }

  return (
    executable: Platform.environment['SHELL'] ?? '/bin/sh',
    arguments: const ['-i'],
  );
}

PseudoTerminal _startWorkspaceTerminal(String workingDirectory) {
  final (:executable, :arguments) = _defaultShell();
  return PseudoTerminal.start(
    executable,
    arguments,
    environment: {
      ...Platform.environment,
      'TERM': 'xterm-256color',
      'COLORTERM': 'truecolor',
    },
    workingDirectory: workingDirectory,
    ackProcessed: true,
    raw: false,
  );
}

Future<int> _stopPty(PseudoTerminal pty) async {
  pty.kill();
  try {
    return await pty.exitCode.timeout(const Duration(milliseconds: 500));
  } on TimeoutException {
    if (Platform.isWindows) {
      pty.kill();
    } else {
      pty.kill(ProcessSignal.sigkill);
    }
    return pty.exitCode.timeout(
      const Duration(milliseconds: 1500),
      onTimeout: () => -1,
    );
  }
}

bool _isControlCharacter(Key key, String character) {
  return key.ctrl &&
      !key.alt &&
      !key.meta &&
      key.type == KeyType.runes &&
      key.char?.toLowerCase() == character;
}

bool _isCompletionShortcut(Key key) {
  return !key.isRelease && key.ctrl && !key.alt && !key.meta && key.isSpaceLike;
}

bool _isCompletionNavigationKey(Key key) {
  return switch (key.type) {
    KeyType.up ||
    KeyType.down ||
    KeyType.tab ||
    KeyType.enter ||
    KeyType.escape => true,
    _ => false,
  };
}

String? _normalizeKey(Key key) {
  if (key.isRelease) return null;
  final character = key.char;
  if (character != null && character.isNotEmpty) {
    final shifted =
        key.shift && character.toUpperCase() != character.toLowerCase();
    final value = shifted ? character.toUpperCase() : character;
    final modifiers = [
      if (key.ctrl) 'ctrl',
      if (key.alt) 'alt',
      if (key.meta) 'meta',
      if (key.superKey) 'super',
    ];
    return modifiers.isEmpty
        ? value
        : '${modifiers.join('+')}+${value.toLowerCase()}';
  }

  final name = switch (key.type) {
    KeyType.escape => 'escape',
    KeyType.left => 'left',
    KeyType.right => 'right',
    KeyType.up => 'up',
    KeyType.down => 'down',
    KeyType.home => 'home',
    KeyType.end => 'end',
    KeyType.delete => 'delete',
    KeyType.backspace => 'backspace',
    _ => null,
  };
  return name;
}
