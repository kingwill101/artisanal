import 'dart:io' as io;

/// Auto-detects the executable name from [io.Platform.script].
String detectExecutableName() {
  final script = io.Platform.script;
  final scriptPath = script.toFilePath();
  final basename = script.pathSegments.last;

  try {
    final cwd = io.Directory.current.path;
    if (scriptPath.startsWith(cwd)) {
      var relative = scriptPath.substring(cwd.length);
      final sep = io.Platform.pathSeparator;
      if (relative.startsWith(sep) ||
          relative.startsWith('/') ||
          relative.startsWith('\\')) {
        relative = relative.substring(1);
      }
      if (relative.endsWith('.dart')) {
        final execName = _executableName();
        return '$execName run $relative';
      }
      return relative.split(sep).last;
    }
  } catch (_) {}
  // Fallback: just use basename
  if (basename.endsWith('.dart')) {
    final execName = _executableName();
    return '$execName run $basename';
  }
  return basename;
}

String _executableName() {
  final path = io.Platform.executable;
  final name = path.split(io.Platform.pathSeparator).last;
  // Strip .exe on Windows for cleaner output.
  return name.endsWith('.exe') ? name.substring(0, name.length - 4) : name;
}

/// Whether stdout supports ANSI escape sequences on this platform.
bool get stdoutSupportsAnsiEscapes => io.stdout.supportsAnsiEscapes;

/// The terminal width of stdout, or null when stdout is not a terminal.
int? get stdoutTerminalColumns =>
    io.stdout.hasTerminal ? io.stdout.terminalColumns : null;

/// Sets the process exit code on this platform.
void setProcessExitCode(int code) => io.exitCode = code;
