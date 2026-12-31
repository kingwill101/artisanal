/// Minimal TEA slider bubble with bounded step/format mechanics.
///
/// {@category TUI}
/// {@category Components}
library;

import 'dart:math' as math;

import 'package:artisanal/style.dart';

import '../behaviors/behavior.dart';
import '../behaviors/model_behavior_context.dart';
import '../behaviors/range_behavior.dart';
import '../cmd.dart';
import '../component.dart';
import '../msg.dart';

/// Proposal emitted when a [SliderModel] value changes and no `onChanged`
/// callback was supplied.
final class SliderChangedMsg extends Msg {
  /// Creates a value-change proposal.
  const SliderChangedMsg(this.value);

  /// New snapped/clamped value.
  final double value;

  @override
  String toString() => 'SliderChangedMsg($value)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SliderChangedMsg && value == other.value;

  @override
  int get hashCode => value.hashCode;
}

/// Minimal TEA slider model.
///
/// Supports arrow keys, Home/End, PageUp/PageDown, and click-to-set over a
/// fixed [width] track. Values are clamped to [min]/[max] and snapped to
/// [step] when one is supplied; [format] renders the displayed value in
/// [view]. Disabled sliders ignore input and remain out of the focus order
/// (hosts skip them when building focus order).
///
/// Mechanics are delegated to `RangeBehavior`: bounded clamping/snapping,
/// effective arrow and page increments, formatting, point-to-value mapping,
/// and keyboard handling live in the shared behavior. This model keeps its
/// existing public surface and [SliderChangedMsg] proposal contract.
///
/// {@category TUI}
/// {@category Components}
class SliderModel extends ViewComponent {
  /// Creates a slider model.
  SliderModel({
    double value = 0,
    this.min = 0,
    this.max = 1,
    this.step,
    this.width = 24,
    this.label,
    this.format,
    this.enabled = true,
    this.onChanged,
    this.activeTrackChar = '=',
    this.inactiveTrackChar = '-',
    this.thumbChar = 'o',
    this.originX = 0,
    Style? activeStyle,
    Style? inactiveStyle,
    Style? thumbStyle,
  }) : assert(max >= min),
       assert(step == null || step > 0),
       assert(width > 0),
       assert(activeTrackChar.length == 1),
       assert(inactiveTrackChar.length == 1),
       assert(thumbChar.length == 1),
       activeStyle = activeStyle ?? Style(),
       inactiveStyle = inactiveStyle ?? Style(),
       thumbStyle = thumbStyle ?? Style() {
    final callback = onChanged;
    _range = RangeBehavior(
      value: value,
      min: min,
      max: max,
      step: step,
      format: format,
      enabled: enabled,
      // Inline layout stays model-owned; the callback only supplies the track
      // extent to the shared range mechanics.
      trackExtent: () => width,
      onChanged: callback == null
          ? null
          : (next) {
              _pendingCommand = callback(next);
            },
    );
  }

  /// Lower bound.
  final double min;

  /// Upper bound.
  final double max;

  /// Optional discrete step; when omitted keyboard movement uses one track
  /// cell while click values remain continuous.
  final double? step;

  /// Track width in cells.
  final int width;

  /// Optional static label rendered before the track.
  final String? label;

  /// Optional value formatter used in [view].
  final String Function(double value)? format;

  /// Whether input changes the value.
  final bool enabled;

  /// Called when the value changes; return a [Cmd] to run with the update.
  ///
  /// When `null`, changes are emitted as [SliderChangedMsg] commands instead.
  final Cmd? Function(double value)? onChanged;

  /// Character for the active portion of the track.
  final String activeTrackChar;

  /// Character for the inactive portion of the track.
  final String inactiveTrackChar;

  /// Character for the thumb.
  final String thumbChar;

  /// Horizontal origin used to translate `MouseMsg.x` into local track cells.
  int originX;

  /// Style for the active portion of the track.
  final Style activeStyle;

  /// Style for the inactive portion of the track.
  final Style inactiveStyle;

