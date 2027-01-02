import 'package:artisanal/git_diff.dart' as d;
import 'package:artisanal/style.dart' show HorizontalAlign, VerticalAlign;
import 'package:artisanal/tui.dart' as tui;
import 'package:artisanal_widgets/widgets.dart' as w;

import '../client/client.dart';
import '../models/action_prompt.dart';
import '../models/dashboard_data.dart';
import '../models/display_item.dart';
import '../state/notifiers.dart';
import '../ui/dashboard/detail_pane.dart';
import '../ui/dashboard/dialog_navigator.dart';
import '../ui/dashboard/footer.dart';
import '../ui/dialogs/commit_diff_page.dart';
import 'dashboard.dart';
import 'link_router.dart';
import 'persistence.dart';
import '../utils/pull_request_input.dart';
import 'action_coordinator.dart';
import 'command_items.dart';
import 'detail_loader.dart';
import 'diff_review_session.dart';
import 'layout_mode.dart';
import 'messages.dart';
import 'shortcuts.dart';
import 'theme.dart';
import 'ui_state.dart';

final class GithubPullRequestView extends w.StatefulWidget {
  GithubPullRequestView({
    required this.client,
    required this.target,
    this.keymapHub,
    this.keybindingOverrides,
    super.key,
  });

  final GithubDashboardClient client;
  final GithubPullRequestTarget target;

  /// Shared keymap hub (ancestor scope or runner-provided); see
  /// `GithubCliDashboard.keymapHub`.
  final tui.KeymapHub? keymapHub;

  /// User keybinding overrides by action id; see
  /// `GithubCliDashboard.keybindingOverrides`.
  final GithubKeybindingOverrides? keybindingOverrides;

  @override
  w.State<GithubPullRequestView> createState() => _GithubPullRequestViewState();
}

final class _GithubPullRequestViewState extends w.State<GithubPullRequestView> {
  late final tui.KeymapHub _hub;
  late final GithubKeybindingOverrides _keybindingOverrides;
  bool _appliedPrModal = false;
  bool _appliedPrDiffTab = false;
  final _dialogs = GithubDialogNavigator();
  final _scrollController = w.WidgetScrollController();

  late final GithubDataNotifier _data;
  late final GithubQueueNotifier _queue;
  late final GithubDetailNotifier _detail;
  late final GithubDashboardUiState _uiState;
  late final GithubDashboardDetailLoader _detailLoader;
  late final GithubDashboardActionCoordinator _actions;
  late final GithubDashboardCommandItems _commandItems;

  bool _pullRequestLoading = true;
  String? _pullRequestError;

  /// Mutable copy of [GithubPullRequestView.target] so N/B can walk to
  /// neighbouring PRs in the same repository.
  late GithubPullRequestTarget _target;

