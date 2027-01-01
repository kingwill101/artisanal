/// Collapsible sidebar status section (OpenCode MCP/LSP/todo pattern).
library;

import 'package:artisanal/runtime.dart' show Cmd, KeyMsg;
import 'package:artisanal/style.dart' show Color, DotChars, Layout, Triangles;

import '../core/framework.dart';
import '../focus/focus.dart' show Focusable, FocusController, FocusScope;
import '../media/media_query.dart' show MediaQuery;
import '../core/widget.dart';
import '../layout/_layout_core.dart';
import '../theme/theme_scope.dart' show ThemeScope;

/// A titled, optionally collapsible block used in sidebars / status panels.
class StatusSection extends StatefulWidget {
  StatusSection({
    required this.title,
    required this.items,
    this.expanded = true,
    this.count,
    this.emptyLabel,
    this.onToggle,
    this.titleColor,
    this.mutedColor,
    this.showChevronWhenCountAbove = 0,
    this.autofocus = false,
    this.focusId,
    this.focusController,
    super.key,
  });

  final String title;

  /// Rows under the header when expanded.
  final List<Widget> items;
  final bool expanded;

  /// Optional badge count shown after the title.
  final int? count;

  /// Shown when [expanded] and [items] is empty.
  final String? emptyLabel;

  /// Called when the header is activated. When null, the section is static.
  final void Function()? onToggle;

  final Color? titleColor;
  final Color? mutedColor;

  /// Show expand chevron when [count] is greater than this (OpenCode: >2 for MCP).
  final int showChevronWhenCountAbove;

  /// Whether the header seeks focus on mount (only when [onToggle] != null).
  final bool autofocus;

  /// Optional identifier used by the focus controller.
  final String? focusId;

  /// Optional controller to manage focus across section headers.
  final FocusController? focusController;

  @override
  State<StatusSection> createState() => _StatusSectionState();
}

class _StatusSectionState extends State<StatusSection> {
  bool _focused = false;

  void _setFocused(bool value) {
    if (_focused == value) return;
    setState(() => _focused = value);
  }

  Cmd? _handleKey(KeyMsg msg) {
    final key = msg.key;
    final isActivate =
        key.type == .enter || key.type == .space || key.char == ' ';
    if (!isActivate || widget.onToggle == null) return null;
    widget.onToggle!();
    return Cmd.none();
  }

  @override
  Widget build(BuildContext context) {
    // Ellipsize the title against the actual layout width.
    return LayoutBuilder(
      builder: (context, constraints) => _buildWithWidth(
        context,
        constraints.maxWidth.isFinite
            ? constraints.maxWidth.toInt()
            : (MediaQuery.maybeOf(context)?.size.width.toInt() ?? (1 << 30)),
      ),
    );
  }

  Widget _buildWithWidth(BuildContext context, int width) {
    final theme = ThemeScope.of(context);
    final titleFg = widget.titleColor ?? theme.onSurface;
    final muted = widget.mutedColor ?? theme.muted;
    final n = widget.count ?? widget.items.length;
    final showChevron =
        widget.onToggle != null && n > widget.showChevronWhenCountAbove;

    final reserved =
        (showChevron ? 2 : 0) +
        (widget.count != null
            ? Layout.visibleLength('${widget.count}') + 1
            : 0);
    final titleBudget = width - reserved;
    final titleStyle = theme.labelLarge.copy()
      ..foreground(titleFg)
      ..bold();
    if (_focused) titleStyle.underline();

    final header = Row(
      gap: 1,
      children: [
        if (showChevron)
          Text(
            widget.expanded ? Triangles.down : Triangles.right,
            style: theme.labelSmall.copy()..foreground(titleFg),
          ),
        Expanded(
          child: Text(
            widget.title,
            style: titleStyle,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
            maxWidth: titleBudget > 3 ? titleBudget : null,
          ),
        ),
        if (widget.count != null)
          Text(
            '${widget.count}',
            style: theme.labelSmall.copy()..foreground(muted),
          ),
      ],
    );

    final headerWidget = widget.onToggle == null
        ? header
        : Focusable(
            controller: widget.focusController ?? FocusScope.of(context),
            focusId: widget.focusId,
            autofocus: widget.autofocus,
            onKey: _handleKey,
            onFocusChange: _setFocused,
            child: GestureDetector(
              onTap: () {
                widget.onToggle!();
                return null;
              },
              child: header,
            ),
          );

    final body = <Widget>[];
    if (widget.expanded) {
      if (widget.items.isEmpty) {
        if (widget.emptyLabel != null && widget.emptyLabel!.isNotEmpty) {
          body.add(
            Text(
              widget.emptyLabel!,
              style: theme.bodySmall.copy()..foreground(muted),
            ),
          );
        }
      } else {
        body.addAll(widget.items);
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      gap: 0,
      children: [headerWidget, ...body],
    );
  }
}

/// Compact connection / status pill (connected · degraded · offline).
enum ConnectionStatus { connected, degraded, offline, disabled, unknown }

/// Colored bullet + label for connection state.
class ConnectionBadge extends StatelessWidget {
  ConnectionBadge({
    required this.label,
    this.status = ConnectionStatus.unknown,
    this.detail,
    this.connectedColor,
    this.degradedColor,
    this.offlineColor,
    this.mutedColor,
    super.key,
  });

  final String label;
  final ConnectionStatus status;
  final String? detail;
  final Color? connectedColor;
  final Color? degradedColor;
  final Color? offlineColor;
  final Color? mutedColor;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final color = switch (status) {
      ConnectionStatus.connected => connectedColor ?? theme.success,
      ConnectionStatus.degraded => degradedColor ?? theme.warning,
      ConnectionStatus.offline => offlineColor ?? theme.error,
      ConnectionStatus.disabled => mutedColor ?? theme.muted,
      ConnectionStatus.unknown => mutedColor ?? theme.muted,
    };
    final statusText =
        detail ??
        switch (status) {
          ConnectionStatus.connected => 'Connected',
          ConnectionStatus.degraded => 'Degraded',
          ConnectionStatus.offline => 'Offline',
          ConnectionStatus.disabled => 'Disabled',
          ConnectionStatus.unknown => '',
        };

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.isFinite
            ? constraints.maxWidth.toInt()
            : (MediaQuery.maybeOf(context)?.size.width.toInt() ?? (1 << 30));
        final statusW = statusText.isNotEmpty
            ? Layout.visibleLength(statusText) + 1
            : 0;
        final labelBudget = width - 1 - 1 - statusW;
        final labelShownW = labelBudget > 0
            ? (Layout.visibleLength(label) < labelBudget
                  ? Layout.visibleLength(label)
                  : labelBudget)
            : Layout.visibleLength(label);
        // -1 safety for flex rounding (the status gets the smaller share).
        final statusBudget = width - 1 - 1 - labelShownW - 1 - 1;
        return Row(
          gap: 1,
          children: [
            Text(
              DotChars.bullet,
              style: theme.labelSmall.copy()..foreground(color),
            ),
            Text(
              label,
              style: theme.bodySmall.copy()..foreground(theme.onSurface),
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              maxWidth: labelBudget > 3 ? labelBudget : null,
            ),
            if (statusText.isNotEmpty)
              Flexible(
                child: Text(
                  statusText,
                  style: theme.bodySmall.copy()..foreground(theme.muted),
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  maxWidth: statusBudget > 3 ? statusBudget : null,
                ),
              ),
          ],
        );
      },
    );
  }
}
