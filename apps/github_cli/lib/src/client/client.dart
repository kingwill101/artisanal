import '../models/dashboard_data.dart';
import '../models/item_kind.dart';
import 'json.dart';

/// Parses one `reviewThreads` GraphQL connection page into resolution
/// states keyed by root comment database id.
Map<String, GithubReviewThreadState> githubReviewThreadStatesFromConnection(
  Object? connection,
) {
  final result = <String, GithubReviewThreadState>{};
  for (final node in ghList(ghMap(connection)['nodes'])) {
    final thread = ghMap(node);
    final comments = ghList(ghMap(thread['comments'])['nodes']);
    if (comments.isEmpty) continue;
    final rootDatabaseId = ghInt(ghMap(comments.first)['databaseId']);
    if (rootDatabaseId <= 0) continue;
    result[rootDatabaseId.toString()] = GithubReviewThreadState(
      nodeId: ghString(thread['id']),
      isResolved: thread['isResolved'] == true,
    );
  }
  return result;
}

abstract interface class GithubDashboardClient {
  Future<GithubDashboardData> loadDashboard({
    String? repository,
    String? owner,
    int limit = 20,
  });

  Future<GithubOverviewBucket> loadOverview({
    required GithubDashboardScope scope,
    required GithubOverviewFilter filter,
    required int limit,
  });

  Future<GithubPage<GithubIssueItem>> loadIssuesPage({
    required String repository,
    required int first,
    String? after,
  });

  Future<GithubPage<GithubPullRequestItem>> loadPullRequestsPage({
    required String repository,
    required int first,
    String? after,
  });

  Future<GithubPullRequestItem> loadPullRequest({
    required String repository,
    required int number,
  });

  Future<GithubPage<GithubWorkflowRunItem>> loadWorkflowRunsPage({
    required String repository,
    required int first,
    required int page,
  });

  Future<List<GithubCommentItem>> loadComments({
    required String repository,
    required GithubItemKind kind,
    required int number,
  });

  Future<List<GithubPullRequestReviewComment>> loadPullRequestReviewComments({
    required String repository,
    required int number,
  });

  Future<List<GithubPullRequestCommit>> loadPullRequestCommits({
    required String repository,
    required int number,
  });

  Future<String> loadPullRequestDiff({
    required String repository,
    required int number,
  });

  Future<GithubPullRequestMergeInfo> loadPullRequestMergeInfo({
    required String repository,
    required int number,
  });

  /// Thread resolution states keyed by root comment database id.
  /// Defaults to unsupported so existing fake clients keep compiling.
  Future<Map<String, GithubReviewThreadState>>
  loadPullRequestReviewThreadStates({
    required String repository,
    required int number,
  }) => throw UnimplementedError();

  /// Resolves or unresolves a review thread by GraphQL node id.
  Future<void> setReviewThreadResolved({
    required String threadNodeId,
    required bool resolved,
  }) => throw UnimplementedError();

  /// The authenticated user's unread notifications inbox (newest first).
  Future<List<GithubNotificationItem>> loadNotifications() =>
      throw UnimplementedError();

  /// Marks one notification thread read.
  Future<void> markNotificationRead(String threadId) =>
      throw UnimplementedError();

  /// Marks one notification thread done (removes it from the inbox).
  Future<void> markNotificationDone(String threadId) =>
      throw UnimplementedError();

  /// Submits a review verdict (approve / request changes / comment).
  Future<void> submitPullRequestReview({
    required String repository,
    required int number,
    required GithubReviewEvent event,
    required String body,
  }) => throw UnimplementedError();

  /// Re-runs a workflow run (failed jobs only when [failedOnly]).
  Future<void> rerunWorkflowRun({
    required String repository,
    required int runDatabaseId,
    required bool failedOnly,
  }) => throw UnimplementedError();

  /// Cancels an in-progress workflow run.
  Future<void> cancelWorkflowRun({
    required String repository,
    required int runDatabaseId,
  }) => throw UnimplementedError();

  /// Plain-text logs for one job of a workflow run.
  Future<String> loadWorkflowRunJobLogs({
    required String repository,
    required int runDatabaseId,
    required int jobDatabaseId,
  }) => throw UnimplementedError();

