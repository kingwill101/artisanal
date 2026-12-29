import 'dart:async';
import 'dart:io' as io;

import '../terminal/terminal_base.dart' show Terminal, SplitTerminal;
import '../terminal/backend.dart' show BackendTerminal;
import '../terminal/terminal_io_impl.dart' show StdioTerminal, TtyTerminal;

Map<String, String> get environment => io.Platform.environment;
bool get isWindows => io.Platform.isWindows;
bool get isLinux => io.Platform.isLinux;
bool get isMacOS => io.Platform.isMacOS;
String get lineTerminator => io.Platform.lineTerminator;
void stderrWriteln(String message) => io.stderr.writeln(message);
bool get stderrSupportsAnsi => io.stderr.supportsAnsiEscapes;
int get processId => io.pid;

typedef ProcessSignalWatcher = StreamSubscription<io.ProcessSignal>?;
ProcessSignalWatcher watchSigwinch(void Function() handler) {
  // SIGWINCH is unsupported on Windows; watch() errors there are
  // delivered asynchronously, so guard by platform instead of
  // relying on try/catch.
  if (io.Platform.isWindows) return null;
  try {
    return io.ProcessSignal.sigwinch.watch().listen(
      (_) => handler(),
      onError: (_) {},
    );
  } catch (_) {
    return null;
  }
}

ProcessSignalWatcher watchSigint(void Function() handler) {
  try {
    return io.ProcessSignal.sigint.watch().listen((_) => handler());
  } catch (_) {
    return null;
  }
}

/// Watches SIGTERM so a TUI can run its normal teardown (disabling
/// mouse reporting, bracketed paste, alt screen, raw mode) instead of
/// dying instantly and leaking terminal modes into the shell. Returns
/// null where SIGTERM watching is unsupported (e.g. Windows).
ProcessSignalWatcher watchSigterm(void Function() handler) {
  // SIGTERM is unsupported on Windows: watch() fails there with an
  // asynchronous SignalException (errno 50) that try/catch cannot
  // intercept, surfacing as an uncaught async error. Guard by
  // platform and swallow stream errors elsewhere.
  if (io.Platform.isWindows) return null;
  try {
    return io.ProcessSignal.sigterm.watch().listen(
      (_) => handler(),
      onError: (_) {},
    );
  } catch (_) {
    return null;
  }
}

/// Watches SIGHUP (terminal/tab close) for the same graceful-teardown
/// reason as [watchSigterm]. Returns null where unsupported.
ProcessSignalWatcher watchSighup(void Function() handler) {
  // SIGHUP is unsupported on Windows (see watchSigterm).
  if (io.Platform.isWindows) return null;
  try {
    return io.ProcessSignal.sighup.watch().listen(
      (_) => handler(),
      onError: (_) {},
    );
  } catch (_) {
    return null;
  }
}

void killProcess(int pid) {
  try {
    io.Process.killPid(pid, io.ProcessSignal.sigtstp);
  } catch (_) {}
}

Future<bool> executeProcess(
  String executable,
  List<String> arguments, {
  String? workingDirectory,
  Map<String, String>? environment,
}) async {
  try {
    final result = await io.Process.run(
      executable,
      arguments,
      workingDirectory: workingDirectory,
      environment: environment,
      runInShell: isWindows,
    );
    return result.exitCode == 0;
  } catch (_) {
    return false;
  }
}

Future<({int exitCode, String stdout, String stderr})?> runProcess(
  String executable,
  List<String> arguments, {
  String? workingDirectory,
  Map<String, String>? environment,
}) async {
  try {
    final result = await io.Process.run(
      executable,
      arguments,
      workingDirectory: workingDirectory,
      environment: environment,
      runInShell: isWindows,
    );
    return (
      exitCode: result.exitCode,
      stdout: result.stdout.toString(),
      stderr: result.stderr.toString(),
    );
  } catch (_) {
    return null;
  }
}

Terminal createDefaultTerminal({
  bool inputTTY = false,
  void Function(String)? output,
}) {
  if (inputTTY) {
    final control = TtyTerminal.tryOpen();
    if (control != null) {
      return SplitTerminal(
        control: control,
        output: StdioTerminal(output: output),
      );
    }
  }
  return StdioTerminal(output: output);
}

Stream<List<int>>? ttyOpenRead() {
  try {
    if (io.Platform.isWindows) return null;
    final tty = io.File('/dev/tty');
    if (tty.existsSync()) {
      return tty.openRead();
    }
  } catch (_) {}
  return null;
}

bool canProbeTerminal(Object terminal) =>
    terminal is StdioTerminal ||
    terminal is SplitTerminal ||
    terminal is TtyTerminal ||
    terminal is BackendTerminal;
