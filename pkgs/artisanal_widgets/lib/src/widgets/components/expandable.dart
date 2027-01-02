import '../animation/animations.dart' show AnimationController, AnimationMixin;

import 'package:artisanal/runtime.dart' show Cmd;
import 'package:artisanal_widgets/src/widgets/core/widget.dart';
import 'package:artisanal_widgets/src/widgets/focus/focus.dart';

import '../core/framework.dart';

import 'package:artisanal_widgets/src/widgets/layout/_layout_core.dart';

import '../theme/theme_scope.dart';

import 'package:artisanal_widgets/src/widgets/components/component_style.dart';

import '_disclosure_header.dart';

/// A hybrid controlled/uncontrolled expandable/collapsible section.
///
/// When [expanded] is non-null the widget is controlled: taps request the
/// new value through [onChanged] without changing the displayed state until
/// the parent accepts it, and the header is interactive only when
/// [onChanged] is provided. When [expanded] is null the widget manages its
/// own state (seeded from [initiallyExpanded]) and still reports toggles
/// through [onChanged] when provided. Switching from controlled to
/// uncontrolled retains the last controlled value.
///
/// The chevron animates over 120ms (glyph flips at value >= 0.5, snapping
/// immediately under reduced motion); the content itself appears/disappears
/// without a height animation.
class Expandable extends StatefulWidget {
  Expandable({
    required this.title,
    required this.child,
    this.expanded,
    this.onChanged,
    this.initiallyExpanded = false,
    this.enabled = true,
    this.leading,
    this.padding,
    this.autofocus = false,
    this.focusId,
    this.focusController,
    super.key,
  });

  /// Header title text.
  final String title;

  /// Content shown when expanded.
  final Widget child;

  /// Controlled expansion state, or null to manage expansion locally.
  final bool? expanded;

  /// Called with the requested value on toggle.
  final ValueCmdCallback<bool>? onChanged;

  /// Initial expansion state for uncontrolled mode.
  final bool initiallyExpanded;

  /// Whether the header can be toggled; disabled headers are dimmed.
  final bool enabled;

  /// Optional widget between chevron and title.
  final Widget? leading;

  /// Padding around [child] when expanded (default left: 2).
  final EdgeInsets? padding;

  /// Whether to request keyboard focus on first build.
  final bool autofocus;

  /// Optional identifier used by the focus controller.
  final String? focusId;

  /// Optional controller to manage focus.
  final FocusController? focusController;

  @override
  State createState() => _ExpandableState();
}

class _ExpandableState extends State<Expandable> with AnimationMixin {
  late final AnimationController _anim;
  late bool _expanded;

  bool get _isExpanded => widget.expanded ?? _expanded;

  @override
  void initState() {
    super.initState();
    _expanded = widget.initiallyExpanded;
    _anim = createAnimationController(
      value: _isExpanded ? 1.0 : 0.0,
      duration: const Duration(milliseconds: 120),
    );
    _anim.addListener(() {
      if (mounted) setState(() {});
    });
  }

  void _animateTo(bool expanded) {
    final cmd = _anim.animateTo(expanded ? 1.0 : 0.0);
    if (_anim.isAnimating) schedule(cmd);
  }

  @override
  Cmd? didUpdateWidget(covariant Expandable oldWidget) {
    super.didUpdateWidget(oldWidget);
    final wasExpanded = oldWidget.expanded ?? _expanded;
    if (oldWidget.expanded != null && widget.expanded == null) {
      _expanded = oldWidget.expanded!;
    }
    if (wasExpanded != _isExpanded) _animateTo(_isExpanded);
    return null;
  }

  Cmd? _toggle() {
    if (!widget.enabled) return null;
    final next = !_isExpanded;
    if (widget.expanded == null) {
      setState(() => _expanded = next);
      _animateTo(next);
    }
    return widget.onChanged?.call(next);
  }

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final titleStyle =
        copyStyle(theme.bodyMedium, hasDarkBackground: theme.hasDarkBackground)
          ..foreground(theme.onSurface)
          ..bold();
    if (!widget.enabled) titleStyle.dim();
    final chevronStyle = copyStyle(
      theme.labelMedium,
      hasDarkBackground: theme.hasDarkBackground,
    )..foreground(theme.muted);
    if (!widget.enabled) chevronStyle.dim();

    final expanded = _isExpanded;
    final interactive =
        widget.enabled && (widget.expanded == null || widget.onChanged != null);
    final header = DisclosureHeader(
      glyph: _anim.value >= 0.5 ? '▾' : '▸',
      title: widget.title,
      titleStyle: titleStyle,
      chevronStyle: chevronStyle,
      leading: widget.leading,
      tappable: interactive,
      wrapFocusable: interactive,
      onToggle: interactive ? _toggle : null,
      autofocus: widget.autofocus,
      focusId: widget.focusId,
      focusController: widget.focusController,
    );

    return Column(
      gap: expanded ? 1 : 0,
      children: [
        header,
        if (expanded)
          Padding(
            padding: widget.padding ?? const EdgeInsets.only(left: 2),
            child: widget.child,
          ),
      ],
    );
  }
}
