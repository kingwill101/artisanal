import 'dart:async';

import 'package:artisanal/git_diff.dart' as d;
import 'package:artisanal/tui.dart' as tui;
import 'package:artisanal_widgets/widgets.dart' as w;

import '../client/client.dart';
import '../models/action_prompt.dart';
import '../models/dashboard_data.dart';
import '../models/display_item.dart';
import '../state/notifiers.dart';
import '../ui/dashboard/dialog_navigator.dart';
import '../ui/dashboard/footer.dart' show GithubFooterActions;
import '../ui/dialogs/commit_diff_page.dart';
import 'link_router.dart';
import 'persistence.dart';
import 'command_items.dart';
import 'dashboard_content.dart';
import 'data_coordinator.dart';
import 'detail_coordinator.dart';
import 'diff_review_session.dart';
import 'layout_mode.dart';
import 'messages.dart';
import 'navigation_coordinator.dart';
import 'shortcut.dart';
import 'shortcuts.dart';
import 'theme.dart';
import 'ui_state.dart';

/// Navigator route name per dashboard tab index.
const _tabRouteNames = <String>[
  '/overview',
  '/issues',
  '/pulls',
  '/actions',
  '/inbox',
];

String _routeForTab(int tabIndex) =>
    _tabRouteNames[tabIndex.clamp(0, _tabRouteNames.length - 1)];

/// Arguments carried by item routes (`/pulls/9/comments`): the tab,
/// item number, and whether the conversation pane should open.
final class _GithubItemRouteArgs {
  const _GithubItemRouteArgs({
    required this.tabIndex,
    required this.number,
    required this.openComments,
  });

  final int tabIndex;
  final int number;
  final bool openComments;

  String get routeName =>
      '${_routeForTab(tabIndex)}/$number${openComments ? '/comments' : ''}';
}

/// Keeps queue tab state and the Navigator route stack in sync:
/// tab switches push/pop routes; route pops (Escape) switch tabs back.
final class _DashboardRouteObserver extends w.NavigatorObserver {
  _DashboardRouteObserver(this._state);

  final _GithubCliDashboardState _state;

  @override
  void didPush(w.Route<dynamic> route, w.Route<dynamic>? previousRoute) =>
      _state._onRouteStackChanged();

  @override
  void didPop(w.Route<dynamic> route, w.Route<dynamic>? previousRoute) {
    _state._onItemRoutePopped(route);
    _state._onRouteStackChanged();
  }

  @override
  void didRemove(w.Route<dynamic> route, w.Route<dynamic>? previousRoute) =>
      _state._onRouteStackChanged();

  @override
  void didReplace({w.Route<dynamic>? newRoute, w.Route<dynamic>? oldRoute}) =>
      _state._onRouteStackChanged();
}

final class GithubCliDashboard extends w.StatefulWidget {
  GithubCliDashboard({
    required this.client,
    this.repository,
    this.owner,
    this.limit = 20,
    this.initialRoute,
    this.onQuitRequested,
    this.keymapHub,
    this.keybindingOverrides,
    this.initialSnapshot,
    super.key,
  });

  final GithubDashboardClient client;
  final String? repository;
  final String? owner;
  final int limit;

  /// When set (dashboard pushed as a page from the PR view), quit pops
  /// back to the caller instead of exiting the program.
  final tui.Cmd? Function()? onQuitRequested;

  /// Deep-link route such as `/pulls/9/comments`; also the Navigator's
  /// initial route. Tab routes are `/overview`, `/issues`, `/pulls`,
  /// `/actions`, `/inbox`, optionally followed by `/{number}` and
  /// `/comments`.
  final String? initialRoute;

  /// Shared keymap hub (also installed as the program interceptor by
  /// the runner). When null, the dashboard creates its own hub for
  /// surface registration/help scoping; raw keys still dispatch
  /// directly (embedded/test contexts without an interceptor).
  final tui.KeymapHub? keymapHub;

  /// User keybinding overrides by action id; when null, loaded from
  /// `keybinds.json` via persistence ({} on web/tests).
  final GithubKeybindingOverrides? keybindingOverrides;

  /// Pre-applied snapshot painted before the first network load
  /// finishes (stale-while-revalidate). When null, the persisted
  /// snapshot for the current target is used when available.
  final GithubDashboardData? initialSnapshot;

  @override
  w.State<GithubCliDashboard> createState() => _GithubCliDashboardState();
}

final class _GithubCliDashboardState extends w.State<GithubCliDashboard> {
  late final GithubQueueNotifier _queue;
  late final GithubDataNotifier _data;
  late final GithubDetailNotifier _detail;
  late final GithubDashboardUiState _uiState;
  late final tui.KeymapHub _hub;
  late final GithubKeybindingOverrides _keybindingOverrides;
  bool _appliedModalBlocking = false;
  bool _appliedFocused = false;
  bool _appliedRunTab = false;
  bool _appliedDiffTab = false;

  late final GithubDashboardDataCoordinator _dataCoordinator;
  late final GithubDashboardDetailLoader _detailLoader;
  late final GithubDashboardActionCoordinator _actions;
  late final GithubDashboardNavigationCoordinator _navigation;
  late final GithubDashboardCommandItems _commandItems;

  final _dialogs = GithubDialogNavigator();
  late final _DashboardRouteObserver _routeObserver = _DashboardRouteObserver(
    this,
  );
  late final int _initialTabIndex;
  bool _syncingRouteTab = false;
  bool _pendingTabLoad = false;
  final _detailScrollController = w.WidgetScrollController();
  final _queueScrollController = w.WidgetScrollController();
  final _diffReview = GithubDiffReviewSession();
  final _queueScrollEvents = StreamController<tui.Msg>();
  final _inboxPollEvents = StreamController<tui.Msg>();
  Timer? _inboxPollTimer;

  bool get _atQueueEnd =>
      _queueScrollController.maxOffset > 0 &&
      _queueScrollController.offset >= _queueScrollController.maxOffset;

  void _onQueueScroll() {
    if (_atQueueEnd) {
      _queueScrollEvents.add(const GithubQueueEndReachedMsg());
    }
  }

