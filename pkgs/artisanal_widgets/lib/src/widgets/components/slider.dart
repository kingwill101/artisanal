import 'dart:math' as math;

import '_component_foundation.dart';

import 'package:artisanal/runtime.dart';
import 'package:artisanal/style.dart' show Color, Style;

import 'widget_behavior_context.dart';

/// An immutable pair of values used by [RangeSlider].
class RangeValues {
  const RangeValues(this.start, this.end) : assert(start <= end);

  final double start;
  final double end;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is RangeValues && other.start == start && other.end == end;
  }

  @override
  int get hashCode => Object.hash(start, end);

  @override
  String toString() => 'RangeValues($start, $end)';
}

/// Flutter-style slider for selecting a single value.
///
/// The slider renders a horizontal track with a draggable thumb that represents
/// a value within the range defined by [min] and [max]. Users can interact
/// via mouse clicks, drag gestures, or keyboard arrows.
///
/// The slider is disabled when [enabled] is `false` or when [onChanged] is `null`.
/// Use [divisions] to snap the value to discrete steps.
///
/// Clamping, [divisions] snapping, keyboard stepping/paging, track-position
/// mapping, and [format] display are delegated to `RangeBehavior` from
/// `artisanal`. The widget stays controlled by [value]/[onChanged]: gesture
/// drag, hover/focus styling, and focus registration remain host-owned, and
/// gesture local coordinates are mapped through the behavior's track extent.
///
/// Example:
/// ```dart
/// Slider(
///   value: 0.5,
///   min: 0.0,
///   max: 1.0,
///   divisions: 10,
///   onChanged: (v) => print('value: $v'),
/// )
/// ```
class Slider extends StatefulWidget {
  Slider({
    required this.value,
    this.onChanged,
    this.min = 0.0,
    this.max = 1.0,
    this.divisions,
    this.width = 24,
    this.enabled = true,
    this.activeColor,
    this.inactiveColor,
    this.thumbColor,
    this.activeTrackChar = '=',
    this.inactiveTrackChar = '-',
    this.thumbChar = 'o',
    this.label,
    this.format,
    this.autofocus = false,
    this.focusId,
    this.focusController,
    super.key,
  }) : assert(max >= min),
       assert(divisions == null || divisions > 0),
       assert(width > 0),
       assert(activeTrackChar.length == 1),
       assert(inactiveTrackChar.length == 1),
       assert(thumbChar.length == 1);

  final double value;
  final ValueCmdCallback<double>? onChanged;
  final double min;
  final double max;
  final int? divisions;
  final int width;
  final bool enabled;
  final Color? activeColor;
  final Color? inactiveColor;
  final Color? thumbColor;
  final String activeTrackChar;
  final String inactiveTrackChar;
  final String thumbChar;
  final String? label;

  /// Optional formatter for the displayed value. When provided it replaces
  /// [label] as the trailing text.
  final String Function(double value)? format;
  final bool autofocus;
  final String? focusId;
  final FocusController? focusController;

  @override
  State createState() => _SliderState();
}

class _SliderState extends State<Slider> with AnimationMixin {
  late RangeBehavior _range;
  late final AnimationController _anim;
  double _displayValue = 0;
  double _fromValue = 0;
  double _toValue = 0;
  bool _hovered = false;
  bool _focused = false;
  bool _dragging = false;

  bool get _enabled =>
      widget.enabled && widget.onChanged != null && widget.max > widget.min;

  @override
  void initState() {
    super.initState();
    _range = _createRange();
    _displayValue = widget.value;
    _fromValue = widget.value;
    _toValue = widget.value;
    _anim = createAnimationController(
      value: 1.0,
      duration: const Duration(milliseconds: 100),
    );
    _anim.addListener(() {
      if (!mounted) return;
      final t = _anim.value.clamp(0.0, 1.0);
      final next = _fromValue + (_toValue - _fromValue) * t;
      if (next != _displayValue) {
        _displayValue = next;
        setState(() {});
      }
    });
  }

