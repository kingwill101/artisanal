import 'dart:math' as math;

import 'package:artisanal/style.dart';
import 'package:artisanal/tui.dart';

/// A fuzzy command finder demo built on [IncrementalFilter] and
/// [ListNavigationBehavior].
///
/// Run with:
///
/// ```sh
/// dart run example/tui/finder_demo.dart
/// ```
///
/// Type to filter the deterministic command registry, use the arrow keys (or
/// page/home/end) to move the selection, `enter` to execute the highlighted
/// command, `esc` to cancel a confirmation, clear a non-empty query, or close
/// the finder when the query is empty, and `ctrl+c` to quit. Destructive
/// commands require a second `enter` while the inline confirmation is pending.
/// Execution appends to the execution log pane and updates the status row.
///
/// The headless [FinderModel] owns all state (query, ranked results, selection,
/// preview, confirmation state machine, and execution log) and is wrapped by
/// [FinderDemoModel] for the [Program]/[FrameView] host. Filtering reuses
/// [IncrementalFilter]: the matcher is [fuzzyCommandFieldRanges] and the
/// candidate list is ranked by [CommandScorer] after filtering. Selection is
/// owned by [ListNavigationBehavior] over the live [FinderListSource] whose
/// stable keys are command ids, so the highlighted command survives query
/// changes when it is still a match.
Future<void> main() async {
  await runProgram(
    FinderDemoModel(),
    options: const ProgramOptions(altScreen: true),
  );
}

/// TEA wrapper around the headless [FinderModel].
///
/// Keys drive the finder model and resize messages forward layout metrics.
/// Escape on an empty query closes the demo; `ctrl+c` quits at any time.
final class FinderDemoModel implements Model {
  /// Creates the demo model, optionally wrapping an existing [finder].
  FinderDemoModel({FinderModel? finder}) : finder = finder ?? FinderModel();

  /// Headless finder state.
  final FinderModel finder;

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    switch (msg) {
      case final KeyMsg keyMsg:
        if (finder.handleKey(keyMsg)) return (this, Cmd.quit());
      case WindowSizeMsg(:final width, :final height):
        finder.updateLayout(width, height);
      case _:
        break;
    }
    return (this, null);
  }

  @override
  Object view() => FrameView(
    content: finder.fallbackText(),
    windowTitle: 'Artisanal finder demo',
    paint: (frame) => frame.render(FinderFrame(finder), frame.area),
  );
}

/// Command categories shown in the registry and preview pane.
enum CommandCategory {
  /// File and workspace actions.
  file('File'),

  /// Text editing actions.
  edit('Edit'),

  /// Layout and presentation actions.
  view('View'),

  /// Integrated terminal actions.
  terminal('Terminal'),

  /// Documentation and discoverability actions.
  help('Help'),

  /// Agent session actions.
  agent('Agent'),

  /// Workspace search actions.
  search('Search'),

  /// Git repository actions.
  git('Git'),

  /// Debugger actions.
  debug('Debug');

  const CommandCategory(this.label);

  /// Human-readable category label.
  final String label;
}

/// One command in the finder registry.
final class FinderCommand {
  /// Creates a command definition.
  const FinderCommand({
    required this.id,
    required this.title,
    required this.category,
    required this.description,
    required this.keybinding,
    this.keywords = const <String>[],
    this.destructive = false,
  });

  /// Stable unique id, also used as the list selection key.
  final String id;

  /// Display title used as the primary label and ranking field.
  final String title;

  /// Category shown in the preview pane.
  final CommandCategory category;

  /// One-sentence description shown in the preview pane.
  final String description;

  /// Display keybinding (not executed by the demo).
  final String keybinding;

  /// Additional searchable keywords.
  final List<String> keywords;

  /// Whether executing this command requires an inline confirmation.
  final bool destructive;

  /// Risk label rendered in the preview pane.
  String get riskLabel =>
      destructive ? 'destructive (confirm required)' : 'safe';

  /// Combined haystack indexing every searchable field.
  ///
  /// [IncrementalFilter] evaluates one field per matcher call, so the demo
  /// indexes this combined text as a keyword. That lets token matching span
  /// fields (for example `git push` matching category `Git` plus title
  /// `Push Branch`) while keeping a single prefix-monotone predicate.
  String get searchText => '$title $id ${category.label} ${keywords.join(' ')}';
}

/// Deterministic registry of curated plus generated commands.
final class CommandRegistry {
  /// Creates a registry from [commands]; ids must be unique.
  CommandRegistry(Iterable<FinderCommand> commands)
    : commands = List<FinderCommand>.unmodifiable(commands) {
    final byId = <String, FinderCommand>{};
    for (final command in this.commands) {
      if (byId.containsKey(command.id)) {
        throw ArgumentError.value(
          command.id,
          'commands',
          'duplicate command id',
        );
      }
      byId[command.id] = command;
    }
    _byId = byId;
  }

  /// Builds the standard deterministic registry (180 commands).
  factory CommandRegistry.standard() => CommandRegistry(_standardCommands());

  /// Registry commands in stable declaration order.
  final List<FinderCommand> commands;

  late final Map<String, FinderCommand> _byId;

  /// Number of registered commands.
  int get length => commands.length;

  /// Command with [id], or `null` when absent.
  FinderCommand? byId(String id) => _byId[id];
}

FinderCommand _cmd(
  String id,
  String title,
  CommandCategory category,
  String description,
  String keybinding, {
  List<String> keywords = const <String>[],
  bool destructive = false,
}) => FinderCommand(
  id: id,
  title: title,
  category: category,
  description: description,
  keybinding: keybinding,
  keywords: keywords,
  destructive: destructive,
);

final class _GeneratedSpec {
  const _GeneratedSpec({required this.verbs, required this.nouns});

  final List<String> verbs;
  final List<String> nouns;
}

const Map<CommandCategory, _GeneratedSpec> _generatedSpecs =
    <CommandCategory, _GeneratedSpec>{
      CommandCategory.file: _GeneratedSpec(
        verbs: <String>['Open Recent', 'Reveal', 'Export', 'Reindex'],
        nouns: <String>['Workspace', 'Snapshot', 'Scratch File'],
      ),
      CommandCategory.edit: _GeneratedSpec(
        verbs: <String>['Sort', 'Trim', 'Fold', 'Unfold'],
        nouns: <String>['Selection', 'Block', 'Comment Range'],
      ),
      CommandCategory.view: _GeneratedSpec(
        verbs: <String>['Focus', 'Dock', 'Maximize', 'Balance'],
        nouns: <String>['Panel', 'Toolbox', 'Editor Group'],
      ),
      CommandCategory.terminal: _GeneratedSpec(
        verbs: <String>['Launch', 'Record', 'Replay', 'Profile'],
        nouns: <String>['Shell Profile', 'Task Preset', 'Session Log'],
      ),
      CommandCategory.help: _GeneratedSpec(
        verbs: <String>['Read', 'Search', 'Print', 'Annotate'],
        nouns: <String>['Guide Chapter', 'Shortcut Card', 'Migration Note'],
      ),
      CommandCategory.agent: _GeneratedSpec(
        verbs: <String>['Draft', 'Queue', 'Review', 'Archive'],
        nouns: <String>['Task Template', 'Tool Policy', 'Context Pack'],
      ),
      CommandCategory.search: _GeneratedSpec(
        verbs: <String>['Search', 'Filter', 'Group', 'Pin'],
        nouns: <String>['Query Preset', 'Result Scope', 'Saved Filter'],
      ),
      CommandCategory.git: _GeneratedSpec(
        verbs: <String>['Compare', 'Tag', 'Cherry-pick', 'Squash'],
        nouns: <String>['Branch Tip', 'Release Tag', 'Merge Base'],
      ),
      CommandCategory.debug: _GeneratedSpec(
        verbs: <String>['Attach', 'Detach', 'Inspect', 'Log'],
        nouns: <String>['Process Target', 'Frame Stack', 'Variable Scope'],
      ),
    };

