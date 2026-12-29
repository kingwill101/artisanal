import 'package:artisanal_widgets/widgets.dart' show ChangeNotifier;

import '../models/dashboard_data.dart';
import '../models/display_item.dart';

/// Owns the raw fetched dashboard data, loading state, and pagination cursors.
final class GithubDataNotifier extends ChangeNotifier {
  GithubDashboardData? _dashboard;
  String? _repository;
  String? _owner;
  String? _error;
  bool _loading = false;

  bool _issueHasNextPage = true;
  bool _pullRequestHasNextPage = true;
  bool _workflowRunHasNextPage = true;
  String? _issueCursor;
  String? _pullRequestCursor;
  int _workflowRunNextPage = 1;
  int? _issueTotalCount;
  int? _pullRequestTotalCount;
  int? _workflowRunTotalCount;
  final _overviewTotalCounts = <GithubOverviewFilter, int>{};
  final _overviewErrors = <GithubOverviewFilter, String>{};
  bool _overviewLoading = false;
  GithubOverviewFilter? _overviewLoadingFilter;
  bool _pageLoading = false;
  int? _pageLoadingTab;
  String? _pageError;
  List<GithubNotificationItem> _notifications =
      const <GithubNotificationItem>[];
  bool _notificationsLoaded = false;
  bool _notificationsLoading = false;
  String? _notificationsError;

  /// Issue/PR numbers fetched directly by number (markdown link jumps)
  /// and prepended to the loaded list. Pinned so a replace page load
  /// that lands afterwards (e.g. the new repository's first page,
  /// still in flight when the linked item opens) keeps them instead
  /// of dropping them and resetting the selection to the first item.
  final _linkedIssueNumbers = <int>{};
  final _linkedPullRequestNumbers = <int>{};

  /// Pages that arrived before any dashboard was applied (the
  /// initial tab page now loads in parallel with the dashboard).
  /// Drained by [applyLoaded] instead of being dropped.
  GithubPage<GithubIssueItem>? _pendingIssuesPage;
  bool _pendingIssuesReplace = true;
  GithubPage<GithubPullRequestItem>? _pendingPullRequestsPage;
  bool _pendingPullRequestsReplace = true;
  GithubPage<GithubWorkflowRunItem>? _pendingWorkflowRunsPage;
  bool _pendingWorkflowRunsReplace = true;

  GithubDashboardData? get dashboard => _dashboard;
  String? get repository => _repository;
  String? get owner => _owner;
  String? get error => _error;
  bool get loading => _loading;
  bool get pageLoading => _pageLoading;
  int? get pageLoadingTab => _pageLoadingTab;
  String? get pageError => _pageError;
  bool get issueHasNextPage => _issueHasNextPage;
  bool get pullRequestHasNextPage => _pullRequestHasNextPage;
  bool get workflowRunHasNextPage => _workflowRunHasNextPage;
  String? get issueCursor => _issueCursor;
  String? get pullRequestCursor => _pullRequestCursor;
  int get workflowRunNextPage => _workflowRunNextPage;
  int? get issueTotalCount => _issueTotalCount;
  int? get pullRequestTotalCount => _pullRequestTotalCount;
  int? get workflowRunTotalCount => _workflowRunTotalCount;

  String? get targetLabel => _repository ?? _owner;

  String? get effectiveRepository {
    if (_repository != null) return _repository;
    final scope = _dashboard?.resolvedScope;
    return scope?.isRepository == true ? scope?.repository : null;
  }

  String? repositoryFor(GithubDisplayItem? item) {
    if ((item?.repository ?? '').isNotEmpty) return item!.repository;
    return effectiveRepository;
  }

  bool hasNextPageForTab(int index) => switch (index) {
    1 => _issueHasNextPage,
    2 => _pullRequestHasNextPage,
    3 => _workflowRunHasNextPage,
    _ => false,
  };

