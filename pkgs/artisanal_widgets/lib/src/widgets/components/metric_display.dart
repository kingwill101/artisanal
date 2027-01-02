import 'package:artisanal/layout.dart' show Layout;
import 'package:artisanal/style.dart'
    show Color, PanelBoxChars, Style, Triangles;

import '_component_foundation.dart';

/// Trend direction for a [MetricDisplay].
enum MetricTrend {
  /// Value is increasing (shown with ▲).
  up,

  /// Value is decreasing (shown with ▼).
  down,

  /// Value is stable (shown with ─).
  flat,
}

/// A single-value metric display widget.
///
/// Shows a label, value, optional unit, and optional trend indicator.
///
/// ```dart
/// MetricDisplay(
///   label: 'CPU Usage',
///   value: '42',
///   unit: '%',
///   trend: MetricTrend.up,
/// )
/// ```
class MetricDisplay extends StatelessWidget {
  MetricDisplay({
    required this.label,
    required this.value,
    this.unit,
    this.trend,
    this.labelStyle,
    this.valueStyle,
    this.trendColor,
    super.key,
  });

  /// The metric label (e.g., "CPU Usage").
  final String label;

  /// The metric value (e.g., "42").
  final String value;

  /// Optional unit suffix (e.g., "%", "ms", "MB").
  final String? unit;

  /// Optional trend direction.
  final MetricTrend? trend;

  /// Style for the label text. Defaults to muted theme text.
  final Style? labelStyle;

  /// Style for the value text. Defaults to bold theme text.
  final Style? valueStyle;

  /// Color for the trend indicator. Defaults to theme colors based on trend.
  final Color? trendColor;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final lStyle = copyStyle(
      labelStyle ?? theme.labelMedium,
      hasDarkBackground: theme.hasDarkBackground,
    )..foreground(theme.muted);
    final vStyle =
        copyStyle(
            valueStyle ?? theme.titleMedium,
            hasDarkBackground: theme.hasDarkBackground,
          )
          ..foreground(theme.onSurface)
          ..bold();

    final valueText = unit != null ? '$value$unit' : value;

    Widget? trendWidget;
    if (trend != null) {
      final (trendChar, defaultColor) = switch (trend!) {
        MetricTrend.up => (Triangles.up, theme.success),
        MetricTrend.down => (Triangles.down, theme.error),
        MetricTrend.flat => (PanelBoxChars.single.horizontal, theme.muted),
      };
      final tStyle = copyStyle(
        Style(),
        hasDarkBackground: theme.hasDarkBackground,
      )..foreground(trendColor ?? defaultColor);
      trendWidget = Text(trendChar, style: tStyle);
    }

    final labelWidget = Text(label, style: lStyle);
    final valueWidget = Text(valueText, style: vStyle);

    // Side-by-side when it fits; stacked (label over value) in narrow
    // panes instead of painting past the edge.
    return LayoutBuilder(
      builder: (context, constraints) {
        final available = constraints.maxWidth.isFinite
            ? constraints.maxWidth.round()
            : 1 << 20;
        final natural =
            Layout.visibleLength(label) +
            1 +
            Layout.visibleLength(valueText) +
            (trendWidget != null ? 2 : 0);
        if (natural <= available) {
          return Row(
            gap: 1,
            children: [labelWidget, valueWidget, ?trendWidget],
          );
        }
        return Column(
          gap: 0,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            labelWidget,
            Row(gap: 1, children: [valueWidget, ?trendWidget]),
          ],
        );
      },
    );
  }
}