  @override
  void initState() {
    super.initState();
    _hub = widget.keymapHub ?? tui.KeymapHub();
    _keybindingOverrides =
        widget.keybindingOverrides ?? GithubCliPersistence.loadKeybindings();
    _hub.push(
      tui.ShortcutSurface(
        id: 'github-dashboard',
        bindings: githubDashboardBindings(_keybindingOverrides),
      ),
    );
    _hub.push(tui.ShortcutSurface(id: 'github-focused'));
    _hub.push(tui.ShortcutSurface(id: 'github-run'));
    _hub.push(tui.ShortcutSurface(id: 'github-diff'));
    _queueScrollController.addListener(_onQueueScroll);
    _inboxPollTimer = Timer.periodic(githubInboxPollInterval, (_) {
      if (mounted && !_data.loading) {
        _inboxPollEvents.add(const GithubInboxBadgePollMsg());
      }
    });
    final saved = GithubCliPersistence.load();
    _uiState = GithubDashboardUiState();
    if (saved?.themeIndex != null) {
      _uiState.themeIndex = saved!.themeIndex! % githubDashboardThemes.length;
    }
    _uiState.onThemeIndexChanged = (index) => GithubCliPersistence.save(
      GithubCliSavedState(
        themeIndex: index,
        repository: _data.repository,
        owner: _data.owner,
        savedSearches: _uiState.savedSearches,
      ),
    );
    _uiState.savedSearches.addAll(saved?.savedSearches ?? const <String>[]);
    _uiState.onSavedSearchesChanged = () => GithubCliPersistence.save(
      GithubCliSavedState(
        themeIndex: _uiState.themeIndex,
        repository: _data.repository,
        owner: _data.owner,
        savedSearches: _uiState.savedSearches,
      ),
    );
    _data = GithubDataNotifier()
      ..setTarget(
        repository:
            widget.repository ??
            (widget.owner == null ? saved?.repository : null),
        owner:
            widget.owner ?? (widget.repository == null ? saved?.owner : null),
      );
    _lastTarget = (repository: _data.repository, owner: _data.owner);
    // Stale-while-revalidate: paint the last snapshot for this
    // target immediately; the parallel dashboard/page loads replace
    // it with fresh data moments later.
    final snapshotTarget = _data.effectiveRepository ?? _data.owner;
    final snapshot =
        widget.initialSnapshot ??
        (snapshotTarget == null
            ? null
            : GithubCliPersistence.loadSnapshot(targetKey: snapshotTarget));
    if (snapshot != null) _data.applyLoaded(snapshot);
    // Assign after the initial setTarget so merely launching the
    // dashboard does not rewrite the saved state.
    _data.onTargetChanged = (repository, owner) {
      GithubCliPersistence.save(
        GithubCliSavedState(
          themeIndex: _uiState.themeIndex,
          repository: repository,
          owner: owner,
          savedSearches: _uiState.savedSearches,
        ),
      );
      final previous = _lastTarget;
      if (!_restoringHistory &&
          previous != null &&
          (previous.repository != repository || previous.owner != owner)) {
        _uiState.navigationHistory.add(
          GithubNavigationHistoryEntry(
            repository: previous.repository,
            owner: previous.owner,
            tabIndex: _queue.tabIndex,
            number: _queue.selectedItem?.number,
          ),
        );
        if (_uiState.navigationHistory.length > 25) {
          _uiState.navigationHistory.removeAt(0);
        }
      }
      _lastTarget = (repository: repository, owner: owner);
    };
    _initialTabIndex = widget.owner == null ? 2 : 0;
    _queue = GithubQueueNotifier(tabIndex: _initialTabIndex);
    _detail = GithubDetailNotifier();

    _dataCoordinator = GithubDashboardDataCoordinator(
      client: () => widget.client,
      limit: () => widget.limit,
      data: _data,
      queue: _queue,
      detail: _detail,
      resetScroll: () => _navigation.resetScroll(),
      keepSelectionVisible: () => _navigation.keepSelectionVisible(),
    );
    _detailLoader = GithubDashboardDetailLoader(
      client: () => widget.client,
      data: _data,
      queue: _queue,
      detail: _detail,
      detailScrollController: _detailScrollController,
      setLayoutMode: (mode) => _navigation.setLayoutMode(mode),
      onItemRoutePush:
          ({
            required tabIndex,
            required number,
            required openComments,
            required prevTabIndex,
            required prevNumber,
          }) => _pushItemRoute(
            args: _GithubItemRouteArgs(
              tabIndex: tabIndex,
              number: number,
              openComments: openComments,
            ),
            prevTabIndex: prevTabIndex,
            prevNumber: prevNumber,
          ),
    );
    _actions = GithubDashboardActionCoordinator(
      client: () => widget.client,
      data: _data,
      queue: _queue,
      detail: _detail,
      loadDashboard: ({bool clearDashboard = false}) =>
          _dataCoordinator.loadDashboard(clearDashboard: clearDashboard),
    );
    _navigation = GithubDashboardNavigationCoordinator(
      uiState: _uiState,
      queue: _queue,
      data: _data,
      detail: _detail,
      detailScrollController: _detailScrollController,
      queueScrollController: _queueScrollController,
      setState: (fn) => setState(fn),
      loadCurrentPage: ({required bool replace}) =>
          _dataCoordinator.loadCurrentPage(replace: replace),
      changeDetailTab: _detailLoader.changeDetailTab,
    );
    _commandItems = GithubDashboardCommandItems(
      uiState: _uiState,
      queue: _queue,
      data: _data,
      paletteAction: _navigation.paletteAction,
      openRepositoryPrompt: _actions.openRepositoryPrompt,
      openRepositoryList: _actions.openRepositoryList,
      loadDashboard: _dataCoordinator.loadDashboard,
      loadCurrentPage: _dataCoordinator.loadCurrentPage,
      openSelectedUrl: _detailLoader.openSelectedUrl,
      toggleFocusedView: _navigation.toggleFocusedView,
      cycleTheme: _navigation.cycleTheme,
      switchTab: _navigation.switchTab,
      openSelectedDetail: _detailLoader.openSelectedDetail,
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
      supportsCreatePullRequest: true,
      openAssignees: _actions.openAssignees,
      openRepoBrowser: _actions.openRepoBrowser,
      openCodeSearch: _actions.openCodeSearch,
      openEditTitle: _actions.openEditTitle,
      openEditBody: _actions.openEditBody,
      openDashboard: () => tui.Cmd.none(),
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
    _inboxPollTimer?.cancel();
    _inboxPollEvents.close();
    _hub.pop('github-diff');
    _hub.pop('github-run');
    _hub.pop('github-focused');
    _hub.pop('github-dashboard');
    _dialogs.dispose();
    _queueScrollController.removeListener(_onQueueScroll);
    _queueScrollEvents.close();
    _navigation.dispose();
    _queue.dispose();
    _data.dispose();
    _detail.dispose();
    super.dispose();
  }

  @override
  tui.Cmd? didUpdateWidget(covariant GithubCliDashboard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repository != widget.repository ||
        oldWidget.owner != widget.owner) {
      _data.setTarget(repository: widget.repository, owner: widget.owner);
      // Load the visible tab's page in parallel with the dashboard
      // metadata; the data layer buffers it if it lands first.
      // Other tabs stay unloaded until first visited.
      return tui.ParallelCmd([
        _dataCoordinator.loadDashboard(clearDashboard: true),
        _dataCoordinator.loadCurrentPage(replace: true),
      ]);
    }
    return null;
  }

