import 'package:artisanal/tui.dart' as tui;
import 'package:artisanal_widgets/widgets.dart' as w;

import '../../models/display_item.dart';
import '../../models/review_comment.dart';

/// Submit a review verdict (approve / request changes / comment) with
/// an optional summary body. `tab`/`←→` or `1`/`2`/`3` pick the verdict,
/// `enter` submits, `esc` cancels.
final class GithubSubmitReviewDialog extends w.StatefulWidget {
  GithubSubmitReviewDialog({
    required this.item,
    required this.error,
    required this.running,
    required this.onSubmit,
    required this.onCancel,
    super.key,
  });

  final GithubDisplayItem item;
  final String? error;
  final bool running;
  final tui.Cmd? Function(GithubReviewEvent event, String body) onSubmit;
  final tui.Cmd? Function() onCancel;

  @override
  w.State<GithubSubmitReviewDialog> createState() =>
      _GithubSubmitReviewDialogState();
}

final class _GithubSubmitReviewDialogState
    extends w.State<GithubSubmitReviewDialog> {
  final _controller = w.TextEditingController();
  final _focus = w.FocusController();
  int _eventIndex = 0;
  String? _localError;

  static const _events = GithubReviewEvent.values;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  GithubReviewEvent get _event => _events[_eventIndex];

  @override
  tui.Cmd? handleIntercept(tui.Msg msg) {
    if (msg is! tui.KeyMsg) return null;
    final key = msg.key;
    if (key.type == tui.KeyType.escape) return widget.onCancel();
    if (widget.running) return null;
    if (key.type == tui.KeyType.tab) {
      setState(() {
        _eventIndex =
            (_eventIndex + (key.shift ? _events.length - 1 : 1)) %
            _events.length;
        _localError = null;
      });
      return tui.Cmd.none();
    }
    if (key.type == tui.KeyType.left) {
      setState(() {
        _eventIndex = (_eventIndex + _events.length - 1) % _events.length;
        _localError = null;
      });
      return tui.Cmd.none();
    }
    if (key.type == tui.KeyType.right) {
      setState(() {
        _eventIndex = (_eventIndex + 1) % _events.length;
        _localError = null;
      });
      return tui.Cmd.none();
    }
    if (key.isChar('1') || key.isChar('2') || key.isChar('3')) {
      setState(() {
        _eventIndex = key.isChar('1')
            ? 0
            : key.isChar('2')
            ? 1
            : 2;
        _localError = null;
      });
      return tui.Cmd.none();
    }
    if (key.type == tui.KeyType.enter) {
      final body = _controller.text.trim();
      if (_event != GithubReviewEvent.approve && body.isEmpty) {
        setState(() {
          _localError =
              'A body is required for ${_event.label.toLowerCase()} reviews.';
        });
        return tui.Cmd.none();
      }
      return widget.onSubmit(_event, body);
    }
    return null;
  }

  @override
  w.Widget build(w.BuildContext context) {
    final theme = w.ThemeScope.of(context);
    final hint = theme.bodySmall.copy()..foreground(theme.muted);
    final error = _localError ?? widget.error;
    final errorStyle = theme.bodySmall.copy()..foreground(theme.error);
    final selectedStyle = theme.bodyMedium.copy()
      ..foreground(theme.primary)
      ..bold();
    final unselectedStyle = theme.bodyMedium.copy()..foreground(theme.muted);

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
                  'Submit review  PR #${widget.item.number}',
                  style: theme.titleMedium,
                ),
                if (widget.running)
                  w.SpinnerIndicator()
                else
                  w.Text('esc', style: hint),
              ],
            ),
            w.SizedBox(height: 1),
            w.Row(
              gap: 2,
              children: [
                for (var i = 0; i < _events.length; i++)
                  w.Text(
                    '${i + 1} ${_events[i].label}',
                    style: i == _eventIndex ? selectedStyle : unselectedStyle,
                  ),
              ],
            ),
            w.SizedBox(height: 1),
            w.Frame(
              background: theme.resolvedSurfaceVariant,
              padding: const w.EdgeInsets.symmetric(horizontal: 1),
              child: w.TextField(
                controller: _controller,
                focusController: _focus,
                prompt: '> ',
                placeholder: _event == GithubReviewEvent.approve
                    ? 'Review summary (optional for approval)'
                    : 'Review summary (required)',
                autofocus: true,
                maxLines: 1,
              ),
            ),
            if (error != null) w.Text(error, style: errorStyle),
            w.Text('tab verdict | enter submit | esc cancel', style: hint),
          ],
        ),
      ),
    );
  }
}
