import 'package:artisanal/tui.dart' as tui;
import 'package:artisanal_widgets/widgets.dart' as w;

import '../../models/pull_request_commit.dart';
import '../../utils/time.dart';

/// Commit detail: full message, changed files, and the selected
/// file's patch. `↑↓`/`j`/`k` pick a file, `esc`/`q` closes.
final class GithubCommitDetailDialog extends w.StatefulWidget {
  GithubCommitDetailDialog({
    required this.detail,
    required this.loading,
    required this.error,
    required this.onClose,
    this.onOpenFullDiff,
    super.key,
  });

  final GithubCommitDetail? detail;
  final bool loading;
  final String? error;
  final tui.Cmd? Function() onClose;

  /// Opens the full diff viewer route for [file] (Enter key).
  final void Function(GithubCommitFile file)? onOpenFullDiff;

  @override
  w.State<GithubCommitDetailDialog> createState() =>
      _GithubCommitDetailDialogState();
}

final class _GithubCommitDetailDialogState
    extends w.State<GithubCommitDetailDialog> {
  final _scrollController = w.WidgetScrollController();
  int _selectedFile = 0;

  @override
  tui.Cmd? handleIntercept(tui.Msg msg) {
    if (msg is! tui.KeyMsg) return null;
    final key = msg.key;
    if (key.type == tui.KeyType.escape || key.isChar('q')) {
      return widget.onClose();
    }
    final files = widget.detail?.files ?? const <GithubCommitFile>[];
    if (files.isEmpty) return null;
    if (key.isChar('j') || key.type == tui.KeyType.down) {
      setState(() => _selectedFile = (_selectedFile + 1) % files.length);
      return tui.Cmd.none();
    }
    if (key.isChar('k') || key.type == tui.KeyType.up) {
      setState(
        () => _selectedFile = (_selectedFile + files.length - 1) % files.length,
      );
      return tui.Cmd.none();
    }
    if (key.type == tui.KeyType.enter) {
      widget.onOpenFullDiff?.call(
        files[_selectedFile.clamp(0, files.length - 1)],
      );
      return tui.Cmd.none();
    }
    return null;
  }

  @override
  w.Widget build(w.BuildContext context) {
    final theme = w.ThemeScope.of(context);
    final hint = theme.bodySmall.copy()..foreground(theme.muted);
    final detail = widget.detail;
    final files = detail?.files ?? const <GithubCommitFile>[];
    if (_selectedFile >= files.length) {
      _selectedFile = files.isEmpty ? 0 : files.length - 1;
    }
    final patchLines = (files.isEmpty ? '' : files[_selectedFile].patch).split(
      '\n',
    );

    return w.SizedBox(
      width: 104,
      height: 38,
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
                  detail == null
                      ? 'Commit details'
                      : 'Commit ${detail.sha.length > 7 ? detail.sha.substring(0, 7) : detail.sha}',
                  style: theme.titleMedium,
                ),
                w.Text('esc', style: hint),
              ],
            ),
            if (widget.loading)
              w.Text('Loading commit from gh...', style: hint)
            else if (widget.error != null)
              w.Text(
                widget.error!,
                style: theme.bodyMedium.copy()..foreground(theme.error),
              )
            else if (detail != null) ...[
              w.Text(
                '${detail.authorName} · ${relativeGithubTime(detail.committedAt)}',
                style: hint,
              ),
              w.Text(
                detail.message.split('\n').first,
                style: theme.bodyMedium.copy()..bold(),
                overflow: w.TextOverflow.ellipsis,
                maxWidth: 98,
              ),
              w.SizedBox(height: 1),
              for (var i = 0; i < files.length && i < 8; i++)
                w.Text(
                  '${i == _selectedFile ? '▸' : ' '} ${files[i].filename} '
                  '(+${files[i].additions} -${files[i].deletions})',
                  style: i == _selectedFile
                      ? (theme.bodyMedium.copy()
                          ..foreground(theme.primary)
                          ..bold())
                      : theme.bodyMedium,
                  overflow: w.TextOverflow.ellipsis,
                  maxWidth: 98,
                ),
              if (files.length > 8)
                w.Text('+${files.length - 8} more files', style: hint),
              w.SizedBox(height: 1),
              w.Expanded(
                child: w.Scrollbar(
                  controller: _scrollController,
                  child: w.VirtualListView.builder(
                    controller: _scrollController,
                    variableHeight: true,
                    estimatedItemExtent: 2,
                    itemCount: patchLines.length,
                    itemBuilder: (context, index) => w.Text(
                      patchLines[index].isEmpty ? ' ' : patchLines[index],
                      style: theme.bodySmall,
                      softWrap: true,
                    ),
                  ),
                ),
              ),
              w.Text(
                '↑↓ files | enter full diff viewer | esc close',
                style: hint,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
