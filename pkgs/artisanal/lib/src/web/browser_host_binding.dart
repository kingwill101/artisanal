// Shared DOM-side wiring for the browser hosts.
//
// Both the main-thread scoped host (`run_program_web.dart`) and the
// main-thread bridge for the Worker host (`browser_worker_client.dart`) use
// this binding for element resolution, content-box measurement, canvas
// mounting, focus-gated input listeners, mouse/paste encoding, ResizeObserver,
// and teardown. It has no dependency on the TEA runtime or a renderer so both
// hosts can supply their own byte sink and layout application.
import 'dart:js_interop';
import 'dart:math' as math;

import 'package:ultraviolet/input.dart'
    show
        EventEncoder,
        KeyMod,
        Mouse,
        MouseButton,
        MouseClickEvent,
        MouseMotionEvent,
        MouseReleaseEvent,
        MouseWheelEvent;
import 'package:web/web.dart' as web;

import 'input_encoder.dart'
    show BrowserKeyInput, encodeBrowserKey, encodeBrowserPaste;

const EventEncoder _mouseEncoder = EventEncoder();

/// Cell metrics used to translate pointer coordinates into SGR mouse cells.
typedef BrowserMouseMetrics = ({
  double cellWidth,
  double cellHeight,
  int cols,
  int rows,
});

/// Resolved canvas/container/sizing-target elements for a browser host.
final class BrowserHostElements {
  const BrowserHostElements({
    required this.canvas,
    required this.container,
    required this.sizingTarget,
  });

  /// The canvas element adopted or created by the host.
  final web.HTMLCanvasElement canvas;

  /// Optional explicit container from `container` / `containerId`.
  final web.Element? container;

  /// Element whose content box drives the canvas size and resize observation.
  final web.Element sizingTarget;
}

/// Resolves the canvas, optional container, and sizing target from options.
///
/// Keeps the same resolution order and error messages as the scoped host.
BrowserHostElements resolveBrowserHostElements({
  String? canvasId,
  String? containerId,
  web.Element? container,
}) {
  final canvas = _resolveCanvas(canvasId);
  final resolvedContainer = _resolveContainer(container, containerId);
  return BrowserHostElements(
    canvas: canvas,
    container: resolvedContainer,
    sizingTarget: _resolveSizingTarget(resolvedContainer, canvas),
  );
}

web.HTMLCanvasElement _resolveCanvas(String? id) {
  if (id == null) {
    return web.document.createElement('canvas') as web.HTMLCanvasElement;
  }
  final element = web.document.getElementById(id);
  if (element == null) {
    throw StateError(
      'No element with id "$id" for BrowserRunOptions.canvasId.',
    );
  }
  if (element.tagName.toLowerCase() != 'canvas') {
    throw StateError('Element "$id" is not a <canvas> element.');
  }
  return element as web.HTMLCanvasElement;
}

web.Element? _resolveContainer(web.Element? container, String? id) {
  if (container != null) return container;
  if (id == null) return null;
  final element = web.document.getElementById(id);
  if (element == null) {
    throw StateError(
      'No element with id "$id" for BrowserRunOptions.containerId.',
    );
  }
  return element;
}

web.Element _resolveSizingTarget(
  web.Element? container,
  web.HTMLCanvasElement canvas,
) {
  if (container != null) return container;
  final parent = canvas.parentElement;
  if (parent != null && !_isRootLike(parent)) return parent;
  return web.document.documentElement ?? parent ?? canvas;
}

bool _isRootLike(web.Element element) =>
    identical(element, web.document.body) ||
    identical(element, web.document.documentElement);

double _cssPx(String value) {
  if (value.endsWith('px')) {
    return double.tryParse(value.substring(0, value.length - 2)) ?? 0;
  }
  return double.tryParse(value) ?? 0;
}

int _clampMouseCell(int value, int max) {
  if (max <= 0) return 1;
  return math.max(1, math.min(value, max));
}

int _mouseButton(int domButton) {
  return switch (domButton) {
    0 => MouseButton.left,
    1 => MouseButton.middle,
    2 => MouseButton.right,
    _ => MouseButton.left,
  };
}

int _mouseModifiers(web.MouseEvent event) {
  final shift = event.shiftKey ? KeyMod.shift : 0;
  final alt = event.altKey ? KeyMod.alt : 0;
  final ctrl = event.ctrlKey ? KeyMod.ctrl : 0;
  return shift | alt | ctrl;
}

