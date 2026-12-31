import 'dart:io' as io;

import 'package:path/path.dart' as p;

import '../platform/platform.dart' as platform;
import '../terminal/terminal_base.dart' show Terminal;
import '../tui/model.dart' show Model;
import '../terminal/terminal_io_impl.dart' show StdioTerminal;
import 'project_layout.dart';

/// Returns the running Dart SDK version string (for example `3.14.0`).
typedef DartVersionProbe = String Function();

/// Detected Flutter SDK installation metadata.
typedef FlutterInstallation = ({String? version, String? path});

/// Returns the detected Flutter SDK, or `null` when Flutter is absent.
typedef FlutterProbe = FlutterInstallation? Function();

/// Returns the terminal surface used for capability reporting.
typedef TerminalProbe = Terminal Function();

/// Runs an interactive TUI [Model] until it exits.
///
/// The default implementation launches a real `Program`; tests inject a
/// headless runner so they can drive the model without touching a terminal.
typedef InteractiveProgramRunner = Future<void> Function(Model model);

/// Runs [executable] with an argv list and returns its exit code.
///
/// The default implementation inherits stdio so child output streams and
/// interactive examples keep a real TTY. Tests inject their own runner.
typedef ProcessRunner = Future<int> Function(
  String executable,
  List<String> arguments, {
  String? workingDirectory,
  Map<String, String>? environment,
});

/// Injectable host environment for Artisanal CLI commands.
///
/// Output, error output, and exit codes stay on the existing
/// `CommandRunner` callbacks; this object carries only the filesystem,
/// terminal, SDK, and process seams that need deterministic test doubles.
class CliEnvironment {
  CliEnvironment({
    String? cwd,
    DartVersionProbe? dartVersion,
    FlutterProbe? flutter,
    TerminalProbe? terminal,
    ProjectProbe? project,
    ProcessRunner? runProcess,
    this.runInteractive,
    this.registryPath,
    this.packageRoot,
  }) : cwd = cwd ?? io.Directory.current.path,
       dartVersion = dartVersion ?? _defaultDartVersion,
       flutter = flutter ?? detectFlutterInstallation,
       terminal = terminal ?? _defaultTerminal,
       project = project ?? detectProject,
       runProcess = runProcess ?? _defaultRunProcess;

  /// Working directory used for relative paths and project discovery.
  final String cwd;

  /// Dart SDK version probe.
  final DartVersionProbe dartVersion;

  /// Optional Flutter SDK probe.
  final FlutterProbe flutter;

  /// Terminal capability probe.
  final TerminalProbe terminal;

  /// Nearest pubspec/workspace probe.
  final ProjectProbe project;

  /// Child process runner used by check, examples run, run, and build.
  final ProcessRunner runProcess;

  /// Optional interactive TUI runner used by the examples picker.
  ///
  /// `null` means the picker launches the real `Program` loop.
  final InteractiveProgramRunner? runInteractive;

  /// Optional override for `examples_registry.json` (used by tests/tooling).
  final String? registryPath;

  /// Optional package root used to resolve registry source paths.
  final String? packageRoot;
}

String _defaultDartVersion() => platform.dartVersion;

Terminal _defaultTerminal() => StdioTerminal();

Future<int> _defaultRunProcess(
  String executable,
  List<String> arguments, {
  String? workingDirectory,
  Map<String, String>? environment,
}) {
  return platform.runProcessInherited(
    executable,
    arguments,
    workingDirectory: workingDirectory,
    environment: environment,
  );
}

/// Finds Flutter via `FLUTTER_ROOT` or `PATH` without spawning a process.
FlutterInstallation? detectFlutterInstallation() {
  final environment = platform.environment;
  final executableNames = platform.isWindows
      ? const ['flutter.bat', 'flutter.exe', 'flutter']
      : const ['flutter'];

  String? findInRoot(String root) {
    for (final name in executableNames) {
      final candidate = p.join(root, 'bin', name);
      if (io.File(candidate).existsSync()) return candidate;
    }
    return null;
  }

  final flutterRoot = environment['FLUTTER_ROOT']?.trim();
  if (flutterRoot != null && flutterRoot.isNotEmpty) {
    final executable = findInRoot(flutterRoot);
    if (executable != null) {
      return _buildFlutterInstallation(
        executable,
        p.normalize(p.absolute(flutterRoot)),
      );
    }
  }

  final pathValue = environment['PATH'] ?? environment['Path'] ?? '';
  final separator = platform.isWindows ? ';' : ':';
  for (final rawDir in pathValue.split(separator)) {
    final dir = rawDir.trim();
    if (dir.isEmpty) continue;
    for (final name in executableNames) {
      final candidate = p.join(dir, name);
      if (!io.File(candidate).existsSync()) continue;
      final binDir = p.dirname(candidate);
      final root = p.basename(binDir) == 'bin' ? p.dirname(binDir) : binDir;
      return _buildFlutterInstallation(candidate, root);
    }
  }
  return null;
}

FlutterInstallation _buildFlutterInstallation(String executable, String root) {
  String? version;
  try {
    final versionFile = io.File(p.join(root, 'version'));
    if (versionFile.existsSync()) {
      final value = versionFile.readAsStringSync().trim();
      if (value.isNotEmpty) version = value.split(RegExp(r'\s+')).first;
    }
  } catch (_) {
    // Version metadata is best-effort; presence is the actual check.
  }
  return (version: version, path: executable);
}