const Map<CommandCategory, String> _categoryKeyLetters =
    <CommandCategory, String>{
      CommandCategory.file: 'f',
      CommandCategory.edit: 'e',
      CommandCategory.view: 'v',
      CommandCategory.terminal: 't',
      CommandCategory.help: 'h',
      CommandCategory.agent: 'a',
      CommandCategory.search: 's',
      CommandCategory.git: 'g',
      CommandCategory.debug: 'd',
    };

String _slug(String value) => value
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
    .replaceAll(RegExp(r'^_+|_+$'), '');

List<FinderCommand> _standardCommands() {
  final commands = <FinderCommand>[
    _cmd(
      'file.new',
      'New File',
      CommandCategory.file,
      'Create an empty file in the active workspace.',
      'ctrl+n',
      keywords: <String>['create', 'buffer'],
    ),
    _cmd(
      'file.open',
      'Open File',
      CommandCategory.file,
      'Open an existing file by path or fuzzy name.',
      'ctrl+o',
      keywords: <String>['browse', 'path'],
    ),
    _cmd(
      'file.save',
      'Save File',
      CommandCategory.file,
      'Write the active file to disk.',
      'ctrl+s',
      keywords: <String>['write', 'flush'],
    ),
    _cmd(
      'file.saveAll',
      'Save All Files',
      CommandCategory.file,
      'Write every modified editor to disk.',
      'ctrl+alt+s',
      keywords: <String>['write', 'buffers'],
    ),
    _cmd(
      'file.rename',
      'Rename File',
      CommandCategory.file,
      'Rename the active file and update imports.',
      'f2',
      keywords: <String>['move', 'path'],
    ),
    _cmd(
      'file.delete',
      'Delete File',
      CommandCategory.file,
      'Delete the active file from the workspace.',
      'ctrl+shift+d',
      keywords: <String>['remove', 'trash'],
      destructive: true,
    ),
    _cmd(
      'file.reveal',
      'Reveal in File Tree',
      CommandCategory.file,
      'Highlight the active file in the explorer.',
      'ctrl+shift+r',
      keywords: <String>['explorer', 'tree'],
    ),
    _cmd(
      'file.duplicate',
      'Duplicate File',
      CommandCategory.file,
      'Create a copy next to the active file.',
      'ctrl+shift+s',
      keywords: <String>['copy', 'clone'],
    ),
    _cmd(
      'edit.undo',
      'Undo',
      CommandCategory.edit,
      'Revert the last text edit.',
      'ctrl+z',
      keywords: <String>['revert', 'history'],
    ),
    _cmd(
      'edit.redo',
      'Redo',
      CommandCategory.edit,
      'Reapply the last undone edit.',
      'ctrl+shift+z',
      keywords: <String>['history', 'repeat'],
    ),
    _cmd(
      'edit.find',
      'Find in File',
      CommandCategory.edit,
      'Search the active file for text.',
      'ctrl+f',
      keywords: <String>['search', 'text'],
    ),
    _cmd(
      'edit.replace',
      'Replace in File',
      CommandCategory.edit,
      'Replace matches within the active file.',
      'ctrl+h',
      keywords: <String>['substitute', 'text'],
    ),
    _cmd(
      'edit.replaceAll',
      'Replace All in Workspace',
      CommandCategory.edit,
      'Replace every match across the workspace.',
      'ctrl+shift+h',
      keywords: <String>['substitute', 'workspace'],
      destructive: true,
    ),
    _cmd(
      'edit.deleteLine',
      'Delete Line',
      CommandCategory.edit,
      'Delete the line at the cursor.',
      'ctrl+shift+k',
      keywords: <String>['remove', 'line'],
      destructive: true,
    ),
    _cmd(
      'edit.format',
      'Format Document',
      CommandCategory.edit,
      'Format the active document with the configured formatter.',
      'shift+alt+f',
      keywords: <String>['prettify', 'lint'],
    ),
    _cmd(
      'edit.comment',
      'Toggle Line Comment',
      CommandCategory.edit,
      'Comment or uncomment the selected lines.',
      'ctrl+/',
      keywords: <String>['comment', 'toggle'],
    ),
    _cmd(
      'view.toggleSidebar',
      'Toggle Sidebar',
      CommandCategory.view,
      'Show or hide the primary sidebar.',
      'ctrl+b',
      keywords: <String>['panel', 'explorer'],
    ),
    _cmd(
      'view.toggleTerminal',
      'Toggle Terminal Panel',
      CommandCategory.view,
      'Show or hide the integrated terminal panel.',
      'ctrl+`',
      keywords: <String>['panel', 'shell'],
    ),
    _cmd(
      'view.zoomIn',
      'Zoom In',
      CommandCategory.view,
      'Increase the editor font size.',
      'ctrl+=',
      keywords: <String>['font', 'larger'],
    ),
    _cmd(
      'view.zoomOut',
      'Zoom Out',
      CommandCategory.view,
      'Decrease the editor font size.',
      'ctrl+-',
      keywords: <String>['font', 'smaller'],
    ),
    _cmd(
      'view.splitPane',
      'Split Pane',
      CommandCategory.view,
      'Split the active editor into two panes.',
      'ctrl+\\',
      keywords: <String>['editor', 'layout'],
    ),
    _cmd(
      'view.fullScreen',
      'Toggle Full Screen',
      CommandCategory.view,
      'Enter or leave full-screen layout.',
      'f11',
      keywords: <String>['zen', 'layout'],
    ),
    _cmd(
      'view.focusPreview',
      'Focus Preview Pane',
      CommandCategory.view,
      'Move focus to the command preview pane.',
      'ctrl+shift+p',
      keywords: <String>['preview', 'pane'],
    ),
    _cmd(
      'view.resetLayout',
      'Reset Layout',
      CommandCategory.view,
      'Restore the default panel arrangement.',
      'ctrl+shift+0',
      keywords: <String>['workspace', 'panels'],
    ),
    _cmd(
      'terminal.new',
      'New Terminal',
      CommandCategory.terminal,
      'Open a new integrated terminal session.',
      'ctrl+shift+`',
      keywords: <String>['shell', 'session'],
    ),
    _cmd(
      'terminal.clear',
      'Clear Terminal',
      CommandCategory.terminal,
      'Clear the scrollback of the active terminal.',
      'ctrl+k',
      keywords: <String>['scrollback', 'clean'],
    ),
    _cmd(
      'terminal.runTask',
      'Run Build Task',
      CommandCategory.terminal,
      'Run the configured build task.',
      'ctrl+shift+b',
      keywords: <String>['build', 'task'],
    ),
    _cmd(
      'terminal.stopTask',
      'Stop Running Task',
      CommandCategory.terminal,
      'Terminate the active build task.',
      'ctrl+shift+c',
      keywords: <String>['kill', 'task'],
      destructive: true,
    ),
    _cmd(
      'terminal.killAll',
      'Kill All Terminals',
      CommandCategory.terminal,
      'Terminate every integrated terminal session.',
      'ctrl+alt+k',
      keywords: <String>['close', 'sessions'],
      destructive: true,
    ),
    _cmd(
      'terminal.split',
      'Split Terminal',
      CommandCategory.terminal,
      'Split the active terminal pane.',
      'ctrl+shift+5',
      keywords: <String>['pane', 'shell'],
    ),
    _cmd(
      'terminal.rename',
      'Rename Terminal Session',
      CommandCategory.terminal,
      'Give the active terminal a custom label.',
      'ctrl+alt+r',
      keywords: <String>['label', 'session'],
    ),
    _cmd(
      'terminal.copyOutput',
      'Copy Terminal Selection',
      CommandCategory.terminal,
      'Copy selected terminal text to the clipboard.',
      'ctrl+alt+c',
      keywords: <String>['clipboard', 'selection'],
    ),
    _cmd(
      'help.commands',
      'Show All Commands',
      CommandCategory.help,
      'Open this command finder.',
      'ctrl+shift+p',
      keywords: <String>['palette', 'finder'],
    ),
    _cmd(
      'help.keybindings',
      'Show Keyboard Shortcuts',
      CommandCategory.help,
      'List every keyboard shortcut.',
      'ctrl+k ctrl+s',
      keywords: <String>['keys', 'shortcuts'],
    ),
    _cmd(
      'help.docs',
      'Open Documentation',
      CommandCategory.help,
      'Open the workspace documentation.',
      'f1',
      keywords: <String>['guide', 'manual'],
    ),
    _cmd(
      'help.releaseNotes',
      'Show Release Notes',
      CommandCategory.help,
      'Read notes for the current release.',
      'ctrl+alt+n',
      keywords: <String>['changelog', 'updates'],
    ),
    _cmd(
      'help.about',
      'About Artisanal',
      CommandCategory.help,
      'Show version and workspace information.',
      'ctrl+alt+i',
      keywords: <String>['version', 'info'],
    ),
    _cmd(
      'help.diagnostics',
      'Run Diagnostics',
      CommandCategory.help,
      'Collect environment and terminal diagnostics.',
      'ctrl+shift+i',
      keywords: <String>['health', 'probe'],
    ),
    _cmd(
      'help.reportIssue',
      'Report an Issue',
      CommandCategory.help,
      'Open the issue tracker template.',
      'ctrl+shift+j',
      keywords: <String>['bug', 'feedback'],
    ),
    _cmd(
      'help.tips',
      'Show Tips',
      CommandCategory.help,
      'Cycle through contextual tips.',
      'alt+h',
      keywords: <String>['tutorial', 'hint'],
    ),
    _cmd(
      'agent.start',
      'Start Agent Session',
      CommandCategory.agent,
      'Start an interactive agent session.',
      'ctrl+alt+space',
      keywords: <String>['assistant', 'session'],
    ),
    _cmd(
      'agent.runTask',
      'Run Agent Task',
      CommandCategory.agent,
      'Dispatch the current prompt to the agent.',
      'ctrl+enter',
      keywords: <String>['prompt', 'dispatch'],
    ),
    _cmd(
      'agent.stop',
      'Stop Agent Session',
      CommandCategory.agent,
      'Stop the running agent session.',
      'ctrl+shift+escape',
      keywords: <String>['cancel', 'halt'],
      destructive: true,
    ),
    _cmd(
      'agent.stopAll',
      'Stop All Agent Sessions',
      CommandCategory.agent,
      'Terminate every running agent session.',
      'ctrl+alt+escape',
      keywords: <String>['cancel', 'sessions'],
      destructive: true,
    ),
    _cmd(
      'agent.newThread',
      'New Agent Thread',
      CommandCategory.agent,
      'Create a fresh agent conversation.',
      'ctrl+shift+n',
      keywords: <String>['conversation', 'chat'],
    ),
    _cmd(
      'agent.history',
      'Open Agent History',
      CommandCategory.agent,
      'Browse previous agent conversations.',
      'ctrl+alt+h',
      keywords: <String>['log', 'conversations'],
    ),
    _cmd(
      'agent.switchModel',
      'Switch Agent Model',
      CommandCategory.agent,
      'Pick a different model for the agent.',
      'ctrl+alt+m',
      keywords: <String>['model', 'provider'],
    ),
    _cmd(
      'agent.toggleAutonomy',
      'Toggle Agent Autonomy',
      CommandCategory.agent,
      'Enable or disable automatic tool use.',
      'ctrl+alt+y',
      keywords: <String>['tools', 'auto'],
    ),
    _cmd(
      'search.find',
      'Find in Workspace',
      CommandCategory.search,
      'Search every file in the workspace.',
      'ctrl+shift+f',
      keywords: <String>['grep', 'workspace'],
    ),
    _cmd(
      'search.symbols',
      'Go to Symbol',
      CommandCategory.search,
      'Jump to a symbol in the workspace.',
      'ctrl+t',
      keywords: <String>['outline', 'jump'],
    ),
    _cmd(
      'search.files',
      'Go to File',
      CommandCategory.search,
      'Jump to a file by fuzzy name.',
      'ctrl+p',
      keywords: <String>['open', 'quick'],
    ),
    _cmd(
      'search.replace',
      'Replace in Workspace',
      CommandCategory.search,
      'Replace matches across all files.',
      'ctrl+shift+e',
      keywords: <String>['substitute', 'workspace'],
      destructive: true,
    ),
    _cmd(
      'search.references',
      'Find References',
      CommandCategory.search,
      'List references to the symbol at the cursor.',
      'shift+f12',
      keywords: <String>['usages', 'symbol'],
    ),
    _cmd(
      'search.bookmarks',
      'Show Bookmarks',
      CommandCategory.search,
      'List bookmarked lines in the workspace.',
      'ctrl+alt+b',
      keywords: <String>['marks', 'list'],
    ),
    _cmd(
      'search.recent',
      'Open Recent',
      CommandCategory.search,
      'Reopen a recently visited file or workspace.',
      'ctrl+r',
      keywords: <String>['history', 'recent'],
    ),
    _cmd(
      'search.clearHistory',
      'Clear Search History',
      CommandCategory.search,
      'Delete saved search queries.',
      'ctrl+shift+delete',
      keywords: <String>['history', 'clear'],
      destructive: true,
    ),
    _cmd(
      'git.commit',
      'Commit Changes',
      CommandCategory.git,
      'Commit staged changes with a message.',
      'ctrl+alt+enter',
      keywords: <String>['save', 'staged'],
    ),
    _cmd(
      'git.push',
      'Push Branch',
      CommandCategory.git,
      'Push the current branch to its remote.',
      'ctrl+shift+g',
      keywords: <String>['remote', 'upload'],
    ),
    _cmd(
      'git.pull',
      'Pull Changes',
      CommandCategory.git,
      'Fetch and merge changes from the remote.',
      'ctrl+alt+p',
      keywords: <String>['fetch', 'merge'],
    ),
    _cmd(
      'git.forcePush',
      'Force Push Branch',
      CommandCategory.git,
      'Overwrite the remote branch history.',
      'ctrl+alt+shift+g',
      keywords: <String>['remote', 'rewrite'],
      destructive: true,
    ),
    _cmd(
      'git.resetHard',
      'Hard Reset',
      CommandCategory.git,
      'Discard all uncommitted changes.',
      'ctrl+alt+shift+r',
      keywords: <String>['discard', 'clean'],
      destructive: true,
    ),
    _cmd(
      'git.stash',
      'Stash Changes',
      CommandCategory.git,
      'Save uncommitted changes on a stash.',
      'alt+s',
      keywords: <String>['shelve', 'save'],
    ),
    _cmd(
      'git.diff',
      'Show Diff',
      CommandCategory.git,
      'Show pending changes in the active file.',
      'ctrl+alt+d',
      keywords: <String>['compare', 'changes'],
    ),
    _cmd(
      'git.log',
      'Show Commit Graph',
      CommandCategory.git,
      'Browse recent commits in the repository.',
      'ctrl+alt+l',
      keywords: <String>['history', 'graph'],
    ),
    _cmd(
      'debug.start',
      'Start Debugging',
      CommandCategory.debug,
      'Launch the active debug configuration.',
      'f5',
      keywords: <String>['run', 'launch'],
    ),
    _cmd(
      'debug.stop',
      'Stop Debugging',
      CommandCategory.debug,
      'End the active debugging session.',
      'shift+f5',
      keywords: <String>['end', 'halt'],
    ),
    _cmd(
      'debug.restart',
      'Restart Debugging',
      CommandCategory.debug,
      'Restart the active debugging session.',
      'ctrl+shift+f5',
      keywords: <String>['rerun', 'launch'],
    ),
    _cmd(
      'debug.stepOver',
      'Step Over',
      CommandCategory.debug,
      'Step over the next statement.',
      'f10',
      keywords: <String>['trace', 'next'],
    ),
    _cmd(
      'debug.stepInto',
      'Step Into',
      CommandCategory.debug,
      'Step into the next function call.',
      'f11',
      keywords: <String>['trace', 'call'],
    ),
    _cmd(
      'debug.stepOut',
      'Step Out',
      CommandCategory.debug,
      'Step out of the current function.',
      'shift+f11',
      keywords: <String>['trace', 'return'],
    ),
    _cmd(
      'debug.breakpoint',
      'Toggle Breakpoint',
      CommandCategory.debug,
      'Add or remove a breakpoint at the cursor.',
      'f9',
      keywords: <String>['mark', 'pause'],
    ),
    _cmd(
      'debug.watch',
      'Show Watch Variables',
      CommandCategory.debug,
      'Inspect watched expressions while debugging.',
      'ctrl+alt+w',
      keywords: <String>['expressions', 'variables'],
    ),
  ];

  for (final category in CommandCategory.values) {
    final spec = _generatedSpecs[category]!;
    final letter = _categoryKeyLetters[category]!;
    var index = 0;
    for (final verb in spec.verbs) {
      for (final noun in spec.nouns) {
        index++;
        final title = '$verb $noun';
        final words = <String>{
          ...title.toLowerCase().split(RegExp(r'\s+')),
          'generated',
          'preset',
        }.where((word) => word.isNotEmpty).toList(growable: false);
        commands.add(
          FinderCommand(
            id: '${category.name}.gen.${_slug(verb)}_${_slug(noun)}',
            title: title,
            category: category,
            description:
                'Generated ${category.label.toLowerCase()} preset: $title.',
            keybinding: 'ctrl+alt+$letter$index',
            keywords: words,
          ),
        );
      }
    }
  }
  return commands;
}

