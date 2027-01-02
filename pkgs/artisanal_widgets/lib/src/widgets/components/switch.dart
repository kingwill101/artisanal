import 'package:artisanal/style.dart' show blendColor;
import 'package:artisanal/runtime.dart';

import '_component_foundation.dart';

import 'package:artisanal/terminal.dart' as terminal_keys;
import 'package:artisanal/runtime.dart' show Cmd, KeyMsg;

class Switch extends StatefulWidget {
  Switch({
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
  State createState() => _SwitchState();
}

class _SwitchState extends State<Switch> with AnimationMixin {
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
  Cmd? didUpdateWidget(covariant Switch oldWidget) {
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
        key.type == terminal_keys.KeyType.enter ||
        key.type == terminal_keys.KeyType.space ||
        key.char == ' ';
    // Ctrl/Alt/Meta+Enter|Space is a shortcut chord, not a toggle.
    if (!isToggle || key.ctrl || key.alt || key.meta) return null;
    return _toggle();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final progress = _anim.value.clamp(0.0, 1.0);
    final text = progress >= 0.5 ? '[ON]' : '[OFF]';
    final toggleStyle =
        copyStyle(theme.labelMedium, hasDarkBackground: theme.hasDarkBackground)
          ..foreground(
            blendColor(
              theme.muted,
              theme.success,
              progress,
              hasDarkBackground: theme.hasDarkBackground,
            ),
          );
    if (_hovered || _focused) toggleStyle.bold();
    if (_focused) toggleStyle.underline();
    if (!_enabled) toggleStyle.dim();

    final row = Row(
      gap: 1,
      children: [
        Text(text, style: toggleStyle),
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
