import 'dart:io';

import 'package:artisanal/src/cli/artisanal_cli.dart';
import 'package:test/test.dart' show addTearDown;
import 'package:artisanal/src/cli/cli_environment.dart';
import 'package:artisanal/terminal.dart' show StringTerminal;

/// Captured result of running the CLI in-process.
class CliRunResult {
  const CliRunResult({
    required this.stdout,
    required this.stderr,
    required this.exitCode,
  });

  final String stdout;
  final String stderr;
  final int exitCode;
}

/// Runs the Artisanal CLI with captured output and exit code.
Future<CliRunResult> runCli(
  List<String> arguments, {
  required CliEnvironment environment,
}) async {
  final stdoutBuffer = StringBuffer();
  final stderrBuffer = StringBuffer();
  var exitCode = 0;
  final runner = buildArtisanalRunner(
    environment: environment,
    out: (line) => stdoutBuffer.writeln(line),
    err: (line) => stderrBuffer.writeln(line),
    setExitCode: (code) => exitCode = code,
    ansi: false,
  );
  await runner.run(arguments);
  return CliRunResult(
    stdout: stdoutBuffer.toString(),
    stderr: stderrBuffer.toString(),
    exitCode: exitCode,
  );
}

/// Creates a temporary directory and deletes it when [test] tears down.
Directory createTempDir(String prefix) {
  final directory = Directory.systemTemp.createTempSync(prefix);
  addTearDown(() {
    if (directory.existsSync()) directory.deleteSync(recursive: true);
  });
  return directory;
}

/// A fake terminal backed by the existing [StringTerminal] test double.
class NonTtyTerminal extends StringTerminal {
  NonTtyTerminal()
    : super(terminalWidth: 80, terminalHeight: 24, ansiSupport: false);

  @override
  bool get isTerminal => false;
}
