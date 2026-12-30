import 'package:artisanal/tui.dart' as tui;

import '../client/client.dart';
import '../models/action_prompt.dart';
import '../models/dashboard_data.dart';
import '../models/display_item.dart';
import '../models/item_kind.dart';
import '../state/notifiers.dart';
import '../utils/repository_input.dart';
import 'link_router.dart';
import 'messages.dart';

final class GithubDashboardActionCoordinator {
  GithubDashboardActionCoordinator({
    required this.client,
    required this.data,
    required this.queue,
    required this.detail,
    required this.loadDashboard,
  });

  final GithubDashboardClient Function() client;
  final GithubDataNotifier data;
  final GithubQueueNotifier queue;
  final GithubDetailNotifier detail;
  final tui.Cmd Function({bool clearDashboard}) loadDashboard;

  bool handlesMessage(tui.Msg msg) {
    return msg is GithubActionCompletedMsg ||
        msg is GithubActionFailedMsg ||
        msg is GithubRunLogsLoadedMsg ||
        msg is GithubRunLogsFailedMsg ||
        msg is GithubAssignablesLoadedMsg ||
        msg is GithubAssignablesFailedMsg ||
        msg is GithubAssigneesChangedMsg ||
        msg is GithubIssueCreatedMsg ||
        msg is GithubBranchesLoadedMsg ||
        msg is GithubBranchesFailedMsg ||
        msg is GithubPullRequestCreatedMsg ||
        msg is GithubItemEditedMsg ||
        msg is GithubRepoEntriesLoadedMsg ||
        msg is GithubRepoFileLoadedMsg ||
        msg is GithubRepoBrowserFailedMsg ||
        msg is GithubCodeSearchLoadedMsg ||
        msg is GithubCodeSearchFailedMsg ||
        msg is GithubCommitDetailLoadedMsg ||
        msg is GithubCommitDetailFailedMsg ||
        msg is GithubWorkflowDispatchedMsg ||
        msg is GithubReleasesLoadedMsg ||
        msg is GithubReleasesFailedMsg;
  }

  tui.Cmd? handleMessage(tui.Msg msg) {
    if (msg is GithubActionCompletedMsg) {
      detail.applyActionCompleted(msg.message);
      return null;
    }
    if (msg is GithubActionFailedMsg) {
      detail.applyActionError(msg.message);
      return null;
    }
    if (msg is GithubRunLogsLoadedMsg) {
      detail.applyRunLogsLoaded(msg.text);
      return null;
    }
    if (msg is GithubRunLogsFailedMsg) {
      detail.applyRunLogsError(msg.message);
      return null;
    }
    if (msg is GithubAssignablesLoadedMsg) {
      detail.applyAssignablesLoaded(msg.users);
      return null;
    }
    if (msg is GithubAssignablesFailedMsg) {
      detail.applyAssignablesError(msg.message);
      return null;
    }
    if (msg is GithubAssigneesChangedMsg) {
      detail.applyNotice('Assignees updated.');
      return loadDashboard();
    }
    if (msg is GithubIssueCreatedMsg) {
      detail.closeCreateIssue();
      detail.applyNotice('Issue #${msg.issue.number} created.');
      return loadDashboard();
    }
    if (msg is GithubBranchesLoadedMsg) {
      detail.applyBranchesLoaded(msg.branches);
      return null;
    }
    if (msg is GithubBranchesFailedMsg) {
      detail.applyBranchesError(msg.message);
      return null;
    }
    if (msg is GithubPullRequestCreatedMsg) {
      detail.closeCreatePullRequest();
      detail.applyNotice('Pull request #${msg.item.number} created.');
      return loadDashboard();
    }
    if (msg is GithubItemEditedMsg) {
      detail.applyNotice(msg.message);
      return loadDashboard();
    }
    if (msg is GithubRepoEntriesLoadedMsg) {
      detail.applyRepoEntries(msg.path, msg.entries);
      return null;
    }
    if (msg is GithubRepoFileLoadedMsg) {
      detail.applyRepoFile(msg.name, msg.text);
      return null;
    }
    if (msg is GithubRepoBrowserFailedMsg) {
      detail.applyRepoBrowserError(msg.message);
      return null;
    }
    if (msg is GithubCodeSearchLoadedMsg) {
      detail.applyCodeSearchLoaded(msg.results);
      return null;
    }
    if (msg is GithubCodeSearchFailedMsg) {
      detail.applyCodeSearchError(msg.message);
      return null;
    }
    if (msg is GithubCommitDetailLoadedMsg) {
      detail.applyCommitDetailLoaded(msg.detail);
      return null;
    }
    if (msg is GithubCommitDetailFailedMsg) {
      detail.applyCommitDetailError(msg.message);
      return null;
    }
    if (msg is GithubWorkflowDispatchedMsg) {
      detail.closeDispatch();
      detail.applyNotice('Workflow dispatched: ${msg.workflowName}.');
      return null;
    }
    if (msg is GithubReleasesLoadedMsg) {
      detail.applyReleasesLoaded(msg.releases);
      return null;
    }
    if (msg is GithubReleasesFailedMsg) {
      detail.applyReleasesError(msg.message);
      return null;
    }
    return null;
  }

