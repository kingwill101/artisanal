import 'dart:io';

import 'package:artisanal/tui.dart' as tui;

/// Probe for program_exit_test: a minimal full-screen program that quits
/// on `q`. Prints MAIN_RETURNED once runProgram completes so the test can
/// distinguish "main returned but process hung" from "never quit".
class _Probe extends tui.Model {
  @override
  (tui.Model, tui.Cmd?) update(tui.Msg msg) {
    if (msg is tui.KeyMsg && msg.key.char == 'q') {
      return (this, tui.Cmd.quit());
    }
    return (this, null);
  }

  @override
  String view() => 'exit probe - press q';
}

Future<void> main() async {
  await tui.runProgram(
    _Probe(),
    options: [.fullScreen(), .mouseAllMotion()],
  );
  stderr.writeln('MAIN_RETURNED');
}