  @override
  tui.Cmd? handleInit() => tui.ParallelCmd([
    _dataCoordinator.loadDashboard(),
    // Only the initially visible tab loads now, in parallel with the
    // dashboard; every other tab/detail section loads on first visit.
    _dataCoordinator.loadCurrentPage(replace: true),
    tui.Cmd.listen(_queueScrollEvents.stream, onData: (msg) => msg),
    tui.Cmd.listen(_inboxPollEvents.stream, onData: (msg) => msg),
  ]);

  @override
  tui.Cmd? handleIntercept(tui.Msg msg) {
    // Tab cycles dashboard tabs. Intercept pre-order so the Navigator's
    // FocusScope Tab-recovery (post-order) cannot consume Tab to focus
    // the first focusable control instead. Dialog/palette gates inside
    // _handleKey return null there, letting dialogs keep Tab.
    if (msg is tui.KeyMsg && msg.key.type == tui.KeyType.tab) {
      return _handleKey(msg);
    }
    return null;
  }

  @override
  tui.Cmd? handleUpdate(tui.Msg msg) {
    if (msg is tui.KeymapSequencePrefixMsg ||
        msg is tui.KeymapSequenceCancelledMsg) {
      // Rebuild so the footer pending-chord hint appears/clears.
      setState(() {});
    }
    _applyPendingTabSync();
    var cmd = _handleUpdateInner(msg);
    final pending = _pendingSelection;
    if (pending != null &&
        ((pending.repository != null &&
                _data.dashboard?.repository.nameWithOwner ==
                    pending.repository) ||
            (pending.owner != null && _data.owner == pending.owner))) {
      _pendingSelection = null;
      final openCmd = _applyPendingSelection(pending);
      if (openCmd != null) {
        cmd = cmd == null ? openCmd : tui.ParallelCmd([cmd, openCmd]);
      }
    }
    if (_pendingTabLoad) {
      _pendingTabLoad = false;
      final loadCmd = _dataCoordinator.loadCurrentPage(replace: true);
      cmd = cmd == null ? loadCmd : tui.ParallelCmd([cmd, loadCmd]);
    }
    _syncDialogs();
    _syncTabRoute();
    if (msg is GithubDashboardLoadedMsg ||
        msg is GithubIssuesPageLoadedMsg ||
        msg is GithubPullRequestsPageLoadedMsg ||
        msg is GithubWorkflowRunsPageLoadedMsg) {
      final dash = _data.dashboard;
      if (dash != null) GithubCliPersistence.saveSnapshot(dash);
    }
    return cmd;
  }

  ({
    String? repository,
    String? owner,
    int tabIndex,
    int? number,
    bool openComments,
    bool pushItemRoute,
  })?
  _pendingSelection;

  int? _tabIndexOfRoute(w.Route<dynamic>? route) {
    if (route == null) return null;
    final args = route.settings.arguments;
    if (args is _GithubItemRouteArgs) return args.tabIndex;
    final name = route.settings.name;
    if (name == '/') return _initialTabIndex;
    final index = _tabRouteNames.indexOf(name ?? '');
    return index < 0 ? null : index;
  }

  /// Deep-link initial stack: [tab route, item route] for item links,
  /// seeding the pending selection from the matched pattern params.
  List<w.Route<dynamic>> _generateInitialRoutes(String name) {
    final exactTab = _tabRouteNames.indexOf(name);
    if (exactTab >= 0) {
      _queue.switchTab(exactTab);
      return [
        w.PageRoute<void>(
          builder: _buildTabRoute,
          settings: w.RouteSettings(name: name),
        ),
      ];
    }
    for (final (pattern, tab, openComments) in const [
      ('/issues/:number/comments', 1, true),
      ('/pulls/:number/comments', 2, true),
      ('/issues/:number', 1, false),
      ('/pulls/:number', 2, false),
    ]) {
      final params = w.RouteSettings.matchPattern(pattern, name);
      final number = params == null ? null : int.tryParse(params['number']!);
      if (number != null) {
        _queue.switchTab(tab);
        _pendingSelection = (
          repository: widget.repository,
          owner: widget.owner,
          tabIndex: tab,
          number: number,
          openComments: openComments,
          pushItemRoute: false,
        );
        return [
          w.PageRoute<void>(
            builder: _buildTabRoute,
            settings: w.RouteSettings(name: _routeForTab(tab)),
          ),
          w.PageRoute<void>(
            builder: _buildTabRoute,
            settings: w.RouteSettings(
              name: name,
              arguments: _GithubItemRouteArgs(
                tabIndex: tab,
                number: number,
                openComments: openComments,
              ),
            ),
          ),
        ];
      }
    }
    return [
      w.PageRoute<void>(
        builder: _buildTabRoute,
        settings: w.RouteSettings(name: name),
      ),
    ];
  }

  void _onRouteStackChanged() {
    if (_syncingRouteTab) return;
    final tab = _tabIndexOfRoute(_dialogs.navigatorState?.routes.lastOrNull);
    if (tab == null || tab == _queue.tabIndex) return;
    _queue.switchTab(tab);
    if (!_data.hasLoadedTab(tab, overviewFilter: _queue.overviewFilter)) {
      _pendingTabLoad = true;
    }
  }

  bool _pendingTabSync = false;

  /// Queues a route-stack sync to run at the start of the next message.
  /// Pushing/popping routes mid-gesture (e.g. during a tab tap's
  /// press/release) swaps the tree under the release point and can
  /// re-fire the tab underneath it, so sync must be deferred.
  void _syncTabRoute() {
    if (_syncingRouteTab) return;
    final navigator = _dialogs.navigatorState;
    if (navigator == null) return;
    final topRoute = navigator.routes.lastOrNull;
    if (topRoute is w.DialogRoute) return;
    if (_tabIndexOfRoute(topRoute) == _queue.tabIndex) return;
    _pendingTabSync = true;
  }

  void _applyPendingTabSync() {
    if (!_pendingTabSync || _syncingRouteTab) return;
    _pendingTabSync = false;
    final navigator = _dialogs.navigatorState;
    if (navigator == null) return;
    final topRoute = navigator.routes.lastOrNull;
    if (topRoute is w.DialogRoute) return;
    if (_tabIndexOfRoute(topRoute) == _queue.tabIndex) return;
    final desired = _routeForTab(_queue.tabIndex);
    _syncingRouteTab = true;
    try {
      if (navigator.routes.any(
        (route) => _tabIndexOfRoute(route) == _queue.tabIndex,
      )) {
        navigator.popUntil(
          (route) => _tabIndexOfRoute(route) == _queue.tabIndex,
        );
      } else {
        navigator.pushNamed<void>(desired);
      }
    } finally {
      _syncingRouteTab = false;
    }
  }

