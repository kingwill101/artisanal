import 'dart:convert';

import '../runner/command.dart';
import '../runner/command_runner.dart';
import 'cli_environment.dart';
import 'example_runner.dart';
import 'examples_picker.dart';
import 'examples_registry.dart';

/// Lists runnable examples from the shipped registry.
class ExamplesCommand extends Command<void> {
  ExamplesCommand(this.environment) {
    addSubcommand(ExamplesListCommand(environment));
    addSubcommand(ExamplesRunCommand(environment));
    addSubcommand(ExamplesPickerCommand(environment));
  }

  final CliEnvironment environment;

  @override
  String get name => 'examples';

  @override
  String get description =>
      'List and run the Artisanal example programs.\n'
      '\n'
      'On a TTY, `artisanal examples` opens an interactive picker; otherwise it\n'
      'lists examples.\n'
      '\n'
      'Examples:\n'
      '  artisanal examples\n'
      '  artisanal examples list --json\n'
      '  artisanal examples run simple\n'
      '  artisanal examples run simple -- --flag value';

  @override
  String get summary => 'List and run bundled examples.';
}

/// `artisanal examples list [--json]`.
class ExamplesListCommand extends Command<void> {
  ExamplesListCommand(this.environment) {
    argParser.addFlag(
      'json',
      negatable: false,
      help: 'Print the example registry as JSON.',
    );
  }

  final CliEnvironment environment;

  @override
  String get name => 'list';

  @override
  String get description =>
      'List available examples from examples_registry.json.\n'
      '\n'
      'Examples:\n'
      '  artisanal examples list\n'
      '  artisanal examples list --json';

  @override
  String get summary => 'List available examples.';

  @override
  bool get takesArguments => false;

  @override
  Future<void> run() async {
    final ExamplesRegistry registry;
    try {
      registry = await loadExamplesRegistry(environment);
    } on ExamplesRegistryException catch (error) {
      reportExamplesRegistryError(error, writeErr);
      setExitCode(1);
      return;
    }

    if (option('json') as bool) {
      writeOut(const JsonEncoder.withIndent('  ').convert(registry.toJson()));
      return;
    }

    writeExamplesListing(registry, writeOut);
  }
}

/// Writes the plain-text example listing shared by `examples list` and the
/// non-interactive picker fallback.
void writeExamplesListing(
  ExamplesRegistry registry,
  void Function(String line) writeOut,
) {
  if (registry.entries.isEmpty) {
    writeOut('No examples registered.');
    return;
  }

  final idWidth = registry.entries
      .map((entry) => entry.id.length)
      .reduce((a, b) => a > b ? a : b);
  writeOut('Examples (${registry.entries.length}):');
  for (final entry in registry.entries) {
    writeOut(
      '  ${entry.id.padRight(idWidth)}  [${entry.kind.name}] '
      '${entry.title} - ${entry.summary}',
    );
  }
  writeOut('');
  writeOut('Run one with: artisanal examples run <id> [-- args...]');
}

/// `artisanal examples picker` (also what bare `artisanal examples` becomes).
///
/// Interactive on a TTY when prompts are enabled; otherwise prints the same
/// listing as `examples list`.
class ExamplesPickerCommand extends Command<void> {
  ExamplesPickerCommand(this.environment);

  final CliEnvironment environment;

  @override
  String get name => 'picker';

  @override
  bool get hidden => true;

  @override
  String get description =>
      'Pick and run an example interactively (TTY only; lists otherwise).';

  @override
  String get summary => 'Pick and run an example interactively.';

  @override
  bool get takesArguments => false;

  bool get _runnerInteractive {
    final r = runner;
    return r is CommandRunner<void> ? r.interactive : true;
  }

  @override
  Future<void> run() async {
    final ExamplesRegistryLocation location;
    final ExamplesRegistry registry;
    try {
      location = await resolveExamplesRegistryLocation(environment);
      registry = loadExamplesRegistryAt(
        registryPath: location.registryPath,
        packageRoot: location.packageRoot,
      );
    } on ExamplesRegistryException catch (error) {
      reportExamplesRegistryError(error, writeErr);
      setExitCode(1);
      return;
    }

    final canPrompt =
        _runnerInteractive &&
        environment.terminal().isTerminal &&
        registry.entries.isNotEmpty;
    if (!canPrompt) {
      writeExamplesListing(registry, writeOut);
      return;
    }

    final session = ExamplesPickerSession(
      environment: environment,
      registry: registry,
      location: location,
    );
    setExitCode(await session.run());
  }
}

/// `artisanal examples run <id> [-- args...]`.
class ExamplesRunCommand extends Command<void> {
  ExamplesRunCommand(this.environment);

  final CliEnvironment environment;

  @override
  String get name => 'run';

  @override
  String get description =>
      'Run an example by id with dart run, forwarding arguments after --.\n'
      '\n'
      'Examples:\n'
      '  artisanal examples run simple\n'
      '  artisanal examples run simple -- --name world';

  @override
  String get summary => 'Run a bundled example by id.';

  @override
  Future<void> run() async {
    final rest = argResults!.rest;
    if (rest.isEmpty) {
      writeErr('error: missing example id.');
      writeErr('Usage: artisanal examples run <id> [-- args...]');
      setExitCode(1);
      return;
    }

    final id = rest.first;
    var forwarded = rest.sublist(1);
    if (forwarded.isNotEmpty && forwarded.first == '--') {
      forwarded = forwarded.sublist(1);
    }

    final ExamplesRegistry registry;
    final ExamplesRegistryLocation location;
    try {
      location = await resolveExamplesRegistryLocation(environment);
      registry = loadExamplesRegistryAt(
        registryPath: location.registryPath,
        packageRoot: location.packageRoot,
      );
    } on ExamplesRegistryException catch (error) {
      reportExamplesRegistryError(error, writeErr);
      setExitCode(1);
      return;
    }

    final entry = registry.byId(id);
    if (entry == null) {
      final suggestions = closestExampleIds(
        id,
        registry.entries.map((candidate) => candidate.id),
      );
      writeErr('error: unknown example id "$id".');
      if (suggestions.isNotEmpty) {
        writeErr('Did you mean:');
        for (final suggestion in suggestions) {
          writeErr('  $suggestion');
        }
      }
      writeErr(
        'Run `artisanal examples list` to see all '
        '${registry.entries.length} examples.',
      );
      setExitCode(1);
      return;
    }

    final result = await runExampleEntry(
      environment: environment,
      location: location,
      entry: entry,
      forwardedArguments: forwarded,
    );
    if (result.error != null) {
      writeExampleError(writeErr, result.error!);
    }
    setExitCode(result.exitCode);
  }
}
