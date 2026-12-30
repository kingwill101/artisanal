import 'package:artisanal/tui.dart' as tui;
import 'package:artisanal_widgets/widgets.dart' as w;

import '../../app/action_coordinator.dart';
import '../../app/detail_loader.dart';
import '../../models/pull_request_commit.dart';
import '../../state/notifiers.dart';
import '../dialogs/action_prompt_dialog.dart';
import '../dialogs/assignees_dialog.dart';
import '../dialogs/create_issue_dialog.dart';
import '../dialogs/create_pull_request_dialog.dart';
import '../dialogs/help_dialog.dart';
import '../dialogs/item_detail_dialog.dart';
import '../dialogs/labels_dialog.dart';
import '../dialogs/merge_dialog.dart';
import '../dialogs/repositories_dialog.dart';
import '../dialogs/repository_prompt.dart';
import '../dialogs/code_search_dialog.dart';
import '../dialogs/commit_detail_dialog.dart';
import '../dialogs/dispatch_workflow_dialog.dart';
import '../dialogs/releases_dialog.dart';
import '../dialogs/repo_browser_dialog.dart';
import '../dialogs/run_logs_dialog.dart';
import '../dialogs/search_prompt.dart';
import '../dialogs/submit_review_dialog.dart';

/// One declarative dialog that should be present as a [w.DialogRoute].
///
/// [builder] reads current notifier state at build time so async results
/// (merge info, labels, errors) refresh the already-pushed route.
/// [onRouteClosed] runs when the route itself is dismissed (Escape via
/// the dialog frame, or barrier tap) and must clear the backing
/// notifier field; coordinator close calls return `Cmd.none()`, so
/// discarding their `Cmd` here is safe.
typedef GithubDialogRoute = ({
  String id,
  w.Widget Function(w.BuildContext context) builder,
  void Function() onRouteClosed,
});

/// Declarative-dialog → `Navigator` route synchronizer.
///
/// The app's dialogs are declarative state (notifier fields mutated by
/// coordinators returning `Cmd`s), while `DialogRoute` is imperative
/// push/pop. This bridge reconciles the two: fields are the source of
/// truth, routes mirror them in stacking order. Dialog-originated
/// callbacks are wrapped by [githubDashboardDialogs] to reconcile
/// immediately, because a dialog-consumed key may never reach the
/// dashboard's `handleUpdate`; coordinator messages reconcile there.
final class GithubDialogNavigator {
  final List<String> _pushed = <String>[];
  w.NavigatorState? _navigator;

  /// Captures the navigator from the home route builder.
  void attach(w.NavigatorState navigator) => _navigator = navigator;

  w.NavigatorState? get navigatorState => _navigator;

  /// Pushes a named route from the host's route table (tab/item routes).
  void pushNamedRoute(String name, {Object? arguments}) {
    _navigator?.pushNamed<void>(name, arguments: arguments);
  }

  /// Pushes a full-page route (used to open the dashboard from the
  /// single-PR view).
  void pushPage(w.Widget page) {
    _navigator?.push<void>(
      w.PageRoute<void>(
        builder: (_) => page,
        settings: w.RouteSettings(name: '/github-page'),
      ),
    );
  }

  void popTop() {
    _navigator?.pop();
  }

  void dispose() {
    _pushed.clear();
    _navigator = null;
  }

  /// Pushes/pops routes so the stack matches [desired] (bottom → top).
  void reconcile(List<GithubDialogRoute> desired, {required w.Theme theme}) {
    final navigator = _navigator;
    if (navigator == null) return;

    var prefix = 0;
    while (prefix < _pushed.length &&
        prefix < desired.length &&
        _pushed[prefix] == desired[prefix].id) {
      prefix++;
    }
    while (_pushed.length > prefix) {
      _pushed.removeLast();
      navigator.pop();
    }
    for (var i = prefix; i < desired.length; i++) {
      final route = desired[i];
      _pushed.add(route.id);
      navigator
          .push<void>(
            w.DialogRoute<void>(
              builder: route.builder,
              barrierColor: theme.background,
              capturedTheme: theme,
              animationStyle: const w.AnimationStyle(
                duration: Duration.zero,
                reverseDuration: Duration.zero,
              ),
              settings: w.RouteSettings(name: '/github-dialog/${route.id}'),
            ),
          )
          .then((_) {
            // Field-driven pops already removed the id in reconcile.
            // A route-driven pop (Escape/barrier) leaves it present:
            // remove it and clear the backing field.
            final index = _pushed.indexOf(route.id);
            if (index >= 0) {
              _pushed.removeAt(index);
              route.onRouteClosed();
            }
          });
    }
  }
}

