import 'package:artisanal/tui.dart' as tui;
import 'package:artisanal_widgets/widgets.dart' as w;

import '../client/client.dart';
import '../models/dashboard_data.dart';
import '../models/display_item.dart';
import '../models/item_kind.dart';
import '../state/notifiers.dart';
import 'layout_mode.dart';
import 'messages.dart';

final class GithubDashboardDetailLoader {
  GithubDashboardDetailLoader({
    required this.client,
    required this.data,
    required this.queue,
    required this.detail,
    required this.detailScrollController,
    required this.setLayoutMode,
    this.onItemRoutePush,
  });

  /// Called after a fetched linked item is selected/opened so the host
  /// can push its item route (with the pre-jump selection for Back).
  final void Function({
    required int tabIndex,
    required int number,
    required bool openComments,
    required int prevTabIndex,
    required int? prevNumber,
  })?
  onItemRoutePush;

  final GithubDashboardClient Function() client;
  final GithubDataNotifier data;
  final GithubQueueNotifier queue;
  final GithubDetailNotifier detail;
  final w.WidgetScrollController detailScrollController;
  final tui.Cmd Function(GithubDashboardLayoutMode mode) setLayoutMode;
  var _diffLoadToken = 0;
  var _diffReviewRequestId = 0;

  bool handlesMessage(tui.Msg msg) {
    return (msg is GithubActionCompletedMsg && msg.reviewItem != null) ||
        msg is GithubCommentsLoadedMsg ||
        msg is GithubCommentsFailedMsg ||
        msg is GithubCommentReactionToggledMsg ||
        msg is GithubCommentReactionFailedMsg ||
        msg is GithubCommitsLoadedMsg ||
        msg is GithubCommitsFailedMsg ||
        msg is GithubReviewCommentsLoadedMsg ||
        msg is GithubReviewCommentsFailedMsg ||
        msg is GithubReviewThreadStatesLoadedMsg ||
        msg is GithubReviewThreadResolvedMsg ||
        msg is GithubReviewThreadFailedMsg ||
        msg is GithubDiffLoadedMsg ||
        msg is GithubDiffChunkLoadedMsg ||
        msg is GithubDiffFinishedMsg ||
        msg is GithubDiffFailedMsg ||
        msg is GithubDiffReviewCommentsLoadedMsg ||
        msg is GithubDiffReviewCommentsFailedMsg ||
        msg is GithubMergeInfoLoadedMsg ||
        msg is GithubMergeInfoFailedMsg ||
        msg is GithubRepositoryLabelsLoadedMsg ||
        msg is GithubRepositoryLabelsFailedMsg ||
        msg is GithubRunDetailLoadedMsg ||
        msg is GithubRunDetailFailedMsg ||
        msg is GithubSearchLoadedMsg ||
        msg is GithubSearchFailedMsg ||
        msg is GithubLinkedItemLoadedMsg ||
        msg is GithubLinkedItemFailedMsg;
  }

