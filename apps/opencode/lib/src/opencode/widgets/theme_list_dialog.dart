library;

import 'package:artisanal/style.dart' as style;
import 'package:artisanal/tui.dart' as tui;
import 'package:artisanal_widgets/widgets.dart' as w;

import '../theme.dart';

String _labelForTheme(String themeName) {
  if (themeName == openCodeDefaultThemeName) return 'Default (built-in)';
  final words = themeName.split(RegExp('[-_]'));
  return words
      .where((part) => part.isNotEmpty)
      .map((part) => '${part[0].toUpperCase()}${part.substring(1)}')
      .join(' ');
}

class ThemeListDialog extends w.StatelessWidget {
  /// Shows a [ThemeListDialog] in a modal dialog route.
  ///
  /// Returns a [Future] that resolves to the selected theme name or
  /// `null` if the dialog is dismissed without selection.
  static Future<String?> show(
    w.NavigatorState navigator, {
    required List<String> themes,
    required String currentTheme,
    void Function(String themeName)? onSelect,
    bool barrierDismissible = true,
  }) {
    return navigator.showDialog<String>(
      barrierDismissible: barrierDismissible,
      builder: (ctx) => ThemeListDialog(
        themes: themes,
        currentTheme: currentTheme,
        onSelect: (themeName) {
          w.Navigator.of(ctx).pop(themeName);
          onSelect?.call(themeName);
        },
        onDismiss: () {
          w.Navigator.of(ctx).pop();
        },
      ),
    );
  }

  ThemeListDialog({
    required this.themes,
    required this.currentTheme,
    this.onSelect,
    this.onDismiss,
    super.key,
  });

  final List<String> themes;
  final String currentTheme;
  final void Function(String themeName)? onSelect;
  final void Function()? onDismiss;

  @override
  w.Widget build(w.BuildContext context) {
    final cpTheme = w.ThemeScope.of(context).commandPaletteTheme;
    final shortcutFg = cpTheme?.shortcutForeground ?? OC.textMuted;

    return w.DialogSelect<String>(
      width: 64,
      height: 22,
      title: 'Themes',
      searchHint: 'Search themes...',
      items: [
        for (final themeName in themes)
          w.DialogSelectItem<String>(
            label: _labelForTheme(themeName),
            value: themeName,
            footer: themeName == openCodeDefaultThemeName ? null : themeName,
            searchTerms: [themeName],
            isCurrent: themeName == currentTheme,
          ),
      ],
      onSelect: (item) => onSelect?.call(item.value!),
      onDismiss: onDismiss == null
          ? null
          : () {
              onDismiss!();
              return tui.Cmd.none();
            },
      emptyBuilder: (query) => w.Padding(
        padding: const w.EdgeInsets.only(left: 1),
        child: w.Text(
          query.isEmpty ? 'No themes' : 'No themes matching "$query"',
          style: style.Style()..foreground(shortcutFg),
        ),
      ),
      trailing: (filteredCount, _) => w.Text(
        '$filteredCount theme${filteredCount == 1 ? '' : 's'}',
        style: style.Style()
          ..foreground(shortcutFg)
          ..dim(),
      ),
    );
  }
}