/// Builds a zero-based ultraviolet mouse payload from a DOM event at a
/// one-based cell coordinate.
Mouse _mouseAt(
  web.MouseEvent event,
  ({int col, int row}) position, {
  required int button,
}) => Mouse(
  x: position.col - 1,
  y: position.row - 1,
  button: button,
  mod: _mouseModifiers(event),
);

/// Owns one canvas's DOM surface and focus-gated input wiring.
///
/// Hosts construct the binding, measure and lay out, call [mount], then call
/// [attach]. [teardown] detaches listeners, disconnects the ResizeObserver,
/// clears focus attributes, and removes the canvas.
final class BrowserHostBinding {
  BrowserHostBinding({
    required BrowserHostElements elements,
    required this.appendToBody,
    required this.mouse,
    required this.bracketedPaste,
    required this.captureTab,
    required this.autofocus,
  }) : _elements = elements {
    final canvas = elements.canvas;
    if (!canvas.hasAttribute('tabindex')) {
      canvas.setAttribute('tabindex', '0');
    }
    canvas.removeAttribute('data-artisanal-ready');
    canvas.removeAttribute('data-artisanal-focused');
    canvas.style.display = 'block';
  }

  final BrowserHostElements _elements;
  final bool appendToBody;
  final bool mouse;
  final bool bracketedPaste;
  final bool captureTab;
  final bool autofocus;

  bool _attached = false;
  bool _tornDown = false;
  bool _focused = false;
  bool _hovered = false;
  int _activeMouseButton = -1;

  JSFunction? _onFocus;
  JSFunction? _onBlur;
  JSFunction? _onKeyDown;
  JSFunction? _onMouseDown;
  JSFunction? _onMouseUp;
  JSFunction? _onMouseMove;
  JSFunction? _onWheel;
  JSFunction? _onPointerEnter;
  JSFunction? _onPointerLeave;
  JSFunction? _onPaste;
  JSFunction? _onBeforeUnload;
  web.ResizeObserver? _resizeObserver;

  void Function(List<int> bytes)? _onBytes;
  void Function()? _onResize;
  BrowserMouseMetrics? Function()? _metricsProvider;
  void Function()? _onBeforeUnloadCallback;

  /// The host canvas.
  web.HTMLCanvasElement get canvas => _elements.canvas;

  /// Whether the canvas currently holds keyboard focus.
  bool get isFocused => _focused;

  /// Measures the sizing target's content box (CSS pixels).
  ({double width, double height}) measureSizingTarget() {
    final target = _elements.sizingTarget;
    if (_isRootLike(target)) {
      return (
        width: target.clientWidth.toDouble(),
        height: target.clientHeight.toDouble(),
      );
    }
    final style = web.window.getComputedStyle(target);
    final paddingX =
        _cssPx(style.getPropertyValue('padding-left')) +
        _cssPx(style.getPropertyValue('padding-right'));
    final paddingY =
        _cssPx(style.getPropertyValue('padding-top')) +
        _cssPx(style.getPropertyValue('padding-bottom'));
    return (
      width: math.max(0, target.clientWidth - paddingX),
      height: math.max(0, target.clientHeight - paddingY),
    );
  }

  /// Appends the canvas to its container or `document.body` when needed.
  void mount() {
    final canvas = _elements.canvas;
    final container = _elements.container;
    if (container != null) {
      if (!identical(canvas.parentElement, container)) {
        container.appendChild(canvas);
      }
    } else if (appendToBody && canvas.parentNode == null) {
      web.document.body?.appendChild(canvas);
    }
  }

