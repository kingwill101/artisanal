import 'dart:io';

import 'package:ultraviolet/ultraviolet.dart';

/// Probe: a default-input Terminal that starts and stops must let the
/// process exit (stop() shuts shared input down).
Future<void> main() async {
  final terminal = Terminal();
  await terminal.start(handleSignals: false);
  await terminal.stop();
  stderr.writeln('TERMINAL_STOP_DONE');
}
