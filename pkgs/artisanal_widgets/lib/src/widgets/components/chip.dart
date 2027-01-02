import 'package:artisanal/runtime.dart';
import 'package:artisanal/style.dart' show Color, Border, Style;
import 'package:artisanal/terminal.dart' as terminal_keys;
import 'package:artisanal_widgets/src/widgets/components/button.dart';
import 'package:artisanal_widgets/src/widgets/components/frame.dart'
    as widget_frame;
import 'package:artisanal_widgets/src/widgets/core/widget.dart';

import '../focus/focus.dart';
import '../core/framework.dart';

import 'package:artisanal_widgets/src/widgets/layout/_layout_core.dart';

import '../theme/theme_scope.dart';

import 'package:artisanal_widgets/src/widgets/components/component_style.dart';

import '../theme/theme.dart' show Theme;

/// A chip with optional main action and delete affordance.
///
/// The [Chip] widget displays a label in a bordered rounded frame with an
/// optional [avatar] and delete button. Use [onTap] for the main action
/// (Enter/Space or body tap) and [onDeleted] to handle delete
/// (Delete/Backspace or the delete icon).
///
/// Example:
/// ```dart
/// Wrap(
///   children: [
///     Chip(label: Text('Dart')),
///     Chip(label: Text('Flutter'), onDeleted: () => removeTag('Flutter')),
///   ],
/// )
/// ```
class Chip extends StatefulWidget {
  Chip({
    required this.label,
    this.avatar,
    this.onTap,
    this.onDeleted,
    this.deleteIcon,
    this.backgroundColor,
    this.padding,
    this.enabled = true,
    this.autofocus = false,
    this.focusId,
    this.focusController,
    super.key,
  });

  final Widget label;
  final Widget? avatar;

  /// Main action invoked by tapping the chip body or pressing
  /// Enter/Space while it holds primary focus (mirrors
  /// [InputChip.onPressed]). Null leaves Enter/Space to bubble.
  final CmdCallback? onTap;
  final CmdCallback? onDeleted;
  final Widget? deleteIcon;
  final Color? backgroundColor;
  final EdgeInsets? padding;
  final bool enabled;

  /// Whether the chip seeks focus on mount (only when deletable).
  final bool autofocus;

  /// Optional identifier used by the focus controller.
  final String? focusId;

  /// Optional controller to manage focus across chips.
  final FocusController? focusController;

  @override
  State<Chip> createState() => _ChipState();
}

class _ChipState extends State<Chip> {
  bool _focused = false;

  late final String _generatedFocusId = 'chip-${identityHashCode(this)}';

  String get _effectiveFocusId => widget.focusId ?? _generatedFocusId;

  void _setFocused(bool value) {
    if (_focused == value) return;
    setState(() => _focused = value);
  }

  bool get _mainEnabled => widget.enabled && widget.onTap != null;

  bool get _deleteEnabled => widget.enabled && widget.onDeleted != null;

  Cmd? _activateMain() {
    if (!_mainEnabled) return null;
    return widget.onTap!.call() ?? Cmd.none();
  }

  Cmd? _activateDelete() {
    if (!_deleteEnabled) return null;
    return widget.onDeleted!.call() ?? Cmd.none();
  }

  Cmd? _handleKey(KeyMsg msg) {
    if (!widget.enabled) return null;
    // Act only on primary chip focus: a focused nested control in the
    // label keeps its own Enter/Space activation.
    final controller = widget.focusController ?? FocusScope.of(context);
    if (controller != null && !controller.isFocused(_effectiveFocusId)) {
      return null;
    }
    final key = msg.key;
    final isActivate =
        key.type == terminal_keys.KeyType.enter ||
        key.type == terminal_keys.KeyType.space ||
        key.char == ' ';
    // Ctrl/Alt/Meta+Enter|Space is a shortcut chord, not activation.
    if (isActivate) {
      if (key.ctrl || key.alt || key.meta) return null;
      return _activateMain();
    }
    final isDelete =
        key.type == terminal_keys.KeyType.delete ||
        key.type == terminal_keys.KeyType.backspace;
    if (isDelete) return _activateDelete();
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final delete = widget.deleteIcon ?? Text('x', style: theme.labelSmall);

    final children = <Widget>[
      ?widget.avatar,
      _resolveLabel(theme),
      if (widget.onDeleted != null)
        GestureDetector(
          enabled: widget.enabled,
          onTap: _activateDelete,
          child: delete,
        ),
    ];

    Widget chip = widget_frame.Frame(
      border: Border.rounded,
      borderColor: _focused ? theme.primary : theme.border,
      background: widget.backgroundColor ?? theme.surface,
      padding:
          widget.padding ??
          const EdgeInsets.symmetric(horizontal: 1, vertical: 0),
      child: Row(gap: 1, children: children),
    );

    if (_mainEnabled) {
      chip = GestureDetector(onTap: _activateMain, child: chip);
    }

    if (widget.onTap != null || widget.onDeleted != null) {
      chip = Focusable(
        controller: widget.focusController ?? FocusScope.of(context),
        focusId: _effectiveFocusId,
        autofocus: widget.autofocus,
        enabled: widget.enabled,
        onKey: _handleKey,
        onFocusChange: _setFocused,
        child: chip,
      );
    }

    if (!widget.enabled) {
      chip = Opacity(opacity: 0.7, child: chip);
    }

    return chip;
  }

