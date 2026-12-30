import 'dart:convert' show LineSplitter;
import 'dart:io';

import 'package:path/path.dart' as p;

/// Projects the CLI can run inside, as reported by [detectProject].
enum ProjectKind {
  /// No `pubspec.yaml` was found walking up from the requested directory.
  none,

  /// A standalone Dart package.
  package,

  /// A Dart workspace root (`workspace:` in its `pubspec.yaml`).
  workspaceRoot,

  /// A member package of an enclosing Dart workspace.
  workspaceMember,
}

/// Parsed fields of a `pubspec.yaml` needed by the CLI.
///
/// This is a deliberately small line parser instead of a YAML dependency: the
/// CLI only reads package identity, workspace membership, SDK constraint, and
/// whether Flutter SDK dependencies are present.
class PubspecInfo {
  const PubspecInfo({
    required this.path,
    required this.directory,
    this.name,
    this.sdkConstraint,
    this.resolutionWorkspace = false,
    this.workspace = const [],
    this.hasFlutterSdkDependency = false,
  });

  /// Absolute path to `pubspec.yaml`.
  final String path;

  /// Absolute directory containing [path].
  final String directory;

  /// Top-level `name:` value, when present.
  final String? name;

  /// `environment: sdk:` constraint, when present.
  final String? sdkConstraint;

  /// Whether `resolution: workspace` is declared.
  final bool resolutionWorkspace;

  /// Raw `workspace:` member paths, relative to [directory].
  final List<String> workspace;

  /// Whether any dependency block declares `sdk: flutter`.
  final bool hasFlutterSdkDependency;

  /// Whether this package should be checked with `flutter analyze` / `flutter
  /// test` instead of the plain `dart` tools.
  ///
  /// Any package depending on the Flutter SDK needs it, and `artisanal_widgets`
  /// is the workspace's widget package whose suite runs under `flutter test`
  /// (see the package AGENTS.md) even though it is pure Dart.
  bool get requiresFlutterTooling =>
      hasFlutterSdkDependency || name == 'artisanal_widgets';
}

/// A Dart package identified by its directory and parsed pubspec.
class PackageInfo {
  const PackageInfo({required this.directory, required this.pubspec});

  /// Absolute package directory.
  final String directory;

  /// Parsed `pubspec.yaml` for this package.
  final PubspecInfo pubspec;

  /// Package name, falling back to the directory basename.
  String get name => pubspec.name ?? p.basename(directory);

  /// Absolute path to the package's `pubspec.yaml`.
  String get pubspecPath => pubspec.path;

  /// Whether checks for this package use Flutter's tooling.
  bool get requiresFlutterTooling => pubspec.requiresFlutterTooling;
}

/// A Dart workspace root and its resolved member packages.
class WorkspaceInfo {
  const WorkspaceInfo({
    required this.rootDirectory,
    required this.rootPubspec,
    required this.members,
  });

  /// Absolute workspace root directory.
  final String rootDirectory;

  /// Parsed root `pubspec.yaml`.
  final PubspecInfo rootPubspec;

  /// Existing member packages listed in the root `workspace:` list, in order.
  final List<PackageInfo> members;

  /// SDK constraint inherited from the workspace root, when present.
  String? get sdkConstraint => rootPubspec.sdkConstraint;
}

/// Result of locating the nearest pubspec/workspace for a directory.
class ProjectInfo {
  const ProjectInfo.none()
    : kind = ProjectKind.none,
      package = null,
      workspace = null,
      listedInWorkspace = true;

  const ProjectInfo.package({required this.package})
    : kind = ProjectKind.package,
      workspace = null,
      listedInWorkspace = true;

  const ProjectInfo.workspaceRoot({required this.workspace})
    : kind = ProjectKind.workspaceRoot,
      package = null,
      listedInWorkspace = true;

  const ProjectInfo.workspaceMember({
    required this.package,
    required this.workspace,
    this.listedInWorkspace = true,
  }) : kind = ProjectKind.workspaceMember;

  /// Detected project shape.
  final ProjectKind kind;

  /// Nearest package, for [ProjectKind.package] and
  /// [ProjectKind.workspaceMember].
  final PackageInfo? package;

  /// Enclosing workspace, for workspace kinds.
  final WorkspaceInfo? workspace;

  /// Whether a `resolution: workspace` package is listed in the workspace root.
  final bool listedInWorkspace;
}

/// Injectable project detector used by doctor and check.
typedef ProjectProbe = ProjectInfo Function(String directory);

