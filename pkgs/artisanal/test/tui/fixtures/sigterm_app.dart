// Subprocess fixture for program_sigterm_test.dart: runs an idle
// program against a StringTerminal with all-motion mouse reporting
// enabled, then reports the terminal's mouse state and operation log
// on stdout after exit so the test can assert teardown ran.
import 'dart:io';

import 'package:artisanal/tui.dart';

class _IdleModel implements Model {
  const _IdleModel();

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) => (this, null);

  @override
  String view() => 'idle';
}

Future<void> main() async {
  final terminal = StringTerminal();
  stdout.writeln('READY');
  await Program(
    const _IdleModel(),
    options: const ProgramOptions(mouseMode: MouseMode.allMotion),
    terminal: terminal,
  ).run();
  stdout.writeln('MOUSE_ENABLED=${terminal.isMouseEnabled}');
  stdout.writeln('OPERATIONS=${terminal.operations.join(',')}');
}