  bool get _canPopTabRoute {
    final routes = _dialogs.navigatorState?.routes;
    if (routes == null || routes.length < 2) return false;
    if (routes.last is w.DialogRoute) return false;
    return _tabIndexOfRoute(routes.last) != null;
  }

  /// Selections to restore when an item route pops (link jumps).
  /// Captured at push time, consumed by [_onItemRoutePopped].
  final List<({int tabIndex, int? number})> _linkBackStack =
      <({int tabIndex, int? number})>[];

  void _pushItemRoute({
    required _GithubItemRouteArgs args,
    required int prevTabIndex,
    required int? prevNumber,
  }) {
    final routeName = args.routeName;
    final topName = _dialogs.navigatorState?.routes.lastOrNull?.settings.name;
    if (topName == routeName) return;
    _linkBackStack.add((tabIndex: prevTabIndex, number: prevNumber));
    _dialogs.pushNamedRoute(routeName, arguments: args);
  }

  void _onItemRoutePopped(w.Route<dynamic> route) {
    if (_syncingRouteTab || _linkBackStack.isEmpty) return;
    if (route.settings.arguments is! _GithubItemRouteArgs) return;
    final prev = _linkBackStack.removeLast();
    if (prev.tabIndex != _queue.tabIndex) _queue.switchTab(prev.tabIndex);
    final number = prev.number;
    if (number != null) {
      final index = _queue.visibleItems.indexWhere(
        (item) => item.number == number,
      );
      if (index >= 0) _queue.moveToSettled(index);
    }
  }

  ({String? repository, String? owner})? _lastTarget;
  bool _restoringHistory = false;

  tui.Cmd? _applyPendingSelection(
    ({
      String? repository,
      String? owner,
      int tabIndex,
      int? number,
      bool openComments,
      bool pushItemRoute,
    })
    pending,
  ) {
    final prevTabIndex = _queue.tabIndex;
    final prevNumber = _queue.selectedItem?.number;
    final tabCmd = _navigation.switchTab(pending.tabIndex);
    final number = pending.number;
    final index = number == null
        ? -1
        : _queue.visibleItems.indexWhere((item) => item.number == number);
    if (number != null && index < 0 && pending.openComments) {
      // Linked item is not in the freshly loaded page (typical for a
      // cross-repo jump to an older issue/PR): fetch it by number; the
      // loader prepends, selects, opens, and pushes its route when the
      // loaded message arrives. Never open comments for the wrong item.
      final repository =
          _data.dashboard?.repository.nameWithOwner ??
          pending.repository ??
          widget.repository;
      if (repository != null) {
        return tui.ParallelCmd([
          tabCmd,
          _fetchLinkedItemCmd(
            repository: repository,
            number: number,
            isPullRequest: pending.tabIndex == 2,
          ),
        ]);
      }
      return tabCmd;
    }
    if (pending.pushItemRoute && number != null) {
      _pushItemRoute(
        args: _GithubItemRouteArgs(
          tabIndex: pending.tabIndex,
          number: number,
          openComments: pending.openComments,
        ),
        prevTabIndex: prevTabIndex,
        prevNumber: prevNumber,
      );
    }
    if (index >= 0) _queue.moveToSettled(index);
    if (!pending.openComments) return tabCmd;
    return tui.ParallelCmd([tabCmd, _detailLoader.openSelectedComments()]);
  }

  /// Pops the last navigation history entry and restores its target,
  /// tab, and selection (Escape / palette Back).
  tui.Cmd _goBack() {
    if (_uiState.navigationHistory.isEmpty) return tui.Cmd.none();
    final entry = _uiState.navigationHistory.removeLast();
    _restoringHistory = true;
    _data.setTarget(repository: entry.repository, owner: entry.owner);
    _restoringHistory = false;
    _pendingSelection = (
      repository: entry.repository,
      owner: entry.owner,
      tabIndex: entry.tabIndex,
      number: entry.number,
      openComments: false,
      pushItemRoute: false,
    );
    return _dataCoordinator.loadDashboard(clearDashboard: true);
  }

  /// Contextual markdown link handling: GitHub issue/PR links open
  /// in-app, commit links open commit detail, file links open the
  /// repo browser, everything else goes to the system browser.
  tui.Cmd? _handleMarkdownLink(String url) {
    final dest = resolveGithubLink(url);
    return switch (dest) {
      GithubIssueLinkDestination(
        :final repository,
        :final number,
        :final isPullRequest,
      ) =>
        _openLinkedItem(repository, number, isPullRequest),
      GithubCommitLinkDestination(:final repository, :final sha) =>
        _actions.openCommitSha(repository: repository, sha: sha),
      GithubFileLinkDestination() => _actions.openRepoFileDestination(dest),
      GithubExternalLinkDestination(:final url) => _detailLoader.openUrl(url),
    };
  }

  tui.Cmd? _openLinkedItem(String repository, int number, bool isPullRequest) {
    final dashboard = _data.dashboard;
    if (dashboard == null || dashboard.repository.nameWithOwner != repository) {
      _pendingSelection = (
        repository: repository,
        owner: null,
        tabIndex: isPullRequest ? 2 : 1,
        number: number,
        openComments: true,
        pushItemRoute: true,
      );
      _data.setTarget(repository: repository, owner: null);
      return _dataCoordinator.loadDashboard(clearDashboard: true);
    }
    final index = isPullRequest
        ? dashboard.pullRequests.indexWhere((item) => item.number == number)
        : dashboard.issues.indexWhere((item) => item.number == number);
    if (index < 0) {
      // Not in any loaded page: fetch it directly by number and open
      // it when the loaded message arrives (loader prepends+selects).
      return _fetchLinkedItemCmd(
        repository: repository,
        number: number,
        isPullRequest: isPullRequest,
      );
    }
    final prevTabIndex = _queue.tabIndex;
    final prevNumber = _queue.selectedItem?.number;
    final tabCmd = _navigation.switchTab(isPullRequest ? 2 : 1);
    _pushItemRoute(
      args: _GithubItemRouteArgs(
        tabIndex: isPullRequest ? 2 : 1,
        number: number,
        openComments: true,
      ),
      prevTabIndex: prevTabIndex,
      prevNumber: prevNumber,
    );
    _queue.moveToSettled(index);
    return tui.ParallelCmd([tabCmd, _detailLoader.openSelectedComments()]);
  }

