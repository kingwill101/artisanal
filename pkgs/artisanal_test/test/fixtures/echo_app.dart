import 'dart:convert';
import 'dart:io';

/// Minimal line-echo child process for native PTY backend tests.
///
/// Prints `ready` at startup, echoes every input line as `echo: <line>`,
/// and exits with code 0 after printing `bye` when it receives `quit`.
Future<void> main() async {
  stdout.writeln('ready');
  await stdout.flush();
  await for (final line
      in stdin.transform(utf8.decoder).transform(const LineSplitter())) {
    if (line == 'quit') {
      stdout.writeln('bye');
      await stdout.flush();
      exit(0);
    }
    stdout.writeln('echo: $line');
    await stdout.flush();
  }
}
