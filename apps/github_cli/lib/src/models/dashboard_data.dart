import '../client/json.dart';
import 'issue.dart';
import 'overview.dart';
import 'pull_request.dart';
import 'repository_summary.dart';
import 'workflow.dart';
import 'workflow_run.dart';

export 'check_summary.dart';
export 'comment.dart';
export 'diff_comment_target.dart';
export 'issue.dart';
export 'overview.dart';
export 'page.dart';
export 'pull_request_diff.dart';
export 'pull_request_commit.dart';
export 'pull_request.dart';
export 'merge_info.dart';
export 'notification.dart';
export 'release.dart';
export 'repo_entry.dart';
export 'review_comment.dart';
export 'repository_label.dart';
export 'repository_summary.dart';
export 'workflow.dart';
export 'workflow_run_detail.dart';
export 'workflow_run.dart';

final class GithubDashboardData {
  const GithubDashboardData({
    required this.repository,
    required this.issues,
    required this.pullRequests,
    required this.loadedAt,
    this.scope,
    this.overview = const GithubOverviewData(),
    this.repositories = const <GithubRepositorySummary>[],
    this.workflows = const <GithubWorkflowItem>[],
    this.workflowRuns = const <GithubWorkflowRunItem>[],
    this.repositoryIssueCount,
    this.repositoryPullRequestCount,
  });

  final GithubRepositorySummary repository;
  final GithubDashboardScope? scope;
  final GithubOverviewData overview;
  final List<GithubRepositorySummary> repositories;
  final List<GithubIssueItem> issues;
  final List<GithubPullRequestItem> pullRequests;
  final List<GithubWorkflowItem> workflows;
  final List<GithubWorkflowRunItem> workflowRuns;
  final DateTime loadedAt;
  final int? repositoryIssueCount;
  final int? repositoryPullRequestCount;

  int get openIssueCount => repositoryIssueCount ?? issues.length;
  int get openPullRequestCount =>
      repositoryPullRequestCount ?? pullRequests.length;
  int get workflowCount => workflows.length;
  int get workflowRunCount => workflowRuns.length;
  GithubDashboardScope get resolvedScope =>
      scope ?? GithubDashboardScope.repository(repository.nameWithOwner);

  GithubDashboardData copyWith({
    GithubRepositorySummary? repository,
    GithubDashboardScope? scope,
    GithubOverviewData? overview,
    List<GithubRepositorySummary>? repositories,
    List<GithubIssueItem>? issues,
    List<GithubPullRequestItem>? pullRequests,
    List<GithubWorkflowItem>? workflows,
    List<GithubWorkflowRunItem>? workflowRuns,
    DateTime? loadedAt,
  }) {
    return GithubDashboardData(
      repository: repository ?? this.repository,
      scope: scope ?? this.scope,
      overview: overview ?? this.overview,
      repositories: repositories ?? this.repositories,
      issues: issues ?? this.issues,
      pullRequests: pullRequests ?? this.pullRequests,
      workflows: workflows ?? this.workflows,
      workflowRuns: workflowRuns ?? this.workflowRuns,
      loadedAt: loadedAt ?? this.loadedAt,
      repositoryIssueCount: repositoryIssueCount,
      repositoryPullRequestCount: repositoryPullRequestCount,
    );
  }

