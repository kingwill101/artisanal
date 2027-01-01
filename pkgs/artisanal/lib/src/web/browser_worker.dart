// Dedicated Worker side of the browser Worker host.
//
// DOM-free: this file never touches `document` or `window`. It runs inside a
// dedicated module Worker, paints to an OffscreenCanvas transferred from the
// main thread, and receives encoded terminal input/resize messages over
// `postMessage`. See `browser_worker_client.dart` for the main-thread bridge.
import 'dart:async';
import 'dart:convert' show base64Decode, jsonDecode, jsonEncode;
import 'dart:js_interop';
import 'dart:math' as math;

import 'package:ultraviolet/web.dart' show CanvasTerminalRenderer;
import 'package:web/web.dart' as web;

import '../terminal/backend.dart' show BackendTerminal, TerminalDimensions;
import '../tui/model.dart' show Model;
import '../tui/program.dart' show runProgram;
import '../tui/program_option.dart' show ProgramConfig, ProgramOption;
import '../tui/renderer.dart' show TuiRendererOptions;
import 'backend_web.dart' show WebTerminalBackend;
import 'browser_program_options.dart';
import 'renderer_web.dart' show WebUltravioletRenderer;

/// Runs [model] inside a dedicated browser Web Worker.
///
/// Call this from a Worker entrypoint's `main()`. The Worker renders through an
/// `OffscreenCanvas` transferred from the main thread and receives encoded
/// input/resize messages over `postMessage`. Drive it from the page with
/// `startBrowserWorkerProgram` from `package:artisanal/web.dart`.
///
/// The Worker uses the same `Program`, `WebTerminalBackend`, and
/// `WebUltravioletRenderer` stack as the main-thread host. It never touches
/// `document` or `window`.
Future<void> runBrowserProgramInWorker(
  Model model, {
  List<ProgramOption> packageDefaults = const [],
  List<ProgramOption> options = const [],
}) {
  return _WorkerChannel(_workerScope, model, packageDefaults, options).start();
}

@JS('self')
external web.DedicatedWorkerGlobalScope get _workerScope;

final class _WorkerChannel {
  _WorkerChannel(
    this._scope,
    this._model,
    this._packageDefaults,
    this._options,
  );

  final web.DedicatedWorkerGlobalScope _scope;
  final Model _model;
  final List<ProgramOption> _packageDefaults;
  final List<ProgramOption> _options;

  Map<String, Object?>? _config;
  web.OffscreenCanvas? _offscreen;
  bool _started = false;

  WebTerminalBackend? _backend;
  BackendTerminal? _terminal;
  WebUltravioletRenderer? _renderer;
  CanvasTerminalRenderer? _canvasRenderer;
  int _cols = 80;
  int _rows = 24;
  final Completer<void> _done = Completer<void>();

  late final JSFunction _messageListener = ((web.Event event) {
    _onMessage(event);
  }).toJS;

  Future<void> start() async {
    _scope.addEventListener('message', _messageListener);
    _post({'type': 'worker-ready'});
    await _done.future;
  }

  void _onMessage(web.Event event) {
    try {
      final messageEvent = event as web.MessageEvent;
      final data = messageEvent.data;
      if (data == null) return;
      if (data.typeofEquals('string')) {
        _handleJsonText((data as JSString).toDart);
        return;
      }
      // The second init message carries the transferred OffscreenCanvas.
      _offscreen = data as web.OffscreenCanvas;
      _tryStart();
    } catch (error, stackTrace) {
      _fail(error, stackTrace);
    }
  }

  void _handleJsonText(String text) {
    final Map<String, Object?> message;
    try {
      message = (jsonDecode(text) as Map).cast<String, Object?>();
    } catch (_) {
      return;
    }
    switch (message['type']) {
      case 'init':
        _config = message;
        _tryStart();
      case 'input':
        final encoded = message['bytes'];
        if (encoded is String && encoded.isNotEmpty) {
          try {
            _backend?.addInput(base64Decode(encoded));
          } catch (_) {}
        }
      case 'resize':
        _handleResize(message);
      case 'stop':
        _backend?.requestShutdown();
    }
  }

  void _tryStart() {
    if (_started) return;
    final config = _config;
    final offscreen = _offscreen;
    if (config == null || offscreen == null) return;
    _started = true;

    try {
      final rawContext = offscreen.getContext('2d');
      if (rawContext == null) {
        throw StateError('Unable to acquire an OffscreenCanvas 2D context.');
      }
      final fontSize = (config['fontSize'] as num?)?.toDouble() ?? 14;
      final fontFamily = config['fontFamily'] as String? ?? 'monospace';
      final programConfig = _resolveProgramConfig(config);

      final canvasRenderer = CanvasTerminalRenderer(
        rawContext,
        fontSize: fontSize,
        fontFamily: fontFamily,
      );
      canvasRenderer.measureFont();
      _canvasRenderer = canvasRenderer;

      final initial = _applyViewport(
        offscreen,
        canvasRenderer,
        width: (config['width'] as num?)?.toDouble() ?? 0,
        height: (config['height'] as num?)?.toDouble() ?? 0,
        devicePixelRatio:
            (config['devicePixelRatio'] as num?)?.toDouble() ?? 1.0,
      );
      _cols = initial.width;
      _rows = initial.height;

      final backend = WebTerminalBackend(initialSize: initial);
      final terminal = BackendTerminal(backend);
      final renderer = WebUltravioletRenderer(
        terminal: terminal,
        options: TuiRendererOptions(
          fps: programConfig.fps,
          altScreen: false,
          hideCursor: programConfig.hideCursor,
          ansiCompress: programConfig.ansiCompress,
        ),
        canvasRenderer: canvasRenderer,
        onPainted: _onFirstFrame,
      );
      _backend = backend;
      _terminal = terminal;
      _renderer = renderer;

      _postMetrics();
      unawaited(_run(programConfig));
    } catch (error, stackTrace) {
      _fail(error, stackTrace);
    }
  }

