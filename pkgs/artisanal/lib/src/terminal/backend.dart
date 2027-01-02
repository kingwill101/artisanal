import 'dart:async';
import 'dart:convert' show Encoding, utf8;

import '../platform/platform.dart' show lineTerminator;
import '../style/color.dart';
import 'ansi.dart';
import 'terminal_base.dart';

/// Terminal dimensions expressed in cells.
typedef TerminalDimensions = ({int width, int height});

/// Low-level I/O backend for a terminal host.
///
/// Backends own raw bytes, input streams, resize/shutdown notifications, and
/// raw-mode lifecycle. High-level terminal semantics such as alt-screen,
/// cursor visibility, mouse escape sequences, and OSC title/color handling
/// stay in [BackendTerminal].
abstract interface class TerminalBackend {
  /// Writes raw terminal data immediately.
  void writeRaw(String data);

  /// Flushes any buffered backend output.
  Future<void> flush();

  /// Current terminal dimensions.
  TerminalDimensions get size;

  /// Whether the backend can interpret ANSI escape sequences.
  bool get supportsAnsi;

  /// Whether the backend is connected to a real terminal-like surface.
  bool get isTerminal;

  /// The color capability profile of the target surface.
  ColorProfile get colorProfile;

  /// Stream of raw input bytes, if the backend accepts input.
  Stream<List<int>>? get inputStream;

  /// Stream of terminal resize events, if the backend can emit them.
  Stream<TerminalDimensions>? get resizeStream;

  /// Stream of shutdown/interrupt events, if the backend can emit them.
  Stream<void>? get shutdownStream;

  /// Enables raw input mode.
  RawModeGuard enableRawMode();

  /// Disables raw input mode.
  void disableRawMode();

  /// Whether raw mode is currently enabled.
  bool get isRawMode;

  /// Host-specific movement optimization hints.
  ({bool useTabs, bool useBackspace}) optimizeMovements();

  /// Disposes backend resources.
  void dispose();

  /// Whether [dispose] has been called. Backends are single-use: once
  /// disposed, binding them to a new session is an error.
  bool get isDisposed;
}

/// Terminal implementation that layers ANSI/OSC semantics over a [TerminalBackend].
class BackendTerminal implements Terminal {
  /// Creates a terminal backed by [backend].
  BackendTerminal(this.backend) {
    final inputStream = backend.inputStream;
    if (inputStream != null) {
      _inputSubscription = inputStream.listen(
        (data) {
          _inputQueue.addAll(data);
          _inputController.add(data);
        },
        onError: (error, stackTrace) {
          _inputController.addError(error, stackTrace);
        },
        cancelOnError: false,
      );
    }
  }

  /// The low-level host/backend.
  final TerminalBackend backend;

  final StreamController<List<int>> _inputController =
      StreamController<List<int>>.broadcast();
  final List<int> _inputQueue = <int>[];
  StreamSubscription<List<int>>? _inputSubscription;

  bool _cursorVisible = true;
  bool _altScreenEnabled = false;
  bool _mouseEnabled = false;
  bool _bracketedPasteEnabled = false;

  /// Resize notifications exposed by the backend, if available.
  Stream<TerminalDimensions>? get resizeStream => backend.resizeStream;

  /// Shutdown notifications exposed by the backend, if available.
  Stream<void>? get shutdownStream => backend.shutdownStream;

  @override
  int get width => backend.size.width;

  @override
  int get height => backend.size.height;

  @override
  TerminalDimensions get size => backend.size;

  @override
  bool get supportsAnsi => backend.supportsAnsi;

  @override
  bool get isTerminal => backend.isTerminal;

  @override
  ColorProfile get colorProfile => backend.colorProfile;

  @override
  void write(String text) {
    if (text.isEmpty) return;
    backend.writeRaw(text);
  }

  @override
  void writeln([String text = '']) => write('$text$lineTerminator');

  @override
  Future<void> flush() => backend.flush();

