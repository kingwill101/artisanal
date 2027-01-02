import 'package:artisanal/style.dart' show Color, Layout, Style;

import '_component_foundation.dart';
import 'frame.dart';

/// A small widget that displays a keyboard shortcut key and its label.
///
/// Commonly used in status bars and help text to show available actions.
///
/// Display-only apart from the optional mouse [onTap]: the hint never
/// takes keyboard focus and has no keyboard activation path, so it
/// cannot stand in for the shortcut it describes.
///
/// ```dart
/// KeyHint(keyLabel: 'esc', description: 'interrupt')
/// KeyHint(keyLabel: 'ctrl+p', description: 'commands')

/// ```
class KeyHint extends StatelessWidget {
  KeyHint({
    required this.keyLabel,
    required this.description,
    this.keyBackground,
    this.keyForeground,
    this.descriptionForeground,
    this.keyStyle,
    this.descriptionStyle,
    this.gap = 1,
    this.onTap,
    super.key,
  });

  /// The key combination text (e.g., "esc", "ctrl+p", "tab").
  final String keyLabel;

  /// Description of the action (e.g., "interrupt", "commands").
  final String description;

  /// Background color for the key badge.
  /// Defaults to [StatusBarThemeData.keyBackground] or [Theme.muted].
  final Color? keyBackground;

  /// Foreground color for the key badge text.
  /// Defaults to [StatusBarThemeData.keyForeground] or [Theme.onSurface].
  final Color? keyForeground;

  /// Foreground color for the description text.
  /// Defaults to [Theme.muted].
  final Color? descriptionForeground;

  /// Style override for the key badge text.
  final Style? keyStyle;

  /// Style override for the description text.
  final Style? descriptionStyle;

  /// Gap between the key badge and description (default: 1).
  final int gap;

  /// Optional mouse activation. When non-null the hint is clickable
  /// (whole badge + description) and runs this callback — the same
  /// handler the keyboard shortcut would trigger — without taking
  /// keyboard focus. Null (default) renders a passive label.
  final CmdCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final sbTheme = theme.statusBarTheme;

    final kBg = keyBackground ?? sbTheme?.keyBackground ?? theme.muted;
    final kFg = keyForeground ?? sbTheme?.keyForeground ?? theme.onSurface;
    final dFg = descriptionForeground ?? theme.muted;

    final kStyle = copyStyle(
      keyStyle ?? sbTheme?.keyStyle ?? theme.labelSmall,
      hasDarkBackground: theme.hasDarkBackground,
    )..foreground(kFg);
    final dStyle = copyStyle(
      descriptionStyle ?? sbTheme?.labelStyle ?? theme.bodySmall,
      hasDarkBackground: theme.hasDarkBackground,
    )..foreground(dFg);

    final content = LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.isFinite
            ? constraints.maxWidth.toInt()
            : (MediaQuery.maybeOf(context)?.size.width.toInt() ?? (1 << 30));
        // Key frame padding (2) + gap.
        final descBudget = width - (Layout.visibleLength(keyLabel) + 2) - gap;
        return Row(
          gap: gap,
          children: [
            Frame(
              padding: const EdgeInsets.symmetric(horizontal: 1, vertical: 0),
              background: kBg,
              child: Text(keyLabel, style: kStyle),
            ),
            Expanded(
              child: Text(
                description,
                style: dStyle,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                maxWidth: descBudget > 3 ? descBudget : null,
              ),
            ),
          ],
        );
      },
    );
    if (onTap == null) return content;
    return GestureDetector(onTap: onTap, child: content);
  }
}