/// Builds the desired dialog routes from current notifier state, in the
/// same bottom → top stacking order the old `Modal` fold used.
///
/// Dialog callbacks are wrapped so field changes made inside a dialog
/// (submit/close/toggle) reconcile routes immediately.
List<GithubDialogRoute> githubDashboardDialogs({
  required GithubDetailNotifier detail,
  required GithubDataNotifier data,
  required GithubQueueNotifier queue,
  required GithubDashboardDetailLoader detailLoader,
  required GithubDashboardActionCoordinator actions,
  required bool includeRepositoryDialogs,
  required List<(String key, String description)> helpRows,
  required List<String> savedSearches,
  required void Function(String query) onSearchSubmitted,
  required void Function(GithubCommitFile file) onOpenCommitDiff,
  required tui.Cmd? Function(String repository) onSelectRepository,
  required void Function() onDialogsChanged,
}) {
  w.Widget listen(w.Widget Function(w.BuildContext context) buildDialog) {
    return w.ListenableBuilder(
      listenable: w.Listenable.merge([detail, data]),
      builder: (context, _) => buildDialog(context),
    );
  }

  tui.Cmd? Function() wrapClose(tui.Cmd? Function() close) {
    return () {
      final cmd = close();
      onDialogsChanged();
      return cmd;
    };
  }

  tui.Cmd? Function(String value) wrapSubmit(
    tui.Cmd? Function(String value) submit,
  ) {
    return (value) {
      final cmd = submit(value);
      onDialogsChanged();
      return cmd;
    };
  }

  final routes = <GithubDialogRoute>[];

  if (detail.detailItem != null) {
    routes.add((
      id: 'detail',
      builder: (context) => listen((context) {
        final item = detail.detailItem;
        if (item == null) return w.SizedBox.shrink();
        return GithubItemDetailDialog(
          item: item,
          onClose: wrapClose(detailLoader.closeDetail),
        );
      }),
      onRouteClosed: () => detailLoader.closeDetail(),
    ));
  }
  if (detail.mergeInfoItem != null) {
    routes.add((
      id: 'merge',
      builder: (context) => listen((context) {
        final item = detail.mergeInfoItem;
        if (item == null) return w.SizedBox.shrink();
        return GithubMergeDialog(
          item: item,
          info: detail.mergeInfo,
          loading: detail.mergeInfoLoading,
          error: detail.mergeInfoError,
          running: detail.actionRunning,
          actionError: detail.actionPromptError,
          onClose: wrapClose(detailLoader.closeMergeInfo),
          onSubmit: (action) {
            final cmd = actions.submitMergeAction(action);
            onDialogsChanged();
            return cmd;
          },
        );
      }),
      onRouteClosed: () => detailLoader.closeMergeInfo(),
    ));
  }
  if (detail.repositoryLabelsItem != null) {
    routes.add((
      id: 'labels',
      builder: (context) => listen((context) {
        final item = detail.repositoryLabelsItem;
        if (item == null) return w.SizedBox.shrink();
        return GithubLabelsDialog(
          item: item,
          labels: detail.repositoryLabels,
          loading: detail.repositoryLabelsLoading,
          error: detail.repositoryLabelsError,
          running: detail.actionRunning,
          actionError: detail.actionPromptError,
          onClose: wrapClose(detailLoader.closeRepositoryLabels),
          onToggle: (label) {
            final cmd = actions.toggleRepositoryLabel(label);
            onDialogsChanged();
            return cmd;
          },
        );
      }),
      onRouteClosed: () => detailLoader.closeRepositoryLabels(),
    ));
  }
  if (detail.actionPrompt != null) {
    routes.add((
      id: 'action-prompt',
      builder: (context) => listen((context) {
        final prompt = detail.actionPrompt;
        if (prompt == null) return w.SizedBox.shrink();
        return GithubActionPromptDialog(
          prompt: prompt,
          error: detail.actionPromptError,
          running: detail.actionRunning,
          onSubmit: wrapSubmit(actions.submitActionPrompt),
          onCancel: wrapClose(actions.closeActionPrompt),
        );
      }),
      onRouteClosed: () => actions.closeActionPrompt(),
    ));
  }
  if (includeRepositoryDialogs && detail.repoPromptOpen) {
    routes.add((
      id: 'repository-prompt',
      builder: (context) => listen((context) {
        return GithubRepositoryPrompt(
          initialValue: '',
          currentRepository: data.dashboard?.repository.nameWithOwner,
          error: detail.repoPromptError,
          onSubmit: wrapSubmit(actions.submitRepository),
          onCancel: wrapClose(actions.closeRepositoryPrompt),
        );
      }),
      onRouteClosed: () => actions.closeRepositoryPrompt(),
    ));
  }
  if (detail.searchOpen) {
    routes.add((
      id: 'search',
      builder: (context) => listen((context) {
        return GithubSearchPrompt(
          scopeLabel: data.dashboard?.resolvedScope.label ?? '',
          savedSearches: savedSearches,
          onSubmit: (query, mode) {
            onSearchSubmitted(query);
            final cmd = detailLoader.submitSearch(query, mode: mode);
            onDialogsChanged();
            return cmd;
          },
          onCancel: wrapClose(detailLoader.closeSearch),
        );
      }),
      onRouteClosed: () => detailLoader.closeSearch(),
    ));
  }
  if (detail.submitReviewItem != null) {
    routes.add((
      id: 'submit-review',
      builder: (context) => listen((context) {
        final item = detail.submitReviewItem;
        if (item == null) return w.SizedBox.shrink();
        return GithubSubmitReviewDialog(
          item: item,
          error: detail.actionPromptError,
          running: detail.actionRunning,
          onSubmit: (event, body) {
            final cmd = actions.submitReview(event, body);
            onDialogsChanged();
            return cmd;
          },
          onCancel: wrapClose(actions.closeSubmitReview),
        );
      }),
      onRouteClosed: () => actions.closeSubmitReview(),
    ));
  }
  if (detail.assigneesItem != null) {
    routes.add((
      id: 'assignees',
      builder: (context) => listen((context) {
        final stored = detail.assigneesItem;
        if (stored == null) return w.SizedBox.shrink();
        final selected = queue.selectedItem;
        final item =
            selected != null &&
                selected.target == stored.target &&
                selected.number == stored.number &&
                selected.repository == stored.repository
            ? selected
            : stored;
        return GithubAssigneesDialog(
          title: '#${item.number} ${item.title}',
          users: detail.assignableUsers,
          assigned: item.assignees.toSet(),
          loading: detail.assignableLoading,
          error: detail.assignableError ?? detail.actionPromptError,
          onToggle: (login) {
            final cmd = actions.toggleAssignee(login);
            onDialogsChanged();
            return cmd;
          },
          onClose: wrapClose(actions.closeAssignees),
        );
      }),
      onRouteClosed: () => actions.closeAssignees(),
    ));
  }
  if (includeRepositoryDialogs && detail.createIssueOpen) {
    routes.add((
      id: 'create-issue',
      builder: (context) => listen((context) {
        return GithubCreateIssueDialog(
          repository: data.effectiveRepository ?? '',
          error: detail.actionPromptError,
          running: detail.actionRunning,
          onSubmit:
              ({
                required title,
                required body,
                required labels,
                required assignees,
              }) {
                final cmd = actions.submitCreateIssue(
                  title: title,
                  body: body,
                  labels: labels,
                  assignees: assignees,
                );
                onDialogsChanged();
                return cmd;
              },
          onCancel: wrapClose(actions.closeCreateIssue),
        );
      }),
      onRouteClosed: () => actions.closeCreateIssue(),
    ));
  }
  if (includeRepositoryDialogs && detail.createPrOpen) {
    routes.add((
      id: 'create-pr',
      builder: (context) => listen((context) {
        return GithubCreatePullRequestDialog(
          repository: data.effectiveRepository ?? '',
          branches: detail.branches,
          branchesLoading: detail.branchesLoading,
          branchesError: detail.branchesError,
          error: detail.actionPromptError,
          running: detail.actionRunning,
          onSubmit:
              ({
                required branch,
                required title,
                required body,
                required draft,
              }) {
                final cmd = actions.submitCreatePullRequest(
                  branch: branch,
                  title: title,
                  body: body,
                  draft: draft,
                );
                onDialogsChanged();
                return cmd;
              },
          onCancel: wrapClose(actions.closeCreatePullRequest),
        );
      }),
      onRouteClosed: () => actions.closeCreatePullRequest(),
    ));
  }
  if (detail.repoBrowserOpen) {
    routes.add((
      id: 'repo-browser',
      builder: (context) => listen((context) {
        return GithubRepoBrowserDialog(
          repository: detail.repoBrowserRepository,
          path: detail.repoPath,
          entries: detail.repoEntries,
          loading: detail.repoLoading,
          error: detail.repoError,
          fileText: detail.repoFileText,
          fileName: detail.repoFileName,
          onNavigate: (path) {
            final cmd = actions.navigateRepo(path);
            onDialogsChanged();
            return cmd;
          },
          onOpenFile: (entry) {
            final cmd = actions.openRepoFile(entry.path, entry.name);
            onDialogsChanged();
            return cmd;
          },
          onBackToListing: wrapClose(actions.backFromRepoFile),
          onClose: wrapClose(actions.closeRepoBrowser),
        );
      }),
      onRouteClosed: () => actions.closeRepoBrowser(),
    ));
  }
  if (detail.codeSearchOpen) {
    routes.add((
      id: 'code-search',
      builder: (context) => listen((context) {
        return GithubCodeSearchDialog(
          results: detail.codeSearchResults,
          loading: detail.codeSearchLoading,
          error: detail.codeSearchError,
          onSearch: (query) {
            final cmd = actions.submitCodeSearch(query);
            onDialogsChanged();
            return cmd;
          },
          onOpenResult: (item) {
            final cmd = actions.openCodeSearchResult(item);
            onDialogsChanged();
            return cmd;
          },
          onClose: wrapClose(actions.closeCodeSearch),
        );
      }),
      onRouteClosed: () => actions.closeCodeSearch(),
    ));
  }
  if (detail.commitDetailOpen) {
    routes.add((
      id: 'commit-detail',
      builder: (context) => listen((context) {
        return GithubCommitDetailDialog(
          detail: detail.commitDetail,
          loading: detail.commitDetailLoading,
          error: detail.commitDetailError,
          onClose: wrapClose(actions.closeCommitDetail),
          onOpenFullDiff: onOpenCommitDiff,
        );
      }),
      onRouteClosed: () => actions.closeCommitDetail(),
    ));
  }
  if (detail.dispatchOpen) {
    routes.add((
      id: 'dispatch-workflow',
      builder: (context) => listen((context) {
        return GithubDispatchWorkflowDialog(
          workflows: data.dashboard?.workflows ?? const [],
          ref: data.dashboard?.repository.defaultBranch ?? '',
          onDispatch: (workflow) {
            final cmd = actions.dispatchWorkflow(workflow);
            onDialogsChanged();
            return cmd;
          },
          onClose: wrapClose(actions.closeDispatchWorkflow),
        );
      }),
      onRouteClosed: () => actions.closeDispatchWorkflow(),
    ));
  }
  if (detail.releasesOpen) {
    routes.add((
      id: 'releases',
      builder: (context) => listen((context) {
        return GithubReleasesDialog(
          releases: detail.releases,
          loading: detail.releasesLoading,
          error: detail.releasesError,
          onOpenRelease: (release) {
            final cmd = actions.openReleaseUrl(release.htmlUrl);
            onDialogsChanged();
            return cmd;
          },
          onClose: wrapClose(actions.closeReleases),
        );
      }),
      onRouteClosed: () => actions.closeReleases(),
    ));
  }
  if (detail.runLogsOpen) {
    routes.add((
      id: 'run-logs',
      builder: (context) => listen((context) {
        return GithubRunLogsDialog(
          jobName: detail.runLogsJobName,
          text: detail.runLogsText,
          loading: detail.runLogsLoading,
          error: detail.runLogsError,
          onClose: wrapClose(actions.closeRunLogs),
        );
      }),
      onRouteClosed: () => actions.closeRunLogs(),
    ));
  }
  if (detail.helpOpen) {
    routes.add((
      id: 'help',
      builder: (context) => listen((context) {
        return GithubHelpDialog(
          rows: helpRows,
          onClose: wrapClose(detailLoader.closeHelp),
        );
      }),
      onRouteClosed: () => detailLoader.closeHelp(),
    ));
  }
  if (includeRepositoryDialogs && detail.repositoryListOpen) {
    routes.add((
      id: 'repository-list',
      builder: (context) => listen((context) {
        return GithubRepositoriesDialog(
          repositories: data.dashboard?.repositories ?? const [],
          currentRepository: data.dashboard?.repository.nameWithOwner,
          onClose: wrapClose(actions.closeRepositoryList),
          onSelect: (repository) {
            final cmd = onSelectRepository(repository);
            onDialogsChanged();
            return cmd;
          },
        );
      }),
      onRouteClosed: () => actions.closeRepositoryList(),
    ));
  }
  return routes;
}
