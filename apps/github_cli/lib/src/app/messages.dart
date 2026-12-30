import 'package:artisanal/tui.dart' as tui;

import '../models/dashboard_data.dart';
import '../models/display_item.dart';

final class GithubQueueEndReachedMsg extends tui.Msg {
  const GithubQueueEndReachedMsg();
}

/// Periodic inbox-badge refresh tick (dashboard timer).
final class GithubInboxBadgePollMsg extends tui.Msg {
  const GithubInboxBadgePollMsg();
}

final class GithubDashboardLoadedMsg extends tui.Msg {
  const GithubDashboardLoadedMsg(this.dashboard);

  final GithubDashboardData dashboard;
}

final class GithubDashboardFailedMsg extends tui.Msg {
  const GithubDashboardFailedMsg(this.message);

  final String message;
}

final class GithubOverviewLoadedMsg extends tui.Msg {
  const GithubOverviewLoadedMsg(this.filter, this.bucket);

  final GithubOverviewFilter filter;
  final GithubOverviewBucket bucket;
}

final class GithubOverviewFailedMsg extends tui.Msg {
  const GithubOverviewFailedMsg(this.filter, this.message);

  final GithubOverviewFilter filter;
  final String message;
}

final class GithubIssuesPageLoadedMsg extends tui.Msg {
  const GithubIssuesPageLoadedMsg(this.page, {required this.replace});

  final GithubPage<GithubIssueItem> page;
  final bool replace;
}

final class GithubPullRequestsPageLoadedMsg extends tui.Msg {
  const GithubPullRequestsPageLoadedMsg(this.page, {required this.replace});

  final GithubPage<GithubPullRequestItem> page;
  final bool replace;
}

final class GithubPullRequestLoadedMsg extends tui.Msg {
  const GithubPullRequestLoadedMsg(this.pullRequest);

  final GithubPullRequestItem pullRequest;
}

final class GithubPullRequestFailedMsg extends tui.Msg {
  const GithubPullRequestFailedMsg(this.message);

  final String message;
}

final class GithubWorkflowRunsPageLoadedMsg extends tui.Msg {
  const GithubWorkflowRunsPageLoadedMsg(this.page, {required this.replace});

  final GithubPage<GithubWorkflowRunItem> page;
  final bool replace;
}

final class GithubPageFailedMsg extends tui.Msg {
  const GithubPageFailedMsg(this.tabIndex, this.message);

  final int tabIndex;
  final String message;
}

final class GithubOpenedUrlMsg extends tui.Msg {
  const GithubOpenedUrlMsg();
}

final class GithubCommentsLoadedMsg extends tui.Msg {
  const GithubCommentsLoadedMsg(this.comments);

  final List<GithubCommentItem> comments;
}

final class GithubCommentReactionToggledMsg extends tui.Msg {
  const GithubCommentReactionToggledMsg(this.commentId);

  final int commentId;
}

final class GithubCommentReactionFailedMsg extends tui.Msg {
  const GithubCommentReactionFailedMsg(this.message);

  final String message;
}

final class GithubCommentsFailedMsg extends tui.Msg {
  const GithubCommentsFailedMsg(this.message);

  final String message;
}

final class GithubReviewCommentsLoadedMsg extends tui.Msg {
  const GithubReviewCommentsLoadedMsg(this.comments);

  final List<GithubPullRequestReviewComment> comments;
}

final class GithubReviewCommentsFailedMsg extends tui.Msg {
  const GithubReviewCommentsFailedMsg(this.message);

  final String message;
}

final class GithubNotificationsLoadedMsg extends tui.Msg {
  const GithubNotificationsLoadedMsg(this.notifications);

  final List<GithubNotificationItem> notifications;
}

final class GithubNotificationsFailedMsg extends tui.Msg {
  const GithubNotificationsFailedMsg(this.message);

  final String message;
}

