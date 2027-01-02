import '_component_foundation.dart';
import 'checkbox.dart';
import 'radio.dart';
import 'switch.dart';

import 'package:artisanal/runtime.dart';
import 'package:artisanal/style.dart' show Color, Style, blendColor;

/// A single row in a Material-style list with optional leading/trailing controls.
///
/// The [ListTile] widget arranges [title], [subtitle], [leading], and [trailing]
/// widgets in a standard list row layout. Use [onTap] for interactivity.
///
/// Example:
/// ```dart
/// ListTile(
///   title: 'Settings',
///   subtitle: 'Configure preferences',
///   leading: Icon('⚙'),
///   trailing: Icon('>'),
///   onTap: () => navigate('/settings'),
/// )

/// ```
class ListTile extends StatefulWidget {
  /// Creates a Material-style list tile.
  ///
  /// [title] and [subtitle] accept either a [Widget] or plain text (`String`).
  /// Passing strings is a convenience; widgets provide full control.
  ListTile({
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onTap,
    this.enabled = true,
    this.selected = false,
    this.dense = false,
    this.padding,
    this.background,
    this.selectedBackground,
    this.foreground,
    this.selectedForeground,
    this.titleStyle,
    this.subtitleStyle,
    this.gap = 1,
    this.minLeadingWidth = 0,
    this.autofocus = false,
    this.focusId,
    this.focusController,
    super.key,
  });

  /// Primary content.
  final Object title;

  /// Secondary content below [title].
  final Object? subtitle;

  final Widget? leading;
  final Widget? trailing;

  /// Called when the tile is tapped.
  final CmdCallback? onTap;

  /// Whether the tile is interactive.
  final bool enabled;

  final bool selected;
  final bool dense;

  /// Padding inside the tile.
  final EdgeInsets? padding;

  /// Base background color when not selected.
  final Color? background;

  /// Background color when [selected] is true.
  final Color? selectedBackground;

  /// Foreground color for title/content when not selected.
  final Color? foreground;

  /// Foreground color for title/content when [selected] is true.
  final Color? selectedForeground;

  /// Optional title text style override.
  final Style? titleStyle;

  /// Optional subtitle text style override.
  final Style? subtitleStyle;

  /// Horizontal gap between leading/content/trailing.
  final int gap;

  /// Reserved width for the leading slot.
  final int minLeadingWidth;

  /// Whether to request keyboard focus on first build.
  final bool autofocus;

  /// Optional identifier used by the focus controller.
  final String? focusId;

  /// Optional controller to manage focus across tiles.
  final FocusController? focusController;

  @override
  State createState() => _ListTileState();
}

class _ListTileState extends State<ListTile> {
  bool _focused = false;

  late final String _generatedFocusId = 'list-tile-${identityHashCode(this)}';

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
    if (!isActivate || key.ctrl || key.alt || key.meta) return null;
    // Only the row itself (primary focus) activates the tile. When a
    // nested action (e.g. a trailing button) holds focus, this
    // handler also runs via ancestor focus, but Enter/Space belong to
    // the nested control.
    final controller = widget.focusController ?? FocusScope.of(context);
    if (controller != null && !controller.isFocused(_effectiveFocusId)) {
      return null;
    }
    if (widget.onTap == null) return null;
    return widget.onTap!.call() ?? Cmd.none();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final active = widget.enabled && widget.onTap != null;
    final fg = widget.selected
        ? (widget.selectedForeground ?? theme.listRowSelectedForeground)
        : (widget.foreground ??
              (widget.enabled ? theme.listRowForeground : theme.muted));
    final secondaryFg = widget.selected
        ? (widget.selectedForeground ?? theme.listRowSelectedMutedForeground)
        : theme.listRowMutedForeground;
    final baseBg = widget.selected
        ? (widget.selectedBackground ?? theme.listRowSelectedBackground)
        : (widget.background ?? theme.listRowBackground);
    // Widget titles cannot take the underline treatment, so focused
    // tiles tint the row background (selected tiles with string titles
    // already show focus via the underline below).
    final bg = _focused && (!widget.selected || widget.title is Widget)
        ? blendColor(
            baseBg,
            fg,
            0.15,
            hasDarkBackground: theme.hasDarkBackground,
          )
        : baseBg;