  @override
  Future<String?> query(
    String query, {
    Duration timeout = const Duration(seconds: 2),
  }) async {
    if (backend.inputStream == null) return null;

    final wasRaw = backend.isRawMode;
    if (!wasRaw) {
      backend.enableRawMode();
    }

    try {
      write(query);
      await flush();

      final completer = Completer<String?>();
      final buffer = StringBuffer();

      final timer = Timer(timeout, () {
        if (!completer.isCompleted) completer.complete(null);
      });

      late final StreamSubscription<List<int>> sub;
      sub = input.listen((data) {
        buffer.write(String.fromCharCodes(data));
        final s = buffer.toString();
        if (s.contains(Ansi.bel) || s.contains(Ansi.st) || s.endsWith('c')) {
          if (!completer.isCompleted) completer.complete(s);
        }
      });

      final result = await completer.future;
      timer.cancel();
      await sub.cancel();
      return result;
    } finally {
      if (!wasRaw) {
        backend.disableRawMode();
      }
    }
  }

  @override
  void hideCursor() {
    if (!_cursorVisible || !supportsAnsi) return;
    write(Ansi.cursorHide);
    _cursorVisible = false;
  }

  @override
  void showCursor() {
    if (_cursorVisible || !supportsAnsi) return;
    write(Ansi.cursorShow);
    _cursorVisible = true;
  }

  @override
  void saveCursor() {
    if (supportsAnsi) write(Ansi.cursorSave);
  }

  @override
  void restoreCursor() {
    if (supportsAnsi) write(Ansi.cursorRestore);
  }

  @override
  void moveCursor(int row, int col) {
    if (supportsAnsi) write(Ansi.cursorTo(row, col));
  }

  @override
  void cursorHome() {
    if (supportsAnsi) write(Ansi.cursorHome);
  }

  @override
  void cursorUp([int lines = 1]) {
    if (supportsAnsi) write(Ansi.cursorUpBy(lines));
  }

  @override
  void cursorDown([int lines = 1]) {
    if (supportsAnsi) write(Ansi.cursorDownBy(lines));
  }

  @override
  void cursorRight([int cols = 1]) {
    if (supportsAnsi) write(Ansi.cursorRightBy(cols));
  }

  @override
  void cursorLeft([int cols = 1]) {
    if (supportsAnsi) write(Ansi.cursorLeftBy(cols));
  }

  @override
  void cursorToColumn(int col) {
    if (supportsAnsi) write(Ansi.cursorToColumn(col));
  }

  @override
  void clearScreen() {
    if (!supportsAnsi) return;
    write(Ansi.clearScreen);
    cursorHome();
  }

  @override
  void clearToEnd() {
    if (supportsAnsi) write(Ansi.clearScreenToEnd);
  }

  @override
  void clearToStart() {
    if (supportsAnsi) write(Ansi.clearScreenToStart);
  }

  @override
  void clearLine() {
    if (supportsAnsi) write('${Ansi.clearLine}\r');
  }

  @override
  void clearLineToEnd() {
    if (supportsAnsi) write(Ansi.clearLineToEnd);
  }

  @override
  void clearLineToStart() {
    if (supportsAnsi) write(Ansi.clearLineToStart);
  }

  @override
  void clearPreviousLines(int lines) {
    if (!supportsAnsi) return;
    for (var i = 0; i < lines; i++) {
      cursorUp();
      clearLine();
    }
  }

  @override
  void scrollUp([int lines = 1]) {
    if (supportsAnsi) write(Ansi.scrollUpBy(lines));
  }

  @override
  void scrollDown([int lines = 1]) {
    if (supportsAnsi) write(Ansi.scrollDownBy(lines));
  }

  @override
  void enterAltScreen() {
    if (_altScreenEnabled || !supportsAnsi) return;
    write(Ansi.altScreenEnter);
    _altScreenEnabled = true;
  }

