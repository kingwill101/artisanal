import 'package:artisanal/behaviors.dart';
import 'package:artisanal/layout.dart' show Layout;
import 'package:artisanal/runtime.dart' show Cmd, KeyMsg;
import 'package:artisanal/terminal.dart' as terminal_keys;

import '_component_foundation.dart';
import 'button.dart';
import 'widget_behavior_context.dart';

/// A tab item for use with [Tabs].
///
/// An optional icon widget can be displayed alongside the tab label text.
class TabItem {
  const TabItem(this.label, {this.icon, this.enabled = true});

  final String label;
  final Widget? icon;
  final bool enabled;
}

/// A horizontal tab bar for switching between views.
///
/// The [Tabs] widget displays a row of tab buttons. The [index] property
/// controls which tab is currently selected. Use [onChanged] to receive
/// notifications when the user selects a different tab.
///
/// Each [TabItem] can have an optional icon displayed alongside its label.
/// Disabled tabs via [TabItem.enabled] are not clickable and are skipped by
/// keyboard navigation. When [onChanged] is supplied the whole bar is one
/// focus stop: left/right (and Home/End) navigate through enabled tabs via
/// `ListNavigationBehavior` in horizontal mode, and Enter/Space re-activate
/// the selected tab. Set [wrap] to wrap past the ends.
///
/// Example:
/// ```dart
/// Tabs(
///   tabs: [
///     TabItem(label: 'Overview'),
///     TabItem(label: 'Settings', icon: Icon('⚙')),
///   ],
///   index: _selectedTab,
///   onChanged: (i) => setState(() => _selectedTab = i),
/// )
/// ```
class Tabs extends StatefulWidget {
  Tabs({
    required this.tabs,
    required this.index,
    this.onChanged,
    this.gap = 1,
    this.size = ButtonSize.small,
    this.wrap = false,
    this.autofocus = false,
    this.focusId,
    this.focusController,
    super.key,
  });

  final List<TabItem> tabs;
  final int index;
  final ValueCmdCallback<int>? onChanged;
  final int gap;
  final ButtonSize size;

  /// Whether left/right navigation wraps past the first/last tab.
  final bool wrap;

  /// Whether the tab bar requests focus when first mounted.
  final bool autofocus;

  /// Optional focus id for the bar's single focus stop.
  final String? focusId;

  /// Optional focus controller for the bar's single focus stop.
  final FocusController? focusController;

  @override
  State createState() => _TabsState();
}

class _TabsState extends State<Tabs> with AnimationMixin {
  late final ListNavigationBehavior<TabItem> _navigation;
  late final AnimationController _anim;
  int _fromIndex = 0;
  bool _focused = false;

  bool get _interactive =>
      widget.onChanged != null && widget.tabs.any((tab) => tab.enabled);

  @override
  void initState() {
    super.initState();
    _fromIndex = widget.index;
    _anim = createAnimationController(
      value: 1.0,
      duration: const Duration(milliseconds: 120),
    );
    _anim.addListener(() {
      if (mounted) setState(() {});
    });
    _navigation = ListNavigationBehavior<TabItem>(
      source: _buildSource(),
      axis: ListNavigationAxis.horizontal,
      wrap: widget.wrap,
    );
    _syncHighlight();
  }

