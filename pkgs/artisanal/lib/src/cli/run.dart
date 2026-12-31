import '../runner/command.dart';
import '../runner/command_runner.dart';
import '../style/verbosity.dart';
import 'cli_environment.dart';
import 'command_format.dart';
import 'example_runner.dart';
import 'examples_registry.dart';
import 'targets.dart';

/// Planned `artisanal run` child invocation.
class RunPlan {
  /// Creates a run plan.
  const RunPlan({
    required this.target,
    required this.executable,
    required this.arguments,
  });

  /// Resolved target metadata.
  final ResolvedCliTarget target;

  /// Child executable (`dart`).
  final String executable;

  /// Child argv list (never a shell string).
  final List<String> arguments;

  /// Child working directory.
  String get workingDirectory => target.workingDirectory;

  /// Entrypoint path passed to `dart run`.
  String get entryPath => target.entryPath;
}

/// Plans `artisanal run <target> [-- args...]` without spawning a process.
Future<RunPlan> planRunCommand({
  required CliEnvironment environment,
  required String target,
  List<String> forwardedArguments = const [],
}) async {
  final resolved = await resolveCliTarget(
    environment: environment,
    target: target,
  );
  return RunPlan(
    target: resolved,
    executable: 'dart',
    arguments: ['run', resolved.entryPath, ...forwardedArguments],
  );
}

/// `artisanal run <target> [-- args...]`.
class RunCommand extends Command<void> {
  RunCommand(this.environment);

  final CliEnvironment environment;

  @override
  String get name => 'run';

  @override
  String get description =>
      'Run a registered example id or a Dart file with `dart run`.\n'
      '\n'
      'Arguments after -- are forwarded to the child process. Child output\n'
      'streams through inherited stdio and the child exit code is returned.\n'
      '\n'
      'Examples:\n'
      '  artisanal run simple\n'
      '  artisanal run simple -- --name world\n'
      '  artisanal run path/to/script.dart -- --flag';

  @override
  String get summary => 'Run a registered example or Dart file.';

  bool get _verbose {
    final r = runner;
    return r is CommandRunner<void> &&
        r.verbosity.index >= Verbosity.verbose.index;
  }

  @override
  Future<void> run() async {
    final rest = argResults!.rest;
    if (rest.isEmpty) {
      writeErr('error: missing target.');
      writeErr('Usage: artisanal run <target> [-- args...]');
      setExitCode(1);
      return;
    }

    final target = rest.first;
    var forwarded = rest.sublist(1);
    if (forwarded.isNotEmpty && forwarded.first == '--') {
      forwarded = forwarded.sublist(1);
    }

    final RunPlan plan;
    try {
      plan = await planRunCommand(
        environment: environment,
        target: target,
        forwardedArguments: List.unmodifiable(forwarded),
      );
    } on ExamplesRegistryException catch (error) {
      reportExamplesRegistryError(error, writeErr);
      setExitCode(1);
      return;
    } on CliTargetException catch (error) {
      writeErr('error: ${error.message}');
      if (error.suggestions.isNotEmpty) {
        writeErr('Did you mean:');
        for (final suggestion in error.suggestions) {
          writeErr('  $suggestion');
        }
      }
      writeErr(
        'Pass an example id from `artisanal examples list` or a .dart file path.',
      );
      setExitCode(1);
      return;
    }

    final flutterError = flutterRequirementError(
      plan.target.example,
      environment,
    );
    if (flutterError != null) {
      writeExampleError(writeErr, flutterError);
      setExitCode(1);
      return;
    }

    final commandLine = formatProcessCommand(plan.executable, plan.arguments);
    if (_verbose) {
      writeErr('> $commandLine');
    }

    try {
      final code = await environment.runProcess(
        plan.executable,
        plan.arguments,
        workingDirectory: plan.workingDirectory,
      );
      setExitCode(code);
    } catch (error) {
      writeErr('error: failed to launch `$commandLine`: $error');
      setExitCode(1);
    }
  }
}
