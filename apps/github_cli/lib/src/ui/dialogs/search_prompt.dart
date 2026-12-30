import 'package:artisanal/tui.dart' as tui;
import 'package:artisanal_widgets/widgets.dart' as w;

import '../../models/overview.dart';

/// Search prompt with scope cycling (`ctrl+o`: target → owner → all
/// GitHub) and recent-search shortcuts (submitted queries are recorded
/// by the caller; with an empty query, `↑↓` picks a recent search).
final class GithubSearchPrompt extends w.StatefulWidget {
  GithubSearchPrompt({
    required this.scopeLabel,
    required this.savedSearches,
    required this.onSubmit,
    required this.onCancel,
    super.key,
  });

  /// Label of the current target scope (repo or owner name).
  final String scopeLabel;
  final List<String> savedSearches;
  final tui.Cmd? Function(String query, GithubSearchScopeMode mode) onSubmit;
  final tui.Cmd? Function() onCancel;

  @override
  w.State<GithubSearchPrompt> createState() => _GithubSearchPromptState();
}

final class _GithubSearchPromptState extends w.State<GithubSearchPrompt> {
  final _controller = w.TextEditingController();
  GithubSearchScopeMode _mode = GithubSearchScopeMode.target;
  int _savedIndex = -1;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  tui.Cmd? handleIntercept(tui.Msg msg) {
    if (msg is! tui.KeyMsg) return null;
    final key = msg.key;
    if (key.type == tui.KeyType.escape) return widget.onCancel();
    if (key.isChar('o', requireNoModifiers: false) && key.ctrl) {
      setState(() {
        _mode = GithubSearchScopeMode
            .values[(_mode.index + 1) % GithubSearchScopeMode.values.length];
      });
      return tui.Cmd.none();
    }
    final queryEmpty = _controller.text.trim().isEmpty;
    if (queryEmpty && widget.savedSearches.isNotEmpty) {
      if (key.type == tui.KeyType.down) {
        setState(() {
          _savedIndex = (_savedIndex + 1) % widget.savedSearches.length;
        });
        return tui.Cmd.none();
      }
      if (key.type == tui.KeyType.up) {
        setState(() {
          _savedIndex =
              (_savedIndex + widget.savedSearches.length - 1) %
              widget.savedSearches.length;
        });
        return tui.Cmd.none();
      }
    }
    if (key.type == tui.KeyType.enter) {
      final query = _controller.text.trim();
      if (query.isNotEmpty) return widget.onSubmit(query, _mode);
      if (_savedIndex >= 0 && _savedIndex < widget.savedSearches.length) {
        return widget.onSubmit(widget.savedSearches[_savedIndex], _mode);
      }
      return tui.Cmd.none();
    }
    return null;
  }

  @override
  w.Widget build(w.BuildContext context) {
    final theme = w.ThemeScope.of(context);
    final hint = theme.bodySmall.copy()..foreground(theme.muted);
    final scopeText = switch (_mode) {
      GithubSearchScopeMode.target => widget.scopeLabel,
      GithubSearchScopeMode.owner => 'owner',
      GithubSearchScopeMode.global => 'all GitHub',
    };
    final selectedSavedStyle = theme.bodyMedium.copy()
      ..foreground(theme.primary);

    return w.SizedBox(
      width: 70,
      child: w.Frame(
        background: theme.surface,
        padding: const w.EdgeInsets.only(left: 2, right: 2, top: 1, bottom: 1),
        child: w.Column(
          crossAxisAlignment: w.CrossAxisAlignment.stretch,
          children: [
            w.Row(
              mainAxisAlignment: w.MainAxisAlignment.spaceBetween,
              children: [
                w.Text('Search PRs & Issues', style: theme.titleMedium),
                w.Text('esc', style: hint),
              ],
            ),
            w.Text(
              'Scope: ${_mode.label} ($scopeText) · ctrl+o to cycle. '
              'Results appear in the work queue.',
              style: hint,
            ),
            w.Frame(
              background: theme.resolvedSurfaceVariant,
              padding: const w.EdgeInsets.symmetric(horizontal: 1),
              child: w.TextField(
                controller: _controller,
                prompt: 'search> ',
                placeholder: 'is:open is:issue label:bug',
                autofocus: true,
                maxLines: 1,
              ),
            ),
            if (widget.savedSearches.isNotEmpty) ...[
              w.SizedBox(height: 1),
              w.Text('Recent searches', style: hint),
              for (var i = 0; i < widget.savedSearches.length && i < 5; i++)
                w.Text(
                  '${i == _savedIndex ? '▸' : ' '} ${widget.savedSearches[i]}',
                  style: i == _savedIndex ? selectedSavedStyle : hint,
                  overflow: w.TextOverflow.ellipsis,
                  maxWidth: 64,
                ),
            ],
            w.Text('enter search | esc cancel', style: hint),
          ],
        ),
      ),
    );
  }
}
