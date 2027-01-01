import 'dart:async';
import 'dart:math' as math;

import 'package:ultraviolet/web.dart' show CanvasTerminalRenderer;
import 'package:web/web.dart' as web;

import '../terminal/backend.dart' show BackendTerminal;
import '../tui/model.dart' show Model;
import '../tui/program.dart' show runProgram;
import '../tui/program_option.dart' show ProgramConfig, ProgramOption;
import '../tui/renderer.dart' show TuiRendererOptions;
import 'backend_web.dart' show WebTerminalBackend;
import 'browser_host_binding.dart';
import 'browser_program_options.dart';
import 'browser_terminal_session.dart';
import 'renderer_web.dart' show WebUltravioletRenderer;

// Main-thread scoped host. Worker-per-demo hosting lives in
// `browser_worker.dart` (Worker side) and `browser_worker_client.dart`
// (main-thread bridge) and reuses the same runtime/renderer stack.
// Deferred follow-ups:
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
  final binding = BrowserHostBinding(
    elements: resolveBrowserHostElements(
      canvasId: browserOptions.canvasId,
      containerId: browserOptions.containerId,
      container: browserOptions.container,
    ),
    appendToBody: browserOptions.appendToBody,
    mouse: config.mouse,
    bracketedPaste: config.bracketedPaste,
    captureTab: browserOptions.captureTab,
    autofocus: browserOptions.autofocus,
  );
  final canvas = binding.canvas;
  final context = canvas.getContext('2d');
  if (context == null) {
    throw StateError(
      'Could not acquire a 2D canvas context for the browser host.',
    );
  }
  final canvasRenderer = CanvasTerminalRenderer(
    context,
    fontSize: browserOptions.fontSize,
    fontFamily: browserOptions.fontFamily,
  )..measureFont();
  final host = _BrowserProgramHost._(model, config, binding, canvasRenderer);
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
  BrowserRunOptions browserOptions = const BrowserRunOptions(),
  List<ProgramOption> packageDefaults = const [],
  List<ProgramOption> options = const [],
}) {
  return startBrowserProgram(
    model,
    browserOptions: browserOptions,
    packageDefaults: packageDefaults,
    options: options,
  ).exited;
}

final class _BrowserProgramHost implements BrowserProgramHandle {
  _BrowserProgramHost._(
    this._model,
    this._config,
    this._binding,
    this._canvasRenderer,
  ) {
    // Measure the host before inserting the canvas so an auto-sized container
    // is not inflated by the canvas' default 300x150 intrinsic box.
    final initialMeasured = _binding.measureSizingTarget();
    _applyLayout(_layoutFor(initialMeasured), notify: false);
    _binding.mount();

    _backend = WebTerminalBackend(initialSize: (width: _cols, height: _rows));
    _terminal = BackendTerminal(_backend);
    _renderer = WebUltravioletRenderer(
      terminal: _terminal,
      options: TuiRendererOptions(
        fps: _config.fps,
        altScreen: false,
        hideCursor: _config.hideCursor,
        ansiCompress: _config.ansiCompress,
      ),
      canvasRenderer: _canvasRenderer,
      onPainted: _markPainted,
    );

    _terminalSession = BrowserTerminalSession(
      canvas: _canvas,
      canvasRenderer: _canvasRenderer,
      initialSize: (width: _cols, height: _rows),
    );

    _binding.attach(
      onBytes: (bytes) {
        _backend.addInput(bytes);
        _terminalSession?.addInput(bytes);
      },
      onResize: _handleResize,
      metricsProvider: _mouseMetrics,
      onBeforeUnload: () {
        _terminalSession?.requestShutdown();
        _backend.requestShutdown();
      },
    );
  }

  final Model _model;
  final ProgramConfig _config;
  final BrowserHostBinding _binding;
  final CanvasTerminalRenderer _canvasRenderer;

  web.HTMLCanvasElement get _canvas => _binding.canvas;

  late final WebTerminalBackend _backend;
  late final BackendTerminal _terminal;
  late final WebUltravioletRenderer _renderer;
  BrowserTerminalSession? _terminalSession;

  final Completer<void> _readyCompleter = Completer<void>();
  final Completer<void> _exitedCompleter = Completer<void>();

  bool _painted = false;
  bool _stopped = false;
  bool _tornDown = false;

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
      await _terminalSession!.runWith(
        () => runProgram<Model>(
          _model,
          config: _config,
          host: null,
          terminal: _terminal,
          renderer: _renderer,
        ),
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
      _terminalSession?.dispose();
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

  BrowserMouseMetrics _mouseMetrics() => (
    cellWidth: _canvasRenderer.cellWidth,
    cellHeight: _canvasRenderer.cellHeight,
    cols: _canvasRenderer.width(),
    rows: _canvasRenderer.height(),
  );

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
    return (width: width, height: height, cols: cols, rows: rows, scale: scale);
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
    _terminalSession?.resize(layout.cols, layout.rows);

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

const _defaultCols = 80;
const _defaultRows = 24;