  @override
  Cmd? didUpdateWidget(covariant Slider oldWidget) {
    super.didUpdateWidget(oldWidget);
    final rangeChanged =
        oldWidget.min != widget.min ||
        oldWidget.max != widget.max ||
        oldWidget.divisions != widget.divisions ||
        oldWidget.enabled != widget.enabled ||
        (oldWidget.onChanged == null) != (widget.onChanged == null) ||
        oldWidget.format != widget.format;
    if (rangeChanged) {
      final previous = _range;
      _range = _createRange();
      previous.dispose();
      _fromValue = widget.value;
      _toValue = widget.value;
      _displayValue = widget.value;
      _anim.stop();
      return null;
    }
    if (oldWidget.value != widget.value) {
      // Controlled host sync: widget.value owns the committed value and the
      // behavior syncs silently without proposing.
      _range.setValue(widget.value);
      if (_dragging) {
        _fromValue = widget.value;
        _toValue = widget.value;
        _displayValue = widget.value;
        _anim.stop();
        return null;
      }
      _fromValue = _displayValue;
      _toValue = widget.value;
      final cmd = _anim.forward(from: 0.0);
      if (_anim.isAnimating) schedule(cmd);
      return null;
    }
    return null;
  }

  @override
  void dispose() {
    _range.dispose();
    super.dispose();
  }

  RangeBehavior _createRange() {
    return RangeBehavior(
      value: widget.value,
      min: widget.min,
      max: widget.max,
      divisions: widget.divisions,
      format: widget.format,
      enabled: _enabled,
      // Widget sliders are Flutter-style controlled: the host owns value and
      // callback delivery; the behavior computes and proposes only.
      controlled: true,
      trackExtent: () => widget.width,
    );
  }

  void _setHovered(bool value) {
    if (_hovered == value) return;
    setState(() => _hovered = value);
  }

  void _setFocused(bool value) {
    if (_focused == value) return;
    setState(() => _focused = value);
  }

  void _setDragging(bool value) {
    if (_dragging == value) return;
    setState(() => _dragging = value);
  }

  Cmd? _emitLocalX(double localX, int extent) {
    if (!_enabled) return null;
    // GestureDetector reports fractional local dx (drag included); the
    // behavior clamps to the host-supplied track extent and snaps to divisions.
    final proposal = _range.proposeValue(
      _range.valueForLocalX(localX, extent: extent),
    );
    if (proposal == null) return null;
    // Consume the gesture when the value changed even if the callback
    // returned no command.
    return widget.onChanged?.call(proposal.value) ?? Cmd.none();
  }

  Cmd? _handleKey(KeyMsg msg) {
    if (!_enabled) return null;
    final context = WidgetBehaviorContext(
      ownerId: widget.focusId ?? widget.id,
      isFocused: true,
      onRebuild: () {},
      onRepaint: () {},
    );
    final result = _range.onKey(msg, context);
    if (result is! Handled) return null;
    // Tabs/NavigationList precedent: apply behavior Emit effects host-side.
    // A RangeChangedMsg proposal becomes widget.onChanged's callback result,
    // falling back to Cmd.none() so changed keys still consume input.
    final cmds = <Cmd>[];
    for (final effect in <BehaviorEffect>[
      ...context.effects,
      ...result.effects,
    ]) {
      switch (effect) {
        case Emit(:final message):
          if (message is RangeChangedMsg) {
            final cmd = widget.onChanged?.call(message.value) ?? Cmd.none();
            cmds.add(cmd);
          } else {
            cmds.add(Cmd.message(message));
          }
        case Run(:final command):
          cmds.add(command);
      }
    }
    if (cmds.isEmpty) return Cmd.none();
    return cmds.length == 1 ? cmds.single : Cmd.batch(cmds);
  }

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final width = math.max(1, widget.width);
    final thumbIndex = _range.indexForValue(_displayValue, extent: width);

    final activeStyle = copyStyle(
      Style(),
      hasDarkBackground: theme.hasDarkBackground,
    )..foreground(widget.activeColor ?? theme.primary);
    final inactiveStyle = copyStyle(
      Style(),
      hasDarkBackground: theme.hasDarkBackground,
    )..foreground(widget.inactiveColor ?? theme.border);
    final thumbStyle = copyStyle(
      Style(),
      hasDarkBackground: theme.hasDarkBackground,
    )..foreground(widget.thumbColor ?? widget.activeColor ?? theme.primary);

    if (_hovered || _focused || _dragging) {
      thumbStyle.bold();
    }
    if (_focused) thumbStyle.underline();
    if (!_enabled) {
      activeStyle.dim();
      inactiveStyle.dim();
      thumbStyle.dim();
    }

    final buffer = StringBuffer();
    for (var i = 0; i < width; i++) {
      if (i == thumbIndex) {
        buffer.write(thumbStyle.render(widget.thumbChar));
      } else if (i < thumbIndex) {
        buffer.write(activeStyle.render(widget.activeTrackChar));
      } else {
        buffer.write(inactiveStyle.render(widget.inactiveTrackChar));
      }
    }

