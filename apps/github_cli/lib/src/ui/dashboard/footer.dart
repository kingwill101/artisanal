import 'package:artisanal_widgets/widgets.dart' as w;

import '../../app/layout_mode.dart';

/// Dashboard key-hint footer built on [w.StatusBar]/[w.KeyHint].
///
/// `PromptFooterBar` was tried first but renders incorrectly in this
/// layout (its nested-flexible hints collapse to fragments at common
/// widths), and it costs two extra rows. `StatusBar` keeps the footer
/// one row tall; hints past the available width clip at the right edge
/// instead of mid-hint, with the notice trailing.
w.Widget githubDashboardFooter(
  w.Theme theme, {
  required GithubDashboardLayoutMode layoutMode,
  required String themeName,
  String? notice,
}) {
  final noticeStyle = theme.bodySmall.copy()..foreground(theme.success);
  final focused = layoutMode.isFocused;

  w.Widget hint(String key, String description) => w.KeyHint(
    keyLabel: key,
    description: description,
    keyForeground: theme.warning,
    descriptionForeground: theme.muted,
  );

  return w.StatusBar(
    gap: 1,
    items: [
      hint('↑↓/j/k', focused ? 'scroll' : 'move'),
      hint('pg/ctrl+d/u', 'page'),
      if (!focused) hint('n', 'more'),
      if (!focused) hint('enter', 'focus/run'),
      hint(focused ? 'f/esc' : 'f', focused ? 'split' : 'focus'),
      if (focused) hint('tab/←→', 'detail tabs'),
      hint('t', themeName),
      hint('d', 'diff'),
      hint('c/v', 'comments/review'),
      hint('a/l/x', 'mutate'),
      hint('o', 'open'),
      hint('ctrl+o', 'repo'),
      hint('p', 'palette'),
      hint('r', 'refresh'),
      hint('q', 'quit'),
    ],
    trailing: notice == null
        ? null
        : w.Text(
            notice,
            style: noticeStyle,
            overflow: w.TextOverflow.ellipsis,
            maxWidth: 48,
          ),
  );
}
