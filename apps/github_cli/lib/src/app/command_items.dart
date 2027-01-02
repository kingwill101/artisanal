import 'package:artisanal/tui.dart' as tui;

import '../models/action_prompt.dart';
import '../models/display_item.dart';
import '../state/notifiers.dart';
import 'ui_state.dart';

final class GithubDashboardCommandItems {
  GithubDashboardCommandItems({
    required this.uiState,
    required this.queue,
    required this.data,
    required this.paletteAction,
    required this.openRepositoryPrompt,
    required this.openRepositoryList,
    required this.loadDashboard,
    required this.loadCurrentPage,
    required this.openSelectedUrl,
    required this.toggleFocusedView,
    required this.cycleTheme,
    required this.switchTab,
    required this.openSelectedDetail,
    required this.openSelectedComments,
    required this.openSelectedCommits,
    required this.openSelectedReviewComments,
    required this.openSelectedDiff,
    required this.openSelectedMergeInfo,
    required this.openSelectedRunDetail,
    required this.openSelectedRepositoryLabels,
    required this.openActionPrompt,
    required this.openSubmitReview,
    required this.rerunWorkflowRun,
    required this.openRunLogs,
    required this.openCreateIssue,
    required this.openCreatePullRequest,
    this.supportsCreatePullRequest = false,
    required this.openAssignees,
    required this.openRepoBrowser,
    required this.openCodeSearch,
    required this.openEditTitle,
    required this.openEditBody,
    required this.openDashboard,
    required this.openDispatchWorkflow,
    required this.openReleases,
    required this.openLatestCommit,
    required this.goBack,
    required this.toggleSelectedPullRequestDraft,
    required this.openSearch,
  });

  final GithubDashboardUiState uiState;
  final GithubQueueNotifier queue;
  final GithubDataNotifier data;
  final tui.Cmd? Function(tui.Cmd? Function() action) paletteAction;
  final tui.Cmd Function() openRepositoryPrompt;
  final tui.Cmd Function() openRepositoryList;
  final tui.Cmd Function({bool clearDashboard}) loadDashboard;
  final tui.Cmd Function({required bool replace}) loadCurrentPage;
  final tui.Cmd Function() openSelectedUrl;
  final tui.Cmd Function() toggleFocusedView;
  final tui.Cmd Function() cycleTheme;
  final tui.Cmd Function(int index) switchTab;
  final tui.Cmd Function() openSelectedDetail;
  final tui.Cmd Function() openSelectedComments;
  final tui.Cmd Function() openSelectedCommits;
  final tui.Cmd Function() openSelectedReviewComments;
  final tui.Cmd Function() openSelectedDiff;
  final tui.Cmd Function() openSelectedMergeInfo;
  final tui.Cmd Function({bool focus}) openSelectedRunDetail;
  final tui.Cmd Function() openSelectedRepositoryLabels;
  final tui.Cmd Function(GithubActionPromptKind kind) openActionPrompt;
  final tui.Cmd Function() openSubmitReview;
  final tui.Cmd Function({bool failedOnly}) rerunWorkflowRun;
  final tui.Cmd Function() openRunLogs;
  final tui.Cmd Function() openCreateIssue;
  final tui.Cmd Function() openCreatePullRequest;

  /// Whether the create-PR dialog is available in this view
  /// (dashboard only; the PR view has no repository dialogs).
  final bool supportsCreatePullRequest;
  final tui.Cmd Function() openAssignees;
  final tui.Cmd Function() openRepoBrowser;
  final tui.Cmd Function() openCodeSearch;
  final tui.Cmd Function() openEditTitle;
  final tui.Cmd Function() openEditBody;
  final tui.Cmd Function() openDashboard;
  final tui.Cmd Function() openDispatchWorkflow;
  final tui.Cmd Function() openReleases;
  final tui.Cmd Function() openLatestCommit;
  final tui.Cmd Function() goBack;
  final tui.Cmd Function() toggleSelectedPullRequestDraft;
  final tui.Cmd Function() openSearch;

