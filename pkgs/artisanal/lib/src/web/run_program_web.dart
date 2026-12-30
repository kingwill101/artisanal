import 'dart:async';
import 'dart:convert' show utf8;
import 'dart:js_interop';
import 'dart:math' as math;

import 'package:ultraviolet/web.dart' show CanvasTerminalRenderer;
import 'package:web/web.dart' as web;

import '../terminal/backend.dart' show BackendTerminal;
import '../tui/model.dart' show Model;
import '../tui/program.dart' show ProgramOptions, runProgram;
import '../tui/renderer.dart' show TuiRendererOptions;
import 'backend_web.dart' show WebTerminalBackend;
import 'input_encoder.dart'
    show BrowserKeyInput, encodeBrowserKey, encodeBrowserPaste;
import 'renderer_web.dart' show WebUltravioletRenderer;

// Phase 1 hosts the program on the main thread. Deferred follow-ups:
// - Worker-per-demo host using an OffscreenCanvas transferred from a DOM
//   canvas. `CanvasTerminalRenderer` already accepts either 2D context type;
//   the worker host still needs a DOM bridge for input/resize/focus.
// - Device-pixel-ratio changes that do not resize the container (browser zoom)
//   keep the previous backing scale until the next resize or restart.
// - IME composition commits, touch/pointer input, and screen-reader semantics
//   beyond a focusable canvas (tabindex=0 + focus attribute) are not implemented.

/// Options for configuring [startBrowserProgram] / [runBrowserProgram].
final class BrowserRunOptions {
  const BrowserRunOptions({
    this.fontSize = 14,
    this.fontFamily = 'monospace',
    this.canvasId,
    this.containerId,
    this.container,
    this.appendToBody = true,
    this.frameTick = false,
    this.fps = 60,
    this.mouse = false,
    this.bracketedPaste = true,
    this.autofocus = false,
    this.captureTab = false,
  }) : assert(fps >= 1 && fps <= 120, 'fps must be between 1 and 120');

  /// Font size in pixels for the canvas renderer.
  final double fontSize;

  /// Font family for the canvas renderer.
  final String fontFamily;

  /// Optional id of an existing canvas element.
  ///
  /// When null, a new canvas is created. If [container] / [containerId] is
  /// also null, the canvas is appended to `document.body` when [appendToBody]
  /// is true.
  final String? canvasId;

  /// Optional id of the host element that contains the canvas and whose
  /// content box determines the terminal size.
  final String? containerId;

  /// Optional host element that contains the canvas and whose content box
  /// determines the terminal size.
  ///
  /// Takes precedence over [containerId]. The canvas is appended to this
  /// element when it is not already a child. Sizing follows the element via
  /// `ResizeObserver`, not `window.innerWidth/Height`.
  final web.Element? container;

  /// Whether to append a created canvas to `document.body` when no container
  /// is supplied.
  final bool appendToBody;

  /// Whether the runtime should emit `FrameTickMsg` on a timer at [fps].
  ///
  /// Defaults to `false` for browser hosts so an idle demo does not repaint at
  /// [fps] forever. Models that animate can set this to `true` (or implement
  /// `FrameTickModel.wantsFrameTicks`); command-driven rendering stays
  /// model-driven either way.
  final bool frameTick;

  /// Frame rate used for [frameTick] and renderer pacing (1-120).
  final int fps;

  /// Whether mouse/wheel input is captured while the canvas is focused.
  ///
  /// Defaults to `false` so wheel scrolling over an idle demo scrolls the page
  /// and no mouse `preventDefault` is applied. When enabled, mouse events are
  /// only delivered/prevented while the host is focused.
  final bool mouse;

  /// Whether DOM `paste` events are wrapped as bracketed paste so the runtime
  /// delivers a single `PasteMsg`.
  ///
  /// When `false`, pasted text is forwarded as raw UTF-8 key input. Defaults
  /// to `true`.
  final bool bracketedPaste;

  /// Whether the canvas should take keyboard focus as soon as the host starts.
  final bool autofocus;