  tui.Cmd openCommitDetail(GithubPullRequestCommit commit) {
    final item = queue.selectedItem;
    final repository = data.repositoryFor(item);
    if (repository == null || commit.sha.isEmpty) {
      detail.applyNotice('No repository context for commit details.');
      return tui.Cmd.none();
    }
    detail.openCommitDetail();
    return tui.Cmd(() async {
      try {
        return GithubCommitDetailLoadedMsg(
          await client().loadCommitDetail(
            repository: repository,
            sha: commit.sha,
          ),
        );
      } catch (error) {
        return GithubCommitDetailFailedMsg(error.toString());
      }
    });
  }

  /// Opens a commit by SHA in an explicit repository (markdown links).
  tui.Cmd openCommitSha({required String repository, required String sha}) {
    detail.openCommitDetail();
    return tui.Cmd(() async {
      try {
        return GithubCommitDetailLoadedMsg(
          await client().loadCommitDetail(repository: repository, sha: sha),
        );
      } catch (error) {
        return GithubCommitDetailFailedMsg(error.toString());
      }
    });
  }

  /// Opens a blob/tree link destination in the repository browser.
  tui.Cmd openRepoFileDestination(GithubFileLinkDestination dest) {
    detail.openRepoBrowser(dest.repository);
    return dest.isDirectory
        ? _loadRepoContents(dest.repository, dest.path)
        : _loadRepoFile(dest.repository, dest.path, dest.path.split('/').last);
  }

  tui.Cmd openLatestCommit() {
    final commits = detail.commits;
    if (commits.isEmpty) {
      detail.applyNotice('Open the Commits tab first.');
      return tui.Cmd.none();
    }
    return openCommitDetail(commits.last);
  }

  tui.Cmd closeCommitDetail() {
    detail.closeCommitDetail();
    return tui.Cmd.none();
  }

  tui.Cmd openDispatchWorkflow() {
    if (data.effectiveRepository == null) {
      detail.applyNotice('Switch to a repository to dispatch workflows.');
      return tui.Cmd.none();
    }
    detail.openDispatch();
    return tui.Cmd.none();
  }

  tui.Cmd closeDispatchWorkflow() {
    detail.closeDispatch();
    return tui.Cmd.none();
  }

  tui.Cmd dispatchWorkflow(GithubWorkflowItem workflow) {
    final repository = data.effectiveRepository;
    final ref = data.dashboard?.repository.defaultBranch ?? '';
    if (repository == null || ref.isEmpty) {
      detail.applyNotice('No dispatch target repository/branch.');
      return tui.Cmd.none();
    }
    return tui.Cmd(() async {
      try {
        await client().dispatchWorkflow(
          repository: repository,
          workflowId: workflow.path.isNotEmpty ? workflow.path : workflow.name,
          ref: ref,
        );
        return GithubWorkflowDispatchedMsg(workflow.name);
      } catch (error) {
        return GithubActionFailedMsg(error.toString());
      }
    });
  }