    Widget result = Text(buffer.toString());
    final displayLabel = widget.format == null
        ? widget.label
        : _range.formatValue(widget.value);
    if (displayLabel != null && displayLabel.isNotEmpty) {
      final labelStyle = copyStyle(
        theme.labelSmall,
        hasDarkBackground: theme.hasDarkBackground,
      )..foreground(theme.muted);
      result = Row(
        gap: 1,
        children: [
          result,
          Text(displayLabel, style: labelStyle),
        ],
      );
    }

    if (_enabled) {
      result = GestureDetector(
        onTapDown: (details) {
          return _emitLocalX(details.localPosition.dx, width);
        },
        onDragStart: (details) {
          _setDragging(true);
          return _emitLocalX(details.localPosition.dx, width);
        },
        onDragUpdate: (details) {
          return _emitLocalX(details.localPosition.dx, width);
        },
        onDragEnd: (_) {
          _setDragging(false);
          return null;
        },
        child: result,
      );
      result = MouseRegion(
        onEnter: (_) {
          _setHovered(true);
          return null;
        },
        onExit: (_) {
          _setHovered(false);
          _setDragging(false);
          return null;
        },
        child: result,
      );
      result = Focusable(
        controller: widget.focusController ?? FocusScope.of(context),
        focusId: widget.focusId,
        autofocus: widget.autofocus,
        onKey: _handleKey,
        onFocusChange: _setFocused,
        child: result,
      );
    }

    if (!_enabled) {
      result = Opacity(opacity: 0.7, child: result);
    }

    return result;
  }
}

/// Flutter-style range slider for selecting a start/end interval.
///
/// The [RangeSlider] displays two thumbs on a single track, allowing users
/// to select a range of values. Press `s` to select the start thumb and `e`
/// to select the end thumb when focused.
///
/// Like [Slider], it supports mouse and keyboard interaction. Use [divisions]
/// to snap values to discrete steps.
///
/// Dual-thumb mechanics are delegated to `DualRangeBehavior` from `artisanal`
/// via `WidgetBehaviorContext`: clamping, [divisions] snapping, active-thumb
/// selection (`s`/`e`), nearest-thumb pointer picking (midpoint ties select
/// start), cross-thumb clamping, drag-thumb locking, midpoint-collapse
/// normalization of crossed values, and keyboard movement live in the
/// behavior. The widget stays controlled by [values]/[onChanged]: it syncs
/// committed values silently through `setValues`, maps behavior proposals to
/// [RangeValues], and keeps hover/focus/drag presentation and gesture wiring
/// host-owned.
///
/// The slider is disabled when [enabled] is `false` or when [onChanged] is `null`.
///
/// Example:
/// ```dart
/// RangeSlider(
///   values: RangeValues(0.2, 0.8),
///   min: 0.0,
///   max: 1.0,
///   divisions: 10,
///   onChanged: (v) => print('range: ${v.start} - ${v.end}'),
/// )
/// ```
class RangeSlider extends StatefulWidget {
  RangeSlider({
    required this.values,
    this.onChanged,
    this.min = 0.0,
    this.max = 1.0,
    this.divisions,
    this.width = 28,
    this.enabled = true,
    this.activeColor,
    this.inactiveColor,
    this.thumbColor,
    this.rangeTrackChar = '=',
    this.inactiveTrackChar = '-',
    this.thumbChar = 'o',
    this.label,
    this.autofocus = false,
    this.focusId,
    this.focusController,
    super.key,
  }) : assert(max >= min),
       assert(divisions == null || divisions > 0),
       assert(width > 1),
       assert(rangeTrackChar.length == 1),
       assert(inactiveTrackChar.length == 1),
       assert(thumbChar.length == 1);

  final RangeValues values;
  final ValueCmdCallback<RangeValues>? onChanged;
  final double min;
  final double max;
  final int? divisions;
  final int width;
  final bool enabled;
  final Color? activeColor;
  final Color? inactiveColor;
  final Color? thumbColor;
  final String rangeTrackChar;
  final String inactiveTrackChar;
  final String thumbChar;
  final String? label;
  final bool autofocus;
  final String? focusId;
  final FocusController? focusController;

  @override
  State createState() => _RangeSliderState();
}

class _RangeSliderState extends State<RangeSlider> with AnimationMixin {
  late DualRangeBehavior _range;
  late final AnimationController _anim;
  double _displayStart = 0;
  double _displayEnd = 0;
  double _fromStart = 0;
  double _fromEnd = 0;
  double _toStart = 0;
  double _toEnd = 0;
  bool _hovered = false;
  bool _focused = false;
  bool _dragging = false;

