import 'package:artisanal/tui.dart' as tui;

import 'shortcut.dart';

/// [tui.KeymapHub] shortcut catalogs for the dashboard and PR view.
///
/// Binding ids for plain shortcuts are the [GithubDashboardShortcut]
/// enum names, so dispatch maps an action id back to the existing
/// enum handling. Conditional contexts (focused layout, run tab,
/// diff tab, PR view) get their own surfaces with their own ids,
/// pushed above the base dashboard surface; modal dialogs replace
/// the dashboard surface bindings with an empty list so keys pass
/// through to the dialog widgets.
///
/// These catalogs are the single source for the scoped `?` help:
/// [githubHelpRowsFromBindings] renders the hub's active bindings.

/// Leader-chord pending timeout for dashboard/PR surfaces.
const githubLeaderSequenceTimeout = Duration(seconds: 2);

tui.ShortcutBinding _chord(String id, String key, String description) =>
    tui.ShortcutBinding.chord(
      id: id,
      leader: 'ctrl+x',
      key: key,
      description: description,
      group: 'Leader',
    );

tui.ShortcutBinding _single(
  String id,
  String key,
  String description, {
  String group = 'Actions',
}) => tui.ShortcutBinding.single(
  id: id,
  key: key,
  description: description,
  group: group,
);

/// Focused-layout surface (detail pane focused): j/k/arrows scroll
/// the detail instead of moving the queue selection.
final _defaultGithubFocusedShortcutBindings = <tui.ShortcutBinding>[
  _single('focusNextItem', 'j', 'scroll detail down', group: 'Focused'),
  _single('focusNextItem', 'down', 'scroll detail down', group: 'Focused'),
  _single('focusPreviousItem', 'k', 'scroll detail up', group: 'Focused'),
  _single('focusPreviousItem', 'up', 'scroll detail up', group: 'Focused'),
  _single('focusNextPage', 'pgdown', 'page detail down', group: 'Focused'),
  _single('focusNextPage', 'ctrl+d', 'page detail down', group: 'Focused'),
  _single('focusPreviousPage', 'pgup', 'page detail up', group: 'Focused'),
  _single('focusPreviousPage', 'ctrl+u', 'page detail up', group: 'Focused'),
  _single('focusNextTab', 'tab', 'next detail tab', group: 'Focused'),
  _single('focusNextTab', 'right', 'next detail tab', group: 'Focused'),
  _single('focusPreviousTab', 'left', 'previous detail tab', group: 'Focused'),
  _single('focusTop', 'g', 'scroll to top', group: 'Focused'),
  _single('focusBottom', 'G', 'scroll to bottom', group: 'Focused'),
];

/// Run-tab surface: overrides `l` (labels) with job logs.
final _defaultGithubRunShortcutBindings = <tui.ShortcutBinding>[
  _single('rerunRun', 'R', 'rerun failed jobs', group: 'Run'),
  _single('runLogs', 'l', 'job logs', group: 'Run'),
];

/// Diff-tab surface (dashboard and PR view share these ids).
final _defaultGithubDiffShortcutBindings = <tui.ShortcutBinding>[
  _single('diffToggleFiles', 'F', 'toggle diff files sidebar', group: 'Diff'),
  _single('diffResolveThread', 'X', 'resolve thread at line', group: 'Diff'),
  _single('diffAddComment', 'a', 'comment on diff line', group: 'Diff'),
  _single('diffAddComment', 'enter', 'comment on diff line', group: 'Diff'),
  _single('diffToggleRange', 'v', 'toggle diff range selection', group: 'Diff'),
  _single('diffCycleLayout', 's', 'cycle diff layout', group: 'Diff'),
  _single('diffNextFile', ']', 'next diff file', group: 'Diff'),
  _single('diffPrevFile', '[', 'previous diff file', group: 'Diff'),
  _single('diffNextLine', 'j', 'next line', group: 'Diff'),
  _single('diffNextLine', 'down', 'next line', group: 'Diff'),
  _single('diffPrevLine', 'k', 'previous line', group: 'Diff'),
  _single('diffPrevLine', 'up', 'previous line', group: 'Diff'),
  _single('diffPageDown', 'pgdown', 'page down', group: 'Diff'),
  _single('diffPageDown', 'ctrl+d', 'page down', group: 'Diff'),
  _single('diffPageUp', 'pgup', 'page up', group: 'Diff'),
  _single('diffPageUp', 'ctrl+u', 'page up', group: 'Diff'),
  _single('diffNextDetailTab', 'right', 'next detail tab', group: 'Diff'),
  _single('diffPrevDetailTab', 'left', 'previous detail tab', group: 'Diff'),
  _single('diffSelectLeft', 'h', 'diff side (old)', group: 'Diff'),
  _single('diffSelectRight', 'l', 'diff side (new)', group: 'Diff'),
];