/// Searchable command field, in ranking priority order.
enum FinderField {
  /// Command title (highest priority).
  title(0),

  /// Command id.
  id(1),

  /// Individual command keyword.
  keyword(2),

  /// Command category label.
  category(3),

  /// Combined search text used as the lowest-priority fallback field.
  search(4);

  const FinderField(this.priority);

  /// Ascending priority used as a ranking tie-breaker within a tier.
  final int priority;
}

/// Match tier ordered from strongest to weakest.
///
/// Ranking compares tiers in declaration order: exact, prefix, word-boundary
/// subsequence, subsequence, token match, and finally `browse` for an empty
/// query. See [CommandScorer] for the full scoring and tie-break contract.
enum FinderTier { exact, prefix, wordBoundary, subsequence, token, browse }

/// One ranked result for the current query.
final class FinderMatch implements Comparable<FinderMatch> {
  /// Creates a ranking record.
  FinderMatch({
    required this.command,
    required this.sourceIndex,
    required this.tier,
    required this.field,
    required this.firstIndex,
    required this.span,
    required List<TextHighlightRange> titleRanges,
  }) : titleRanges = titleRanges.isEmpty
           ? const <TextHighlightRange>[]
           : List<TextHighlightRange>.unmodifiable(titleRanges);

  /// Creates the unscored browse row used for an empty query.
  factory FinderMatch.browse({
    required FinderCommand command,
    required int sourceIndex,
  }) => FinderMatch(
    command: command,
    sourceIndex: sourceIndex,
    tier: FinderTier.browse,
    field: FinderField.title,
    firstIndex: 0,
    span: 0,
    titleRanges: const <TextHighlightRange>[],
  );