  @override
  void exitAltScreen() {
    if (!_altScreenEnabled || !supportsAnsi) return;
    write(Ansi.altScreenExit);
    _altScreenEnabled = false;
  }

  @override
  bool get isAltScreen => _altScreenEnabled;

  @override
  RawModeGuard enableRawMode() => backend.enableRawMode();

  @override
  void disableRawMode() => backend.disableRawMode();

  @override
  bool get isRawMode => backend.isRawMode;

  @override
  void enableMouse() {
    if (_mouseEnabled || !supportsAnsi) return;
    write(Ansi.mouseEnableNormal);
    write(Ansi.mouseEnableSgr);
    _mouseEnabled = true;
  }

  @override
  void enableMouseCellMotion() {
    if (!supportsAnsi) return;
    enableMouse();
    write(Ansi.mouseEnableButton);
  }

  @override
  void enableMouseAllMotion() {
    if (!supportsAnsi) return;
    enableMouse();
    write(Ansi.mouseEnableButton);
    write(Ansi.mouseEnableAny);
  }

  @override
  void disableMouse() {
    if (!_mouseEnabled || !supportsAnsi) return;
    write(Ansi.mouseDisableSgr);
    write(Ansi.mouseDisableButton);
    write(Ansi.mouseDisableNormal);
    write(Ansi.mouseDisableAny);
    _mouseEnabled = false;
  }

  @override
  bool get isMouseEnabled => _mouseEnabled;

  @override
  void enableBracketedPaste() {
    if (_bracketedPasteEnabled || !supportsAnsi) return;
    write(Ansi.bracketedPasteEnable);
    _bracketedPasteEnabled = true;
  }

  @override
  void disableBracketedPaste() {
    if (!_bracketedPasteEnabled || !supportsAnsi) return;
    write(Ansi.bracketedPasteDisable);
    _bracketedPasteEnabled = false;
  }

  @override
  bool get isBracketedPasteEnabled => _bracketedPasteEnabled;

  @override
  void enableFocusReporting() {
    if (supportsAnsi) write(Ansi.focusEnable);
  }

  @override
  void disableFocusReporting() {
    if (supportsAnsi) write(Ansi.focusDisable);
  }

  @override
  void setTitle(String title) {
    if (supportsAnsi) write(Ansi.setTitle(title));
  }

  @override
  void setProgressBar(int state, int value) {
    if (supportsAnsi) write(Ansi.setProgressBar(state, value));
  }

  @override
  void bell() => write(Ansi.bell);

  @override
  ({bool useTabs, bool useBackspace}) optimizeMovements() =>
      backend.optimizeMovements();

  @override
  Stream<List<int>> get input => _inputController.stream;

  @override
  int readByte() {
    if (_inputQueue.isEmpty) return -1;
    return _inputQueue.removeAt(0);
  }

  @override
  String? readLine() {
    if (_inputQueue.isEmpty) return null;
    final lineEnd = _inputQueue.indexOf(10);
    if (lineEnd == -1) {
      final result = String.fromCharCodes(_inputQueue);
      _inputQueue.clear();
      return result;
    }
    final result = String.fromCharCodes(_inputQueue.sublist(0, lineEnd));
    _inputQueue.removeRange(0, lineEnd + 1);
    return result;
  }

  @override
  void dispose() {
    if (_bracketedPasteEnabled) disableBracketedPaste();
    if (_mouseEnabled) disableMouse();
    if (!_cursorVisible) showCursor();
    if (_altScreenEnabled) exitAltScreen();
    if (isRawMode) disableRawMode();

    _inputSubscription?.cancel();
    _inputSubscription = null;
    _inputController.close();
    backend.dispose();
  }
}