/// Base dashboard bindings (const-constructible singles).
final _defaultGithubDashboardBindings = <tui.ShortcutBinding>[
  _single('quit', 'q', 'quit'),
  _single('refresh', 'r', 'refresh', group: 'Navigate'),
  _single('commandPalette', 'ctrl+p', 'command palette'),
  _single('commandPalette', 'p', 'command palette'),
  _single('switchRepository', 'ctrl+o', 'switch repository'),
  _single('search', '/', 'search issues and PRs'),
  _single('help', '?', 'this help', group: 'Help'),
  _single('cycleTheme', 't', 'cycle theme'),
  _single('toggleFocusedView', 'f', 'focus detail pane', group: 'View'),
  _single('loadNextPage', 'n', 'load next page', group: 'Navigate'),
  _single('overviewTab', '1', 'overview tab', group: 'Tabs'),
  _single('issuesTab', '2', 'issues tab', group: 'Tabs'),
  _single('pullRequestsTab', '3', 'PRs tab', group: 'Tabs'),
  _single('actionsTab', '4', 'actions tab', group: 'Tabs'),
  _single('notificationsTab', '5', 'inbox tab', group: 'Tabs'),
  _single('nextTab', 'tab', 'next tab', group: 'Tabs'),
  _single('nextTab', 'right', 'next tab', group: 'Tabs'),
  _single('previousTab', 'left', 'previous tab', group: 'Tabs'),
  _single('previousTab', 'shift+tab', 'previous tab', group: 'Tabs'),
  _single('nextItem', 'j', 'move selection down', group: 'Navigate'),
  _single('nextItem', 'down', 'move selection down', group: 'Navigate'),
  _single('previousItem', 'k', 'move selection up', group: 'Navigate'),
  _single('previousItem', 'up', 'move selection up', group: 'Navigate'),
  _single('nextPage', 'pgdown', 'page selection', group: 'Navigate'),
  _single('nextPage', 'ctrl+d', 'page selection', group: 'Navigate'),
  _single('previousPage', 'pgup', 'page selection', group: 'Navigate'),
  _single('previousPage', 'ctrl+u', 'page selection', group: 'Navigate'),
  _single('goToTop', 'g', 'first item', group: 'Navigate'),
  _single('goToBottom', 'G', 'last item', group: 'Navigate'),
  _single('viewDetails', 'enter', 'open details', group: 'View'),
  _single('viewComments', 'c', 'conversation / comments', group: 'View'),
  _single('viewDiff', 'd', 'diff (files changed)', group: 'View'),
  _single('viewReviewComments', 'v', 'review comments', group: 'View'),
  _single('submitReview', 'V', 'submit review', group: 'View'),
  _single('viewMergeInfo', 'm', 'merge info', group: 'View'),
  _single('viewRunInfo', 'i', 'workflow run info', group: 'View'),
  _single('addComment', 'a', 'add comment'),
  _single('createIssue', 'C', 'create issue (repository mode)'),
  _single('createPullRequest', 'P', 'create pull request'),
  _single('viewRepositoryLabels', 'b', 'labels'),
  _single('addLabels', 'l', 'labels'),
  _single('removeLabels', 'x', 'remove labels / done'),
  _single('openBrowser', 'o', 'open in browser'),
  _single('editTitle', 'E', 'edit title'),
  _single('repoBrowser', 'B', 'browse repository files'),
  _single('codeSearch', 'S', 'search code'),
  _single('dispatchWorkflow', 'W', 'dispatch workflow'),
  _single('closeItem', 'X', 'close issue / PR'),
  _single('reopenItem', 'O', 'reopen issue / PR'),
  _chord('closeItem', 'c', 'close issue / PR'),
  _chord('reopenItem', 'r', 'reopen issue / PR'),
  _chord('mergeItem', 'm', 'merge pull request'),
  _chord('dispatchWorkflow', 'd', 'dispatch workflow'),
];

