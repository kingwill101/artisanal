import 'package:artisanal/tui.dart' as tui;
import 'package:artisanal_widgets/widgets.dart' as w;

import '../../models/release.dart';
import '../../utils/time.dart';

/// Releases list: `↑↓` selects, `enter` opens the release page in the
/// browser, `esc` closes.
final class GithubReleasesDialog extends w.StatefulWidget {
  GithubReleasesDialog({
    required this.releases,
    required this.loading,
    required this.error,
    required this.onOpenRelease,
    required this.onClose,
    super.key,
  });

  final List<GithubRelease> releases;
  final bool loading;
  final String? error;
  final tui.Cmd? Function(GithubRelease release) onOpenRelease;
  final tui.Cmd? Function() onClose;

  @override
  w.State<GithubReleasesDialog> createState() => _GithubReleasesDialogState();
}

final class _GithubReleasesDialogState extends w.State<GithubReleasesDialog> {
  int _selectedIndex = 0;

  @override
  tui.Cmd? handleIntercept(tui.Msg msg) {
    if (msg is! tui.KeyMsg) return null;
    final key = msg.key;
    if (key.type == tui.KeyType.escape) return widget.onClose();
    final releases = widget.releases;
    if (key.isChar('j') || key.type == tui.KeyType.down) {
      if (releases.isNotEmpty) {
        setState(() => _selectedIndex = (_selectedIndex + 1) % releases.length);
      }
      return tui.Cmd.none();
    }
    if (key.isChar('k') || key.type == tui.KeyType.up) {
      if (releases.isNotEmpty) {
        setState(
          () => _selectedIndex =
              (_selectedIndex + releases.length - 1) % releases.length,
        );
      }
      return tui.Cmd.none();
    }
    if (key.type == tui.KeyType.enter && releases.isNotEmpty) {
      return widget.onOpenRelease(
        releases[_selectedIndex.clamp(0, releases.length - 1)],
      );
    }
    return null;
  }

  @override
  w.Widget build(w.BuildContext context) {
    final theme = w.ThemeScope.of(context);
    final hint = theme.bodySmall.copy()..foreground(theme.muted);
    final releases = widget.releases;
    if (_selectedIndex >= releases.length) {
      _selectedIndex = releases.isEmpty ? 0 : releases.length - 1;
    }

    return w.SizedBox(
      width: 80,
      child: w.Frame(
        background: theme.surface,
        padding: const w.EdgeInsets.only(left: 2, right: 2, top: 1, bottom: 1),
        child: w.Column(
          crossAxisAlignment: w.CrossAxisAlignment.stretch,
          children: [
            w.Row(
              mainAxisAlignment: w.MainAxisAlignment.spaceBetween,
              children: [
                w.Text('Releases', style: theme.titleMedium),
                w.Text('esc', style: hint),
              ],
            ),
            w.SizedBox(height: 1),
            if (widget.loading)
              w.Text('Loading releases from gh...', style: hint)
            else if (widget.error != null)
              w.Text(
                widget.error!,
                style: theme.bodyMedium.copy()..foreground(theme.error),
              )
            else if (releases.isEmpty)
              w.Text('No releases returned by gh.', style: hint)
            else
              for (var i = 0; i < releases.length && i < 14; i++)
                _row(theme, releases[i], i == _selectedIndex),
            w.SizedBox(height: 1),
            w.Text(
              '↑↓ select | enter open in browser | esc close',
              style: hint,
            ),
          ],
        ),
      ),
    );
  }

  w.Widget _row(w.Theme theme, GithubRelease release, bool selected) {
    final style = selected
        ? (theme.bodyMedium.copy()
            ..foreground(theme.primary)
            ..bold())
        : theme.bodyMedium;
    final badges = [
      if (release.isPrerelease) 'pre-release',
      if (release.isDraft) 'draft',
    ].join(' ');
    return w.GestureDetector(
      onTap: () => widget.onOpenRelease(release),
      child: w.Text(
        '${selected ? '▸' : ' '} ${release.tagName}'
        '${release.displayName != release.tagName ? ' — ${release.displayName}' : ''}'
        '${badges.isEmpty ? '' : ' ($badges)'}'
        ' · ${relativeGithubTime(release.publishedAt)}',
        style: style,
        overflow: w.TextOverflow.ellipsis,
        maxWidth: 74,
      ),
    );
  }
}