  /// Logins that can be assigned to issues/PRs in [repository].
  Future<List<String>> loadAssignableUsers({required String repository}) =>
      throw UnimplementedError();

  /// Adds/removes assignees on an issue or PR (replace-delta semantics).
  Future<void> setAssignees({
    required String repository,
    required GithubItemKind kind,
    required int number,
    required List<String> add,
    required List<String> remove,
  }) => throw UnimplementedError();

  /// Lists one directory of a repository at [ref] (default branch when
  /// empty). [path] is '' for the repository root.
  Future<List<GithubRepoEntry>> loadRepoContents({
    required String repository,
    String path = '',
    String ref = '',
  }) => throw UnimplementedError();

  /// Loads one text file from a repository at [ref].
  Future<String> loadRepoFile({
    required String repository,
    required String path,
    String ref = '',
  }) => throw UnimplementedError();

  /// Searches code across GitHub (REST search/code).
  Future<List<GithubCodeSearchItem>> searchCode({
    required String query,
    int limit = 20,
  }) => throw UnimplementedError();

  /// Edits an issue/PR title and/or body (null fields unchanged).
  Future<void> editItem({
    required String repository,
    required GithubItemKind kind,
    required int number,
    String? title,
    String? body,
  }) => throw UnimplementedError();

  /// Full commit detail (message + per-file patches) by SHA.
  Future<GithubCommitDetail> loadCommitDetail({
    required String repository,
    required String sha,
  }) => throw UnimplementedError();

  /// Dispatches a workflow (by id or filename) on [ref].
  Future<void> dispatchWorkflow({
    required String repository,
    required String workflowId,
    required String ref,
  }) => throw UnimplementedError();

  /// Recent releases of a repository (newest first).
  Future<List<GithubRelease>> loadReleases({required String repository}) =>
      throw UnimplementedError();

  /// Loads one issue by number (linked items may not be in any loaded
  /// page).
  Future<GithubIssueItem> loadIssue({
    required String repository,
    required int number,
  }) => throw UnimplementedError();

  /// Creates an issue and returns the created item.
  Future<GithubIssueItem> createIssue({
    required String repository,
    required String title,
    required String body,
    List<String> labels = const [],
    List<String> assignees = const [],
  }) => throw UnimplementedError();

  Future<GithubWorkflowRunDetail> loadWorkflowRunDetail({
    required String repository,
    required int databaseId,
  });

  Future<void> addComment({
    required String repository,
    required GithubItemKind kind,
    required int number,
    required String body,
  });

  Future<GithubPullRequestReviewComment> addPullRequestReviewComment({
    required String repository,
    required int number,
    required String commitId,
    required String path,
    required int line,
    required String side,
    required String body,
    int? startLine,
    String? startSide,
  });

  Future<void> addLabels({
    required String repository,
    required GithubItemKind kind,
    required int number,
    required List<String> labels,
  });

  Future<void> removeLabels({
    required String repository,
    required GithubItemKind kind,
    required int number,
    required List<String> labels,
  });

  Future<void> mergePullRequest({
    required String repository,
    required int number,
    required GithubPullRequestMergeAction action,
  });

  Future<void> closePullRequest({
    required String repository,
    required int number,
  });

  /// Toggles the viewer's thumbs-up reaction on an issue/PR comment.
  Future<List<String>> loadBranches({required String repository});

  Future<GithubPullRequestItem> createPullRequest({
    required String repository,
    required String headBranch,
    required String title,
    required String body,
    bool draft = false,
  });

  Future<void> toggleCommentReaction({
    required String repository,
    required int commentId,
  });

  Future<void> closeIssue({required String repository, required int number});

  Future<void> reopenIssue({required String repository, required int number});

  Future<void> reopenPullRequest({
    required String repository,
    required int number,
  });

  Future<void> togglePullRequestDraft({
    required String repository,
    required int number,
    required bool isDraft,
  });

  Future<List<GithubRepositoryLabel>> loadRepositoryLabels({
    required String repository,
  });

  Future<({GithubOverviewBucket bucket, bool hasMore})> searchIssuesAndPrs({
    required GithubDashboardScope scope,
    required String query,
    required int limit,
    required int page,
  });
}

abstract interface class GithubPullRequestDiffStreamingClient {
  Stream<GithubPullRequestDiffChunk> loadPullRequestDiffChunks({
    required String repository,
    required int number,
  });
}

