import 'package:artisanal/runtime.dart';

import '_component_foundation.dart';

import 'package:artisanal/style.dart' show Color, Style;

/// An animated spinner indicator for loading states.
///
/// The [SpinnerIndicator] cycles through [frames] at the specified [interval].
/// Set [active] to false to pause the animation. Customize the appearance with
/// [color] and [textStyle].
///
/// Example:
/// ```dart
/// SpinnerIndicator(
///   frames: ['⠋', '⠙', '⠹', '⠸', '⠼', '⠴', '⠦', '⠧'],
///   interval: Duration(milliseconds: 100),
/// )
/// ```
class SpinnerIndicator extends StatefulWidget {
  SpinnerIndicator({
    List<String>? frames,
    this.interval = const Duration(milliseconds: 120),
    this.active = true,
    this.color,
    this.textStyle,
    this.startIndex = 0,
    super.key,
    // Not an initializing formal: the default is Spinners.line.frames,
    // which const-eval cannot reach through a property access.
    // ignore: prefer_initializing_formals
  }) : _frames = frames;

  final List<String>? _frames;

  /// Frames to cycle through (defaults to [Spinners.line] frames).
  List<String> get frames => _frames ?? Spinners.line.frames;
  final Duration interval;
  final bool active;
  final Color? color;
  final Style? textStyle;
  final int startIndex;

  @override
  State createState() => _SpinnerIndicatorState();
}

class _SpinnerIndicatorState extends State<SpinnerIndicator>
    with AnimationMixin {
  late final AnimationController _controller;
  int _index = 0;
  bool _restarting = false;

  @override
  void initState() {
    super.initState();
    _index = _initialIndex(widget);
    _controller = createAnimationController(duration: widget.interval);
    _controller.addListener(_onSegmentComplete);
  }

  /// Advances one frame per completed [AnimationController.animateTo]
  /// segment of length [SpinnerIndicator.interval]. Segmented cycling
  /// (rather than a sawtooth repeat) keeps the frame cadence exact.
  void _onSegmentComplete() {
    if (!mounted || _restarting || widget.frames.isEmpty) return;
    if (_controller.disableAnimations) return;
    if (_controller.status != AnimationStatus.completed) return;
    _restarting = true;
    _index = (_index + 1) % widget.frames.length;
    setState(() {});
    _controller.reset();
    final cmd = _controller.animateTo(1.0, duration: widget.interval);
    _restarting = false;
    schedule(cmd);
  }

  Cmd _startSegment() => _controller.animateTo(1.0, duration: widget.interval);

  /// Motion toggled off mid-segment snaps the controller to completion and
  /// the value listener bails on `disableAnimations`, so nothing restarts
  /// the chain when motion returns. Resume the next segment here (the
  /// mixin's `super` call applies the motion policy first).
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_controller.disableAnimations &&
        widget.active &&
        widget.frames.isNotEmpty &&
        !_controller.isAnimating) {
      schedule(_startSegment());
    }
  }

  @override
  Cmd? handleInit() =>
      widget.active && widget.frames.isNotEmpty ? _startSegment() : null;

  @override
  Cmd? didUpdateWidget(covariant SpinnerIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.frames.isNotEmpty) {
      _index %= widget.frames.length;
    } else {
      _index = 0;
    }
    Cmd? cmd;
    final restarted =
        widget.startIndex != oldWidget.startIndex ||
        widget.interval != oldWidget.interval ||
        widget.frames.length != oldWidget.frames.length;
    if (restarted) {
      _index = _initialIndex(widget);
      _controller.reset();
    }
    if (!widget.active) {
      _controller.stop();
    } else if (restarted || !oldWidget.active) {
      cmd = _startSegment();
    }
    return cmd;
  }

  int _initialIndex(SpinnerIndicator widget) =>
      widget.frames.isEmpty ? 0 : widget.startIndex % widget.frames.length;

  @override
  Widget build(BuildContext context) {
    if (widget.frames.isEmpty) return SizedBox.shrink();
    final theme = ThemeScope.of(context);
    final style = copyStyle(
      widget.textStyle ?? theme.bodyMedium,
      hasDarkBackground: theme.hasDarkBackground,
    )..foreground(widget.color ?? theme.primary);
    return Text(widget.frames[_index % widget.frames.length], style: style);
  }
}