  /// Matched command.
  final FinderCommand command;

  /// Registry index, the final deterministic tie-breaker.
  final int sourceIndex;

  /// Match quality tier.
  final FinderTier tier;

  /// Field that produced the winning match.
  final FinderField field;

  /// Index of the first matched UTF-16 code unit in [field].
  final int firstIndex;

  /// Span from first to last matched code unit inclusive.
  final int span;

  /// Highlight ranges for the command title, empty when the title does not
  /// match.
  final List<TextHighlightRange> titleRanges;

  @override
  int compareTo(FinderMatch other) {
    var result = tier.index.compareTo(other.tier.index);
    if (result != 0) return result;
    result = field.priority.compareTo(other.field.priority);
    if (result != 0) return result;
    result = firstIndex.compareTo(other.firstIndex);
    if (result != 0) return result;
    result = span.compareTo(other.span);
    if (result != 0) return result;
    return sourceIndex.compareTo(other.sourceIndex);
  }

  @override
  String toString() =>
      'FinderMatch(${command.id}, ${tier.name}, ${field.name}, '
      'first=$firstIndex, span=$span)';
}

/// Normalizes a finder query: trims surrounding whitespace and lowercases.
String normalizeFinderQuery(String query) => query.trim().toLowerCase();

List<String> _queryTokens(String normalizedQuery) {
  if (normalizedQuery.isEmpty) return const <String>[];
  return normalizedQuery
      .split(RegExp(r'\s+'))
      .where((token) => token.isNotEmpty)
      .toList(growable: false);
}

bool _isAlphaNumeric(int codeUnit) =>
    (codeUnit >= 0x30 && codeUnit <= 0x39) ||
    (codeUnit >= 0x41 && codeUnit <= 0x5a) ||
    (codeUnit >= 0x61 && codeUnit <= 0x7a);

bool _isUpper(int codeUnit) => codeUnit >= 0x41 && codeUnit <= 0x5a;

bool _isLower(int codeUnit) => codeUnit >= 0x61 && codeUnit <= 0x7a;

bool _isWordBoundary(String text, int index) {
  if (index <= 0) return true;
  final previous = text.codeUnitAt(index - 1);
  final current = text.codeUnitAt(index);
  if (!_isAlphaNumeric(previous)) return true;
  return _isLower(previous) && _isUpper(current);
}

List<int>? _greedySubsequence(
  String needle,
  String haystack, {
  required String originalText,
  bool boundaryOnly = false,
}) {
  if (needle.isEmpty) return const <int>[];
  if (needle.length > haystack.length) return null;
  final positions = <int>[];
  var needleIndex = 0;
  for (var i = 0; i < haystack.length && needleIndex < needle.length; i++) {
    if (boundaryOnly &&
        i < originalText.length &&
        !_isWordBoundary(originalText, i)) {
      continue;
    }
    if (haystack.codeUnitAt(i) == needle.codeUnitAt(needleIndex)) {
      positions.add(i);
      needleIndex++;
    }
  }
  if (needleIndex != needle.length) return null;
  return positions;
}

List<TextHighlightRange> _positionsToRanges(
  Iterable<int> positions,
  int maxLength,
) {
  final unique = <int>{};
  for (final position in positions) {
    if (position >= 0 && position < maxLength) unique.add(position);
  }
  if (unique.isEmpty) return const <TextHighlightRange>[];
  final sorted = unique.toList()..sort();
  final ranges = <TextHighlightRange>[];
  var start = sorted.first;
  var end = start + 1;
  for (var i = 1; i < sorted.length; i++) {
    final position = sorted[i];
    if (position == end) {
      end++;
    } else {
      ranges.add(TextHighlightRange(startOffset: start, endOffset: end));
      start = position;
      end = position + 1;
    }
  }
  ranges.add(TextHighlightRange(startOffset: start, endOffset: end));
  return ranges;
}

/// Fuzzy [FilterMatcher] used by [IncrementalFilter] in the finder demo.
///
/// Normalizes [query] with [normalizeFinderQuery] and matches [text] when
/// either the full normalized query or every whitespace-separated query token
/// (in any order) is a subsequence of the lowercased text. Returned ranges
/// cover the matched UTF-16 code units, merged into contiguous runs and sorted
/// ascending.
///
/// The predicate is prefix-monotone, so [IncrementalFilter]'s default
/// `reuseOnExtension` candidate reuse is valid: extending a query can only add
/// characters to its final token or append new tokens, which makes the new
/// token set a superset of the old one (and a prefix of an extended token is
/// still a subsequence), so anything matching the extended query also matched
/// the previous query. Extensions that only add whitespace normalize to the
/// same query.
List<TextHighlightRange> fuzzyCommandFieldRanges(String query, String text) {
  final normalized = normalizeFinderQuery(query);
  if (normalized.isEmpty || text.isEmpty) return const <TextHighlightRange>[];
  final lower = text.toLowerCase();
  final full = _greedySubsequence(normalized, lower, originalText: text);
  if (full != null) return _positionsToRanges(full, text.length);
  final tokens = _queryTokens(normalized);
  if (tokens.length <= 1) return const <TextHighlightRange>[];
  final positions = <int>[];
  for (final token in tokens) {
    final found = _greedySubsequence(token, lower, originalText: text);
    if (found == null) return const <TextHighlightRange>[];
    positions.addAll(found);
  }
  return _positionsToRanges(positions, text.length);
}

