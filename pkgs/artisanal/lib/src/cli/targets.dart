import 'dart:io';

import 'package:path/path.dart' as p;

import 'cli_environment.dart';
import 'examples_registry.dart';

/// Raised when a `run`/`build` target is neither a registry id nor a `.dart`
/// file path.
class CliTargetException implements Exception {
  /// Creates a target resolution error with optional close id suggestions.
  CliTargetException(this.message, {this.suggestions = const []});

  /// Human-readable reason shown after `error: `.
  final String message;

  /// Registered example ids close to the requested target.
  final List<String> suggestions;

  @override
  String toString() => message;
}

/// A resolved `run`/`build` target.
class ResolvedCliTarget {
  /// Creates a resolved target.
  const ResolvedCliTarget({
    required this.entryPath,
    required this.workingDirectory,
    this.example,
  });

  /// Entrypoint argument passed to `dart run` / `dart compile`.
  ///
  /// Registered examples use the package-relative `sourcePath`; file targets
  /// keep the path as the user supplied it.
  final String entryPath;

  /// Child process working directory.
  final String workingDirectory;

  /// Matching registry entry, when the target was an example id.
  final ExampleEntry? example;

  /// Whether the matched registry entry requires the Flutter SDK.
  bool get requiresFlutter => example?.requiresFlutter ?? false;
}

/// Resolves [target] as a registered example id, or else as an existing
/// `.dart` file path.
///
/// Throws [ExamplesRegistryException] when the registry is invalid and
/// [CliTargetException] when the target does not resolve to a runnable entry.
Future<ResolvedCliTarget> resolveCliTarget({
  required CliEnvironment environment,
  required String target,
}) async {
  final location = await resolveExamplesRegistryLocation(environment);
  final registry = loadExamplesRegistryAt(
    registryPath: location.registryPath,
    packageRoot: location.packageRoot,
  );

  final example = registry.byId(target);
  if (example != null) {
    return ResolvedCliTarget(
      entryPath: example.sourcePath,
      workingDirectory: location.packageRoot,
      example: example,
    );
  }

  final resolvedPath = p.normalize(
    p.isAbsolute(target) ? target : p.join(environment.cwd, target),
  );
  final type = FileSystemEntity.typeSync(resolvedPath);
  if (type == FileSystemEntityType.notFound) {
    throw CliTargetException(
      'target "$target" is neither a registered example id nor an existing '
      'Dart file.',
      suggestions: closestExampleIds(
        target,
        registry.entries.map((entry) => entry.id),
      ),
    );
  }
  if (type == FileSystemEntityType.directory) {
    throw CliTargetException(
      'target "$target" is a directory; pass a .dart file path or a '
      'registered example id.',
    );
  }
  if (type != FileSystemEntityType.file) {
    throw CliTargetException(
      'target "$target" is not a readable Dart file: $resolvedPath',
    );
  }
  if (p.extension(resolvedPath).toLowerCase() != '.dart') {
    throw CliTargetException(
      'target "$target" is not a Dart file (.dart): $resolvedPath',
    );
  }

  return ResolvedCliTarget(
    entryPath: target,
    workingDirectory: environment.cwd,
  );
}