  tui.Cmd openReleases() {
    final repository = data.effectiveRepository;
    if (repository == null) {
      detail.applyNotice('Switch to a repository to view releases.');
      return tui.Cmd.none();
    }
    detail.openReleases();
    return tui.Cmd(() async {
      try {
        return GithubReleasesLoadedMsg(
          await client().loadReleases(repository: repository),
        );
      } catch (error) {
        return GithubReleasesFailedMsg(error.toString());
      }
    });
  }

  tui.Cmd closeReleases() {
    detail.closeReleases();
    return tui.Cmd.none();
  }

  tui.Cmd openReleaseUrl(String url) {
    if (url.isEmpty) return tui.Cmd.none();
    return tui.Cmd.openUrl(
      url,
      onComplete: (result) => result.success
          ? const GithubOpenedUrlMsg()
          : const GithubActionFailedMsg('Could not open the browser.'),
    );
  }

  tui.Cmd openRepoBrowser() {
    final repository = data.effectiveRepository;
    if (repository == null) {
      detail.applyNotice('Switch to a repository to browse files.');
      return tui.Cmd.none();
    }
    detail.openRepoBrowser(repository);
    return _loadRepoContents(repository, '');
  }

  tui.Cmd navigateRepo(String path) {
    detail.beginRepoLoad();
    return _loadRepoContents(detail.repoBrowserRepository, path);
  }

  tui.Cmd _loadRepoContents(String repository, String path) {
    return tui.Cmd(() async {
      try {
        return GithubRepoEntriesLoadedMsg(
          path,
          await client().loadRepoContents(repository: repository, path: path),
        );
      } catch (error) {
        return GithubRepoBrowserFailedMsg(error.toString());
      }
    });
  }

  tui.Cmd openRepoFile(String path, String name) {
    detail.beginRepoLoad();
    return _loadRepoFile(detail.repoBrowserRepository, path, name);
  }

  tui.Cmd _loadRepoFile(String repository, String path, String name) {
    return tui.Cmd(() async {
      try {
        return GithubRepoFileLoadedMsg(
          name,
          await client().loadRepoFile(repository: repository, path: path),
        );
      } catch (error) {
        return GithubRepoBrowserFailedMsg(error.toString());
      }
    });
  }

  tui.Cmd closeRepoBrowser() {
    detail.closeRepoBrowser();
    return tui.Cmd.none();
  }

  tui.Cmd backFromRepoFile() {
    detail.closeRepoFile();
    return tui.Cmd.none();
  }

  tui.Cmd openCodeSearch() {
    detail.openCodeSearch();
    return tui.Cmd.none();
  }

  tui.Cmd closeCodeSearch() {
    detail.closeCodeSearch();
    return tui.Cmd.none();
  }

