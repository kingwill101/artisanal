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
String get dartVersion => io.Platform.version;
void stderrWriteln(String message) => io.stderr.writeln(message);
bool get stderrSupportsAnsi => io.stderr.supportsAnsiEscapes;
int get processId => io.pid;

typedef ProcessSignalWatcher = StreamSubscription<io.ProcessSignal>?;

ProcessSignalWatcher _watchSignal(
  io.ProcessSignal signal,
  void Function() handler,
) {
  try {
    return signal.watch().listen(
      (_) => handler(),
      // Some platforms report unsupported signals asynchronously as
      // stream errors instead of throwing from watch(); swallow them
      // so a watcher subscription can never crash the host process.
      onError: (_, _) {},
    );
  } catch (_) {
    // Watch is unsupported for this signal/platform (e.g. SIGTERM or
    // SIGHUP on Windows): callers treat null as no watcher installed.
    return null;
  }
}

ProcessSignalWatcher watchSigwinch(void Function() handler) =>
    _watchSignal(io.ProcessSignal.sigwinch, handler);

ProcessSignalWatcher watchSigint(void Function() handler) =>
    _watchSignal(io.ProcessSignal.sigint, handler);

/// Watches SIGTERM, the signal `kill` and most process monitors send
/// first. Without a watcher the VM terminates immediately and a TUI
/// can never restore the terminal (mouse modes, alt screen, ...).
ProcessSignalWatcher watchSigterm(void Function() handler) =>
    // Dart only supports watching SIGINT on Windows; SIGTERM fails
    // there with an asynchronous SignalException (errno 50), so skip
    // the watch entirely instead of subscribing and swallowing errors.
    io.Platform.isWindows
    ? null
    : _watchSignal(io.ProcessSignal.sigterm, handler);

/// Watches SIGHUP (terminal close, SSH drop, monitor pane kill).
ProcessSignalWatcher watchSighup(void Function() handler) =>
    io.Platform.isWindows
    ? null
    : _watchSignal(io.ProcessSignal.sighup, handler);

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

/// Runs [executable] with an argument list and inherited stdio.
///
/// Used by CLI commands that need streaming child output and interactive
/// terminal access (`artisanal check`, `artisanal examples run`). Returns the
/// child exit code. Throws [io.ProcessException] when the executable cannot be
/// launched. Arguments stay a separate list (never a shell command string);
/// `runInShell` matches [runProcess] so Windows `.bat` shims such as `flutter`
/// resolve.
Future<int> runProcessInherited(
  String executable,
  List<String> arguments, {
  String? workingDirectory,
  Map<String, String>? environment,
}) async {
  final process = await io.Process.start(
    executable,
    arguments,
    workingDirectory: workingDirectory,
    environment: environment,
    mode: io.ProcessStartMode.inheritStdio,
    runInShell: isWindows,
  );
  return process.exitCode;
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