  tui.Cmd? handleMessage(tui.Msg msg) {
    if (msg is GithubCommentsLoadedMsg) {
      detail.applyCommentsLoaded(msg.comments);
      return null;
    }
    if (msg is GithubCommentsFailedMsg) {
      detail.applyCommentsError(msg.message);
      return null;
    }
    if (msg is GithubCommentReactionToggledMsg) {
      return reloadComments();
    }
    if (msg is GithubCommentReactionFailedMsg) {
      detail.applyNotice('Reaction failed: ${msg.message}');
      return null;
    }
    if (msg is GithubCommitsLoadedMsg) {
      detail.applyCommitsLoaded(msg.commits);
      return null;
    }
    if (msg is GithubCommitsFailedMsg) {
      detail.applyCommitsError(msg.message);
      return null;
    }
    if (msg is GithubReviewCommentsLoadedMsg) {
      detail.applyReviewCommentsLoaded(msg.comments);
      return _loadReviewThreadStates();
    }
    if (msg is GithubReviewThreadStatesLoadedMsg) {
      detail.applyReviewThreadStates(msg.states);
      return null;
    }
    if (msg is GithubReviewThreadResolvedMsg) {
      detail.applyReviewThreadResolved(msg.rootId, msg.resolved);
      detail.applyNotice(
        msg.resolved ? 'Thread resolved.' : 'Thread reopened.',
      );
      return null;
    }
    if (msg is GithubReviewThreadFailedMsg) {
      detail.applyNotice('Thread update failed: ${msg.message}');
      return null;
    }
    if (msg is GithubReviewCommentsFailedMsg) {
      detail.applyReviewCommentsError(msg.message);
      return null;
    }
    if (msg is GithubDiffLoadedMsg) {
      if (!_isCurrentDiffToken(msg.token)) return null;
      detail.applyDiffLoaded(msg.diff);
      return _loadDiffReviewComments();
    }
    if (msg is GithubDiffChunkLoadedMsg) {
      if (!_isCurrentDiffToken(msg.token)) return null;
      detail.applyDiffChunk(msg.chunk);
      return null;
    }
    if (msg is GithubDiffFinishedMsg) {
      if (!_isCurrentDiffToken(msg.token)) return null;
      detail.applyDiffFinished();
      return _loadDiffReviewComments();
    }
    if (msg is GithubDiffFailedMsg) {
      if (!_isCurrentDiffToken(msg.token)) return null;
      detail.applyDiffError(msg.message);
      return null;
    }
    if (msg is GithubActionCompletedMsg && msg.reviewItem != null) {
      final item = detail.diffItem;
      final submitted = msg.reviewItem!;
      if (item == null ||
          item.repository != submitted.repository ||
          item.number != submitted.number) {
        return null;
      }
      detail.applyActionCompleted(msg.message);
      return _loadDiffReviewComments();
    }
    if (msg is GithubDiffReviewCommentsLoadedMsg) {
      if (!_isCurrentReviewRequest(msg.token, msg.requestId)) return null;
      detail.applyDiffReviewCommentsLoaded(msg.comments);
      return _loadReviewThreadStates();
    }
    if (msg is GithubDiffReviewCommentsFailedMsg) {
      if (!_isCurrentReviewRequest(msg.token, msg.requestId)) return null;
      detail.applyNotice('Could not refresh inline comments: ${msg.message}');
      return null;
    }
    if (msg is GithubMergeInfoLoadedMsg) {
      detail.applyMergeInfoLoaded(msg.info);
      return null;
    }
    if (msg is GithubMergeInfoFailedMsg) {
      detail.applyMergeInfoError(msg.message);
      return null;
    }
    if (msg is GithubRepositoryLabelsLoadedMsg) {
      detail.applyRepositoryLabelsLoaded(msg.labels);
      return null;
    }
    if (msg is GithubRepositoryLabelsFailedMsg) {
      detail.applyRepositoryLabelsError(msg.message);
      return null;
    }
    if (msg is GithubRunDetailLoadedMsg) {
      detail.applyRunDetailLoaded(msg.detail);
      return null;
    }
    if (msg is GithubRunDetailFailedMsg) {
      detail.applyRunDetailError(msg.message);
      return null;
    }
    if (msg is GithubSearchLoadedMsg) {
      queue.applySearchResults(msg.query, msg.results, msg.hasMore);
      return null;
    }
    if (msg is GithubSearchFailedMsg) {
      queue.applySearchError(msg.query, msg.message);
      return null;
    }
    if (msg is GithubLinkedItemLoadedMsg) {
      final isPull = msg.pullRequest != null;
      final number = isPull ? msg.pullRequest!.number : msg.issue!.number;
      final prevTabIndex = queue.tabIndex;
      final prevNumber = queue.selectedItem?.number;
      if (isPull) {
        data.applyLinkedPullRequest(msg.pullRequest!);
      } else {
        data.applyLinkedIssue(msg.issue!);
      }
      // The queue caches its own dashboard reference; re-point it at
      // the updated data before selecting (same sync as page loads).
      queue.batchApply(dashboard: () => data.dashboard);
      queue.switchTab(isPull ? 2 : 1);
      final index = queue.visibleItems.indexWhere(
        (item) => item.number == number,
      );
      if (index >= 0) queue.moveToSettled(index);
      final result = openSelectedComments();
      onItemRoutePush?.call(
        tabIndex: isPull ? 2 : 1,
        number: number,
        openComments: true,
        prevTabIndex: prevTabIndex,
        prevNumber: prevNumber,
      );
      return result;
    }
    if (msg is GithubLinkedItemFailedMsg) {
      detail.applyNotice(
        'Could not open linked ${msg.isPullRequest ? 'PR' : 'issue'} '
        '#${msg.number}: ${msg.message}',
      );
      return null;
    }
    return null;
  }