    final resolvedTitleStyle = copyStyle(
      widget.titleStyle ?? theme.bodyMedium,
      hasDarkBackground: theme.hasDarkBackground,
    )..foreground(fg);
    final resolvedSubtitleStyle = copyStyle(
      widget.subtitleStyle ?? theme.bodySmall,
      hasDarkBackground: theme.hasDarkBackground,
    )..foreground(secondaryFg);
    if (_focused) resolvedTitleStyle.underline();
    if (!widget.enabled) {
      resolvedTitleStyle.dim();
      resolvedSubtitleStyle.dim();
    }

    final titleWidget = _slotWidget(widget.title, resolvedTitleStyle);
    final subtitleWidget = widget.subtitle == null
        ? null
        : _slotWidget(widget.subtitle!, resolvedSubtitleStyle);

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      gap: subtitleWidget == null ? 0 : 1,
      children: [titleWidget, ?subtitleWidget],
    );

    Widget tile = Container(
      padding:
          widget.padding ??
          EdgeInsets.symmetric(horizontal: 2, vertical: widget.dense ? 0 : 1),
      color: bg,
      child: Row(
        gap: widget.gap,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.leading != null)
            widget.minLeadingWidth > 0
                ? Container(
                    width: widget.minLeadingWidth,
                    child: widget.leading,
                  )
                : widget.leading!,
          Expanded(child: body),
          ?widget.trailing,
        ],
      ),
    );

    if (active) {
      tile = GestureDetector(onTap: widget.onTap, child: tile);
      tile = Focusable(
        controller: widget.focusController ?? FocusScope.of(context),
        focusId: _effectiveFocusId,
        autofocus: widget.autofocus,
        onKey: _handleKey,
        onFocusChange: _setFocused,
        child: tile,
      );
    }

    if (!widget.enabled) {
      tile = Opacity(opacity: 0.7, child: tile);
    }

    return tile;
  }

  Widget _slotWidget(Object value, Style style) {
    if (value is Widget) return value;
    return Text(value.toString(), style: style);
  }
}

/// Position of the control in list-tile-style rows.
enum ListTileControlAffinity {
  /// Places the control in the leading slot.
  leading,

  /// Places the control in the trailing slot.
  trailing,
}

/// Flutter-style checkbox list tile.
class CheckboxListTile extends StatelessWidget {
  CheckboxListTile({
    required this.value,
    required this.title,
    this.subtitle,
    this.onChanged,
    this.controlAffinity = ListTileControlAffinity.leading,
    this.secondary,
    this.enabled = true,
    this.selected = false,
    this.dense = false,
    this.contentPadding,
    super.key,
  });

  final bool value;
  final Object title;
  final Object? subtitle;
  final ValueCmdCallback<bool>? onChanged;
  final ListTileControlAffinity controlAffinity;
  final Widget? secondary;
  final bool enabled;
  final bool selected;
  final bool dense;
  final EdgeInsets? contentPadding;

  @override
  Widget build(BuildContext context) {
    final interactive = enabled && onChanged != null;
    final control = Checkbox(
      value: value,
      onChanged: interactive ? onChanged : null,
      enabled: enabled,
      registerFocus: false,
    );

    return ListTile(
      title: title,
      subtitle: subtitle,
      leading: controlAffinity == ListTileControlAffinity.leading
          ? control
          : secondary,
      trailing: controlAffinity == ListTileControlAffinity.trailing
          ? control
          : secondary,
      selected: selected,
      dense: dense,
      enabled: enabled,
      padding: contentPadding,
      onTap: interactive
          ? () {
              return onChanged?.call(!value);
            }
          : null,
    );
  }
}

/// Flutter-style switch list tile.
class SwitchListTile extends StatelessWidget {
  SwitchListTile({
    required this.value,
    required this.title,
    this.subtitle,
    this.onChanged,
    this.controlAffinity = ListTileControlAffinity.trailing,
    this.secondary,
    this.enabled = true,
    this.selected = false,
    this.dense = false,
    this.contentPadding,
    super.key,
  });

  final bool value;
  final Object title;
  final Object? subtitle;
  final ValueCmdCallback<bool>? onChanged;
  final ListTileControlAffinity controlAffinity;
  final Widget? secondary;
  final bool enabled;
  final bool selected;
  final bool dense;
  final EdgeInsets? contentPadding;

  @override
  Widget build(BuildContext context) {
    final interactive = enabled && onChanged != null;
    final control = Switch(
      value: value,
      onChanged: interactive ? onChanged : null,
      enabled: enabled,
      registerFocus: false,
    );

    return ListTile(
      title: title,
      subtitle: subtitle,
      leading: controlAffinity == ListTileControlAffinity.leading
          ? control
          : secondary,
      trailing: controlAffinity == ListTileControlAffinity.trailing
          ? control
          : secondary,
      selected: selected,
      dense: dense,
      enabled: enabled,
      padding: contentPadding,
      onTap: interactive
          ? () {
              return onChanged?.call(!value);
            }
          : null,
    );
  }
}