/// Generic embedded backend backed by callbacks and externally supplied streams.
class EmbeddedTerminalBackend implements TerminalBackend {
  /// Creates an embedded backend.
  ///
  /// Use [addInput], [notifySizeChanged], and [requestShutdown] to drive it
  /// from an external host, or provide external streams up front.
  EmbeddedTerminalBackend({
    required this._output,
    this._flushOutput,
    Stream<List<int>>? inputStream,
    Stream<TerminalDimensions>? resizeStream,
    Stream<void>? shutdownStream,
    TerminalDimensions initialSize = const (width: 80, height: 24),
    this.supportsAnsi = true,
    this.isTerminal = true,
    this.colorProfile = ColorProfile.trueColor,
    this.movementCaps = const (useTabs: false, useBackspace: true),
  }) : _size = initialSize {
    _inputStreamSubscription = inputStream?.listen(_inputController.add);
    _resizeStreamSubscription = resizeStream?.listen(_resizeController.add);
    _shutdownStreamSubscription = shutdownStream?.listen(
      (_) => _shutdownController.add(null),
    );
  }

  final void Function(String data) _output;
  final Future<void> Function()? _flushOutput;
  TerminalDimensions _size;

  @override
  final bool supportsAnsi;

  @override
  final bool isTerminal;

  @override
  final ColorProfile colorProfile;

  final ({bool useTabs, bool useBackspace}) movementCaps;

  bool _rawModeEnabled = false;
  bool _disposed = false;

  final StreamController<List<int>> _inputController =
      StreamController<List<int>>.broadcast();
  final StreamController<TerminalDimensions> _resizeController =
      StreamController<TerminalDimensions>.broadcast();
  final StreamController<void> _shutdownController =
      StreamController<void>.broadcast(sync: true);

  StreamSubscription<List<int>>? _inputStreamSubscription;
  StreamSubscription<TerminalDimensions>? _resizeStreamSubscription;
  StreamSubscription<void>? _shutdownStreamSubscription;

  @override
  void writeRaw(String data) {
    if (_disposed) return;
    _output(data);
  }

  @override
  Future<void> flush() async {
    if (_disposed) return;
    final flushOutput = _flushOutput;
    if (flushOutput != null) {
      await flushOutput();
    }
  }

  @override
  TerminalDimensions get size => _size;

  /// Pushes input into the backend.
  void addInput(List<int> bytes) {
    if (_disposed) return;
    _inputController.add(bytes);
  }

  /// Pushes an input-side error into the backend stream.
  void addInputError(Object error, [StackTrace? stackTrace]) {
    if (_disposed) return;
    _inputController.addError(error, stackTrace);
  }

  /// Pushes a resize event into the backend and updates [size].
  void notifySizeChanged(TerminalDimensions size) {
    if (_disposed) return;
    _size = size;
    _resizeController.add(size);
  }

  /// Pushes a shutdown event into the backend.
  void requestShutdown() {
    if (_disposed) return;
    _shutdownController.add(null);
  }

  @override
  Stream<List<int>>? get inputStream => _inputController.stream;

  @override
  Stream<TerminalDimensions>? get resizeStream => _resizeController.stream;

  @override
  Stream<void>? get shutdownStream => _shutdownController.stream;

  @override
  RawModeGuard enableRawMode() {
    final wasRawMode = _rawModeEnabled;
    _rawModeEnabled = true;
    return RawModeGuard(
      wasEchoMode: !wasRawMode,
      wasLineMode: !wasRawMode,
      restore: disableRawMode,
    );
  }

  @override
  void disableRawMode() {
    _rawModeEnabled = false;
  }

  @override
  bool get isRawMode => _rawModeEnabled;

  @override
  ({bool useTabs, bool useBackspace}) optimizeMovements() => movementCaps;

  @override
  bool get isDisposed => _disposed;

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _rawModeEnabled = false;
    _inputStreamSubscription?.cancel();
    _resizeStreamSubscription?.cancel();
    _shutdownStreamSubscription?.cancel();
    _inputController.close();
    _resizeController.close();
    scheduleMicrotask(() {
      if (!_shutdownController.isClosed) {
        _shutdownController.close();
      }
    });
  }
}

