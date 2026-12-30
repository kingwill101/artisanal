/// Minimal TEA slider bubble with bounded step/format mechanics.
///
/// {@category TUI}
/// {@category Components}
library;

import 'dart:math' as math;

import 'package:artisanal/style.dart';

import '../cmd.dart';
import '../component.dart';
import '../key.dart' show KeyType;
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
/// Supports arrow keys, Home/End, and left-click-to-set over a fixed [width]
/// track. Values are clamped to [min]/[max] and snapped to [step] when one is
/// supplied; [format] renders the displayed value in [view]. Disabled sliders
/// ignore input and stay out of the interaction path (hosts skip them when
/// building focus order).
///
/// Range mechanics are intentionally local for now: RangeBehavior is not yet
/// implemented in `behaviors/`. Extraction path: move [clampValue],
/// [snapValue], [effectiveStep], [thumbIndex], and [valueForLocalX] into a
/// shared range behavior once that contract lands, then have this model
/// delegate to it.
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
    _value = snapValue(value);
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

  late double _value;

  /// Current snapped/clamped value.
  double get value => _value;

  /// Whether the slider accepts input.
  bool get isEnabled => enabled && max > min;

  /// Range width.
  double get _range => max - min;

  /// Keyboard movement distance.
  double get effectiveStep {
    final explicit = step;
    if (explicit != null && explicit > 0) return explicit;
    if (width <= 1 || _range <= 0) return 0;
    return _range / (width - 1);
  }

  /// Clamps [value] into `[min, max]`.
  double clampValue(double value) {
    if (max <= min) return min;
    return value.clamp(min, max).toDouble();
  }

  /// Clamps and, when [step] is set, snaps [value] to the step grid from
  /// [min].
  double snapValue(double value) {
    final clamped = clampValue(value);
    final explicit = step;
    if (explicit == null || explicit <= 0 || _range <= 0) return clamped;
    final snapped = ((clamped - min) / explicit).round() * explicit + min;
    return clampValue(snapped);
  }

  /// Thumb cell index for [value] across the track width.
  int thumbIndex() {
    final w = math.max(1, width);
    if (w == 1 || _range <= 0) return 0;
    final normalized = (clampValue(_value) - min) / _range;
    return (normalized * (w - 1)).round().clamp(0, w - 1);
  }

  /// Value corresponding to track cell [localX] (0..width-1).
  double valueForLocalX(int localX) {
    final w = math.max(1, width);
    if (w == 1 || _range <= 0) return snapValue(min);
    final x = localX.clamp(0, w - 1);
    final t = x / (w - 1);
    return snapValue(min + _range * t);
  }

  Cmd? _emitValue(double next) {
    if (!isEnabled) return null;
    final snapped = snapValue(next);
    if ((snapped - _value).abs() < 1e-9) return null;
    _value = snapped;
    final callback = onChanged;
    if (callback != null) return callback(snapped);
    return Cmd.message(SliderChangedMsg(snapped));
  }

  /// Sets the value to the snapped/clamped [next].
  Cmd? setValue(double next) => _emitValue(next);

  /// Moves one step up.
  Cmd? increment() => _emitValue(_value + effectiveStep);

  /// Moves one step down.
  Cmd? decrement() => _emitValue(_value - effectiveStep);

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
      final key = msg.key;
      if (key.ctrl || key.alt || key.meta || key.hyper || key.superKey) {
        return (this, null);
      }
      return switch (key.type) {
        KeyType.left || KeyType.down => (this, decrement()),
        KeyType.right || KeyType.up => (this, increment()),
        KeyType.home => (this, goToMin()),
        KeyType.end => (this, goToMax()),
        _ => (this, null),
      };
    }
    if (msg is MouseMsg &&
        msg.button == MouseButton.left &&
        msg.action == MouseAction.press) {
      return (this, clickAt(msg.x - originX));
    }
    return (this, null);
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
    final formatted = format?.call(_value) ?? _formatNumber(_value);
    buffer
      ..write(' ')
      ..write(formatted);
    return buffer.toString();
  }

  static String _formatNumber(double value) {
    if (!value.isFinite) return value.toString();
    if (value == value.roundToDouble()) return value.toInt().toString();
    final fixed = value.toStringAsFixed(3);
    return fixed
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
  }
}
