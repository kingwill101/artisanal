import 'package:artisanal/style.dart' show Color, DotChars, Layout, Style;
import 'package:artisanal/terminal.dart'
    show ProgramStatusPresentation, ProgramStatusStore;

import '_component_foundation.dart';
import 'spinner_indicator.dart';

/// A typed item that can be displayed in a [StatusLine].
///
/// Unlike a raw [Widget] list, [StatusItem] provides semantic types that
/// enable consistent rendering and automatic width calculation.
///
/// ```dart
/// StatusItem.text('[INSERT]')
/// StatusItem.keyHint('^C', 'Quit')
/// StatusItem.progress(50, 100)
/// StatusItem.spinner(frameIndex)
/// StatusItem.spacer()
/// ```
// ignore_for_file: use_null_aware_elements
sealed class StatusItem {
  const StatusItem._();

  /// Plain text item.
  const factory StatusItem.text(String text) = _TextStatusItem;

  /// A keyboard shortcut hint (e.g., "^C Quit").
  const factory StatusItem.keyHint(String key, String action) =
      _KeyHintStatusItem;

  /// A progress percentage display (e.g., "50%").
  const factory StatusItem.progress(int current, int total) =
      _ProgressStatusItem;

  /// A braille spinner that cycles through frames.
  const factory StatusItem.spinner(int frameIndex) = _SpinnerStatusItem;

  /// A self-animating spinner (via [SpinnerIndicator]); it respects
  /// reduced-motion policies and needs no host-driven frame index.
  factory StatusItem.animatedSpinner() => _WidgetStatusItem(
    SpinnerIndicator(
      frames: Spinners.miniDot.frames,
      interval: const Duration(milliseconds: 80),
    ),
  );

  /// A flexible spacer that expands to fill available space.
  const factory StatusItem.spacer() = _SpacerStatusItem;

  /// A custom widget item.
  factory StatusItem.widget(Widget widget) = _WidgetStatusItem;

  /// Whether this item is a spacer.
  bool get isSpacer => this is _SpacerStatusItem;

  /// Calculate the display width of this item in terminal cells.
  int get displayWidth => Style.visibleLength(renderToString());

  /// Render this item to a display string.
  String renderToString() => switch (this) {
    _TextStatusItem(:final text) => text,
    _KeyHintStatusItem(:final key, :final action) => '$key $action',
    _ProgressStatusItem(:final current, :final total) => _progressText(
      current,
      total,
    ),
    _SpinnerStatusItem(:final frameIndex) =>
      _spinnerFrames[frameIndex % _spinnerFrames.length],
    _SpacerStatusItem() => '',
    _WidgetStatusItem() => '',
  };

  static String _progressText(int current, int total) {
    if (total <= 0) return '0%';
    final pct = (current * 100) ~/ total;
    return '$pct%';
  }

  static final _spinnerFrames = Spinners.miniDot.frames;
}

class _TextStatusItem extends StatusItem {
  const _TextStatusItem(this.text) : super._();
  final String text;
}

class _KeyHintStatusItem extends StatusItem {
  const _KeyHintStatusItem(this.key, this.action) : super._();
  final String key;
  final String action;
}

class _ProgressStatusItem extends StatusItem {
  const _ProgressStatusItem(this.current, this.total) : super._();
  final int current;
  final int total;
}

class _SpinnerStatusItem extends StatusItem {
  const _SpinnerStatusItem(this.frameIndex) : super._();
  final int frameIndex;
}

class _SpacerStatusItem extends StatusItem {
  const _SpacerStatusItem() : super._();
}

class _WidgetStatusItem extends StatusItem {
  const _WidgetStatusItem(this.widget) : super._();
  final Widget widget;
}

/// A horizontal status bar with left, center, and right regions.
///
/// Each region accepts typed [StatusItem]s or raw [Widget]s. The center
/// region is automatically centered in the space between left and right.
/// Spacer items expand to fill available space within their region.
///
/// ```dart
/// StatusLine(
///   left: [StatusItem.text('[INSERT]')],
///   center: [StatusItem.text('file.rs')],
///   right: [
///     StatusItem.keyHint('^C', 'Quit'),
///     StatusItem.text('Ln 42, Col 10'),
///   ],
/// )
/// ```
class StatusLine extends StatelessWidget {
  StatusLine({
    this.left = const [],
    this.center = const [],
    this.right = const [],
    this.background,
    this.foreground,
    this.padding,
    this.separator,
    this.gap = 1,
    super.key,
  });

