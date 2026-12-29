import 'package:artisanal/tui.dart' as tui;
import 'package:artisanal_widgets/widgets.dart' as w;

/// Shortcut rows shown by [GithubHelpDialog] in the dashboard.
const githubDashboardShortcutHelpRows = <(String key, String description)>[
  ('↑↓ / j k', 'move selection (scroll when focused)'),
  ('pgup/pgdn', 'page selection (scroll when focused)'),
  ('ctrl+d / ctrl+u', 'page selection'),
  ('n', 'load next page'),
  ('enter / f', 'focus detail pane'),
  ('esc / f', 'back to split view'),
  ('1 2 3 4 5', 'overview / issues / PRs / actions / inbox tabs'),
  ('tab / ←→', 'next tab (detail tabs when focused)'),
  ('shift+tab / ←→', 'previous tab'),
  ('d', 'diff (Files changed tab)'),
  ('X', 'resolve / unresolve thread at line (in diff)'),
  ('F', 'toggle diff files sidebar'),
  ('c', 'conversation / comments'),
  ('v', 'review comments'),
  ('V', 'submit review (approve / request changes)'),
  ('i', 'workflow run info'),
  ('W', 'dispatch workflow'),
  ('R', 'rerun failed jobs (run tab)'),
  ('l', 'job logs (run tab)'),
  ('a', 'comment'),
  ('E', 'edit title'),
  ('C', 'create issue (repository mode)'),
  ('B', 'browse repository files'),
  ('S', 'search code'),
  ('b / l', 'labels'),
  ('x', 'remove labels (mark notification done in inbox)'),
  ('m', 'merge'),
  ('o', 'open in browser'),
  ('ctrl+o', 'switch repository'),
  ('/', 'search issues and PRs'),
  ('p', 'command palette'),
  ('t', 'cycle theme'),
  ('r', 'refresh'),
  ('?', 'this help'),
  ('q', 'quit'),
];

/// Shortcut rows shown by [GithubHelpDialog] in the single-PR view.
const githubPullRequestShortcutHelpRows = <(String key, String description)>[
  ('↑↓ / j k', 'scroll'),
  ('pgup/pgdn', 'page scroll'),
  ('ctrl+d / ctrl+u', 'page scroll'),
  ('tab / ←→', 'next detail tab'),
  ('shift+tab', 'previous detail tab'),
  ('c', 'conversation'),
  ('v', 'review comments'),
  ('V', 'submit review (approve / request changes)'),
  ('d', 'files changed (diff)'),
  ('enter / a', 'comment on diff line'),
  ('v', 'toggle diff range selection'),
  ('s', 'cycle diff layout'),
  ('h / l', 'diff side (old / new)'),
  ('X', 'resolve / unresolve thread at line'),
  ('F', 'toggle diff files sidebar'),
  ('[ ]', 'previous / next diff file'),
  ('a', 'add comment'),
  ('m', 'merge'),
  ('b / l', 'labels'),
  ('x', 'remove labels'),
  ('o', 'open in browser'),
  ('/', 'search'),
  ('p', 'command palette'),
  ('t', 'cycle theme'),
  ('r', 'refresh'),
  ('?', 'this help'),
  ('q', 'quit'),
  ('N / B', 'next / previous PR'),
  ('E', 'edit title'),
  ('D', 'open dashboard'),
  ('g / G', 'scroll to top / bottom'),
];

/// Read-only shortcut reference dialog, opened with `?`.
final class GithubHelpDialog extends w.StatefulWidget {
  GithubHelpDialog({required this.rows, required this.onClose, super.key});

  final List<(String key, String description)> rows;
  final tui.Cmd? Function() onClose;

  @override
  w.State<GithubHelpDialog> createState() => _GithubHelpDialogState();
}

final class _GithubHelpDialogState extends w.State<GithubHelpDialog> {
  @override
  tui.Cmd? handleIntercept(tui.Msg msg) {
    if (msg is! tui.KeyMsg) return null;
    final key = msg.key;
    if (key.type == tui.KeyType.escape || key.isChar('q') || key.isChar('?')) {
      return widget.onClose();
    }
    return null;
  }

  @override
  w.Widget build(w.BuildContext context) {
    final theme = w.ThemeScope.of(context);
    final keyStyle = theme.bodyMedium.copy()..foreground(theme.warning);
    final descStyle = theme.bodyMedium.copy()..foreground(theme.muted);
    final hint = theme.bodySmall.copy()..foreground(theme.muted);

    return w.SizedBox(
      width: 72,
      child: w.Frame(
        background: theme.surface,
        padding: const w.EdgeInsets.only(left: 2, right: 2, top: 1, bottom: 1),
        child: w.Column(
          crossAxisAlignment: w.CrossAxisAlignment.stretch,
          children: [
            w.Row(
              mainAxisAlignment: w.MainAxisAlignment.spaceBetween,
              children: [
                w.Text('Keyboard shortcuts', style: theme.titleMedium),
                w.Text('esc', style: hint),
              ],
            ),
            w.SizedBox(height: 1),
            for (final (key, description) in widget.rows)
              w.Row(
                gap: 1,
                children: [
                  w.SizedBox(width: 18, child: w.Text(key, style: keyStyle)),
                  w.Expanded(child: w.Text(description, style: descStyle)),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
