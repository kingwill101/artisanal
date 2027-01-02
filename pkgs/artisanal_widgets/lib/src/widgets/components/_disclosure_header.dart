import 'package:artisanal/runtime.dart' show Cmd, KeyMsg;
import 'package:artisanal/style.dart' show Style;
import 'package:artisanal_widgets/src/widgets/core/widget.dart';
import 'package:artisanal_widgets/src/widgets/focus/focus.dart';

import '../core/framework.dart';

import 'package:artisanal_widgets/src/widgets/layout/_layout_core.dart';

import 'package:artisanal_widgets/src/widgets/components/component_style.dart';

import '../theme/theme_scope.dart' show ThemeScope;

/// Shared disclosure header used by `Accordion` and `AccentPanel`:
/// a chevron glyph, optional leading widget and a title, wrapped in a
/// tap gesture and/or a focusable region (Enter/Space toggles, title is
/// underlined while focused). Callers precompute [glyph] so each widget
/// keeps its own glyph set and animation behavior.
class DisclosureHeader extends StatefulWidget {
  DisclosureHeader({
    required this.glyph,
    required this.title,
    required this.titleStyle,
    required this.chevronStyle,
    this.leading,
    required this.tappable,
    required this.wrapFocusable,
    this.onToggle,
    this.autofocus = false,
    this.focusId,
    this.focusController,
    super.key,
  });

  /// Chevron glyph to show (already resolved by the caller).
  final String glyph;

  /// Header title text.
  final String title;

  /// Base title style; underlined while focused.
  final Style titleStyle;

  /// Style for the chevron glyph.
  final Style chevronStyle;

  /// Optional widget between chevron and title.
  final Widget? leading;

  /// Wrap the header in a [GestureDetector] calling [onToggle] on tap.
  final bool tappable;

  /// Wrap the header in a [Focusable]; Enter/Space calls [onToggle].
  final bool wrapFocusable;

  /// Toggle callback; may return a command.
  final CmdCallback? onToggle;

  /// Whether to request keyboard focus on first build.
  final bool autofocus;

  /// Optional identifier used by the focus controller.
  final String? focusId;

  /// Optional controller to manage focus.
  final FocusController? focusController;

  @override
  State createState() => _DisclosureHeaderState();
}

class _DisclosureHeaderState extends State<DisclosureHeader> {
  bool _focused = false;

  late final String _generatedFocusId =
      'disclosure-header-${identityHashCode(this)}';

  String get _effectiveFocusId => widget.focusId ?? _generatedFocusId;

  void _setFocused(bool value) {
    if (_focused == value) return;
    setState(() => _focused = value);
  }

  Cmd? _handleKey(KeyMsg msg) {
    final key = msg.key;
    final isActivate =
        key.type == .enter || key.type == .space || key.char == ' ';
    // Ctrl/Alt/Meta+Enter|Space is a shortcut chord, not activation.
    if (!isActivate ||
        key.ctrl ||
        key.alt ||
        key.meta ||
        widget.onToggle == null) {
      return null;
    }
    // Only the header itself (primary focus) toggles. When a nested
    // control in the leading slot holds focus, Enter/Space belong to
    // it (same guard as ListTile/Chip).
    final controller = widget.focusController ?? FocusScope.of(context);
    if (controller != null && !controller.isFocused(_effectiveFocusId)) {
      return null;
    }
    return widget.onToggle!.call() ?? Cmd.none();
  }

  @override
  Widget build(BuildContext context) {
    final titleStyle = copyStyle(
      widget.titleStyle,
      hasDarkBackground: ThemeScope.of(context).hasDarkBackground,
    );
    if (_focused) titleStyle.underline();

    Widget header = Row(
      gap: 1,
      children: [
        Text(widget.glyph, style: widget.chevronStyle),
        ?widget.leading,
        Text(widget.title, style: titleStyle),
      ],
    );

    if (widget.tappable) {
      header = GestureDetector(
        onTap: () => widget.onToggle?.call(),
        child: header,
      );
    }
    if (widget.wrapFocusable) {
      header = Focusable(
        controller: widget.focusController ?? FocusScope.of(context),
        focusId: _effectiveFocusId,
        autofocus: widget.autofocus,
        onKey: _handleKey,
        onFocusChange: _setFocused,
        child: header,
      );
    }

    return header;
  }
}