  tui.Cmd submitCodeSearch(String query) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return tui.Cmd.none();
    detail.setCodeSearchLoading();
    return tui.Cmd(() async {
      try {
        return GithubCodeSearchLoadedMsg(
          await client().searchCode(query: trimmed),
        );
      } catch (error) {
        return GithubCodeSearchFailedMsg(error.toString());
      }
    });
  }

  tui.Cmd openCodeSearchResult(GithubCodeSearchItem item) {
    detail.closeCodeSearch();
    detail.openRepoBrowser(item.repository);
    final name = item.path.split('/').last;
    return _loadRepoFile(item.repository, item.path, name);
  }

  GithubDisplayItem? _currentAssigneesItem() {
    final stored = detail.assigneesItem;
    if (stored == null) return null;
    final selected = queue.selectedItem;
    if (selected != null &&
        selected.target == stored.target &&
        selected.number == stored.number &&
        selected.repository == stored.repository) {
      return selected;
    }
    return stored;
  }

  tui.Cmd openAssignees() {
    final item = queue.selectedItem;
    final repository = data.repositoryFor(item);
    if (item == null || repository == null || !item.supportsIssueActions) {
      detail.applyNotice('Select an issue or PR to edit assignees.');
      return tui.Cmd.none();
    }
    detail.openAssignees(item);
    return tui.Cmd(() async {
      try {
        return GithubAssignablesLoadedMsg(
          await client().loadAssignableUsers(repository: repository),
        );
      } catch (error) {
        return GithubAssignablesFailedMsg(error.toString());
      }
    });
  }

  tui.Cmd closeAssignees() {
    detail.closeAssignees();
    return tui.Cmd.none();
  }

  tui.Cmd toggleAssignee(String login) {
    final item = _currentAssigneesItem();
    final repository = data.repositoryFor(item);
    final kind = _kindFor(item);
    if (item == null || repository == null || kind == null) {
      return tui.Cmd.none();
    }
    final assigned = item.assignees.contains(login);
    return tui.Cmd(() async {
      try {
        await client().setAssignees(
          repository: repository,
          kind: kind,
          number: item.number,
          add: assigned ? const [] : [login],
          remove: assigned ? [login] : const [],
        );
        return const GithubAssigneesChangedMsg();
      } catch (error) {
        return GithubActionFailedMsg(error.toString());
      }
    });
  }

  tui.Cmd openCreateIssue() {
    if (data.effectiveRepository == null) {
      detail.applyNotice('Switch to a repository to create issues.');
      return tui.Cmd.none();
    }
    detail.openCreateIssue();
    return tui.Cmd.none();
  }

  tui.Cmd closeCreateIssue() {
    detail.closeCreateIssue();
    return tui.Cmd.none();
  }

  /// Opens the create-PR wizard and loads branches for [repository]
  /// (defaults to the current target).
  tui.Cmd openCreatePullRequest() {
    final repository = data.effectiveRepository;
    if (repository == null) {
      detail.applyNotice('Create PR needs a repository target.');
      return tui.Cmd.none();
    }
    detail.openCreatePullRequest();
    return tui.Cmd(() async {
      try {
        return GithubBranchesLoadedMsg(
          await client().loadBranches(repository: repository),
        );
      } catch (error) {
        return GithubBranchesFailedMsg(error.toString());
      }
    });
  }

  tui.Cmd closeCreatePullRequest() {
    detail.closeCreatePullRequest();
    return tui.Cmd.none();
  }

  tui.Cmd submitCreatePullRequest({
    required String branch,
    required String title,
    required String body,
    required bool draft,
  }) {
    final repository = data.effectiveRepository;
    if (repository == null) return tui.Cmd.none();
    final trimmedTitle = title.trim();
    if (trimmedTitle.isEmpty) {
      detail.applyActionError('Title is required.');
      return tui.Cmd.none();
    }
    detail.startAction();
    return tui.Cmd(() async {
      try {
        return GithubPullRequestCreatedMsg(
          await client().createPullRequest(
            repository: repository,
            headBranch: branch,
            title: trimmedTitle,
            body: body.trim(),
            draft: draft,
          ),
        );
      } catch (error) {
        return GithubActionFailedMsg(error.toString());
      }
    });
  }

  tui.Cmd submitCreateIssue({
    required String title,
    required String body,
    required List<String> labels,
    required List<String> assignees,
  }) {
    final repository = data.effectiveRepository;
    if (repository == null) return tui.Cmd.none();
    final trimmedTitle = title.trim();
    if (trimmedTitle.isEmpty) {
      detail.applyActionError('Title is required.');
      return tui.Cmd.none();
    }
    detail.startAction();
    return tui.Cmd(() async {
      try {
        return GithubIssueCreatedMsg(
          await client().createIssue(
            repository: repository,
            title: trimmedTitle,
            body: body.trim(),
            labels: labels,
            assignees: assignees,
          ),
        );
      } catch (error) {
        return GithubActionFailedMsg(error.toString());
      }
    });
  }

  ({String repository, int runDatabaseId})? _runTarget() {
    final item = detail.runDetailItem ?? queue.selectedItem;
    final repository = data.repositoryFor(item);
    final runDatabaseId =
        item?.workflowRunDatabaseId ?? detail.runDetail?.run.databaseId;
    if (item == null ||
        repository == null ||
        runDatabaseId == null ||
        runDatabaseId <= 0) {
      return null;
    }
    return (repository: repository, runDatabaseId: runDatabaseId);
  }

  /// Re-runs the selected workflow run (failed jobs only by default).
  tui.Cmd rerunWorkflowRun({bool failedOnly = true}) {
    final target = _runTarget();
    if (target == null) {
      detail.applyNotice('No workflow run selected.');
      return tui.Cmd.none();
    }
    return tui.Cmd(() async {
      try {
        await client().rerunWorkflowRun(
          repository: target.repository,
          runDatabaseId: target.runDatabaseId,
          failedOnly: failedOnly,
        );
        return GithubActionCompletedMsg(
          failedOnly ? 'Rerun queued for failed jobs.' : 'Rerun queued.',
        );
      } catch (error) {
        return GithubActionFailedMsg(error.toString());
      }
    });
  }

  tui.Cmd openCancelWorkflowRunPrompt() {
    final item = detail.runDetailItem ?? queue.selectedItem;
    if (item == null || item.target != GithubDisplayTarget.workflowRun) {
      detail.applyNotice('Select a workflow run to cancel.');
      return tui.Cmd.none();
    }
    detail.openActionPrompt(GithubActionPromptKind.cancelWorkflowRun, item);
    return tui.Cmd.none();
  }

  /// Opens logs for the first failed job (else the first job).
  tui.Cmd openRunLogs() {
    final target = _runTarget();
    final jobs = detail.runDetail?.jobs ?? const [];
    final job =
        jobs
            .where((job) => job.hasFailures && job.databaseId > 0)
            .firstOrNull ??
        jobs.where((job) => job.databaseId > 0).firstOrNull;
    if (target == null || job == null) {
      detail.applyNotice('No completed job logs available.');
      return tui.Cmd.none();
    }
    detail.openRunLogs(job.name);
    return tui.Cmd(() async {
      try {
        return GithubRunLogsLoadedMsg(
          await client().loadWorkflowRunJobLogs(
            repository: target.repository,
            runDatabaseId: target.runDatabaseId,
            jobDatabaseId: job.databaseId,
          ),
        );
      } catch (error) {
        return GithubRunLogsFailedMsg(error.toString());
      }
    });
  }

  tui.Cmd closeRunLogs() {
    detail.closeRunLogs();
    return tui.Cmd.none();
  }

  /// Toggles the viewer's thumbs-up on [comment] (chip tap in the
  /// comments pane); reloads comments when the toggle completes.
  tui.Cmd toggleCommentReaction(GithubCommentItem comment) {
    final item = detail.commentsItem ?? queue.selectedItem;
    final repository = data.repositoryFor(item);
    if (repository == null || comment.databaseId <= 0) {
      return tui.Cmd.none();
    }
    final commentId = comment.databaseId;
    return tui.Cmd(() async {
      try {
        await client().toggleCommentReaction(
          repository: repository,
          commentId: commentId,
        );
        return GithubCommentReactionToggledMsg(commentId);
      } catch (error) {
        return GithubCommentReactionFailedMsg(error.toString());
      }
    });
  }

  tui.Cmd openActionPrompt(GithubActionPromptKind kind) {
    final item = queue.selectedItem;
    if (item == null || !item.supportsIssueActions) return tui.Cmd.none();
    detail.openActionPrompt(kind, item);
    return tui.Cmd.none();
  }

  tui.Cmd openSubmitReview() {
    final item = queue.selectedItem;
    if (item == null ||
        item.target != GithubDisplayTarget.pullRequest ||
        !item.supportsIssueActions) {
      detail.applyNotice('Select a pull request to submit a review.');
      return tui.Cmd.none();
    }
    detail.openSubmitReview(item);
    return tui.Cmd.none();
  }

  tui.Cmd closeSubmitReview() {
    detail.closeSubmitReview();
    return tui.Cmd.none();
  }

  tui.Cmd submitReview(GithubReviewEvent event, String body) {
    final item = detail.submitReviewItem;
    final repository = data.repositoryFor(item);
    if (item == null || repository == null) return tui.Cmd.none();
    final trimmed = body.trim();
    if (event != GithubReviewEvent.approve && trimmed.isEmpty) {
      detail.applyActionError(
        'A body is required for ${event.label.toLowerCase()} reviews.',
      );
      return tui.Cmd.none();
    }
    detail.startAction();
    return tui.Cmd(() async {
      try {
        await client().submitPullRequestReview(
          repository: repository,
          number: item.number,
          event: event,
          body: trimmed,
        );
        return GithubActionCompletedMsg(
          'Review submitted: ${event.label.toLowerCase()}.',
        );
      } catch (error) {
        return GithubActionFailedMsg(error.toString());
      }
    });
  }

  tui.Cmd openEditTitle() => _openEditPrompt(GithubActionPromptKind.editTitle);

  tui.Cmd openEditBody() => _openEditPrompt(GithubActionPromptKind.editBody);

  tui.Cmd _openEditPrompt(GithubActionPromptKind kind) {
    final item = queue.selectedItem;
    if (item == null || !item.supportsIssueActions) {
      detail.applyNotice('Select an issue or PR to edit.');
      return tui.Cmd.none();
    }
    detail.openActionPrompt(kind, item);
    return tui.Cmd.none();
  }

  tui.Cmd openDiffCommentPrompt(GithubDiffCommentTarget? target) {
    final item = detail.diffItem ?? queue.selectedItem;
    if (item == null ||
        item.target != GithubDisplayTarget.pullRequest ||
        target == null) {
      detail.applyNotice('No commentable diff line selected.');
      return tui.Cmd.none();
    }
    detail.openActionPrompt(
      GithubActionPromptKind.addReviewComment,
      item,
      diffTarget: target,
    );
    return tui.Cmd.none();
  }

  tui.Cmd openRepositoryPrompt() {
    detail.openRepositoryPrompt();
    return tui.Cmd.none();
  }

  tui.Cmd openRepositoryList() {
    if ((data.dashboard?.repositories ?? const []).isEmpty) {
      detail.applyNotice('No repositories loaded for this target.');
      return tui.Cmd.none();
    }
    detail.openRepositoryList();
    return tui.Cmd.none();
  }

  tui.Cmd closeRepositoryList() {
    detail.closeRepositoryList();
    return tui.Cmd.none();
  }

  tui.Cmd closeActionPrompt() {
    detail.closeActionPrompt();
    return tui.Cmd.none();
  }

  tui.Cmd closeRepositoryPrompt() {
    detail.closeRepositoryPrompt();
    return tui.Cmd.none();
  }

  tui.Cmd submitRepository(String input) {
    final target = parseGithubDashboardTarget(input);
    if (input.trim().isNotEmpty && target == null) {
      detail.applyRepositoryPromptError(
        'Use @me, owner/org, owner/repo, or a github.com URL.',
      );
      return tui.Cmd.none();
    }
    data.setTarget(repository: target?.repository, owner: target?.owner);
    detail.closeRepositoryPrompt();
    queue.resetSelection();
    return loadDashboard(clearDashboard: true);
  }

  tui.Cmd toggleSelectedPullRequestDraft() {
    final item = queue.selectedItem;
    final repository = data.repositoryFor(item);
    if (item == null ||
        repository == null ||
        item.target != GithubDisplayTarget.pullRequest) {
      return tui.Cmd.none();
    }
    final isDraft = item.kind == 'draft';
    return tui.Cmd(() async {
      try {
        await client().togglePullRequestDraft(
          repository: repository,
          number: item.number,
          isDraft: isDraft,
        );
        return GithubActionCompletedMsg(
          isDraft
              ? 'Pull request marked ready.'
              : 'Pull request converted to draft.',
        );
      } catch (error) {
        return GithubActionFailedMsg(error.toString());
      }
    });
  }

  tui.Cmd submitMergeAction(GithubPullRequestMergeAction action) {
    final item = detail.mergeInfoItem;
    final repository = data.repositoryFor(item);
    if (item == null ||
        repository == null ||
        item.target != GithubDisplayTarget.pullRequest) {
      return tui.Cmd.none();
    }
    detail.startAction();
    return tui.Cmd(() async {
      try {
        await client().mergePullRequest(
          repository: repository,
          number: item.number,
          action: action,
        );
        return GithubActionCompletedMsg('${action.pastTense}.');
      } catch (error) {
        return GithubActionFailedMsg(error.toString());
      }
    });
  }

  tui.Cmd toggleRepositoryLabel(GithubRepositoryLabel label) {
    final item = detail.repositoryLabelsItem;
    final repository = data.repositoryFor(item);
    final kind = _kindFor(item);
    if (item == null || repository == null || kind == null) {
      return tui.Cmd.none();
    }
    final active = item.labels
        .map((name) => name.toLowerCase())
        .contains(label.name.toLowerCase());
    detail.startAction();
    return tui.Cmd(() async {
      try {
        if (active) {
          await client().removeLabels(
            repository: repository,
            kind: kind,
            number: item.number,
            labels: [label.name],
          );
          return GithubActionCompletedMsg('Label removed: ${label.name}.');
        }
        await client().addLabels(
          repository: repository,
          kind: kind,
          number: item.number,
          labels: [label.name],
        );
        return GithubActionCompletedMsg('Label added: ${label.name}.');
      } catch (error) {
        return GithubActionFailedMsg(error.toString());
      }
    });
  }

  tui.Cmd submitActionPrompt(String value) {
    final prompt = detail.actionPrompt;
    final repository = data.repositoryFor(prompt?.item);
    if (prompt == null || repository == null) {
      return tui.Cmd.none();
    }
    final kind = _kindFor(prompt.item);

    final comment = value.trim();
    final labels = value
        .split(',')
        .map((label) => label.trim())
        .where((label) => label.isNotEmpty)
        .toList(growable: false);
    if (prompt.kind == GithubActionPromptKind.addComment && comment.isEmpty) {
      detail.applyActionError('Comment body is required.');
      return tui.Cmd.none();
    }
    if (prompt.kind == GithubActionPromptKind.addReviewComment &&
        comment.isEmpty) {
      detail.applyActionError('Comment body is required.');
      return tui.Cmd.none();
    }
    if (prompt.kind == GithubActionPromptKind.addReviewComment &&
        prompt.diffTarget == null) {
      detail.applyActionError('No diff line selected.');
      return tui.Cmd.none();
    }
    if (prompt.kind != GithubActionPromptKind.addReviewComment &&
        prompt.kind != GithubActionPromptKind.cancelWorkflowRun &&
        kind == null) {
      return tui.Cmd.none();
    }
    if (prompt.kind == GithubActionPromptKind.addLabels && labels.isEmpty) {
      detail.applyActionError('Enter at least one label.');
      return tui.Cmd.none();
    }
    if (prompt.kind == GithubActionPromptKind.removeLabels && labels.isEmpty) {
      detail.applyActionError('Enter at least one label.');
      return tui.Cmd.none();
    }
    final mergeAction = GithubPullRequestMergeAction.parse(value);
    if (prompt.kind == GithubActionPromptKind.mergePullRequest &&
        mergeAction == null) {
      detail.applyActionError('Unknown merge action.');
      return tui.Cmd.none();
    }
    if (prompt.kind == GithubActionPromptKind.closePullRequest &&
        value.trim().toLowerCase() != 'close') {
      detail.applyActionError('Type close to confirm.');
      return tui.Cmd.none();
    }
    if (prompt.kind == GithubActionPromptKind.closeIssue &&
        value.trim().toLowerCase() != 'close') {
      detail.applyActionError('Type close to confirm.');
      return tui.Cmd.none();
    }
    if ((prompt.kind == GithubActionPromptKind.reopenIssue ||
            prompt.kind == GithubActionPromptKind.reopenPullRequest) &&
        value.trim().toLowerCase() != 'reopen') {
      detail.applyActionError('Type reopen to confirm.');
      return tui.Cmd.none();
    }
    if (prompt.kind == GithubActionPromptKind.cancelWorkflowRun &&
        value.trim().toLowerCase() != 'cancel') {
      detail.applyActionError('Type cancel to confirm.');
      return tui.Cmd.none();
    }
    if (prompt.kind == GithubActionPromptKind.editTitle &&
        value.trim().isEmpty) {
      detail.applyActionError('Title is required.');
      return tui.Cmd.none();
    }

    detail.startAction();
    return tui.Cmd(() async {
      try {
        switch (prompt.kind) {
          case GithubActionPromptKind.addComment:
            await client().addComment(
              repository: repository,
              kind: kind!,
              number: prompt.item.number,
              body: comment,
            );
            return const GithubActionCompletedMsg('Comment added.');
          case GithubActionPromptKind.addReviewComment:
            final target = prompt.diffTarget!;
            final commitId = await _headCommitForPrompt(prompt, repository);
            await client().addPullRequestReviewComment(
              repository: repository,
              number: prompt.item.number,
              commitId: commitId,
              path: target.path,
              line: target.line,
              side: target.side,
              body: comment,
              startLine: target.startLine,
              startSide: target.startSide,
            );
            return GithubActionCompletedMsg(
              'Review comment added at ${target.label}.',
              reviewItem: prompt.item,
            );
          case GithubActionPromptKind.addLabels:
            await client().addLabels(
              repository: repository,
              kind: kind!,
              number: prompt.item.number,
              labels: labels,
            );
            return GithubActionCompletedMsg(
              'Labels added: ${labels.join(', ')}',
            );
          case GithubActionPromptKind.removeLabels:
            await client().removeLabels(
              repository: repository,
              kind: kind!,
              number: prompt.item.number,
              labels: labels,
            );
            return GithubActionCompletedMsg(
              'Labels removed: ${labels.join(', ')}',
            );
          case GithubActionPromptKind.mergePullRequest:
            await client().mergePullRequest(
              repository: repository,
              number: prompt.item.number,
              action: mergeAction!,
            );
            return GithubActionCompletedMsg('${mergeAction.pastTense}.');
          case GithubActionPromptKind.closePullRequest:
            await client().closePullRequest(
              repository: repository,
              number: prompt.item.number,
            );
            return const GithubActionCompletedMsg('Pull request closed.');
          case GithubActionPromptKind.closeIssue:
            await client().closeIssue(
              repository: repository,
              number: prompt.item.number,
            );
            return const GithubActionCompletedMsg('Issue closed.');
          case GithubActionPromptKind.reopenIssue:
            await client().reopenIssue(
              repository: repository,
              number: prompt.item.number,
            );
            return const GithubActionCompletedMsg('Issue reopened.');
          case GithubActionPromptKind.reopenPullRequest:
            await client().reopenPullRequest(
              repository: repository,
              number: prompt.item.number,
            );
            return const GithubActionCompletedMsg('Pull request reopened.');
          case GithubActionPromptKind.editTitle:
            await client().editItem(
              repository: repository,
              kind: kind!,
              number: prompt.item.number,
              title: value.trim(),
            );
            return const GithubItemEditedMsg('Title updated.');
          case GithubActionPromptKind.editBody:
            await client().editItem(
              repository: repository,
              kind: kind!,
              number: prompt.item.number,
              body: value,
            );
            return const GithubItemEditedMsg('Body updated.');
          case GithubActionPromptKind.cancelWorkflowRun:
            final runDatabaseId = prompt.item.workflowRunDatabaseId;
            if (runDatabaseId == null || runDatabaseId <= 0) {
              throw const GhCliException('No workflow run selected.');
            }
            await client().cancelWorkflowRun(
              repository: repository,
              runDatabaseId: runDatabaseId,
            );
            return const GithubActionCompletedMsg('Run cancelled.');
        }
      } catch (error) {
        return GithubActionFailedMsg(error.toString());
      }
    });
  }

  Future<String> _headCommitForPrompt(
    GithubActionPrompt prompt,
    String repository,
  ) async {
    if (prompt.item.headRefOid.trim().isNotEmpty) {
      return prompt.item.headRefOid;
    }
    final pullRequest = await client().loadPullRequest(
      repository: repository,
      number: prompt.item.number,
    );
    return pullRequest.headRefOid;
  }

  GithubItemKind? _kindFor(GithubDisplayItem? item) {
    if (item == null) return null;
    return switch (item.target) {
      GithubDisplayTarget.issue => GithubItemKind.issue,
      GithubDisplayTarget.pullRequest => GithubItemKind.pullRequest,
      GithubDisplayTarget.workflowRun => null,
    };
  }
}