/// Reads and parses [pubspecPath], or returns `null` when unreadable.
PubspecInfo? readPubspecInfo(String pubspecPath) {
  String content;
  try {
    content = File(pubspecPath).readAsStringSync();
  } catch (_) {
    return null;
  }

  String? name;
  String? sdkConstraint;
  var resolutionWorkspace = false;
  var hasFlutterSdkDependency = false;
  final workspace = <String>[];
  String? topSection;

  for (final rawLine in const LineSplitter().convert(content)) {
    final line = _stripComment(rawLine);
    final trimmed = line.trim();
    if (trimmed.isEmpty) continue;
    final indent = line.length - line.trimLeft().length;

    if (indent == 0) {
      final colon = trimmed.indexOf(':');
      if (colon < 0) {
        topSection = null;
        continue;
      }
      final key = trimmed.substring(0, colon).trim();
      final value = trimmed.substring(colon + 1).trim();
      topSection = key;
      if (key == 'name' && value.isNotEmpty) {
        name = _unquote(value);
      } else if (key == 'resolution') {
        resolutionWorkspace = _unquote(value) == 'workspace';
      }
      continue;
    }

    if (topSection == 'environment' && trimmed.startsWith('sdk:')) {
      final value = _unquote(trimmed.substring('sdk:'.length).trim());
      if (value.isNotEmpty) sdkConstraint = value;
      continue;
    }
    if (topSection == 'workspace' && trimmed.startsWith('-')) {
      final value = _unquote(trimmed.substring(1).trim());
      if (value.isNotEmpty) workspace.add(value);
      continue;
    }
    if (topSection == 'dependencies' ||
        topSection == 'dev_dependencies' ||
        topSection == 'dependency_overrides') {
      if (trimmed.startsWith('sdk:')) {
        final value = _unquote(trimmed.substring('sdk:'.length).trim());
        if (value == 'flutter') hasFlutterSdkDependency = true;
      }
    }
  }

  final directory = p.dirname(p.normalize(p.absolute(pubspecPath)));
  return PubspecInfo(
    path: p.join(directory, p.basename(pubspecPath)),
    directory: directory,
    name: name,
    sdkConstraint: sdkConstraint,
    resolutionWorkspace: resolutionWorkspace,
    workspace: List.unmodifiable(workspace),
    hasFlutterSdkDependency: hasFlutterSdkDependency,
  );
}

/// Loads the workspace rooted at [rootDirectory], or returns `null` when it is
/// not a workspace root.
WorkspaceInfo? loadWorkspace(String rootDirectory) {
  final root = p.normalize(p.absolute(rootDirectory));
  final rootPubspec = readPubspecInfo(p.join(root, 'pubspec.yaml'));
  if (rootPubspec == null || rootPubspec.workspace.isEmpty) return null;

  final members = <PackageInfo>[];
  for (final memberPath in rootPubspec.workspace) {
    final memberDirectory = p.normalize(p.join(root, memberPath));
    final pubspec = readPubspecInfo(p.join(memberDirectory, 'pubspec.yaml'));
    if (pubspec == null) continue;
    members.add(PackageInfo(directory: memberDirectory, pubspec: pubspec));
  }

  return WorkspaceInfo(
    rootDirectory: root,
    rootPubspec: rootPubspec,
    members: List.unmodifiable(members),
  );
}

/// Finds the nearest enclosing workspace root starting at [directory].
///
/// The directory does not need to exist yet (used by `artisanal init` for a
/// not-yet-created target); resolution climbs to the nearest existing parent.
WorkspaceInfo? findEnclosingWorkspace(String directory) {
  final start = _nearestExistingDirectory(directory);
  if (start == null) return null;
  var current = start;
  while (true) {
    final pubspecPath = p.join(current, 'pubspec.yaml');
    if (File(pubspecPath).existsSync()) {
      final pubspec = readPubspecInfo(pubspecPath);
      if (pubspec != null && pubspec.workspace.isNotEmpty) {
        return loadWorkspace(current);
      }
    }
    final parent = p.dirname(current);
    if (parent == current) return null;
    current = parent;
  }
}

/// Detects the nearest package and enclosing workspace for [directory].
ProjectInfo detectProject(String directory) {
  final pubspecPath = _findNearestPubspec(directory);
  if (pubspecPath == null) return const ProjectInfo.none();
  final pubspec = readPubspecInfo(pubspecPath);
  if (pubspec == null) return const ProjectInfo.none();
  final package = PackageInfo(directory: pubspec.directory, pubspec: pubspec);

  if (pubspec.workspace.isNotEmpty) {
    final workspace = loadWorkspace(package.directory);
    if (workspace != null) {
      return ProjectInfo.workspaceRoot(workspace: workspace);
    }
    return ProjectInfo.package(package: package);
  }

  if (pubspec.resolutionWorkspace) {
    final parent = p.dirname(package.directory);
    final workspace = findEnclosingWorkspace(parent);
    if (workspace != null) {
      final listed = workspace.members.any(
        (member) => p.equals(member.directory, package.directory),
      );
      return ProjectInfo.workspaceMember(
        package: package,
        workspace: workspace,
        listedInWorkspace: listed,
      );
    }
  }

  return ProjectInfo.package(package: package);
}

String? _findNearestPubspec(String directory) {
  final start = _nearestExistingDirectory(directory);
  if (start == null) return null;
  var current = start;
  while (true) {
    final pubspecPath = p.join(current, 'pubspec.yaml');
    if (File(pubspecPath).existsSync()) return pubspecPath;
    final parent = p.dirname(current);
    if (parent == current) return null;
    current = parent;
  }
}

String? _nearestExistingDirectory(String directory) {
  var current = p.normalize(p.absolute(directory));
  try {
    if (File(current).existsSync()) current = p.dirname(current);
    while (!Directory(current).existsSync()) {
      final parent = p.dirname(current);
      if (parent == current) return null;
      current = parent;
    }
    return current;
  } catch (_) {
    return null;
  }
}

String _stripComment(String line) {
  String? quote;
  for (var i = 0; i < line.length; i++) {
    final char = line[i];
    if (quote != null) {
      if (char == quote) quote = null;
      continue;
    }
    if (char == '"' || char == "'") {
      quote = char;
      continue;
    }
    if (char == '#') return line.substring(0, i);
  }
  return line;
}

String _unquote(String value) {
  final trimmed = value.trim();
  if (trimmed.length >= 2) {
    final first = trimmed[0];
    final last = trimmed[trimmed.length - 1];
    if ((first == '"' && last == '"') || (first == "'" && last == "'")) {
      return trimmed.substring(1, trimmed.length - 1);
    }
  }
  return trimmed;
}