final class _FieldMatch {
  const _FieldMatch({
    required this.tier,
    required this.field,
    required this.firstIndex,
    required this.span,
    required this.positions,
  });

  final FinderTier tier;
  final FinderField field;
  final int firstIndex;
  final int span;
  final List<int> positions;

  int compareTo(_FieldMatch other) {
    var result = tier.index.compareTo(other.tier.index);
    if (result != 0) return result;
    result = field.priority.compareTo(other.field.priority);
    if (result != 0) return result;
    result = firstIndex.compareTo(other.firstIndex);
    if (result != 0) return result;
    return span.compareTo(other.span);
  }
}

/// Scores and ranks commands for a finder query.
///
/// Searchable fields in priority order are: title, id, each keyword, category
/// label, and the combined [FinderCommand.searchText] fallback. Each field is
/// matched against the normalized query (trimmed, lowercased) in this tier
/// order:
///
/// 1. **exact**: the field equals the query.
/// 2. **prefix**: the field starts with the query.
/// 3. **word-boundary subsequence**: the query is a subsequence of the field
///    and every matched character is at a word boundary (index 0, after a
///    non-alphanumeric character, or a camelCase transition). Greedy leftmost
///    assignment is used.
/// 4. **subsequence**: the query is a subsequence of the field (greedy
///    leftmost assignment).
/// 5. **token match**: every whitespace-separated query token is a subsequence
///    of the same field, in any order; positions are the union of each token's
///    greedy positions.
///
/// The best field match wins for the command. Results sort by tier, then field
/// priority, then first matched index, then span (last - first + 1), then
/// registry order. An empty or whitespace-only query lists every command in
/// registry order with [FinderTier.browse].
///
/// The match predicate per field is identical to
/// [fuzzyCommandFieldRanges] returning a non-empty range list, so the
/// [IncrementalFilter] candidate set equals the set of scored matches: the
/// filter indexes the title as its label and [FinderCommand.searchText] as its
/// only keyword, and the title is a prefix of the combined search text.
final class CommandScorer {
  /// Creates a const scorer.
  const CommandScorer();

  /// Scores [command] for [query], or returns `null` when it does not match.
  FinderMatch? score(
    FinderCommand command,
    String query, {
    required int sourceIndex,
  }) {
    final normalized = normalizeFinderQuery(query);
    if (normalized.isEmpty) {
      return FinderMatch.browse(command: command, sourceIndex: sourceIndex);
    }
    _FieldMatch? best;
    void consider(String text, FinderField field) {
      final match = _matchField(normalized, text, field);
      if (match == null) return;
      if (best == null || match.compareTo(best!) < 0) best = match;
    }

    consider(command.title, FinderField.title);
    consider(command.id, FinderField.id);
    for (final keyword in command.keywords) {
      consider(keyword, FinderField.keyword);
    }
    consider(command.category.label, FinderField.category);
    consider(command.searchText, FinderField.search);
    if (best == null) return null;
    return FinderMatch(
      command: command,
      sourceIndex: sourceIndex,
      tier: best!.tier,
      field: best!.field,
      firstIndex: best!.firstIndex,
      span: best!.span,
      titleRanges: _titleRanges(normalized, command.title),
    );
  }

  List<TextHighlightRange> _titleRanges(String normalized, String title) {
    final direct = _matchField(normalized, title, FinderField.title);
    if (direct != null) {
      return _positionsToRanges(direct.positions, title.length);
    }
    final tokens = _queryTokens(normalized);
    if (tokens.length <= 1) return const <TextHighlightRange>[];
    final lower = title.toLowerCase();
    final positions = <int>[];
    for (final token in tokens) {
      final found = _greedySubsequence(token, lower, originalText: title);
      if (found != null) positions.addAll(found);
    }
    return _positionsToRanges(positions, title.length);
  }

  _FieldMatch? _matchField(String query, String text, FinderField field) {
    if (query.isEmpty || text.isEmpty) return null;
    final tokens = _queryTokens(query);
    if (tokens.isEmpty) return null;
    final lower = text.toLowerCase();
    if (lower == query) {
      return _FieldMatch(
        tier: FinderTier.exact,
        field: field,
        firstIndex: 0,
        span: text.length,
        positions: List<int>.generate(text.length, (index) => index),
      );
    }
    if (lower.startsWith(query)) {
      return _FieldMatch(
        tier: FinderTier.prefix,
        field: field,
        firstIndex: 0,
        span: query.length,
        positions: List<int>.generate(query.length, (index) => index),
      );
    }
    final boundary = _greedySubsequence(
      query,
      lower,
      originalText: text,
      boundaryOnly: true,
    );
    if (boundary != null) {
      return _FieldMatch(
        tier: FinderTier.wordBoundary,
        field: field,
        firstIndex: boundary.first,
        span: boundary.last - boundary.first + 1,
        positions: boundary,
      );
    }
    final subsequence = _greedySubsequence(query, lower, originalText: text);
    if (subsequence != null) {
      return _FieldMatch(
        tier: FinderTier.subsequence,
        field: field,
        firstIndex: subsequence.first,
        span: subsequence.last - subsequence.first + 1,
        positions: subsequence,
      );
    }
    if (tokens.length > 1) {
      final positions = <int>[];
      for (final token in tokens) {
        final found = _greedySubsequence(token, lower, originalText: text);
        if (found == null) return null;
        positions.addAll(found);
      }
      if (positions.isEmpty) return null;
      final sorted = positions.toSet().toList()..sort();
      return _FieldMatch(
        tier: FinderTier.token,
        field: field,
        firstIndex: sorted.first,
        span: sorted.last - sorted.first + 1,
        positions: sorted,
      );
    }
    return null;
  }
}

/// One executed command recorded in the finder's execution log.
final class ExecutionRecord {
  /// Creates an execution record.
  const ExecutionRecord({
    required this.sequence,
    required this.commandId,
    required this.title,
    required this.category,
    required this.destructive,
    required this.confirmed,
  });

  /// One-based execution sequence number.
  final int sequence;

  /// Executed command id.
  final String commandId;

  /// Executed command title.
  final String title;

  /// Executed command category.
  final CommandCategory category;

  /// Whether the command was destructive.
  final bool destructive;

  /// Whether execution followed the confirmation prompt.
  final bool confirmed;
}

/// Live projection of the ranked finder results as a [ListSource].
///
/// Keys are stable command ids, so [ListNavigationBehavior] can keep the same
/// command highlighted across ranking recomputations when it still matches.
final class FinderListSource implements ListSource<FinderCommand> {
  /// Creates a source backed by [model].
  FinderListSource(this._model);

  final FinderModel _model;

  @override
  int get length => _model.resultCount;

  @override
  Object keyAt(int index) => _model.matchAt(index).command.id;

  @override
  FinderCommand itemAt(int index) => _model.matchAt(index).command;

  @override
  String labelAt(int index) => _model.matchAt(index).command.title;

  @override
  bool isEnabled(int index) => true;

  @override
  List<String> keywordsAt(int index) => const <String>[];

  @override
  int indexOfKey(Object? key) {
    if (key is! String) return -1;
    return _model.indexOfRankedId(key);
  }
}

/// Minimal [BehaviorContext] for the headless finder host.
final class _FinderBehaviorContext implements BehaviorContext {
  const _FinderBehaviorContext();

  @override
  String get ownerId => 'finder-demo';

  @override
  bool get isFocused => true;

  @override
  BehaviorLayout? get layout => null;

  @override
  void requestRebuild() {}

  @override
  void requestRepaint() {}

  @override
  void capturePointer() =>
      throw UnsupportedError('finder demo has no pointer capture');

  @override
  void releasePointer() =>
      throw UnsupportedError('finder demo has no pointer capture');

