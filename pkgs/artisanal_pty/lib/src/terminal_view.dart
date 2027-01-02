import 'package:artisanal/runtime.dart' as runtime;
import 'package:artisanal_widgets/widgets.dart';

import 'input_encoder.dart';
import 'virtual_terminal.dart';

/// Displays a [VirtualTerminal] and forwards focused keyboard input.
class TerminalView extends StatefulWidget {
  TerminalView({
    required this.terminal,
    this.onInput,
    this.focusController,
    this.focusId,
    this.autofocus = true,
    super.key,
  });

  final VirtualTerminal terminal;
  final void Function(String data)? onInput;
  final FocusController? focusController;
  final String? focusId;
  final bool autofocus;

  @override
  State<TerminalView> createState() => _TerminalViewState();
}

class _TerminalViewState extends State<TerminalView> {
  late _TerminalScrollController _scrollController = _TerminalScrollController(
    widget.terminal,
  );
  bool _disableAnimations = false;

  @override
  void initState() {
    super.initState();
    widget.terminal.addListener(_changed);
    _disableAnimations = MediaQuery.disableAnimationsOf(context);
    _scrollController.disableAnimations = _disableAnimations;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _disableAnimations = MediaQuery.disableAnimationsOf(context);
    _scrollController.disableAnimations = _disableAnimations;
  }

  @override
  runtime.Cmd? didUpdateWidget(covariant TerminalView oldWidget) {
    if (!identical(oldWidget.terminal, widget.terminal)) {
      oldWidget.terminal.removeListener(_changed);
      widget.terminal.addListener(_changed);
      _scrollController = _TerminalScrollController(widget.terminal)
        ..disableAnimations = _disableAnimations;
    }
    return super.didUpdateWidget(oldWidget);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.terminal.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final terminalText = Text(widget.terminal.render(showCursor: true));
    final content =
        widget.terminal.width <= 1 ||
            widget.terminal.scrollbackLength == 0 ||
            widget.terminal.mouseTracking != TerminalMouseTracking.none
        ? terminalText
        : Scrollbar(
            controller: _scrollController,
            overlay: true,
            enableHover: true,
            mouseWheelDelta: 3,
            child: terminalText,
          );
    return Focusable(
      controller: widget.focusController,
      focusId: widget.focusId,
      autofocus: widget.autofocus,
      onKey: (message) {
        final data = TerminalInputEncoder.encode(
          message.key,
          applicationCursorKeys: widget.terminal.applicationCursorKeys,
          keyboardEnhancementFlags: widget.terminal.keyboardEnhancementFlags,
        );
        if (data.isEmpty) return null;
        widget.onInput?.call(data);
        return runtime.Cmd.none();
      },
      child: content,
    );
  }

  @override
  runtime.Cmd? handleUpdate(runtime.Msg msg) {
    if (msg is _TerminalAnimateTickMsg &&
        identical(msg.controller, _scrollController)) {
      return _scrollController.handleAnimateTick(msg);
    }
    if (msg case runtime.HitTestMouseMsg(
      :final event,
      :final localX,
      :final localY,
    )) {
      final data = TerminalInputEncoder.encodeMouse(
        event,
        x: localX.floor(),
        y: localY.floor(),
        tracking: widget.terminal.mouseTracking,
        sgrCoordinates: widget.terminal.sgrMouseCoordinates,
        urxvtCoordinates: widget.terminal.urxvtMouseCoordinates,
      );
      if (data.isEmpty) return null;
      final focusId = widget.focusId;
      if (focusId != null) widget.focusController?.requestFocus(focusId);
      widget.onInput?.call(data);
      return runtime.Cmd.none();
    }
    return null;
  }
}

/// Message delivered on each frame of a [_TerminalScrollController.animateTo]
/// animation.
final class _TerminalAnimateTickMsg extends runtime.Msg {
  const _TerminalAnimateTickMsg(
    this.controller,
    this.time, {
    required this.generation,
  });

