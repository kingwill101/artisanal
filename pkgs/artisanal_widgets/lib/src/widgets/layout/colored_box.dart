import 'package:artisanal/style.dart' hide Padding, Align;
import 'package:artisanal/uv.dart' show Canvas, Cell, UvStyle;

import '../core/element.dart' show elementOf;
import '_layout_utils.dart';
import 'geometry.dart';
import '../rendering/render_object.dart';

/// A widget that fills its area with a single solid color.
///
/// This is a simpler alternative to [Container] when you only need a
/// colored background with no border, padding, or alignment.
///
/// ```dart
/// ColoredBox(
///   color: Colors.blue,
///   child: Text('On blue background'),
/// )
/// ```
class ColoredBox extends SingleChildRenderObjectWidget {
  ColoredBox({
    required this.color,
    this.hasDarkBackground,
    super.child,
    super.key,
  });

  /// The background color to fill.
  final Color color;

  /// Explicit ambient brightness override for adaptive colors.
  ///
  /// When null (the default), brightness resolves from the element
  /// chain at layout/paint time, falling back to dark when detached.
  /// Set this when rendering detached via [view] (no element tree)
  /// under a known light background.
  final bool? hasDarkBackground;

  @override
  RenderObject createRenderObject() {
    return _RenderColoredBox(
      color: color,
      hasDarkBackground: hasDarkBackground,
    );
  }

  @override
  void updateRenderObject(RenderObject renderObject) {
    (renderObject as _RenderColoredBox)
      ..color = color
      ..hasDarkBackground = hasDarkBackground;
  }

  @override
  Object view() {
    final content = child != null ? renderWidget(child!) : '';
    return renderColoredContent(
      content,
      color,
      hasDarkBackground: resolveHasDarkBackground(
        override: hasDarkBackground,
        element: elementOf(this),
      ),
    );
  }
}

class _RenderColoredBox extends RenderBox {
  _RenderColoredBox({required this.color, this.hasDarkBackground});

  Color color;
  bool? hasDarkBackground;
  String? _lastPaint;

  bool get _resolvedHasDarkBackground =>
      resolveHasDarkBackground(override: hasDarkBackground, renderObject: this);

  RenderObject? get _child => children.isEmpty ? null : children.first;

  @override
  void layout(BoxConstraints constraints) {
    super.layout(constraints);
    _child?.layout(constraints);
    final content = _child?.paint() ?? '';
    _lastPaint = renderColoredContent(
      content,
      color,
      hasDarkBackground: _resolvedHasDarkBackground,
    );
    size = constraints.constrain(
      Size(
        Layout.getWidth(_lastPaint!).toDouble(),
        Layout.getHeight(_lastPaint!).toDouble(),
      ),
    );
  }

  @override
  String paint() {
    final cached = _lastPaint;
    if (cached != null) return cached;
    final content = _child?.paint() ?? '';
    return renderColoredContent(
      content,
      color,
      hasDarkBackground: _resolvedHasDarkBackground,
    );
  }
}

String renderColoredContent(
  String content,
  Color color, {
  bool hasDarkBackground = true,
}) {
  if (content.isEmpty) return '';
  final bgColor = colorToUvColor(color, hasDarkBackground: hasDarkBackground);
  if (bgColor == null) return content;

  final w = Layout.getWidth(content);
  final h = Layout.getHeight(content);
  if (w == 0 || h == 0) return content;

  final canvas = Canvas(w, h);
  final bgStyle = UvStyle(bg: bgColor);

  // Fill background.
  final bgCell = Cell(content: ' ', width: 1, style: bgStyle);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      canvas.setCell(x, y, bgCell.clone());
    }
  }

  // Draw content on top.
  drawStyledContent(
    canvas,
    content,
    0,
    0,
    bgStyle,
    contentWidth: w,
    contentHeight: h,
  );
  return canvas.render();
}