  bool get _enabled =>
      widget.enabled && widget.onChanged != null && widget.max > widget.min;

  @override
  void initState() {
    super.initState();
    _range = _createRange();
    _snapDisplayToWidgetValues();
    _anim = createAnimationController(
      value: 1.0,
      duration: const Duration(milliseconds: 100),
    );
    _anim.addListener(() {
      if (!mounted) return;
      final t = _anim.value.clamp(0.0, 1.0);
      var nextStart = _fromStart + (_toStart - _fromStart) * t;
      var nextEnd = _fromEnd + (_toEnd - _fromEnd) * t;
      // Keep the lerped pair ordered even if float rounding crosses it.
      if (nextStart > nextEnd) {
        final mid = (nextStart + nextEnd) / 2;
        nextStart = mid;
        nextEnd = mid;
      }
      if (nextStart != _displayStart || nextEnd != _displayEnd) {
        _displayStart = nextStart;
        _displayEnd = nextEnd;
        setState(() {});
      }
    });
  }

  void _snapDisplayToWidgetValues() {
    _fromStart = _toStart = _displayStart = widget.values.start;
    _fromEnd = _toEnd = _displayEnd = widget.values.end;
  }

  @override
  Cmd? didUpdateWidget(covariant RangeSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    final rangeChanged =
        oldWidget.min != widget.min ||
        oldWidget.max != widget.max ||
        oldWidget.divisions != widget.divisions ||
        oldWidget.enabled != widget.enabled ||
        (oldWidget.onChanged == null) != (widget.onChanged == null);
    if (rangeChanged) {
      final previous = _range;
      final previousActive = previous.activeThumb;
      _range = _createRange();
      // Preserve the host-visible active thumb across range/config rebinds.
      _range.selectThumb(previousActive);
      previous.dispose();
      _snapDisplayToWidgetValues();
      _anim.stop();
    } else if (oldWidget.values != widget.values) {
      // Controlled host sync: widget.values owns the committed pair and the
      // behavior syncs silently without proposing.
      _range.setValues(widget.values.start, widget.values.end);
      if (_dragging) {
        _snapDisplayToWidgetValues();
        _anim.stop();
        return null;
      }
      _fromStart = _displayStart;
      _fromEnd = _displayEnd;
      _toStart = widget.values.start;
      _toEnd = widget.values.end;
      final cmd = _anim.forward(from: 0.0);
      if (_anim.isAnimating) schedule(cmd);
    }
    return null;
  }

  @override
  void dispose() {
    _range.dispose();
    super.dispose();
  }

  DualRangeBehavior _createRange() {
    return DualRangeBehavior(
      start: widget.values.start,
      end: widget.values.end,
      min: widget.min,
      max: widget.max,
      divisions: widget.divisions,
      enabled: _enabled,
      // Widget range sliders are Flutter-style controlled: the host owns the
      // pair and callback delivery; the behavior computes and proposes only.
      controlled: true,
      // Track extent keeps the slider's `max(2, width)` cell convention.
      trackExtent: () => math.max(2, widget.width),
    );
  }

  void _setHovered(bool value) {
    if (_hovered == value) return;
    setState(() => _hovered = value);
  }

  void _setFocused(bool value) {
    if (_focused == value) return;
    setState(() => _focused = value);
  }

  void _setDragging(bool value) {
    if (_dragging == value) return;
    setState(() => _dragging = value);
  }

  Cmd? _applyProposal(DualRangeChangedMsg? proposal) {
    if (proposal == null) return null;
    // Changed proposals fall back to Cmd.none() when the callback returns no
    // command, so gesture/key handlers still consume the event.
    return widget.onChanged?.call(RangeValues(proposal.start, proposal.end)) ??
        Cmd.none();
  }

  Cmd? _handleKey(KeyMsg msg) {
    if (!_enabled) return null;
    final context = WidgetBehaviorContext(
      ownerId: widget.focusId ?? widget.id,
      isFocused: true,
      onRebuild: () {},
      onRepaint: () {},
    );
    final before = _range.activeThumb;
    final result = _range.onKey(msg, context);
    if (result is! Handled) return null;
    // `s`/`e` change active-thumb presentation even when no proposal is
    // emitted; rebuild only when the behavior's active thumb changed.
    if (_range.activeThumb != before && mounted) {
      setState(() {});
    }
    final cmds = <Cmd>[];
    for (final effect in <BehaviorEffect>[
      ...context.effects,
      ...result.effects,
    ]) {
      switch (effect) {
        case Emit(:final message):
          if (message is DualRangeChangedMsg) {
            final cmd = _applyProposal(message);
            if (cmd != null) cmds.add(cmd);
          } else {
            cmds.add(Cmd.message(message));
          }
        case Run(:final command):
          cmds.add(command);
      }
    }
    // Tabs/Slider precedent: consumed keys (for example `s`/`e` selection
    // with no proposal) fall back to Cmd.none(). No-op navigation keys bubble
    // in the behavior, so they still return null just like before delegation.
    if (cmds.isEmpty) return Cmd.none();
    return cmds.length == 1 ? cmds.single : Cmd.batch(cmds);
  }