/// A notification was marked done ([done] true) or read (false).
final class GithubNotificationMarkedMsg extends tui.Msg {
  const GithubNotificationMarkedMsg(this.threadId, {required this.done});

  final String threadId;
  final bool done;
}

final class GithubNotificationActionFailedMsg extends tui.Msg {
  const GithubNotificationActionFailedMsg(this.message);

  final String message;
}

final class GithubAssignablesLoadedMsg extends tui.Msg {
  const GithubAssignablesLoadedMsg(this.users);

  final List<String> users;
}

final class GithubAssignablesFailedMsg extends tui.Msg {
  const GithubAssignablesFailedMsg(this.message);

  final String message;
}

final class GithubAssigneesChangedMsg extends tui.Msg {
  const GithubAssigneesChangedMsg();
}

final class GithubItemEditedMsg extends tui.Msg {
  const GithubItemEditedMsg(this.message);

  final String message;
}

final class GithubIssueCreatedMsg extends tui.Msg {
  const GithubIssueCreatedMsg(this.issue);

  final GithubIssueItem issue;
}

final class GithubRepoEntriesLoadedMsg extends tui.Msg {
  const GithubRepoEntriesLoadedMsg(this.path, this.entries);

  final String path;
  final List<GithubRepoEntry> entries;
}

final class GithubRepoFileLoadedMsg extends tui.Msg {
  const GithubRepoFileLoadedMsg(this.name, this.text);

  final String name;
  final String text;
}

final class GithubRepoBrowserFailedMsg extends tui.Msg {
  const GithubRepoBrowserFailedMsg(this.message);

  final String message;
}

final class GithubCodeSearchLoadedMsg extends tui.Msg {
  const GithubCodeSearchLoadedMsg(this.results);

  final List<GithubCodeSearchItem> results;
}

final class GithubCodeSearchFailedMsg extends tui.Msg {
  const GithubCodeSearchFailedMsg(this.message);

  final String message;
}

final class GithubCommitDetailLoadedMsg extends tui.Msg {
  const GithubCommitDetailLoadedMsg(this.detail);

  final GithubCommitDetail detail;
}

final class GithubCommitDetailFailedMsg extends tui.Msg {
  const GithubCommitDetailFailedMsg(this.message);

  final String message;
}

final class GithubWorkflowDispatchedMsg extends tui.Msg {
  const GithubWorkflowDispatchedMsg(this.workflowName);

  final String workflowName;
}

final class GithubReleasesLoadedMsg extends tui.Msg {
  const GithubReleasesLoadedMsg(this.releases);

  final List<GithubRelease> releases;
}

final class GithubReleasesFailedMsg extends tui.Msg {
  const GithubReleasesFailedMsg(this.message);

  final String message;
}

/// An item fetched by number for a markdown link jump (exactly one of
/// [issue]/[pullRequest] is set).
final class GithubLinkedItemLoadedMsg extends tui.Msg {
  const GithubLinkedItemLoadedMsg({this.issue, this.pullRequest});

  final GithubIssueItem? issue;
  final GithubPullRequestItem? pullRequest;
}

final class GithubLinkedItemFailedMsg extends tui.Msg {
  const GithubLinkedItemFailedMsg(
    this.message,
    this.number,
    this.isPullRequest,
  );

  final String message;
  final int number;
  final bool isPullRequest;
}

final class GithubRunLogsLoadedMsg extends tui.Msg {
  const GithubRunLogsLoadedMsg(this.text);

  final String text;
}

final class GithubRunLogsFailedMsg extends tui.Msg {
  const GithubRunLogsFailedMsg(this.message);

  final String message;
}

final class GithubReviewThreadStatesLoadedMsg extends tui.Msg {
  const GithubReviewThreadStatesLoadedMsg(this.states);

  final Map<String, GithubReviewThreadState> states;
}

final class GithubReviewThreadResolvedMsg extends tui.Msg {
  const GithubReviewThreadResolvedMsg(this.rootId, this.resolved);

  final String rootId;
  final bool resolved;
}

