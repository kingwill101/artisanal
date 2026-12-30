/// Editor chrome shortcuts as [tui.ShortcutBinding]s for the
/// surface-first [tui.KeymapHub].
///
/// App-chrome chords (palette, panels, save, buffers, diagnostics,
/// quit) live on the bottom `app` surface; terminal keys live on a
/// `terminal` surface that is only mounted while a terminal is
/// focused. Buffer-local modal editing (counts, motions, operators)
/// deliberately stays out of the hub: it is stateful and count-based,
/// which fixed binding sequences cannot express, so
/// `ModalEditingController` keeps handling it in the widget tree.
///
/// The same tables drive the fallback key resolution used when no hub
/// is installed as the program interceptor (headless hosts/tests
/// dispatching raw key messages), so there is exactly one place that
/// maps keys to actions.
library;

import 'package:artisanal/runtime.dart' as tui;
import 'package:artisanal/terminal.dart' show Key;

/// Stable editor action ids emitted by [editorAppBindings] and
/// [editorTerminalBindings] (and resolved by [editorActionForKey]).
abstract final class EditorActionIds {
  /// Toggle the command palette (`ctrl+p`).
  static const paletteToggle = 'editor.paletteToggle';

  /// Toggle the explorer sidebar (`ctrl+b`).
  static const explorerToggle = 'editor.explorerToggle';

  /// Toggle the bottom panel (`ctrl+j`).
  static const panelToggle = 'editor.panelToggle';

  /// Toggle the integrated terminal panel (`ctrl+\``).
  static const terminalToggle = 'editor.terminalToggle';

  /// Toggle the Markdown preview (`ctrl+shift+v`).
  static const markdownPreviewToggle = 'editor.markdownPreviewToggle';

  /// Save the active buffer (`ctrl+s`).
  static const fileSave = 'editor.fileSave';

  /// Close the active buffer (`ctrl+shift+w`; plain `ctrl+w` is the
  /// Vim window-command prefix handled by the editor app).
  static const bufferClose = 'editor.bufferClose';

  /// Activate the next buffer (`ctrl+tab`).
  static const bufferNext = 'editor.bufferNext';

  /// Activate the previous buffer (`ctrl+shift+tab`).
  static const bufferPrevious = 'editor.bufferPrevious';

  /// Select the next diagnostic (`f8`).
  static const problemNext = 'editor.problemNext';

  /// Select the previous diagnostic (`shift+f8`).
  static const problemPrevious = 'editor.problemPrevious';

  /// Quit, prompting to save dirty buffers (`ctrl+q` / `ctrl+c`).
  static const appQuit = 'editor.appQuit';

  /// Open workspace text search (`ctrl+shift+f`).
  static const searchWorkspace = 'editor.searchWorkspace';

  /// Show code actions at the cursor (`ctrl+.`).
  static const codeActions = 'editor.codeActions';

  /// Find references to the symbol at the cursor (`shift+f12`).
  static const findReferences = 'editor.findReferences';

  /// Format the active document (`shift+alt+f`).
  static const formatDocument = 'editor.formatDocument';

  /// Rename the symbol at the cursor (`f2`).
  static const renameSymbol = 'editor.renameSymbol';

  /// Show the document outline (`ctrl+shift+o`).
  static const documentSymbols = 'editor.documentSymbols';

  /// Close the active terminal (`ctrl+d`, terminal surface only).
  static const terminalClose = 'editor.terminalClose';

  /// Start debugging, or continue when stopped (`f5`).
  static const debugStartContinue = 'editor.debugStartContinue';

  /// Stop the debug session (`shift+f5`).
  static const debugStop = 'editor.debugStop';

  /// Step over (`f10`).
  static const debugStepOver = 'editor.debugStepOver';

  /// Step into (`f11`).
  static const debugStepIn = 'editor.debugStepIn';

  /// Step out (`shift+f11`).
  static const debugStepOut = 'editor.debugStepOut';

  /// Toggle a breakpoint on the cursor line (`ctrl+shift+b`).
  static const toggleBreakpoint = 'editor.toggleBreakpoint';

  /// Jump back in the jump list (`ctrl+o`).
  static const jumpBack = 'editor.jumpBack';

  /// Jump forward in the jump list (`alt+i`; `ctrl+i` is Tab).
  static const jumpForward = 'editor.jumpForward';
}

