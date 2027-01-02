import '../animation/animations.dart' show AnimationController, AnimationMixin;

import 'package:artisanal/runtime.dart' show Cmd, KeyMsg;
import 'package:artisanal_widgets/src/widgets/core/widget.dart';
import 'package:artisanal_widgets/src/widgets/focus/focus.dart';

import '../core/framework.dart';

import 'package:artisanal_widgets/src/widgets/layout/_layout_core.dart';

import '../theme/theme_scope.dart';

import 'package:artisanal_widgets/src/widgets/components/component_style.dart';

/// An expandable/collapsible section with a header.
///
/// The [Accordion] widget shows a [title] and expands to reveal its [child]
/// when [expanded] is `true`. Clicking the header toggles the expanded state
/// if [onChanged] is provided.
///
/// Use [leading] to add an icon or indicator before the title.
///
/// Example:
/// ```dart
/// Accordion(
///   title: 'Advanced Settings',
///   leading: Icon('⚙'),
///   expanded: _expanded,
///   onChanged: (v) => setState(() => _expanded = v),
///   child: Column(children: [Toggle('Option 1'), Toggle('Option 2')]),
/// )
/// ```
class Accordion extends StatefulWidget {
  Accordion({
    required this.title,
    required this.child,
    this.expanded = false,
    this.onChanged,
    this.enabled = true,
    this.leading,
    this.padding,
    this.autofocus = false,
    this.focusId,
    this.focusController,
    super.key,
  });

  final String title;
  final Widget child;
  final bool expanded;
  final ValueCmdCallback<bool>? onChanged;
  final bool enabled;
  final Widget? leading;
  final EdgeInsets? padding;

  /// Whether to request keyboard focus on first build.
  final bool autofocus;

  /// Optional identifier used by the focus controller.
  final String? focusId;

  /// Optional controller to manage focus across accordions.
  final FocusController? focusController;

  @override
  State createState() => _AccordionState();
}

class _AccordionState extends State<Accordion> with AnimationMixin {
  late final AnimationController _anim;
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    _anim = createAnimationController(
      value: widget.expanded ? 1.0 : 0.0,
      duration: const Duration(milliseconds: 120),
    );
    _anim.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  Cmd? didUpdateWidget(covariant Accordion oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.expanded != widget.expanded) {
      final cmd = _anim.animateTo(widget.expanded ? 1.0 : 0.0);
      if (_anim.isAnimating) schedule(cmd);
    }
    return null;
  }

  void _setFocused(bool value) {
    if (_focused == value) return;
    setState(() => _focused = value);
  }

  Cmd? _handleKey(KeyMsg msg) {
    final key = msg.key;
    final isActivate =
        key.type == .enter || key.type == .space || key.char == ' ';
    if (!isActivate) return null;
    return widget.onChanged?.call(!widget.expanded);
  }

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final titleStyle = copyStyle(theme.bodyMedium)
      ..foreground(theme.onSurface)
      ..bold();
    if (_focused) titleStyle.underline();
    if (!widget.enabled) titleStyle.dim();
    final chevronStyle = copyStyle(theme.labelMedium)..foreground(theme.muted);
    if (!widget.enabled) chevronStyle.dim();

    Widget header = Row(
      gap: 1,
      children: [
        Text(_anim.value >= 0.5 ? '▾' : '▸', style: chevronStyle),
        ?widget.leading,
        Text(widget.title, style: titleStyle),
      ],
    );

    if (widget.enabled && widget.onChanged != null) {
      header = GestureDetector(
        onTap: () => widget.onChanged?.call(!widget.expanded),
        child: header,
      );
      header = Focusable(
        controller: widget.focusController ?? FocusScope.of(context),
        focusId: widget.focusId,
        autofocus: widget.autofocus,
        onKey: _handleKey,
        onFocusChange: _setFocused,
        child: header,
      );
    }

    final content = Column(
      gap: widget.expanded ? 1 : 0,
      children: [
        header,
        if (widget.expanded)
          Padding(
            padding: widget.padding ?? const EdgeInsets.only(left: 2),
            child: widget.child,
          ),
      ],
    );

    return content;
  }
}
