import 'dart:io';

import 'package:ultraviolet/ultraviolet.dart';

/// Probe: two default-input Terminals in one process, each started and
/// stopped sequentially. stop() shuts shared input down; the second
/// Terminal must restart it (fresh spawn) and the process must exit
/// cleanly after the second stop (no exit() call: a leaked stdin
/// subscription or worker isolate would pin the event loop and the
/// test's exit timeout would fire).
Future<void> main() async {
  for (var i = 0; i < 2; i++) {
    final terminal = Terminal();
    await terminal.start(handleSignals: false);
    await terminal.stop();
    stderr.writeln('TERMINAL_SESSION${i + 1}_DONE');
    await stderr.flush();
  }
  stderr.writeln('TERMINAL_SEQUENTIAL_DONE');
}