  bool get diffTabActive {
    final item = queue.selectedItem;
    return item != null && _isActiveDetailItem(item, detail.diffItem);
  }

  bool get runTabActive {
    final item = queue.selectedItem;
    return item != null && _isActiveDetailItem(item, detail.runDetailItem);
  }

  tui.Cmd openSelectedUrl() {
    final item = queue.selectedItem;
    final url = item?.url ?? data.dashboard?.repository.url;
    if (url == null || url.isEmpty) return tui.Cmd.none();
    return _openUrl(url);
  }

  /// Opens an arbitrary URL in the system browser.
  tui.Cmd openUrl(String url) => _openUrl(url);

  tui.Cmd _openUrl(String url) {
    return tui.Cmd.openUrl(
      url,
      onComplete: (result) => result.success
          ? const GithubOpenedUrlMsg()
          : const GithubActionFailedMsg('Could not open the browser.'),
    );
  }

  tui.Cmd openSelectedDetail() {
    final item = queue.selectedItem;
    if (item == null) return tui.Cmd.none();
    if (item.target == GithubDisplayTarget.workflowRun) {
      return openSelectedRunDetail(focus: true);
    }
    return setLayoutMode(GithubDashboardLayoutMode.focused);
  }

  bool _isCurrentReviewRequest(int token, int requestId) =>
      token == _diffLoadToken &&
      requestId == _diffReviewRequestId &&
      detail.diffItem != null;

  tui.Cmd? _loadDiffReviewComments() {
    final item = detail.diffItem;
    final token = _diffLoadToken;
    final repository = data.repositoryFor(item);
    if (item == null ||
        repository == null ||
        item.target != GithubDisplayTarget.pullRequest) {
      return null;
    }
    final requestId = ++_diffReviewRequestId;
    return tui.Cmd(() async {
      try {
        final comments = await client().loadPullRequestReviewComments(
          repository: repository,
          number: item.number,
        );
        return GithubDiffReviewCommentsLoadedMsg(
          comments,
          token: token,
          requestId: requestId,
        );
      } catch (error) {
        return GithubDiffReviewCommentsFailedMsg(
          error.toString(),
          token: token,
          requestId: requestId,
        );
      }
    });
  }

  /// Best-effort thread-state load for the currently open PR (diff or
  /// review tab). Failures degrade to an empty map: badges/toggle hide.
  tui.Cmd? _loadReviewThreadStates() {
    final item = detail.diffItem ?? detail.reviewCommentsItem;
    final repository = data.repositoryFor(item);
    if (item == null ||
        repository == null ||
        item.target != GithubDisplayTarget.pullRequest) {
      return null;
    }
    return tui.Cmd(() async {
      try {
        return GithubReviewThreadStatesLoadedMsg(
          await client().loadPullRequestReviewThreadStates(
            repository: repository,
            number: item.number,
          ),
        );
      } catch (_) {
        return const GithubReviewThreadStatesLoadedMsg(
          <String, GithubReviewThreadState>{},
        );
      }
    });
  }

