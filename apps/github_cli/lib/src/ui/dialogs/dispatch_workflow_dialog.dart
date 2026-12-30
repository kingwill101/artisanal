import 'package:artisanal/tui.dart' as tui;
import 'package:artisanal_widgets/widgets.dart' as w;

import '../../models/workflow.dart';

/// Workflow dispatch picker: `↑↓` selects, `enter` dispatches on the
/// repository's default branch, `esc` closes. Workflows without
/// `workflow_dispatch` support will fail at the API with an error
/// notice.
final class GithubDispatchWorkflowDialog extends w.StatefulWidget {
  GithubDispatchWorkflowDialog({
    required this.workflows,
    required this.ref,
    required this.onDispatch,
    required this.onClose,
    super.key,
  });

  final List<GithubWorkflowItem> workflows;
  final String ref;
  final tui.Cmd? Function(GithubWorkflowItem workflow) onDispatch;
  final tui.Cmd? Function() onClose;

  @override
  w.State<GithubDispatchWorkflowDialog> createState() =>
      _GithubDispatchWorkflowDialogState();
}

final class _GithubDispatchWorkflowDialogState
    extends w.State<GithubDispatchWorkflowDialog> {
  int _selectedIndex = 0;

  List<GithubWorkflowItem> get _active => [
    for (final workflow in widget.workflows)
      if (workflow.state == 'active') workflow,
  ];

  @override
  tui.Cmd? handleIntercept(tui.Msg msg) {
    if (msg is! tui.KeyMsg) return null;
    final key = msg.key;
    if (key.type == tui.KeyType.escape) return widget.onClose();
    final workflows = _active;
    if (key.isChar('j') || key.type == tui.KeyType.down) {
      if (workflows.isNotEmpty) {
        setState(
          () => _selectedIndex = (_selectedIndex + 1) % workflows.length,
        );
      }
      return tui.Cmd.none();
    }
    if (key.isChar('k') || key.type == tui.KeyType.up) {
      if (workflows.isNotEmpty) {
        setState(
          () => _selectedIndex =
              (_selectedIndex + workflows.length - 1) % workflows.length,
        );
      }
      return tui.Cmd.none();
    }
    if (key.type == tui.KeyType.enter && workflows.isNotEmpty) {
      return widget.onDispatch(
        workflows[_selectedIndex.clamp(0, workflows.length - 1)],
      );
    }
    return null;
  }

  @override
  w.Widget build(w.BuildContext context) {
    final theme = w.ThemeScope.of(context);
    final hint = theme.bodySmall.copy()..foreground(theme.muted);
    final workflows = _active;
    if (_selectedIndex >= workflows.length) {
      _selectedIndex = workflows.isEmpty ? 0 : workflows.length - 1;
    }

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
                w.Text('Dispatch workflow', style: theme.titleMedium),
                w.Text('esc', style: hint),
              ],
            ),
            w.Text('On ref: ${widget.ref}', style: hint),
            w.SizedBox(height: 1),
            if (workflows.isEmpty)
              w.Text('No active workflows in this repository.', style: hint)
            else
              for (var i = 0; i < workflows.length && i < 12; i++)
                w.Text(
                  '${i == _selectedIndex ? '▸' : ' '} ${workflows[i].name}',
                  style: i == _selectedIndex
                      ? (theme.bodyMedium.copy()
                          ..foreground(theme.primary)
                          ..bold())
                      : theme.bodyMedium,
                  overflow: w.TextOverflow.ellipsis,
                  maxWidth: 66,
                ),
            w.SizedBox(height: 1),
            w.Text('↑↓ select | enter dispatch | esc cancel', style: hint),
          ],
        ),
      ),
    );
  }
}
