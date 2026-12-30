import 'package:artisanal/tui.dart' as tui;
import 'package:artisanal_widgets/widgets.dart' as w;

/// Assignee picker: filter by typing, `↑↓` move, `space`/`enter` toggle,
/// `esc` closes. Toggles apply immediately via [onToggle].
final class GithubAssigneesDialog extends w.StatefulWidget {
  GithubAssigneesDialog({
    required this.title,
    required this.users,
    required this.assigned,
    required this.loading,
    required this.error,
    required this.onToggle,
    required this.onClose,
    super.key,
  });

  final String title;
  final List<String> users;
  final Set<String> assigned;
  final bool loading;
  final String? error;
  final tui.Cmd? Function(String login) onToggle;
  final tui.Cmd? Function() onClose;

  @override
  w.State<GithubAssigneesDialog> createState() => _GithubAssigneesDialogState();
}

final class _GithubAssigneesDialogState extends w.State<GithubAssigneesDialog> {
  final _filterController = w.TextEditingController();
  int _selectedIndex = 0;

  @override
  void dispose() {
    _filterController.dispose();
    super.dispose();
  }

  List<String> get _filtered {
    final query = _filterController.text.trim().toLowerCase();
    if (query.isEmpty) return widget.users;
    return [
      for (final user in widget.users)
        if (user.toLowerCase().contains(query)) user,
    ];
  }

  @override
  tui.Cmd? handleIntercept(tui.Msg msg) {
    if (msg is! tui.KeyMsg) return null;
    final key = msg.key;
    if (key.type == tui.KeyType.escape) return widget.onClose();
    if (widget.loading) return null;
    final users = _filtered;
    if (users.isEmpty) return null;
    if (key.type == tui.KeyType.down || key.isChar('j')) {
      setState(() => _selectedIndex = (_selectedIndex + 1) % users.length);
      return tui.Cmd.none();
    }
    if (key.type == tui.KeyType.up || key.isChar('k')) {
      setState(
        () =>
            _selectedIndex = (_selectedIndex + users.length - 1) % users.length,
      );
      return tui.Cmd.none();
    }
    if (key.type == tui.KeyType.enter || key.type == tui.KeyType.space) {
      final index = _selectedIndex.clamp(0, users.length - 1);
      return widget.onToggle(users[index]);
    }
    return null;
  }

  @override
  w.Widget build(w.BuildContext context) {
    final theme = w.ThemeScope.of(context);
    final hint = theme.bodySmall.copy()..foreground(theme.muted);
    final users = _filtered;
    if (_selectedIndex >= users.length) {
      _selectedIndex = users.isEmpty ? 0 : users.length - 1;
    }
    const windowSize = 12;
    final start = users.isEmpty
        ? 0
        : (_selectedIndex - windowSize ~/ 2).clamp(
            0,
            users.length > windowSize ? users.length - windowSize : 0,
          );
    final visible = users.skip(start).take(windowSize).toList();

    return w.SizedBox(
      width: 56,
      child: w.Frame(
        background: theme.surface,
        padding: const w.EdgeInsets.only(left: 2, right: 2, top: 1, bottom: 1),
        child: w.Column(
          crossAxisAlignment: w.CrossAxisAlignment.stretch,
          children: [
            w.Row(
              mainAxisAlignment: w.MainAxisAlignment.spaceBetween,
              children: [
                w.Text(
                  'Assignees · ${widget.title}',
                  style: theme.titleMedium,
                  overflow: w.TextOverflow.ellipsis,
                  maxWidth: 44,
                ),
                w.Text('esc', style: hint),
              ],
            ),
            w.Frame(
              background: theme.resolvedSurfaceVariant,
              padding: const w.EdgeInsets.symmetric(horizontal: 1),
              child: w.TextField(
                controller: _filterController,
                prompt: 'filter> ',
                placeholder: 'login',
                autofocus: true,
                maxLines: 1,
              ),
            ),
            w.SizedBox(height: 1),
            if (widget.loading)
              w.Text('Loading assignable users from gh...', style: hint)
            else if (widget.error != null)
              w.Text(
                widget.error!,
                style: theme.bodyMedium.copy()..foreground(theme.error),
              )
            else if (users.isEmpty)
              w.Text('No matching users.', style: hint)
            else
              for (var i = 0; i < visible.length; i++)
                _row(theme, visible[i], selected: start + i == _selectedIndex),
            w.SizedBox(height: 1),
            w.Text('↑↓ select | space toggle | esc done', style: hint),
          ],
        ),
      ),
    );
  }

  w.Widget _row(w.Theme theme, String login, {required bool selected}) {
    final assigned = widget.assigned.contains(login);
    final style = theme.bodyMedium.copy()
      ..foreground(
        selected ? theme.listRowSelectedForeground : theme.listRowForeground,
      );
    return w.GestureDetector(
      onTap: () => widget.onToggle(login),
      child: w.Container(
        color: selected ? theme.listRowSelectedBackground : null,
        padding: const w.EdgeInsets.symmetric(horizontal: 1),
        child: w.Text(
          '${assigned ? '[x]' : '[ ]'} $login',
          style: style,
          overflow: w.TextOverflow.ellipsis,
          maxWidth: 50,
        ),
      ),
    );
  }
}
