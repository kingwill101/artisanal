import 'package:artisanal/tui.dart' as tui;
import 'package:artisanal_widgets/widgets.dart' as w;

import '../../models/repo_entry.dart';

/// Code search dialog: type a query, `enter` searches once (results
/// then take focus), `↑↓` selects a result, `enter` opens the file in
/// the repository browser, `esc` closes.
final class GithubCodeSearchDialog extends w.StatefulWidget {
  GithubCodeSearchDialog({
    required this.results,
    required this.loading,
    required this.error,
    required this.onSearch,
    required this.onOpenResult,
    required this.onClose,
    super.key,
  });

  final List<GithubCodeSearchItem> results;
  final bool loading;
  final String? error;
  final tui.Cmd? Function(String query) onSearch;
  final tui.Cmd? Function(GithubCodeSearchItem item) onOpenResult;
  final tui.Cmd? Function() onClose;

  @override
  w.State<GithubCodeSearchDialog> createState() =>
      _GithubCodeSearchDialogState();
}

final class _GithubCodeSearchDialogState
    extends w.State<GithubCodeSearchDialog> {
  final _controller = w.TextEditingController();
  int _selectedIndex = 0;
  bool _searched = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  tui.Cmd? handleIntercept(tui.Msg msg) {
    if (msg is! tui.KeyMsg) return null;
    final key = msg.key;
    if (key.type == tui.KeyType.escape) return widget.onClose();
    final results = widget.results;
    if (key.type == tui.KeyType.down) {
      if (results.isNotEmpty) {
        setState(() => _selectedIndex = (_selectedIndex + 1) % results.length);
      }
      return tui.Cmd.none();
    }
    if (key.type == tui.KeyType.up) {
      if (results.isNotEmpty) {
        setState(
          () => _selectedIndex =
              (_selectedIndex + results.length - 1) % results.length,
        );
      }
      return tui.Cmd.none();
    }
    if (key.type == tui.KeyType.enter) {
      if (_searched && results.isNotEmpty) {
        return widget.onOpenResult(
          results[_selectedIndex.clamp(0, results.length - 1)],
        );
      }
      setState(() => _searched = true);
      return widget.onSearch(_controller.text);
    }
    return null;
  }

  @override
  w.Widget build(w.BuildContext context) {
    final theme = w.ThemeScope.of(context);
    final hint = theme.bodySmall.copy()..foreground(theme.muted);
    final results = widget.results;
    if (_selectedIndex >= results.length) {
      _selectedIndex = results.isEmpty ? 0 : results.length - 1;
    }
    const windowSize = 16;
    final start = (_selectedIndex - windowSize ~/ 2).clamp(
      0,
      results.length > windowSize ? results.length - windowSize : 0,
    );
    final visible = results.skip(start).take(windowSize).toList();

    return w.SizedBox(
      width: 100,
      child: w.Frame(
        background: theme.surface,
        padding: const w.EdgeInsets.only(left: 2, right: 2, top: 1, bottom: 1),
        child: w.Column(
          crossAxisAlignment: w.CrossAxisAlignment.stretch,
          children: [
            w.Row(
              mainAxisAlignment: w.MainAxisAlignment.spaceBetween,
              children: [
                w.Text('Search code', style: theme.titleMedium),
                w.Text('esc', style: hint),
              ],
            ),
            w.Frame(
              background: theme.resolvedSurfaceVariant,
              padding: const w.EdgeInsets.symmetric(horizontal: 1),
              child: w.TextField(
                controller: _controller,
                prompt: 'query> ',
                placeholder: 'ellipsize in:file path:lib',
                autofocus: true,
                maxLines: 1,
              ),
            ),
            w.SizedBox(height: 1),
            if (widget.loading)
              w.Text('Searching code on GitHub...', style: hint)
            else if (widget.error != null)
              w.Text(
                widget.error!,
                style: theme.bodyMedium.copy()..foreground(theme.error),
              )
            else if (_searched && results.isEmpty)
              w.Text('No code results.', style: hint)
            else
              for (var i = 0; i < visible.length; i++)
                _row(theme, visible[i], start + i == _selectedIndex),
            w.SizedBox(height: 1),
            w.Text(
              _searched && results.isNotEmpty
                  ? '↑↓ select | enter open file | esc close'
                  : 'enter search | esc close',
              style: hint,
            ),
          ],
        ),
      ),
    );
  }

  w.Widget _row(w.Theme theme, GithubCodeSearchItem item, bool selected) {
    final hint = theme.bodySmall.copy()..foreground(theme.muted);
    final style = theme.bodyMedium.copy()
      ..foreground(
        selected ? theme.listRowSelectedForeground : theme.listRowForeground,
      );
    final snippet = item.snippet.split('\n').first.trim();
    return w.GestureDetector(
      onTap: () => widget.onOpenResult(item),
      child: w.Container(
        color: selected ? theme.listRowSelectedBackground : null,
        padding: const w.EdgeInsets.symmetric(horizontal: 1),
        child: w.Column(
          crossAxisAlignment: w.CrossAxisAlignment.stretch,
          children: [
            w.Text(
              '${item.repository}/${item.path}',
              style: style,
              overflow: w.TextOverflow.ellipsis,
              maxWidth: 94,
            ),
            if (snippet.isNotEmpty)
              w.Text(
                snippet,
                style: hint,
                overflow: w.TextOverflow.ellipsis,
                maxWidth: 94,
              ),
          ],
        ),
      ),
    );
  }
}
