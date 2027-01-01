import 'package:artisanal/style.dart'
    show Border, Color, DotChars, Layout, Style;

import '_component_foundation.dart';
import 'frame.dart';

/// Action taken on a [PermissionDock].
enum PermissionAction {
  /// Allow this request once.
  allow,

  /// Remember allow for similar requests.
  always,

  /// Deny the request.
  reject,
}

/// Bottom/session dock for agent permission prompts (OpenCode-style).
///
/// Presentation-only: host wires [onAction] and optional [body] (e.g. a
/// [GitDiffViewer] for edit approvals).
///
/// ```dart
/// PermissionDock(
///   title: 'Edit lib/main.dart',
///   detail: 'Agent wants to apply a patch',
///   body: GitDiffViewer(files: [...]),
///   onAction: (a) { /* reply to agent */ },
/// )
/// ```
class PermissionDock extends StatelessWidget {
  PermissionDock({
    required this.title,
    this.detail,
    this.body,
    this.actions = const [
      PermissionAction.allow,
      PermissionAction.always,
      PermissionAction.reject,
    ],
    this.onAction,
    this.selectedAction,
    this.background,
    this.borderColor,
    this.accentColor,
    this.dangerColor,
    this.mutedColor,
    super.key,
  });

  /// Short request title (often a path or tool name).
  final String title;

  /// Optional one-line explanation.
  final String? detail;

  /// Optional expanded body (diff, code, metadata).
  final Widget? body;

  /// Which actions to offer (order is preserved).
  final List<PermissionAction> actions;

  /// Invoked when the user activates an action (via host key handling).
  ///
  /// The dock itself is not focus-trapping; use [GestureDetector] on action
  /// chips or handle keys in the host and pass [selectedAction] for highlight.
  final void Function(PermissionAction action)? onAction;

  /// Currently highlighted action (keyboard selection).
  final PermissionAction? selectedAction;

  final Color? background;
  final Color? borderColor;
  final Color? accentColor;
  final Color? dangerColor;
  final Color? mutedColor;

  static String labelFor(PermissionAction action) => switch (action) {
    PermissionAction.allow => 'allow',
    PermissionAction.always => 'always',
    PermissionAction.reject => 'reject',
  };

  static String keyHintFor(PermissionAction action) => switch (action) {
    PermissionAction.allow => 'y',
    PermissionAction.always => 'a',
    PermissionAction.reject => 'n',
  };

  @override
  Widget build(BuildContext context) {
    // Budget the title and actions row against the actual layout width.
    return LayoutBuilder(
      builder: (context, constraints) => _buildWithWidth(
        context,
        constraints.maxWidth.isFinite
            ? constraints.maxWidth.toInt()
            : (MediaQuery.maybeOf(context)?.size.width.toInt() ?? (1 << 30)),
      ),
    );
  }

  Widget _buildWithWidth(BuildContext context, int outerWidth) {
    final theme = ThemeScope.of(context);
    // Frame border (2) + padding (2).
    final innerWidth = outerWidth - 4;
    final bg = background ?? theme.surface;
    final border = borderColor ?? theme.border;
    final accent = accentColor ?? theme.primary;
    final danger = dangerColor ?? theme.error;
    final muted = mutedColor ?? theme.muted;

    final titleStyle = theme.titleSmall.copy()
      ..foreground(theme.onSurface)
      ..bold();
    final detailStyle = theme.bodySmall.copy()..foreground(muted);

    return Frame(
      background: bg,
      border: Border.rounded,
      borderColor: border,
      padding: const EdgeInsets.all(1),
      child: Column(
        gap: 1,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            gap: 1,
            children: [
              Text(
                'permission',
                style: theme.labelSmall.copy()..foreground(accent),
              ),
              Text(DotChars.middle, style: detailStyle),
              Expanded(
                child: Text(
                  title,
                  style: titleStyle,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  // 'permission' + '·' + two gaps.
                  maxWidth: innerWidth - 13 > 3 ? innerWidth - 13 : null,
                ),
              ),
            ],
          ),
          if (detail != null && detail!.isNotEmpty)
            Text(detail!, style: detailStyle),
          if (body != null) ...[
            Divider(style: Style().foreground(border)),
            body!,
          ],
          Divider(style: Style().foreground(border)),
          _buildActionsRow(theme, innerWidth, accent, danger, muted),
        ],
      ),
    );
  }

  Widget _buildActionsRow(
    Theme theme,
    int innerWidth,
    Color accent,
    Color danger,
    Color muted,
  ) {
    Widget chipRow() => Row(
      gap: 2,
      children: [
        for (final action in actions)
          _ActionChip(
            action: action,
            selected: selectedAction == action,
            accent: accent,
            danger: danger,
            muted: muted,
            onTap: onAction == null ? null : () => onAction!(action),
          ),
      ],
    );
    final hintStyle = theme.bodySmall.copy()..foreground(muted);
    const hintText = 'y allow  a always  n reject';
    // Chip: key frame (key + padding 2) + gap + label.
    var chipsWidth = 0;
    for (final action in actions) {
      chipsWidth += 4 + Layout.visibleLength(labelFor(action));
    }
    if (actions.length > 1) chipsWidth += 2 * (actions.length - 1);
    final hintWidth = Layout.visibleLength(hintText);
    if (actions.isEmpty || chipsWidth + 2 + hintWidth <= innerWidth) {
      return Row(
        gap: 2,
        children: [
          chipRow(),
          Spacer(),
          Text(hintText, style: hintStyle),
        ],
      );
    }
    // Narrow: wrap the chips and stack the hint underneath instead of
    // clipping both at the frame edge.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      gap: 1,
      children: [
        Wrap(
          spacing: 2,
          runSpacing: 1,
          children: [
            for (final action in actions)
              _ActionChip(
                action: action,
                selected: selectedAction == action,
                accent: accent,
                danger: danger,
                muted: muted,
                onTap: onAction == null ? null : () => onAction!(action),
              ),
          ],
        ),
        Text(hintText, style: hintStyle),
      ],
    );
  }
}

class _ActionChip extends StatelessWidget {
  _ActionChip({
    required this.action,
    required this.selected,
    required this.accent,
    required this.danger,
    required this.muted,
    this.onTap,
  });

  final PermissionAction action;
  final bool selected;
  final Color accent;
  final Color danger;
  final Color muted;
  final void Function()? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final isReject = action == PermissionAction.reject;
    final color = isReject ? danger : accent;
    final label = PermissionDock.labelFor(action);
    final key = PermissionDock.keyHintFor(action);

    final chip = Row(
      gap: 1,
      children: [
        Frame(
          padding: const EdgeInsets.symmetric(horizontal: 1),
          background: selected ? color : muted,
          child: Text(
            key,
            style: theme.labelSmall.copy()
              ..foreground(selected ? theme.onPrimary : theme.onSurface),
          ),
        ),
        Text(
          label,
          style: theme.labelSmall.copy()
            ..foreground(selected ? color : theme.onSurface),
        ),
      ],
    );

    if (onTap == null) return chip;
    return GestureDetector(
      onTap: () {
        onTap!();
        return null;
      },
      child: chip,
    );
  }
}
