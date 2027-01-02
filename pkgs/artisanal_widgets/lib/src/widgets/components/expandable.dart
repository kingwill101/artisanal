import '../animation/animations.dart' show AnimationController, AnimationMixin;

import 'package:artisanal/runtime.dart' show Cmd;
import 'package:artisanal/style.dart' show Layout;
import 'package:artisanal/uv.dart' show suppressOverflowingTerminalGraphics;
import 'package:artisanal_widgets/src/widgets/core/widget.dart';
import 'package:artisanal_widgets/src/widgets/focus/focus.dart';

import '../core/framework.dart';

import 'package:artisanal_widgets/src/widgets/layout/_layout_core.dart';

import '../rendering/render_object.dart'
    show RenderBox, RenderObject, SingleChildRenderObjectWidget;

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
/// immediately under reduced motion); the content height animates over the
/// same 120ms via a measured reveal: the child is laid out at full height
/// and painted through a clipping render object that reports only the
/// revealed fraction of its height, so siblings below slide gradually. The
/// child stays mounted while a collapse animation shrinks it and unmounts
/// when the animation reaches zero.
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

    // Content mounts only once the reveal has a positive fraction.
    // At progress 0 the reveal correctly reports zero height, but a
    // mounted Padding would still measure one row (Layout.getHeight('')
    // is 1) and the column gap would add another, leaving blank rows
    // below the header until the first animation tick.
    final showContent = _anim.value > 0;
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
      gap: showContent ? 1 : 0,
      children: [
        header,
        if (showContent)
          Padding(
            padding: widget.padding ?? const EdgeInsets.only(left: 2),
            child: _RevealBox(progress: _anim.value, child: widget.child),
          ),
      ],
    );
  }
}

/// Clips [child] vertically to the fraction [progress] of its laid-out
/// height. Layout reports the scaled height (so siblings below shift
/// gradually); paint slices whole lines off the child's painted output.
class _RevealBox extends SingleChildRenderObjectWidget {
  _RevealBox({required this.progress, required super.child});

  /// Reveal fraction, clamped to 0..1 by the render object.
  final double progress;

  @override
  RenderObject createRenderObject() => _RenderRevealBox(progress);

  @override
  void updateRenderObject(RenderObject renderObject) {
    (renderObject as _RenderRevealBox).progress = progress;
  }

  @override
  Object view() {
    final c = child;
    if (c == null) return '';
    final content = renderWidget(c);
    final p = progress < 0 ? 0.0 : (progress > 1 ? 1.0 : progress);
    if (p >= 1) return content;
    if (p <= 0) return '';
    return _sliceRevealLines(content, (Layout.getHeight(content) * p).ceil());
  }
}

class _RenderRevealBox extends RenderBox {
  _RenderRevealBox(this.progress);

  double progress;

  RenderObject? get _child => children.isEmpty ? null : children.first;

  double get _clampedProgress =>
      progress < 0 ? 0.0 : (progress > 1 ? 1.0 : progress);

  @override
  bool get clipsDescendantsToBounds => _clampedProgress < 1;

  /// Lines of the child visible at the current progress.
  int _revealedLines(double childHeight) {
    final p = _clampedProgress;
    if (p >= 1) return childHeight.ceil();
    if (p <= 0) return 0;
    return (childHeight * p).ceil();
  }

  @override
  void layout(BoxConstraints constraints) {
    super.layout(constraints);
    final child = _child;
    if (child == null) {
      size = constraints.constrain(Size.zero);
      return;
    }
    // Loose pass-through: mins dropped, maxes (incl. unbounded) preserved.
    child.layout(constraints.loosen());
    child.offset = Offset.zero;
    size = constraints.constrain(
      Size(child.size.width, _revealedLines(child.size.height).toDouble()),
    );
  }

  @override
  String paint() {
    final child = _child;
    if (child == null) return '';
    final p = _clampedProgress;
    if (p >= 1) return child.paint();
    if (p <= 0) return '';
    return _sliceRevealLines(child.paint(), _revealedLines(child.size.height));
  }
}

/// Keeps the first [maxLines] lines of [text], mirroring how VirtualListView
/// slices painted lines for its viewport (styles are per-line in this
/// renderer, so a line cut cannot bleed ANSI state into later lines).
String _sliceRevealLines(String text, int maxLines) {
  if (text.isEmpty || maxLines <= 0) return '';

  var end = 0;
  var taken = 0;
  while (taken < maxLines && end < text.length) {
    final nl = text.indexOf('\n', end);
    if (nl == -1) {
      end = text.length;
      taken++;
      break;
    }
    end = nl + 1;
    taken++;
  }

  if (taken <= 0) return '';
  var out = text.substring(0, end);
  if (out.endsWith('\n')) {
    out = out.substring(0, out.length - 1);
  }
  return suppressOverflowingTerminalGraphics(out, maxLines);
}