  @override
  tui.Cmd? didUpdateWidget(covariant GithubPullRequestView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.target.repository != widget.target.repository ||
        oldWidget.target.number != widget.target.number) {
      _target = widget.target;
    }
    return null;
  }

  tui.Cmd _navigatePr(int delta) {
    final number = _target.number + delta;
    if (number < 1) {
      _detail.applyNotice('No previous pull request.');
      return tui.Cmd.none();
    }
    _target = GithubPullRequestTarget(
      repository: _target.repository,
      number: number,
    );
    return _reload(clearDashboard: true);
  }

  final _diffReview = GithubDiffReviewSession();

  @override
  void initState() {
    super.initState();
    _hub =
        widget.keymapHub ??
        w.KeymapHubScope.maybeOf(context) ??
        tui.KeymapHub();
    _keybindingOverrides =
        widget.keybindingOverrides ?? GithubCliPersistence.loadKeybindings();
    _hub.push(
      tui.ShortcutSurface(
        id: 'github-pr',
        bindings: githubPullRequestShortcutBindings(_keybindingOverrides),
      ),
    );
    _hub.push(tui.ShortcutSurface(id: 'github-pr-diff'));
    _target = widget.target;
    _data = GithubDataNotifier()..setRepository(_target.repository);
    _queue = GithubQueueNotifier(tabIndex: 2);
    _detail = GithubDetailNotifier();
    _uiState = GithubDashboardUiState()
      ..layoutMode = GithubDashboardLayoutMode.focused;
    final saved = GithubCliPersistence.load();
    final savedTheme = saved?.themeIndex;
    if (savedTheme != null) {
      _uiState.themeIndex = savedTheme % githubDashboardThemes.length;
    }
    _uiState.savedSearches.addAll(saved?.savedSearches ?? const <String>[]);
    _uiState.onThemeIndexChanged = (index) => GithubCliPersistence.save(
      GithubCliSavedState(
        themeIndex: index,
        repository: _data.repository,
        owner: _data.owner,
        savedSearches: _uiState.savedSearches,
      ),
    );
    _uiState.onSavedSearchesChanged = () => GithubCliPersistence.save(
      GithubCliSavedState(
        themeIndex: _uiState.themeIndex,
        repository: _data.repository,
        owner: _data.owner,
        savedSearches: _uiState.savedSearches,
      ),
    );
    _detailLoader = GithubDashboardDetailLoader(
      client: () => widget.client,
      data: _data,
      queue: _queue,
      detail: _detail,
      detailScrollController: _scrollController,
      setLayoutMode: (_) => tui.Cmd.none(),
    );
    _actions = GithubDashboardActionCoordinator(
      client: () => widget.client,
      data: _data,
      queue: _queue,
      detail: _detail,
      loadDashboard: _reload,
    );
    _commandItems = GithubDashboardCommandItems(
      uiState: _uiState,
      queue: _queue,
      data: _data,
      paletteAction: _paletteAction,
      openRepositoryPrompt: () => tui.Cmd.none(),
      openRepositoryList: () => tui.Cmd.none(),
      loadDashboard: _reload,
      loadCurrentPage: ({required bool replace}) => tui.Cmd.none(),
      openSelectedUrl: _detailLoader.openSelectedUrl,
      toggleFocusedView: () => tui.Cmd.none(),
      cycleTheme: _cycleTheme,
      switchTab: _switchDetailShortcut,
      openSelectedDetail: () => tui.Cmd.none(),
      openSelectedComments: _detailLoader.openSelectedComments,
      openSelectedCommits: _detailLoader.openSelectedCommits,
      openSelectedReviewComments: _detailLoader.openSelectedReviewComments,
      openSelectedDiff: _detailLoader.openSelectedDiff,
      openSelectedMergeInfo: _detailLoader.openSelectedMergeInfo,
      openSelectedRunDetail: _detailLoader.openSelectedRunDetail,
      openSelectedRepositoryLabels: _detailLoader.openSelectedRepositoryLabels,
      openActionPrompt: _actions.openActionPrompt,
      openSubmitReview: _actions.openSubmitReview,
      rerunWorkflowRun: _actions.rerunWorkflowRun,
      openRunLogs: _actions.openRunLogs,
      openCreateIssue: _actions.openCreateIssue,
      openCreatePullRequest: _actions.openCreatePullRequest,
      openAssignees: _actions.openAssignees,
      openRepoBrowser: _actions.openRepoBrowser,
      openCodeSearch: _actions.openCodeSearch,
      openEditTitle: _actions.openEditTitle,
      openEditBody: _actions.openEditBody,
      openDashboard: _openDashboard,
      openDispatchWorkflow: _actions.openDispatchWorkflow,
      openReleases: _actions.openReleases,
      openLatestCommit: _actions.openLatestCommit,
      goBack: _goBack,
      toggleSelectedPullRequestDraft: _actions.toggleSelectedPullRequestDraft,
      openSearch: _detailLoader.openSearch,
    );
  }

  @override
  void dispose() {
    _hub.pop('github-pr-diff');
    _hub.pop('github-pr');
    _dialogs.dispose();
    _queue.dispose();
    _data.dispose();
    _detail.dispose();
    super.dispose();
  }

  @override
  tui.Cmd? handleInit() => _reload(notify: false);

  @override
  tui.Cmd? handleIntercept(tui.Msg msg) {
    // Tab cycles detail tabs. Intercept pre-order so the Navigator's
    // FocusScope Tab-recovery (post-order) cannot consume Tab to focus
    // the first focusable control instead. The modal/palette gates in
    // _handleKey return null there, letting dialogs keep Tab.
    if (msg is tui.KeyMsg &&
        msg.key.type == tui.KeyType.tab &&
        !_uiState.commandPaletteOpen) {
      return _handleKey(msg);
    }
    return null;
  }

  @override
  tui.Cmd? handleUpdate(tui.Msg msg) {
    if (msg is tui.KeymapSequencePrefixMsg ||
        msg is tui.KeymapSequenceCancelledMsg) {
      setState(() {});
    }
    final cmd = _handleUpdateInner(msg);
    _syncDialogs();
    return cmd;
  }

  /// Keeps PR hub surfaces in sync with modal/diff state (see the
  /// dashboard's `_syncKeymapSurfaces` for why this is imperative).
  void _syncKeymapSurfaces() {
    final modal = _prBlockingShortcuts;
    if (modal != _appliedPrModal) {
      _appliedPrModal = modal;
      _hub.replace(
        tui.ShortcutSurface(
          id: 'github-pr',
          bindings: modal
              ? const []
              : githubPullRequestShortcutBindings(_keybindingOverrides),
          sequenceTimeout: githubLeaderSequenceTimeout,
        ),
      );
    }
    final diffTab = _detailLoader.diffTabActive && !modal;
    if (diffTab != _appliedPrDiffTab) {
      _appliedPrDiffTab = diffTab;
      _hub.replace(
        tui.ShortcutSurface(
          id: 'github-pr-diff',
          bindings: diffTab
              ? githubDiffShortcutBindings(_keybindingOverrides)
              : const [],
        ),
      );
    }
  }

  void _syncDialogs() {
    _syncKeymapSurfaces();
    _dialogs.reconcile(
      githubDashboardDialogs(
        detail: _detail,
        data: _data,
        queue: _queue,
        detailLoader: _detailLoader,
        actions: _actions,
        includeRepositoryDialogs: false,
        helpRows: _scopedHelpRows(),
        savedSearches: _uiState.savedSearches,
        onSearchSubmitted: _uiState.recordSavedSearch,
        onOpenCommitDiff: _openCommitDiffPage,
        onSelectRepository: (_) => tui.Cmd.none(),
        onDialogsChanged: _syncDialogs,
      ),
      theme: _uiState.themeChoice.theme(),
    );
  }

  tui.Cmd? _handleUpdateInner(tui.Msg msg) {
    if (msg is tui.BatchMsg) {
      final cmds = <tui.Cmd>[];
      for (final m in msg.messages) {
        final c = _handleUpdateInner(m);
        if (c != null) cmds.add(c);
      }
      return cmds.isEmpty ? null : tui.ParallelCmd(cmds);
    }
    if (msg is tui.KeymapActionMsg) {
      return _dispatchPrAction(msg) ?? tui.Cmd.none();
    }
    if (msg is GithubPullRequestLoadedMsg) {
      final dashboard = _dashboardFor(msg.pullRequest);
      setState(() {
        _pullRequestLoading = false;
        _pullRequestError = null;
      });
      _data.applyLoaded(dashboard);
      _queue.batchApply(
        dashboard: () => dashboard,
        resetSelection: true,
        pageStatus: _data.pageStatusForTab(_queue.tabIndex),
      );
      return _detailLoader.openSelectedComments();
    }
    if (msg is GithubPullRequestFailedMsg) {
      setState(() {
        _pullRequestLoading = false;
        _pullRequestError = msg.message;
      });
      _data.applyError(msg.message);
      return null;
    }
    if (_detailLoader.handlesMessage(msg)) {
      return _detailLoader.handleMessage(msg);
    }
    if (_actions.handlesMessage(msg)) {
      return _actions.handleMessage(msg);
    }
    if (msg is GithubOpenedUrlMsg) return null;
    if (msg is! tui.KeyMsg) return null;
    return _handleKey(msg);
  }

  tui.Cmd? _handleKey(tui.KeyMsg msg) {
    final key = msg.key;
    // Help stays reachable while inline panes (comments/merge) are
    // open; true modals/inputs are covered by _prBlockingShortcuts.
    if (key.isChar('?') && !_prBlockingShortcuts) {
      return _detailLoader.openHelp();
    }
    if (_modalOpen) return null;
    if (msg.key.type == tui.KeyType.escape && _queue.isSearchActive) {
      _queue.clearSearch();
      return tui.Cmd.none();
    }
    if (key.isChar('/') && !key.shift) {
      return _detailLoader.openSearch();
    }
    if (_detailLoader.diffTabActive) {
      final command = _handleDiffKey(msg);
      if (command != null) return command;
    }
    if (msg.key.type == tui.KeyType.escape &&
        _uiState.navigationHistory.isNotEmpty) {
      return _goBack();
    }
    if (key.isChar('N')) return _navigatePr(1);
    if (key.isChar('B')) return _navigatePr(-1);
    if (key.isChar('E')) return _actions.openEditTitle();
    if (key.isChar('D')) return _openDashboard();
    if (key.isChar('g') || key.isChar('G')) {
      _scrollController.jumpTo(
        key.isChar('G') ? _scrollController.maxOffset : 0,
      );
      return tui.Cmd.none();
    }
    if (key.isChar('q')) return tui.Cmd.quit();
    if (key.isChar('r')) return _reload();
    if (key.isChar('o')) return _detailLoader.openSelectedUrl();
    if (key.isChar('p')) return _openCommandPalette();
    if (key.isChar('t')) return _cycleTheme();
    if (key.isChar('c')) return _detailLoader.openSelectedComments();
    if (key.isChar('v')) return _detailLoader.openSelectedReviewComments();
    if (key.isChar('V')) return _actions.openSubmitReview();
    if (key.isChar('d')) return _detailLoader.openSelectedDiff();
    if (key.isChar('m')) return _detailLoader.openSelectedMergeInfo();
    if (key.isChar('b') || key.isChar('l')) {
      return _detailLoader.openSelectedRepositoryLabels();
    }
    if (key.isChar('a')) {
      return _actions.openActionPrompt(GithubActionPromptKind.addComment);
    }
    if (key.isChar('x')) {
      return _actions.openActionPrompt(GithubActionPromptKind.removeLabels);
    }
    if (key.type == tui.KeyType.tab && key.shift) {
      return _cycleDetailTab(-1);
    }
    if (key.type == tui.KeyType.tab || key.type == tui.KeyType.right) {
      return _cycleDetailTab(1);
    }
    if (key.type == tui.KeyType.left) {
      return _cycleDetailTab(-1);
    }
    if (key.isChar('j') || key.type == tui.KeyType.down) {
      return _scrollDetailBy(1);
    }
    if (key.isChar('k') || key.type == tui.KeyType.up) {
      return _scrollDetailBy(-1);
    }
    if (key.type == tui.KeyType.pageDown ||
        key.isChar('d', requireNoModifiers: false) && key.ctrl) {
      return _scrollDetailBy(_pageStep);
    }
    if (key.type == tui.KeyType.pageUp ||
        key.isChar('u', requireNoModifiers: false) && key.ctrl) {
      return _scrollDetailBy(-_pageStep);
    }
    return null;
  }

  tui.Cmd _toggleDiffRange() {
    setState(() {
      _diffReview.ensureSelection();
      _diffReview.controller.update(const d.DiffReviewToggleRangeMsg());
    });
    return tui.Cmd.none();
  }

  tui.Cmd _cycleDiffLayout() {
    setState(() {
      final modes = w.DiffViewMode.values;
      _uiState.diffViewMode =
          modes[(_uiState.diffViewMode.index + 1) % modes.length];
    });
    return tui.Cmd.none();
  }

  /// Scoped help rows for the current context (PR catalog + diff
  /// surface while the diff tab is active).
  List<(String key, String description)> _scopedHelpRows() =>
      // Diff group first (contextual), then the PR base bindings.
      githubHelpRowsFromBindings([
        if (_detailLoader.diffTabActive)
          ...githubDiffShortcutBindings(_keybindingOverrides),
        ...githubPullRequestShortcutBindings(_keybindingOverrides),
      ])..addAll(githubUnboundHelpRows);

  /// Hub action dispatch for the PR view, mirroring [_handleKey].
  /// True modal/input states for hub binding purposes (the comments
  /// and merge panes are views, not modals: their keys dispatch
  /// normally; see [_modalOpen] for the stricter raw-key gate).
  bool get _prBlockingShortcuts =>
      _uiState.commandPaletteOpen ||
      _detail.repoPromptOpen ||
      _detail.searchOpen ||
      _detail.helpOpen ||
      _detail.submitReviewItem != null ||
      _detail.assigneesItem != null ||
      _detail.repoBrowserOpen ||
      _detail.codeSearchOpen ||
      _detail.actionPrompt != null ||
      _detail.repositoryLabelsItem != null ||
      _detail.createPrOpen ||
      _detail.commitDetailOpen ||
      _detail.dispatchOpen ||
      _detail.runLogsOpen ||
      _detail.releasesOpen;

  tui.Cmd? _dispatchPrAction(tui.KeymapActionMsg msg) {
    if (_prBlockingShortcuts) return null;
    if (msg.id.startsWith('diff')) return _handleDiffAction(msg.id);
    return switch (msg.id) {
      'quit' => tui.Cmd.quit(),
      'refresh' => _reload(),
      'openBrowser' => _detailLoader.openSelectedUrl(),
      'commandPalette' => _openCommandPalette(),
      'cycleTheme' => _cycleTheme(),
      'viewComments' => _detailLoader.openSelectedComments(),
      'viewReviewComments' => _detailLoader.openSelectedReviewComments(),
      'submitReview' => _actions.openSubmitReview(),
      'viewDiff' => _detailLoader.openSelectedDiff(),
      'viewMergeInfo' => _detailLoader.openSelectedMergeInfo(),
      'addComment' => _actions.openActionPrompt(
        GithubActionPromptKind.addComment,
      ),
      'addLabels' => _detailLoader.openSelectedRepositoryLabels(),
      'removeLabels' => _actions.openActionPrompt(
        GithubActionPromptKind.removeLabels,
      ),
      'search' => _detailLoader.openSearch(),
      'help' => _detailLoader.openHelp(),
      'editTitle' => _actions.openEditTitle(),
      'nextPr' => _navigatePr(1),
      'previousPr' => _navigatePr(-1),
      'openDashboard' => _openDashboard(),
      'closeItem' => _actions.openActionPrompt(
        GithubActionPromptKind.closePullRequest,
      ),
      'mergeItem' => _detailLoader.openSelectedMergeInfo(),
      'goToTop' => _scrollToEdge(false),
      'goToBottom' => _scrollToEdge(true),
      'nextItem' => _scrollDetailBy(1),
      'previousItem' => _scrollDetailBy(-1),
      'nextPage' => _scrollDetailBy(_pageStep),
      'previousPage' => _scrollDetailBy(-_pageStep),
      'nextTab' => _cycleDetailTab(1),
      'previousTab' => _cycleDetailTab(-1),
      _ => null,
    };
  }

  tui.Cmd _scrollToEdge(bool toBottom) {
    _scrollController.jumpTo(toBottom ? _scrollController.maxOffset : 0);
    return tui.Cmd.none();
  }

  tui.Cmd? _handleDiffAction(String id) {
    return switch (id) {
      'diffToggleFiles' => _togglePrDiffFiles(),
      'diffResolveThread' => _togglePrDiffThread(),
      'diffAddComment' => _openDiffCommentPrompt(),
      'diffToggleRange' => _toggleDiffRange(),
      'diffCycleLayout' => _cycleDiffLayout(),
      'diffNextFile' => _moveDiffFile(1),
      'diffPrevFile' => _moveDiffFile(-1),
      'diffNextLine' => _moveDiffAnchor(1),
      'diffPrevLine' => _moveDiffAnchor(-1),
      'diffPageDown' => _scrollDiffViewport(_pageStep),
      'diffPageUp' => _scrollDiffViewport(-_pageStep),
      'diffNextDetailTab' => _cycleDetailTab(1),
      'diffPrevDetailTab' => _cycleDetailTab(-1),
      'diffSelectLeft' => _selectDiffSide(w.DiffCommentSide.left),
      'diffSelectRight' => _selectDiffSide(w.DiffCommentSide.right),
      _ => null,
    };
  }

  tui.Cmd _togglePrDiffFiles() {
    setState(() => _uiState.showDiffFiles = !_uiState.showDiffFiles);
    return tui.Cmd.none();
  }

  tui.Cmd _togglePrDiffThread() {
    final rootId = _diffReview.threadRootAtAnchor();
    if (rootId == null) {
      _detail.applyNotice('No review thread at this line.');
      return tui.Cmd.none();
    }
    return _detailLoader.toggleReviewThreadResolved(rootId);
  }

  tui.Cmd? _handleDiffKey(tui.KeyMsg msg) {
    final key = msg.key;
    if (key.isChar('F')) {
      setState(() => _uiState.showDiffFiles = !_uiState.showDiffFiles);
      return tui.Cmd.none();
    }
    if (key.isChar('X')) {
      final rootId = _diffReview.threadRootAtAnchor();
      if (rootId == null) {
        _detail.applyNotice('No review thread at this line.');
        return tui.Cmd.none();
      }
      return _detailLoader.toggleReviewThreadResolved(rootId);
    }
    if (key.isChar('a') || key.type == tui.KeyType.enter) {
      return _openDiffCommentPrompt();
    }
    if (key.isChar('v')) return _toggleDiffRange();
    if (key.isChar('s')) return _cycleDiffLayout();
    if (key.isChar(']')) {
      return _moveDiffFile(1);
    }
    if (key.isChar('[')) {
      return _moveDiffFile(-1);
    }
    if (key.isChar('j') || key.type == tui.KeyType.down) {
      return _moveDiffAnchor(1);
    }
    if (key.isChar('k') || key.type == tui.KeyType.up) {
      return _moveDiffAnchor(-1);
    }
    if (key.type == tui.KeyType.pageDown ||
        key.isChar('d', requireNoModifiers: false) && key.ctrl) {
      return _scrollDiffViewport(_pageStep);
    }
    if (key.type == tui.KeyType.pageUp ||
        key.isChar('u', requireNoModifiers: false) && key.ctrl) {
      return _scrollDiffViewport(-_pageStep);
    }
    if (key.isChar('h')) {
      return _selectDiffSide(w.DiffCommentSide.left);
    }
    if (key.isChar('l')) {
      return _selectDiffSide(w.DiffCommentSide.right);
    }
    if (key.type == tui.KeyType.escape &&
        _diffReview.controller.model.rangeStart != null) {
      setState(
        () => _diffReview.controller.update(const d.DiffReviewClearRangeMsg()),
      );
      return tui.Cmd.none();
    }
    return null;
  }

  tui.Cmd _reload({bool clearDashboard = false, bool notify = true}) {
    void apply() {
      _pullRequestLoading = true;
      _pullRequestError = null;
      _data.setRepository(_target.repository);
      _data.startLoading(clearDashboard: true);
      _queue.batchApply(
        dashboard: () => null,
        resetSelection: true,
        pageStatus: _data.pageStatusForTab(_queue.tabIndex),
      );
      _detail.closeAllInlineDetails();
      _diffReview.reset();
      _uiState.diffViewMode = w.DiffViewMode.unified;
      _uiState.commandPaletteOpen = false;
      _scrollController.jumpTo(0);
    }

    if (notify) {
      setState(apply);
    } else {
      apply();
    }
    return _loadPullRequest();
  }

  tui.Cmd _loadPullRequest() {
    return tui.Cmd(() async {
      try {
        return GithubPullRequestLoadedMsg(
          await widget.client.loadPullRequest(
            repository: _target.repository,
            number: _target.number,
          ),
        );
      } catch (error) {
        return GithubPullRequestFailedMsg(error.toString());
      }
    });
  }

  tui.Cmd? _changeDetailTab(int index) => _detailLoader.changeDetailTab(index);

  tui.Cmd _openDiffCommentPrompt() {
    final target = _currentDiffCommentTarget();
    return _actions.openDiffCommentPrompt(target);
  }

  GithubDiffCommentTarget? _currentDiffCommentTarget() {
    if (_detail.diff.trim().isEmpty) return null;
    return _diffReview.commentTarget;
  }

  tui.Cmd _moveDiffAnchor(int delta) {
    _diffReview.move(delta);
    return tui.Cmd.none();
  }

  tui.Cmd _selectDiffSide(w.DiffCommentSide side) {
    _diffReview.ensureSelection();
    _diffReview.controller.update(d.DiffReviewSideMsg(side));
    _diffReview.controller.revealSelection();
    return tui.Cmd.none();
  }

  tui.Cmd? _selectDiffFile(int index) {
    setState(() {
      if (_detail.selectDiffFile(index)) {
        _diffReview.reset();
      }
    });
    return tui.Cmd.none();
  }

  tui.Cmd _moveDiffFile(int delta) {
    setState(() {
      if (_detail.moveDiffFile(delta)) {
        _diffReview.reset();
      }
    });
    return tui.Cmd.none();
  }

  tui.Cmd _scrollDiffViewport(int delta) {
    _diffReview.scrollBy(delta);
    return tui.Cmd.none();
  }

  bool get _modalOpen =>
      _detail.detailItem != null ||
      _detail.mergeInfoItem != null ||
      _detail.repositoryLabelsItem != null ||
      _detail.actionPrompt != null ||
      _detail.submitReviewItem != null ||
      _detail.assigneesItem != null ||
      _detail.repoBrowserOpen ||
      _detail.codeSearchOpen ||
      _detail.helpOpen ||
      _detail.repoPromptOpen;

  int get _pageStep {
    final extent = _detailLoader.diffTabActive
        ? _diffReview.controller.scrollController.viewportExtent
        : _scrollController.viewportExtent;
    return extent <= 2 ? 1 : extent - 2;
  }

  tui.Cmd _scrollDetailBy(int delta) {
    _scrollController.scrollBy(delta);
    return tui.Cmd.none();
  }

  tui.Cmd _cycleDetailTab(int delta) {
    final item = _queue.selectedItem;
    if (item == null) return tui.Cmd.none();
    const count = 4;
    final next = (_activeDetailTabIndex(item) + delta) % count;
    return _changeDetailTab(next < 0 ? next + count : next) ?? tui.Cmd.none();
  }

  int _activeDetailTabIndex(GithubDisplayItem item) {
    if (_sameItem(item, _detail.commitsItem)) return 1;
    if (_sameItem(item, _detail.diffItem)) return 2;
    if (_sameItem(item, _detail.reviewCommentsItem)) return 3;
    return 0;
  }

  bool _sameItem(GithubDisplayItem item, GithubDisplayItem? detail) {
    return detail != null &&
        detail.target == item.target &&
        detail.number == item.number;
  }

  tui.Cmd _switchDetailShortcut(int index) {
    return switch (index) {
      1 => _detailLoader.openSelectedCommits(),
      2 => _detailLoader.openSelectedDiff(),
      3 => _detailLoader.openSelectedReviewComments(),
      _ => tui.Cmd.none(),
    };
  }

  tui.Cmd _cycleTheme() {
    setState(() {
      _uiState.themeIndex =
          (_uiState.themeIndex + 1) % githubDashboardThemes.length;
    });
    _uiState.onThemeIndexChanged?.call(_uiState.themeIndex);
    _detail.applyNotice('Theme: ${_uiState.themeChoice.label}');
    return tui.Cmd.none();
  }

  /// Contextual markdown link handling (see dashboard equivalent).
  tui.Cmd? _handleMarkdownLink(String url) {
    final dest = resolveGithubLink(url);
    return switch (dest) {
      GithubIssueLinkDestination(
        :final repository,
        :final number,
        :final isPullRequest,
      ) =>
        isPullRequest
            ? _openLinkedPr(repository, number)
            : _openDashboard(repository: repository, number: number),
      GithubCommitLinkDestination(:final repository, :final sha) =>
        _actions.openCommitSha(repository: repository, sha: sha),
      GithubFileLinkDestination() => _actions.openRepoFileDestination(dest),
      GithubExternalLinkDestination(:final url) => _detailLoader.openUrl(url),
    };
  }

  tui.Cmd _openLinkedPr(String repository, int number) {
    if (_target.repository == repository && _target.number == number) {
      return tui.Cmd.none();
    }
    _uiState.navigationHistory.add(
      GithubNavigationHistoryEntry(
        repository: _target.repository,
        tabIndex: 2,
        number: _target.number,
      ),
    );
    _target = GithubPullRequestTarget(repository: repository, number: number);
    return _reload(clearDashboard: true);
  }

  tui.Cmd _goBack() {
    if (_uiState.navigationHistory.isEmpty) return tui.Cmd.none();
    final entry = _uiState.navigationHistory.removeLast();
    final repository = entry.repository;
    final number = entry.number;
    if (repository == null || number == null) return tui.Cmd.none();
    _target = GithubPullRequestTarget(repository: repository, number: number);
    return _reload(clearDashboard: true);
  }

  void _openCommitDiffPage(GithubCommitFile file) {
    final detail = _detail.commitDetail;
    if (detail == null) return;
    final index = detail.files.indexOf(file);
    _dialogs.pushPage(
      GithubCommitDiffPage(
        detail: detail,
        initialFileIndex: index < 0 ? 0 : index,
      ),
    );
  }

  tui.Cmd _openDashboard({String? repository, int? number}) {
    _dialogs.pushPage(
      GithubCliDashboard(
        client: widget.client,
        repository: repository ?? _target.repository,
        initialRoute: number == null ? null : '/issues/$number/comments',
        onQuitRequested: () {
          _dialogs.popTop();
          return tui.Cmd.none();
        },
      ),
    );
    return tui.Cmd.none();
  }

  tui.Cmd _openCommandPalette() {
    setState(() => _uiState.commandPaletteOpen = true);
    return tui.Cmd.none();
  }

  tui.Cmd _closeCommandPalette() {
    setState(() => _uiState.commandPaletteOpen = false);
    return tui.Cmd.none();
  }

  tui.Cmd? _paletteAction(tui.Cmd? Function() action) {
    setState(() => _uiState.commandPaletteOpen = false);
    return action();
  }

  @override
  w.Widget build(w.BuildContext context) {
    final themeChoice = _uiState.themeChoice;
    return w.KeymapHubScope(
      hub: _hub,
      helpActionId: null,
      includeReachableInHelp: true,
      child: w.ThemeScope(
        theme: themeChoice.theme(),
        child: w.Navigator(
          key: const w.ValueKey('github-pr-navigator'),
          popBehavior: const w.PopBehavior(escapeEnabled: false),
          initialRoute: '/',
          routes: {
            '/': (ctx) {
              _dialogs.attach(w.Navigator.of(ctx));
              return w.CommandPalette(
                open: _uiState.commandPaletteOpen,
                title: 'GitHub command center',
                hint: 'comments, review, diff, actions...',
                width: 72,
                maxHeight: 24,
                items: _uiState.commandPaletteOpen
                    ? _commandItems.build()
                    : const <tui.CommandPaletteItem>[],
                onDismiss: _closeCommandPalette,
                child: w.Builder(
                  builder: (context) {
                    final theme = w.ThemeScope.of(context);
                    final size =
                        w.MediaQuery.maybeOf(context)?.size ??
                        const w.Size(100, 30);
                    final width = size.width.toInt().clamp(60, 240);
                    final height = size.height.toInt().clamp(18, 80);
                    return w.Container(
                      padding: const w.EdgeInsets.all(1),
                      color: theme.background,
                      child: w.Column(
                        crossAxisAlignment: w.CrossAxisAlignment.stretch,
                        children: [
                          w.Expanded(
                            child: _body(
                              theme,
                              width: width - 2,
                              height: height - 4,
                            ),
                          ),
                          w.Divider(
                            width: width - 2,
                            style: theme.bodySmall.copy()
                              ..foreground(theme.border),
                          ),
                          _footer(theme, themeChoice.label),
                        ],
                      ),
                    );
                  },
                ),
              );
            },
          },
        ),
      ),
    );
  }

  w.Widget _body(w.Theme theme, {required int width, required int height}) {
    return w.ListenableBuilder(
      listenable: w.Listenable.merge([_data, _queue, _detail]),
      builder: (context, _) {
        final dashboard = _data.dashboard;
        final item = _queue.selectedItem;
        if (dashboard == null || item == null) {
          if (_pullRequestError != null) {
            return _centerText(theme, _pullRequestError!, error: true);
          }
          return _centerText(
            theme,
            _pullRequestLoading
                ? 'Loading ${_target.repository} PR #${_target.number}...'
                : 'No pull request loaded.',
          );
        }

        return githubDetailPane(
          theme: theme,
          dashboard: dashboard,
          selectedItem: item,
          navigating: false,
          controller: _scrollController,
          commentsItem: _detail.commentsItem,
          comments: _detail.comments,
          commentsLoading: _detail.commentsLoading,
          commentsError: _detail.commentsError,
          commitsItem: _detail.commitsItem,
          commits: _detail.commits,
          commitsLoading: _detail.commitsLoading,
          commitsError: _detail.commitsError,
          reviewCommentsItem: _detail.reviewCommentsItem,
          reviewComments: _detail.reviewComments,
          reviewCommentsLoading: _detail.reviewCommentsLoading,
          reviewCommentsError: _detail.reviewCommentsError,
          reviewThreadStates: _detail.reviewThreadStates,
          diffItem: _detail.diffItem,
          diff: _detail.diff,
          diffFiles: _detail.diffFiles,
          diffFileIndex: _detail.diffFileIndex,
          diffLoading: _detail.diffLoading,
          diffError: _detail.diffError,
          onCommitTap: _actions.openCommitDetail,
          onMarkdownLinkTap: _handleMarkdownLink,
          onCommentThumbTap: _actions.toggleCommentReaction,
          diffReviewComments: _detail.diffReviewComments,
          diffViewMode: _uiState.diffViewMode,
          showDiffFiles: _uiState.showDiffFiles,
          diffReviewSession: _diffReview,
          onDiffFileSelected: _selectDiffFile,
          mergeInfoItem: null,
          mergeInfo: null,
          mergeInfoLoading: _detail.mergeInfoLoading,
          mergeInfoError: _detail.mergeInfoError,
          repositoryLabelsItem: null,
          repositoryLabels: const <GithubRepositoryLabel>[],
          repositoryLabelsLoading: _detail.repositoryLabelsLoading,
          repositoryLabelsError: _detail.repositoryLabelsError,
          runDetailItem: null,
          runDetail: null,
          runDetailLoading: false,
          runDetailError: null,
          onTabChanged: _changeDetailTab,
          height: height,
          width: width,
        );
      },
    );
  }

  GithubDashboardData _dashboardFor(GithubPullRequestItem pullRequest) {
    return GithubDashboardData(
      repository: GithubRepositorySummary(
        nameWithOwner: _target.repository,
        description: '',
        url: 'https://github.com/${_target.repository}',
        defaultBranch: '',
        stars: 0,
        forks: 0,
        isPrivate: false,
        viewerPermission: '',
        primaryLanguage: '',
        latestRelease: '',
      ),
      issues: const <GithubIssueItem>[],
      pullRequests: [pullRequest],
      loadedAt: DateTime.now(),
    );
  }

  w.Widget _centerText(w.Theme theme, String text, {bool error = false}) {
    return w.Container(
      align: HorizontalAlign.center,
      verticalAlign: VerticalAlign.center,
      child: w.Text(
        text,
        style: theme.bodyMedium.copy()
          ..foreground(error ? theme.error : theme.muted),
        softWrap: true,
        maxWidth: 100,
      ),
    );
  }

  w.Widget _footer(w.Theme theme, String themeName) {
    final noticeStyle = theme.bodySmall.copy()..foreground(theme.muted);

    return w.ListenableBuilder(
      listenable: _detail,
      builder: (context, _) {
        final diffActive = _detailLoader.diffTabActive;
        return githubKeyHintBar(
          theme,
          noticeStyle: noticeStyle,
          notice: _detail.notice,
          hints: [
            if (_hub.pendingPrefixLabel.isNotEmpty)
              (_hub.pendingPrefixLabel, '…', null),
            ('↑↓/j/k', 'scroll', null),
            ('tab/←→', 'tabs', () => _cycleDetailTab(1)),
            if (diffActive)
              ('c', 'conversation', _detailLoader.openSelectedComments),
            if (!diffActive)
              (
                'c/v/d',
                'conversation/reviews/diff',
                _detailLoader.openSelectedComments,
              ),
            if (diffActive) ('enter/a', 'comment', _openDiffCommentPrompt),
            if (diffActive) ('v', 'range', _toggleDiffRange),
            if (diffActive) ('s', 'layout', _cycleDiffLayout),
            ('m/l/x', 'merge/labels', _detailLoader.openSelectedMergeInfo),
            (
              githubKeyLabel(_keybindingOverrides, 'openBrowser', 'o'),
              'open',
              _detailLoader.openSelectedUrl,
            ),
            (
              githubKeyLabel(_keybindingOverrides, 'commandPalette', 'p'),
              'palette',
              _openCommandPalette,
            ),
            (
              githubKeyLabel(_keybindingOverrides, 'refresh', 'r'),
              'refresh',
              () => _reload(),
            ),
            (
              githubKeyLabel(_keybindingOverrides, 'help', '?'),
              'help',
              _detailLoader.openHelp,
            ),
            (
              githubKeyLabel(_keybindingOverrides, 'quit', 'q'),
              'quit',
              () => tui.Cmd.quit(),
            ),
            ('N/B', 'next/prev PR', () => _navigatePr(1)),
            (
              githubKeyLabel(_keybindingOverrides, 'cycleTheme', 't'),
              themeName,
              _cycleTheme,
            ),
          ],
        );
      },
    );
  }
}
