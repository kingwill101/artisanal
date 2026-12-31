import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;

import 'cli_environment.dart';

/// Kind of example shipped in the registry.
enum ExampleKind { tea, widgets }

/// One runnable example entry.
class ExampleEntry {
  const ExampleEntry({
    required this.id,
    required this.title,
    required this.summary,
    required this.sourcePath,
    required this.kind,
    this.requiresFlutter = false,
  });

  /// Unique kebab/snake identifier used by `examples run <id>`.
  final String id;

  /// Human title.
  final String title;

  /// One-line summary.
  final String summary;

  /// Package-relative path to the runnable Dart source.
  final String sourcePath;

  /// Example kind.
  final ExampleKind kind;

  /// Whether Flutter SDK tooling is required to run it.
  final bool requiresFlutter;

  /// Stable JSON representation.
  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'summary': summary,
    'sourcePath': sourcePath,
    'kind': kind.name,
    'requiresFlutter': requiresFlutter,
  };
}

/// Validated examples registry.
///
/// The shipped `examples_registry.json` is seeded from the curated entries in
/// `website/scripts/examples.json` (the artisanal core/tui examples) and
/// completed with the newer `example/tui/examples` programs, using the
/// package-relative fields the published CLI can validate on its own.
class ExamplesRegistry {
  const ExamplesRegistry(this.entries);

  /// Entries in registry order.
  final List<ExampleEntry> entries;

  /// Finds an entry by exact id.
  ExampleEntry? byId(String id) {
    for (final entry in entries) {
      if (entry.id == id) return entry;
    }
    return null;
  }

  /// Stable JSON payload for `examples list --json`.
  Map<String, Object?> toJson() => {
    // Registry schema version; bump only when the JSON contract changes.
    'version': 1,
    'entries': [for (final entry in entries) entry.toJson()],
  };
}

/// Raised when the examples registry fails validation.
class ExamplesRegistryException implements Exception {
  ExamplesRegistryException(this.problems);

  /// All validation problems, collected so one run reports every issue.
  final List<String> problems;

  @override
  String toString() => problems.join('\n');
}

/// Resolved location of the registry file and its package root.
typedef ExamplesRegistryLocation = ({String packageRoot, String registryPath});

/// Writes the validation problems in [error] as CLI error lines.
void reportExamplesRegistryError(
  ExamplesRegistryException error,
  void Function(String line) writeErr,
) {
  writeErr(
    'error: examples registry is invalid '
    '(${error.problems.length} problem${error.problems.length == 1 ? '' : 's'}):',
  );
  for (final problem in error.problems) {
    writeErr('  - $problem');
  }
}

