import 'dart:io';

import 'package:artisanal/tui.dart' as tui;

/// Probe for terminal_seams_test: two sequential stdio sessions in one
/// process, both quitting on `q`, both through the default shutdown
/// path (no caller-owned terminal, no keepStdinOpen).
///
/// Session 1's cleanup shuts shared stdin down; session 2 must restart
/// it and read `q` again. The child does not call exit(): after
/// session 2's shutdown the process must be able to exit on its own
/// (a leaked stdin subscription or worker isolate would pin it).
class _Probe extends tui.Model {
  @override
  (tui.Model, tui.Cmd?) update(tui.Msg msg) {
    if (msg is tui.KeyMsg && msg.key.char == 'q') {
      return (this, tui.Cmd.quit());
    }
    return (this, null);
  }

  @override
  String view() => 'sequential probe - press q';
}

Future<void> main() async {
  await tui.runProgram(_Probe(), options: [.fullScreen()]);
  stderr.writeln('SESSION1_DONE');
  await stderr.flush();

  await tui.runProgram(_Probe(), options: [.fullScreen()]);
  stderr.writeln('SESSION2_DONE');
  await stderr.flush();
}