  Widget _resolveLabel(Theme theme) {
    if (widget.label is Text) {
      final text = widget.label as Text;
      final data = text.data;
      if (data != null) {
        final style = copyStyle(
          text.style ?? theme.labelMedium,
          hasDarkBackground: theme.hasDarkBackground,
        );
        if (_focused) {
          style.underline();
        }
        if (!widget.enabled) {
          style.dim();
        }
        return Text(data, style: style);
      }
    }
    return widget.label;
  }
}

/// An actionable chip that invokes [onPressed] when activated.
class ActionChip extends StatelessWidget {
  ActionChip({
    required this.label,
    this.avatar,
    this.onPressed,
    this.enabled = true,
    this.size = .small,
    this.autofocus = false,
    this.focusId,
    this.focusController,
    super.key,
  });

  final Widget label;
  final Widget? avatar;
  final CmdCallback? onPressed;
  final bool enabled;
  final ButtonSize size;
  final bool autofocus;
  final String? focusId;
  final FocusController? focusController;

  @override
  Widget build(BuildContext context) {
    return Button(
      child: Row(gap: 1, children: [?avatar, label]),
      onPressed: onPressed,
      enabled: enabled,
      variant: ButtonVariant.secondary,
      size: size,
      autofocus: autofocus,
      focusId: focusId,
      focusController: focusController,
    );
  }
}

/// A selectable chip that displays selected state via [ButtonVariant.primary].
class ChoiceChip extends StatelessWidget {
  ChoiceChip({
    required this.label,
    required this.selected,
    this.avatar,
    this.onSelected,
    this.enabled = true,
    this.size = ButtonSize.small,
    this.autofocus = false,
    this.focusId,
    this.focusController,
    super.key,
  });

  final Widget label;
  final bool selected;
  final Widget? avatar;
  final ValueCmdCallback<bool>? onSelected;
  final bool enabled;
  final ButtonSize size;
  final bool autofocus;
  final String? focusId;
  final FocusController? focusController;

  @override
  Widget build(BuildContext context) {
    return Button(
      child: Row(gap: 1, children: [?avatar, label]),
      variant: selected ? ButtonVariant.primary : ButtonVariant.outline,
      size: size,
      enabled: enabled && onSelected != null,
      autofocus: autofocus,
      focusId: focusId,
      focusController: focusController,
      onPressed: onSelected == null
          ? null
          : () {
              return onSelected?.call(!selected);
            },
    );
  }
}

/// A multi-select chip with optional checkmark indicator.
///
/// When [selected], displays with a filled background and optionally the
/// checkmark ('+') when [showCheckmark] is true.
class FilterChip extends StatelessWidget {
  FilterChip({
    required this.label,
    required this.selected,
    this.avatar,
    this.onSelected,
    this.enabled = true,
    this.showCheckmark = true,
    this.size = ButtonSize.small,
    this.autofocus = false,
    this.focusId,
    this.focusController,
    super.key,
  });

  final Widget label;
  final bool selected;
  final Widget? avatar;
  final ValueCmdCallback<bool>? onSelected;
  final bool enabled;
  final bool showCheckmark;
  final ButtonSize size;
  final bool autofocus;
  final String? focusId;
  final FocusController? focusController;

  @override
  Widget build(BuildContext context) {
    return Button(
      child: Row(
        gap: 1,
        children: [?avatar, if (showCheckmark && selected) Text('+'), label],
      ),
      variant: selected ? ButtonVariant.secondary : ButtonVariant.outline,
      size: size,
      autofocus: autofocus,
      focusId: focusId,
      focusController: focusController,
      enabled: enabled && onSelected != null,
      onPressed: onSelected == null
          ? null
          : () {
              return onSelected?.call(!selected);
            },
    );
  }
}

/// Flutter-style input chip.
///
/// Supports selection, press, and delete actions.
class InputChip extends StatefulWidget {
  InputChip({
    required this.label,
    this.avatar,
    this.selected = false,
    this.onSelected,
    this.onPressed,
    this.onDeleted,
    this.deleteIcon,
    this.enabled = true,
    this.showCheckmark = false,
    this.backgroundColor,
    this.selectedColor,
    this.padding,
    this.autofocus = false,
    this.focusId,
    this.focusController,
    super.key,
  });

