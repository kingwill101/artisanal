import '../terminal/terminal.dart' show StdioTerminal, Terminal;
import '../web/browser_terminal_session.dart';
import 'console_backend.dart';

/// Creates the browser/WASM default [ConsoleBackend].
///
/// Inside a browser host (`startBrowserProgram`) console writes and prompt
/// terminals target the host canvas through the same `StdioTerminal` stack the
/// docs playground runs. Outside a host writes are discarded, reads return EOF,
/// and notifications use the browser Notifications API when permitted.
ConsoleBackend createDefaultConsoleBackend() => const WebConsoleBackend();

/// Browser console backend bound to the active [BrowserTerminalSession].
final class WebConsoleBackend extends ConsoleBackend {
  /// Creates the browser console backend.
  const WebConsoleBackend();

  static BrowserTerminalSession? get _session =>
      BrowserTerminalSession.current;

  void _write(String text) {
    final session = _session;
    if (session != null) session.writeAnsi(text);
  }

  @override
  void writeLine(String line) => _write('$line\n');

  @override
  void writeErrorLine(String line) => _write('$line\n');

  @override
  void writeRaw(String text) => _write(text);

  @override
  void writeErrorRaw(String text) => _write(text);

  @override
  bool get inputIsTerminal => _session != null;

  @override
  bool get supportsAnsi => _session != null;

  @override
  Terminal createPromptTerminal() {
    if (_session == null) return super.createPromptTerminal();
    return StdioTerminal();
  }
}