  List<GithubNotificationItem> get notifications => _notifications;
  bool get notificationsLoaded => _notificationsLoaded;
  bool get notificationsLoading => _notificationsLoading;
  int get unreadNotificationCount =>
      _notifications.where((item) => item.unread).length;

  void startNotificationsLoading({required bool replace}) {
    _notificationsLoading = true;
    _notificationsError = null;
    if (replace) {
      _notifications = const <GithubNotificationItem>[];
      _notificationsLoaded = false;
    }
    notifyListeners();
  }

  void applyNotificationsLoaded(List<GithubNotificationItem> items) {
    _notifications = items;
    _notificationsLoaded = true;
    _notificationsLoading = false;
    _notificationsError = null;
    notifyListeners();
  }

  void applyNotificationsError(String message) {
    _notificationsLoading = false;
    _notificationsError = message;
    _notificationsLoaded = true;
    notifyListeners();
  }

  void markNotificationReadLocal(String threadId) {
    _notifications = [
      for (final item in _notifications)
        item.id == threadId
            ? GithubNotificationItem(
                id: item.id,
                repository: item.repository,
                reason: item.reason,
                unread: false,
                updatedAt: item.updatedAt,
                subjectTitle: item.subjectTitle,
                subjectType: item.subjectType,
                subjectNumber: item.subjectNumber,
                subjectUrl: item.subjectUrl,
              )
            : item,
    ];
    notifyListeners();
  }

  void removeNotificationLocal(String threadId) {
    _notifications = [
      for (final item in _notifications)
        if (item.id != threadId) item,
    ];
    notifyListeners();
  }

  bool hasLoadedTab(
    int index, {
    GithubOverviewFilter overviewFilter = GithubOverviewFilter.authored,
  }) {
    if (index == 4) return _notificationsLoaded;
    final data = _dashboard;
    if (data == null) return false;
    return switch (index) {
      0 => hasLoadedOverviewFilter(overviewFilter),
      1 => data.issues.isNotEmpty || _issueTotalCount != null,
      2 => data.pullRequests.isNotEmpty || _pullRequestTotalCount != null,
      3 => data.workflowRuns.isNotEmpty || _workflowRunTotalCount != null,
      _ => false,
    };
  }

  bool hasLoadedOverviewFilter(GithubOverviewFilter filter) {
    final data = _dashboard;
    if (data == null) return false;
    return _overviewTotalCounts.containsKey(filter) ||
        data.overview.bucketFor(filter).count > 0 ||
        _overviewErrors.containsKey(filter);
  }

  String? cursorForTab(int index) => switch (index) {
    1 => _issueCursor,
    2 => _pullRequestCursor,
    _ => null,
  };

  int nextPageForTab(int index) => switch (index) {
    3 => _workflowRunNextPage,
    _ => 1,
  };

  GithubPageStatus pageStatusForTab(
    int tabIndex, {
    GithubOverviewFilter overviewFilter = GithubOverviewFilter.authored,
  }) {
    final data = _dashboard;
    final loaded = switch (tabIndex) {
      0 => data?.overview.bucketFor(overviewFilter).count ?? 0,
      1 => data?.issues.length ?? 0,
      2 => data?.pullRequests.length ?? 0,
      3 => data?.workflowRuns.length ?? 0,
      4 => _notifications.length,
      _ => 0,
    };
    final total = switch (tabIndex) {
      0 => _overviewTotalCounts[overviewFilter],
      1 => _issueTotalCount,
      2 => _pullRequestTotalCount,
      3 => _workflowRunTotalCount,
      _ => null,
    };
    return GithubPageStatus(
      loaded: loaded,
      totalCount: total,
      hasNextPage: hasNextPageForTab(tabIndex),
      loading: switch (tabIndex) {
        0 => _overviewLoading && _overviewLoadingFilter == overviewFilter,
        4 => _notificationsLoading,
        _ => _pageLoading && _pageLoadingTab == tabIndex,
      },
      error: switch (tabIndex) {
        0 => _overviewErrors[overviewFilter],
        4 => _notificationsError,
        _ => _pageError,
      },
    );
  }

