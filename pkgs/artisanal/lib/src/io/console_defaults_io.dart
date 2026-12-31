import 'dart:io' as io;

import '../terminal/terminal_base.dart' show Terminal;
import '../terminal/terminal_io_impl.dart' show StdioTerminal;
import 'console_backend.dart';
import 'desktop_notifications.dart';

/// Creates the native stdio-backed default [ConsoleBackend].
ConsoleBackend createDefaultConsoleBackend() => const IoConsoleBackend();

/// Native backend forwarding to `dart:io`'s standard streams.
final class IoConsoleBackend extends ConsoleBackend {
  /// Creates a backend bound to the process's standard streams.
  const IoConsoleBackend();

  @override
  void writeLine(String line) => io.stdout.writeln(line);

  @override
  void writeErrorLine(String line) => io.stderr.writeln(line);

  @override
  void writeRaw(String text) => io.stdout.write(text);

  @override
  void writeErrorRaw(String text) => io.stderr.write(text);

  @override
  String? readLine() => io.stdin.readLineSync();

  @override
  bool get inputIsTerminal {
    try {
      return io.stdin.hasTerminal;
    } catch (_) {
      return false;
    }
  }

  @override
  Terminal createPromptTerminal() =>
      StdioTerminal(stdout: io.stdout, stdin: io.stdin);

  @override
  Future<bool> notify(
    String title, {
    String body = '',
    String subtitle = '',
    String sound = '',
    String icon = '',
    bool silent = false,
  }) => const DesktopNotifications().send(
    title,
    body: body,
    subtitle: subtitle,
    sound: sound,
    icon: icon,
    silent: silent,
  );
}
