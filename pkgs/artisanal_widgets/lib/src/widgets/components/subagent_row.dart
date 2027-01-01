/// Subagent / nested task row (OpenCode session child chrome).
library;

import 'package:artisanal/runtime.dart' show Cmd, KeyMsg;
import 'package:artisanal/style.dart'
    show Border, Circles, Color, Layout, StatusChars;

import '../core/framework.dart' show BuildContext, State, StatefulWidget;
import '../focus/focus.dart';
import '../core/widget.dart';
import '../layout/_layout_core.dart';
import '../media/media_query.dart' show MediaQuery;
import '../theme/theme_scope.dart' show ThemeScope;
import 'frame.dart' show Frame;

/// Lifecycle for a [SubagentRow].
enum SubagentStatus { pending, running, completed, error }

/// One nested agent / task line for session footers or task lists.
class SubagentRow extends StatefulWidget {
  SubagentRow({
    required this.title,
    this.status = SubagentStatus.running,
    this.index,
    this.total,
    this.detail,
    this.agentLabel,
    this.onOpen,
    this.accentColor,
    this.mutedColor,
    this.errorColor,
    this.background,
    this.borderColor,
    this.autofocus = false,
    this.focusId,
    this.focusController,
    super.key,
  });

  final String title;
  final SubagentStatus status;

  /// 1-based index among siblings (optional).
  final int? index;
  final int? total;

  /// Secondary line (tokens, cost, path…).
  final String? detail;

  /// e.g. "Explore", "Code".
  final String? agentLabel;

  final void Function()? onOpen;
  final Color? accentColor;
  final Color? mutedColor;
  final Color? errorColor;
  final Color? background;
  final Color? borderColor;

  /// Whether the row requests keyboard focus on first build.
  final bool autofocus;

  /// Optional identifier used by the focus controller.
  final String? focusId;

  /// Optional controller to manage focus across rows.
  final FocusController? focusController;

  @override
  State createState() => _SubagentRowState();
}

class _SubagentRowState extends State<SubagentRow> {
  bool _focused = false;

  void _setFocused(bool value) {
    if (_focused == value) return;
    setState(() => _focused = value);
  }

  Cmd? _handleKey(KeyMsg msg) {
    final key = msg.key;
    final isActivate =
        key.type == .enter || key.type == .space || key.char == ' ';
    if (!isActivate) return null;
    widget.onOpen?.call();
    return Cmd.none();
  }

  String get _statusGlyph => switch (widget.status) {
    SubagentStatus.pending => Circles.empty,
    SubagentStatus.running => '◉',
    SubagentStatus.completed => StatusChars.check,
    SubagentStatus.error => StatusChars.cross,
  };

  @override
  Widget build(BuildContext context) {
    // Budget title/detail against the actual layout width.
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
    final muted = widget.mutedColor ?? theme.muted;
    final err = widget.errorColor ?? theme.error;
    final accent = widget.accentColor ?? theme.primary;
    final statusColor = switch (widget.status) {
      SubagentStatus.pending => muted,
      SubagentStatus.running => accent,
      SubagentStatus.completed => theme.success,
      SubagentStatus.error => err,
    };
    final bg = widget.background ?? theme.surface;
    final border = widget.borderColor ?? theme.border;

    final indexLabel =
        (widget.index != null && widget.total != null && widget.total! > 0)
        ? '${widget.index}/${widget.total}'
        : (widget.index != null ? '#${widget.index}' : null);
    final titleStyle = theme.bodySmall.copy()..foreground(theme.onSurface);
    if (_focused) titleStyle.underline();
    // Frame border (2) + horizontal padding (2).
    final innerWidth = outerWidth - 4;
    final agentW = (widget.agentLabel != null && widget.agentLabel!.isNotEmpty)
        ? Layout.visibleLength(widget.agentLabel!) + 1
        : 0;
    final indexW = indexLabel != null
        ? Layout.visibleLength(indexLabel) + 1
        : 0;
    final titleBudget = innerWidth - 1 - agentW - indexW - 1;

    final body = Column(
      gap: 0,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          gap: 1,
          children: [
            Text(
              _statusGlyph,
              style: theme.labelSmall.copy()..foreground(statusColor),
            ),
            if (widget.agentLabel != null && widget.agentLabel!.isNotEmpty)
              Text(
                widget.agentLabel!,
                style: theme.labelSmall.copy()
                  ..foreground(accent)
                  ..bold(),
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
            if (indexLabel != null)
              Text(
                indexLabel,
                style: theme.labelSmall.copy()..foreground(muted),
              ),
          ],
        ),
        if (widget.detail != null && widget.detail!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(left: 2),
            child: Text(
              widget.detail!,
              style: theme.bodySmall.copy()..foreground(muted),
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              maxWidth: innerWidth - 2 > 3 ? innerWidth - 2 : null,
            ),
          ),
      ],
    );

    final framed = Frame(
      background: bg,
      border: Border.rounded,
      borderColor: border,
      padding: const EdgeInsets.symmetric(horizontal: 1, vertical: 0),
      child: body,
    );

    if (widget.onOpen == null) return framed;
    return Focusable(
      controller: widget.focusController ?? FocusScope.of(context),
      focusId: widget.focusId,
      autofocus: widget.autofocus,
      onKey: _handleKey,
      onFocusChange: _setFocused,
      child: GestureDetector(
        onTap: () {
          widget.onOpen!();
          return null;
        },
        child: framed,
      ),
    );
  }
}
