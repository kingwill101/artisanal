import 'dart:math' as math;

import 'package:artisanal/layout.dart' show Layout;
import 'package:artisanal/style.dart' show Style;
import 'package:artisanal/tui.dart' as tui;
import 'package:artisanal_widgets/widgets.dart' as w;

import '../../app/layout_mode.dart';
import '../../app/shortcuts.dart' show GithubKeybindingOverrides;

/// Footer key label for [id]: the user's remapped specs when an
/// override exists, else [fallback].
String githubKeyLabel(
  GithubKeybindingOverrides overrides,
  String id,
  String fallback,
) => overrides[id]?.join(' ') ?? fallback;

/// Clickable footer actions, wired to the same handlers as the
/// keyboard shortcuts. Any field left null renders a passive hint.
typedef GithubFooterActions = ({
  tui.Cmd? Function()? quit,
  tui.Cmd? Function()? refresh,
  tui.Cmd? Function()? loadNextPage,
  tui.Cmd? Function()? toggleFocus,
  tui.Cmd? Function()? cycleDetailTab,
  tui.Cmd? Function()? cycleTheme,
  tui.Cmd? Function()? openDiff,
  tui.Cmd? Function()? openComments,
  tui.Cmd? Function()? openReviewComments,
  tui.Cmd? Function()? addComment,
  tui.Cmd? Function()? openMerge,
  tui.Cmd? Function()? openLabels,
  tui.Cmd? Function()? openBrowser,
  tui.Cmd? Function()? switchRepository,
  tui.Cmd? Function()? openSearch,
  tui.Cmd? Function()? openPalette,
  tui.Cmd? Function()? help,
  tui.Cmd? Function()? toggleDiffRange,
  tui.Cmd? Function()? cycleDiffLayout,
  tui.Cmd? Function()? nextPr,
  tui.Cmd? Function()? previousPr,
});

/// Key-hint bar shared by the dashboard and PR-view footers.
///
/// Hints are added in priority order and dropped from the end when the
/// bar's own width budget runs out, instead of clipping mid-hint at the
/// terminal edge. The notice (trailing, capped at 48 cells) reserves its
/// width first so feedback stays visible at narrow widths.
w.Widget githubKeyHintBar(
  w.Theme theme, {
  required List<(String, String, tui.Cmd? Function()?)> hints,
  required Style noticeStyle,
  String? notice,
}) {
  w.Widget hint(String key, String description, tui.Cmd? Function()? onTap) =>
      w.KeyHint(
        keyLabel: key,
        description: description,
        keyForeground: theme.warning,
        descriptionForeground: theme.muted,
        onTap: onTap,
      );

  int hintWidth((String, String, tui.Cmd? Function()?) value) =>
      // Frame padding (2) + KeyHint internal gap (1) + key + description.
      Layout.visibleLength(value.$1) + 3 + Layout.visibleLength(value.$2);

  return w.LayoutBuilder(
    builder: (context, constraints) {
      final available = constraints.maxWidth.isFinite
          ? constraints.maxWidth.toInt()
          : (w.MediaQuery.maybeOf(context)?.size.width.toInt() ?? (1 << 30));
      final noticeWidth = notice == null
          ? 0
          : math.min(Layout.visibleLength(notice), 48) + 2;
      // StatusBar default horizontal padding is 1 cell on each side.
      var budget = available - 2 - noticeWidth;
      final items = <w.Widget>[];
      for (final value in hints) {
        final width = hintWidth(value);
        // StatusBar gap between items is 1.
        final needed = items.isEmpty ? width : width + 1;
        if (needed > budget) break;
        budget -= needed;
        items.add(hint(value.$1, value.$2, value.$3));
      }
      return w.StatusBar(
        gap: 1,
        items: items,
        trailing: notice == null
            ? null
            : w.Text(
                notice,
                style: noticeStyle,
                overflow: w.TextOverflow.ellipsis,
                maxWidth: 48,
              ),
      );
    },
  );
}

/// Dashboard key-hint footer built on [githubKeyHintBar].
w.Widget githubDashboardFooter(
  w.Theme theme, {
  required GithubDashboardLayoutMode layoutMode,
  required String themeName,
  String? notice,
  GithubFooterActions? actions,
  String chordPendingPrefix = '',
  GithubKeybindingOverrides keybindingOverrides = const {},
}) {
  String label(String id, String fallback) =>
      githubKeyLabel(keybindingOverrides, id, fallback);
  final noticeStyle = theme.bodySmall.copy()..foreground(theme.success);
  final focused = layoutMode.isFocused;

  return githubKeyHintBar(
    theme,
    noticeStyle: noticeStyle,
    notice: notice,
    hints: [
      if (chordPendingPrefix.isNotEmpty) (chordPendingPrefix, '…', null),
      ('↑↓/j/k', focused ? 'scroll' : 'move', null),
      ('pg/ctrl+d/u', 'page', null),
      if (!focused) ('n', 'more', actions?.loadNextPage),
      if (!focused) ('enter', 'focus/run', actions?.toggleFocus),
      (
        label('toggleFocusedView', focused ? 'f/esc' : 'f'),
        focused ? 'split' : 'focus',
        actions?.toggleFocus,
      ),
      if (focused) ('tab/←→', 'detail tabs', actions?.cycleDetailTab),
      (label('cycleTheme', 't'), themeName, actions?.cycleTheme),
      (label('viewDiff', 'd'), 'diff', actions?.openDiff),
      (label('viewComments', 'c/v'), 'comments/review', actions?.openComments),
      ('a/l/x', 'mutate', actions?.addComment),
      (label('openBrowser', 'o'), 'open', actions?.openBrowser),
      (label('switchRepository', 'ctrl+o'), 'repo', actions?.switchRepository),
      (label('commandPalette', 'p'), 'palette', actions?.openPalette),
      (label('refresh', 'r'), 'refresh', actions?.refresh),
      (label('help', '?'), 'help', actions?.help),
      (label('quit', 'q'), 'quit', actions?.quit),
    ],
  );
}
