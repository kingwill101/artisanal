import 'package:artisanal/style.dart' hide Padding, Align;

import '../core/element.dart' show elementOf;
import '../rendering/render_layout.dart';
import '../rendering/render_object.dart';
import '_layout_utils.dart';

class IconData {
  const IconData(this.codePoint);

  final int codePoint;

  String get glyph => String.fromCharCode(codePoint);
}

class Icons {
  static const add = IconData(0x2b);
  static const remove = IconData(0x2d);
  static const check = IconData(0x2713);
  static const close = IconData(0x2715);
  static const arrowLeft = IconData(0x2190);
  static const arrowRight = IconData(0x2192);
  static const arrowUp = IconData(0x2191);
  static const arrowDown = IconData(0x2193);
  static const star = IconData(0x2605);
}

class Icon extends LeafRenderObjectWidget {
  Icon(
    this.icon, {
    this.size,
    this.color,
    this.style,
    this.hasDarkBackground,
    super.key,
  });

  final IconData icon;
  final num? size;
  final Color? color;
  final Style? style;

  /// Explicit ambient brightness override for adaptive colors.
  ///
  /// When null (the default), brightness resolves from the element
  /// chain at layout/paint time, falling back to dark when detached.
  /// Set this when rendering detached via [view] (no element tree)
  /// under a known light background.
  final bool? hasDarkBackground;

  bool get _resolvedHasDarkBackground => resolveHasDarkBackground(
    override: hasDarkBackground,
    element: elementOf(this),
  );

  @override
  RenderObject createRenderObject() {
    return RenderText(
      text: _render(hasDarkBackground: _resolvedHasDarkBackground),
      textBuilder: (dark) =>
          _render(hasDarkBackground: hasDarkBackground ?? dark),
    );
  }

  @override
  void updateRenderObject(RenderObject renderObject) {
    final rt = renderObject as RenderText;
    rt
      ..text = _render(hasDarkBackground: _resolvedHasDarkBackground)
      ..textBuilder = (dark) =>
          _render(hasDarkBackground: hasDarkBackground ?? dark);
  }

  @override
  Object view() => _render(hasDarkBackground: _resolvedHasDarkBackground);

  String _render({bool hasDarkBackground = true}) {
    final glyph = icon.glyph;
    final resolvedSize = resolveDimension(size);
    final resolvedStyle = _resolveIconStyle(hasDarkBackground);
    final content = resolvedStyle == null ? glyph : resolvedStyle.render(glyph);

    if (resolvedSize == null) return content;

    return constrainContent(content, width: resolvedSize, height: resolvedSize);
  }

  Style? _resolveIconStyle(bool hasDarkBackground) {
    if (style == null && color == null) return null;
    final resolved = (style ?? Style()).copy();
    if (color != null) {
      resolved.foreground(color!);
    }
    resolved.hasDarkBackground = hasDarkBackground;
    return resolved;
  }
}
