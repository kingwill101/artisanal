import 'dart:math' as math;

import '_component_foundation.dart';
import 'spinner_indicator.dart';

import 'package:artisanal/runtime.dart' show Cmd;

import 'package:artisanal/style.dart'
    show BlockShades, BrailleChars, Circles, Color, Layout, Style;

/// Predefined fill/track character sets for [ProgressIndicator].
enum ProgressStyle {
  /// Hash fill, dash track: `[####----]`
  classic,

  /// Block fill, light shade track: `[████░░░░]`
  block,

  /// Arrow fill, dash track: `[>>>>----]`
  arrow,

  /// Dot fill, space track: `[●●●●○○○○]`
  dot,

  /// Braille-style thin bar: `[⣿⣿⣿⣀⣀⣀]`
  braille,
}

/// Where to display the percentage label relative to the bar.
enum ProgressLabelPosition {
  /// Label appears to the right of the bar.
  right,

  /// Label appears to the left of the bar.
  left,

  /// Label appears centered inside the bar.
  inside,
}

class ProgressIndicator extends StatelessWidget {
  ProgressIndicator({
    required this.value,
    this.width = 20,
    this.fillChar,
    this.trackChar,
    this.color,
    this.trackColor,
    this.showLabel = false,
    this.label,
    this.labelStyle,
    this.progressStyle = ProgressStyle.classic,
    this.labelPosition = ProgressLabelPosition.right,
    this.borderLeft = '[',
    this.borderRight = ']',
    this.showBorder = true,
    this.borderColor,
    this.labelFormat,
    super.key,
  });

  /// Progress value between 0.0 and 1.0.
  final double value;

  /// Width of the progress bar in columns (excluding borders and label).
  final int width;

  /// Custom fill character. Overrides [progressStyle].
  final String? fillChar;

  /// Custom track (unfilled) character. Overrides [progressStyle].
  final String? trackChar;

  /// Fill color. Defaults to theme primary.
  final Color? color;

  /// Track color. Defaults to theme border.
  final Color? trackColor;

  /// Whether to show a percentage label.
  final bool showLabel;

  /// Custom label text. When null and [showLabel] is true, shows percentage.
  final String? label;

  /// Style for the label text.
  final Style? labelStyle;

  /// Predefined fill/track character set.
  final ProgressStyle progressStyle;

  /// Where to display the label relative to the bar.
  final ProgressLabelPosition labelPosition;

  /// Left border character. Set to empty string to remove.
  final String borderLeft;

  /// Right border character. Set to empty string to remove.
  final String borderRight;

  /// Whether to show border characters around the bar.
  final bool showBorder;

  /// Border character color. Defaults to theme muted.
  final Color? borderColor;

  /// Custom label format function. Receives the clamped value (0.0–1.0).
  /// When provided, overrides [label] and the default percentage display.
  final String Function(double value)? labelFormat;

  (String, String) _resolveChars() {
    if (fillChar != null || trackChar != null) {
      return (fillChar ?? '#', trackChar ?? '-');
    }
    return switch (progressStyle) {
      ProgressStyle.classic => ('#', '-'),
      ProgressStyle.block => (BlockShades.full, BlockShades.light),
      ProgressStyle.arrow => ('>', '-'),
      ProgressStyle.dot => (Circles.filled, Circles.empty),
      ProgressStyle.braille => (BrailleChars.full, BrailleChars.topRow),
    };
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => _buildWithWidth(
        context,
        constraints.maxWidth.isFinite
            ? constraints.maxWidth.toInt()
            : (MediaQuery.maybeOf(context)?.size.width.toInt() ?? (1 << 30)),
      ),
    );
  }

  Widget _buildWithWidth(BuildContext context, int availWidth) {
    final theme = ThemeScope.of(context);
    final clamped = value.clamp(0.0, 1.0);
    final (fill, track) = _resolveChars();
    // Resolve label/borders first so the bar can shrink to fit the
    // available width instead of painting past it.
    final needsLabelEarly = showLabel || label != null || labelFormat != null;
    final labelTextEarly = needsLabelEarly
        ? (labelFormat != null
              ? labelFormat!(clamped)
              : label ?? '${(clamped * 100).round()}%')
        : null;
    final borderW = showBorder
        ? Layout.visibleLength(borderLeft) + Layout.visibleLength(borderRight)
        : 0;
    final labelW = labelTextEarly == null
        ? 0
        : Layout.visibleLength(labelTextEarly) + 1;
    final cells = math
        .max(0, math.min(width, availWidth - borderW - labelW))
        .toInt();
    final filledCount = (clamped * cells).round().clamp(0, cells);
    final fillStr = fill * filledCount;
    final trackStr = track * (cells - filledCount);

    final fillStyle = copyStyle(
      Style(),
      hasDarkBackground: theme.hasDarkBackground,
    )..foreground(color ?? theme.primary);
    final trackStyle = copyStyle(
      Style(),
      hasDarkBackground: theme.hasDarkBackground,
    )..foreground(trackColor ?? theme.border);

    final barContent =
        '${fillStyle.render(fillStr)}${trackStyle.render(trackStr)}';

    // Build border-wrapped bar.
    String bar;
    if (showBorder && (borderLeft.isNotEmpty || borderRight.isNotEmpty)) {
      final bStyle = copyStyle(
        Style(),
        hasDarkBackground: theme.hasDarkBackground,
      )..foreground(borderColor ?? theme.muted);
      final left = borderLeft.isNotEmpty ? bStyle.render(borderLeft) : '';
      final right = borderRight.isNotEmpty ? bStyle.render(borderRight) : '';
      bar = '$left$barContent$right';
    } else {
      bar = barContent;
    }

    // Resolve label text.
    final bool needsLabel = needsLabelEarly;
    if (!needsLabel) {
      return Text(bar, softWrap: false);
    }

    final labelText = labelTextEarly!;
    final resolvedLabelStyle = copyStyle(
      labelStyle ?? theme.labelSmall,
      hasDarkBackground: theme.hasDarkBackground,
    )..foreground(theme.muted);

    if (labelPosition == ProgressLabelPosition.inside) {
      // Overlay label centered inside the bar. For simplicity, render
      // the bar then show the label as a separate right-aligned piece.
      // In terminal mode, we just append — true overlay would need canvas.
      return Row(
        gap: 0,
        children: [Text(bar), Text(' ${resolvedLabelStyle.render(labelText)}')],
      );
    }

    final labelWidget = Text(labelText, style: resolvedLabelStyle);
    if (labelPosition == ProgressLabelPosition.left) {
      return Row(gap: 1, children: [labelWidget, Text(bar)]);
    }
    // Default: right
    return Row(gap: 1, children: [Text(bar), labelWidget]);
  }
}