  /// Whether Tab / Shift+Tab should be captured by the demo.
  ///
  /// Defaults to `false`: Tab is delivered to the model but not
  /// `preventDefault`-ed, so keyboard users can move focus out of the demo.
  final bool captureTab;
}

/// Handle for a scoped browser-hosted [Model] started by
/// [startBrowserProgram].
///
/// The host owns one canvas inside its container element. Keyboard listeners
/// live on that canvas and only act while it is focused; no document/window
/// key listeners or page-level `preventDefault` are installed.
abstract interface class BrowserProgramHandle {
  /// The canvas created or adopted by this host.
  web.HTMLCanvasElement get canvas;

  /// Completes when the first frame has been painted, or when the host exits
  /// before painting anything (check [isReady] to distinguish).
  Future<void> get ready;

  /// Whether [ready] completed because a frame was painted.
  bool get isReady;

  /// Completes when the program has exited and its DOM/timers are torn down.
  ///
  /// Completes with an error if the program runtime failed.
  Future<void> get exited;

  /// Whether the canvas currently holds keyboard focus.
  bool get isFocused;

  /// Moves keyboard focus to the canvas.
  void focus();

  /// Removes keyboard focus from the canvas.
  void blur();

  /// Stops the program and tears down the host.
  ///
  /// Detaches DOM listeners, disconnects the `ResizeObserver`, requests the
  /// runtime shutdown, and removes the canvas from the document. Safe to call
  /// more than once; [exited] completes once runtime cleanup finishes.
  void stop();
}

/// Starts a scoped browser host for [model] and returns a lifecycle handle.
///
/// The host sizes its canvas from [BrowserRunOptions.container] / its parent
/// element via `ResizeObserver`, scopes keyboard/mouse listeners to the canvas
/// while focused, paints a first frame and signals it through
/// [BrowserProgramHandle.ready] (plus a bubbling `artisanal-ready` DOM event
/// and `data-artisanal-ready="true"` attribute on the canvas).
///
/// Use [BrowserProgramHandle.stop] to stop from outside the model; models can
/// still exit with `Cmd.quit()`. When the program exits for any reason the
/// host detaches listeners and removes its canvas.
BrowserProgramHandle startBrowserProgram(
  Model model, {
  BrowserRunOptions options = const BrowserRunOptions(),
}) {
  final canvas = _resolveCanvas(options);
  final container = _resolveContainer(options);
  final sizingTarget = _resolveSizingTarget(container, canvas);
  final context = canvas.getContext('2d');
  if (context == null) {
    throw StateError('Could not acquire a 2D canvas context for the browser host.');
  }
  final canvasRenderer = CanvasTerminalRenderer(
    context,
    fontSize: options.fontSize,
    fontFamily: options.fontFamily,
  )..measureFont();
  final host = _BrowserProgramHost._(
    model,
    options,
    canvas,
    container,
    sizingTarget,
    canvasRenderer,
  );
  host._start();
  return host;
}

/// Runs a [Model] in the browser, rendering to an HTML5 canvas element.
///
/// Compatibility wrapper over [startBrowserProgram]: it starts a scoped host
/// and awaits [BrowserProgramHandle.exited]. Prefer [startBrowserProgram] when
/// you need `stop()`, focus control, a first-frame `ready` signal, or multiple
/// demos per page.
Future<void> runBrowserProgram(
  Model model, {
  BrowserRunOptions options = const BrowserRunOptions(),
}) {
  return startBrowserProgram(model, options: options).exited;
}

web.HTMLCanvasElement _resolveCanvas(BrowserRunOptions options) {
  final id = options.canvasId;
  if (id == null) {
    return web.document.createElement('canvas') as web.HTMLCanvasElement;
  }
  final element = web.document.getElementById(id);
  if (element == null) {
    throw StateError('No element with id "$id" for BrowserRunOptions.canvasId.');
  }
  if (element.tagName.toLowerCase() != 'canvas') {
    throw StateError('Element "$id" is not a <canvas> element.');
  }
  return element as web.HTMLCanvasElement;
}

