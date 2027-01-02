import 'package:artisanal/layout.dart' show Layout;
import 'package:artisanal/style.dart' show Color;

import '_component_foundation.dart';
import 'key_hint.dart';

/// A horizontal bar that displays a row of [KeyHint] items.
///
/// Commonly used at the bottom of TUI applications to show available
/// keyboard shortcuts. Fully themeable via [StatusBarThemeData].
///
/// ```dart
/// StatusBar(
///   items: [
///     KeyHint(keyLabel: 'esc', description: 'interrupt'),
///     KeyHint(keyLabel: 'ctrl+p', description: 'commands'),
///   ],
/// )
/// ```
class StatusBar extends StatelessWidget {
  StatusBar({
    this.items = const [],
    this.leading,
    this.trailing,
    this.background,
    this.foreground,
    this.padding,
    this.separator,
    this.gap = 2,
    super.key,
  });

  /// Key hint items to display in the bar.
  final List<Widget> items;

  /// Optional widget at the start of the bar.
  final Widget? leading;

  /// Optional widget at the end of the bar.
  final Widget? trailing;

  /// Background color of the bar.
  /// Defaults to [StatusBarThemeData.background] or [Theme.surface].
  final Color? background;

  /// Default foreground color.
  /// Defaults to [StatusBarThemeData.foreground] or [Theme.onSurface].
  final Color? foreground;

  /// Padding inside the bar.
  final EdgeInsets? padding;

  /// Separator string between items (e.g., " | ").
  /// Defaults to [StatusBarThemeData.separator] or "  " (double space).
  final String? separator;

  /// Gap between items when no separator is set (default: 2).
  final int gap;

  /// Natural cell width for item kinds whose size is knowable
  /// without layout; -1 for opaque widgets.
  int _naturalWidth(Widget w) {
    if (w is Text && w.data != null) {
      return Layout.visibleLength(w.data!);
    }
    if (w is KeyHint) {
      return (Layout.visibleLength(w.keyLabel) +
              2 +
              w.gap +
              Layout.visibleLength(w.description))
          .toInt();
    }
    return -1;
  }

  List<Widget> _ellipsizedItems(int available, String? sep) {
    final paddingWidth = (padding?.left ?? 1) + (padding?.right ?? 1);
    final sepW = sep != null ? Layout.visibleLength(sep) : gap;

    // Reserve measurable leading/trailing widths so items do not
    // crowd them out of the bar.
    var reserved = paddingWidth;
    final leadingW = leading == null ? 0 : _naturalWidth(leading!);
    if (leadingW > 0) reserved += leadingW + sepW;
    final trailingW = trailing == null ? 0 : _naturalWidth(trailing!);
    if (trailingW > 0) reserved += trailingW + sepW;
    final budget = available - reserved;

    final hasKeyHints = items.any((w) => w is KeyHint);
    if (!hasKeyHints) {
      // Existing fair-share ellipsizing for plain-text bars.
      if (items.length < 2) return items;
      final textItems = <int>{
        for (var i = 0; i < items.length; i++)
          if (items[i] is Text && (items[i] as Text).data != null) i,
      };
      if (textItems.isEmpty) return items;
      final separatorWidth = sepW * (items.length - 1);
      var textWidth = 0;
      for (final i in textItems) {
        textWidth += Layout.visibleLength((items[i] as Text).data!);
      }
      final textBudget = budget - separatorWidth;
      if (textWidth <= textBudget) return items;
      final cap = textBudget < textItems.length
          ? 1
          : textBudget ~/ textItems.length;
      return [
        for (var i = 0; i < items.length; i++)
          if (textItems.contains(i))
            Text(
              Layout.truncate((items[i] as Text).data!, cap),
              key: items[i].key,
              style: (items[i] as Text).style,
              textStyle: (items[i] as Text).textStyle,
              softWrap: false,
            )
          else
            items[i],
      ];
    }

    // Mixed/KeyHint bars: greedy in-order allocation. KeyHints
    // render whole or drop (never clip mid-hint); plain-text items
    // ellipsize to a fair share of what remains.
    final textCount = items.where((w) => w is Text && w.data != null).length;
    final textCap = textCount == 0
        ? 0
        : (budget < textCount ? 1 : budget ~/ textCount);
    final result = <Widget>[];
    var used = 0;
    for (final item in items) {
      final sepCost = result.isEmpty ? 0 : sepW;
      if (item is KeyHint) {
        final w = _naturalWidth(item);
        if (used + sepCost + w > budget) break;
        result.add(item);
        used += sepCost + w;
      } else if (item is Text && item.data != null) {
        final natural = Layout.visibleLength(item.data!);
        final w = natural < textCap ? natural : textCap;
        if (used + sepCost + w > budget && result.isNotEmpty) break;
        result.add(
          w < natural
              ? Text(
                  Layout.truncate(item.data!, w < 1 ? 1 : w),
                  key: item.key,
                  style: item.style,
                  textStyle: item.textStyle,
                  softWrap: false,
                )
              : item,
        );
        used += sepCost + w;
      } else {
        result.add(item);
      }
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final sbTheme = theme.statusBarTheme;

    final bg = background ?? sbTheme?.background ?? theme.surface;
    final fg = foreground ?? sbTheme?.foreground ?? theme.onSurface;
    final sep = separator ?? sbTheme?.separator;
    final fgStyle = copyStyle(
      theme.bodySmall,
      hasDarkBackground: theme.hasDarkBackground,
    )..foreground(fg);

    // Ellipsize plain-text items to a fair share of the available width
    // (the bar's own constraints, not the whole screen) instead of
    // clipping the last item mid-word in narrow panes. Non-text items
    // are passed through untouched (their width is unknowable here).
    return LayoutBuilder(
      builder: (context, constraints) {
        final available = constraints.maxWidth.isFinite
            ? constraints.maxWidth.round()
            : 1 << 20;
        final visibleItems = _ellipsizedItems(available, sep);
        final children = <Widget>[];

        if (leading != null) {
          children.add(leading!);
        }

        for (var i = 0; i < visibleItems.length; i++) {
          children.add(visibleItems[i]);
          if (sep != null && i < visibleItems.length - 1) {
            children.add(Text(sep, style: fgStyle));
          }
        }

        if (trailing != null) {
          if (children.isNotEmpty) children.add(Spacer());
          children.add(trailing!);
        }

        return Container(
          padding:
              padding ?? const EdgeInsets.symmetric(horizontal: 1, vertical: 0),
          color: bg,
          child: Row(gap: sep != null ? 0 : gap, children: children),
        );
      },
    );
  }
}
