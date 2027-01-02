import 'dart:io';

import 'package:artisanal/terminal.dart';
import 'package:artisanal/tui.dart' as tui;

/// Probe for terminal_seams_test: two sequential stdio sessions in one
/// process, both quitting on `q`.
///
/// Session 1 supplies a caller-owned terminal (`ownsTerminal: false`),
/// so program cleanup must not shut shared stdin down. Session 2 uses
/// `keepStdinOpen`. The child exits explicitly at the end because the
/// shared stdin subscription is intentionally still alive (pausing it
/// does not release the event loop; see terminal_seams_test).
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
  await tui.runProgram(
    _Probe(),
    host: tui.ProgramHost.terminal(StdioTerminal(), ownsTerminal: false),
    options: [.fullScreen()],
  );
  stderr.writeln('SESSION1_DONE');
  await stderr.flush();

  await tui.runProgram(_Probe(), options: [.fullScreen(), .keepStdinOpen()]);
  stderr.writeln('SESSION2_DONE');
  await stderr.flush();
  exit(0);
}
