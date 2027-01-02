import '../animation/animations.dart' show AnimationController, AnimationMixin;

import 'package:artisanal/style.dart' show blendColor;
import 'package:artisanal/runtime.dart';
import 'package:artisanal_widgets/src/widgets/core/widget.dart';
import 'package:artisanal_widgets/src/widgets/focus/focus.dart';

import '../core/framework.dart';

import 'package:artisanal_widgets/src/widgets/layout/_layout_core.dart';

import '../theme/theme_scope.dart';

import 'package:artisanal_widgets/src/widgets/components/component_style.dart';

class Checkbox extends StatefulWidget {
  Checkbox({
    required this.value,
    this.label,
    this.onChanged,
    this.enabled = true,
    this.autofocus = false,
    this.focusId,
    this.focusController,
    this.registerFocus = true,
    super.key,
  });

  final bool value;
  final Widget? label;
  final ValueCmdCallback<bool>? onChanged;
  final bool enabled;
  final bool autofocus;
  final String? focusId;
  final FocusController? focusController;

  /// Whether to register a keyboard focus stop. Set false when an
  /// enclosing widget (e.g. a ListTile) owns focus and activation
  /// for this control to avoid duplicate Tab stops.
  final bool registerFocus;

  @override
  State createState() => _CheckboxState();
}

class _CheckboxState extends State<Checkbox> with AnimationMixin {
  late final AnimationController _anim;
  bool _hovered = false;
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    _anim = createAnimationController(
      value: widget.value ? 1.0 : 0.0,
      duration: const Duration(milliseconds: 120),
    );
    _anim.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  Cmd? didUpdateWidget(covariant Checkbox oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) {
      final cmd = _anim.animateTo(widget.value ? 1.0 : 0.0);
      if (_anim.isAnimating) schedule(cmd);
    }
    return null;
  }

  bool get _enabled => widget.enabled && widget.onChanged != null;

  void _setHovered(bool value) {
    if (_hovered == value) return;
    setState(() {
      _hovered = value;
    });
  }

  void _setFocused(bool value) {
    if (_focused == value) return;
    setState(() {
      _focused = value;
    });
  }

  Cmd? _toggle() {
    if (!_enabled) return null;
    return widget.onChanged!.call(!widget.value) ?? Cmd.none();
  }

  Cmd? _handleKey(KeyMsg msg) {
    if (!_enabled) return null;
    final key = msg.key;
    final isToggle =
        key.type == .enter || key.type == .space || key.char == ' ';
    // Ctrl/Alt/Meta+Enter|Space is a shortcut chord, not a toggle.
    if (!isToggle || key.ctrl || key.alt || key.meta) return null;
    return _toggle();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final progress = _anim.value.clamp(0.0, 1.0);
    final mark = progress >= 0.5 ? 'x' : ' ';
    final boxText = '[$mark]';

    final boxStyle =
        copyStyle(theme.labelMedium, hasDarkBackground: theme.hasDarkBackground)
          ..foreground(
            blendColor(
              theme.muted,
              theme.primary,
              progress,
              hasDarkBackground: theme.hasDarkBackground,
            ),
          );
    if (_hovered || _focused) boxStyle.bold();
    // Keyboard focus must read differently from mouse hover without
    // moving the label: underline the indicator only.
    if (_focused) boxStyle.underline();
    if (!_enabled) boxStyle.dim();

    final labelStyle = copyStyle(
      theme.bodyMedium,
      hasDarkBackground: theme.hasDarkBackground,
    )..foreground(theme.onSurface);
    if (!_enabled) labelStyle.dim();

    final row = Row(
      gap: 1,
      children: [
        Text(boxText, style: boxStyle),
        if (widget.label != null) widget.label!,
      ],
    );

    Widget result = row;
    if (_enabled) {
      result = GestureDetector(onTap: () => _toggle(), child: result);
      result = MouseRegion(
        onEnter: (_) {
          _setHovered(true);
          return null;
        },
        onExit: (_) {
          _setHovered(false);
          return null;
        },
        child: result,
      );
      if (widget.registerFocus) {
        result = Focusable(
          controller: widget.focusController ?? FocusScope.of(context),
          focusId: widget.focusId,
          autofocus: widget.autofocus,
          onKey: _handleKey,
          onFocusChange: _setFocused,
          child: result,
        );
      }
    }

    if (!_enabled) {
      result = Opacity(opacity: 0.6, child: result);
    }

    return result;
  }
}