  /// Items aligned to the left edge.
  final List<StatusItem> left;

  /// Items centered between left and right regions.
  final List<StatusItem> center;

  /// Items aligned to the right edge.
  final List<StatusItem> right;

  /// Background color. Defaults to [Theme.surface].
  final Color? background;

  /// Default foreground color. Defaults to [Theme.onSurface].
  final Color? foreground;

  /// Padding inside the status line.
  final EdgeInsets? padding;

  /// Separator string between non-spacer items (e.g., " │ ").
  /// When null, items are separated by [gap] spaces.
  final String? separator;

  /// Gap between non-spacer items when no [separator] is set (default: 1).
  final int gap;

  /// Whether the status line has any content.
  bool get isEmpty => left.isEmpty && center.isEmpty && right.isEmpty;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final bg = background ?? theme.surface;
    final fg = foreground ?? theme.onSurface;
    final fgStyle = copyStyle(
      theme.bodySmall,
      hasDarkBackground: theme.hasDarkBackground,
    )..foreground(fg);

    return Container(
      padding:
          padding ?? const EdgeInsets.symmetric(horizontal: 1, vertical: 0),
      color: bg,
      child: LayoutBuilder(
        builder: (context, constraints) => _buildLayout(
          fgStyle,
          fg,
          constraints.maxWidth.isFinite
              ? constraints.maxWidth.toInt()
              : (1 << 30),
        ),
      ),
    );
  }

  bool get _allTextItems => [
    ...left,
    ...center,
    ...right,
  ].every((item) => item is! _WidgetStatusItem && !item.isSpacer);

  int _regionNaturalWidth(List<StatusItem> items) {
    var width = 0;
    var prevNonSpacer = false;
    for (final item in items) {
      if (item.isSpacer) {
        prevNonSpacer = false;
        continue;
      }
      if (prevNonSpacer) {
        width += separator != null ? Layout.visibleLength(separator!) : gap;
      }
      width += item.displayWidth;
      prevNonSpacer = true;
    }
    return width;
  }

  Widget _regionText(List<StatusItem> items, Style fgStyle, int maxWidth) {
    final sep = separator ?? ' ' * gap;
    final joined = items.map((i) => i.renderToString()).join(sep);
    return Text(
      Layout.truncate(joined, maxWidth > 0 ? maxWidth : 0),
      style: fgStyle,
      softWrap: false,
    );
  }

  Widget _buildLayout(Style fgStyle, Color fg, int availWidth) {
    if (_allTextItems && availWidth < (1 << 29)) {
      // Priority: left, then right, then center gets the remainder;
      // each region ellipsizes inside its allocation.
      final leftNatural = _regionNaturalWidth(left);
      final rightNatural = _regionNaturalWidth(right);
      final centerNatural = _regionNaturalWidth(center);
      // Spacer() cells (one per gap between present regions) come
      // out of the same budget before text allocations.
      final presentRegions =
          (left.isNotEmpty ? 1 : 0) +
          (center.isNotEmpty ? 1 : 0) +
          (right.isNotEmpty ? 1 : 0);
      final spacerCells = presentRegions > 0 ? presentRegions - 1 : 0;
      final textAvail = availWidth - spacerCells > 0
          ? availWidth - spacerCells
          : 0;
      final total = leftNatural + centerNatural + rightNatural;
      if (total > textAvail) {
        final leftAlloc = leftNatural < textAvail ? leftNatural : textAvail;
        final rightAlloc = rightNatural < textAvail - leftAlloc
            ? rightNatural
            : textAvail - leftAlloc;
        final centerAlloc = textAvail - leftAlloc - rightAlloc;
        return Row(
          gap: 0,
          children: [
            if (left.isNotEmpty)
              SizedBox(
                width: leftAlloc.toDouble(),
                child: _regionText(left, fgStyle, leftAlloc),
              ),
            if (left.isNotEmpty && (center.isNotEmpty || right.isNotEmpty))
              Spacer(),
            if (center.isNotEmpty)
              SizedBox(
                width: centerAlloc.toDouble(),
                child: _regionText(center, fgStyle, centerAlloc),
              ),
            if (center.isNotEmpty && right.isNotEmpty) Spacer(),
            if (right.isNotEmpty)
              SizedBox(
                width: rightAlloc.toDouble(),
                child: _regionText(right, fgStyle, rightAlloc),
              ),
          ],
        );
      }
    }
    final leftWidget = _buildRegion(left, fgStyle, fg);
    final rightWidget = _buildRegion(right, fgStyle, fg);
    final centerWidget = _buildRegion(center, fgStyle, fg);

    if (center.isEmpty) {
      return Row(
        gap: 0,
        children: [
          if (leftWidget != null) leftWidget,
          Spacer(),
          if (rightWidget != null) rightWidget,
        ],
      );
    }

    return Row(
      gap: 0,
      children: [
        if (leftWidget != null) leftWidget,
        Spacer(),
        if (centerWidget != null) centerWidget,
        Spacer(),
        if (rightWidget != null) rightWidget,
      ],
    );
  }

  Widget? _buildRegion(List<StatusItem> items, Style fgStyle, Color fg) {
    if (items.isEmpty) return null;

    final children = <Widget>[];
    var prevNonSpacer = false;

    for (final item in items) {
      if (item.isSpacer) {
        children.add(Spacer());
        prevNonSpacer = false;
        continue;
      }

      if (prevNonSpacer) {
        if (separator != null) {
          children.add(Text(separator!, style: fgStyle));
        } else if (gap > 0) {
          children.add(Text(' ' * gap));
        }
      }

      if (item is _WidgetStatusItem) {
        children.add(item.widget);
      } else {
        children.add(Text(item.renderToString(), style: fgStyle));
      }
      prevNonSpacer = true;
    }

    if (children.isEmpty) return null;
    return Row(gap: 0, children: children);
  }
}