/// Bridge controller for embedded terminal hosts such as xterm.js, sockets,
/// or custom UI surfaces.
///
/// [TerminalBridge] wraps an [EmbeddedTerminalBackend] and exposes:
/// - [output] for terminal bytes emitted by the TUI runtime
/// - [addInput] / [addInputString] for forwarding host input to the runtime
/// - [resize] for reporting host viewport changes
/// - [requestShutdown] for forwarding close/interrupt events
///
/// This sits one level above [EmbeddedTerminalBackend] and provides the
/// ergonomic surface most host integrations actually need.
final class TerminalBridge {
  /// Creates a bridge backed by an [EmbeddedTerminalBackend].
  TerminalBridge({
    TerminalDimensions initialSize = const (width: 80, height: 24),
    this.supportsAnsi = true,
    this.isTerminal = true,
    this.colorProfile = ColorProfile.trueColor,
    this.movementCaps = const (useTabs: false, useBackspace: true),
    this._inputEncoding = utf8,
  }) {
    backend = EmbeddedTerminalBackend(
      output: _handleOutput,
      initialSize: initialSize,
      supportsAnsi: supportsAnsi,
      isTerminal: isTerminal,
      colorProfile: colorProfile,
      movementCaps: movementCaps,
    );
    terminal = BackendTerminal(backend);
  }

  final StreamController<String> _outputController =
      StreamController<String>.broadcast();
  final StringBuffer _outputBuffer = StringBuffer();
  final Encoding _inputEncoding;
  bool _disposed = false;

  /// Whether ANSI/OSC sequences are supported on the bridged surface.
  final bool supportsAnsi;

  /// Whether the bridged surface should be treated as terminal-like.
  final bool isTerminal;

  /// The color capability profile of the bridged surface.
  final ColorProfile colorProfile;

  /// Host-specific movement optimization hints.
  final ({bool useTabs, bool useBackspace}) movementCaps;

  /// The underlying embedded backend.
  late final EmbeddedTerminalBackend backend;

  /// Terminal wrapper layered on top of [backend].
  late final BackendTerminal terminal;

  /// Stream of raw terminal output emitted by the program.
  Stream<String> get output => _outputController.stream;

  /// Buffered terminal output emitted so far.
  String get bufferedOutput => _outputBuffer.toString();

  /// Current bridged viewport size in cells.
  TerminalDimensions get size => backend.size;

  void _handleOutput(String data) {
    if (_disposed) return;
    _outputBuffer.write(data);
    _outputController.add(data);
  }

  /// Clears the accumulated [bufferedOutput].
  void clearBufferedOutput() {
    if (_disposed) return;
    _outputBuffer.clear();
  }

  /// Forwards raw input bytes from the host into the runtime.
  void addInput(List<int> bytes) {
    if (_disposed) return;
    backend.addInput(bytes);
  }

  /// Encodes and forwards host input text into the runtime.
  void addInputString(String text, {Encoding? encoding}) {
    if (_disposed || text.isEmpty) return;
    addInput((encoding ?? _inputEncoding).encode(text));
  }

  /// Reports a host resize event to the runtime.
  void resize({required int width, required int height}) {
    if (_disposed) return;
    backend.notifySizeChanged((width: width, height: height));
  }

  /// Forwards a host shutdown/interrupt event to the runtime.
  void requestShutdown() {
    if (_disposed) return;
    backend.requestShutdown();
  }

  /// Whether [dispose] has been called.
  bool get isDisposed => _disposed;

  /// Disposes the bridge, closing the output stream and backend.
  ///
  /// Goes through [terminal] so its input subscription is cancelled and
  /// its input stream closed (disposing the backend alone leaves the
  /// terminal's input listeners hanging).
  void dispose() {
    if (_disposed) return;
    terminal.dispose();
    _disposed = true;
    _outputController.close();
  }
}