web.Element? _resolveContainer(BrowserRunOptions options) {
  if (options.container != null) return options.container;
  final id = options.containerId;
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

final class _BrowserProgramHost implements BrowserProgramHandle {
  _BrowserProgramHost._(
    this._model,
    this._options,
    this._canvas,
    this._container,
    this._sizingTarget,
    this._canvasRenderer,
  ) {
    if (!_canvas.hasAttribute('tabindex')) {
      _canvas.setAttribute('tabindex', '0');
    }
    _canvas.removeAttribute('data-artisanal-ready');
    _canvas.removeAttribute('data-artisanal-focused');
    _canvas.style.display = 'block';

    // Measure the host before inserting the canvas so an auto-sized container
    // is not inflated by the canvas' default 300x150 intrinsic box.
    final initialMeasured = _measureSizingTarget();
    _applyLayout(_layoutFor(initialMeasured), notify: false);

    if (_container != null) {
      if (!identical(_canvas.parentElement, _container)) {
        _container.appendChild(_canvas);
      }
    } else if (_options.appendToBody && _canvas.parentNode == null) {
      web.document.body?.appendChild(_canvas);
    }

    _backend = WebTerminalBackend(
      initialSize: (width: _cols, height: _rows),
    );
    _terminal = BackendTerminal(_backend);
    _renderer = WebUltravioletRenderer(
      terminal: _terminal,
      options: TuiRendererOptions(
        fps: _options.fps,
        altScreen: false,
        hideCursor: true,
      ),
      canvasRenderer: _canvasRenderer,
      onPainted: _markPainted,
    );

    _attachListeners();
    if (_options.autofocus) {
      _canvas.focus(web.FocusOptions(preventScroll: true));
    }
  }

  final Model _model;
  final BrowserRunOptions _options;
  final web.HTMLCanvasElement _canvas;
  final web.Element? _container;
  final web.Element _sizingTarget;
  final CanvasTerminalRenderer _canvasRenderer;

  late final WebTerminalBackend _backend;
  late final BackendTerminal _terminal;
  late final WebUltravioletRenderer _renderer;
  late final web.ResizeObserver _resizeObserver;
  late final web.EventListener _onFocus;
  late final web.EventListener _onBlur;
  late final web.EventListener _onKeyDown;
  late final web.EventListener _onMouseDown;
  late final web.EventListener _onMouseUp;
  late final web.EventListener _onMouseMove;
  late final web.EventListener _onWheel;
  late final web.EventListener _onPaste;
  late final web.EventListener _onBeforeUnload;

  final Completer<void> _readyCompleter = Completer<void>();
  final Completer<void> _exitedCompleter = Completer<void>();

  bool _focused = false;
  bool _painted = false;
  bool _stopped = false;
  bool _tornDown = false;
  int _activeMouseButton = -1;

  int _cols = 0;
  int _rows = 0;
  double _pixelWidth = 0;
  double _pixelHeight = 0;
  double _scale = 1;

  @override
  web.HTMLCanvasElement get canvas => _canvas;

  @override
  Future<void> get ready => _readyCompleter.future;

  @override
  bool get isReady => _painted;

  @override
  Future<void> get exited => _exitedCompleter.future;

  @override
  bool get isFocused => _focused;

  @override
  void focus() {
    if (_stopped) return;
    _canvas.focus(web.FocusOptions(preventScroll: true));
  }

  @override
  void blur() {
    _canvas.blur();
  }

  @override
  void stop() {
    if (_stopped) return;
    _stopped = true;
    _teardownDom();
    if (!_exitedCompleter.isCompleted) {
      _backend.requestShutdown();
    }
  }

  void _start() {
    unawaited(_run());
  }

  Future<void> _run() async {
    Object? error;
    StackTrace? stackTrace;
    try {
      await runProgram<Model>(
        _model,
        options: ProgramOptions(
          frameTick: _options.frameTick,
          fps: _options.fps,
          mouse: _options.mouse,
          bracketedPaste: _options.bracketedPaste,
          useUltravioletInputDecoder: true,
        ),
        host: null,
        terminal: _terminal,
        renderer: _renderer,
      );
    } catch (e, st) {
      error = e;
      stackTrace = st;
    } finally {
      _stopped = true;
      _teardownDom();
      if (!_readyCompleter.isCompleted) {
        _readyCompleter.complete();
      }
      _backend.dispose();
      if (!_exitedCompleter.isCompleted) {
        if (error != null) {
          _exitedCompleter.completeError(error, stackTrace);
        } else {
          _exitedCompleter.complete();
        }
      }
    }
  }

  void _markPainted() {
    if (_painted || _stopped || _tornDown) return;
    _painted = true;
    _canvas.setAttribute('data-artisanal-ready', 'true');
    _canvas.dispatchEvent(
      web.CustomEvent(
        'artisanal-ready',
        web.CustomEventInit(bubbles: true, composed: true),
      ),
    );
    if (!_readyCompleter.isCompleted) {
      _readyCompleter.complete();
    }
  }

  void _attachListeners() {
    _onFocus = ((web.Event _) {
      if (_stopped) return;
      _focused = true;
      _canvas.setAttribute('data-artisanal-focused', 'true');
    }).toJS;

    _onBlur = ((web.Event _) {
      _focused = false;
      _canvas.removeAttribute('data-artisanal-focused');
    }).toJS;

    _onKeyDown = ((web.Event event) {
      if (!_focused || _stopped) return;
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
      if (ke.key == 'Tab' && !_options.captureTab) {
        _backend.addInput(bytes);
        return;
      }
      event.preventDefault();
      event.stopPropagation();
      _backend.addInput(bytes);
    }).toJS;

    _onMouseDown = ((web.Event event) {
      if (_stopped) return;
      _canvas.focus(web.FocusOptions(preventScroll: true));
      if (!_options.mouse || !_focused) return;
      final mouse = event as web.MouseEvent;
      event.preventDefault();
      event.stopPropagation();
      _activeMouseButton = mouse.button;
      final position = _mouseCellPosition(mouse, _canvas, _canvasRenderer);
      final cb = _mouseButtonCode(mouse.button) + _mouseModifiers(mouse);
      _backend.addInput(
        _encodeMouseEvent(
          cb: cb,
          col: position.col,
          row: position.row,
          release: false,
        ),
      );
    }).toJS;

    _onMouseUp = ((web.Event event) {
      if (_stopped || !_options.mouse || !_focused) return;
      if (_activeMouseButton < 0) return;
      final mouse = event as web.MouseEvent;
      event.preventDefault();
      event.stopPropagation();
      final position = _mouseCellPosition(mouse, _canvas, _canvasRenderer);
      final cb = 3 + _mouseModifiers(mouse);
      _activeMouseButton = -1;
      _backend.addInput(
        _encodeMouseEvent(
          cb: cb,
          col: position.col,
          row: position.row,
          release: true,
        ),
      );
    }).toJS;

    _onMouseMove = ((web.Event event) {
      if (_stopped || !_options.mouse || !_focused) return;
      if (_activeMouseButton < 0) return;
      final mouse = event as web.MouseEvent;
      event.preventDefault();
      event.stopPropagation();
      final position = _mouseCellPosition(mouse, _canvas, _canvasRenderer);
      final cb =
          32 +
          _mouseButtonCode(_activeMouseButton) +
          _mouseModifiers(mouse);
      _backend.addInput(
        _encodeMouseEvent(
          cb: cb,
          col: position.col,
          row: position.row,
          release: false,
        ),
      );
    }).toJS;

    _onWheel = ((web.Event event) {
      if (_stopped || !_options.mouse || !_focused) return;
      final wheel = event as web.WheelEvent;
      event.preventDefault();
      event.stopPropagation();
      if (wheel.deltaY == 0) return;
      final ticks = math.max(1, (wheel.deltaY.abs() / 40).round());
      for (var i = 0; i < ticks; i++) {
        _backend.addInput(_encodeWheelEvent(wheel, _canvas, _canvasRenderer));
      }
    }).toJS;

    _onPaste = ((web.Event event) {
      if (_stopped || !_focused) return;
      final paste = event as web.ClipboardEvent;
      final text = paste.clipboardData?.getData('text/plain') ?? '';
      if (text.isEmpty) return;
      event.preventDefault();
      event.stopPropagation();
      _backend.addInput(
        encodeBrowserPaste(text, bracketedPaste: _options.bracketedPaste),
      );
    }).toJS;

    _onBeforeUnload = ((web.Event _) {
      _backend.requestShutdown();
    }).toJS;

    _canvas.addEventListener('focus', _onFocus);
    _canvas.addEventListener('blur', _onBlur);
    _canvas.addEventListener('keydown', _onKeyDown);
    _canvas.addEventListener('mousedown', _onMouseDown);
    _canvas.addEventListener('paste', _onPaste);
    if (_options.mouse) {
      _canvas.addEventListener('mouseup', _onMouseUp);
      _canvas.addEventListener('mousemove', _onMouseMove);
      _canvas.addEventListener(
        'wheel',
        _onWheel,
        web.AddEventListenerOptions(passive: false),
      );
    }
    web.window.addEventListener('beforeunload', _onBeforeUnload);

    // Sizing follows the host element's content box, not the window.
    _resizeObserver = web.ResizeObserver(
      ((JSArray<web.ResizeObserverEntry> entries, web.ResizeObserver observer) {
        _handleResize();
      }).toJS,
    );
    _resizeObserver.observe(_sizingTarget);
  }

  void _teardownDom() {
    if (_tornDown) return;
    _tornDown = true;
    _focused = false;
    _activeMouseButton = -1;
    _resizeObserver.disconnect();
    _canvas.removeEventListener('focus', _onFocus);
    _canvas.removeEventListener('blur', _onBlur);
    _canvas.removeEventListener('keydown', _onKeyDown);
    _canvas.removeEventListener('mousedown', _onMouseDown);
    _canvas.removeEventListener('paste', _onPaste);
    if (_options.mouse) {
      _canvas.removeEventListener('mouseup', _onMouseUp);
      _canvas.removeEventListener('mousemove', _onMouseMove);
      _canvas.removeEventListener('wheel', _onWheel);
    }
    web.window.removeEventListener('beforeunload', _onBeforeUnload);
    _canvas.removeAttribute('data-artisanal-focused');
    _canvas.remove();
  }

  void _handleResize() {
    if (_stopped) return;
    final measured = _measureSizingTarget();
    if (measured.width <= 0 || measured.height <= 0) return;
    _applyLayout(_layoutFor(measured), notify: true);
  }

  ({double width, double height}) _measureSizingTarget() {
    if (_isRootLike(_sizingTarget)) {
      return (
        width: _sizingTarget.clientWidth.toDouble(),
        height: _sizingTarget.clientHeight.toDouble(),
      );
    }
    final style = web.window.getComputedStyle(_sizingTarget);
    final paddingX =
        _cssPx(style.getPropertyValue('padding-left')) +
        _cssPx(style.getPropertyValue('padding-right'));
    final paddingY =
        _cssPx(style.getPropertyValue('padding-top')) +
        _cssPx(style.getPropertyValue('padding-bottom'));
    return (
      width: math.max(0, _sizingTarget.clientWidth - paddingX),
      height: math.max(0, _sizingTarget.clientHeight - paddingY),
    );
  }

  _HostLayout _layoutFor(({double width, double height}) measured) {
    final cellWidth = _canvasRenderer.cellWidth > 0
        ? _canvasRenderer.cellWidth
        : 8.0;
    final cellHeight = _canvasRenderer.cellHeight > 0
        ? _canvasRenderer.cellHeight
        : 16.0;
    var width = measured.width;
    var height = measured.height;
    if (width <= 0 || height <= 0) {
      width = _defaultCols * cellWidth;
      height = _defaultRows * cellHeight;
    }
    final cols = math.max(1, (width / cellWidth).floor());
    final rows = math.max(1, (height / cellHeight).floor());
    final devicePixelRatio = web.window.devicePixelRatio;
    final scale = devicePixelRatio > 0 ? devicePixelRatio : 1.0;
    return (
      width: width,
      height: height,
      cols: cols,
      rows: rows,
      scale: scale,
    );
  }

  void _applyLayout(_HostLayout layout, {required bool notify}) {
    final gridChanged = layout.cols != _cols || layout.rows != _rows;
    final backingChanged =
        layout.width != _pixelWidth ||
        layout.height != _pixelHeight ||
        layout.scale != _scale;
    if (!gridChanged && !backingChanged) return;

    _cols = layout.cols;
    _rows = layout.rows;
    _pixelWidth = layout.width;
    _pixelHeight = layout.height;
    _scale = layout.scale;

    _canvasRenderer.resize(layout.cols, layout.rows);
    _canvasRenderer.configureViewport(
      width: layout.width,
      height: layout.height,
      devicePixelRatio: layout.scale,
    );
    _canvas.width = (layout.width * layout.scale).ceil();
    _canvas.height = (layout.height * layout.scale).ceil();
    _canvas.style.width = '${layout.width}px';
    _canvas.style.height = '${layout.height}px';

    if (!notify) return;
    if (gridChanged) {
      _backend.notifySizeChanged((width: layout.cols, height: layout.rows));
    } else if (backingChanged && _painted && !_stopped) {
      // Resizing the backing store clears the canvas even when the cell grid
      // is unchanged (e.g. DPR or sub-cell pixel size changed). Repaint the
      // last screen buffer immediately.
      unawaited(_renderer.flush());
    }
  }
}

typedef _HostLayout = ({
  double width,
  double height,
  int cols,
  int rows,
  double scale,
});

double _cssPx(String value) {
  if (value.endsWith('px')) {
    return double.tryParse(value.substring(0, value.length - 2)) ?? 0;
  }
  return double.tryParse(value) ?? 0;
}

// --- Internal helpers (adapted from bootstrap.dart) ---

const _defaultCols = 80;
const _defaultRows = 24;

int _clampMouseCell(int value, int max) {
  if (max <= 0) return 1;
  return math.max(1, math.min(value, max));
}

({int col, int row}) _mouseCellPosition(
  web.MouseEvent event,
  web.HTMLCanvasElement canvas,
  CanvasTerminalRenderer canvasRenderer,
) {
  final rect = canvas.getBoundingClientRect();
  final localX = event.clientX - rect.left;
  final localY = event.clientY - rect.top;
  return (
    col: _clampMouseCell(
      (localX / canvasRenderer.cellWidth).floor() + 1,
      canvasRenderer.width(),
    ),
    row: _clampMouseCell(
      (localY / canvasRenderer.cellHeight).floor() + 1,
      canvasRenderer.height(),
    ),
  );
}

int _mouseModifiers(web.MouseEvent event) {
  final shift = event.shiftKey ? 4 : 0;
  final alt = event.altKey ? 8 : 0;
  final ctrl = event.ctrlKey ? 16 : 0;
  return shift + alt + ctrl;
}

int _mouseButtonCode(int button) {
  return switch (button) {
    0 => 0,
    1 => 1,
    2 => 2,
    _ => 0,
  };
}

List<int> _encodeMouseEvent({
  required int cb,
  required int col,
  required int row,
  required bool release,
}) {
  final suffix = release ? 'm' : 'M';
  return utf8.encode('\x1b[<$cb;$col;$row$suffix');
}

List<int> _encodeWheelEvent(
  web.WheelEvent event,
  web.HTMLCanvasElement canvas,
  CanvasTerminalRenderer canvasRenderer,
) {
  final position = _mouseCellPosition(event, canvas, canvasRenderer);
  final direction = event.deltaY < 0 ? 64 : 65;
  final cb = direction + _mouseModifiers(event);
  return _encodeMouseEvent(
    cb: cb,
    col: position.col,
    row: position.row,
    release: false,
  );
}