/// Returns registered example ids closest to [query], sorted by distance.
List<String> closestExampleIds(
  String query,
  Iterable<String> ids, {
  int maxDistance = 3,
  int limit = 5,
}) {
  final scored = <({String id, int distance})>[];
  for (final id in ids) {
    final distance = _editDistance(query, id);
    if (distance <= maxDistance) scored.add((id: id, distance: distance));
  }
  scored.sort((a, b) {
    final byDistance = a.distance.compareTo(b.distance);
    return byDistance != 0 ? byDistance : a.id.compareTo(b.id);
  });
  return scored.take(limit).map((entry) => entry.id).toList();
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

/// Resolves the registry file for [environment].
Future<ExamplesRegistryLocation> resolveExamplesRegistryLocation(
  CliEnvironment environment,
) async {
  final configuredPath = environment.registryPath;
  if (configuredPath != null) {
    final registryPath = p.normalize(p.absolute(configuredPath));
    final packageRoot = environment.packageRoot != null
        ? p.normalize(p.absolute(environment.packageRoot!))
        : p.dirname(registryPath);
    return (packageRoot: packageRoot, registryPath: registryPath);
  }
  final packageRoot = environment.packageRoot != null
      ? p.normalize(p.absolute(environment.packageRoot!))
      : p.normalize(p.absolute(await resolveArtisanalPackageRoot()));
  return (
    packageRoot: packageRoot,
    registryPath: p.join(packageRoot, 'examples_registry.json'),
  );
}

/// Locates the installed `artisanal` package root.
Future<String> resolveArtisanalPackageRoot() async {
  final resolved = await Isolate.resolvePackageUri(
    Uri.parse('package:artisanal/artisanal.dart'),
  );
  if (resolved != null && resolved.scheme == 'file') {
    // .../lib/artisanal.dart -> package root.
    return p.dirname(p.dirname(resolved.toFilePath()));
  }
  final script = Platform.script;
  if (script.scheme == 'file') {
    final scriptPath = script.toFilePath();
    final parent = p.dirname(scriptPath);
    if (p.basename(parent) == 'bin') return p.dirname(parent);
  }
  throw StateError(
    'Could not locate the artisanal package root for examples_registry.json.',
  );
}

/// Loads and validates the registry for [environment].
Future<ExamplesRegistry> loadExamplesRegistry(
  CliEnvironment environment,
) async {
  final location = await resolveExamplesRegistryLocation(environment);
  return loadExamplesRegistryAt(
    registryPath: location.registryPath,
    packageRoot: location.packageRoot,
  );
}

/// Reads and validates a registry file, throwing [ExamplesRegistryException]
/// with every problem found.
ExamplesRegistry loadExamplesRegistryAt({
  required String registryPath,
  required String packageRoot,
}) {
  final normalizedRoot = p.normalize(p.absolute(packageRoot));
  final String content;
  try {
    content = File(registryPath).readAsStringSync();
  } catch (_) {
    throw ExamplesRegistryException(['registry file not found: $registryPath']);
  }

  final dynamic decoded;
  try {
    decoded = jsonDecode(content);
  } on FormatException catch (error) {
    throw ExamplesRegistryException([
      'invalid JSON in $registryPath: ${error.message}',
    ]);
  }

  if (decoded is! Map<String, dynamic>) {
    throw ExamplesRegistryException(['registry must be a JSON object']);
  }
  if (decoded.containsKey('version') && decoded['version'] is! int) {
    throw ExamplesRegistryException(['registry "version" must be an integer']);
  }
  final rawEntries = decoded['entries'];
  if (rawEntries is! List) {
    throw ExamplesRegistryException([
      'registry must contain an "entries" array',
    ]);
  }

  final problems = <String>[];
  final idCounts = <String, int>{};
  final entries = <ExampleEntry>[];

  for (var index = 0; index < rawEntries.length; index++) {
    final location = 'entries[$index]';
    final raw = rawEntries[index];
    if (raw is! Map<String, dynamic>) {
      problems.add('$location must be an object');
      continue;
    }

    String? requireString(String key) {
      final value = raw[key];
      if (value is! String || value.trim().isEmpty) {
        problems.add('$location: "$key" must be a non-empty string');
        return null;
      }
      return value;
    }

    final id = requireString('id');
    final title = requireString('title');
    final summary = requireString('summary');
    final sourcePath = requireString('sourcePath');

    ExampleKind? kind;
    final rawKind = raw['kind'];
    if (rawKind is! String ||
        !ExampleKind.values.any((value) => value.name == rawKind)) {
      problems.add(
        '$location: "kind" must be one of: '
        '${ExampleKind.values.map((value) => value.name).join(', ')}',
      );
    } else {
      kind = ExampleKind.values.firstWhere((value) => value.name == rawKind);
    }

    var requiresFlutter = false;
    if (raw.containsKey('requiresFlutter')) {
      final value = raw['requiresFlutter'];
      if (value is! bool) {
        problems.add('$location: "requiresFlutter" must be a boolean');
      } else {
        requiresFlutter = value;
      }
    }

    var pathValid = false;
    if (sourcePath != null) {
      final normalizedSource = sourcePath.replaceAll('\\', '/');
      final segments = normalizedSource
          .split('/')
          .where((segment) => segment.isNotEmpty)
          .toList();
      final escapes =
          p.isAbsolute(sourcePath) ||
          normalizedSource.startsWith('/') ||
          RegExp(r'^[A-Za-z]:').hasMatch(sourcePath) ||
          segments.contains('..');
      if (escapes) {
        problems.add(
          '$location: sourcePath "$sourcePath" is outside the package root',
        );
      } else {
        final resolved = p.normalize(p.joinAll([normalizedRoot, ...segments]));
        if (!p.isWithin(normalizedRoot, resolved)) {
          problems.add(
            '$location: sourcePath "$sourcePath" is outside the package root',
          );
        } else if (FileSystemEntity.typeSync(resolved) !=
            FileSystemEntityType.file) {
          problems.add('$location: missing source file "$sourcePath"');
        } else {
          pathValid = true;
        }
      }
    }

    if (id != null) {
      idCounts[id] = (idCounts[id] ?? 0) + 1;
    }
    if (id != null &&
        title != null &&
        summary != null &&
        sourcePath != null &&
        kind != null &&
        pathValid) {
      entries.add(
        ExampleEntry(
          id: id,
          title: title,
          summary: summary,
          sourcePath: sourcePath,
          kind: kind,
          requiresFlutter: requiresFlutter,
        ),
      );
    }
  }

  for (final entry in idCounts.entries) {
    if (entry.value > 1) {
      problems.add('duplicate id "${entry.key}" appears ${entry.value} times');
    }
  }

  if (problems.isNotEmpty) {
    throw ExamplesRegistryException(problems);
  }
  return ExamplesRegistry(List.unmodifiable(entries));
}