  /// Prepends a directly-fetched issue (markdown link jump) so the
  /// queue can select it; no-op when already loaded.
  void applyLinkedIssue(GithubIssueItem item) {
    final dashboard = _dashboard;
    if (dashboard == null) return;
    if (dashboard.issues.any((issue) => issue.number == item.number)) return;
    _linkedIssueNumbers.add(item.number);
    _dashboard = dashboard.copyWith(issues: [item, ...dashboard.issues]);
    notifyListeners();
  }

  /// Prepends a directly-fetched PR (markdown link jump); no-op when
  /// already loaded.
  void applyLinkedPullRequest(GithubPullRequestItem item) {
    final dashboard = _dashboard;
    if (dashboard == null) return;
    if (dashboard.pullRequests.any((pr) => pr.number == item.number)) return;
    _linkedPullRequestNumbers.add(item.number);
    _dashboard = dashboard.copyWith(
      pullRequests: [item, ...dashboard.pullRequests],
    );
    notifyListeners();
  }

  /// Invoked after the target changes (for persistence).
  void Function(String? repository, String? owner)? onTargetChanged;

  void setRepository(String? repository) {
    _repository = repository;
    _owner = null;
    onTargetChanged?.call(_repository, _owner);
  }

  void setOwner(String? owner) {
    _owner = owner;
    _repository = null;
    onTargetChanged?.call(_repository, _owner);
  }

  void setTarget({String? repository, String? owner}) {
    _repository = repository;
    _owner = owner;
    onTargetChanged?.call(_repository, _owner);
  }

  void startLoading({bool clearDashboard = false}) {
    _loading = true;
    _error = null;
    _pageLoading = false;
    _pageLoadingTab = null;
    _pageError = null;
    _issueCursor = null;
    _pullRequestCursor = null;
    _workflowRunNextPage = 1;
    _overviewLoading = false;
    _overviewLoadingFilter = null;
    _overviewErrors.clear();
    _overviewTotalCounts.clear();
    _issueTotalCount = null;
    _pullRequestTotalCount = null;
    _workflowRunTotalCount = null;
    _issueHasNextPage = true;
    _pullRequestHasNextPage = true;
    _workflowRunHasNextPage = true;
    if (clearDashboard) {
      _dashboard = null;
      _pendingIssuesPage = null;
      _pendingPullRequestsPage = null;
      _pendingWorkflowRunsPage = null;
    }
    notifyListeners();
  }

  void applyLoaded(GithubDashboardData data) {
    _dashboard = data;
    _linkedIssueNumbers.clear();
    _linkedPullRequestNumbers.clear();
    final scope = data.resolvedScope;
    if (scope.isRepository) {
      _repository = scope.repository ?? data.repository.nameWithOwner;
      _owner = null;
    } else {
      _repository = null;
      _owner = scope.owner ?? data.repository.nameWithOwner;
    }
    _error = null;
    _loading = false;
    if (data.issues.isNotEmpty) {
      _issueTotalCount = data.issues.length;
      _issueHasNextPage = false;
    }
    if (data.pullRequests.isNotEmpty) {
      _pullRequestTotalCount = data.pullRequests.length;
      _pullRequestHasNextPage = false;
    }
    if (data.workflowRuns.isNotEmpty) {
      _workflowRunTotalCount = data.workflowRuns.length;
      _workflowRunHasNextPage = false;
    }
    // Drain pages that beat the dashboard load (parallel startup),
    // unless the dashboard already carries that tab's items (the
    // parallel page would only replace them with a first page).
    final pendingIssues = _pendingIssuesPage;
    if (pendingIssues != null) {
      _pendingIssuesPage = null;
      if (data.issues.isEmpty) {
        applyIssuesPage(pendingIssues, replace: _pendingIssuesReplace);
      }
    }
    final pendingPullRequests = _pendingPullRequestsPage;
    if (pendingPullRequests != null) {
      _pendingPullRequestsPage = null;
      if (data.pullRequests.isEmpty) {
        applyPullRequestsPage(
          pendingPullRequests,
          replace: _pendingPullRequestsReplace,
        );
      }
    }
    final pendingRuns = _pendingWorkflowRunsPage;
    if (pendingRuns != null) {
      _pendingWorkflowRunsPage = null;
      if (data.workflowRuns.isEmpty) {
        applyWorkflowRunsPage(
          pendingRuns,
          replace: _pendingWorkflowRunsReplace,
        );
      }
    }
    notifyListeners();
  }

