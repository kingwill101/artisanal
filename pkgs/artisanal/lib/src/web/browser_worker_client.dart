// Main-thread bridge for the Worker-hosted browser demo.
//
// The DOM-side host in this file mirrors the scoped main-thread host
// (`run_program_web.dart`): container-based sizing via ResizeObserver,
// canvas-scoped focus-gated input, B4 input encoding, and the same lifecycle
// handle. Instead of running the TEA program locally, it transfers the canvas
// into a module Worker as an OffscreenCanvas and forwards encoded input/resize
// messages over postMessage. `stop()` terminates the Worker.
import 'dart:async';
import 'dart:convert' show base64Encode, jsonDecode, jsonEncode, utf8;
import 'dart:js_interop';
import 'dart:math' as math;

import 'package:web/web.dart' as web;

import 'input_encoder.dart'
    show BrowserKeyInput, encodeBrowserKey, encodeBrowserPaste;
import 'run_program_web.dart' show BrowserProgramHandle, BrowserRunOptions;

/// Starts a Worker-hosted demo by loading [workerScriptUrl] as a module Worker.
///
/// [workerScriptUrl] must point at a module Worker bootstrap that imports the
/// demo's `dart compile wasm` `.mjs` loader and invokes `main()`, whose Dart
/// entrypoint calls `runBrowserProgramInWorker` from
/// `package:artisanal/web.dart`.
///
/// The returned [BrowserProgramHandle] mirrors the scoped main-thread host:
/// [BrowserProgramHandle.ready] / [BrowserProgramHandle.isReady] signal the
/// Worker's first painted frame (also exposed as a bubbling `artisanal-ready`
/// DOM event and `data-artisanal-ready="true"` on the canvas),
/// [BrowserProgramHandle.stop] tears down listeners and terminates the Worker,
/// and [BrowserProgramHandle.exited] resolves when the Worker exits or stops.
BrowserProgramHandle startBrowserWorkerProgram(
  String workerScriptUrl, {
  BrowserRunOptions options = const BrowserRunOptions(),
}) {
  return _WorkerBrowserProgramHost(workerScriptUrl, options);
}

typedef _WorkerMetrics = ({
  double cellWidth,
  double cellHeight,
  int cols,
  int rows,
});

typedef _WorkerLayout = ({
  double width,
  double height,
  double scale,
});