/// Flutter-style radio list tile.
class RadioListTile<T> extends StatelessWidget {
  RadioListTile({
    required this.value,
    required this.groupValue,
    required this.title,
    this.subtitle,
    this.onChanged,
    this.controlAffinity = ListTileControlAffinity.leading,
    this.secondary,
    this.enabled = true,
    this.selected = false,
    this.dense = false,
    this.contentPadding,
    super.key,
  });

  final T value;
  final T? groupValue;
  final Object title;
  final Object? subtitle;
  final ValueCmdCallback<T>? onChanged;
  final ListTileControlAffinity controlAffinity;
  final Widget? secondary;
  final bool enabled;
  final bool selected;
  final bool dense;
  final EdgeInsets? contentPadding;

  @override
  Widget build(BuildContext context) {
    final isSelected = value == groupValue;
    final interactive = enabled && onChanged != null;
    final control = Radio<T>(
      value: value,
      groupValue: groupValue,
      onChanged: interactive ? onChanged : null,
      enabled: enabled,
      registerFocus: false,
    );

    return ListTile(
      title: title,
      subtitle: subtitle,
      leading: controlAffinity == ListTileControlAffinity.leading
          ? control
          : secondary,
      trailing: controlAffinity == ListTileControlAffinity.trailing
          ? control
          : secondary,
      selected: selected || isSelected,
      dense: dense,
      enabled: enabled,
      padding: contentPadding,
      onTap: interactive && !isSelected
          ? () {
              return onChanged?.call(value);
            }
          : null,
    );
  }
}

/// Flutter-style expansion tile built on top of [ListTile].
class ExpansionTile extends StatefulWidget {
  ExpansionTile({
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.children = const <Widget>[],
    this.initiallyExpanded = false,
    this.expanded,
    this.onExpansionChanged,
    this.enabled = true,
    this.dense = false,
    this.tilePadding,
    this.childrenPadding,
    super.key,
  });

  final Object title;
  final Object? subtitle;
  final Widget? leading;
  final Widget? trailing;
  @override
  final List<Widget> children;
  final bool initiallyExpanded;

  /// Controlled disclosure state, or null to manage expansion locally.
  ///
  /// When supplied, taps request a new value through [onExpansionChanged]
  /// without changing the displayed state until the parent accepts it.
  /// Returning to local control retains the last controlled value.
  final bool? expanded;
  final ValueCmdCallback<bool>? onExpansionChanged;
  final bool enabled;
  final bool dense;
  final EdgeInsets? tilePadding;
  final EdgeInsets? childrenPadding;

  @override
  State createState() => _ExpansionTileState();
}

class _ExpansionTileState extends State<ExpansionTile> {
  late bool _expanded;

  bool get _isExpanded => widget.expanded ?? _expanded;

  @override
  void initState() {
    super.initState();
    _expanded = widget.initiallyExpanded;
  }

  @override
  Cmd? didUpdateWidget(covariant ExpansionTile oldWidget) {
    if (oldWidget.expanded != null && widget.expanded == null) {
      _expanded = oldWidget.expanded!;
    }
    return super.didUpdateWidget(oldWidget);
  }

  Cmd? _toggleExpanded() {
    if (!widget.enabled) return null;
    final nextExpanded = !_isExpanded;
    if (widget.expanded == null) {
      setState(() {
        _expanded = nextExpanded;
      });
    }
    return widget.onExpansionChanged?.call(nextExpanded) ?? Cmd.none();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final indicator =
        widget.trailing ??
        Text(
          _isExpanded ? 'v' : '>',
          style: copyStyle(
            theme.labelMedium,
            hasDarkBackground: theme.hasDarkBackground,
          )..foreground(theme.muted),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      gap: _isExpanded && widget.children.isNotEmpty ? 1 : 0,
      children: [
        ListTile(
          title: widget.title,
          subtitle: widget.subtitle,
          leading: widget.leading,
          trailing: indicator,
          dense: widget.dense,
          enabled: widget.enabled,
          padding: widget.tilePadding,
          onTap: widget.enabled ? _toggleExpanded : null,
        ),
        if (_isExpanded && widget.children.isNotEmpty)
          Padding(
            padding: widget.childrenPadding ?? const EdgeInsets.only(left: 2),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: widget.children,
            ),
          ),
      ],
    );
  }
}
