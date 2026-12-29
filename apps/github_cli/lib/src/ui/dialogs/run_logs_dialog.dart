import 'package:artisanal/tui.dart' as tui;
import 'package:artisanal_widgets/widgets.dart' as w;

/// Plain-text job logs viewer for a workflow run job.
final class GithubRunLogsDialog extends w.StatefulWidget {
  GithubRunLogsDialog({
    required this.jobName,
    required this.text,
    required this.loading,
    required this.error,
    required this.onClose,
    super.key,
  });

  final String jobName;
  final String text;
  final bool loading;
  final String? error;
  final tui.Cmd? Function() onClose;

  @override
  w.State<GithubRunLogsDialog> createState() => _GithubRunLogsDialogState();
}

final class _GithubRunLogsDialogState extends w.State<GithubRunLogsDialog> {
  final _scrollController = w.WidgetScrollController();

  @override
  tui.Cmd? handleIntercept(tui.Msg msg) {
    if (msg is! tui.KeyMsg) return null;
    final key = msg.key;
    if (key.type == tui.KeyType.escape || key.isChar('q')) {
      return widget.onClose();
    }
    if (key.isChar('j') || key.type == tui.KeyType.down) {
      _scrollController.scrollBy(1);
      return tui.Cmd.none();
    }
    if (key.isChar('k') || key.type == tui.KeyType.up) {
      _scrollController.scrollBy(-1);
      return tui.Cmd.none();
    }
    if (key.type == tui.KeyType.pageDown) {
      _scrollController.scrollBy(10);
      return tui.Cmd.none();
    }
    if (key.type == tui.KeyType.pageUp) {
      _scrollController.scrollBy(-10);
      return tui.Cmd.none();
    }
    return null;
  }

  @override
  w.Widget build(w.BuildContext context) {
    final theme = w.ThemeScope.of(context);
    final hint = theme.bodySmall.copy()..foreground(theme.muted);
    final monoStyle = theme.bodySmall;
    final lines = widget.text.split('\n');

    return w.SizedBox(
      width: 100,
      height: 30,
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
                  'Job logs — ${widget.jobName}',
                  style: theme.titleMedium,
                  overflow: w.TextOverflow.ellipsis,
                  maxWidth: 80,
                ),
                w.Text('esc', style: hint),
              ],
            ),
            w.SizedBox(height: 1),
            w.Expanded(
              child: widget.error != null
                  ? w.Text(
                      widget.error!,
                      style: theme.bodyMedium.copy()..foreground(theme.error),
                    )
                  : widget.loading
                  ? w.Text('Loading logs from gh...', style: hint)
                  : w.Scrollbar(
                      controller: _scrollController,
                      child: w.VirtualListView.builder(
                        controller: _scrollController,
                        variableHeight: true,
                        estimatedItemExtent: 1,
                        itemCount: lines.length,
                        itemBuilder: (context, index) => w.Text(
                          lines[index].isEmpty ? ' ' : lines[index],
                          style: monoStyle,
                          softWrap: false,
                          overflow: w.TextOverflow.ellipsis,
                          maxWidth: 96,
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
