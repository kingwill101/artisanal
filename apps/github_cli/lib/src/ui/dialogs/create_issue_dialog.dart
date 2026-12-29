import 'package:artisanal/tui.dart' as tui;
import 'package:artisanal_widgets/widgets.dart' as w;

/// Wizard-style create-issue dialog: title → body → labels → assignees.
/// `enter` advances (and submits on the last step), `esc` cancels.
final class GithubCreateIssueDialog extends w.StatefulWidget {
  GithubCreateIssueDialog({
    required this.repository,
    required this.error,
    required this.running,
    required this.onSubmit,
    required this.onCancel,
    super.key,
  });

  final String repository;
  final String? error;
  final bool running;
  final tui.Cmd? Function({
    required String title,
    required String body,
    required List<String> labels,
    required List<String> assignees,
  })
  onSubmit;
  final tui.Cmd? Function() onCancel;

  @override
  w.State<GithubCreateIssueDialog> createState() =>
      _GithubCreateIssueDialogState();
}

final class _GithubCreateIssueDialogState
    extends w.State<GithubCreateIssueDialog> {
  static const _steps = <({String label, String hint})>[
    (label: 'Title', hint: 'Issue title'),
    (label: 'Body', hint: 'Issue body (Markdown allowed)'),
    (label: 'Labels', hint: 'comma-separated, optional'),
    (label: 'Assignees', hint: 'comma-separated logins, optional'),
  ];

  final _controller = w.TextEditingController();
  final _focus = w.FocusController();
  final _values = <String>['', '', '', ''];
  int _step = 0;
  String? _localError;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  List<String> _splitCsv(String value) => [
    for (final part in value.split(','))
      if (part.trim().isNotEmpty) part.trim(),
  ];

  @override
  tui.Cmd? handleIntercept(tui.Msg msg) {
    if (msg is! tui.KeyMsg) return null;
    final key = msg.key;
    if (key.type == tui.KeyType.escape) return widget.onCancel();
    if (widget.running) return null;
    if (key.type == tui.KeyType.tab && key.shift) {
      if (_step > 0) {
        _values[_step] = _controller.text;
        setState(() {
          _step--;
          _controller.value = w.TextEditingValue(
            text: _values[_step],
            selection: w.TextSelection.collapsed(offset: _values[_step].length),
          );
          _localError = null;
        });
      }
      return tui.Cmd.none();
    }
    if (key.type == tui.KeyType.enter) {
      final value = _controller.text;
      if (_step == 0 && value.trim().isEmpty) {
        setState(() => _localError = 'Title is required.');
        return tui.Cmd.none();
      }
      _values[_step] = value;
      if (_step < _steps.length - 1) {
        setState(() {
          _step++;
          _controller.clear();
          _localError = null;
        });
        return tui.Cmd.none();
      }
      return widget.onSubmit(
        title: _values[0],
        body: _values[1],
        labels: _splitCsv(_values[2]),
        assignees: _splitCsv(_values[3]),
      );
    }
    return null;
  }

  @override
  w.Widget build(w.BuildContext context) {
    final theme = w.ThemeScope.of(context);
    final hint = theme.bodySmall.copy()..foreground(theme.muted);
    final error = _localError ?? widget.error;
    final step = _steps[_step];

    return w.SizedBox(
      width: 78,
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
                  'New issue · ${widget.repository}',
                  style: theme.titleMedium,
                  overflow: w.TextOverflow.ellipsis,
                  maxWidth: 62,
                ),
                if (widget.running)
                  w.SpinnerIndicator()
                else
                  w.Text('esc', style: hint),
              ],
            ),
            w.Text(
              'Step ${_step + 1}/${_steps.length} · ${step.label}',
              style: hint,
            ),
            w.Frame(
              background: theme.resolvedSurfaceVariant,
              padding: const w.EdgeInsets.symmetric(horizontal: 1),
              child: w.TextField(
                controller: _controller,
                focusController: _focus,
                prompt: '> ',
                placeholder: step.hint,
                autofocus: true,
                maxLines: _step == 1 ? 5 : 1,
              ),
            ),
            if (_step > 0)
              w.Text(
                '${_steps[_step - 1].label}: ${_values[_step - 1]}',
                style: hint,
                overflow: w.TextOverflow.ellipsis,
                maxWidth: 72,
              ),
            if (error != null)
              w.Text(
                error,
                style: theme.bodyMedium.copy()..foreground(theme.error),
              ),
            w.Text('enter continue | shift+tab back | esc cancel', style: hint),
          ],
        ),
      ),
    );
  }
}