  final Widget label;
  final Widget? avatar;
  final bool selected;
  final ValueCmdCallback<bool>? onSelected;
  final CmdCallback? onPressed;
  final CmdCallback? onDeleted;
  final Widget? deleteIcon;
  final bool enabled;
  final bool showCheckmark;
  final Color? backgroundColor;
  final Color? selectedColor;
  final EdgeInsets? padding;
  final bool autofocus;
  final String? focusId;
  final FocusController? focusController;

  @override
  State createState() => _InputChipState();
}

class _InputChipState extends State<InputChip> {
  bool _hovered = false;
  bool _focused = false;

  bool get _mainEnabled =>
      widget.enabled && (widget.onPressed != null || widget.onSelected != null);

  bool get _deleteEnabled => widget.enabled && widget.onDeleted != null;

  bool get _interactive => _mainEnabled || _deleteEnabled;

  void _setHovered(bool value) {
    if (_hovered == value) return;
    setState(() => _hovered = value);
  }

  void _setFocused(bool value) {
    if (_focused == value) return;
    setState(() => _focused = value);
  }

  Cmd? _activateMain() {
    if (!_mainEnabled) return null;
    if (widget.onSelected != null) {
      return widget.onSelected!.call(!widget.selected) ?? Cmd.none();
    }
    return widget.onPressed!.call() ?? Cmd.none();
  }

  Cmd? _activateDelete() {
    if (!_deleteEnabled) return null;
    return widget.onDeleted!.call() ?? Cmd.none();
  }

  Cmd? _handleKey(KeyMsg msg) {
    if (!widget.enabled) return null;
    final key = msg.key;

    final isActivate =
        key.type == terminal_keys.KeyType.enter ||
        key.type == terminal_keys.KeyType.space ||
        key.char == ' ';
    if (isActivate) {
      // Ctrl/Alt/Meta+Enter|Space is a shortcut chord, not activation.
      if (key.ctrl || key.alt || key.meta) return null;
      return _activateMain();
    }

    final isDelete =
        key.type == terminal_keys.KeyType.delete ||
        key.type == terminal_keys.KeyType.backspace;
    if (isDelete) {
      return _activateDelete();
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final selectedBg = widget.selectedColor ?? theme.resolvedHighlight;
    final baseBg = widget.backgroundColor ?? theme.surface;
    final background = widget.selected ? selectedBg : baseBg;
    final foreground = widget.selected
        ? theme.resolvedOnHighlight
        : theme.onSurface;

    final labelStyle = copyStyle(
      theme.labelMedium,
      hasDarkBackground: theme.hasDarkBackground,
    )..foreground(foreground);
    if (_hovered || _focused) {
      labelStyle.bold();
    }
    if (_focused) {
      labelStyle.underline();
    }
    if (!widget.enabled) {
      labelStyle.dim();
    }

    final children = <Widget>[
      if (widget.avatar != null) widget.avatar!,
      if (widget.showCheckmark && widget.selected)
        Text(
          '+',
          style: copyStyle(
            theme.labelSmall,
            hasDarkBackground: theme.hasDarkBackground,
          )..foreground(foreground),
        ),
      _styledLabel(widget.label, labelStyle),
      if (widget.onDeleted != null)
        GestureDetector(
          onTap: _activateDelete,
          child: _styledDeleteIcon(theme, foreground),
        ),
    ];

    Widget result = widget_frame.Frame(
      border: Border.rounded,
      borderColor: widget.selected ? selectedBg : theme.border,
      background: background,
      padding:
          widget.padding ??
          const EdgeInsets.symmetric(horizontal: 1, vertical: 0),
      child: Row(gap: 1, children: children),
    );

    if (_mainEnabled) {
      result = GestureDetector(onTap: _activateMain, child: result);
    }

    if (_interactive) {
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
      result = Focusable(
        controller: widget.focusController ?? FocusScope.of(context),
        focusId: widget.focusId,
        autofocus: widget.autofocus,
        onKey: _handleKey,
        onFocusChange: _setFocused,
        child: result,
      );
    }

    if (!widget.enabled) {
      result = Opacity(opacity: 0.7, child: result);
    }

    return result;
  }

  Widget _styledLabel(Widget label, Style style) {
    if (label is! Text) return label;
    final data = label.data;
    if (data == null) return label;
    return Text(data, style: style);
  }

  Widget _styledDeleteIcon(Theme theme, Color foreground) {
    final icon = widget.deleteIcon ?? Text('x', style: theme.labelSmall);
    if (icon is! Text) return icon;
    final data = icon.data;
    if (data == null) return icon;
    final style = copyStyle(
      icon.style ?? theme.labelSmall,
      hasDarkBackground: theme.hasDarkBackground,
    )..foreground(foreground);
    if (!widget.enabled) style.dim();
    return Text(data, style: style);
  }
}