final class GithubReviewThreadFailedMsg extends tui.Msg {
  const GithubReviewThreadFailedMsg(this.message);

  final String message;
}

final class GithubCommitsLoadedMsg extends tui.Msg {
  const GithubCommitsLoadedMsg(this.commits);

  final List<GithubPullRequestCommit> commits;
}

final class GithubCommitsFailedMsg extends tui.Msg {
  const GithubCommitsFailedMsg(this.message);

  final String message;
}

final class GithubDiffLoadedMsg extends tui.Msg {
  const GithubDiffLoadedMsg(this.diff, {this.token});

  final String diff;
  final int? token;
}

final class GithubDiffChunkLoadedMsg extends tui.Msg {
  const GithubDiffChunkLoadedMsg(this.chunk, {required this.token});

  final GithubPullRequestDiffChunk chunk;
  final int token;
}

final class GithubDiffFinishedMsg extends tui.Msg {
  const GithubDiffFinishedMsg({required this.token});

  final int token;
}

final class GithubDiffFailedMsg extends tui.Msg {
  const GithubDiffFailedMsg(this.message, {this.token});

  final String message;
  final int? token;
}

final class GithubDiffReviewCommentsLoadedMsg extends tui.Msg {
  const GithubDiffReviewCommentsLoadedMsg(
    this.comments, {
    required this.token,
    required this.requestId,
  });

  final List<GithubPullRequestReviewComment> comments;
  final int token;
  final int requestId;
}

final class GithubDiffReviewCommentsFailedMsg extends tui.Msg {
  const GithubDiffReviewCommentsFailedMsg(
    this.message, {
    required this.token,
    required this.requestId,
  });

  final String message;
  final int token;
  final int requestId;
}

final class GithubMergeInfoLoadedMsg extends tui.Msg {
  const GithubMergeInfoLoadedMsg(this.info);

  final GithubPullRequestMergeInfo info;
}

final class GithubMergeInfoFailedMsg extends tui.Msg {
  const GithubMergeInfoFailedMsg(this.message);

  final String message;
}

final class GithubRepositoryLabelsLoadedMsg extends tui.Msg {
  const GithubRepositoryLabelsLoadedMsg(this.item, this.labels);

  final GithubDisplayItem item;
  final List<GithubRepositoryLabel> labels;
}

final class GithubRepositoryLabelsFailedMsg extends tui.Msg {
  const GithubRepositoryLabelsFailedMsg(this.message);

  final String message;
}

final class GithubRunDetailLoadedMsg extends tui.Msg {
  const GithubRunDetailLoadedMsg(this.detail);

  final GithubWorkflowRunDetail detail;
}

final class GithubRunDetailFailedMsg extends tui.Msg {
  const GithubRunDetailFailedMsg(this.message);

  final String message;
}

final class GithubSearchLoadedMsg extends tui.Msg {
  const GithubSearchLoadedMsg(this.query, this.results, this.hasMore);

  final String query;
  final GithubOverviewBucket results;
  final bool hasMore;
}

final class GithubSearchFailedMsg extends tui.Msg {
  const GithubSearchFailedMsg(this.query, this.message);

  final String query;
  final String message;
}

final class GithubActionCompletedMsg extends tui.Msg {
  const GithubActionCompletedMsg(this.message, {this.reviewItem});

  final String message;
  final GithubDisplayItem? reviewItem;
}

final class GithubActionFailedMsg extends tui.Msg {
  const GithubActionFailedMsg(this.message);

  final String message;
}

final class GithubBranchesLoadedMsg extends tui.Msg {
  const GithubBranchesLoadedMsg(this.branches);

  final List<String> branches;
}

final class GithubBranchesFailedMsg extends tui.Msg {
  const GithubBranchesFailedMsg(this.message);

  final String message;
}

final class GithubPullRequestCreatedMsg extends tui.Msg {
  const GithubPullRequestCreatedMsg(this.item);

  final GithubPullRequestItem item;
}
