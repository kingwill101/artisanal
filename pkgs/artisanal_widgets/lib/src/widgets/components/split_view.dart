import 'package:artisanal/runtime.dart' show Cmd, KeyMsg;
import 'package:artisanal/style.dart' show PanelBoxChars, blendColor;
import 'package:artisanal/terminal.dart' as terminal_keys;

import '_component_foundation.dart';

/// A two-pane view that arranges children along an axis.
///
/// The [SplitView] widget displays [first] and [second] children with optional
/// [separator] and [gap]. Use [firstFlex] and [secondFlex] to control the
/// relative sizes of the panes.
///
/// By default, axes are horizontal (side-by-side). Set [axis] to
/// [Axis.vertical] for top-to-bottom arrangement.
///
/// Example:
/// ```dart
/// SplitView(
///   first: ListView(children: [Text('Pane 1')]),
///   second: EditorArea(),
///   gap: 1,
///   separator: VerticalDivider(),
/// )
/// ```
class SplitView extends StatelessWidget {
  SplitView({
    required this.first,
    required this.second,
    this.axis = Axis.horizontal,
    this.firstFlex = 1,
    this.secondFlex = 1,
    this.gap = 1,
    this.separator,
    super.key,
  });

  final Widget first;
  final Widget second;
  final Axis axis;
  final int firstFlex;
  final int secondFlex;
  final int gap;
  final Widget? separator;

  @override
  Widget build(BuildContext context) {
    final sep = separator ?? _defaultSeparator();
    if (axis == Axis.horizontal) {
      return Row(
        gap: 0,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(flex: firstFlex, child: first),
          if (gap > 0 || separator != null) sep,
          Expanded(flex: secondFlex, child: second),
        ],
      );
    }

    return Column(
      gap: 0,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(flex: firstFlex, child: first),
        if (gap > 0 || separator != null) sep,
        Expanded(flex: secondFlex, child: second),
      ],
    );
  }

  Widget _defaultSeparator() {
    return axis == Axis.horizontal
        ? SizedBox(width: gap)
        : SizedBox(height: gap);
  }
}

/// A two-pane view with a pointer-draggable separator.
///
/// The first pane starts at [initialFirstExtent] cells and is constrained by
/// [minFirstExtent] and [minSecondExtent]. Dragging [separator] resizes the
/// panes without requiring either child to own layout state. The separator
/// is also focusable: arrow keys resize by one cell (Shift: five), Home/End
/// jump to the minimum/maximum extent.
///
/// This widget is intentionally separate from [SplitView]: use [SplitView]
/// for proportional, non-interactive layouts and [ResizableSplitView] when
/// users should control the divider.
class ResizableSplitView extends StatefulWidget {
  ResizableSplitView({
    required this.first,
    required this.second,
    this.axis = Axis.horizontal,
    this.initialFirstExtent = 24,
    this.firstExtent,
    this.minFirstExtent = 8,
    this.minSecondExtent = 8,
    this.separatorExtent = 1,
    this.separator,
    this.onChanged,
    this.autofocus = false,
    this.focusId,
    this.focusController,
    super.key,
  }) : assert(initialFirstExtent >= 0),
       assert(minFirstExtent >= 0),
       assert(minSecondExtent >= 0),
       assert(separatorExtent >= 0);

  /// Content before the draggable separator.
  final Widget first;

  /// Content after the draggable separator.
  final Widget second;

  /// Direction in which the panes are arranged and resized.
  final Axis axis;

  /// Initial width or height of [first], in terminal cells.
  final int initialFirstExtent;

  /// Controlled width or height of [first].
  ///
  /// When non-null, resizing is reported through [onChanged] and the parent
  /// must provide the updated value.
  final int? firstExtent;

  /// Smallest width or height allowed for [first].
  final int minFirstExtent;

  /// Smallest width or height allowed for [second].
  final int minSecondExtent;

  /// Width or height of the separator's drag target.
  ///
  /// Set to zero to hide and disable the separator while preserving both
  /// mounted pane subtrees.
  final int separatorExtent;

  /// Optional separator content.
  final Widget? separator;

  /// Called after dragging changes the first pane's extent.
  final void Function(int extent)? onChanged;

  /// Whether the separator requests keyboard focus on first build.
  final bool autofocus;

  /// Optional identifier used by the focus controller.
  final String? focusId;

  /// Optional controller to manage focus across separators.
  final FocusController? focusController;