  ProgramConfig _resolveProgramConfig(Map<String, Object?> initMessage) {
    final encoded = initMessage['programConfig'];
    if (encoded == null) {
      // Backward-compatible fallback for a Worker init message without the
      // encoded config: BrowserRunOptions defaults.
      return resolveBrowserProgramConfig(
        frameTick: false,
        fps: 60,
        mouse: false,
        bracketedPaste: true,
        packageDefaults: _packageDefaults,
        options: _options,
      );
    }
    final resolvedOptions = decodeBrowserWorkerProgramConfig(
      (encoded as Map).cast<String, Object?>(),
    );
    return ProgramConfig.resolve(
      hostDefaults: resolvedOptions,
      packageDefaults: _packageDefaults,
      options: _options,
    );
  }

  Future<void> _run(ProgramConfig config) async {
    try {
      await runProgram(
        _model,
        config: config,
        host: null,
        terminal: _terminal,
        renderer: _renderer,
      );
      _post({'type': 'exit'});
    } catch (error, stackTrace) {
      _post({
        'type': 'error',
        'message': error.toString(),
        'stack': stackTrace.toString(),
      });
    } finally {
      if (!_done.isCompleted) _done.complete();
    }
  }

  void _onFirstFrame() {
    _post({'type': 'ready'});
  }

  void _handleResize(Map<String, Object?> message) {
    final renderer = _renderer;
    final canvasRenderer = _canvasRenderer;
    final offscreen = _offscreen;
    final backend = _backend;
    if (renderer == null ||
        canvasRenderer == null ||
        offscreen == null ||
        backend == null) {
      return;
    }
    final width = (message['width'] as num?)?.toDouble() ?? 0;
    final height = (message['height'] as num?)?.toDouble() ?? 0;
    if (width <= 0 || height <= 0) return;
    final dpr = (message['devicePixelRatio'] as num?)?.toDouble() ?? 1.0;
    final size = _applyViewport(
      offscreen,
      canvasRenderer,
      width: width,
      height: height,
      devicePixelRatio: dpr,
    );
    _postMetrics();
    if (size.width != _cols || size.height != _rows) {
      _cols = size.width;
      _rows = size.height;
      backend.notifySizeChanged(size);
    } else {
      unawaited(renderer.flush());
    }
  }

  TerminalDimensions _applyViewport(
    web.OffscreenCanvas offscreen,
    CanvasTerminalRenderer canvasRenderer, {
    required double width,
    required double height,
    required double devicePixelRatio,
  }) {
    final cellWidth = canvasRenderer.cellWidth;
    final cellHeight = canvasRenderer.cellHeight;
    final scale = devicePixelRatio > 0 ? devicePixelRatio : 1.0;
    double cssWidth;
    double cssHeight;
    int cols;
    int rows;
    if (width <= 0 || height <= 0) {
      cols = 80;
      rows = 24;
      cssWidth = cols * cellWidth;
      cssHeight = rows * cellHeight;
    } else {
      cssWidth = width;
      cssHeight = height;
      cols = math.max(1, (cssWidth / cellWidth).floor());
      rows = math.max(1, (cssHeight / cellHeight).floor());
    }
    canvasRenderer.resize(cols, rows);
    canvasRenderer.configureViewport(
      width: cssWidth,
      height: cssHeight,
      devicePixelRatio: scale,
    );
    offscreen.width = math.max(1, (cssWidth * scale).ceil());
    offscreen.height = math.max(1, (cssHeight * scale).ceil());
    return (width: cols, height: rows);
  }

  void _postMetrics() {
    final canvasRenderer = _canvasRenderer;
    if (canvasRenderer == null) return;
    _post({
      'type': 'metrics',
      'cellWidth': canvasRenderer.cellWidth,
      'cellHeight': canvasRenderer.cellHeight,
      'cols': canvasRenderer.width(),
      'rows': canvasRenderer.height(),
    });
  }

  void _post(Map<String, Object?> message) {
    _scope.postMessage(jsonEncode(message).toJS);
  }

  void _fail(Object error, StackTrace stackTrace) {
    _post({
      'type': 'error',
      'message': error.toString(),
      'stack': stackTrace.toString(),
    });
    if (!_done.isCompleted) _done.complete();
  }
}
