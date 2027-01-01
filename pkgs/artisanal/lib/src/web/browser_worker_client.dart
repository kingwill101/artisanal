// Main-thread bridge for the Worker-hosted browser demo.
//
// DOM sizing, focus-gated input, and teardown wiring are shared with the
// scoped main-thread host (`run_program_web.dart`) through
// `browser_host_binding.dart`. Instead of running the TEA program locally, this
// bridge transfers the canvas into a module Worker as an OffscreenCanvas and
// forwards encoded input/resize messages over postMessage. `stop()` terminates
// the Worker.
import 'dart:async';
import 'dart:convert' show base64Encode, jsonDecode, jsonEncode;
import 'dart:js_interop';
import 'dart:math' as math;

import 'package:web/web.dart' as web;

import '../tui/program_option.dart' show ProgramConfig, ProgramOption;
import 'browser_host_binding.dart';
import 'browser_program_options.dart';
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
  BrowserRunOptions browserOptions = const BrowserRunOptions(),
  List<ProgramOption> packageDefaults = const [],
  List<ProgramOption> options = const [],
}) {
  final config = resolveBrowserProgramConfig(
    frameTick: browserOptions.frameTick,
    fps: browserOptions.fps,
    mouse: browserOptions.mouse,
    bracketedPaste: browserOptions.bracketedPaste,
    packageDefaults: packageDefaults,
    options: options,
  );
  final encodedConfig = encodeBrowserWorkerProgramConfig(config);
  return _WorkerBrowserProgramHost(
    workerScriptUrl,
    browserOptions,
    config,
    encodedConfig,
  );
}

typedef _WorkerLayout = ({double width, double height, double scale});

const _defaultCols = 80;
const _defaultRows = 24;
const _fallbackCellWidth = 8.0;
const _fallbackCellHeight = 16.0;

final class _WorkerBrowserProgramHost implements BrowserProgramHandle {
  _WorkerBrowserProgramHost(
    this._workerScriptUrl,
    this._browserOptions,
    ProgramConfig config,
    this._encodedConfig,
  ) : _binding = BrowserHostBinding(
        elements: resolveBrowserHostElements(
          canvasId: _browserOptions.canvasId,
          containerId: _browserOptions.containerId,
          container: _browserOptions.container,
        ),
        appendToBody: _browserOptions.appendToBody,
        mouse: config.mouse,
        bracketedPaste: config.bracketedPaste,
        captureTab: _browserOptions.captureTab,
        autofocus: _browserOptions.autofocus,
      ) {
    // Measure the host before inserting the canvas so an auto-sized container
    // is not inflated by the canvas' default 300x150 intrinsic box.
    final initialMeasured = _binding.measureSizingTarget();
    _applyLayout(_layoutFor(initialMeasured), notify: false);
    _binding.mount();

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

    _binding.attach(
      onBytes: _sendBytes,
      onResize: _handleResize,
      metricsProvider: () => _metrics,
      onBeforeUnload: _terminateWorker,
    );
  }

  final String _workerScriptUrl;
  final BrowserRunOptions _browserOptions;
  final Map<String, Object?> _encodedConfig;
  final BrowserHostBinding _binding;

  web.HTMLCanvasElement get _canvas => _binding.canvas;

  late final web.Worker _worker;
  late final JSFunction _onMessage;
  late final JSFunction _onWorkerError;
  late final JSFunction _onMessageError;

  final Completer<void> _readyCompleter = Completer<void>();
  final Completer<void> _exitedCompleter = Completer<void>();

  BrowserMouseMetrics? _metrics;
  bool _painted = false;
  bool _stopped = false;
  bool _tornDown = false;
  bool _terminated = false;
  bool _initSent = false;
  bool _transferred = false;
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
  bool get isFocused => _binding.isFocused;

  @override
  void focus() {
    if (_stopped) return;
    _binding.focus();
  }

  @override
  void blur() {
    _binding.blur();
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
        'fontSize': _browserOptions.fontSize,
        'fontFamily': _browserOptions.fontFamily,
        'programConfig': _encodedConfig,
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

  void _teardownDom() {
    if (_tornDown) return;
    _tornDown = true;
    _binding.teardown();
  }

  void _handleResize() {
    if (_stopped) return;
    final measured = _binding.measureSizingTarget();
    if (measured.width <= 0 || measured.height <= 0) return;
    _applyLayout(_layoutFor(measured), notify: true);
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
}
