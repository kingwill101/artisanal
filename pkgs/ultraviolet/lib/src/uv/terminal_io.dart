import 'dart:async';
import 'dart:io';

import 'terminal_windows_io.dart';
import 'terminal_windows_native.dart'
    show NativeWindowsInputStream, sharedWindowsInputStream;
import 'stdin_stream_io.dart';

// On Windows, holds the only strong reference to the shared native CONIN$
// reader so its worker isolate and FFI handle can be torn down on
// [shutdownInput]. The reader is process-singleton, so this is the one
// and only handle the process should ever hold.
Stream<List<int>>? _defaultInput;
NativeWindowsInputStream? _nativeInputStream;
bool _usingNativeInput = false;

Stream<List<int>> get defaultInput {
  if (_defaultInput != null) return _defaultInput!;
  if (!Platform.isWindows) {
    // Route through the shared broadcast wrapper: raw stdin is
    // single-subscription, so a second Terminal listening to it directly
    // throws 'Stream has already been listened to'.
    _defaultInput = sharedStdinStream;
    return _defaultInput!;
  }
  // On Windows, the shared native CONIN$ reader bypasses Dart's stdin
  // (which latches into EOF on Ctrl+Z when ENABLE_VIRTUAL_TERMINAL_INPUT
  // is active). The reader is shared process-wide, so two callers
  // (defaultInput and sharedStdinStream) cannot each open CONIN$ and
  // split the input record stream.
  final stream = sharedWindowsInputStream;
  _nativeInputStream = stream;
  _defaultInput = stream.start();
  _usingNativeInput = true;
  return _defaultInput!;
}

/// Shuts down all input streams (shared stdin and native Windows).
/// Called from Terminal.stop() to ensure clean process exit.
///
/// On Windows the native reader is closed (its worker is killed after a
/// short cooperative window; see NativeWindowsInputStream.close) and the
/// singleton resets, so a later Terminal can spawn a fresh reader. On
/// POSIX this cancels the shared stdin subscription: dart:io stdin is
/// single-subscription and cannot be re-listened to afterwards, and a
/// paused subscription still pins the event loop, so restart-after-stop
/// on POSIX throws from the shared stream instead of silently working.
Future<void> shutdownInput() async {
  if (_nativeInputStream != null) {
    await _nativeInputStream!.close();
    _nativeInputStream = null;
    _usingNativeInput = false;
  }
  _defaultInput = null;
  await shutdownSharedStdinStream();
}

StringSink get defaultOutput => stdout;

List<String> get defaultEnv =>
    Platform.environment.entries.map((e) => '${e.key}=${e.value}').toList();

bool get defaultIsWindows => Platform.isWindows;

bool get defaultIsTty => stdout.hasTerminal;

StreamSubscription<Object?>? watchSigint(void Function() handler) =>
    ProcessSignal.sigint.watch().listen((_) => handler());

void exitProcess() => exit(0);

bool isStdin(Stream<List<int>> input) {
  if (input == stdin || _usingNativeInput) return true;
  if (_defaultInput != null && identical(input, _defaultInput)) return true;
  try {
    return identical(input, sharedStdinStream);
  } catch (_) {
    return false;
  }
}

bool get stdinHasTerminal => stdin.hasTerminal;

bool? _savedEchoMode;
bool? _savedLineMode;
String? _savedFlowControl;
bool _rawModeActive = false;

void enterRawMode() {
  if (_rawModeActive) return;
  _rawModeActive = true;
  _savedEchoMode = stdin.echoMode;
  _savedLineMode = stdin.lineMode;
  // Dart's echoMode/lineMode leave IXON on, so Ctrl+S (XOFF) freezes
  // output before the TUI ever sees the byte. Disable it like
  // artisanal's stty flow-control helper does on its path.
  _savedFlowControl ??= _disableFlowControl();
  stdin.echoMode = false;
  stdin.lineMode = false;
  enableWindowsVtInput();
}

void exitRawMode() {
  restoreWindowsVtInput();
  if (_savedEchoMode != null) stdin.echoMode = _savedEchoMode!;
  if (_savedLineMode != null) stdin.lineMode = _savedLineMode!;
  _restoreFlowControl(_savedFlowControl);
  _savedEchoMode = null;
  _savedLineMode = null;
  _savedFlowControl = null;
  _rawModeActive = false;
}

String? _disableFlowControl() {
  if (Platform.isWindows) return null;
  try {
    if (!stdin.hasTerminal) return null;
    final saved = _runStty(const ['-g'])?.stdout?.toString().trim() ?? '';
    final disabled = _runStty(const ['-ixon']);
    if (disabled == null || disabled.exitCode != 0) return null;
    return saved;
  } catch (_) {
    return null;
  }
}

void _restoreFlowControl(String? saved) {
  if (saved == null || Platform.isWindows) return;
  try {
    _runStty([if (saved.isEmpty) 'ixon' else saved]);
  } catch (_) {}
}

ProcessResult? _runStty(List<String> args) {
  try {
    // Linux `stty` addresses the device with -F; macOS/BSD uses -f.
    for (final flag in const ['-F', '-f']) {
      final result = Process.runSync('stty', [flag, '/dev/tty', ...args]);
      if (result.exitCode == 0) return result;
    }
  } catch (_) {}
  return null;
}
