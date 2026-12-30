import 'dart:convert';

import '../runner/command.dart';
import 'cli_environment.dart';
import 'examples_registry.dart';

/// Lists runnable examples from the shipped registry.
class ExamplesCommand extends Command<void> {
  ExamplesCommand(this.environment) {
    addSubcommand(ExamplesListCommand(environment));
    addSubcommand(ExamplesRunCommand(environment));
  }

  final CliEnvironment environment;

  @override
  String get name => 'examples';

  @override
  String get description =>
      'List and run the Artisanal example programs.\n'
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
      _reportRegistryError(this, error);
      setExitCode(1);
      return;
    }

    if (option('json') as bool) {
      writeOut(const JsonEncoder.withIndent('  ').convert(registry.toJson()));
      return;
    }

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
      _reportRegistryError(this, error);
      setExitCode(1);
      return;
    }

    final entry = registry.byId(id);
    if (entry == null) {
      final suggestions = _closestIds(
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

    if (entry.requiresFlutter && environment.flutter() == null) {
      writeErr(
        'error: example "${entry.id}" requires the Flutter SDK, but `flutter` was not found.',
      );
      writeErr(
        'Install Flutter (https://docs.flutter.dev/get-started/install) and ensure `flutter` is on PATH.',
      );
      setExitCode(1);
      return;
    }

    try {
      final code = await environment.runProcess('dart', [
        'run',
        entry.sourcePath,
        ...forwarded,
      ], workingDirectory: location.packageRoot);
      setExitCode(code);
    } catch (error) {
      writeErr(
        'error: failed to launch `dart run ${entry.sourcePath}`: $error',
      );
      setExitCode(1);
    }
  }
}

void _reportRegistryError(
  Command<void> command,
  ExamplesRegistryException error,
) {
  command.writeErr(
    'error: examples registry is invalid '
    '(${error.problems.length} problem${error.problems.length == 1 ? '' : 's'}):',
  );
  for (final problem in error.problems) {
    command.writeErr('  - $problem');
  }
}

List<String> _closestIds(String query, Iterable<String> ids) {
  final scored = <({String id, int distance})>[];
  for (final id in ids) {
    final distance = _editDistance(query, id);
    if (distance <= 3) scored.add((id: id, distance: distance));
  }
  scored.sort((a, b) {
    final byDistance = a.distance.compareTo(b.distance);
    return byDistance != 0 ? byDistance : a.id.compareTo(b.id);
  });
  return scored.take(5).map((entry) => entry.id).toList();
}

int _editDistance(String a, String b) {
  if (a == b) return 0;
  if (a.isEmpty) return b.length;
  if (b.isEmpty) return a.length;
  var previous = List<int>.generate(b.length + 1, (index) => index);
  var current = List<int>.filled(b.length + 1, 0);
  for (var i = 0; i < a.length; i++) {
    current[0] = i + 1;
    for (var j = 0; j < b.length; j++) {
      final cost = a.codeUnitAt(i) == b.codeUnitAt(j) ? 0 : 1;
      final deletion = previous[j + 1] + 1;
      final insertion = current[j] + 1;
      final substitution = previous[j] + cost;
      var best = deletion < insertion ? deletion : insertion;
      if (substitution < best) best = substitution;
      current[j + 1] = best;
    }
    final swap = previous;
    previous = current;
    current = swap;
  }
  return previous[b.length];
}
