import '../core/widget.dart';
import '../rendering/render_layout.dart';
import '../rendering/render_object.dart';
import '_layout_utils.dart';
import 'enums.dart';
import 'flexible.dart';
import 'geometry.dart';
import 'spacer.dart';

class Flex extends MultiChildRenderObjectWidget {
  Flex({
    required this.direction,
    required super.children,
    this.gap = 0,
    this.mainAxisAlignment = MainAxisAlignment.start,
    this.crossAxisAlignment = CrossAxisAlignment.start,
    this.mainAxisSize = MainAxisSize.min,
    this.mainAxisExtent,
    this.crossAxisExtent,
    super.key,
  });

  final Axis direction;
  final int gap;
  final MainAxisAlignment mainAxisAlignment;
  final CrossAxisAlignment crossAxisAlignment;
  final MainAxisSize mainAxisSize;
  final int? mainAxisExtent;
  final int? crossAxisExtent;

  bool get _isRow => direction == Axis.horizontal;

  @override
  RenderObject createRenderObject() {
    return _isRow
        ? RenderRow(
            gap: gap,
            mainAxisAlignment: mainAxisAlignment,
            crossAxisAlignment: crossAxisAlignment,
            mainAxisSize: mainAxisSize,
            mainAxisExtent: mainAxisExtent,
            crossAxisExtent: crossAxisExtent,
          )
        : RenderColumn(
            gap: gap,
            mainAxisAlignment: mainAxisAlignment,
            crossAxisAlignment: crossAxisAlignment,
            mainAxisSize: mainAxisSize,
            mainAxisExtent: mainAxisExtent,
            crossAxisExtent: crossAxisExtent,
          );
  }

  @override
  void updateRenderObject(RenderObject renderObject) {
    if (renderObject is RenderRow) {
      renderObject
        ..gap = gap
        ..mainAxisAlignment = mainAxisAlignment
        ..crossAxisAlignment = crossAxisAlignment
        ..mainAxisSize = mainAxisSize
        ..mainAxisExtent = mainAxisExtent
        ..crossAxisExtent = crossAxisExtent;
    }
    if (renderObject is RenderColumn) {
      renderObject
        ..gap = gap
        ..mainAxisAlignment = mainAxisAlignment
        ..crossAxisAlignment = crossAxisAlignment
        ..mainAxisSize = mainAxisSize
        ..mainAxisExtent = mainAxisExtent
        ..crossAxisExtent = crossAxisExtent;
    }
  }

  @override
  Object view() {
    if (children.isEmpty) return '';
    final render = createRenderObject() as RenderBox;
    for (final child in children) {
      final renderChild = RenderDelegateBox(() => renderWidget(child));
      final info = _flexInfoFor(child);
      if (info != null) {
        renderChild.parentData = info;
      }
      render.attach(renderChild);
    }
    render.layout(BoxConstraints());
    return render.paint();
  }
}

FlexParentData? _flexInfoFor(Widget widget) {
  if (widget is Flexible) {
    return FlexParentData(flex: widget.flex, fit: widget.fit);
  }
  if (widget is Spacer && widget.flex != null) {
    return FlexParentData(flex: widget.flex!, fit: FlexFit.tight);
  }
  return null;
}
