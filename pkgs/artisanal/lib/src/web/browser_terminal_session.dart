/// Browser terminal session shared by the canvas host and child terminals.
///
/// A [BrowserProgramHandle] created by `startBrowserProgram` owns one output
/// surface, its renderer, and this session. Model code running under the host
/// can construct a web `StdioTerminal` (or use the default web `Console`) and
/// have it write ANSI output into the same output surface and read the host's
/// focus-gated keyboard bytes, using the existing browser host pipeline.
///
/// The session keeps the screen interpretation in ultraviolet's
/// `TerminalScreenDriver` (the interpreter promoted from `artisanal_test`) and
/// paints the resulting cells through a pluggable ultraviolet
/// `TerminalRenderer` (canvas or DOM). It is an internal implementation detail
/// of `package:artisanal/web.dart`; embedders do not install or configure it.
library;

import 'dart:async';
import 'dart:convert' show utf8;

import 'package:ultraviolet/core.dart' show Buffer;
import 'package:ultraviolet/rendering.dart' show TerminalRenderer;
import 'package:ultraviolet/terminal.dart' show TerminalScreenDriver;
import 'package:ultraviolet/web.dart' show CanvasTerminalRenderer;
import 'package:web/web.dart' as web;

import '../terminal/backend.dart' show TerminalDimensions;

web.HTMLCanvasElement? _canvasElement(web.Element element) =>
    element.tagName.toLowerCase() == 'canvas'
    ? element as web.HTMLCanvasElement
    : null;

/// Shared screen, input, and size surface for one browser host.
final class BrowserTerminalSession {
  /// Creates a session painting through [renderer] to [outputElement].
  ///
  /// [outputElement] receives the `data-artisanal-output` attribute with the
  /// current screen text. [canvas] and [canvasRenderer] are optional
  /// convenience references to the underlying canvas surface when the host has
  /// one; they default to the corresponding inputs when those are canvas
  /// types.
  BrowserTerminalSession({
    required TerminalRenderer renderer,
    required this.outputElement,
    required ({int width, int height}) initialSize,
    web.HTMLCanvasElement? canvas,
    CanvasTerminalRenderer? canvasRenderer,
  }) : renderer = renderer,
       canvas = canvas ?? _canvasElement(outputElement),
       canvasRenderer =
           canvasRenderer ??
           (renderer is CanvasTerminalRenderer ? renderer : null),
       _cols = initialSize.width < 1 ? 1 : initialSize.width,
       _rows = initialSize.height < 1 ? 1 : initialSize.height {
    _driver = TerminalScreenDriver(columns: _cols, rows: _rows);
  }

  /// Zone key used by the browser host to make the session ambient for model
  /// code and commands executed by its [Program].
  static final Object _zoneKey = Object();

  /// Returns the session active in the current [Zone], if any.
  static BrowserTerminalSession? get current =>
      Zone.current[_zoneKey] as BrowserTerminalSession?;

  /// Runs [body] with this session visible to [current] and descendants.
  R runWith<R>(R Function() body) =>
      runZoned(body, zoneValues: <Object, Object?>{_zoneKey: this});

  /// The renderer painting cell frames for this session.
  final TerminalRenderer renderer;

  /// The DOM element receiving the `data-artisanal-output` attribute.
  final web.Element outputElement;

  /// The canvas owned by the surrounding browser host, when present.
  final web.HTMLCanvasElement? canvas;

  /// The canvas renderer owned by the host, when present.
  final CanvasTerminalRenderer? canvasRenderer;

  final StreamController<List<int>> _inputController =
      StreamController<List<int>>.broadcast();
  final StreamController<TerminalDimensions> _resizeController =
      StreamController<TerminalDimensions>.broadcast();
  final StreamController<void> _shutdownController =
      StreamController<void>.broadcast(sync: true);
  final Set<Object> _mouseOwners = <Object>{};

  late final TerminalScreenDriver _driver;
  Buffer? _buffer;
  int _cols;
  int _rows;
  bool _disposed = false;
  bool _repaintScheduled = false;
  bool _hasPainted = false;