/// Global editor-chrome bindings (bottom of the surface stack).
final List<tui.ShortcutBinding> editorAppBindings = [
  tui.ShortcutBinding(
    id: EditorActionIds.paletteToggle,
    keys: ['ctrl+p'],
    description: 'command palette',
    group: 'Editor',
  ),
  tui.ShortcutBinding(
    id: EditorActionIds.explorerToggle,
    keys: ['ctrl+b'],
    description: 'toggle explorer',
    group: 'Editor',
  ),
  tui.ShortcutBinding(
    id: EditorActionIds.panelToggle,
    keys: ['ctrl+j'],
    description: 'toggle bottom panel',
    group: 'Editor',
  ),
  tui.ShortcutBinding(
    id: EditorActionIds.terminalToggle,
    keys: ['ctrl+`'],
    description: 'toggle terminal',
    group: 'Editor',
  ),
  tui.ShortcutBinding(
    id: EditorActionIds.markdownPreviewToggle,
    keys: ['ctrl+shift+v'],
    description: 'toggle markdown preview',
    group: 'Editor',
  ),
  tui.ShortcutBinding(
    id: EditorActionIds.fileSave,
    keys: ['ctrl+s'],
    description: 'save file',
    group: 'File',
  ),
  tui.ShortcutBinding(
    id: EditorActionIds.bufferClose,
    keys: ['ctrl+shift+w'],
    description: 'close buffer',
    group: 'File',
  ),
  tui.ShortcutBinding(
    id: EditorActionIds.bufferNext,
    keys: ['ctrl+tab'],
    description: 'next buffer',
    group: 'Buffers',
  ),
  tui.ShortcutBinding(
    id: EditorActionIds.bufferPrevious,
    keys: ['ctrl+shift+tab'],
    description: 'previous buffer',
    group: 'Buffers',
  ),
  tui.ShortcutBinding(
    id: EditorActionIds.problemNext,
    keys: ['f8'],
    description: 'next problem',
    group: 'Problems',
  ),
  tui.ShortcutBinding(
    id: EditorActionIds.problemPrevious,
    keys: ['shift+f8'],
    description: 'previous problem',
    group: 'Problems',
  ),
  tui.ShortcutBinding(
    id: EditorActionIds.codeActions,
    keys: ['ctrl+.'],
    description: 'code actions',
    group: 'Language',
  ),
  tui.ShortcutBinding(
    id: EditorActionIds.findReferences,
    keys: ['shift+f12'],
    description: 'find references',
    group: 'Language',
  ),
  tui.ShortcutBinding(
    id: EditorActionIds.formatDocument,
    // Key.toString() orders modifiers Ctrl/Alt/Shift, hence alt first.
    keys: ['alt+shift+f'],
    description: 'format document',
    group: 'Language',
  ),
  tui.ShortcutBinding(
    id: EditorActionIds.renameSymbol,
    keys: ['f2'],
    description: 'rename symbol',
    group: 'Language',
  ),
  tui.ShortcutBinding(
    id: EditorActionIds.documentSymbols,
    keys: ['ctrl+shift+o'],
    description: 'document symbols',
    group: 'Language',
  ),
  tui.ShortcutBinding(
    id: EditorActionIds.searchWorkspace,
    keys: ['ctrl+shift+f'],
    description: 'search workspace text',
    group: 'Editor',
  ),
  tui.ShortcutBinding(
    id: EditorActionIds.debugStartContinue,
    keys: ['f5'],
    description: 'start/continue debugging',
    group: 'Run',
  ),
  tui.ShortcutBinding(
    id: EditorActionIds.debugStop,
    keys: ['shift+f5'],
    description: 'stop debugging',
    group: 'Run',
  ),
  tui.ShortcutBinding(
    id: EditorActionIds.debugStepOver,
    keys: ['f10'],
    description: 'step over',
    group: 'Run',
  ),
  tui.ShortcutBinding(
    id: EditorActionIds.debugStepIn,
    keys: ['f11'],
    description: 'step into',
    group: 'Run',
  ),
  tui.ShortcutBinding(
    id: EditorActionIds.debugStepOut,
    keys: ['shift+f11'],
    description: 'step out',
    group: 'Run',
  ),
  tui.ShortcutBinding(
    id: EditorActionIds.toggleBreakpoint,
    keys: ['ctrl+shift+b'],
    description: 'toggle breakpoint',
    group: 'Run',
  ),
  tui.ShortcutBinding(
    id: EditorActionIds.jumpBack,
    keys: ['ctrl+o'],
    description: 'jump back',
    group: 'Navigation',
  ),
  tui.ShortcutBinding(
    id: EditorActionIds.jumpForward,
    keys: ['alt+i'],
    description: 'jump forward',
    group: 'Navigation',
  ),
  tui.ShortcutBinding(
    id: EditorActionIds.appQuit,
    keys: ['ctrl+q'],
    description: 'quit',
    group: 'File',
  ),
  tui.ShortcutBinding(
    id: EditorActionIds.appQuit,
    keys: ['ctrl+c'],
    description: 'quit',
    group: 'File',
  ),
];

/// Bindings for the terminal surface (mounted only while a terminal
/// is focused; every other key is claimed through unchanged so the
/// shell — and only the shell — receives it).
final List<tui.ShortcutBinding> editorTerminalBindings = [
  tui.ShortcutBinding(
    id: EditorActionIds.terminalClose,
    keys: ['ctrl+d'],
    description: 'close terminal',
    group: 'Terminal',
  ),
  tui.ShortcutBinding(
    id: EditorActionIds.terminalToggle,
    keys: ['ctrl+`'],
    description: 'toggle terminal',
    group: 'Terminal',
  ),
];

/// Resolves a raw [key] against single-key [bindings], returning the
/// action id or null. Used by hosts without a hub interceptor.
String? editorActionForKey(Key key, List<tui.ShortcutBinding> bindings) {
  for (final binding in bindings) {
    if (binding.keys.length == 1 && binding.matchesStep(key, 0)) {
      return binding.id;
    }
  }
  return null;
}