  @override
  LayerHost? get layerHost => null;

  @override
  void pushLayer(Object layer) =>
      throw UnsupportedError('finder demo has no behavior layers');

  @override
  void popLayer(Object layer) =>
      throw UnsupportedError('finder demo has no behavior layers');

  @override
  String? get currentFocus =>
      throw UnsupportedError('finder demo has no focus registry');

  @override
  bool requestFocus(String focusId) =>
      throw UnsupportedError('finder demo has no focus registry');

  @override
  bool restoreFocus(String? focusId) =>
      throw UnsupportedError('finder demo has no focus registry');

  @override
  void emit(Msg message) {}

  @override
  void run(Cmd command) {}
}

/// Headless finder state: query, filtered and ranked results, selection,
/// preview source, confirmation state machine, and execution log.
///
/// Nothing here touches a terminal, timer, or wall clock. The command registry
/// is small and fixed, so filtering drains [IncrementalFilter] inline after a
/// query change instead of waiting for frame ticks; ranking then sorts the
/// filter's candidates with [CommandScorer]. Selection is owned by
/// [ListNavigationBehavior] over [FinderListSource] and re-synced after each
/// ranking update by stable command id.
final class FinderModel {
  /// Creates a finder model over [registry], or the standard registry.
  FinderModel({
    CommandRegistry? registry,
    int viewportRows = defaultViewportRows,
  }) : assert(viewportRows > 0),
       registry = registry ?? CommandRegistry.standard(),
       _viewportRows = viewportRows {
    _filter = IncrementalFilter<FinderCommand>(
      labelOf: (command, _) => command.title,
      keywordsOf: (command, _) => <String>[command.searchText],
      matcher: fuzzyCommandFieldRanges,
    );
    _filter.addAll(this.registry.commands);
    _source = FinderListSource(this);
    _navigation = ListNavigationBehavior<FinderCommand>(
      source: _source,
      pageSize: viewportRows,
    );
    _recomputeRanking();
  }

  /// Default result rows before layout is known.
  static const int defaultViewportRows = 10;

  /// Command registry used by this finder.
  final CommandRegistry registry;

  static const CommandScorer _scorer = CommandScorer();
  static const _FinderBehaviorContext _context = _FinderBehaviorContext();

  late final IncrementalFilter<FinderCommand> _filter;
  late final FinderListSource _source;
  late final ListNavigationBehavior<FinderCommand> _navigation;

  List<FinderMatch> _ranked = const <FinderMatch>[];
  final Map<String, int> _rankById = <String, int>{};

  String _query = '';
  String? _pendingConfirmId;
  String? _statusMessage;
  final List<ExecutionRecord> _executionLog = <ExecutionRecord>[];
  int _viewportRows;
  int _scrollTop = 0;

  /// Raw query text as typed, preserving whitespace and case.
  String get query => _query;

  /// Normalized query used for matching ([normalizeFinderQuery]).
  String get normalizedQuery => normalizeFinderQuery(_query);

  /// Total number of commands in the registry.
  int get totalCommands => registry.length;

  /// Number of ranked results for the current query.
  int get resultCount => _ranked.length;

  /// Number of candidates produced by [IncrementalFilter].
  ///
  /// Equal to [resultCount] because the matcher predicate and the scorer
  /// predicate are the same; exposed for reuse checks in tests.
  int get candidateCount => _filter.count;

  /// Cumulative filter work units evaluated since construction.
  int get filterWorkUnits => _filter.workUnits;

  /// Whether the incremental filter finished the current query.
  bool get filterDone => _filter.done;

  /// Number of result rows visible in the list viewport.
  int get viewportRows => _viewportRows;

  /// First visible result index.
  int get scrollTop => _scrollTop;

  /// Ranked results for the current query.
  List<FinderMatch> get rankedMatches => _ranked;

  /// Ranked match at [rankIndex].
  FinderMatch matchAt(int rankIndex) => _ranked[rankIndex];

  /// Ranked command at [rankIndex].
  FinderCommand commandAt(int rankIndex) => _ranked[rankIndex].command;

  /// Rank index of command [id] for the current query, or `-1`.
  int indexOfRankedId(String id) => _rankById[id] ?? -1;

  /// Highlighted result index, or `-1` when there are no matches.
  int get selectedIndex => _navigation.highlightIndex;

  /// Preview source for the highlighted result, or `null` when no matches.
  FinderMatch? get selectedMatch {
    final index = selectedIndex;
    if (index < 0 || index >= _ranked.length) return null;
    return _ranked[index];
  }

  /// Highlighted command, or `null` when no matches.
  FinderCommand? get selectedCommand => selectedMatch?.command;

  /// Executed commands in execution order.
  List<ExecutionRecord> get executionLog =>
      List<ExecutionRecord>.unmodifiable(_executionLog);

  /// Last status feedback message, if any.
  String? get statusMessage => _statusMessage;

  /// Id of the destructive command awaiting confirmation, if any.
  String? get pendingConfirmId => _pendingConfirmId;

  /// Whether a destructive confirmation is pending.
  bool get confirmPending => _pendingConfirmId != null;

  /// Command awaiting confirmation, or `null` when none is pending.
  FinderCommand? get pendingConfirmCommand {
    final id = _pendingConfirmId;
    return id == null ? null : registry.byId(id);
  }

  /// Replaces the query, re-filters, re-ranks, and re-syncs selection.
  ///
  /// The previously highlighted command stays selected when it is still in
  /// the results (even if its rank changed); otherwise selection falls back to
  /// the top-ranked result. Any pending confirmation is cancelled.
  void setQuery(String query) {
    if (query == _query) return;
    if (_pendingConfirmId != null) {
      _cancelPendingConfirm();
    } else {
      // Editing the query returns the status row to live match information;
      // an execution or cancellation outcome stays visible until then.
      _statusMessage = null;
    }
    final previousKey = _navigation.highlightKey;
    _query = query;
    _filter.setQuery(normalizedQuery);
    _drainFilter();
    _recomputeRanking(previousKey: previousKey);
  }

  /// Clears the query, cancelling a pending confirmation when already empty.
  void clearQuery() {
    if (_query.isEmpty) {
      _cancelPendingConfirm();
      return;
    }
    setQuery('');
  }

  /// Updates viewport rows and page size from the terminal size.
  void updateLayout(int width, int height) {
    final rows = finderListRows(width, height);
    if (rows < 1) return;
    if (rows == _viewportRows) return;
    _viewportRows = rows;
    _navigation.updateOptions(pageSize: rows);
    _revealSelection();
  }

  /// Handles one key event; returns `true` when the demo should close/quit.
  bool handleKey(KeyMsg msg) {
    final key = msg.key;
    if (key.isRelease) return false;
    if (_isCtrlC(key)) return true;
    if (key.type == KeyType.enter) {
      _handleEnter();
      return false;
    }
    if (key.type == KeyType.escape) {
      if (_pendingConfirmId != null) {
        _cancelPendingConfirm();
        return false;
      }
      if (_query.isNotEmpty) {
        clearQuery();
        return false;
      }
      return true;
    }
    if (key.type == KeyType.backspace) {
      _deleteLastQueryRune();
      return false;
    }
    if (key.ctrl && key.runes.length == 1 && key.runes.first == 0x75) {
      clearQuery();
      return false;
    }
    switch (key.type) {
      case KeyType.up:
      case KeyType.down:
      case KeyType.pageUp:
      case KeyType.pageDown:
      case KeyType.home:
      case KeyType.end:
        _dispatchNavigation(msg);
        return false;
      default:
        break;
    }
    if (!key.ctrl && !key.alt && !key.meta && !key.hyper && !key.superKey) {
      if (key.type == KeyType.space) {
        _appendQuery(' ');
        return false;
      }
      if (key.type == KeyType.runes && key.runes.isNotEmpty) {
        final printable = key.runes.every(
          (rune) => rune >= 0x20 && rune != 0x7f,
        );
        if (printable) {
          _appendQuery(String.fromCharCodes(key.runes));
          return false;
        }
      }
    }
    return false;
  }

