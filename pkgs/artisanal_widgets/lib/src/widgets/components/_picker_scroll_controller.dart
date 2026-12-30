import '../core/element.dart' show elementOf;
import '../core/widget.dart' show Widget;
import '../rendering/render_object.dart' show firstRenderObject;
import '../scroll/scroll_widgets.dart' show WidgetScrollController;

/// Reveals a selected child of a picker's column using its laid-out rows.
final class PickerScrollController extends WidgetScrollController {
  /// The selected row itself, not its category header.
  Widget? selectedRow;

  ({int top, int height, int viewport})? _lastLayout;

  /// Request a reveal even if the new selection occupies the same cells.
  void revealSelection() => _lastLayout = null;

  @override
  bool updateMetrics({required int viewportExtent, required int contentExtent}) {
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
    _lastLayout = layout;

    // If even the selected item doesn't fit, keep its label at the top.
    final bottom = top + height.clamp(0, viewportExtent);
    return jumpTo(offset.clamp(bottom - viewportExtent, top)) || clamped;
  }
}