/// Compact status-bar summary of OSC 7501 program status records.
///
/// Pass either a [store] (recomputed on rebuild) or a prebuilt
/// [presentation]. The bar shows the effective state, primary record label,
/// progress, and message; it renders nothing when no records exist. In narrow
/// panes the state and whole percentage take priority over the label and message.
class ProgramStatusBar extends StatelessWidget {
  ProgramStatusBar({
    this.store,
    this.presentation,
    this.background,
    this.foreground,
    this.padding,
    super.key,
  }) : assert(
         (store != null) != (presentation != null),
         'Provide exactly one of store or presentation.',
       );

  /// Store inspected during build when [presentation] is omitted.
  final ProgramStatusStore? store;

  /// Precomputed presentation snapshot.
  final ProgramStatusPresentation? presentation;

  /// Background color override.
  final Color? background;

  /// Foreground color override.
  final Color? foreground;

  /// Padding override.
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) {
    final current = presentation ?? ProgramStatusPresentation.fromStore(store!);
    if (current.isEmpty) return SizedBox.shrink();
    final insets = padding ?? const EdgeInsets.symmetric(horizontal: 1);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width =
            constraints.maxWidth -
            roundClamp(insets.left) -
            roundClamp(insets.right);
        return StatusLine(
          left: [StatusItem.text(_summary(current, width))],
          background: background,
          foreground: foreground,
          padding: insets,
        );
      },
    );
  }

  static String _summary(ProgramStatusPresentation presentation, double width) {
    if (width < 1) return '';
    const separator = ' ${DotChars.middle} ';
    final primary = presentation.primary!;
    final state = primary.state.name;
    final progress = primary.progress == null ? null : '${primary.progress}%';

    // Reserve the state and the complete percentage before spending cells
    // on optional text. Never clip a count or a percentage mid-number.
    var remaining =
        width - Layout.visibleLength([state, ?progress].join(separator));
    if (remaining < 0) {
      final compact = [state, ?progress].join(' ');
      return Layout.visibleLength(compact) <= width
          ? compact
          : Layout.truncate(state, width.floor());
    }

    final parts = [state];
    void addDetail(String? value, {bool truncate = true}) {
      if (value == null || value.isEmpty) return;
      final available = remaining - Layout.visibleLength(separator);
      final cells = Layout.visibleLength(value);
      if (cells <= available) {
        parts.add(value);
        remaining = available - cells;
      } else if (truncate && available >= 2) {
        parts.add(Layout.stripAnsi(Layout.truncate(value, available.floor())));
        remaining = 0;
      }
    }

    addDetail(primary.title ?? primary.effectiveApp ?? primary.id);
    if (progress != null) parts.add(progress);
    if (presentation.recordCount > 1) {
      addDetail('+${presentation.recordCount - 1}', truncate: false);
    }
    addDetail(primary.msg);
    return parts.join(separator);
  }
}
