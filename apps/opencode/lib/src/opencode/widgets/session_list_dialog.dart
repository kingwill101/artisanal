/// Session list dialog — searchable list of sessions, grouped by date.
library;

import 'package:artisanal/style.dart' as style;
import 'package:artisanal/tui.dart' as tui;
import 'package:artisanal_widgets/widgets.dart' as w;

import '../models/chat_model.dart';
import '../theme.dart';

class SessionListDialog extends w.StatelessWidget {
  /// Shows a [SessionListDialog] in a modal dialog route.
  ///
  /// Returns a [Future] that resolves to the selected [SessionSummary] or
  /// `null` if the dialog is dismissed without selection.
  static Future<SessionSummary?> show(
    w.NavigatorState navigator, {
    required List<SessionSummary> sessions,
    void Function(SessionSummary session)? onSelect,
    void Function(SessionSummary session)? onDelete,
    bool barrierDismissible = true,
  }) {
    return navigator.showDialog<SessionSummary>(
      barrierDismissible: barrierDismissible,
      builder: (ctx) => SessionListDialog(
        sessions: sessions,
        onSelect: (session) {
          w.Navigator.of(ctx).pop(session);
          onSelect?.call(session);
        },
        onDelete: onDelete,
        onDismiss: () {
          w.Navigator.of(ctx).pop();
        },
      ),
    );
  }

  SessionListDialog({
    required this.sessions,
    this.onSelect,
    this.onDelete,
    this.onDismiss,
    super.key,
  });

  /// The list of sessions to display.
  final List<SessionSummary> sessions;

  /// Called when a session is selected.
  final void Function(SessionSummary session)? onSelect;

  /// Called when a session should be deleted.
  final void Function(SessionSummary session)? onDelete;

  /// Called when esc dismisses the picker (overlay host).
  final void Function()? onDismiss;

  @override
  w.Widget build(w.BuildContext context) {
    final cpTheme = w.ThemeScope.of(context).commandPaletteTheme;
    final shortcutFg = cpTheme?.shortcutForeground ?? OC.textMuted;

    return w.DialogSelect<SessionSummary>(
      width: 64,
      height: 22,
      title: 'Sessions',
      searchHint: 'Search sessions...',
      items: [
        for (final session in sessions)
          w.DialogSelectItem<SessionSummary>(
            label: session.title,
            value: session,
            footer: session.timeAgo,
            category: session.dateGroup,
            isCurrent: session.isCurrent,
          ),
      ],
      onSelect: (item) => onSelect?.call(item.value!),
      onDelete: onDelete == null ? null : (item) => onDelete!(item.value!),
      onDismiss: onDismiss == null
          ? null
          : () {
              onDismiss!();
              return tui.Cmd.none();
            },
      keybinds: onDelete == null
          ? const []
          : [(key: 'del', description: 'delete')],
      emptyBuilder: (query) => w.Padding(
        padding: const w.EdgeInsets.only(left: 1),
        child: w.Text(
          query.isEmpty ? 'No sessions' : 'No sessions matching "$query"',
          style: style.Style()..foreground(shortcutFg),
        ),
      ),
      trailing: (filteredCount, _) => w.Text(
        '$filteredCount session${filteredCount == 1 ? '' : 's'}',
        style: style.Style()
          ..foreground(shortcutFg)
          ..dim(),
      ),
    );
  }
}