  void startOverviewLoading(GithubOverviewFilter filter) {
    _overviewLoading = true;
    _overviewLoadingFilter = filter;
    _overviewErrors.remove(filter);
    notifyListeners();
  }

  void applyOverview(GithubOverviewFilter filter, GithubOverviewBucket bucket) {
    final data = _dashboard;
    if (data == null) return;
    _dashboard = data.copyWith(
      overview: data.overview.copyWithBucket(filter, bucket),
      loadedAt: DateTime.now(),
    );
    _overviewTotalCounts[filter] = bucket.count;
    _overviewLoading = false;
    _overviewLoadingFilter = null;
    notifyListeners();
  }

  void applyOverviewError(GithubOverviewFilter filter, String message) {
    _overviewErrors[filter] = message;
    _overviewLoading = false;
    _overviewLoadingFilter = null;
    notifyListeners();
  }

  void applyError(String message) {
    _error = message;
    _loading = false;
    notifyListeners();
  }

  void startPageLoading(int tabIndex, {required bool replace}) {
    _pageLoading = true;
    _pageLoadingTab = tabIndex;
    _pageError = null;
    if (replace) {
      if (tabIndex == 1) {
        _issueCursor = null;
        _issueTotalCount = null;
        _issueHasNextPage = true;
      } else if (tabIndex == 2) {
        _pullRequestCursor = null;
        _pullRequestTotalCount = null;
        _pullRequestHasNextPage = true;
      } else if (tabIndex == 3) {
        _workflowRunNextPage = 1;
        _workflowRunTotalCount = null;
        _workflowRunHasNextPage = true;
      }
    }
    notifyListeners();
  }

  /// Whether every item in [pageItems] is already present in
  /// [existing] (matched by [numberOf]). Used to absorb the parallel
  /// startup page load when the dashboard landed first carrying the
  /// tab's items: replacing with the first page would drop items the
  /// dashboard already supplied beyond that page.
  bool _isContainedPage<T>(
    List<T> existing,
    List<T> pageItems,
    int Function(T item) numberOf,
  ) {
    if (existing.isEmpty || pageItems.isEmpty) return false;
    final existingNumbers = existing.map(numberOf).toSet();
    return pageItems.every((item) => existingNumbers.contains(numberOf(item)));
  }

  void applyIssuesPage(
    GithubPage<GithubIssueItem> page, {
    required bool replace,
  }) {
    final data = _dashboard;
    if (data == null) {
      _pendingIssuesPage = page;
      _pendingIssuesReplace = replace;
      _finishPageLoading();
      notifyListeners();
      return;
    }
    if (replace &&
        _isContainedPage(data.issues, page.items, (item) => item.number)) {
      _issueTotalCount = page.totalCount;
      _issueHasNextPage = page.hasNextPage;
      _issueCursor = (page.endCursor?.isEmpty ?? true) ? null : page.endCursor;
      _finishPageLoading();
      notifyListeners();
      return;
    }
    _dashboard = data.copyWith(
      issues: replace
          ? _withPinned(
              existing: data.issues,
              pageItems: page.items,
              pinnedNumbers: _linkedIssueNumbers,
              numberOf: (item) => item.number,
            )
          : [...data.issues, ...page.items],
      loadedAt: DateTime.now(),
    );
    _issueTotalCount = page.totalCount;
    _issueHasNextPage = page.hasNextPage;
    _issueCursor = (page.endCursor?.isEmpty ?? true) ? null : page.endCursor;
    _finishPageLoading();
    notifyListeners();
  }