  /// Plain-text fallback for non-frame renderers.
  String fallbackText() {
    final selected = selectedCommand;
    final selectedLine = selected == null
        ? 'No command selected'
        : '${selected.title}: ${selected.description}';
    return 'FINDER\n'
        '> $_query\n'
        '$resultCount/$totalCommands commands\n'
        '$selectedLine\n'
        '${_statusMessage ?? ''}\n'
        'type: filter  up/down: select  enter: run  esc: clear/close  '
        'ctrl+c: quit';
  }

  void _appendQuery(String text) => setQuery('$_query$text');

  void _deleteLastQueryRune() {
    if (_query.isEmpty) return;
    final runes = _query.runes.toList()..removeLast();
    setQuery(String.fromCharCodes(runes));
  }

  void _drainFilter() {
    final budget = math.max(1, _filter.itemCount);
    while (!_filter.done) {
      final spent = _filter.step(budget);
      if (spent == 0) break;
    }
  }

  void _recomputeRanking({Object? previousKey}) {
    final normalized = normalizedQuery;
    final matches = <FinderMatch>[];
    final count = _filter.count;
    for (var index = 0; index < count; index++) {
      final sourceIndex = _filter.at(index);
      final command = registry.commands[sourceIndex];
      final match = _scorer.score(
        command,
        normalized,
        sourceIndex: sourceIndex,
      );
      if (match != null) matches.add(match);
    }
    matches.sort();
    _ranked = List<FinderMatch>.unmodifiable(matches);
    _rankById.clear();
    for (var index = 0; index < _ranked.length; index++) {
      _rankById[_ranked[index].command.id] = index;
    }
    _navigation.updateSource(_source);
    if (_ranked.isNotEmpty &&
        previousKey is String &&
        !_rankById.containsKey(previousKey)) {
      _navigation.setHighlightIndex(0);
    }
    _revealSelection();
  }

  void _dispatchNavigation(KeyMsg msg) {
    final result = _navigation.onKey(msg, _context);
    if (result is! Handled) return;
    _cancelPendingConfirm();
    _revealSelection();
  }

  void _handleEnter() {
    final match = selectedMatch;
    if (match == null) {
      if (_pendingConfirmId != null) {
        _cancelPendingConfirm();
        return;
      }
      _statusMessage = 'No matching command';
      return;
    }
    final command = match.command;
    if (_pendingConfirmId == command.id) {
      _execute(command, confirmed: command.destructive);
      return;
    }
    if (_pendingConfirmId != null) _pendingConfirmId = null;
    if (command.destructive) {
      _pendingConfirmId = command.id;
      _statusMessage = 'Confirm ${command.id}: press enter again (esc cancels)';
      return;
    }
    _execute(command, confirmed: false);
  }

  void _execute(FinderCommand command, {required bool confirmed}) {
    _executionLog.add(
      ExecutionRecord(
        sequence: _executionLog.length + 1,
        commandId: command.id,
        title: command.title,
        category: command.category,
        destructive: command.destructive,
        confirmed: confirmed,
      ),
    );
    _pendingConfirmId = null;
    _statusMessage = confirmed
        ? 'Executed ${command.id}: ${command.title} (confirmed)'
        : 'Executed ${command.id}: ${command.title}';
  }

  void _cancelPendingConfirm() {
    final id = _pendingConfirmId;
    if (id == null) return;
    _pendingConfirmId = null;
    _statusMessage = 'Cancelled $id';
  }

  void _revealSelection() {
    final count = resultCount;
    if (count <= 0) {
      _scrollTop = 0;
      return;
    }
    final maxTop = math.max(0, count - _viewportRows);
    var top = _scrollTop.clamp(0, maxTop).toInt();
    final selected = selectedIndex;
    if (selected >= 0) {
      if (selected < top) top = selected;
      if (selected >= top + _viewportRows) top = selected - _viewportRows + 1;
    }
    _scrollTop = top.clamp(0, maxTop).toInt();
  }

  bool _isCtrlC(Key key) =>
      key.ctrl && key.runes.length == 1 && key.runes.first == 0x63;
}

const int _wideFinderWidth = 88;

/// Number of result rows visible in the demo's list for a terminal size.
///
/// The frame reserves one row each for the query input, status row, and footer
/// (3 rows). Wide layouts put the results panel beside the preview/log column;
/// narrow layouts stack results, preview, and log vertically. The list rows
/// subtract two border rows and one panel header row from the results panel.
int finderListRows(int width, int height) {
  final mainHeight = height - 3;
  if (mainHeight <= 0) return 1;
  if (width >= _wideFinderWidth) return math.max(1, mainHeight - 3);
  final split = FrameLayout.vertical(
    FrameArea(0, 0, width, mainHeight),
    const <FrameConstraint>[
      FramePercentage(45),
      FramePercentage(30),
      FrameFill(),
    ],
    gap: 1,
  );
  return math.max(1, split.first.height - 3);
}

/// Frame renderer for [FinderModel].
///
/// Reads model state only; painting forwards the current frame size to
/// [FinderModel.updateLayout] like a behavior host forwarding layout metrics.
final class FinderFrame implements FrameRenderable {
  /// Creates a frame renderer for [model].
  const FinderFrame(this.model);

  /// Model being rendered.
  final FinderModel model;

  @override
  void render(Frame frame, FrameArea area) {
    if (area.width <= 0 || area.height <= 0) return;
    model.updateLayout(area.width, area.height);
    final sections = FrameLayout.vertical(area, const <FrameConstraint>[
      FrameLength(1),
      FrameLength(1),
      FrameFill(),
      FrameLength(1),
    ]);
    frame.write(_queryRow(sections[0]), target: sections[0], wrap: false);
    frame.write(_statusRow(sections[1]), target: sections[1], wrap: false);
    _paintMain(frame, sections[2]);
    frame.write(_footer(sections[3]), target: sections[3], wrap: false);
  }

  String _queryRow(FrameArea area) {
    final title = Style().foreground(Colors.cyan).bold().render(' FINDER  ');
    final prompt = Style().foreground(Colors.cyan).bold().render('❯ ');
    final query = model.query;
    final input = query.isEmpty
        ? Style().foreground(Colors.gray).render('type to search commands')
        : Style().foreground(Colors.white).bold().render(query);
    final cursor = Style().foreground(Colors.cyan).render('▌');
    final count = Style()
        .foreground(Colors.gray)
        .render('  ${model.resultCount}/${model.totalCommands}');
    return _fitStyled('$title$prompt$input$cursor$count', area.width);
  }

  String _statusRow(FrameArea area) {
    final pending = model.pendingConfirmCommand;
    final String text;
    final Style style;
    if (pending != null) {
      text = '⚠ confirm ${pending.id}: press enter again (esc cancels)';
      style = Style().foreground(Colors.red).bold();
    } else if (model.statusMessage != null) {
      text = model.statusMessage!;
      style = text.startsWith('Executed')
          ? Style().foreground(Colors.green).bold()
          : Style().foreground(Colors.yellow);
    } else if (model.resultCount == 0) {
      text = 'No matching commands';
      style = Style().foreground(Colors.gray);
    } else {
      final count = model.resultCount;
      text =
          '$count match${count == 1 ? '' : 'es'}   '
          'selection ${model.selectedIndex + 1}/$count';
      style = Style().foreground(Colors.gray);
    }
    return _fitStyled(style.render(text), area.width);
  }

  String _footer(FrameArea area) {
    const text =
        ' type: filter   ↑/↓: select   enter: run   esc: clear/close   '
        'ctrl+c: quit';
    return _fitStyled(Style().foreground(Colors.gray).render(text), area.width);
  }