  /// Attaches focus, input, lifecycle, and resize listeners.
  void attach({
    required void Function(List<int> bytes) onBytes,
    required void Function() onResize,
    required BrowserMouseMetrics? Function() metricsProvider,
    required void Function() onBeforeUnload,
  }) {
    if (_attached || _tornDown) return;
    _attached = true;
    _onBytes = onBytes;
    _onResize = onResize;
    _metricsProvider = metricsProvider;
    _onBeforeUnloadCallback = onBeforeUnload;

    final canvas = _elements.canvas;

    _onFocus = ((web.Event _) {
      if (_tornDown) return;
      _focused = true;
      canvas.setAttribute('data-artisanal-focused', 'true');
    }).toJS;

    _onBlur = ((web.Event _) {
      _focused = false;
      canvas.removeAttribute('data-artisanal-focused');
    }).toJS;

    _onKeyDown = ((web.Event event) {
      if (!_focused || _tornDown) return;
      final ke = event as web.KeyboardEvent;
      final bytes = encodeBrowserKey(
        BrowserKeyInput(
          key: ke.key,
          code: ke.code,
          ctrl: ke.ctrlKey,
          alt: ke.altKey,
          shift: ke.shiftKey,
          meta: ke.metaKey,
          isComposing: ke.isComposing,
        ),
      );
      if (bytes == null) return;
      // Tab is delivered to the model but left un-prevented by default so
      // keyboard users can tab out of the demo. Everything else is consumed
      // while the canvas is focused (standard terminal capture).
      if (ke.key == 'Tab' && !captureTab) {
        _emitBytes(bytes);
        return;
      }
      event.preventDefault();
      event.stopPropagation();
      _emitBytes(bytes);
    }).toJS;

    _onMouseDown = ((web.Event event) {
      if (_tornDown) return;
      canvas.focus(web.FocusOptions(preventScroll: true));
      if (!mouse || !_focused) return;
      final mouseEvent = event as web.MouseEvent;
      final position = _mouseCellPosition(mouseEvent);
      if (position == null) return;
      event.preventDefault();
      event.stopPropagation();
      _activeMouseButton = mouseEvent.button;
      _emitBytes(
        _mouseEncoder.encodeMouse(
          MouseClickEvent(
            _mouseAt(
              mouseEvent,
              position,
              button: _mouseButton(mouseEvent.button),
            ),
          ),
        ),
      );
    }).toJS;

    _onMouseUp = ((web.Event event) {
      if (_tornDown || !mouse || !_focused) return;
      if (_activeMouseButton < 0) return;
      final mouseEvent = event as web.MouseEvent;
      final position = _mouseCellPosition(mouseEvent);
      _activeMouseButton = -1;
      if (position == null) return;
      event.preventDefault();
      event.stopPropagation();
      _emitBytes(
        _mouseEncoder.encodeMouse(
          MouseReleaseEvent(
            _mouseAt(mouseEvent, position, button: MouseButton.none),
          ),
        ),
      );
    }).toJS;

    _onMouseMove = ((web.Event event) {
      if (_tornDown || !mouse || !_focused) return;
      if (_activeMouseButton < 0) return;
      final mouseEvent = event as web.MouseEvent;
      final position = _mouseCellPosition(mouseEvent);
      if (position == null) return;
      event.preventDefault();
      event.stopPropagation();
      _emitBytes(
        _mouseEncoder.encodeMouse(
          MouseMotionEvent(
            _mouseAt(
              mouseEvent,
              position,
              button: _mouseButton(_activeMouseButton),
            ),
          ),
        ),
      );
    }).toJS;

    _onPointerEnter = ((web.Event _) {
      if (!_tornDown) _hovered = true;
    }).toJS;

    _onPointerLeave = ((web.Event _) {
      _hovered = false;
    }).toJS;

    _onWheel = ((web.Event event) {
      // Wheel is captured while focused OR hovered: scrolling over an
      // unfocused embed would otherwise scroll the host page, which makes
      // embedded demos feel broken. Keyboard input stays focus-gated.
      // Trade-off: the page cannot scroll via wheel over the demo rect.
      if (_tornDown || !mouse || (!_focused && !_hovered)) return;
      final wheel = event as web.WheelEvent;
      final position = _mouseCellPosition(wheel);
      if (position == null) return;
      event.preventDefault();
      event.stopPropagation();
      if (wheel.deltaY == 0) return;
      final ticks = math.max(1, (wheel.deltaY.abs() / 40).round());
      final wheelEvent = MouseWheelEvent(
        _mouseAt(
          wheel,
          position,
          button: wheel.deltaY < 0
              ? MouseButton.wheelUp
              : MouseButton.wheelDown,
        ),
      );
      for (var i = 0; i < ticks; i++) {
        _emitBytes(_mouseEncoder.encodeMouse(wheelEvent));
      }
    }).toJS;

    _onPaste = ((web.Event event) {
      if (_tornDown || !_focused) return;
      final paste = event as web.ClipboardEvent;
      final text = paste.clipboardData?.getData('text/plain') ?? '';
      if (text.isEmpty) return;
      event.preventDefault();
      event.stopPropagation();
      _emitBytes(encodeBrowserPaste(text, bracketedPaste: bracketedPaste));
    }).toJS;

    _onBeforeUnload = ((web.Event _) {
      _onBeforeUnloadCallback?.call();
    }).toJS;

    canvas.addEventListener('focus', _onFocus!);
    canvas.addEventListener('blur', _onBlur!);
    canvas.addEventListener('pointerenter', _onPointerEnter!);
    canvas.addEventListener('pointerleave', _onPointerLeave!);
    canvas.addEventListener('keydown', _onKeyDown!);
    canvas.addEventListener('mousedown', _onMouseDown!);
    canvas.addEventListener('paste', _onPaste!);
    if (mouse) {
      canvas.addEventListener('mouseup', _onMouseUp!);
      canvas.addEventListener('mousemove', _onMouseMove!);
      canvas.addEventListener(
        'wheel',
        _onWheel!,
        web.AddEventListenerOptions(passive: false),
      );
    }
    web.window.addEventListener('beforeunload', _onBeforeUnload!);

    _resizeObserver = web.ResizeObserver(
      ((JSArray<web.ResizeObserverEntry> entries, web.ResizeObserver observer) {
        if (!_tornDown) _onResize?.call();
      }).toJS,
    );
    _resizeObserver!.observe(_elements.sizingTarget);

    if (autofocus) {
      canvas.focus(web.FocusOptions(preventScroll: true));
    }
  }

