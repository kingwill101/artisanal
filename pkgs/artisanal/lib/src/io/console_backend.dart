import 'dart:async';

import '../terminal/terminal_base.dart' show StringTerminal, Terminal;

/// Low-level I/O backend used by [Console] when callbacks are not supplied.
///
/// A `Console()` routes every implicit writer, reader, prompt terminal, and
/// desktop notification through the process-wide `ConsoleDefaults.backend`.
/// Native platforms install a stdio-backed backend; browsers and WebAssembly
/// use this base implementation, whose writers discard output, reads report
/// EOF, and notifications return `false`.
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

  /// Whether the backend's input source is attached to an interactive terminal.
  bool get inputIsTerminal => false;

  /// Creates the terminal used by cursor-driven prompts and inline animations.
  ///
  /// The default returns a non-terminal facade whose writes forward to
  /// [writeRaw], so inline animations fall back to plain status lines while
  /// still reaching the backend's output stream.
  Terminal createPromptTerminal() => ConsoleBackendTerminal(this);

  /// Sends a best-effort desktop notification.
  Future<bool> notify(
    String title, {
    String body = '',
    String subtitle = '',
    String sound = '',
    String icon = '',
    bool silent = false,
  }) => Future<bool>.value(false);
}

/// A plain-output [Terminal] facade over a [ConsoleBackend].
///
/// Writes and flushes forward to the backend's raw writer. The terminal reports
/// no ANSI support and is not a TTY, so prompts take their line-mode fallback
/// and inline animations emit plain status lines. Input is an empty stream.
///
/// {@category Core}
final class ConsoleBackendTerminal extends StringTerminal {
  /// Creates a terminal whose output forwards to [backend].
  ConsoleBackendTerminal(this.backend) : super(ansiSupport: false);

  /// Backend that receives raw terminal writes.
  final ConsoleBackend backend;

  @override
  bool get supportsAnsi => false;

  @override
  bool get isTerminal => false;

  @override
  void write(String text) {
    if (text.isEmpty) return;
    backend.writeRaw(text);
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
