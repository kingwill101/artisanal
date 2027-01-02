import 'dart:math' as math;

import '../core/element.dart' show elementOf;
import '../rendering/rendering.dart';

import 'package:artisanal/style.dart';

import 'enums.dart';
import 'text.dart';

/// A widget that displays styled text using a [TextSpan] tree.
///
/// This is the lower-level API for styled text. For simple strings use [Text];
/// for rich styled text you can also use `Text.rich(TextSpan(...))`. This
/// class provides a named, standalone widget for Flutter API parity.
///
/// ```dart
/// RichText(
///   text: TextSpan(
///     text: 'Hello ',
///     style: Style()..bold(true),
///     children: [
///       TextSpan(text: 'world', style: Style()..foreground(Colors.red)),
///     ],
///   ),
/// )
/// ```
class RichText extends LeafRenderObjectWidget {
  RichText({
    required this.text,
    super.key,
    this.textAlign = TextAlign.left,
    this.softWrap = true,
    this.overflow = TextOverflow.clip,
    this.maxWidth,
    this.hasDarkBackground,
  });

  /// The styled text span tree to render.
  final TextSpan text;

  /// How the text should be aligned horizontally.
  final TextAlign textAlign;

  /// Whether the text should break at soft line breaks.
  final bool softWrap;

  /// How visual overflow should be handled.
  final TextOverflow overflow;

  /// Maximum width in columns for text truncation.
  ///
  /// When [overflow] is [TextOverflow.ellipsis], text lines wider than
  /// [maxWidth] are truncated with an ellipsis. Without this, ellipsis
  /// overflow has no effect because there is no width constraint to
  /// truncate against.
  final int? maxWidth;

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
    return buildCachedView<String>(() {
      var content = renderSpan(
        text,
        null,
        hasDarkBackground: hasDarkBackground,
      );

      if (softWrap) {
        final wrapWidth = Layout.getWidth(content);
        content = Layout.wrapLines(content, wrapWidth);
      }

      if (overflow == TextOverflow.ellipsis && maxWidth != null) {
        content = Layout.truncateLines(content, maxWidth!, ellipsis: '...');
      }

      final lines = content.split('\n');
      final renderedWidth = lines.isEmpty
          ? 0
          : lines.map(Layout.visibleLength).reduce(math.max);

      final aligned = switch (textAlign) {
        TextAlign.left => lines,
        TextAlign.center => Layout.alignLines(
          lines,
          renderedWidth,
          HorizontalAlign.center,
        ),
        TextAlign.right => Layout.alignLines(
          lines,
          renderedWidth,
          HorizontalAlign.right,
        ),
        TextAlign.justify => lines,
      };

      return aligned.join('\n');
    }, _cacheKey(hasDarkBackground));
  }

  Object _cacheKey(bool hasDarkBackground) =>
      (text, textAlign, softWrap, overflow, maxWidth, hasDarkBackground);
}
