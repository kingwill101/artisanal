/// Browser implementation of the standard terminal.
///
/// The terminal attaches to the [BrowserTerminalSession] created by the active
/// `startBrowserProgram` host: writes flow through ultraviolet's terminal
/// screen interpreter and paint on the host canvas, while keyboard/mouse/paste
/// bytes arrive from the host binding's focus-gated DOM listeners. Outside a
/// browser host the terminal is a safe non-interactive stub (writes discarded,
/// EOF input, ASCII capabilities).
library;

import 'dart:async';

import '../style/color.dart';
import '../web/browser_terminal_session.dart';
import 'backend.dart';
import 'terminal_base.dart';

/// Browser `StdioTerminal` backed by the active canvas host when present.
class StdioTerminal implements Terminal {
  /// Creates a terminal attached to the active browser host session.
  ///
  /// [stdout] and [stdin] are accepted for source compatibility with the
  /// native constructor and ignored. When [output] is provided, raw writes are
  /// redirected to it instead of painting the host canvas.
  StdioTerminal({Object? stdout, Object? stdin, this.output})
    : _session = BrowserTerminalSession.current;

  /// Optional raw-output sink overriding the host canvas.
  final void Function(String)? output;

  BrowserTerminalSession? _session;
  Terminal? _delegate;
  _WebStdioTerminalBackend? _backend;

  Terminal _ensure() {
    final existing = _delegate;
    if (existing != null) return existing;
    _session ??= BrowserTerminalSession.current;
    final backend = _WebStdioTerminalBackend(session: _session, output: output);
    _backend = backend;
    final created = BackendTerminal(backend);
    _delegate = created;
    return created;
  }

  void _setMouseMode(bool enabled) {
    _ensure();
    final backend = _backend;
    if (backend == null) return;
    backend.setMouseEnabled(enabled);
  }

  @override
  int get width => _ensure().width;

  @override
  int get height => _ensure().height;

  @override
  ({int width, int height}) get size => _ensure().size;

  @override
  bool get supportsAnsi => _ensure().supportsAnsi;

  @override
  bool get isTerminal => _ensure().isTerminal;

  @override
  ColorProfile get colorProfile => _ensure().colorProfile;

  @override
  void write(String text) => _ensure().write(text);

  @override
  void writeln([String text = '']) => _ensure().writeln(text);

  @override
  Future<void> flush() => _ensure().flush();

  @override
  Future<String?> query(
    String query, {
    Duration timeout = const Duration(seconds: 2),
  }) => _ensure().query(query, timeout: timeout);

  @override
  void hideCursor() => _ensure().hideCursor();

  @override
  void showCursor() => _ensure().showCursor();

  @override
  void saveCursor() => _ensure().saveCursor();

  @override
  void restoreCursor() => _ensure().restoreCursor();

  @override
  void moveCursor(int row, int col) => _ensure().moveCursor(row, col);

  @override
  void cursorHome() => _ensure().cursorHome();

  @override
  void cursorUp([int lines = 1]) => _ensure().cursorUp(lines);

  @override
  void cursorDown([int lines = 1]) => _ensure().cursorDown(lines);

  @override
  void cursorRight([int cols = 1]) => _ensure().cursorRight(cols);

  @override
  void cursorLeft([int cols = 1]) => _ensure().cursorLeft(cols);

  @override
  void cursorToColumn(int col) => _ensure().cursorToColumn(col);

  @override
  void clearScreen() => _ensure().clearScreen();

  @override
  void clearToEnd() => _ensure().clearToEnd();

  @override
  void clearToStart() => _ensure().clearToStart();

  @override
  void clearLine() => _ensure().clearLine();

  @override
  void clearLineToEnd() => _ensure().clearLineToEnd();

  @override
  void clearLineToStart() => _ensure().clearLineToStart();

  @override
  void clearPreviousLines(int lines) => _ensure().clearPreviousLines(lines);

  @override
  void scrollUp([int lines = 1]) => _ensure().scrollUp(lines);

  @override
  void scrollDown([int lines = 1]) => _ensure().scrollDown(lines);

