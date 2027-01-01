import 'dart:async';

import '../terminal/ansi.dart' show Ansi;
import '../terminal/terminal_base.dart' show StringTerminal, Terminal;
import 'browser_notification.dart';

/// Low-level I/O backend used by [Console] when callbacks are not supplied.
///
/// A `Console()` routes every implicit writer, reader, prompt terminal, and
/// desktop notification through the process-wide `ConsoleDefaults.backend`.
/// Native platforms install a stdio-backed backend; browsers and WebAssembly
/// use this base implementation, whose writers discard output, reads report
/// EOF, and notifications use the browser Notifications API where available
/// or return `false` otherwise.
///
/// Embedders (for example, a browser playground running documented snippets)
/// can extend this class, override the methods they need, and install an
/// instance via `ConsoleDefaults.backend`. Every method defaults to a safe
/// no-op or EOF result so a host only implements the surface it owns.
///
/// {@category Core}
class ConsoleBackend {
  /// Creates a backend with no-op writers, EOF reads, and no notifications.
  const ConsoleBackend();

  /// Writes one complete line of standard output.
  void writeLine(String line) {}

  /// Writes one complete line of standard error.
  void writeErrorLine(String line) {}

  /// Writes raw standard output text without adding a newline.
  void writeRaw(String text) {}

  /// Writes raw standard error text without adding a newline.
  void writeErrorRaw(String text) {}

  /// Reads one input line, or returns `null` at end of input.
  String? readLine() => null;

  /// Reads one secret input line, or returns `null` at end of input.
  ///
  /// Defaults to [readLine] so backends that already supply input work
  /// unchanged. Embedders that can mask or suppress secret input can override
  /// this to avoid echoing the value in captured output.
  String? readSecretLine() => readLine();

  /// Whether the backend's input source is attached to an interactive terminal.
  bool get inputIsTerminal => false;

  /// Whether the backend's output surface renders ANSI escape sequences
  /// (cursor movement, clearing, and SGR styling) instead of plain text.
  ///
  /// Backends that only collect or discard text report false, and prompt
  /// terminals derived from them take plain line/status output paths.
  bool get supportsAnsi => false;

  /// Creates the terminal used by cursor-driven prompts and inline animations.
  ///
  /// The default returns a facade whose writes forward to [writeRaw]; it
  /// reports [supportsAnsi] from this backend (and treats ANSI support as
  /// its terminal-ness for redraw purposes), so a capable backend (e.g. a
  /// browser canvas session) gets in-place redraws while a plain collecting
  /// backend gets status lines. Prompt input-mode selection separately keys
  /// off [inputIsTerminal].
  Terminal createPromptTerminal() => ConsoleBackendTerminal(this);

  /// Sends a best-effort desktop notification.
  ///
  /// The base implementation uses the browser Notifications API on web/WASM
  /// and returns `false` elsewhere. Native backends override this with their
  /// platform notifier.
  Future<bool> notify(
    String title, {
    String body = '',
    String subtitle = '',
    String sound = '',
    String icon = '',
    bool silent = false,
  }) => sendBrowserNotification(title, body: body, icon: icon, silent: silent);
}

/// A [Terminal] facade over a [ConsoleBackend].
///
/// Writes and flushes forward to the backend's raw writer. Capability
/// reporting delegates to the backend: a plain collecting backend yields a
/// non-TTY facade (line-mode prompts, plain status-line animations), while a
/// terminal-capable backend (interactive input and ANSI rendering) yields
/// cursor-driven prompts and in-place animation redraws. Input is an empty
/// stream.
///
/// {@category Core}
/// Not final: embedded hosts may subclass to override the reported
/// size (e.g. a playback backend whose grid resizes with its pane).
class ConsoleBackendTerminal extends StringTerminal {
  /// Creates a terminal whose output forwards to [backend].
  ConsoleBackendTerminal(
    this.backend, {
    super.terminalWidth,
    super.terminalHeight,
  }) : super(ansiSupport: backend.supportsAnsi);

  /// Backend that receives raw terminal writes.
  final ConsoleBackend backend;

  @override
  bool get supportsAnsi => backend.supportsAnsi;

  // "Is a terminal" here means the output surface accepts cursor movement
  // and erasure (what inline redraws need), which is exactly the backend's
  // ANSI capability. Interactive *input* stays a separate signal
  // (ConsoleBackend.inputIsTerminal) so prompt mode selection is unaffected:
  // a collecting backend that renders ANSI still gets line-mode prompts.
  @override
  bool get isTerminal => backend.supportsAnsi;

  @override
  void write(String text) {
    if (text.isEmpty) return;
    backend.writeRaw(text);
  }

  // Cursor/erase operations emit their ANSI sequences through the backend
  // when it can render them. (StringTerminal only records these calls, so
  // without these overrides inline redraws would lose every cursor move
  // and clear, degenerating into appended lines.)

  void _emit(String sequence) {
    if (backend.supportsAnsi) backend.writeRaw(sequence);
  }

  @override
  void hideCursor() => _emit(Ansi.cursorHide);

  @override
  void showCursor() => _emit(Ansi.cursorShow);

  @override
  void saveCursor() => _emit(Ansi.cursorSave);

  @override
  void restoreCursor() => _emit(Ansi.cursorRestore);

  @override
  void moveCursor(int row, int col) => _emit(Ansi.cursorTo(row, col));

  @override
  void cursorHome() => _emit(Ansi.cursorHome);

  @override
  void cursorUp([int lines = 1]) => _emit(Ansi.cursorUpBy(lines));

  @override
  void cursorDown([int lines = 1]) => _emit(Ansi.cursorDownBy(lines));

  @override
  void cursorRight([int cols = 1]) => _emit(Ansi.cursorRightBy(cols));

  @override
  void cursorLeft([int cols = 1]) => _emit(Ansi.cursorLeftBy(cols));

  @override
  void cursorToColumn(int col) => _emit(Ansi.cursorToColumn(col));

  @override
  void clearScreen() => _emit(Ansi.clearScreen);

  @override
  void clearToEnd() => _emit(Ansi.clearScreenToEnd);

  @override
  void clearToStart() => _emit(Ansi.clearScreenToStart);

  @override
  void clearLine() => _emit(Ansi.clearLine);

  @override
  void clearLineToEnd() => _emit(Ansi.clearLineToEnd);

  @override
  void clearLineToStart() => _emit(Ansi.clearLineToStart);

  @override
  void clearPreviousLines(int lines) {
    if (!backend.supportsAnsi) return;
    final buffer = StringBuffer();
    for (var i = 0; i < lines; i++) {
      buffer.write(Ansi.cursorUp);
      buffer.write(Ansi.clearLine);
    }
    buffer.write('\r');
    backend.writeRaw(buffer.toString());
  }

  @override
  void writeln([String text = '']) => write('$text\n');

  @override
  Future<void> flush() async {}

  @override
  Stream<List<int>> get input => const Stream<List<int>>.empty();

  @override
  int readByte() => -1;

  @override
  String? readLine() => null;
}
