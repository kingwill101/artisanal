import 'package:artisanal_widgets/widgets.dart';
import 'package:artisanal/style.dart' show Color, Layout;

/// A footer bar for inline prompt panels and dialog bottoms.
///
/// Displays a row of [Button]s on the left and [KeyHint] shortcut
/// labels on the right, with a distinct background color to visually
/// separate it from the content area above.
///
/// Uses [DialogThemeData.footerBackground] for the background color,
/// falling back to [Theme.resolvedSurfaceVariant].
///
/// ```dart
/// PromptFooterBar(
///   actions: [
///     Button(label: 'Allow once', isSelected: true, onPressed: ...),
///     Button(label: 'Reject', onPressed: ...),
///   ],
///   hints: [
///     (key: '⇆', description: 'select'),
///     (key: 'enter', description: 'confirm'),
///   ],
/// )

/// ```
class PromptFooterBar extends StatelessWidget {
  PromptFooterBar({
    this.actions = const [],
    this.hints = const [],
    this.background,
    this.padding,
    super.key,
  });

  /// Action buttons displayed on the left side.
  final List<Widget> actions;

  /// Keyboard hint pairs displayed on the right side.
  /// Each record has a `key` label and a `description`.
  final List<({String key, String description})> hints;

  /// Background color override.
  /// Defaults to [DialogThemeData.footerBackground] or
  /// [Theme.resolvedSurfaceVariant].
  final Color? background;

  /// Padding inside the footer bar.
  /// Defaults to left: 2, right: 3, top: 1, bottom: 1.
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final dTheme = theme.dialogTheme;

    final bg =
        background ?? dTheme?.footerBackground ?? theme.resolvedSurfaceVariant;
    final pad =
        padding ?? const EdgeInsets.only(left: 2, right: 3, top: 1, bottom: 1);

    final hintFg = dTheme?.hintForeground ?? theme.muted;

    return Frame(
      background: bg,
      padding: pad,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          // Left: action buttons
          Row(gap: 1, children: actions),
          // Right: keyboard hints. Greedy allocation: hints render
          // at natural width in order until the budget runs out;
          // the first overflowing hint ellipsizes its description
          // and the rest drop. (Proportional flex shrinking made
          // every hint a fragment at moderate widths.)
          Flexible(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final avail = constraints.maxWidth.isFinite
                    ? constraints.maxWidth.toInt()
                    : 1 << 30;
                final hintWidgets = <Widget>[];
                var used = 0;
                for (final hint in hints) {
                  final keyW = Layout.visibleLength(hint.key);
                  final descW = Layout.visibleLength(hint.description);
                  final gap = hintWidgets.isEmpty ? 0 : 2;
                  final remaining = avail - used - gap;
                  final natural = keyW + 1 + descW;
                  if (natural <= remaining) {
                    hintWidgets.add(
                      _FooterHint(
                        keyLabel: hint.key,
                        description: hint.description,
                        foreground: hintFg,
                      ),
                    );
                    used += gap + natural;
                  } else if (remaining >= keyW + 1 + 4) {
                    hintWidgets.add(
                      _FooterHint(
                        keyLabel: hint.key,
                        description: hint.description,
                        foreground: hintFg,
                        descBudget: remaining - keyW - 1,
                      ),
                    );
                    break;
                  } else {
                    break;
                  }
                }
                return Row(
                  gap: 2,
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: hintWidgets,
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// A compact inline keyboard hint for use in [PromptFooterBar].
///
/// Unlike [KeyHint], this renders both the key and description in the same
/// muted color without a background badge — matching OpenCode's footer style.
class _FooterHint extends StatelessWidget {
  _FooterHint({
    required this.keyLabel,
    required this.description,
    this.foreground,
    this.descBudget,
  });

  final String keyLabel;
  final String description;
  final Color? foreground;

  /// Cell budget for [description]; null renders it at natural width.
  final int? descBudget;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final fg = foreground ?? theme.muted;

    final keyStyle = copyStyle(
      theme.labelSmall,
      hasDarkBackground: theme.hasDarkBackground,
    )..foreground(fg);
    final descStyle = copyStyle(
      theme.bodySmall,
      hasDarkBackground: theme.hasDarkBackground,
    )..foreground(fg);

    return Row(
      gap: 1,
      children: [
        Text(keyLabel, style: keyStyle),
        Text(
          description,
          style: descStyle,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
          maxWidth: descBudget != null && descBudget! > 3 ? descBudget : null,
        ),
      ],
    );
  }
}