  /// Fetches a linked issue/PR by number; the detail loader handles
  /// the loaded message (prepend + select + open + push item route).
  tui.Cmd _fetchLinkedItemCmd({
    required String repository,
    required int number,
    required bool isPullRequest,
  }) {
    return tui.Cmd(() async {
      try {
        if (isPullRequest) {
          return GithubLinkedItemLoadedMsg(
            pullRequest: await widget.client.loadPullRequest(
              repository: repository,
              number: number,
            ),
          );
        }
        return GithubLinkedItemLoadedMsg(
          issue: await widget.client.loadIssue(
            repository: repository,
            number: number,
          ),
        );
      } catch (error) {
        return GithubLinkedItemFailedMsg(
          error.toString(),
          number,
          isPullRequest,
        );
      }
    });
  }

  /// Keeps hub surfaces in sync with modal/focused/detail state.
  /// Runs from [_syncDialogs] (every update) because that state lives
  /// in notifiers, not this State's build — build-driven scopes would
  /// go stale. Replaces only on change (lists are canonical).
  void _syncKeymapSurfaces() {
    final modal = _modalBlockingShortcuts;
    if (modal != _appliedModalBlocking) {
      _appliedModalBlocking = modal;
      _hub.replace(
        tui.ShortcutSurface(
          id: 'github-dashboard',
          bindings: modal
              ? const []
              : githubDashboardBindings(_keybindingOverrides),
          sequenceTimeout: githubLeaderSequenceTimeout,
        ),
      );
    }
    final focused = _uiState.layoutMode.isFocused && !modal;
    if (focused != _appliedFocused) {
      _appliedFocused = focused;
      _hub.replace(
        tui.ShortcutSurface(
          id: 'github-focused',
          bindings: focused
              ? githubFocusedShortcutBindings(_keybindingOverrides)
              : const [],
        ),
      );
    }
    final runTab = _detailLoader.runTabActive && !modal;
    if (runTab != _appliedRunTab) {
      _appliedRunTab = runTab;
      _hub.replace(
        tui.ShortcutSurface(
          id: 'github-run',
          bindings: runTab
              ? githubRunShortcutBindings(_keybindingOverrides)
              : const [],
        ),
      );
    }
    final diffTab = _detailLoader.diffTabActive && !modal;
    if (diffTab != _appliedDiffTab) {
      _appliedDiffTab = diffTab;
      _hub.replace(
        tui.ShortcutSurface(
          id: 'github-diff',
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
        includeRepositoryDialogs: true,
        helpRows: _scopedHelpRows(),
        savedSearches: _uiState.savedSearches,
        onSearchSubmitted: _uiState.recordSavedSearch,
        onOpenCommitDiff: _openCommitDiffPage,
        onSelectRepository: _openRepositoryFromOverview,
        onDialogsChanged: _syncDialogs,
      ),
      theme: _uiState.themeChoice.theme(),
    );
  }

  /// Palette/dialogs/search/help open: plain keys belong to those
  /// widgets, not to dashboard shortcuts (hub bindings are emptied
  /// and the raw path is gated).
  bool get _modalBlockingShortcuts =>
      _uiState.commandPaletteOpen ||
      _detail.repoPromptOpen ||
      _detail.searchOpen ||
      _detail.helpOpen ||
      _detail.submitReviewItem != null ||
      _detail.assigneesItem != null ||
      _detail.repoBrowserOpen ||
      _detail.codeSearchOpen ||
      _detail.createIssueOpen ||
      _detail.createPrOpen ||
      _detail.repositoryListOpen ||
      // Dialogs/prompts whose widgets own the keyboard: the hub must
      // not claim their keys (bindings empty + dispatch gated).
      _detail.actionPrompt != null ||
      _detail.repositoryLabelsItem != null ||
      _detail.commitDetailOpen ||
      _detail.dispatchOpen ||
      _detail.runLogsOpen ||
      _detail.releasesOpen ||
      _detail.detailItem != null ||
      _detail.mergeInfoItem != null;

  /// An inline detail pane (comments/merge/labels/prompt) is open:
  /// most plain shortcuts are suppressed (load-next-page and the
  /// detail panes' own keys still work).
  bool get _detailPaneOpen =>
      _detail.detailItem != null ||
      _detail.mergeInfoItem != null ||
      _detail.repositoryLabelsItem != null ||
      _detail.actionPrompt != null;

  /// `?` help stays reachable from inline panes (comments/merge),
  /// but not while typing a comment or in the labels dialog, where
  /// `?` is input/the dialog's own close key.
  bool get _helpThroughDetailGate =>
      _detail.actionPrompt == null && _detail.repositoryLabelsItem == null;

  /// Scoped help rows for the current context, from the hub binding
  /// catalogs (base + whichever conditional surfaces are active).
  List<(String key, String description)> _scopedHelpRows() =>
      // Conditional groups first: they are the contextual shortcuts
      // for the current pane and must not fall below the fold.
      githubHelpRowsFromBindings([
        if (_detailLoader.diffTabActive)
          ...githubDiffShortcutBindings(_keybindingOverrides),
        if (_uiState.layoutMode.isFocused)
          ...githubFocusedShortcutBindings(_keybindingOverrides),
        if (_detailLoader.runTabActive)
          ...githubRunShortcutBindings(_keybindingOverrides),
        ...githubDashboardBindings(_keybindingOverrides),
      ])..addAll(githubUnboundHelpRows);

  /// How often the inbox unread badge refreshes in the background.
  static const githubInboxPollInterval = Duration(minutes: 1);

  tui.Cmd? _handleUpdateInner(tui.Msg msg) {
    if (msg is GithubInboxBadgePollMsg) {
      if (_queue.tabIndex == 4 || _data.loading) return null;
      return _dataCoordinator.loadInboxBadge();
    }
    if (msg is tui.BatchMsg) {
      final cmds = <tui.Cmd>[];
      for (final m in msg.messages) {
        final c = _handleUpdateInner(m);
        if (c != null) cmds.add(c);
      }
      return cmds.isEmpty ? null : tui.ParallelCmd(cmds);
    }
    if (msg is tui.KeymapActionMsg) {
      return _dispatchShortcutAction(msg) ?? tui.Cmd.none();
    }
    if (msg is GithubQueueEndReachedMsg) {
      if (!_atQueueEnd || !_queue.canLoadCurrentPage) {
        return null;
      }
      return _queue.searchQuery != null
          ? _detailLoader.loadNextSearchPage()
          : _dataCoordinator.loadCurrentPage(replace: false);
    }
    if (_dataCoordinator.handlesMessage(msg)) {
      return _dataCoordinator.handleMessage(msg);
    }
    if (_detailLoader.handlesMessage(msg)) {
      return _detailLoader.handleMessage(msg);
    }
    if (msg is GithubPullRequestCreatedMsg) {
      // Land on the new PR once the reload lands (fetch fallback in
      // pending selection covers it not being on the first page).
      _pendingSelection = (
        repository: _data.effectiveRepository,
        owner: null,
        tabIndex: 2,
        number: msg.item.number,
        openComments: true,
        pushItemRoute: false,
      );
    }
    if (_actions.handlesMessage(msg)) {
      return _actions.handleMessage(msg);
    }
    if (msg is GithubOpenedUrlMsg) return null;
    if (msg is! tui.KeyMsg) return null;
    return _handleKey(msg);
  }

  /// Clickable footer hint actions, mirroring the keyboard shortcuts.
  GithubFooterActions _footerActions() {
    return (
      quit: () => widget.onQuitRequested?.call() ?? tui.Cmd.quit(),
      refresh: () => _dataCoordinator.loadDashboard(),
      loadNextPage: () => _queue.isSearchActive
          ? _detailLoader.loadNextSearchPage()
          : _dataCoordinator.loadCurrentPage(replace: false),
      toggleFocus: _navigation.toggleFocusedView,
      cycleDetailTab: () => _navigation.cycleFocusedDetailTab(1),
      cycleTheme: _navigation.cycleTheme,
      openDiff: _detailLoader.openSelectedDiff,
      openComments: _detailLoader.openSelectedComments,
      openReviewComments: _detailLoader.openSelectedReviewComments,
      addComment: () =>
          _actions.openActionPrompt(GithubActionPromptKind.addComment),
      openMerge: _detailLoader.openSelectedMergeInfo,
      openLabels: _detailLoader.openSelectedRepositoryLabels,
      openBrowser: _detailLoader.openSelectedUrl,
      switchRepository: _actions.openRepositoryPrompt,
      openSearch: _detailLoader.openSearch,
      openPalette: _navigation.openCommandPalette,
      help: _detailLoader.openHelp,
      toggleDiffRange: null,
      cycleDiffLayout: _navigation.cycleDiffViewMode,
      nextPr: null,
      previousPr: null,
    );
  }

  String? _selectedNotificationId() {
    if (_queue.tabIndex != 4) return null;
    return _queue.selectedItem?.notificationId;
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

  tui.Cmd? _openSelectedDetailWithRead() {
    final command = _detailLoader.openSelectedDetail();
    final threadId = _selectedNotificationId();
    if (threadId == null) return command;
    return tui.ParallelCmd([
      command,
      _dataCoordinator.markNotificationRead(threadId),
    ]);
  }

  tui.Cmd? _handleKey(tui.KeyMsg msg) {
    if (_modalBlockingShortcuts) return null;
    return _dispatchShortcut(githubDashboardShortcutFor(msg), msg);
  }

  /// Shared dispatch for raw keys and hub actions (synthetic key
  /// messages built from the action's triggering key).
  tui.Cmd? _dispatchShortcut(
    GithubDashboardShortcut? shortcut,
    tui.KeyMsg msg,
  ) {
    // Allow loading more items even when a detail pane is open.
    if (shortcut == GithubDashboardShortcut.loadNextPage) {
      return _queue.isSearchActive
          ? _detailLoader.loadNextSearchPage()
          : _dataCoordinator.loadCurrentPage(replace: false);
    }

    if (_detailPaneOpen &&
        !(shortcut == GithubDashboardShortcut.help && _helpThroughDetailGate)) {
      return null;
    }

    if (_uiState.layoutMode.isFocused && msg.key.type == tui.KeyType.escape) {
      return _navigation.setLayoutMode(GithubDashboardLayoutMode.split);
    }
    if (msg.key.type == tui.KeyType.escape && _queue.isSearchActive) {
      _queue.clearSearch();
      return tui.Cmd.none();
    }
    if (_detailLoader.diffTabActive) {
      final command = _handleDiffInteractionKey(msg, shortcut);
      if (command != null) return command;
    }
    if (msg.key.type == tui.KeyType.escape && _canPopTabRoute) {
      _dialogs.popTop();
      return tui.Cmd.none();
    }
    if (msg.key.type == tui.KeyType.escape &&
        _uiState.navigationHistory.isNotEmpty) {
      return _goBack();
    }
    if (_detailLoader.runTabActive) {
      if (msg.key.isChar('R')) {
        return _actions.rerunWorkflowRun(failedOnly: true);
      }
      if (msg.key.isChar('l')) {
        return _actions.openRunLogs();
      }
    }
    if (msg.key.isChar('B')) return _actions.openRepoBrowser();
    if (msg.key.isChar('S')) return _actions.openCodeSearch();
    if (msg.key.isChar('E')) return _actions.openEditTitle();
    if (msg.key.isChar('W')) return _actions.openDispatchWorkflow();
    if (msg.key.isChar('g') || msg.key.isChar('G')) {
      return _goToEdge(msg.key.isChar('G'));
    }
    if (_uiState.layoutMode.isFocused) {
      final focusedCommand = _navigation.handleFocusedShortcut(shortcut);
      if (focusedCommand != null) return focusedCommand;
    }

    return switch (shortcut) {
      GithubDashboardShortcut.quit =>
        widget.onQuitRequested?.call() ?? tui.Cmd.quit(),
      GithubDashboardShortcut.refresh => _dataCoordinator.loadDashboard(),
      GithubDashboardShortcut.overviewTab => _navigation.switchTab(0),
      GithubDashboardShortcut.issuesTab => _navigation.switchTab(1),
      GithubDashboardShortcut.pullRequestsTab => _navigation.switchTab(2),
      GithubDashboardShortcut.actionsTab => _navigation.switchTab(3),
      GithubDashboardShortcut.notificationsTab => _navigation.switchTab(4),
      GithubDashboardShortcut.nextItem => _navigation.moveSelection(1),
      GithubDashboardShortcut.previousItem => _navigation.moveSelection(-1),
      GithubDashboardShortcut.nextPage => _navigation.moveSelection(8),
      GithubDashboardShortcut.previousPage => _navigation.moveSelection(-8),
      GithubDashboardShortcut.nextTab => _navigation.switchTab(
        (_queue.tabIndex + 1) % githubDashboardTabCount,
      ),
      GithubDashboardShortcut.previousTab => _navigation.switchTab(
        (_queue.tabIndex + githubDashboardTabCount - 1) %
            githubDashboardTabCount,
      ),
      GithubDashboardShortcut.loadNextPage => null,
      GithubDashboardShortcut.openBrowser => _detailLoader.openSelectedUrl(),
      GithubDashboardShortcut.viewDetails => _openSelectedDetailWithRead(),
      GithubDashboardShortcut.viewDiff => _detailLoader.openSelectedDiff(),
      GithubDashboardShortcut.viewRunInfo =>
        _detailLoader.openSelectedRunDetail(),
      GithubDashboardShortcut.viewComments =>
        _detailLoader.openSelectedComments(),
      GithubDashboardShortcut.viewReviewComments =>
        _detailLoader.openSelectedReviewComments(),
      GithubDashboardShortcut.submitReview => _actions.openSubmitReview(),
      GithubDashboardShortcut.viewMergeInfo =>
        _detailLoader.openSelectedMergeInfo(),
      GithubDashboardShortcut.viewRepositoryLabels =>
        _detailLoader.openSelectedRepositoryLabels(),
      GithubDashboardShortcut.addComment => _actions.openActionPrompt(
        GithubActionPromptKind.addComment,
      ),
      GithubDashboardShortcut.addLabels =>
        _detailLoader.openSelectedRepositoryLabels(),
      GithubDashboardShortcut.removeLabels =>
        _detailLoader.runTabActive
            ? _actions.openCancelWorkflowRunPrompt()
            : _selectedNotificationId() != null
            ? _dataCoordinator.markNotificationDone(_selectedNotificationId()!)
            : _detailLoader.openSelectedRepositoryLabels(),
      GithubDashboardShortcut.closeItem => _closeSelectedItem(),
      GithubDashboardShortcut.reopenItem => _reopenSelectedItem(),
      GithubDashboardShortcut.commandPalette =>
        _navigation.openCommandPalette(),
      GithubDashboardShortcut.switchRepository =>
        _actions.openRepositoryPrompt(),
      GithubDashboardShortcut.toggleFocusedView =>
        _navigation.toggleFocusedView(),
      GithubDashboardShortcut.cycleTheme => _navigation.cycleTheme(),
      GithubDashboardShortcut.search => _detailLoader.openSearch(),
      GithubDashboardShortcut.help => _detailLoader.openHelp(),
      GithubDashboardShortcut.createIssue => _actions.openCreateIssue(),
      GithubDashboardShortcut.createPullRequest =>
        _actions.openCreatePullRequest(),
      null => null,
    };
  }

  tui.Cmd _goToEdge(bool toBottom) {
    if (_uiState.layoutMode.isFocused) {
      return _detailScrollController.animateTo(
            toBottom ? _detailScrollController.maxOffset : 0,
          ) ??
          tui.Cmd.none();
    }
    return _navigation.goToQueueEdge(bottom: toBottom);
  }

  /// Hub action dispatch: conditional-surface ids first, then the
  /// ad-hoc single-letter actions, then plain enum shortcuts through
  /// the shared [_dispatchShortcut] path. Gates mirror the raw-key
  /// order in [_dispatchShortcut].

  /// Close/reopen the selected issue or PR (or cancel the selected
  /// run) via the typed-confirmation action prompt.
  tui.Cmd? _closeSelectedItem() {
    final item = _queue.selectedItem;
    if (item == null) return null;
    return switch (item.target) {
      GithubDisplayTarget.issue => _actions.openActionPrompt(
        GithubActionPromptKind.closeIssue,
      ),
      GithubDisplayTarget.pullRequest => _actions.openActionPrompt(
        GithubActionPromptKind.closePullRequest,
      ),
      GithubDisplayTarget.workflowRun => _actions.openCancelWorkflowRunPrompt(),
    };
  }

  tui.Cmd? _reopenSelectedItem() {
    final item = _queue.selectedItem;
    if (item == null) return null;
    return switch (item.target) {
      GithubDisplayTarget.issue => _actions.openActionPrompt(
        GithubActionPromptKind.reopenIssue,
      ),
      GithubDisplayTarget.pullRequest => _actions.openActionPrompt(
        GithubActionPromptKind.reopenPullRequest,
      ),
      GithubDisplayTarget.workflowRun => null,
    };
  }

  tui.Cmd? _dispatchShortcutAction(tui.KeymapActionMsg msg) {
    if (_modalBlockingShortcuts) return null;
    final key = msg.key;
    if (key == null) return null;
    final synthetic = tui.KeyMsg(key);
    if (msg.id == GithubDashboardShortcut.loadNextPage.name) {
      return _dispatchShortcut(GithubDashboardShortcut.loadNextPage, synthetic);
    }
    if (_detailPaneOpen &&
        !(msg.id == GithubDashboardShortcut.help.name &&
            _helpThroughDetailGate)) {
      return null;
    }
    if (msg.id.startsWith('focus')) return _dispatchFocusedAction(msg.id);
    if (msg.id.startsWith('diff')) return _handleDiffAction(msg.id);
    switch (msg.id) {
      case 'rerunRun':
        return _actions.rerunWorkflowRun(failedOnly: true);
      case 'runLogs':
        return _actions.openRunLogs();
      case 'goToTop':
        return _goToEdge(false);
      case 'goToBottom':
        return _goToEdge(true);
      case 'repoBrowser':
        return _actions.openRepoBrowser();
      case 'codeSearch':
        return _actions.openCodeSearch();
      case 'editTitle':
        return _actions.openEditTitle();
      case 'dispatchWorkflow':
        return _actions.openDispatchWorkflow();
      case 'mergeItem':
        return _detailLoader.openSelectedMergeInfo();
    }
    final shortcut = githubShortcutForActionId(msg.id);
    if (shortcut == null) return null;
    return _dispatchShortcut(shortcut, synthetic);
  }

  tui.Cmd? _dispatchFocusedAction(String id) {
    return switch (id) {
      'focusNextItem' => _navigation.handleFocusedShortcut(
        GithubDashboardShortcut.nextItem,
      ),
      'focusPreviousItem' => _navigation.handleFocusedShortcut(
        GithubDashboardShortcut.previousItem,
      ),
      'focusNextPage' => _navigation.handleFocusedShortcut(
        GithubDashboardShortcut.nextPage,
      ),
      'focusPreviousPage' => _navigation.handleFocusedShortcut(
        GithubDashboardShortcut.previousPage,
      ),
      'focusNextTab' => _navigation.handleFocusedShortcut(
        GithubDashboardShortcut.nextTab,
      ),
      'focusPreviousTab' => _navigation.handleFocusedShortcut(
        GithubDashboardShortcut.previousTab,
      ),
      'focusTop' => _goToEdge(false),
      'focusBottom' => _goToEdge(true),
      _ => null,
    };
  }

  tui.Cmd? _handleDiffAction(String id) {
    return switch (id) {
      'diffToggleFiles' => _toggleDiffFiles(),
      'diffResolveThread' => _toggleDiffThreadAtAnchor(),
      'diffAddComment' => _actions.openDiffCommentPrompt(
        _currentDiffCommentTarget(),
      ),
      'diffToggleRange' => _toggleDiffRange(),
      'diffCycleLayout' => _navigation.cycleDiffViewMode(),
      'diffNextFile' => _moveDiffFile(1),
      'diffPrevFile' => _moveDiffFile(-1),
      'diffNextLine' => _moveDiffAnchor(1),
      'diffPrevLine' => _moveDiffAnchor(-1),
      'diffPageDown' => _scrollDiffViewport(_detailPageStep),
      'diffPageUp' => _scrollDiffViewport(-_detailPageStep),
      'diffNextDetailTab' => _navigation.cycleFocusedDetailTab(1),
      'diffPrevDetailTab' => _navigation.cycleFocusedDetailTab(-1),
      'diffSelectLeft' => _selectDiffSide(w.DiffCommentSide.left),
      'diffSelectRight' => _selectDiffSide(w.DiffCommentSide.right),
      _ => null,
    };
  }

  tui.Cmd _toggleDiffFiles() {
    setState(() => _uiState.showDiffFiles = !_uiState.showDiffFiles);
    return tui.Cmd.none();
  }

  tui.Cmd _toggleDiffThreadAtAnchor() {
    final rootId = _diffReview.threadRootAtAnchor();
    if (rootId == null) {
      _detail.applyNotice('No review thread at this line.');
      return tui.Cmd.none();
    }
    return _detailLoader.toggleReviewThreadResolved(rootId);
  }

  tui.Cmd _toggleDiffRange() {
    setState(() {
      _diffReview.ensureSelection();
      _diffReview.controller.update(const d.DiffReviewToggleRangeMsg());
    });
    return tui.Cmd.none();
  }

  tui.Cmd? _handleDiffInteractionKey(
    tui.KeyMsg msg,
    GithubDashboardShortcut? shortcut,
  ) {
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
    if (shortcut == GithubDashboardShortcut.addComment ||
        key.type == tui.KeyType.enter) {
      return _actions.openDiffCommentPrompt(_currentDiffCommentTarget());
    }
    if (key.isChar('v')) {
      setState(() {
        _diffReview.ensureSelection();
        _diffReview.controller.update(const d.DiffReviewToggleRangeMsg());
      });
      return tui.Cmd.none();
    }
    if (key.isChar('s')) {
      return _navigation.cycleDiffViewMode();
    }
    if (key.isChar(']')) {
      return _moveDiffFile(1);
    }
    if (key.isChar('[')) {
      return _moveDiffFile(-1);
    }
    if (shortcut == GithubDashboardShortcut.nextItem) {
      return _moveDiffAnchor(1);
    }
    if (shortcut == GithubDashboardShortcut.previousItem) {
      return _moveDiffAnchor(-1);
    }
    if (shortcut == GithubDashboardShortcut.nextPage) {
      return _scrollDiffViewport(_detailPageStep);
    }
    if (shortcut == GithubDashboardShortcut.previousPage) {
      return _scrollDiffViewport(-_detailPageStep);
    }
    if (key.type == tui.KeyType.left) {
      return _navigation.cycleFocusedDetailTab(-1);
    }
    if (key.type == tui.KeyType.right) {
      return _navigation.cycleFocusedDetailTab(1);
    }
    if (key.isChar('h')) {
      return _selectDiffSide(w.DiffCommentSide.left);
    }
    if (key.isChar('l')) {
      return _selectDiffSide(w.DiffCommentSide.right);
    }
    if (msg.key.type == tui.KeyType.escape &&
        _diffReview.controller.model.rangeStart != null) {
      _diffReview.controller.update(const d.DiffReviewClearRangeMsg());
      return tui.Cmd.none();
    }
    return null;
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

  tui.Cmd _moveDiffFile(int delta) {
    setState(() {
      if (_detail.moveDiffFile(delta)) {
        _diffReview.reset();
      }
    });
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

  tui.Cmd _openRepositoryFromOverview(String repository) {
    _data.setTarget(repository: repository, owner: null);
    _detail.closeRepositoryList();
    _detail.closeAllInlineDetails();
    _queue.resetSelection();
    _navigation.resetScroll();
    return _dataCoordinator.loadDashboard(clearDashboard: true);
  }

  int get _detailPageStep {
    final extent = _diffReview.controller.scrollController.viewportExtent;
    return extent <= 2 ? 1 : extent - 2;
  }

  tui.Cmd _scrollDiffViewport(int delta) {
    _diffReview.scrollBy(delta);
    return tui.Cmd.none();
  }

  GithubDiffCommentTarget? _currentDiffCommentTarget() {
    if (_detail.diff.trim().isEmpty) return null;
    return _diffReview.commentTarget;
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
          key: const w.ValueKey('github-dashboard-navigator'),
          popBehavior: const w.PopBehavior(escapeEnabled: false),
          initialRoute: widget.initialRoute ?? _routeForTab(_initialTabIndex),
          observers: [_routeObserver],
          onGenerateInitialRoutes: _generateInitialRoutes,
          routes: {
            '/': _buildTabRoute,
            for (final routeName in _tabRouteNames) routeName: _buildTabRoute,
            '/issues/:number': _buildTabRoute,
            '/issues/:number/comments': _buildTabRoute,
            '/pulls/:number': _buildTabRoute,
            '/pulls/:number/comments': _buildTabRoute,
          },
        ),
      ),
    );
  }

  w.Widget _buildTabRoute(w.BuildContext context) {
    _dialogs.attach(w.Navigator.of(context));
    return _buildHomeContent();
  }

  w.Widget _buildHomeContent() {
    return GithubDashboardContent(
      keybindingOverrides: _keybindingOverrides,
      chordPendingPrefix: _hub.pendingPrefixLabel,
      footerActions: _footerActions(),
      onMarkdownLinkTap: _handleMarkdownLink,
      onCommentThumbTap: _actions.toggleCommentReaction,
      onCommitTap: _actions.openCommitDetail,
      queue: _queue,
      data: _data,
      detail: _detail,
      uiState: _uiState,
      commandItems: _commandItems,
      detailScrollController: _detailScrollController,
      queueScrollController: _queueScrollController,
      diffReviewSession: _diffReview,
      onDiffFileSelected: _selectDiffFile,
      onCloseCommandPalette: _navigation.closeCommandPalette,
      onDetailTabChanged: _detailLoader.changeDetailTab,
      onTabChanged: _navigation.switchTab,
      onOverviewFilterChanged: _navigation.switchOverviewFilter,
      onItemSelected: _navigation.selectItem,
    );
  }
}