final class GhCliException implements Exception {
  const GhCliException(this.message);

  final String message;

  @override
  String toString() => message;
}

const repositoryCountsQuery = r'''
query RepositoryCounts($owner: String!, $name: String!) {
  repository(owner: $owner, name: $name) {
    issues(states: OPEN) { totalCount }
    pullRequests(states: OPEN) { totalCount }
  }
}
''';

const issuesPageQuery = r'''
query RepoIssues($owner: String!, $name: String!, $first: Int!, $after: String) {
  repository(owner: $owner, name: $name) {
    issues(states: OPEN, first: $first, after: $after, orderBy: {field: UPDATED_AT, direction: DESC}) {
      totalCount
      nodes {
        number
        title
        body
        url
        author { login avatarUrl }
        labels(first: 20) { nodes { name color } }
        comments { totalCount }
        assignees(first: 20) { nodes { login } }
        updatedAt
      }
      pageInfo { hasNextPage endCursor }
    }
  }
}
''';

const pullRequestsPageQuery = r'''
query RepoPullRequests($owner: String!, $name: String!, $first: Int!, $after: String) {
  repository(owner: $owner, name: $name) {
    pullRequests(states: OPEN, first: $first, after: $after, orderBy: {field: UPDATED_AT, direction: DESC}) {
      totalCount
      nodes {
        number
        title
        body
        url
        author { login avatarUrl }
        assignees(first: 20) { nodes { login } }
        headRefOid
        additions
        deletions
        changedFiles
        commits { totalCount }
        labels(first: 20) { nodes { name color } }
        comments { totalCount }
        updatedAt
        reviewDecision
        statusCheckRollup {
          contexts(first: 100) {
            nodes {
              __typename
              ... on CheckRun { name status conclusion }
              ... on StatusContext { context state }
            }
          }
        }
        isDraft
      }
      pageInfo { hasNextPage endCursor }
    }
  }
}
''';

const pullRequestQuery = r'''
query PullRequest($owner: String!, $name: String!, $number: Int!) {
  repository(owner: $owner, name: $name) {
    pullRequest(number: $number) {
      number
      title
      body
      url
      author { login avatarUrl }
      assignees(first: 20) { nodes { login } }
      headRefOid
      additions
      deletions
      changedFiles
      commits { totalCount }
      labels(first: 20) { nodes { name color } }
      comments { totalCount }
      updatedAt
      reviewDecision
      statusCheckRollup {
        contexts(first: 100) {
          nodes {
            __typename
            ... on CheckRun { name status conclusion }
            ... on StatusContext { context state }
          }
        }
      }
      isDraft
    }
  }
}
''';

const reviewThreadStatesQuery = r'''
query ReviewThreadStates($owner: String!, $name: String!, $number: Int!, $first: Int!, $after: String) {
  repository(owner: $owner, name: $name) {
    pullRequest(number: $number) {
      reviewThreads(first: $first, after: $after) {
        pageInfo { hasNextPage endCursor }
        nodes {
          id
          isResolved
          comments(first: 1) { nodes { databaseId } }
        }
      }
    }
  }
}
''';

const resolveReviewThreadMutation = r'''
mutation ResolveReviewThread($threadId: ID!) {
  resolveReviewThread(input: {threadId: $threadId}) {
    thread { id isResolved }
  }
}
''';

const unresolveReviewThreadMutation = r'''
mutation UnresolveReviewThread($threadId: ID!) {
  unresolveReviewThread(input: {threadId: $threadId}) {
    thread { id isResolved }
  }
}
''';

const pullRequestMergeQuery = r'''
query PullRequestMerge($owner: String!, $name: String!, $number: Int!) {
  repository(owner: $owner, name: $name) {
    pullRequest(number: $number) {
      number
      title
      state
      isDraft
      mergeable
      reviewDecision
      autoMergeRequest { enabledBy { login } }
      viewerCanMergeAsAdmin
      mergeCommitAllowed
      squashMergeAllowed
      rebaseMergeAllowed
      statusCheckRollup {
        contexts(first: 100) {
          nodes {
            __typename
            ... on CheckRun { name status conclusion }
            ... on StatusContext { context state }
          }
        }
      }
    }
  }
}
''';
