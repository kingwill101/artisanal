library;

export 'scroll_behavior.dart';

import 'dart:math' as math;

import 'scroll_behavior.dart';

import 'package:artisanal/behaviors.dart' as core_behaviors;
import 'package:artisanal/runtime.dart'
    show
        Cmd,
        Msg,
        KeyMsg,
        MouseMsg,
        MouseAction,
        MouseButton,
        HitTestMouseMsg,
        ScrollbarChars,
        TraceTag,
        TuiTrace,
        ViewportKeyMap,
        ViewportModel,
        ViewportScrollPane;
import 'package:artisanal/style.dart' hide Padding;

import '../animation/curves.dart' show Curve, Curves;
import '../core/element.dart'
    show
        elementOf,
        Element,
        LazyRenderObjectChildManager,
        LazyRenderObjectHost,
        LazyRenderObjectWidget,
        RenderObjectElement;
import '../core/framework.dart' show BuildContext, StatefulWidget, State;
import '../layout/_layout_utils.dart';
import '../media/media_query.dart' show MediaQuery;
import '../layout/geometry.dart'
    show BoxConstraints, Size, HitTestResult, Offset;
import '../rendering/render_object.dart';
import '../core/widget.dart';
import '../theme/theme_scope.dart' show ThemeScope;
import '../layout/_layout_core.dart' show EdgeInsets, Padding;
import '../focus/focus.dart' show FocusScope, hasFocusWithin;
import '../selection/selection.dart' show textSelectionDisabledFor;
import '../selection/selection_text_utils.dart';

import 'package:artisanal/terminal.dart' as terminal_keys;
import 'package:artisanal/uv.dart'
    show Canvas, UvAnsi, suppressOverflowingTerminalGraphics;
part 'scroll_controllers.dart';
part 'single_child_scroll_view.dart';
part 'list_view.dart';
part 'scrollbar.dart';
part 'scrollbar_paint.dart';
part 'viewport.dart';
part 'virtual_list_view.dart';

void _traceScroll(String message) {
  if (!TuiTrace.enabled) return;
  TuiTrace.log(message, tag: TraceTag.scroll);
}

DateTime _defaultNowProvider() => DateTime.now();

class _ScrollWheelHandler {
  final _accumulator = ScrollWheelAccumulator();
  ScrollController? _controller;

  int delta(
    BuildContext context,
    MouseButton button,
    ScrollController controller, {
    required int fallback,
    ScrollBehavior? behavior,
    Duration? timestamp,
  }) {
    if (!identical(controller, _controller)) {
      _accumulator.reset();
      _controller = controller;
    }
    final policy = behavior ?? ScrollBehaviorScope.maybeOf(context);
    if (policy == null && fallback <= 0) return 0;
    return _accumulator.consume(
      switch (button) {
        MouseButton.wheelUp => -1,
        MouseButton.wheelDown => 1,
        _ => 0,
      },
      behavior: policy ?? ScrollBehavior(wheelStep: fallback.toDouble()),
      offset: controller.offset,
      maxOffset: controller.maxOffset,
      timestamp: timestamp,
    );
  }
}

int _selectionAutoScrollDelta({
  required int localY,
  required int viewportHeight,
}) {
  if (viewportHeight <= 0) return 0;
  final edgeThreshold = viewportHeight <= 2 ? 0 : 1;
  if (localY <= edgeThreshold) return -1;
  if (localY >= viewportHeight - 1 - edgeThreshold) return 1;
  return 0;
}

int _clampSelectionViewportY(int localY, int viewportHeight) {
  if (viewportHeight <= 0) return 0;
  return localY.clamp(0, viewportHeight - 1);
}

final Set<String> _hoveredScrollbars = <String>{};

int _separatorBreaks(String separator) {
  if (separator.isEmpty) return 0;
  var count = 0;
  for (var i = 0; i < separator.length; i++) {
    if (separator.codeUnitAt(i) == 0x0A) count++;
  }
  // Item extents already count their last row. The first newline joins that
  // row to the next item's first row; only subsequent newlines add gap rows.
  return math.max(0, count - 1);
}

void _writeListItemBoundary(
  StringBuffer buffer, {
  required String itemText,
  required String separator,
  required bool hasNext,
}) {
  if (!hasNext) return;
  if (separator.isNotEmpty) {
    buffer.write(separator);
    return;
  }
  if (itemText.isEmpty || !itemText.endsWith('\n')) {
    buffer.write('\n');
  }
}

bool _isWheelEvent(MouseMsg msg) {
  return switch (msg.button) {
    MouseButton.wheelUp ||
    MouseButton.wheelDown ||
    MouseButton.wheelLeft ||
    MouseButton.wheelRight => true,
    _ => msg.action == MouseAction.wheel,
  };
}

/// Finds the word boundaries at position (x, y) in [lines].
///
/// Computes the global X offset of a render object by summing offsets
/// up the parent chain.
double _roGlobalX(RenderObject ro) {
  double x = 0;
  RenderObject? current = ro;
  while (current != null) {
    x += current.offset.dx;
    current = current.parent;
  }
  return x;
}

/// Computes the global Y offset of a render object by summing offsets
/// up the parent chain.
double _roGlobalY(RenderObject ro) {
  double y = 0;
  RenderObject? current = ro;
  while (current != null) {
    y += current.offset.dy;
    current = current.parent;
  }
  return y;
}