  List<tui.CommandPaletteItem> build() {
    final item = queue.selectedItem;
    final hasSelection = item != null;
    final supportsIssueActions = item?.supportsIssueActions ?? false;
    final isPullRequest = item?.target == GithubDisplayTarget.pullRequest;
    final isIssue = item?.target == GithubDisplayTarget.issue;
    final isClosed = item?.isClosed ?? false;
    final isRun = item?.target == GithubDisplayTarget.workflowRun;
    final canOpen =
        (item?.url ?? data.dashboard?.repository.url ?? '').isNotEmpty;
    final pageStatus = data.pageStatusForTab(
      queue.tabIndex,
      overviewFilter: queue.overviewFilter,
    );
    final hasRepositories =
        (data.dashboard?.repositories ?? const []).isNotEmpty;

    return [
      tui.CommandPaletteItem(
        label: 'Switch target',
        description: 'Open @me, owner/org, repo, or URL.',
        shortcut: 'ctrl+o',
        group: 'Target',
        tags: const ['me', 'owner', 'org', 'repo', 'project', 'remote'],
        onSelect: () => paletteAction(openRepositoryPrompt),
      ),
      tui.CommandPaletteItem(
        label: 'Browse repos',
        description: 'Choose from loaded owner/org repos.',
        group: 'Target',
        tags: const ['repository', 'repositories', 'owner', 'org', 'browse'],
        enabled: hasRepositories,
        onSelect: () => paletteAction(openRepositoryList),
      ),
      tui.CommandPaletteItem(
        label: 'Refresh dashboard',
        description: 'Reload the active target.',
        shortcut: 'r',
        group: 'Target',
        tags: const ['reload', 'sync', 'gh'],
        onSelect: () => paletteAction(() => loadDashboard()),
      ),
      tui.CommandPaletteItem(
        label: 'Load next page',
        description: 'Fetch more for the active list.',
        shortcut: 'n',
        group: 'Target',
        tags: const ['page', 'more', 'browse'],
        enabled:
            queue.tabIndex != 0 &&
            pageStatus.hasNextPage &&
            !pageStatus.loading,
        onSelect: () => paletteAction(() => loadCurrentPage(replace: false)),
      ),
      tui.CommandPaletteItem(
        label: 'Open in browser',
        description: 'Open selected item or target URL.',
        shortcut: 'o',
        group: 'Navigation',
        tags: const ['browser', 'url', 'github'],
        enabled: canOpen,
        onSelect: () => paletteAction(openSelectedUrl),
      ),
      tui.CommandPaletteItem(
        label: uiState.layoutMode.isFocused
            ? 'Return to split view'
            : 'Focus item',
        description: uiState.layoutMode.isFocused
            ? 'Restore the work queue and detail split layout.'
            : 'Use the full viewport for this item.',
        shortcut: 'f',
        group: 'Navigation',
        tags: const ['focus', 'layout', 'single pane'],
        enabled: hasSelection,
        onSelect: () => paletteAction(toggleFocusedView),
      ),
      tui.CommandPaletteItem(
        label: 'Cycle theme',
        description: 'Switch between GitHub dashboard color themes.',
        shortcut: 't',
        group: 'Appearance',
        tags: const ['theme', 'color', 'skin'],
        onSelect: () => paletteAction(cycleTheme),
      ),
      tui.CommandPaletteItem(
        label: 'Overview tab',
        shortcut: '1',
        group: 'Navigation',
        tags: const ['home', 'summary'],
        onSelect: () => paletteAction(() => switchTab(0)),
      ),
      tui.CommandPaletteItem(
        label: 'Issues tab',
        shortcut: '2',
        group: 'Navigation',
        tags: const ['bugs', 'tickets'],
        onSelect: () => paletteAction(() => switchTab(1)),
      ),
      tui.CommandPaletteItem(
        label: 'Pull requests tab',
        shortcut: '3',
        group: 'Navigation',
        tags: const ['prs', 'reviews', 'diff'],
        onSelect: () => paletteAction(() => switchTab(2)),
      ),
      tui.CommandPaletteItem(
        label: 'Actions tab',
        shortcut: '4',
        group: 'Navigation',
        tags: const ['runs', 'workflows', 'ci'],
        onSelect: () => paletteAction(() => switchTab(3)),
      ),
      tui.CommandPaletteItem(
        label: 'Inbox tab',
        shortcut: '5',
        group: 'Navigation',
        tags: const ['notifications', 'unread', 'inbox'],
        onSelect: () => paletteAction(() => switchTab(4)),
      ),
      tui.CommandPaletteItem(
        label: 'Search PRs & Issues',
        description:
            'Search across open PRs and issues with a free-text query.',
        shortcut: '/',
        group: 'Navigation',
        tags: const ['search', 'find', 'query', 'filter'],
        onSelect: () => paletteAction(openSearch),
      ),
      tui.CommandPaletteItem(
        label: 'View details',
        description: 'Focus the selected issue or PR in the full viewport.',
        shortcut: 'enter',
        group: 'Selection',
        tags: const ['body', 'description'],
        enabled: hasSelection && !isRun,
        onSelect: () => paletteAction(openSelectedDetail),
      ),
      tui.CommandPaletteItem(
        label: 'Show comments',
        description: 'Load all comments into the right conversation pane.',
        shortcut: 'c',
        group: 'Selection',
        tags: const ['conversation', 'discussion', 'thread'],
        enabled: supportsIssueActions,
        onSelect: () => paletteAction(openSelectedComments),
      ),
      tui.CommandPaletteItem(
        label: 'Show commits',
        description: 'Load pull request commits into the detail pane.',
        group: 'Selection',
        tags: const ['commit', 'commits', 'history', 'sha'],
        enabled: isPullRequest,
        onSelect: () => paletteAction(openSelectedCommits),
      ),
      tui.CommandPaletteItem(
        label: 'Show review comments',
        description: 'Load PR file review comments from the GitHub API.',
        shortcut: 'v',
        group: 'Selection',
        tags: const ['review', 'diff', 'comments'],
        enabled: isPullRequest,
        onSelect: () => paletteAction(openSelectedReviewComments),
      ),
      tui.CommandPaletteItem(
        label: 'Show pull request diff',
        description: 'Load the PR diff into the right diff pane.',
        shortcut: 'd',
        group: 'Selection',
        tags: const ['files', 'patch', 'changes'],
        enabled: isPullRequest,
        onSelect: () => paletteAction(openSelectedDiff),
      ),
      tui.CommandPaletteItem(
        label: 'Show merge readiness',
        description: 'Open mergeability, methods, and checks in a modal.',
        shortcut: 'm',
        group: 'Selection',
        tags: const ['merge', 'checks', 'review'],
        enabled: isPullRequest,
        onSelect: () => paletteAction(openSelectedMergeInfo),
      ),
      tui.CommandPaletteItem(
        label: 'Show run info',
        description: 'Load workflow jobs and steps into the right pane.',
        shortcut: 'i',
        group: 'Selection',
        tags: const ['actions', 'jobs', 'steps', 'ci'],
        enabled: isRun,
        onSelect: () => paletteAction(() => openSelectedRunDetail()),
      ),
      tui.CommandPaletteItem(
        label: 'Manage labels',
        description: 'Filter repository labels and toggle them on this item.',
        shortcut: 'l',
        group: 'Selection',
        tags: const ['labels', 'repo', 'metadata'],
        enabled: supportsIssueActions,
        onSelect: () => paletteAction(openSelectedRepositoryLabels),
      ),
      tui.CommandPaletteItem(
        label: 'Create issue',
        shortcut: 'C',
        group: 'Mutate',
        tags: const ['new', 'issue', 'create'],
        enabled: data.effectiveRepository != null,
        onSelect: () => paletteAction(openCreateIssue),
      ),
      tui.CommandPaletteItem(
        label: 'Create pull request',
        shortcut: 'P',
        group: 'Mutate',
        tags: const ['new', 'pr', 'pull request', 'branch'],
        enabled: supportsCreatePullRequest && data.effectiveRepository != null,
        onSelect: () => paletteAction(openCreatePullRequest),
      ),
      tui.CommandPaletteItem(
        label: 'Edit assignees',
        group: 'Mutate',
        tags: const ['assign', 'assignee', 'users'],
        enabled: supportsIssueActions,
        onSelect: () => paletteAction(openAssignees),
      ),
      tui.CommandPaletteItem(
        label: 'Browse repository files',
        shortcut: 'B',
        group: 'Navigation',
        tags: const ['files', 'code', 'tree', 'browse'],
        enabled: data.effectiveRepository != null,
        onSelect: () => paletteAction(openRepoBrowser),
      ),
      tui.CommandPaletteItem(
        label: 'Search code',
        shortcut: 'S',
        group: 'Navigation',
        tags: const ['code', 'grep', 'find in files'],
        onSelect: () => paletteAction(openCodeSearch),
      ),
      tui.CommandPaletteItem(
        label: 'Edit title',
        shortcut: 'E',
        group: 'Mutate',
        tags: const ['rename', 'title'],
        enabled: supportsIssueActions,
        onSelect: () => paletteAction(openEditTitle),
      ),
      tui.CommandPaletteItem(
        label: 'Edit body',
        group: 'Mutate',
        tags: const ['description', 'markdown', 'body'],
        enabled: supportsIssueActions,
        onSelect: () => paletteAction(openEditBody),
      ),
      tui.CommandPaletteItem(
        label: 'Open dashboard',
        shortcut: 'D',
        group: 'Navigation',
        tags: const ['home', 'queue', 'back'],
        onSelect: () => paletteAction(openDashboard),
      ),
      tui.CommandPaletteItem(
        label: 'Dispatch workflow',
        shortcut: 'W',
        group: 'Actions',
        tags: const ['workflow', 'dispatch', 'trigger', 'ci'],
        enabled: data.effectiveRepository != null,
        onSelect: () => paletteAction(openDispatchWorkflow),
      ),
      tui.CommandPaletteItem(
        label: 'View releases',
        group: 'Navigation',
        tags: const ['releases', 'tags', 'versions'],
        enabled: data.effectiveRepository != null,
        onSelect: () => paletteAction(openReleases),
      ),
      tui.CommandPaletteItem(
        label: 'View latest commit',
        group: 'Selection',
        tags: const ['commit', 'sha', 'patch'],
        enabled: item?.target == GithubDisplayTarget.pullRequest,
        onSelect: () => paletteAction(openLatestCommit),
      ),
      tui.CommandPaletteItem(
        label: 'Back',
        description: 'Return to the previous repository/target.',
        shortcut: 'esc',
        group: 'Navigation',
        tags: const ['back', 'previous', 'history'],
        enabled: uiState.navigationHistory.isNotEmpty,
        onSelect: () => paletteAction(goBack),
      ),
      tui.CommandPaletteItem(
        label: 'Add comment',
        shortcut: 'a',
        group: 'Mutate',
        tags: const ['reply', 'discussion'],
        enabled: supportsIssueActions,
        onSelect: () => paletteAction(
          () => openActionPrompt(GithubActionPromptKind.addComment),
        ),
      ),
      tui.CommandPaletteItem(
        label: 'Toggle labels',
        shortcut: 'l',
        group: 'Mutate',
        tags: const ['label', 'metadata'],
        enabled: supportsIssueActions,
        onSelect: () => paletteAction(openSelectedRepositoryLabels),
      ),
      tui.CommandPaletteItem(
        label: 'Remove labels',
        shortcut: 'x',
        group: 'Mutate',
        tags: const ['label', 'metadata'],
        enabled: supportsIssueActions,
        onSelect: () => paletteAction(openSelectedRepositoryLabels),
      ),
      tui.CommandPaletteItem(
        label: 'Submit review',
        shortcut: 'V',
        group: 'Mutate',
        tags: const ['approve', 'request changes', 'review'],
        enabled: isPullRequest,
        onSelect: () => paletteAction(openSubmitReview),
      ),
      tui.CommandPaletteItem(
        label: 'Rerun failed jobs',
        shortcut: 'R',
        group: 'Actions',
        tags: const ['rerun', 'retry', 'ci'],
        enabled: isRun,
        onSelect: () => paletteAction(() => rerunWorkflowRun(failedOnly: true)),
      ),
      tui.CommandPaletteItem(
        label: 'View job logs',
        shortcut: 'l',
        group: 'Actions',
        tags: const ['logs', 'output', 'ci'],
        enabled: isRun,
        onSelect: () => paletteAction(openRunLogs),
      ),
      tui.CommandPaletteItem(
        label: 'Merge pull request',
        shortcut: 'm',
        group: 'Mutate',
        tags: const ['merge', 'auto-merge', 'squash', 'rebase'],
        enabled: isPullRequest,
        onSelect: () => paletteAction(openSelectedMergeInfo),
      ),
      tui.CommandPaletteItem(
        label: 'Toggle ready/draft',
        group: 'Mutate',
        tags: const ['draft', 'ready'],
        enabled: isPullRequest,
        onSelect: () => paletteAction(toggleSelectedPullRequestDraft),
      ),
      tui.CommandPaletteItem(
        label: 'Close pull request',
        group: 'Mutate',
        tags: const ['close', 'danger'],
        enabled: isPullRequest && !isClosed,
        onSelect: () => paletteAction(
          () => openActionPrompt(GithubActionPromptKind.closePullRequest),
        ),
      ),
      tui.CommandPaletteItem(
        label: 'Close issue',
        group: 'Mutate',
        tags: const ['close', 'danger'],
        enabled: isIssue && !isClosed,
        onSelect: () => paletteAction(
          () => openActionPrompt(GithubActionPromptKind.closeIssue),
        ),
      ),
      tui.CommandPaletteItem(
        label: 'Reopen issue',
        group: 'Mutate',
        tags: const ['reopen'],
        enabled: isIssue && isClosed,
        onSelect: () => paletteAction(
          () => openActionPrompt(GithubActionPromptKind.reopenIssue),
        ),
      ),
      tui.CommandPaletteItem(
        label: 'Reopen pull request',
        group: 'Mutate',
        tags: const ['reopen'],
        enabled: isPullRequest && isClosed,
        onSelect: () => paletteAction(
          () => openActionPrompt(GithubActionPromptKind.reopenPullRequest),
        ),
      ),
      tui.CommandPaletteItem(
        label: 'Quit',
        shortcut: 'q',
        group: 'Application',
        tags: const ['exit', 'close'],
        onSelect: () => paletteAction(tui.Cmd.quit),
      ),
    ];
  }
}
