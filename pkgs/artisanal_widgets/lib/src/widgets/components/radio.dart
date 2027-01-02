import 'package:artisanal/style.dart' show blendColor;
import 'package:artisanal/terminal.dart' as terminal_keys;

import '_component_foundation.dart';

import 'package:artisanal/runtime.dart' show Cmd, KeyMsg;

import 'package:artisanal/runtime.dart';

class Radio<T> extends StatefulWidget {
  Radio({
    required this.value,
    required this.groupValue,
    this.label,
    this.onChanged,
    this.enabled = true,
    this.autofocus = false,
    this.focusId,
    this.focusController,
    this.registerFocus = true,
    super.key,
  });

  final T value;
  final T? groupValue;
  final Widget? label;
  final ValueCmdCallback<T>? onChanged;
  final bool enabled;
  final bool autofocus;
  final String? focusId;
  final FocusController? focusController;

  /// Whether to register a keyboard focus stop. Set false when an
  /// enclosing widget (e.g. a ListTile) owns focus and activation
  /// for this control to avoid duplicate Tab stops.
  final bool registerFocus;

  @override
  State createState() => _RadioState<T>();
}

class _RadioState<T> extends State<Radio<T>> with AnimationMixin {
  late final AnimationController _anim;
  bool _hovered = false;
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    _anim = createAnimationController(
      value: widget.value == widget.groupValue ? 1.0 : 0.0,
      duration: const Duration(milliseconds: 120),
    );
    _anim.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  Cmd? didUpdateWidget(covariant Radio<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    final wasSelected = oldWidget.value == oldWidget.groupValue;
    if (wasSelected != _selected) {
      final cmd = _anim.animateTo(_selected ? 1.0 : 0.0);
      if (_anim.isAnimating) schedule(cmd);
    }
    return null;
  }

  bool get _selected => widget.value == widget.groupValue;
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

  Cmd? _select() {
    if (!_enabled || _selected) return null;
    return widget.onChanged!.call(widget.value) ?? Cmd.none();
  }

  Cmd? _handleKey(KeyMsg msg) {
    if (!_enabled) return null;
    final key = msg.key;
    final isSelect =
        key.type == terminal_keys.KeyType.enter ||
        key.type == terminal_keys.KeyType.space ||
        key.char == ' ';
    // Ctrl/Alt/Meta+Enter|Space is a shortcut chord, not a selection.
    if (!isSelect || key.ctrl || key.alt || key.meta) return null;
    return _select();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final progress = _anim.value.clamp(0.0, 1.0);
    final mark = progress >= 0.5 ? '*' : ' ';
    final radioText = '($mark)';

    final radioStyle =
        copyStyle(theme.labelMedium, hasDarkBackground: theme.hasDarkBackground)
          ..foreground(
            blendColor(
              theme.muted,
              theme.primary,
              progress,
              hasDarkBackground: theme.hasDarkBackground,
            ),
          );
    if (_hovered || _focused) radioStyle.bold();
    if (_focused) radioStyle.underline();
    if (!_enabled) radioStyle.dim();

    final labelStyle = copyStyle(
      theme.bodyMedium,
      hasDarkBackground: theme.hasDarkBackground,
    )..foreground(theme.onSurface);
    if (!_enabled) labelStyle.dim();

    final row = Row(
      gap: 1,
      children: [
        Text(radioText, style: radioStyle),
        if (widget.label != null) widget.label!,
      ],
    );

    Widget result = row;
    if (_enabled) {
      result = GestureDetector(onTap: () => _select(), child: result);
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