  void _paintMain(Frame frame, FrameArea area) {
    if (area.width <= 0 || area.height <= 0) return;
    if (area.width >= _wideFinderWidth) {
      final parts = FrameLayout.horizontal(area, const <FrameConstraint>[
        FramePercentage(44),
        FrameFill(),
      ], gap: 1);
      _paintResults(frame, parts[0]);
      final right = FrameLayout.vertical(parts[1], const <FrameConstraint>[
        FramePercentage(55),
        FrameFill(),
      ], gap: 1);
      _paintPreview(frame, right[0]);
      _paintLog(frame, right[1]);
      return;
    }
    final parts = FrameLayout.vertical(area, const <FrameConstraint>[
      FramePercentage(45),
      FramePercentage(30),
      FrameFill(),
    ], gap: 1);
    _paintResults(frame, parts[0]);
    _paintPreview(frame, parts[1]);
    _paintLog(frame, parts[2]);
  }

  void _paintResults(Frame frame, FrameArea area) {
    if (area.width < 2 || area.height < 2) return;
    final innerWidth = area.width - 2;
    final innerHeight = area.height - 2;
    final rows = <String>[
      Style()
          .foreground(Colors.yellow)
          .bold()
          .render(
            _fitStyled(
              'COMMANDS  ${model.resultCount}/${model.totalCommands}',
              innerWidth,
            ),
          ),
    ];
    final count = model.resultCount;
    if (count == 0) {
      rows.add(
        Style()
            .foreground(Colors.gray)
            .render(_fitStyled('  no matching commands', innerWidth)),
      );
    } else {
      final listRows = math.max(0, innerHeight - 1);
      for (var row = 0; row < listRows; row++) {
        final index = model.scrollTop + row;
        if (index >= count) {
          rows.add('');
          continue;
        }
        rows.add(_resultRow(index, innerWidth));
      }
    }
    frame.write(_panel(rows, area), target: area, wrap: false);
  }

  String _resultRow(int index, int width) {
    final match = model.matchAt(index);
    final command = match.command;
    final selected = index == model.selectedIndex;
    final marker = selected ? '›' : ' ';
    final baseStyle = selected
        ? Style().foreground(Colors.black).background(Colors.cyan).bold()
        : Style().foreground(_categoryColor(command.category));
    final highlightStyle = selected
        ? Style().foreground(Colors.black).background(Colors.white).bold()
        : Style().foreground(Colors.yellow).bold();
    final prefix = baseStyle.render('$marker ');
    final title = _renderTitleWithHighlights(
      command.title,
      match.titleRanges,
      baseStyle,
      highlightStyle,
    );
    return _fitStyled('$prefix$title', width, padStyle: baseStyle);
  }

  String _renderTitleWithHighlights(
    String title,
    List<TextHighlightRange> ranges,
    Style baseStyle,
    Style highlightStyle,
  ) {
    if (ranges.isEmpty) return baseStyle.render(title);
    final buffer = StringBuffer();
    var cursor = 0;
    for (final range in ranges) {
      final start = range.startOffset.clamp(0, title.length);
      final rawEnd = range.endOffset.clamp(0, title.length);
      final end = rawEnd < start ? start : rawEnd;
      if (start > cursor) {
        buffer.write(baseStyle.render(title.substring(cursor, start)));
      }
      if (end > start) {
        final from = start < cursor ? cursor : start;
        if (end > from) {
          buffer.write(highlightStyle.render(title.substring(from, end)));
        }
      }
      if (end > cursor) cursor = end;
    }
    if (cursor < title.length) {
      buffer.write(baseStyle.render(title.substring(cursor)));
    }
    return buffer.toString();
  }

  void _paintPreview(Frame frame, FrameArea area) {
    if (area.width < 2 || area.height < 2) return;
    final innerWidth = area.width - 2;
    final rows = <String>[
      Style().foreground(Colors.yellow).bold().render('PREVIEW'),
    ];
    final match = model.selectedMatch;
    if (match == null) {
      rows.add(Style().foreground(Colors.gray).render('No command selected'));
    } else {
      final command = match.command;
      rows.add(
        _renderTitleWithHighlights(
          command.title,
          match.titleRanges,
          Style().foreground(Colors.white).bold(),
          Style().foreground(Colors.yellow).bold(),
        ),
      );
      rows.add('');
      rows.add(_previewField('id', command.id, innerWidth));
      rows.add(_previewField('category', command.category.label, innerWidth));
      rows.add(_previewField('keybinding', command.keybinding, innerWidth));
      rows.add(_previewField('risk', command.riskLabel, innerWidth));
      rows.add('');
      rows.add(Style().foreground(Colors.gray).render('description'));
      for (final line in _wrapText(command.description, innerWidth)) {
        rows.add(line);
      }
      if (command.keywords.isNotEmpty) {
        rows.add('');
        rows.add(Style().foreground(Colors.gray).render('keywords'));
        for (final line in _wrapText(command.keywords.join(', '), innerWidth)) {
          rows.add(line);
        }
      }
      if (model.pendingConfirmId == command.id) {
        rows.add('');
        rows.add(
          Style()
              .foreground(Colors.red)
              .bold()
              .render(
                _fitStyled('CONFIRM: press enter again to run', innerWidth),
              ),
        );
      }
    }
    frame.write(_panel(rows, area), target: area, wrap: false);
  }

  String _previewField(String label, String value, int width) {
    final styled =
        '${Style().foreground(Colors.gray).render('$label: ')}'
        '${Style().foreground(Colors.white).render(value)}';
    return _fitStyled(styled, width);
  }

  void _paintLog(Frame frame, FrameArea area) {
    if (area.width < 2 || area.height < 2) return;
    final innerWidth = area.width - 2;
    final innerHeight = area.height - 2;
    final rows = <String>[
      Style().foreground(Colors.yellow).bold().render('EXECUTION LOG'),
    ];
    final entries = model.executionLog;
    if (entries.isEmpty) {
      rows.add(
        Style().foreground(Colors.gray).render('(no commands executed)'),
      );
    } else {
      final logRows = math.max(0, innerHeight - 1);
      final start = math.max(0, entries.length - logRows);
      for (final record in entries.skip(start)) {
        final text =
            '#${record.sequence} ${record.commandId} — ${record.title}';
        final style = record.destructive
            ? Style().foreground(Colors.red)
            : Style().foreground(Colors.green);
        rows.add(style.render(_fitStyled(text, innerWidth)));
      }
    }
    frame.write(_panel(rows, area), target: area, wrap: false);
  }

  String _panel(List<String> sourceRows, FrameArea area) {
    if (area.width < 2 || area.height < 2) return '';
    final innerWidth = area.width - 2;
    final innerHeight = area.height - 2;
    final rows = sourceRows
        .take(innerHeight)
        .map((row) => Style().maxWidth(innerWidth).render(row))
        .toList();
    while (rows.length < innerHeight) {
      rows.add('');
    }
    return Style()
        .border(Border.rounded)
        .borderForeground(Colors.gray)
        .width(innerWidth)
        .render(rows.join('\n'));
  }
}

Color _categoryColor(CommandCategory category) => switch (category) {
  CommandCategory.file => Colors.blue,
  CommandCategory.edit => Colors.green,
  CommandCategory.view => Colors.cyan,
  CommandCategory.terminal => Colors.magenta,
  CommandCategory.help => Colors.yellow,
  CommandCategory.agent => Colors.orange,
  CommandCategory.search => Colors.sky,
  CommandCategory.git => Colors.red,
  CommandCategory.debug => Colors.brightYellow,
};

String _fitStyled(String styled, int width, {Style? padStyle}) {
  if (width <= 0) return '';
  final clipped = Style().maxWidth(width).render(styled);
  final visible = Style.visibleLength(clipped);
  if (visible >= width) return clipped;
  final padding = ' ' * (width - visible);
  return padStyle == null
      ? '$clipped$padding'
      : '$clipped${padStyle.render(padding)}';
}

List<String> _wrapText(String text, int width) {
  if (width <= 0) return const <String>[];
  final lines = <String>[];
  for (final paragraph in text.split('\n')) {
    if (paragraph.isEmpty) {
      lines.add('');
      continue;
    }
    var remaining = paragraph;
    while (remaining.length > width) {
      var cut = remaining.lastIndexOf(' ', width);
      if (cut <= 0) cut = width;
      lines.add(remaining.substring(0, cut));
      remaining = remaining.substring(cut).trimLeft();
    }
    lines.add(remaining);
  }
  return lines;
}
