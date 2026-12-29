import 'dart:math' as math;

import 'package:artisanal/layout.dart' show Layout;
import 'package:artisanal/style.dart' show Style;
import 'package:artisanal_widgets/widgets.dart' as w;

import '../../app/layout_mode.dart';

/// Key-hint bar shared by the dashboard and PR-view footers.
///
/// Hints are added in priority order and dropped from the end when the
/// bar's own width budget runs out, instead of clipping mid-hint at the
/// terminal edge. The notice (trailing, capped at 48 cells) reserves its
/// width first so feedback stays visible at narrow widths.
w.Widget githubKeyHintBar(
  w.Theme theme, {
  required List<(String, String)> hints,
  required Style noticeStyle,
  String? notice,
}) {
  w.Widget hint(String key, String description) => w.KeyHint(
    keyLabel: key,
    description: description,
    keyForeground: theme.warning,
    descriptionForeground: theme.muted,
  );

  int hintWidth((String, String) value) =>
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
        items.add(hint(value.$1, value.$2));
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
}) {
  final noticeStyle = theme.bodySmall.copy()..foreground(theme.success);
  final focused = layoutMode.isFocused;

  return githubKeyHintBar(
    theme,
    noticeStyle: noticeStyle,
    notice: notice,
    hints: [
      ('↑↓/j/k', focused ? 'scroll' : 'move'),
      ('pg/ctrl+d/u', 'page'),
      if (!focused) ('n', 'more'),
      if (!focused) ('enter', 'focus/run'),
      (focused ? 'f/esc' : 'f', focused ? 'split' : 'focus'),
      if (focused) ('tab/←→', 'detail tabs'),
      ('t', themeName),
      ('d', 'diff'),
      ('c/v', 'comments/review'),
      ('a/l/x', 'mutate'),
      ('o', 'open'),
      ('ctrl+o', 'repo'),
      ('p', 'palette'),
      ('r', 'refresh'),
      ('?', 'help'),
      ('q', 'quit'),
    ],
  );
}