  /// Detaches all listeners/observers and removes the canvas.
  void teardown() {
    if (_tornDown) return;
    _tornDown = true;
    _focused = false;
    _activeMouseButton = -1;
    _resizeObserver?.disconnect();
    _resizeObserver = null;

    final canvas = _elements.canvas;
    _hovered = false;
    final onPointerEnter = _onPointerEnter;
    if (onPointerEnter != null) {
      canvas.removeEventListener('pointerenter', onPointerEnter);
    }
    final onPointerLeave = _onPointerLeave;
    if (onPointerLeave != null) {
      canvas.removeEventListener('pointerleave', onPointerLeave);
    }
    final onFocus = _onFocus;
    if (onFocus != null) canvas.removeEventListener('focus', onFocus);
    final onBlur = _onBlur;
    if (onBlur != null) canvas.removeEventListener('blur', onBlur);
    final onKeyDown = _onKeyDown;
    if (onKeyDown != null) canvas.removeEventListener('keydown', onKeyDown);
    final onMouseDown = _onMouseDown;
    if (onMouseDown != null) {
      canvas.removeEventListener('mousedown', onMouseDown);
    }
    final onPaste = _onPaste;
    if (onPaste != null) canvas.removeEventListener('paste', onPaste);
    if (mouse) {
      final onMouseUp = _onMouseUp;
      if (onMouseUp != null) canvas.removeEventListener('mouseup', onMouseUp);
      final onMouseMove = _onMouseMove;
      if (onMouseMove != null) {
        canvas.removeEventListener('mousemove', onMouseMove);
      }
      final onWheel = _onWheel;
      if (onWheel != null) canvas.removeEventListener('wheel', onWheel);
    }
    final onBeforeUnload = _onBeforeUnload;
    if (onBeforeUnload != null) {
      web.window.removeEventListener('beforeunload', onBeforeUnload);
    }
    canvas.removeAttribute('data-artisanal-focused');
    canvas.remove();
    _onBytes = null;
    _onResize = null;
    _metricsProvider = null;
    _onBeforeUnloadCallback = null;
  }

  /// Moves keyboard focus to the canvas without scrolling.
  void focus() {
    if (_tornDown) return;
    _elements.canvas.focus(web.FocusOptions(preventScroll: true));
  }

  /// Removes keyboard focus from the canvas.
  void blur() {
    _elements.canvas.blur();
  }

  void _emitBytes(List<int> bytes) {
    _onBytes?.call(bytes);
  }

  ({int col, int row})? _mouseCellPosition(web.MouseEvent event) {
    final metrics = _metricsProvider?.call();
    if (metrics == null ||
        metrics.cellWidth <= 0 ||
        metrics.cellHeight <= 0 ||
        metrics.cols <= 0 ||
        metrics.rows <= 0) {
      return null;
    }
    final rect = _elements.canvas.getBoundingClientRect();
    final localX = event.clientX - rect.left;
    final localY = event.clientY - rect.top;
    return (
      col: _clampMouseCell(
        (localX / metrics.cellWidth).floor() + 1,
        metrics.cols,
      ),
      row: _clampMouseCell(
        (localY / metrics.cellHeight).floor() + 1,
        metrics.rows,
      ),
    );
  }
}
