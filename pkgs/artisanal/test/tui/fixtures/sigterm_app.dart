// Subprocess fixture for program_sigterm_test.dart: runs an idle
// program against the real stdio backend (wrapped in a
// BackendTerminal, which exposes a non-null shutdown stream — the
// configuration that used to suppress Program's own signal watchers)
// with all-motion mouse reporting enabled, then reports whether
// teardown called disableMouse.
import 'dart:io';

import 'package:artisanal/tui.dart';

class _RecordingTerminal extends BackendTerminal {
  _RecordingTerminal(super.backend);

  bool disableMouseCalled = false;

  @override
  void disableMouse() {
    disableMouseCalled = true;
    super.disableMouse();
  }
}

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
  final terminal = _RecordingTerminal(StdioTerminalBackend());
  stdout.writeln('READY');
  await stdout.flush();
  await Program(
    const _IdleModel(),
    legacyOptions: const ProgramOptions(mouseMode: MouseMode.allMotion),
    terminal: terminal,
  ).run();
  stdout.writeln('MOUSE_DISABLE_CALLED=${terminal.disableMouseCalled}');
  await stdout.flush();
}