  /// Toggles resolution for the thread rooted at [rootCommentId].
  tui.Cmd toggleReviewThreadResolved(String rootCommentId) {
    final state = detail.reviewThreadStates[rootCommentId];
    if (state == null) {
      detail.applyNotice('Thread state unavailable.');
      return tui.Cmd.none();
    }
    final resolved = !state.isResolved;
    return tui.Cmd(() async {
      try {
        await client().setReviewThreadResolved(
          threadNodeId: state.nodeId,
          resolved: resolved,
        );
        return GithubReviewThreadResolvedMsg(rootCommentId, resolved);
      } catch (error) {
        return GithubReviewThreadFailedMsg(error.toString());
      }
    });
  }

  tui.Cmd openSelectedDiff() {
    final item = queue.selectedItem;
    final repository = data.repositoryFor(item);
    if (item == null ||
        repository == null ||
        item.target != GithubDisplayTarget.pullRequest) {
      return tui.Cmd.none();
    }
    detail.openDiff(item);
    final token = ++_diffLoadToken;
    detailScrollController.jumpTo(0);
    final activeClient = client();
    if (activeClient is GithubPullRequestDiffStreamingClient) {
      final streamingClient =
          activeClient as GithubPullRequestDiffStreamingClient;
      return tui.Cmd.listen<GithubPullRequestDiffChunk>(
        streamingClient.loadPullRequestDiffChunks(
          repository: repository,
          number: item.number,
        ),
        onData: (chunk) => GithubDiffChunkLoadedMsg(chunk, token: token),
        onError: (error, _) =>
            GithubDiffFailedMsg(error.toString(), token: token),
        onDone: () => GithubDiffFinishedMsg(token: token),
      );
    }
    return tui.Cmd(() async {
      try {
        final diff = await activeClient.loadPullRequestDiff(
          repository: repository,
          number: item.number,
        );
        return GithubDiffLoadedMsg(diff, token: token);
      } catch (error) {
        return GithubDiffFailedMsg(error.toString(), token: token);
      }
    });
  }

  bool _isCurrentDiffToken(int? token) {
    return token == null || token == _diffLoadToken;
  }

  tui.Cmd openSelectedRunDetail({bool focus = false}) {
    final item = queue.selectedItem;
    final repository = data.repositoryFor(item);
    final databaseId = item?.workflowRunDatabaseId;
    if (item == null ||
        repository == null ||
        item.target != GithubDisplayTarget.workflowRun ||
        databaseId == null ||
        databaseId == 0) {
      return tui.Cmd.none();
    }
    detail.openRunDetail(item);
    if (focus) setLayoutMode(GithubDashboardLayoutMode.focused);
    detailScrollController.jumpTo(0);
    return tui.Cmd(() async {
      try {
        final runDetail = await client().loadWorkflowRunDetail(
          repository: repository,
          databaseId: databaseId,
        );
        return GithubRunDetailLoadedMsg(runDetail);
      } catch (error) {
        return GithubRunDetailFailedMsg(error.toString());
      }
    });
  }

  /// Reloads the open comments pane without toggling it closed
  /// (used after reaction toggles).
  tui.Cmd reloadComments() {
    final item = detail.commentsItem;
    final repository = data.repositoryFor(item);
    final kind = _kindFor(item);
    if (item == null || repository == null || kind == null) {
      return tui.Cmd.none();
    }
    return tui.Cmd(() async {
      try {
        final comments = await client().loadComments(
          repository: repository,
          kind: kind,
          number: item.number,
        );
        return GithubCommentsLoadedMsg(comments);
      } catch (error) {
        return GithubCommentsFailedMsg(error.toString());
      }
    });
  }

  tui.Cmd openSelectedComments() {
    final item = queue.selectedItem;
    if (item != null && _isActiveDetailItem(item, detail.commentsItem)) {
      detail.closeComments();
      return tui.Cmd.none();
    }
    final repository = data.repositoryFor(item);
    final kind = _kindFor(item);
    if (item == null || repository == null || kind == null) {
      return tui.Cmd.none();
    }
    detail.openComments(item);
    detailScrollController.jumpTo(0);
    return tui.Cmd(() async {
      try {
        final comments = await client().loadComments(
          repository: repository,
          kind: kind,
          number: item.number,
        );
        return GithubCommentsLoadedMsg(comments);
      } catch (error) {
        return GithubCommentsFailedMsg(error.toString());
      }
    });
  }