/// Single-PR view surface bindings.
final _defaultGithubPullRequestShortcutBindings = <tui.ShortcutBinding>[
  _single('quit', 'q', 'quit'),
  _single('refresh', 'r', 'refresh', group: 'Navigate'),
  _single('commandPalette', 'ctrl+p', 'command palette'),
  _single('commandPalette', 'p', 'command palette'),
  _single('search', '/', 'search'),
  _single('help', '?', 'this help', group: 'Help'),
  _single('cycleTheme', 't', 'cycle theme'),
  _single('viewComments', 'c', 'conversation', group: 'View'),
  _single('viewReviewComments', 'v', 'review comments', group: 'View'),
  _single('submitReview', 'V', 'submit review', group: 'View'),
  _single('viewDiff', 'd', 'files changed (diff)', group: 'View'),
  _single('viewMergeInfo', 'm', 'merge info', group: 'View'),
  _single('addComment', 'a', 'add comment'),
  _single('addLabels', 'b', 'labels'),
  _single('addLabels', 'l', 'labels'),
  _single('removeLabels', 'x', 'remove labels'),
  _single('openBrowser', 'o', 'open in browser'),
  _single('editTitle', 'E', 'edit title'),
  _single('nextPr', 'N', 'next PR', group: 'Navigate'),
  _single('previousPr', 'B', 'previous PR', group: 'Navigate'),
  _single('openDashboard', 'D', 'open dashboard', group: 'Navigate'),
  _single('goToTop', 'g', 'scroll to top', group: 'Navigate'),
  _single('goToBottom', 'G', 'scroll to bottom', group: 'Navigate'),
  _single('nextItem', 'j', 'scroll down', group: 'Navigate'),
  _single('nextItem', 'down', 'scroll down', group: 'Navigate'),
  _single('previousItem', 'k', 'scroll up', group: 'Navigate'),
  _single('previousItem', 'up', 'scroll up', group: 'Navigate'),
  _single('nextPage', 'pgdown', 'page scroll', group: 'Navigate'),
  _single('nextPage', 'ctrl+d', 'page scroll', group: 'Navigate'),
  _single('previousPage', 'pgup', 'page scroll', group: 'Navigate'),
  _single('previousPage', 'ctrl+u', 'page scroll', group: 'Navigate'),
  _single('nextTab', 'tab', 'next detail tab', group: 'Tabs'),
  _single('nextTab', 'right', 'next detail tab', group: 'Tabs'),
  _single('previousTab', 'left', 'previous detail tab', group: 'Tabs'),
  _single('previousTab', 'shift+tab', 'previous detail tab', group: 'Tabs'),
  _chord('closeItem', 'c', 'close pull request'),
  _chord('mergeItem', 'm', 'merge pull request'),
];

/// Maps a hub action id to the dashboard shortcut enum, when the id
/// is an enum name. Conditional-surface ids (focus/diff/run/goTo…)
/// are dispatched by the views directly and return null here.
GithubDashboardShortcut? githubShortcutForActionId(String id) {
  for (final value in GithubDashboardShortcut.values) {
    if (value.name == id) return value;
  }
  return null;
}