  Cmd? _pointerAt(DualRangeChangedMsg? Function() action) {
    final before = _range.activeThumb;
    final proposal = action();
    if (_range.activeThumb != before && mounted) {
      setState(() {});
    }
    return _applyProposal(proposal);
  }

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final width = math.max(2, widget.width);
    final activeStart = _range.activeThumb == RangeThumb.start;
    // Controlled sync in initState/didUpdateWidget keeps the behavior's pair
    // normalized (snapped/clamped, crossed input midpoint-collapsed).
    final startIndex = _range.indexForValue(_displayStart, extent: width);
    final endIndex = _range.indexForValue(_displayEnd, extent: width);

    final activeStyle = copyStyle(
      Style(),
      hasDarkBackground: theme.hasDarkBackground,
    )..foreground(widget.activeColor ?? theme.primary);
    final inactiveStyle = copyStyle(
      Style(),
      hasDarkBackground: theme.hasDarkBackground,
    )..foreground(widget.inactiveColor ?? theme.border);
    final startThumbStyle = copyStyle(
      Style(),
      hasDarkBackground: theme.hasDarkBackground,
    )..foreground(widget.thumbColor ?? widget.activeColor ?? theme.primary);
    final endThumbStyle = copyStyle(
      Style(),
      hasDarkBackground: theme.hasDarkBackground,
    )..foreground(widget.thumbColor ?? widget.activeColor ?? theme.primary);

    if ((_hovered || _focused || _dragging) && activeStart) {
      startThumbStyle.bold();
    }
    if ((_hovered || _focused || _dragging) && !activeStart) {
      endThumbStyle.bold();
    }
    if (_focused && activeStart) startThumbStyle.underline();
    if (_focused && !activeStart) endThumbStyle.underline();

    if (!_enabled) {
      activeStyle.dim();
      inactiveStyle.dim();
      startThumbStyle.dim();
      endThumbStyle.dim();
    }

    final buffer = StringBuffer();
    for (var i = 0; i < width; i++) {
      if (i == startIndex) {
        buffer.write(startThumbStyle.render(widget.thumbChar));
      } else if (i == endIndex) {
        buffer.write(endThumbStyle.render(widget.thumbChar));
      } else if (i > startIndex && i < endIndex) {
        buffer.write(activeStyle.render(widget.rangeTrackChar));
      } else {
        buffer.write(inactiveStyle.render(widget.inactiveTrackChar));
      }
    }

    Widget result = Text(buffer.toString());
    if (widget.label != null && widget.label!.isNotEmpty) {
      final labelStyle = copyStyle(
        theme.labelSmall,
        hasDarkBackground: theme.hasDarkBackground,
      )..foreground(theme.muted);
      result = Row(
        gap: 1,
        children: [
          result,
          Text(widget.label!, style: labelStyle),
        ],
      );
    }

    if (_enabled) {
      result = GestureDetector(
        onTapDown: (details) {
          return _pointerAt(
            () => _range.clickAt(details.localPosition.dx, extent: width),
          );
        },
        onDragStart: (details) {
          _setDragging(true);
          return _pointerAt(
            () => _range.beginDragAt(details.localPosition.dx, extent: width),
          );
        },
        onDragUpdate: (details) {
          return _applyProposal(
            _range.dragTo(details.localPosition.dx, extent: width),
          );
        },
        onDragEnd: (_) {
          _range.endDrag();
          _setDragging(false);
          return null;
        },
        child: result,
      );
      result = MouseRegion(
        onEnter: (_) {
          _setHovered(true);
          return null;
        },
        onExit: (_) {
          _setHovered(false);
          _range.endDrag();
          _setDragging(false);
          return null;
        },
        child: result,
      );
      result = Focusable(
        controller: widget.focusController ?? FocusScope.of(context),
        focusId: widget.focusId,
        autofocus: widget.autofocus,
        onKey: _handleKey,
        onFocusChange: _setFocused,
        child: result,
      );
    }

    if (!_enabled) {
      result = Opacity(opacity: 0.7, child: result);
    }

    return result;
  }
}
