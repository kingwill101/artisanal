import 'package:artisanal/runtime.dart' show Cmd;
import 'package:artisanal/style.dart';

import '../animation/animations.dart' show AnimationController, AnimationMixin;

import 'package:artisanal_widgets/src/widgets/core/widget.dart';

import '../core/framework.dart';

import 'package:artisanal_widgets/src/widgets/layout/_layout_core.dart';
import 'package:artisanal_widgets/src/widgets/theme/theme.dart';

import '../theme/theme_scope.dart';

import 'package:artisanal_widgets/src/widgets/components/component_style.dart';

/// Status of a single step in a [StepIndicator].
enum StepStatus {
  /// Step has not been started.
  pending,

  /// Step is currently active/in-progress.
  active,

  /// Step has been completed successfully.
  completed,

  /// Step encountered an error.
  error,

  /// Step was skipped.
  skipped,
}

/// A single step in a [StepIndicator].
class StepItem {
  const StepItem({
    required this.label,
    this.status = StepStatus.pending,
    this.description,
  });

  /// The step label.
  final String label;

  /// Current status of the step.
  final StepStatus status;

  /// Optional longer description.
  final String? description;

  /// Creates a [StepItem] from a map structure.
  ///
  /// Expected format:
  /// ```json
  /// {"label": "Install", "status": "completed", "description": "..."}
  /// ```
  factory StepItem.fromMap(Map<String, dynamic> map) {
    final statusStr = (map['status'] as String?) ?? 'pending';
    final status = switch (statusStr) {
      'active' => StepStatus.active,
      'completed' => StepStatus.completed,
      'error' => StepStatus.error,
      'skipped' => StepStatus.skipped,
      _ => StepStatus.pending,
    };
    return StepItem(
      label: (map['label'] ?? '') as String,
      status: status,
      description: map['description'] as String?,
    );
  }
}

/// A step-by-step progress indicator widget.
///
/// Renders steps vertically with status icons and connecting lines. While
/// any step is active, its label pulses (bold on the upper half of each
/// cycle); the pulse freezes under reduced motion (animations disabled).
///
/// ```dart
/// StepIndicator(
///   steps: [
///     StepItem(label: 'Install', status: StepStatus.completed),
///     StepItem(label: 'Configure', status: StepStatus.active),
///     StepItem(label: 'Deploy', status: StepStatus.pending),
///   ],
/// )
/// ```
class StepIndicator extends StatefulWidget {
  StepIndicator({required this.steps, this.current, super.key});

  /// The steps to display.
  final List<StepItem> steps;

  /// Index of the current active step (overrides individual step status).
  final int? current;

  @override
  State createState() => _StepIndicatorState();
}

class _StepIndicatorState extends State<StepIndicator> with AnimationMixin {
  static const _pulsePeriod = Duration(milliseconds: 600);

  late final AnimationController _pulse;

  static bool _hasActive(List<StepItem> steps, int? current) {
    if (current != null) return current >= 0 && current < steps.length;
    return steps.any((step) => step.status == StepStatus.active);
  }

  bool get _hasActiveStep => _hasActive(widget.steps, widget.current);

  // Reduced motion suspends the repeat at its low value; keep the active
  // label bold (its pre-pulse emphasis) rather than freezing it at normal.
  bool get _pulseBold => _pulse.disableAnimations || _pulse.value >= 0.5;

  @override
  void initState() {
    super.initState();
    _pulse = createAnimationController(duration: _pulsePeriod);
    _pulse.addListener(() {
      if (mounted) setState(() {});
    });
  }

  Cmd? _startPulse() => _pulse.repeat(reverse: true, period: _pulsePeriod);

  @override
  Cmd? handleInit() => _hasActiveStep ? _startPulse() : null;

  @override
  Cmd? didUpdateWidget(covariant StepIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    final wasActive = _hasActive(oldWidget.steps, oldWidget.current);
    if (!_hasActiveStep) {
      if (wasActive) _pulse.stop();
      return null;
    }
    return wasActive ? null : _startPulse();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final children = <Widget>[];

    for (var i = 0; i < widget.steps.length; i++) {
      final step = widget.steps[i];
      final effectiveStatus = _resolveStatus(step, i);
      final (icon, iconColor) = _iconForStatus(effectiveStatus, theme);

      final iconStyle = copyStyle(
        Style(),
        hasDarkBackground: theme.hasDarkBackground,
      )..foreground(iconColor);
      final labelStyle =
          copyStyle(
            theme.bodyMedium,
            hasDarkBackground: theme.hasDarkBackground,
          )..foreground(
            effectiveStatus == StepStatus.active
                ? theme.onSurface
                : (effectiveStatus == StepStatus.completed
                      ? theme.success
                      : theme.muted),
          );

      if (effectiveStatus == StepStatus.active) {
        if (_pulseBold) labelStyle.bold();
      } else if (effectiveStatus == StepStatus.skipped) {
        labelStyle.dim();
      }

      final stepRow = Row(
        gap: 1,
        children: [
          Text(icon, style: iconStyle),
          Expanded(child: Text(step.label, style: labelStyle)),
        ],
      );

      children.add(stepRow);

      if (step.description != null && step.description!.isNotEmpty) {
        final descStyle = copyStyle(
          theme.bodySmall,
          hasDarkBackground: theme.hasDarkBackground,
        )..foreground(theme.muted);
        children.add(
          Row(
            gap: 0,
            children: [
              Text('  ', style: descStyle),
              Expanded(child: Text(step.description!, style: descStyle)),
            ],
          ),
        );
      }

      // Add connector line between steps.
      if (i < widget.steps.length - 1) {
        final connectorColor = effectiveStatus == StepStatus.completed
            ? theme.success
            : theme.border;
        final connectorStyle = copyStyle(
          Style(),
          hasDarkBackground: theme.hasDarkBackground,
        )..foreground(connectorColor);
        children.add(
          Text(PanelBoxChars.single.vertical, style: connectorStyle),
        );
      }
    }

    return Column(gap: 0, children: children);
  }

  StepStatus _resolveStatus(StepItem step, int index) {
    final current = widget.current;
    if (current == null) return step.status;
    if (index < current) return StepStatus.completed;
    if (index == current) return StepStatus.active;
    return StepStatus.pending;
  }

  (String, Color) _iconForStatus(StepStatus status, Theme theme) {
    return switch (status) {
      StepStatus.pending => (Circles.empty, theme.muted),
      StepStatus.active => (Circles.filled, theme.primary),
      StepStatus.completed => (StatusChars.check, theme.success),
      StepStatus.error => (StatusChars.cross, theme.error),
      StepStatus.skipped => (StatusChars.skipped, theme.muted),
    };
  }
}