/// Builds help rows from active hub bindings: grouped by
/// [tui.ShortcutBinding.group] (in first-seen order), with repeated
/// ids (e.g. `j` and `down`) combined into one row.
List<(String key, String description)> githubHelpRowsFromBindings(
  Iterable<tui.ShortcutBinding> bindings,
) {
  final byGroup = <String, List<(String, String)>>{};
  final keysById = <String, List<String>>{};
  final descById = <String, String>{};
  final groupById = <String, String>{};
  for (final binding in bindings) {
    (keysById[binding.id] ??= []).add(binding.formattedKeys);
    descById[binding.id] = binding.description;
    groupById[binding.id] = binding.group;
  }
  for (final id in descById.keys) {
    final group = groupById[id]!;
    (byGroup[group] ??= []).add((keysById[id]!.join(' / '), descById[id]!));
  }
  return [
    for (final entry in byGroup.entries) ...[
      ('— ${entry.key} —', ''),
      ...entry.value,
    ],
  ];
}

/// User keybinding overrides by action id (from `keybinds.json`):
/// each id maps to the key specs for its single replacement binding
/// (space-separated specs in the file already split into steps).
typedef GithubKeybindingOverrides = Map<String, List<String>>;

/// Applies [overrides] to a default catalog: an overridden id's
/// bindings are replaced by one binding with the override specs
/// (keeping the default description/group).
List<tui.ShortcutBinding> _applyKeybindingOverrides(
  List<tui.ShortcutBinding> defaults,
  GithubKeybindingOverrides overrides,
) {
  if (overrides.isEmpty) return defaults;
  final seen = <String>{};
  return [
    for (final binding in defaults)
      if (!overrides.containsKey(binding.id) || seen.add(binding.id))
        overrides.containsKey(binding.id)
            ? tui.ShortcutBinding(
                id: binding.id,
                keys: overrides[binding.id]!,
                description: binding.description,
                group: binding.group,
                displayKeys: overrides[binding.id],
              )
            : binding,
  ];
}

/// Dashboard base catalog, with optional user overrides.
List<tui.ShortcutBinding> githubDashboardBindings([
  GithubKeybindingOverrides overrides = const {},
]) => _applyKeybindingOverrides(_defaultGithubDashboardBindings, overrides);

/// Focused-layout catalog, with optional user overrides.
List<tui.ShortcutBinding> githubFocusedShortcutBindings([
  GithubKeybindingOverrides overrides = const {},
]) =>
    _applyKeybindingOverrides(_defaultGithubFocusedShortcutBindings, overrides);

/// Run-tab catalog, with optional user overrides.
List<tui.ShortcutBinding> githubRunShortcutBindings([
  GithubKeybindingOverrides overrides = const {},
]) => _applyKeybindingOverrides(_defaultGithubRunShortcutBindings, overrides);

/// Diff-tab catalog, with optional user overrides.
List<tui.ShortcutBinding> githubDiffShortcutBindings([
  GithubKeybindingOverrides overrides = const {},
]) => _applyKeybindingOverrides(_defaultGithubDiffShortcutBindings, overrides);

/// Scalar PR-view catalog, with optional user overrides.
List<tui.ShortcutBinding> githubPullRequestShortcutBindings([
  GithubKeybindingOverrides overrides = const {},
]) => _applyKeybindingOverrides(
  _defaultGithubPullRequestShortcutBindings,
  overrides,
);

/// Help rows for important keys that are intentionally unbound in
/// the hub (they fall through to the widgets' raw handling, whose
/// meaning is context-dependent): Escape pops routes/panes/dialogs
/// and clears search/range state depending on where you are.
const githubUnboundHelpRows = <(String key, String description)>[
  ('esc', 'back / close pane or dialog'),
];