  @override
  Cmd? didUpdateWidget(covariant Tabs oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tabs != widget.tabs) {
      _navigation.updateSource(_buildSource());
    }
    _navigation.updateOptions(
      axis: ListNavigationAxis.horizontal,
      wrap: widget.wrap,
    );
    if (oldWidget.tabs != widget.tabs || oldWidget.index != widget.index) {
      _syncHighlight();
    }
    if (oldWidget.index != widget.index) {
      _fromIndex = oldWidget.index;
      final cmd = _anim.forward(from: 0.0);
      if (_anim.isAnimating) schedule(cmd);
    }
    return null;
  }

  @override
  void dispose() {
    _navigation.dispose();
    super.dispose();
  }

  ListSource<TabItem> _buildSource() {
    return ListSourceAdapter<TabItem>(
      widget.tabs,
      keyOf: (item, index) => index,
      labelOf: (item, index) => item.label,
      isEnabledOf: (item, index) => item.enabled,
    );
  }

  void _syncHighlight() {
    if (widget.tabs.isEmpty) return;
    _navigation.setHighlightIndex(
      widget.index.clamp(0, widget.tabs.length - 1),
    );
  }

  void _setFocused(bool value) {
    if (_focused == value) return;
    setState(() => _focused = value);
  }

  bool _isSpace(KeyMsg msg) {
    final key = msg.key;
    return key.type == terminal_keys.KeyType.space ||
        (key.type == terminal_keys.KeyType.runes &&
            key.runes.length == 1 &&
            key.runes.first == 0x20);
  }

  Cmd? _activateCurrent() {
    if (widget.onChanged == null || widget.tabs.isEmpty) return null;
    final highlight = _navigation.highlightIndex;
    final index = highlight >= 0
        ? highlight
        : widget.index.clamp(0, widget.tabs.length - 1);
    if (!widget.tabs[index].enabled) return null;
    return widget.onChanged!(index) ?? Cmd.none();
  }

  Cmd? _handleKey(KeyMsg msg) {
    if (!_interactive) return null;
    _syncHighlight();
    final context = WidgetBehaviorContext(
      ownerId: widget.focusId ?? widget.id,
      isFocused: true,
      onRebuild: () {},
      onRepaint: () {},
    );
    final before = _navigation.highlightIndex;
    final result = _navigation.onKey(msg, context);
    if (result is! Handled) {
      if (_isSpace(msg)) return _activateCurrent();
      return null;
    }

    final cmds = <Cmd>[];
    int? selected;
    for (final effect in <BehaviorEffect>[
      ...context.effects,
      ...result.effects,
    ]) {
      switch (effect) {
        case Emit(:final message):
          if (message is ListActivatedMsg<TabItem>) {
            selected = message.index;
          } else {
            cmds.add(Cmd.message(message));
          }
        case Run(:final command):
          cmds.add(command);
      }
    }
    if (selected == null) {
      final after = _navigation.highlightIndex;
      if (after >= 0 && after != before) selected = after;
    }
    if (selected != null) {
      final cmd = widget.onChanged?.call(selected);
      if (cmd != null) cmds.add(cmd);
    }
    if (cmds.isEmpty) return Cmd.none();
    return cmds.length == 1 ? cmds.first : Cmd.batch(cmds);
  }

  @override
  Widget build(BuildContext context) {
    // Ellipsize labels instead of silently clipping whole tabs off the
    // edge when the bar is wider than its constraints.
    Widget bar = LayoutBuilder(
      builder: (context, constraints) {
        final available = constraints.maxWidth.isFinite
            ? constraints.maxWidth.round()
            : 1 << 20;
        final padH = switch (widget.size) {
          ButtonSize.small => 1,
          ButtonSize.medium => 2,
          ButtonSize.large => 3,
        };
        var chrome = widget.tabs.isEmpty
            ? 0
            : widget.gap * (widget.tabs.length - 1);
        var labelsWidth = 0;
        for (final tab in widget.tabs) {
          chrome += 2 * padH + (tab.icon == null ? 0 : 2);
          labelsWidth += Layout.visibleLength(tab.label);
        }
        final budget = available - chrome;
        final cap = labelsWidth > budget
            ? (budget < widget.tabs.length ? 1 : budget ~/ widget.tabs.length)
            : null;
        return Row(
          gap: widget.gap,
          children: [
            for (var i = 0; i < widget.tabs.length; i++)
              _tabButton(context, widget.tabs[i], i, cap),
          ],
        );
      },
    );
    if (_interactive) {
      bar = Focusable(
        controller: widget.focusController ?? FocusScope.of(context),
        focusId: widget.focusId,
        autofocus: widget.autofocus,
        onKey: _handleKey,
        onFocusChange: _setFocused,
        child: bar,
      );
    }
    return bar;
  }

  Widget _tabButton(
    BuildContext context,
    TabItem item,
    int tabIndex,
    int? labelCap,
  ) {
    final selected = tabIndex == widget.index;
    final text = labelCap == null
        ? item.label
        : Layout.truncate(item.label, labelCap);
    final focusStyle = _focused && selected
        ? (copyStyle(
              ThemeScope.of(context).labelMedium,
              hasDarkBackground: ThemeScope.of(context).hasDarkBackground,
            )
            ..bold()
            ..underline())
        : null;
    // Selection transition: the incoming tab bolds in, the outgoing tab
    // bolds out, both flipping at the animation midpoint.
    final animStyle = switch (tabIndex) {
      final i when i == widget.index =>
        _anim.value >= 0.5
            ? (copyStyle(
                ThemeScope.of(context).labelMedium,
                hasDarkBackground: ThemeScope.of(context).hasDarkBackground,
              )..bold())
            : null,
      final i when i == _fromIndex =>
        _anim.value < 0.5
            ? (copyStyle(
                ThemeScope.of(context).labelMedium,
                hasDarkBackground: ThemeScope.of(context).hasDarkBackground,
              )..bold())
            : null,
      _ => null,
    };
    final effectiveStyle = focusStyle ?? animStyle;
    final label = item.icon == null
        ? Text(text, style: effectiveStyle)
        : Row(
            gap: 1,
            children: [
              item.icon!,
              Text(text, style: effectiveStyle),
            ],
          );
    return Button(
      child: label,
      size: widget.size,
      enabled: item.enabled,
      variant: selected ? ButtonVariant.primary : ButtonVariant.ghost,
      registerFocus: false,
      onPressed: widget.onChanged == null
          ? null
          : () {
              return widget.onChanged?.call(tabIndex);
            },
    );
  }
}