/// Flutter-style linear progress indicator.
///
/// When [value] is non-null, renders a determinate bar.
/// When [value] is null, animates an indeterminate segment.
class LinearProgressIndicator extends StatefulWidget {
  LinearProgressIndicator({
    this.value,
    this.width = 20,
    this.color,
    this.backgroundColor,
    this.interval = const Duration(milliseconds: 90),
    this.indeterminateChunkSize = 4,
    super.key,
  });

  final double? value;
  final int width;
  final Color? color;
  final Color? backgroundColor;
  final Duration interval;
  final int indeterminateChunkSize;

  @override
  State createState() => _LinearProgressIndicatorState();
}

class _LinearProgressIndicatorState extends State<LinearProgressIndicator>
    with AnimationMixin {
  late AnimationController _controller;

  bool get _isIndeterminate => widget.value == null && widget.width > 0;

  Duration get _cycleDuration {
    final width = math.max(1, widget.width);
    return widget.interval * width;
  }

  @override
  void initState() {
    super.initState();
    _controller = createAnimationController(
      duration: _cycleDuration,
      value: 0.0,
    );
    _controller.addListener(() => setState(() {}));
  }

  @override
  Cmd? handleInit() {
    if (!_isIndeterminate) return null;
    return _startIndeterminateAnimation();
  }

  @override
  Cmd? didUpdateWidget(covariant LinearProgressIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    final wasIndeterminate = oldWidget.value == null && oldWidget.width > 0;
    if (_isIndeterminate) {
      final needsRestart =
          !wasIndeterminate ||
          oldWidget.width != widget.width ||
          oldWidget.interval != widget.interval;
      if (needsRestart) {
        return _startIndeterminateAnimation();
      }
    } else if (wasIndeterminate) {
      _controller.stop();
      _controller.reset();
    }
    return null;
  }

  Cmd? _startIndeterminateAnimation() {
    return _controller.repeat(period: _cycleDuration);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.value != null) {
      return ProgressIndicator(
        value: widget.value!,
        width: widget.width,
        color: widget.color,
        trackColor: widget.backgroundColor,
        progressStyle: ProgressStyle.block,
        showBorder: false,
      );
    }

    final theme = ThemeScope.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final avail = constraints.maxWidth.isFinite
            ? constraints.maxWidth.toInt()
            : (MediaQuery.maybeOf(context)?.size.width.toInt() ?? (1 << 30));
        final width = math.max(1, math.min(widget.width, avail));
        return _buildIndeterminate(width, theme);
      },
    );
  }

  Widget _buildIndeterminate(int width, Theme theme) {
    final chunk = widget.indeterminateChunkSize.clamp(1, width);
    final fill = copyStyle(Style(), hasDarkBackground: theme.hasDarkBackground)
      ..foreground(widget.color ?? theme.primary);
    final track = copyStyle(Style(), hasDarkBackground: theme.hasDarkBackground)
      ..foreground(widget.backgroundColor ?? theme.border);

    final activeCells = List<bool>.filled(width, false);
    final offset = (_controller.value * width).floor() % width;
    for (var i = 0; i < chunk; i++) {
      activeCells[(offset + i) % width] = true;
    }

    final buffer = StringBuffer();
    for (var i = 0; i < width; i++) {
      buffer.write(
        activeCells[i]
            ? fill.render(BlockShades.full)
            : track.render(BlockShades.light),
      );
    }

    return Text(buffer.toString());
  }
}

/// Flutter-style circular progress indicator.
///
/// When [value] is non-null, renders a determinate glyph.
/// When [value] is null, renders an animated spinner.
class CircularProgressIndicator extends StatelessWidget {
  CircularProgressIndicator({
    this.value,
    this.color,
    this.interval = const Duration(milliseconds: 90),
    this.active = true,
    super.key,
  });

  final double? value;
  final Color? color;
  final Duration interval;
  final bool active;

  static final _spinnerFrames = Spinners.arc.frames;
  static const List<String> _determinateGlyphs = [
    Circles.empty,
    Circles.fill25,
    Circles.fill50,
    Circles.fill75,
    Circles.filled,
  ];

  @override
  Widget build(BuildContext context) {
    if (value == null) {
      return SpinnerIndicator(
        frames: _spinnerFrames,
        interval: interval,
        active: active,
        color: color,
      );
    }

    final theme = ThemeScope.of(context);
    final clamped = value!.clamp(0.0, 1.0);
    final index = (clamped * (_determinateGlyphs.length - 1)).round();
    final style = copyStyle(Style(), hasDarkBackground: theme.hasDarkBackground)
      ..foreground(color ?? theme.primary);
    return Text(_determinateGlyphs[index], style: style);
  }
}
