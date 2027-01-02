import 'package:artisanal/runtime.dart' show Cmd;

import '../animation/curves.dart' show Curve, Curves;
import '../core/element.dart' show elementOf;
import '../core/widget.dart' show Widget;
import '../rendering/render_object.dart' show firstRenderObject;
import '../scroll/scroll_widgets.dart'
    show ScrollAnimateTickMsg, WidgetScrollController;

/// Reveals a selected child of a picker's column using its laid-out rows.
final class PickerScrollController extends WidgetScrollController {
  /// The selected row itself, not its category header.
  Widget? selectedRow;

  ({int top, int height, int viewport})? _lastLayout;

  // animateTo flight tracking (the base keeps its animation private):
  // while an animation is in flight, updateMetrics must not reveal-jump,
  // because jumpTo cancels the animation.
  // shortcut: a stale tick arriving before the current animation's first
  // tick can clear the flag early; the next revealSelection re-requests.
  bool _animating = false;
  int? _animationGeneration;

  /// Layout seen while an animation was in flight; its reveal is applied
  /// when the animation settles, since no layout may follow the settle.
  ({int top, int height, int viewport})? _pendingReveal;

  /// Request a reveal even if the new selection occupies the same cells.
  void revealSelection() => _lastLayout = null;

  @override
  Cmd? animateTo(
    int target, {
    Duration duration = const Duration(milliseconds: 200),
    Curve curve = Curves.easeOut,
  }) {
    final cmd = super.animateTo(target, duration: duration, curve: curve);
    _animating = cmd != null;
    _animationGeneration = null;
    return cmd;
  }

  @override
  Cmd? handleAnimateTick(ScrollAnimateTickMsg msg) {
    final cmd = super.handleAnimateTick(msg);
    if (cmd != null) {
      _animationGeneration = msg.generation;
    } else if (_animationGeneration == null ||
        msg.generation == _animationGeneration) {
      _animating = false;
      _animationGeneration = null;
      _applyPendingReveal();
    }
    return cmd;
  }

  void _applyPendingReveal() {
    final pending = _pendingReveal;
    _pendingReveal = null;
    if (pending == null) return;
    _lastLayout = pending;
    final bottom = pending.top + pending.height.clamp(0, pending.viewport);
    jumpTo(offset.clamp(bottom - pending.viewport, pending.top));
  }

  @override
  bool jumpTo(int offset) {
    _animating = false;
    _animationGeneration = null;
    _pendingReveal = null;
    return super.jumpTo(offset);
  }

  @override
  bool scrollBy(int delta) {
    _animating = false;
    _animationGeneration = null;
    _pendingReveal = null;
    return super.scrollBy(delta);
  }

  @override
  bool updateMetrics({
    required int viewportExtent,
    required int contentExtent,
  }) {
    final clamped = super.updateMetrics(
      viewportExtent: viewportExtent,
      contentExtent: contentExtent,
    );
    // The viewport updates metrics after laying out its content, before
    // slicing it for paint. Both wrapping and the new scroll range are known.
    final selected = selectedRow;
    if (selected == null || viewportExtent <= 0) return clamped;
    final element = elementOf(selected);
    if (element == null) return clamped;
    final row = firstRenderObject(element);
    if (row == null) return clamped;

    final top = row.offset.dy.round();
    final height = row.size.height.round();
    final layout = (top: top, height: height, viewport: viewportExtent);
    // Don't undo a wheel scroll on the next layout of an unchanged list.
    if (layout == _lastLayout) return clamped;
    // Defer the reveal while an animateTo is in flight: remember this
    // layout and apply it when the animation settles (handleAnimateTick),
    // since no layout may follow the settle to re-run the reveal.
    if (_animating) {
      _pendingReveal = layout;
      return clamped;
    }
    _pendingReveal = null;
    _lastLayout = layout;

    // If even the selected item doesn't fit, keep its label at the top.
    final bottom = top + height.clamp(0, viewportExtent);
    return jumpTo(offset.clamp(bottom - viewportExtent, top)) || clamped;
  }
}
