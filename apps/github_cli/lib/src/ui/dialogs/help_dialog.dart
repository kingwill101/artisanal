import 'package:artisanal/tui.dart' as tui;
import 'package:artisanal_widgets/widgets.dart' as w;

/// Read-only shortcut reference dialog, opened with `?`. Rows are
/// derived from the registered hub catalogs (see
/// `githubHelpRowsFromBindings`), not maintained by hand.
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