  @override
  State<ResizableSplitView> createState() => _ResizableSplitViewState();
}

class _ResizableSplitViewState extends State<ResizableSplitView> {
  int? _firstExtent;
  int _lastAvailable = 0;
  bool _separatorFocused = false;

  void _setSeparatorFocused(bool value) {
    if (_separatorFocused == value) return;
    setState(() => _separatorFocused = value);
  }

  Cmd? _handleKey(KeyMsg msg) {
    if (widget.separatorExtent == 0) return null;
    final key = msg.key;
    final step = key.shift ? 5 : 1;
    final horizontal = widget.axis == Axis.horizontal;
    final forward = horizontal
        ? terminal_keys.KeyType.right
        : terminal_keys.KeyType.down;
    final backward = horizontal
        ? terminal_keys.KeyType.left
        : terminal_keys.KeyType.up;
    if (key.type == forward) {
      _resizeBy(step, _lastAvailable);
      return Cmd.none();
    }
    if (key.type == backward) {
      _resizeBy(-step, _lastAvailable);
      return Cmd.none();
    }
    if (key.type == terminal_keys.KeyType.home) {
      _resizeBy(-(1 << 20), _lastAvailable);
      return Cmd.none();
    }
    if (key.type == terminal_keys.KeyType.end) {
      _resizeBy(1 << 20, _lastAvailable);
      return Cmd.none();
    }
    return null;
  }

  int _clampExtent(int extent, int available) {
    final maximum =
        (available - widget.separatorExtent - widget.minSecondExtent).clamp(
          0,
          available,
        );
    final minimum = widget.minFirstExtent.clamp(0, maximum);
    return extent.clamp(minimum, maximum);
  }

  void _resizeBy(int delta, int available) {
    if (delta == 0) return;
    final current = _clampExtent(
      widget.firstExtent ?? _firstExtent ?? widget.initialFirstExtent,
      available,
    );
    final next = _clampExtent(current + delta, available);
    if (next == current) return;
    if (widget.firstExtent == null) setState(() => _firstExtent = next);
    widget.onChanged?.call(next);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final rawAvailable = widget.axis == Axis.horizontal
            ? constraints.maxWidth
            : constraints.maxHeight;
        final available = rawAvailable.isFinite
            ? rawAvailable.toInt()
            : widget.initialFirstExtent +
                  widget.separatorExtent +
                  widget.minSecondExtent;
        _lastAvailable = available;
        final firstExtent = _clampExtent(
          widget.firstExtent ?? _firstExtent ?? widget.initialFirstExtent,
          available,
        );
        Widget separatorContent = SizedBox(
          width: widget.axis == Axis.horizontal ? widget.separatorExtent : null,
          height: widget.axis == Axis.vertical ? widget.separatorExtent : null,
          child:
              widget.separator ??
              Text(
                widget.axis == Axis.horizontal
                    ? PanelBoxChars.single.vertical
                    : PanelBoxChars.single.horizontal,
              ),
        );
        if (_separatorFocused) {
          final theme = ThemeScope.of(context);
          separatorContent = Container(
            color: blendColor(
              theme.surface,
              theme.onSurface,
              0.18,
              hasDarkBackground: theme.hasDarkBackground,
            ),
            child: separatorContent,
          );
        }
        final separator = widget.separatorExtent == 0
            ? SizedBox.shrink()
            : Focusable(
                controller: widget.focusController ?? FocusScope.of(context),
                focusId: widget.focusId,
                autofocus: widget.autofocus,
                onKey: _handleKey,
                onFocusChange: _setSeparatorFocused,
                child: GestureDetector(
                  onDragUpdate: (details) {
                    final delta = widget.axis == Axis.horizontal
                        ? details.delta.dx.round()
                        : details.delta.dy.round();
                    _resizeBy(delta, available);
                    // Consume: GestureDetector's own keyboard-drag
                    // focusable also fires onDragUpdate for the same
                    // arrow; returning null let the outer separator
                    // handler resize a second cell.
                    return Cmd.none();
                  },
                  child: separatorContent,
                ),
              );

        if (widget.axis == Axis.horizontal) {
          return Row(
            gap: 0,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(width: firstExtent, child: widget.first),
              separator,
              Expanded(child: widget.second),
            ],
          );
        }
        return Column(
          gap: 0,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(height: firstExtent, child: widget.first),
            separator,
            Expanded(child: widget.second),
          ],
        );
      },
    );
  }
}