  tui.Cmd openSelectedReviewComments() {
    final item = queue.selectedItem;
    final repository = data.repositoryFor(item);
    if (item == null ||
        repository == null ||
        item.target != GithubDisplayTarget.pullRequest) {
      return tui.Cmd.none();
    }
    detail.openReviewComments(item);
    detailScrollController.jumpTo(0);
    return tui.Cmd(() async {
      try {
        final comments = await client().loadPullRequestReviewComments(
          repository: repository,
          number: item.number,
        );
        return GithubReviewCommentsLoadedMsg(comments);
      } catch (error) {
        return GithubReviewCommentsFailedMsg(error.toString());
      }
    });
  }

  tui.Cmd openSelectedCommits() {
    final item = queue.selectedItem;
    final repository = data.repositoryFor(item);
    if (item == null ||
        repository == null ||
        item.target != GithubDisplayTarget.pullRequest) {
      return tui.Cmd.none();
    }
    detail.openCommits(item);
    detailScrollController.jumpTo(0);
    return tui.Cmd(() async {
      try {
        final commits = await client().loadPullRequestCommits(
          repository: repository,
          number: item.number,
        );
        return GithubCommitsLoadedMsg(commits);
      } catch (error) {
        return GithubCommitsFailedMsg(error.toString());
      }
    });
  }

  tui.Cmd openSelectedMergeInfo() {
    final item = queue.selectedItem;
    final repository = data.repositoryFor(item);
    if (item == null ||
        repository == null ||
        item.target != GithubDisplayTarget.pullRequest) {
      return tui.Cmd.none();
    }
    detail.openMergeInfo(item);
    detailScrollController.jumpTo(0);
    return tui.Cmd(() async {
      try {
        final info = await client().loadPullRequestMergeInfo(
          repository: repository,
          number: item.number,
        );
        return GithubMergeInfoLoadedMsg(info);
      } catch (error) {
        return GithubMergeInfoFailedMsg(error.toString());
      }
    });
  }

  tui.Cmd openSelectedRepositoryLabels() {
    final item = queue.selectedItem;
    final repository = data.repositoryFor(item);
    if (item == null || repository == null || !item.supportsIssueActions) {
      return tui.Cmd.none();
    }
    detail.openRepositoryLabels(item);
    detailScrollController.jumpTo(0);
    return tui.Cmd(() async {
      try {
        final labels = await client().loadRepositoryLabels(
          repository: repository,
        );
        return GithubRepositoryLabelsLoadedMsg(item, labels);
      } catch (error) {
        return GithubRepositoryLabelsFailedMsg(error.toString());
      }
    });
  }

  tui.Cmd? changeDetailTab(int index) {
    final item = queue.selectedItem;
    if (item == null) return tui.Cmd.none();
    if (item.target == GithubDisplayTarget.pullRequest) {
      return switch (index) {
        1 => openSelectedCommits(),
        2 => openSelectedDiff(),
        3 => openSelectedReviewComments(),
        _ => openSelectedComments(),
      };
    }
    if (item.target == GithubDisplayTarget.workflowRun) {
      return openSelectedRunDetail();
    }
    if (item.supportsIssueActions) {
      return openSelectedComments();
    }
    return tui.Cmd.none();
  }

  tui.Cmd closeDetail() {
    detail.closeDetail();
    return tui.Cmd.none();
  }

  tui.Cmd closeDiff() {
    detail.closeDiff();
    return tui.Cmd.none();
  }

  tui.Cmd closeRunDetail() {
    detail.closeRunDetail();
    return tui.Cmd.none();
  }

  tui.Cmd closeComments() {
    detail.closeComments();
    return tui.Cmd.none();
  }