web.HTMLCanvasElement _resolveCanvas(BrowserRunOptions options) {
  final id = options.canvasId;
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

int _mouseButtonCode(int button) {
  return switch (button) {
    0 => 0,
    1 => 1,
    2 => 2,
    _ => 0,
  };
}

int _mouseModifiers(web.MouseEvent event) {
  final shift = event.shiftKey ? 4 : 0;
  final alt = event.altKey ? 8 : 0;
  final ctrl = event.ctrlKey ? 16 : 0;
  return shift + alt + ctrl;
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

const _defaultCols = 80;
const _defaultRows = 24;
const _fallbackCellWidth = 8.0;
const _fallbackCellHeight = 16.0;

final class _WorkerBrowserProgramHost implements BrowserProgramHandle {
  _WorkerBrowserProgramHost(this._workerScriptUrl, this._options)
    : _canvas = _resolveCanvas(_options),
      _container = _resolveContainer(_options) {
    _sizingTarget = _resolveSizingTarget(_container, _canvas);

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

    final worker = web.Worker(
      _workerScriptUrl.toJS,
      web.WorkerOptions(type: 'module'),
    );
    _worker = worker;
    _onMessage = ((web.Event event) {
      _handleWorkerMessage(event as web.MessageEvent);
    }).toJS;
    _onWorkerError = ((web.Event event) {
      final error = event as web.ErrorEvent;
      _fail(StateError('Worker error: ${error.message}'), StackTrace.current);
    }).toJS;
    _onMessageError = ((web.Event _) {
      _fail(
        StateError('Worker message could not be deserialized.'),
        StackTrace.current,
      );
    }).toJS;
    worker.addEventListener('message', _onMessage);
    worker.addEventListener('error', _onWorkerError);
    worker.addEventListener('messageerror', _onMessageError);

    _attachListeners();
    if (_options.autofocus) {
      _canvas.focus(web.FocusOptions(preventScroll: true));
    }
  }

  final String _workerScriptUrl;
  final BrowserRunOptions _options;
  final web.HTMLCanvasElement _canvas;
  final web.Element? _container;
  late final web.Element _sizingTarget;

  late final web.Worker _worker;
  late final JSFunction _onMessage;
  late final JSFunction _onWorkerError;
  late final JSFunction _onMessageError;
  late final web.ResizeObserver _resizeObserver;
  late final JSFunction _onFocus;
  late final JSFunction _onBlur;
  late final JSFunction _onKeyDown;
  late final JSFunction _onMouseDown;
  late final JSFunction _onMouseUp;
  late final JSFunction _onMouseMove;
  late final JSFunction _onWheel;
  late final JSFunction _onPaste;
  late final JSFunction _onBeforeUnload;

  final Completer<void> _readyCompleter = Completer<void>();
  final Completer<void> _exitedCompleter = Completer<void>();

  _WorkerMetrics? _metrics;
  bool _focused = false;
  bool _painted = false;
  bool _stopped = false;
  bool _tornDown = false;
  bool _terminated = false;
  bool _initSent = false;
  bool _transferred = false;
  int _activeMouseButton = -1;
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
    _terminateWorker();
    _teardownDom();
    if (!_readyCompleter.isCompleted) _readyCompleter.complete();
    if (!_exitedCompleter.isCompleted) _exitedCompleter.complete();
  }

  void _handleWorkerMessage(web.MessageEvent event) {
    if (_stopped || _tornDown) return;
    final data = event.data;
    if (data == null || !data.typeofEquals('string')) return;
    final Map<String, Object?> message;
    try {
      message = (jsonDecode((data as JSString).toDart) as Map)
          .cast<String, Object?>();
    } catch (_) {
      return;
    }
    switch (message['type']) {
      case 'worker-ready':
        _sendInit();
      case 'metrics':
        _metrics = (
          cellWidth: (message['cellWidth'] as num?)?.toDouble() ?? 0,
          cellHeight: (message['cellHeight'] as num?)?.toDouble() ?? 0,
          cols: (message['cols'] as num?)?.toInt() ?? 0,
          rows: (message['rows'] as num?)?.toInt() ?? 0,
        );
      case 'ready':
        _markPainted();
      case 'exit':
        _finishNormal();
      case 'error':
        _fail(
          StateError(message['message'] as String? ?? 'Worker program failed.'),
          message['stack'] == null
              ? StackTrace.current
              : StackTrace.fromString(message['stack'] as String),
        );
    }
  }

  void _sendInit() {
    if (_initSent || _stopped) return;
    _initSent = true;
    try {
      _postJson({
        'type': 'init',
        'width': _pixelWidth,
        'height': _pixelHeight,
        'devicePixelRatio': _scale,
        'fontSize': _options.fontSize,
        'fontFamily': _options.fontFamily,
        'fps': _options.fps,
        'frameTick': _options.frameTick,
        'mouse': _options.mouse,
        'bracketedPaste': _options.bracketedPaste,
      });
      final offscreen = _canvas.transferControlToOffscreen();
      _transferred = true;
      _worker.postMessage(offscreen, <JSObject>[offscreen].toJS);
    } catch (error, stackTrace) {
      _fail(error, stackTrace);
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
    if (!_readyCompleter.isCompleted) _readyCompleter.complete();
  }

  void _finishNormal() {
    if (_stopped) return;
    _stopped = true;
    _terminateWorker();
    _teardownDom();
    if (!_readyCompleter.isCompleted) _readyCompleter.complete();
    if (!_exitedCompleter.isCompleted) _exitedCompleter.complete();
  }

  void _fail(Object error, StackTrace stackTrace) {
    if (_stopped && _exitedCompleter.isCompleted) return;
    _stopped = true;
    _terminateWorker();
    _teardownDom();
    if (!_readyCompleter.isCompleted) _readyCompleter.complete();
    if (!_exitedCompleter.isCompleted) {
      _exitedCompleter.completeError(error, stackTrace);
    }
  }

  void _terminateWorker() {
    if (_terminated) return;
    _terminated = true;
    try {
      _worker.removeEventListener('message', _onMessage);
      _worker.removeEventListener('error', _onWorkerError);
      _worker.removeEventListener('messageerror', _onMessageError);
    } catch (_) {}
    try {
      _worker.terminate();
    } catch (_) {}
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
      if (ke.key == 'Tab' && !_options.captureTab) {
        _sendBytes(bytes);
        return;
      }
      event.preventDefault();
      event.stopPropagation();
      _sendBytes(bytes);
    }).toJS;

    _onMouseDown = ((web.Event event) {
      if (_stopped) return;
      _canvas.focus(web.FocusOptions(preventScroll: true));
      if (!_options.mouse || !_focused) return;
      final mouse = event as web.MouseEvent;
      final position = _mouseCellPosition(mouse);
      if (position == null) return;
      event.preventDefault();
      event.stopPropagation();
      _activeMouseButton = mouse.button;
      final cb = _mouseButtonCode(mouse.button) + _mouseModifiers(mouse);
      _sendBytes(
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
      final position = _mouseCellPosition(mouse);
      _activeMouseButton = -1;
      if (position == null) return;
      event.preventDefault();
      event.stopPropagation();
      _sendBytes(
        _encodeMouseEvent(
          cb: 3 + _mouseModifiers(mouse),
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
      final position = _mouseCellPosition(mouse);
      if (position == null) return;
      event.preventDefault();
      event.stopPropagation();
      final cb =
          32 +
          _mouseButtonCode(_activeMouseButton) +
          _mouseModifiers(mouse);
      _sendBytes(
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
      final position = _mouseCellPosition(wheel);
      if (position == null) return;
      event.preventDefault();
      event.stopPropagation();
      if (wheel.deltaY == 0) return;
      final ticks = math.max(1, (wheel.deltaY.abs() / 40).round());
      final direction = wheel.deltaY < 0 ? 64 : 65;
      final cb = direction + _mouseModifiers(wheel);
      final bytes = _encodeMouseEvent(
        cb: cb,
        col: position.col,
        row: position.row,
        release: false,
      );
      for (var i = 0; i < ticks; i++) {
        _sendBytes(bytes);
      }
    }).toJS;

    _onPaste = ((web.Event event) {
      if (_stopped || !_focused) return;
      final paste = event as web.ClipboardEvent;
      final text = paste.clipboardData?.getData('text/plain') ?? '';
      if (text.isEmpty) return;
      event.preventDefault();
      event.stopPropagation();
      _sendBytes(
        encodeBrowserPaste(text, bracketedPaste: _options.bracketedPaste),
      );
    }).toJS;

    _onBeforeUnload = ((web.Event _) {
      _terminateWorker();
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

  _WorkerLayout _layoutFor(({double width, double height}) measured) {
    var width = measured.width;
    var height = measured.height;
    if (width <= 0 || height <= 0) {
      width = _defaultCols * _fallbackCellWidth;
      height = _defaultRows * _fallbackCellHeight;
    }
    final devicePixelRatio = web.window.devicePixelRatio;
    final scale = devicePixelRatio > 0 ? devicePixelRatio : 1.0;
    return (width: width, height: height, scale: scale);
  }

  void _applyLayout(_WorkerLayout layout, {required bool notify}) {
    final changed =
        layout.width != _pixelWidth ||
        layout.height != _pixelHeight ||
        layout.scale != _scale;
    if (!changed) return;
    _pixelWidth = layout.width;
    _pixelHeight = layout.height;
    _scale = layout.scale;

    if (!_transferred) {
      _canvas.width = math.max(1, (layout.width * layout.scale).ceil());
      _canvas.height = math.max(1, (layout.height * layout.scale).ceil());
    }
    _canvas.style.width = '${layout.width}px';
    _canvas.style.height = '${layout.height}px';

    if (!notify || !_initSent) return;
    _postJson({
      'type': 'resize',
      'width': layout.width,
      'height': layout.height,
      'devicePixelRatio': layout.scale,
    });
  }

  void _sendBytes(List<int> bytes) {
    if (_stopped || !_initSent || bytes.isEmpty) return;
    _postJson({'type': 'input', 'bytes': base64Encode(bytes)});
  }

  void _postJson(Map<String, Object?> message) {
    _worker.postMessage(jsonEncode(message).toJS);
  }

  ({int col, int row})? _mouseCellPosition(web.MouseEvent event) {
    final metrics = _metrics;
    if (metrics == null ||
        metrics.cellWidth <= 0 ||
        metrics.cellHeight <= 0 ||
        metrics.cols <= 0 ||
        metrics.rows <= 0) {
      return null;
    }
    final rect = _canvas.getBoundingClientRect();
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