  static GithubDashboardData fromJson({
    required Object? repository,
    required Object? issues,
    required Object? pullRequests,
    required DateTime loadedAt,
    Object? workflows = const <Object?>[],
    Object? workflowRuns = const <Object?>[],
  }) {
    return GithubDashboardData(
      repository: GithubRepositorySummary.fromJson(ghMap(repository)),
      repositoryIssueCount:
          ghMap(ghMap(repository)['issues'])['totalCount'] == null
          ? null
          : ghInt(ghMap(ghMap(repository)['issues'])['totalCount']),
      repositoryPullRequestCount:
          ghMap(ghMap(repository)['pullRequests'])['totalCount'] == null
          ? null
          : ghInt(ghMap(ghMap(repository)['pullRequests'])['totalCount']),
      scope: null,
      overview: const GithubOverviewData(),
      repositories: const <GithubRepositorySummary>[],
      issues: ghList(issues)
          .map((item) => GithubIssueItem.fromJson(ghMap(item)))
          .toList(growable: false),
      pullRequests: ghList(pullRequests)
          .map((item) => GithubPullRequestItem.fromJson(ghMap(item)))
          .toList(growable: false),
      workflows: ghList(workflows)
          .map((item) => GithubWorkflowItem.fromJson(ghMap(item)))
          .toList(growable: false),
      workflowRuns: ghList(workflowRuns)
          .map((item) => GithubWorkflowRunItem.fromJson(ghMap(item)))
          .toList(growable: false),
      loadedAt: loadedAt,
    );
  }
}

extension GithubDashboardDataSnapshot on GithubDashboardData {
  /// Serializes this dashboard for the stale-while-revalidate
  /// snapshot cache (see GithubCliPersistence).
  Map<String, Object?> toSnapshotJson({required String targetKey}) => {
    'version': 1,
    'targetKey': targetKey,
    'savedAt': loadedAt.toIso8601String(),
    'repository': repository.toSnapshotJson(),
    'scope': scope == null
        ? null
        : {
            'kind': scope!.kind.name,
            'repository': scope!.repository,
            'owner': scope!.owner,
          },
    'counts': {
      'issue': repositoryIssueCount,
      'pullRequest': repositoryPullRequestCount,
    },
    'repositories': [for (final r in repositories) r.toSnapshotJson()],
    'issues': [for (final i in issues) i.toSnapshotJson()],
    'pullRequests': [for (final p in pullRequests) p.toSnapshotJson()],
    'workflowRuns': [for (final r in workflowRuns) r.toSnapshotJson()],
  };
}

/// Parses a snapshot written by [GithubDashboardDataSnapshot.toSnapshotJson].
/// Returns null for malformed/unknown-version payloads.
({GithubDashboardData data, String targetKey})? githubDashboardFromSnapshotJson(
  Object? value,
) {
  final map = ghMap(value);
  if (map['version'] != 1) return null;
  final scopeMap = ghMap(map['scope']);
  final GithubDashboardScope? scope = switch (ghString(scopeMap['kind'])) {
    'user' => GithubDashboardScope.user(ghString(scopeMap['owner'])),
    'organization' => GithubDashboardScope.organization(
      ghString(scopeMap['owner']),
    ),
    'repository' => GithubDashboardScope.repository(
      ghString(scopeMap['repository']),
    ),
    _ => null,
  };
  final counts = ghMap(map['counts']);
  return (
    targetKey: ghString(map['targetKey']),
    data: GithubDashboardData(
      repository: GithubRepositorySummary.fromJson(ghMap(map['repository'])),
      scope: scope,
      repositories: [
        for (final r in ghList(map['repositories']))
          GithubRepositorySummary.fromJson(ghMap(r)),
      ],
      issues: [
        for (final i in ghList(map['issues']))
          GithubIssueItem.fromJson(ghMap(i)),
      ],
      pullRequests: [
        for (final pr in ghList(map['pullRequests']))
          GithubPullRequestItem.fromJson(ghMap(pr)),
      ],
      workflowRuns: [
        for (final r in ghList(map['workflowRuns']))
          GithubWorkflowRunItem.fromJson(ghMap(r)),
      ],
      loadedAt: ghDate(map['savedAt']) ?? DateTime.now(),
      repositoryIssueCount: counts['issue'] == null
          ? null
          : ghInt(counts['issue']),
      repositoryPullRequestCount: counts['pullRequest'] == null
          ? null
          : ghInt(counts['pullRequest']),
    ),
  );
}