  /// Style for the thumb.
  final Style thumbStyle;

  late final RangeBehavior _range;

  /// Cmd returned by [onChanged] during a behavior proposal. RangeBehavior
  /// reports proposals through a void callback, so the model captures the
  /// callback's command here while dispatching.
  Cmd? _pendingCommand;

  /// Current snapped/clamped value.
  double get value => _range.value;

  /// Whether the slider accepts input.
  bool get isEnabled => _range.isEnabled;

  /// Keyboard movement distance.
  double get effectiveStep => _range.effectiveStep;

  /// Clamps [value] into `[min, max]`.
  double clampValue(double value) => _range.clampValue(value);

  /// Clamps and snaps [value] to the [step] grid from [min].
  double snapValue(double value) => _range.snapValue(value);

  /// Thumb cell index for [value] across the track width.
  int thumbIndex() => _range.indexForValue(_range.value);

  /// Value corresponding to track cell [localX] (0..width-1).
  double valueForLocalX(int localX) => _range.valueForLocalX(localX);

  Cmd? _emitValue(double next) {
    if (!isEnabled) return null;
    _pendingCommand = null;
    // RangeBehavior owns snapping, clamping, and proposal/no-op detection;
    // this model retains its SliderChangedMsg and callback-Cmd contract.
    final proposal = _range.proposeValue(next);
    if (proposal == null) return null;
    if (onChanged == null) {
      return Cmd.message(SliderChangedMsg(proposal.value));
    }
    final cmd = _pendingCommand;
    _pendingCommand = null;
    return cmd;
  }

  /// Sets the value to the snapped/clamped [next].
  Cmd? setValue(double next) => _emitValue(next);

  /// Moves one step up.
  Cmd? increment() => _emitValue(_range.value + effectiveStep);

  /// Moves one step down.
  Cmd? decrement() => _emitValue(_range.value - effectiveStep);

  /// Jumps to [min].
  Cmd? goToMin() => _emitValue(min);

  /// Jumps to [max].
  Cmd? goToMax() => _emitValue(max);

  /// Sets the value from a click at track-local cell [localX].
  Cmd? clickAt(int localX) => _emitValue(valueForLocalX(localX));

  @override
  Cmd? init() => null;

  @override
  (SliderModel, Cmd?) update(Msg msg) {
    if (!isEnabled) return (this, null);
    if (msg is KeyMsg) {
      return (this, _handleKey(msg));
    }
    if (msg is MouseMsg &&
        msg.button == MouseButton.left &&
        msg.action == MouseAction.press) {
      return (this, clickAt(msg.x - originX));
    }
    return (this, null);
  }

  Cmd? _handleKey(KeyMsg msg) {
    _pendingCommand = null;
    final context = ModelBehaviorContext(ownerId: 'SliderModel');
    final result = _range.onKey(msg, context);
    if (result is! Handled) return null;
    for (final effect in <BehaviorEffect>[
      ...context.effects,
      ...result.effects,
    ]) {
      switch (effect) {
        case Emit(:final message):
          if (message is RangeChangedMsg) {
            // Keep the model's existing SliderChangedMsg proposal contract.
            return Cmd.message(SliderChangedMsg(message.value));
          }
          return Cmd.message(message);
        case Run(:final command):
          return command;
      }
    }
    return _pendingCommand;
  }

  @override
  String view() {
    final w = math.max(1, width);
    final thumb = thumbIndex();
    final buffer = StringBuffer();
    if (label != null && label!.isNotEmpty) {
      buffer
        ..write(label)
        ..write(' ');
    }
    for (var i = 0; i < w; i++) {
      if (i == thumb) {
        buffer.write(thumbStyle.render(thumbChar));
      } else if (i < thumb) {
        buffer.write(activeStyle.render(activeTrackChar));
      } else {
        buffer.write(inactiveStyle.render(inactiveTrackChar));
      }
    }
    final formatted = _range.formatValue(_range.value);
    buffer
      ..write(' ')
      ..write(formatted);
    return buffer.toString();
  }
}