  /// Raw keyboard/mouse/paste bytes emitted by the host binding.
  Stream<List<int>> get inputStream => _inputController.stream;

  /// Terminal cell-size changes observed by the host binding.
  Stream<TerminalDimensions> get resizeStream => _resizeController.stream;

  /// Host shutdown requests.
  Stream<void> get shutdownStream => _shutdownController.stream;

  /// Current terminal size in cells.
  TerminalDimensions get size => (width: _cols, height: _rows);

  /// Whether the session has painted at least one frame.
  bool get hasPainted => _hasPainted;

  /// Feeds host input [bytes] to child terminals.
  ///
  /// Pointer reports are only delivered while at least one child terminal has
  /// enabled mouse tracking; the canvas host enables mouse capture for its own
  /// program even when a nested prompt terminal has not requested mouse
  /// events. Without this gate a focus click would reach a prompt as a
  /// [MouseMsg] and blur its focused field.
  void addInput(List<int> bytes) {
    if (_disposed || bytes.isEmpty) return;
    if (_mouseOwners.isEmpty && _looksLikeMouseReport(bytes)) return;
    _inputController.add(bytes);
  }

  /// Records whether [owner] (a child terminal backend) wants mouse reports.
  void setMouseEnabled(Object owner, bool enabled) {
    if (_disposed) return;
    if (enabled) {
      _mouseOwners.add(owner);
    } else {
      _mouseOwners.remove(owner);
    }
  }

  static bool _looksLikeMouseReport(List<int> bytes) =>
      bytes.length >= 4 &&
      bytes[0] == 0x1b &&
      bytes[1] == 0x5b &&
      bytes[2] == 0x3c;

  /// Signals a host shutdown to child terminals.
  void requestShutdown() {
    if (_disposed) return;
    _shutdownController.add(null);
  }

  /// Applies terminal output [text] to the screen model and schedules a paint.
  ///
  /// Like a Unix tty with ONLCR enabled (Artisanal's terminal modes leave
  /// output post-processing on), every line feed advances to the next row and
  /// returns to column zero.
  void writeAnsi(String text) {
    if (_disposed || text.isEmpty) return;
    final normalized = text.contains('\n')
        ? text.replaceAll('\n', '\r\n')
        : text;
    _driver.feed(utf8.encode(normalized));
    _scheduleRepaint();
  }

  /// Paints the current screen immediately (used by terminal `flush()`).
  void flush() {
    if (_disposed) return;
    _repaintScheduled = false;
    _repaint();
  }

  /// Updates the host cell grid after the browser layout changes.
  void resize(int cols, int rows) {
    if (_disposed) return;
    final width = cols < 1 ? 1 : cols;
    final height = rows < 1 ? 1 : rows;
    if (width == _cols && height == _rows) return;
    _cols = width;
    _rows = height;
    _driver.resize(columns: width, rows: height);
    if (!_resizeController.isClosed) {
      _resizeController.add((width: width, height: height));
    }
    if (_hasPainted) {
      _repaint();
    }
  }

  /// Repaints the current screen through the host renderer.
  void repaint() {
    if (_disposed) return;
    _repaint();
  }

  void _scheduleRepaint() {
    if (_repaintScheduled) return;
    _repaintScheduled = true;
    scheduleMicrotask(() {
      _repaintScheduled = false;
      if (!_disposed) _repaint();
    });
  }

  void _repaint() {
    final snapshot = _driver.snapshot();
    final buffer = _buffer ??= Buffer.create(snapshot.columns, snapshot.rows);
    snapshot.copyToBuffer(buffer);
    renderer.render(buffer);
    _hasPainted = true;
    outputElement.setAttribute('data-artisanal-output', snapshot.text);
  }

  /// Tears down the session's streams and screen buffer.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    if (!_inputController.isClosed) _inputController.close();
    if (!_resizeController.isClosed) _resizeController.close();
    if (!_shutdownController.isClosed) _shutdownController.close();
    _buffer?.dispose();
    _buffer = null;
  }
}