  @override
  void enterAltScreen() => _ensure().enterAltScreen();

  @override
  void exitAltScreen() => _ensure().exitAltScreen();

  @override
  bool get isAltScreen => _ensure().isAltScreen;

  @override
  RawModeGuard enableRawMode() => _ensure().enableRawMode();

  @override
  void disableRawMode() => _ensure().disableRawMode();

  @override
  bool get isRawMode => _ensure().isRawMode;

  @override
  void enableMouse() {
    _setMouseMode(true);
    _ensure().enableMouse();
  }

  @override
  void enableMouseCellMotion() {
    _setMouseMode(true);
    _ensure().enableMouseCellMotion();
  }

  @override
  void enableMouseAllMotion() {
    _setMouseMode(true);
    _ensure().enableMouseAllMotion();
  }

  @override
  void disableMouse() {
    _setMouseMode(false);
    _ensure().disableMouse();
  }

  @override
  bool get isMouseEnabled => _ensure().isMouseEnabled;

  @override
  void enableBracketedPaste() => _ensure().enableBracketedPaste();

  @override
  void disableBracketedPaste() => _ensure().disableBracketedPaste();

  @override
  bool get isBracketedPasteEnabled => _ensure().isBracketedPasteEnabled;

  @override
  void enableFocusReporting() => _ensure().enableFocusReporting();

  @override
  void disableFocusReporting() => _ensure().disableFocusReporting();

  @override
  void setTitle(String title) => _ensure().setTitle(title);

  @override
  void setProgressBar(int state, int value) =>
      _ensure().setProgressBar(state, value);

  @override
  void bell() => _ensure().bell();

  @override
  ({bool useTabs, bool useBackspace}) optimizeMovements() =>
      _ensure().optimizeMovements();

  @override
  Stream<List<int>> get input => _ensure().input;

  @override
  int readByte() => _ensure().readByte();

  @override
  String? readLine() => _ensure().readLine();

  @override
  void dispose() {
    final backend = _backend;
    backend?.setMouseEnabled(false);
    _backend = null;
    final current = _delegate;
    _delegate = null;
    current?.dispose();
  }
}

final class _WebStdioTerminalBackend implements TerminalBackend {
  _WebStdioTerminalBackend({required this.session, required this.output});

  final BrowserTerminalSession? session;
  final void Function(String)? output;

  bool _rawMode = false;
  bool _disposed = false;

  void setMouseEnabled(bool enabled) => session?.setMouseEnabled(this, enabled);

  @override
  void writeRaw(String data) {
    if (data.isEmpty) return;
    final sink = output;
    if (sink != null) {
      sink(data);
      return;
    }
    session?.writeAnsi(data);
  }

  @override
  Future<void> flush() async {
    if (output != null) return;
    session?.flush();
  }

  @override
  TerminalDimensions get size => session?.size ?? (width: 80, height: 24);

  @override
  bool get supportsAnsi => session != null;

  @override
  bool get isTerminal => session != null;

  @override
  ColorProfile get colorProfile =>
      session != null ? ColorProfile.trueColor : ColorProfile.ascii;

  @override
  Stream<List<int>>? get inputStream => session?.inputStream;

  @override
  Stream<TerminalDimensions>? get resizeStream => session?.resizeStream;

  @override
  Stream<void>? get shutdownStream => session?.shutdownStream;

  @override
  RawModeGuard enableRawMode() {
    final wasRaw = _rawMode;
    _rawMode = true;
    return RawModeGuard(
      wasEchoMode: !wasRaw,
      wasLineMode: !wasRaw,
      restore: disableRawMode,
    );
  }

  @override
  void disableRawMode() => _rawMode = false;

  @override
  bool get isRawMode => _rawMode;

  @override
  ({bool useTabs, bool useBackspace}) optimizeMovements() =>
      (useTabs: false, useBackspace: true);

  @override
  bool get isDisposed => _disposed;

  @override
  void dispose() {
    _disposed = true;
    _rawMode = false;
  }
}
