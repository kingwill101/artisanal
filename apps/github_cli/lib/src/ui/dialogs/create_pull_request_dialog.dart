import 'package:artisanal/tui.dart' as tui;
import 'package:artisanal_widgets/widgets.dart' as w;

/// Wizard-style create-PR dialog: branch → title → body → draft.
/// `↑↓`/`j`/`k` pick a branch, `enter` advances (and submits on the
/// last step), `space` toggles draft on the last step, `esc` cancels.
final class GithubCreatePullRequestDialog extends w.StatefulWidget {
  GithubCreatePullRequestDialog({
    required this.repository,
    required this.branches,
    required this.branchesLoading,
    required this.branchesError,
    required this.error,
    required this.running,
    required this.onSubmit,
    required this.onCancel,
    super.key,
  });

  final String repository;
  final List<String> branches;
  final bool branchesLoading;
  final String? branchesError;
  final String? error;
  final bool running;
  final tui.Cmd? Function({
    required String branch,
    required String title,
    required String body,
    required bool draft,
  })
  onSubmit;
  final tui.Cmd? Function() onCancel;

  @override
  w.State<GithubCreatePullRequestDialog> createState() =>
      _GithubCreatePullRequestDialogState();
}

final class _GithubCreatePullRequestDialogState
    extends w.State<GithubCreatePullRequestDialog> {
  static const _steps = <String>['Branch', 'Title', 'Body', 'Draft'];

  final _controller = w.TextEditingController();
  final _focus = w.FocusController();
  int _step = 0;
  int _branchIndex = 0;
  bool _draft = false;
  String _title = '';
  String _body = '';
  String? _localError;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _advance() {
    if (_step == 0) {
      if (widget.branches.isEmpty) {
        setState(() => _localError = 'No branches to choose from yet.');
        return;
      }
      setState(() {
        _step++;
        _localError = null;
      });
      return;
    }
    if (_step == 1) {
      _title = _controller.text;
      if (_title.trim().isEmpty) {
        setState(() => _localError = 'Title is required.');
        return;
      }
      setState(() {
        _step++;
        _controller.clear();
        _localError = null;
      });
      return;
    }
    if (_step == 2) {
      _body = _controller.text;
      setState(() {
        _step++;
        _localError = null;
      });
    }
  }

  void _back() {
    if (_step == 0) return;
    if (_step == 1) _title = _controller.text;
    if (_step == 2) _body = _controller.text;
    setState(() {
      _step--;
      _localError = null;
      if (_step == 1) {
        _controller.value = w.TextEditingValue(
          text: _title,
          selection: w.TextSelection.collapsed(offset: _title.length),
        );
      }
      if (_step == 2) {
        _controller.value = w.TextEditingValue(
          text: _body,
          selection: w.TextSelection.collapsed(offset: _body.length),
        );
      }
    });
  }

  @override
  tui.Cmd? handleIntercept(tui.Msg msg) {
    if (msg is! tui.KeyMsg) return null;
    final key = msg.key;
    if (key.type == tui.KeyType.escape) return widget.onCancel();
    if (widget.running) return null;
    if (key.type == tui.KeyType.tab && key.shift) {
      _back();
      return tui.Cmd.none();
    }
    if (_step == 0) {
      if (key.isChar('j') || key.type == tui.KeyType.down) {
        if (widget.branches.isNotEmpty) {
          setState(
            () => _branchIndex = (_branchIndex + 1) % widget.branches.length,
          );
        }
        return tui.Cmd.none();
      }
      if (key.isChar('k') || key.type == tui.KeyType.up) {
        if (widget.branches.isNotEmpty) {
          setState(
            () => _branchIndex =
                (_branchIndex + widget.branches.length - 1) %
                widget.branches.length,
          );
        }
        return tui.Cmd.none();
      }
      if (key.type == tui.KeyType.enter) {
        _advance();
        return tui.Cmd.none();
      }
      return null;
    }
    if (_step == 3) {
      if (key.isChar(' ')) {
        setState(() => _draft = !_draft);
        return tui.Cmd.none();
      }
      if (key.type == tui.KeyType.enter) {
        return widget.onSubmit(
          branch: widget
              .branches[_branchIndex.clamp(0, widget.branches.length - 1)],
          title: _title,
          body: _body,
          draft: _draft,
        );
      }
      return null;
    }
    if (key.type == tui.KeyType.enter) {
      _advance();
      return tui.Cmd.none();
    }
    return null;
  }

  @override
  w.Widget build(w.BuildContext context) {
    final theme = w.ThemeScope.of(context);
    final hint = theme.bodySmall.copy()..foreground(theme.muted);
    final error = _localError ?? widget.error;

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
                  'New pull request · ${widget.repository}',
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
              'Step ${_step + 1}/${_steps.length} · ${_steps[_step]}',
              style: hint,
            ),
            if (_step == 0) ...[
              if (widget.branchesLoading)
                w.Text('Loading branches…', style: hint)
              else if (widget.branchesError != null)
                w.Text(
                  widget.branchesError!,
                  style: theme.bodyMedium.copy()..foreground(theme.error),
                )
              else
                for (var i = 0; i < widget.branches.length; i++)
                  w.Text(
                    i == _branchIndex
                        ? '› ${widget.branches[i]}'
                        : '  ${widget.branches[i]}',
                    style: i == _branchIndex
                        ? (theme.bodyMedium.copy()..foreground(theme.warning))
                        : hint,
                    overflow: w.TextOverflow.ellipsis,
                    maxWidth: 72,
                  ),
            ] else if (_step < 3)
              w.Frame(
                background: theme.resolvedSurfaceVariant,
                padding: const w.EdgeInsets.symmetric(horizontal: 1),
                child: w.TextField(
                  controller: _controller,
                  focusController: _focus,
                  prompt: '> ',
                  placeholder: _step == 1
                      ? 'Pull request title'
                      : 'Body (Markdown allowed)',
                  autofocus: true,
                  maxLines: _step == 2 ? 5 : 1,
                ),
              )
            else
              w.Text(
                'Draft: ${_draft ? 'yes' : 'no'} (space to toggle)',
                style: theme.bodyMedium,
              ),
            if (_step > 0)
              w.Text(
                'Branch: ${widget.branches.isEmpty ? '' : widget.branches[_branchIndex.clamp(0, widget.branches.length - 1)]}',
                style: hint,
                overflow: w.TextOverflow.ellipsis,
                maxWidth: 72,
              ),
            if (_step > 1)
              w.Text(
                'Title: $_title',
                style: hint,
                overflow: w.TextOverflow.ellipsis,
                maxWidth: 72,
              ),
            if (error != null)
              w.Text(
                error,
                style: theme.bodyMedium.copy()..foreground(theme.error),
              ),
            w.Text(
              _step == 0
                  ? '↑↓ branch | enter continue | shift+tab back | esc cancel'
                  : 'enter continue | shift+tab back | esc cancel',
              style: hint,
            ),
          ],
        ),
      ),
    );
  }
}
