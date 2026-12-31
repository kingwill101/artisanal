import '../runner/command.dart';
import '../runner/command_runner.dart';
import '../style/verbosity.dart';
import 'cli_environment.dart';
import 'command_format.dart';
import 'examples_registry.dart';
import 'targets.dart';

/// Supported `artisanal build --target` backends.
enum BuildTarget {
  /// `dart compile exe`.
  exe('exe'),

  /// `dart compile js`.
  js('js'),

  /// `dart compile wasm`.
  wasm('wasm');

  const BuildTarget(this.cliName);

  /// Subcommand passed to `dart compile`.
  final String cliName;

  /// Parses a user-supplied target name, or returns `null` when unsupported.
  static BuildTarget? tryParse(String raw) {
    final normalized = raw.trim().toLowerCase();
    for (final target in BuildTarget.values) {
      if (target.cliName == normalized) return target;
    }
    return null;
  }
}

/// Planned `artisanal build` child invocation.
class BuildPlan {
  /// Creates a build plan.
  const BuildPlan({
    required this.target,
    required this.buildTarget,
    required this.executable,
    required this.arguments,
    this.output,
  });

  /// Resolved source target.
  final ResolvedCliTarget target;

  /// Selected `dart compile` backend.
  final BuildTarget buildTarget;

  /// Child executable (`dart`).
  final String executable;

  /// Child argv list (never a shell string).
  final List<String> arguments;

  /// Explicit `--output` path, or `null` for `dart compile`'s default.
  final String? output;

  /// Child working directory.
  String get workingDirectory => target.workingDirectory;

  /// Entrypoint path passed to `dart compile`.
  String get entryPath => target.entryPath;
}

/// Plans `artisanal build <target>` without spawning a process.
Future<BuildPlan> planBuildCommand({
  required CliEnvironment environment,
  required String target,
  BuildTarget buildTarget = BuildTarget.exe,
  String? output,
  List<String> forwardedArguments = const [],
}) async {
  final resolved = await resolveCliTarget(
    environment: environment,
    target: target,
  );
  final arguments = <String>[
    'compile',
    buildTarget.cliName,
    if (output != null) ...['-o', output],
    ...forwardedArguments,
    resolved.entryPath,
  ];
  return BuildPlan(
    target: resolved,
    buildTarget: buildTarget,
    executable: 'dart',
    arguments: List.unmodifiable(arguments),
    output: output,
  );
}

/// `artisanal build <target> [--output PATH] [--target exe|wasm|js]`.
class BuildCommand extends Command<void> {
  BuildCommand(this.environment) {
    argParser
      ..addOption(
        'output',
        help:
            'Output path passed to `dart compile -o`. When omitted, dart '
            'compile\'s default naming is used: exe -> <entry>.exe next to '
            'the source; js -> out.js in the working directory; wasm -> '
            '<entry>.wasm (+ .mjs loader) next to the source.',
        valueHelp: 'PATH',
      )
      ..addOption(
        'target',
        defaultsTo: 'exe',
        help: 'Compilation target: exe, js, or wasm (default: exe).',
        valueHelp: 'exe|wasm|js',
      );
  }

  final CliEnvironment environment;

  @override
  String get name => 'build';

  @override
  String get description =>
      'Compile a registered example id or Dart file with `dart compile`.\n'
      '\n'
      'The target defaults to `exe`. Without --output, dart compile\'s default\n'
      'naming is used:\n'
      '  exe  -> <entry>.exe next to the source file\n'
      '  js   -> out.js in the working directory\n'
      '  wasm -> <entry>.wasm (+ <entry>.mjs loader) next to the source file\n'
      '\n'
      'Arguments after -- are forwarded to `dart compile`.\n'
      '\n'
      'Examples:\n'
      '  artisanal build simple\n'
      '  artisanal build simple --target exe --output build/simple\n'
      '  artisanal build path/to/script.dart --target js\n'
      '  artisanal build path/to/script.dart --target wasm -- --source-maps';

  @override
  String get summary => 'Compile an example or Dart file with dart compile.';

  bool get _verbose {
    final r = runner;
    return r is CommandRunner<void> &&
        r.verbosity.index >= Verbosity.verbose.index;
  }

  @override
  Future<void> run() async {
    final rawTarget = option('target') as String? ?? 'exe';
    final buildTarget = BuildTarget.tryParse(rawTarget);
    if (buildTarget == null) {
      writeErr(
        'error: unsupported build target "$rawTarget". '
        'Supported targets: exe, js, wasm.',
      );
      setExitCode(1);
      return;
    }

    final rest = argResults!.rest;
    if (rest.isEmpty) {
      writeErr('error: missing target.');
      writeErr(
        'Usage: artisanal build <target> [--output PATH] [--target exe|wasm|js]',
      );
      setExitCode(1);
      return;
    }

    final output = option('output') as String?;
    if (output != null && output.trim().isEmpty) {
      writeErr('error: --output requires a file path.');
      setExitCode(1);
      return;
    }

    final sourceTarget = rest.first;
    var forwarded = rest.sublist(1);
    if (forwarded.isNotEmpty && forwarded.first == '--') {
      forwarded = forwarded.sublist(1);
    }

    final BuildPlan plan;
    try {
      plan = await planBuildCommand(
        environment: environment,
        target: sourceTarget,
        buildTarget: buildTarget,
        output: output,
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