  tui.Cmd closeMergeInfo() {
    detail.closeMergeInfo();
    return tui.Cmd.none();
  }

  tui.Cmd closeRepositoryLabels() {
    detail.closeRepositoryLabels();
    return tui.Cmd.none();
  }

  tui.Cmd openSearch() {
    // If search results are already shown, clear instead.
    if (queue.isSearchActive) {
      queue.clearSearch();
      return tui.Cmd.none();
    }
    detail.openSearch();
    return tui.Cmd.none();
  }

  tui.Cmd closeSearch() {
    detail.closeSearch();
    return tui.Cmd.none();
  }

  tui.Cmd openHelp() {
    detail.openHelp();
    return tui.Cmd.none();
  }

  tui.Cmd closeHelp() {
    detail.closeHelp();
    return tui.Cmd.none();
  }

  GithubSearchScopeMode _searchScopeMode = GithubSearchScopeMode.target;

  GithubDashboardScope _scopeForMode(
    GithubSearchScopeMode mode,
    GithubDashboardData dashboard,
  ) {
    final resolved = dashboard.resolvedScope;
    return switch (mode) {
      GithubSearchScopeMode.target => resolved,
      GithubSearchScopeMode.owner => switch (resolved.kind) {
        GithubDashboardScopeKind.repository =>
          GithubDashboardScope.organization(
            resolved.repository!.split('/').first,
          ),
        GithubDashboardScopeKind.user ||
        GithubDashboardScopeKind.organization => resolved,
      },
      GithubSearchScopeMode.global => const GithubDashboardScope.user('@me'),
    };
  }

  tui.Cmd submitSearch(
    String query, {
    GithubSearchScopeMode mode = GithubSearchScopeMode.target,
  }) {
    detail.closeSearch();
    final trimmed = query.trim();
    if (trimmed.isEmpty) return tui.Cmd.none();
    final dashboard = data.dashboard;
    if (dashboard == null) return tui.Cmd.none();
    _searchScopeMode = mode;
    final scope = _scopeForMode(mode, dashboard);
    queue.openSearch(trimmed);
    detailScrollController.jumpTo(0);
    return tui.Cmd(() async {
      try {
        final result = await client().searchIssuesAndPrs(
          scope: scope,
          query: trimmed,
          limit: 20,
          page: 1,
        );
        return GithubSearchLoadedMsg(trimmed, result.bucket, result.hasMore);
      } catch (error) {
        return GithubSearchFailedMsg(trimmed, error.toString());
      }
    });
  }

  tui.Cmd loadNextSearchPage() {
    final trimmed = queue.searchQuery;
    if (trimmed == null || trimmed.isEmpty) return tui.Cmd.none();
    final dashboard = data.dashboard;
    if (dashboard == null) return tui.Cmd.none();
    final scope = _scopeForMode(_searchScopeMode, dashboard);
    if (!queue.searchHasMore || queue.searchPageLoading) return tui.Cmd.none();
    queue.startSearchNextPage();
    return tui.Cmd(() async {
      try {
        final result = await client().searchIssuesAndPrs(
          scope: scope,
          query: trimmed,
          limit: 20,
          page: queue.searchPage,
        );
        return GithubSearchLoadedMsg(trimmed, result.bucket, result.hasMore);
      } catch (error) {
        return GithubSearchFailedMsg(trimmed, error.toString());
      }
    });
  }

  GithubItemKind? _kindFor(GithubDisplayItem? item) {
    if (item == null) return null;
    return switch (item.target) {
      GithubDisplayTarget.issue => GithubItemKind.issue,
      GithubDisplayTarget.pullRequest => GithubItemKind.pullRequest,
      GithubDisplayTarget.workflowRun => null,
    };
  }

  bool _isActiveDetailItem(GithubDisplayItem item, GithubDisplayItem? detail) {
    return detail != null &&
        detail.target == item.target &&
        detail.number == item.number &&
        (item.repository.isEmpty ||
            detail.repository.isEmpty ||
            item.repository == detail.repository);
  }
}