  void applyPullRequestsPage(
    GithubPage<GithubPullRequestItem> page, {
    required bool replace,
  }) {
    final data = _dashboard;
    if (data == null) {
      _pendingPullRequestsPage = page;
      _pendingPullRequestsReplace = replace;
      _finishPageLoading();
      notifyListeners();
      return;
    }
    if (replace &&
        _isContainedPage(
          data.pullRequests,
          page.items,
          (item) => item.number,
        )) {
      _pullRequestTotalCount = page.totalCount;
      _pullRequestHasNextPage = page.hasNextPage;
      _pullRequestCursor = (page.endCursor?.isEmpty ?? true)
          ? null
          : page.endCursor;
      _finishPageLoading();
      notifyListeners();
      return;
    }
    _dashboard = data.copyWith(
      pullRequests: replace
          ? _withPinned(
              existing: data.pullRequests,
              pageItems: page.items,
              pinnedNumbers: _linkedPullRequestNumbers,
              numberOf: (item) => item.number,
            )
          : [...data.pullRequests, ...page.items],
      loadedAt: DateTime.now(),
    );
    _pullRequestTotalCount = page.totalCount;
    _pullRequestHasNextPage = page.hasNextPage;
    _pullRequestCursor = (page.endCursor?.isEmpty ?? true)
        ? null
        : page.endCursor;
    _finishPageLoading();
    notifyListeners();
  }

  void applyWorkflowRunsPage(
    GithubPage<GithubWorkflowRunItem> page, {
    required bool replace,
  }) {
    final data = _dashboard;
    if (data == null) {
      _pendingWorkflowRunsPage = page;
      _pendingWorkflowRunsReplace = replace;
      _finishPageLoading();
      notifyListeners();
      return;
    }
    if (replace &&
        _isContainedPage(
          data.workflowRuns,
          page.items,
          (item) => item.number,
        )) {
      _workflowRunTotalCount = page.totalCount;
      _workflowRunHasNextPage = page.hasNextPage;
      _workflowRunNextPage = page.nextPage ?? _workflowRunNextPage + 1;
      _finishPageLoading();
      notifyListeners();
      return;
    }
    _dashboard = data.copyWith(
      workflowRuns: replace
          ? page.items
          : [...data.workflowRuns, ...page.items],
      loadedAt: DateTime.now(),
    );
    _workflowRunTotalCount = page.totalCount;
    _workflowRunHasNextPage = page.hasNextPage;
    _workflowRunNextPage = page.nextPage ?? _workflowRunNextPage + 1;
    _finishPageLoading();
    notifyListeners();
  }

  void applyPageError(String message) {
    _pageError = message;
    _pageLoading = false;
    _pageLoadingTab = null;
    notifyListeners();
  }

  /// Merges a replace page load keeping pinned (linked) items that
  /// the page does not contain, ahead of the page items; pins whose
  /// item arrived in the page are dropped.
  List<T> _withPinned<T>({
    required List<T> existing,
    required List<T> pageItems,
    required Set<int> pinnedNumbers,
    required int Function(T item) numberOf,
  }) {
    if (pinnedNumbers.isEmpty) return pageItems;
    final pageNumbers = pageItems.map(numberOf).toSet();
    pinnedNumbers.removeWhere(pageNumbers.contains);
    if (pinnedNumbers.isEmpty) return pageItems;
    return [
      for (final item in existing)
        if (pinnedNumbers.contains(numberOf(item))) item,
      ...pageItems,
    ];
  }

  void _finishPageLoading() {
    _pageError = null;
    _pageLoading = false;
    _pageLoadingTab = null;
  }
}