  final _TerminalScrollController controller;
  final DateTime time;
  final int generation;
}

/// In-flight [_TerminalScrollController.animateTo] animation state.
final class _TerminalScrollAnimation {
  _TerminalScrollAnimation({
    required this.from,
    required this.to,
    required this.generation,
    required this.duration,
    required this.curve,
  });

  final int from;
  final int to;
  final int generation;
  final Duration duration;
  final Curve curve;
  DateTime? start;
}

final class _TerminalScrollController extends ScrollController {
  _TerminalScrollController(this.terminal);

  final VirtualTerminal terminal;

  /// When true, [animateTo] snaps instantly instead of animating.
  ///
  /// The host sets this from the ambient reduced-motion policy.
  bool disableAnimations = false;

  _TerminalScrollAnimation? _animation;
  int _animationGeneration = 0;

  @override
  int get offset => maxOffset - terminal.scrollOffset;

  @override
  int get viewportExtent => terminal.height;

  @override
  int get contentExtent => terminal.height + terminal.scrollbackLength;

  @override
  int get maxOffset => terminal.scrollbackLength;

  @override
  double get scrollPercent => maxOffset == 0 ? 0 : offset / maxOffset;

  @override
  bool jumpTo(int offset) {
    _cancelAnimation();
    return _jumpToInternal(offset);
  }

  bool _jumpToInternal(int offset) {
    if (terminal.mouseTracking != TerminalMouseTracking.none) return false;
    final target = offset.clamp(0, maxOffset);
    return terminal.scrollBy(maxOffset - target - terminal.scrollOffset);
  }

  @override
  bool scrollBy(int delta) => jumpTo(offset + delta);

  /// Animates the offset to [target], clamped to the scroll range.
  ///
  /// Returns the first tick [runtime.Cmd] to schedule, or null when the
  /// offset snaps immediately. A host must forward [_TerminalAnimateTickMsg]s
  /// to [handleAnimateTick] for the animation to advance.
  @override
  runtime.Cmd? animateTo(
    int target, {
    Duration duration = const Duration(milliseconds: 200),
    Curve curve = Curves.easeOut,
  }) {
    final clamped = target.clamp(0, maxOffset);
    if (disableAnimations || duration <= Duration.zero || clamped == offset) {
      jumpTo(clamped);
      return null;
    }
    final generation = ++_animationGeneration;
    _animation = _TerminalScrollAnimation(
      from: offset,
      to: clamped,
      generation: generation,
      duration: duration,
      curve: curve,
    );
    return _scheduleAnimateTick(generation);
  }

  /// Advances an in-flight [animateTo] animation for [msg].
  runtime.Cmd? handleAnimateTick(_TerminalAnimateTickMsg msg) {
    final animation = _animation;
    if (animation == null ||
        !identical(msg.controller, this) ||
        msg.generation != animation.generation) {
      return null;
    }
    final start = animation.start ??= msg.time;
    final progress = animation.duration == Duration.zero
        ? 1.0
        : (msg.time.difference(start).inMicroseconds /
                  animation.duration.inMicroseconds)
              .clamp(0.0, 1.0);
    final value = progress >= 1.0
        ? animation.to
        : (animation.from +
                  (animation.to - animation.from) *
                      animation.curve.transform(progress))
              .round();
    _jumpToInternal(value);
    if (progress < 1.0) return _scheduleAnimateTick(animation.generation);
    _animation = null;
    return null;
  }

  runtime.Cmd _scheduleAnimateTick(int generation) {
    return runtime.Cmd.tick(
      const Duration(milliseconds: 16),
      (time) => _TerminalAnimateTickMsg(this, time, generation: generation),
    );
  }

  void _cancelAnimation() {
    _animation = null;
    _animationGeneration++;
  }

  @override
  void addListener(void Function() listener) => terminal.addListener(listener);

  @override
  void removeListener(void Function() listener) =>
      terminal.removeListener(listener);
}
