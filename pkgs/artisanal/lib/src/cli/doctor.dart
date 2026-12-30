import 'dart:convert' show JsonEncoder;

import 'package:path/path.dart' as p;

import '../runner/command.dart';
import 'cli_environment.dart';
import 'project_layout.dart';

/// Status of a single doctor check.
enum DoctorStatus { ok, warn, fail }

/// One row in the doctor report.
class DoctorCheck {
  const DoctorCheck({
    required this.id,
    required this.status,
    required this.value,
    required this.detail,
    this.remediation,
  });

  /// Stable check identifier (for example `dart_sdk`).
  final String id;

  /// Severity status.
  final DoctorStatus status;

  /// Short machine-readable value for this check.
  final String value;

  /// Human-readable explanation.
  final String detail;

  /// Optional one-line fix shown for warnings and failures.
  final String? remediation;

  /// JSON representation used by `artisanal doctor --json`.
  Map<String, Object?> toJson() => {
    'id': id,
    'status': status.name,
    'value': value,
    'detail': detail,
    if (remediation != null) 'remediation': remediation,
  };
}

/// Complete doctor result.
class DoctorReport {
  const DoctorReport(this.checks);

  /// Ordered checks reported by the doctor.
  final List<DoctorCheck> checks;

  /// Whether any required check failed.
  bool get hasFailure =>
      checks.any((check) => check.status == DoctorStatus.fail);

  /// Whether any check produced a warning.
  bool get hasWarning =>
      checks.any((check) => check.status == DoctorStatus.warn);

  /// Exit code for this report.
  ///
  /// Required failures always fail; `--strict` also fails on warnings.
  int exitCode({bool strict = false}) =>
      hasFailure || (strict && hasWarning) ? 1 : 0;

  /// Stable JSON payload: `{version, checks:[...]}`.
  Map<String, Object?> toJson() => {
    // Report schema version; bump only when the JSON contract changes.
    'version': 1,
    'checks': [for (final check in checks) check.toJson()],
  };

  /// Plain-text report grouped by OK/WARN/FAIL with one-line fixes.
  String renderHuman() {
    final buffer = StringBuffer('artisanal doctor\n');
    for (final status in DoctorStatus.values) {
      final group = checks.where((check) => check.status == status).toList();
      if (group.isEmpty) continue;
      buffer
        ..writeln()
        ..writeln(status.name.toUpperCase());
      for (final check in group) {
        buffer.writeln(
          '  [${status.name.toUpperCase()}] ${check.id}: '
          '${check.value} - ${check.detail}',
        );
        if (check.remediation != null) {
          buffer.writeln('    fix: ${check.remediation}');
        }
      }
    }

    final okCount = checks
        .where((check) => check.status == DoctorStatus.ok)
        .length;
    final warnCount = checks
        .where((check) => check.status == DoctorStatus.warn)
        .length;
    final failCount = checks
        .where((check) => check.status == DoctorStatus.fail)
        .length;
    buffer
      ..writeln()
      ..write(
        '$okCount ok, $warnCount warning${warnCount == 1 ? '' : 's'}, '
        '$failCount failure${failCount == 1 ? '' : 's'}.',
      );
    return buffer.toString();
  }
}

/// `artisanal doctor [--json] [--strict]`.
class DoctorCommand extends Command<void> {
  DoctorCommand(this.environment) {
    argParser
      ..addFlag(
        'json',
        negatable: false,
        help: 'Print a stable JSON report ({version, checks:[...]}).',
      )
      ..addFlag(
        'strict',
        negatable: false,
        help: 'Treat warnings as failures for the exit code.',
      );
  }

  final CliEnvironment environment;

  @override
  String get name => 'doctor';

  @override
  String get description =>
      'Check the local Artisanal development environment.\n'
      '\n'
      'Examples:\n'
      '  artisanal doctor\n'
      '  artisanal doctor --json\n'
      '  artisanal doctor --strict';

  @override
  String get summary => 'Diagnose SDK, terminal, and project setup.';

  @override
  bool get takesArguments => false;

  @override
  Future<void> run() async {
    final json = option('json') as bool;
    final strict = option('strict') as bool;
    final report = evaluateDoctor(environment);
    if (json) {
      writeOut(const JsonEncoder.withIndent('  ').convert(report.toJson()));
    } else {
      writeOut(report.renderHuman());
    }
    setExitCode(report.exitCode(strict: strict));
  }
}

/// Runs the doctor checks against [environment].
DoctorReport evaluateDoctor(CliEnvironment environment) {
  return DoctorReport([
    _checkDartSdk(environment),
    _checkFlutter(environment),
    _checkTerminal(environment),
    _checkProject(environment),
  ]);
}

DoctorCheck _checkDartSdk(CliEnvironment environment) {
  final raw = environment.dartVersion().trim();
  final version = _SemVer.tryParse(raw);
  const minimum = _SemVer(3, 13, 0, null);
  const maximumExclusive = _SemVer(4, 0, 0, null);
  const constraint = '>=3.13.0 <4.0.0';

  if (version == null) {
    return DoctorCheck(
      id: 'dart_sdk',
      status: DoctorStatus.fail,
      value: raw.isEmpty ? 'unknown' : raw,
      detail: 'Could not determine Dart SDK version.',
      remediation:
          'Install Dart SDK $constraint (https://dart.dev/get-dart) and ensure `dart` is on PATH.',
    );
  }

  final supported =
      version.compareTo(minimum) >= 0 &&
      version.compareTo(maximumExclusive) < 0;
  return DoctorCheck(
    id: 'dart_sdk',
    status: supported ? DoctorStatus.ok : DoctorStatus.fail,
    value: version.toString(),
    detail: supported
        ? 'Dart SDK ${version.toString()} satisfies $constraint.'
        : 'Dart SDK ${version.toString()} does not satisfy $constraint.',
    remediation: supported
        ? null
        : 'Install Dart SDK $constraint (https://dart.dev/get-dart) and ensure `dart` is on PATH.',
  );
}

DoctorCheck _checkFlutter(CliEnvironment environment) {
  final installation = environment.flutter();
  if (installation == null) {
    return const DoctorCheck(
      id: 'flutter',
      status: DoctorStatus.warn,
      value: 'absent',
      detail: 'Flutter SDK was not found via FLUTTER_ROOT or PATH.',
      remediation: 'Optional: install Flutter (https://docs.flutter.dev/get-started/install) if you work on Flutter packages.',
    );
  }

  final version = installation.version;
  final path = installation.path;
  final String detail;
  if (version != null && path != null) {
    detail = 'Flutter SDK $version found at $path.';
  } else if (version != null) {
    detail = 'Flutter SDK $version is available.';
  } else if (path != null) {
    detail = 'Flutter SDK found at $path.';
  } else {
    detail = 'Flutter SDK is available.';
  }
  return DoctorCheck(
    id: 'flutter',
    status: DoctorStatus.ok,
    value: version ?? path ?? 'present',
    detail: detail,
  );
}

DoctorCheck _checkTerminal(CliEnvironment environment) {
  try {
    final terminal = environment.terminal();
    final isTty = terminal.isTerminal;
    final width = terminal.width;
    final height = terminal.height;
    final ansi = terminal.supportsAnsi;
    final profile = terminal.colorProfile.name;
    final value =
        'tty=${isTty ? 'yes' : 'no'} '
        'size=${isTty ? '${width}x$height' : 'unknown'} '
        'ansi=${ansi ? 'yes' : 'no'} '
        'profile=$profile';

    if (!isTty) {
      return DoctorCheck(
        id: 'terminal',
        status: DoctorStatus.warn,
        value: value,
        detail:
            'Standard streams are not attached to a TTY; '
            'ANSI ${ansi ? 'reported' : 'unavailable'}.',
        remediation: 'Run artisanal doctor directly in an interactive terminal for TUI development.',
      );
    }
    if (!ansi) {
      return DoctorCheck(
        id: 'terminal',
        status: DoctorStatus.warn,
        value: value,
        detail:
            'Interactive terminal ${width}x$height, but ANSI escape sequences are unsupported.',
        remediation: 'Use an ANSI-capable terminal or set TERM to a non-dumb value (for example xterm-256color).',
      );
    }
    return DoctorCheck(
      id: 'terminal',
      status: DoctorStatus.ok,
      value: value,
      detail:
          'Interactive terminal ${width}x$height with ANSI support ($profile).',
    );
  } catch (error) {
    return DoctorCheck(
      id: 'terminal',
      status: DoctorStatus.warn,
      value: 'unknown',
      detail: 'Terminal capability probe failed: $error',
      remediation: 'Run in a standard terminal or check TERM/COLORTERM environment variables.',
    );
  }
}

DoctorCheck _checkProject(CliEnvironment environment) {
  final project = environment.project(environment.cwd);
  switch (project.kind) {
    case ProjectKind.none:
      return DoctorCheck(
        id: 'project',
        status: DoctorStatus.warn,
        value: 'none',
        detail: 'No pubspec.yaml found from ${environment.cwd} upward.',
        remediation: 'Run inside a Dart package/workspace or create a starter with `artisanal init`.',
      );
    case ProjectKind.package:
      final package = project.package!;
      if (package.pubspec.resolutionWorkspace) {
        return DoctorCheck(
          id: 'project',
          status: DoctorStatus.warn,
          value: 'package',
          detail:
              'Package "${package.name}" at ${package.pubspecPath} declares '
              'resolution: workspace but no enclosing workspace root was found.',
          remediation: 'Add the package to a workspace: root or remove `resolution: workspace` from its pubspec.',
        );
      }
      return DoctorCheck(
        id: 'project',
        status: DoctorStatus.ok,
        value: 'package',
        detail: 'Dart package "${package.name}" at ${package.pubspecPath}.',
      );
    case ProjectKind.workspaceRoot:
      final workspace = project.workspace!;
      final name =
          workspace.rootPubspec.name ?? p.basename(workspace.rootDirectory);
      return DoctorCheck(
        id: 'project',
        status: DoctorStatus.ok,
        value: 'workspace',
        detail:
            'Workspace "$name" at ${workspace.rootDirectory} with '
            '${workspace.members.length} member${workspace.members.length == 1 ? '' : 's'}.',
      );
    case ProjectKind.workspaceMember:
      final package = project.package!;
      final workspace = project.workspace!;
      if (!project.listedInWorkspace) {
        final relative = p.posix.joinAll(
          p.split(p.relative(package.directory, from: workspace.rootDirectory)),
        );
        return DoctorCheck(
          id: 'project',
          status: DoctorStatus.warn,
          value: 'workspace-member',
          detail:
              'Package "${package.name}" declares resolution: workspace but is '
              'not listed in workspace "${workspace.rootDirectory}".',
          remediation:
              'Add "$relative" to the workspace: list in ${workspace.rootPubspec.path}.',
        );
      }
      return DoctorCheck(
        id: 'project',
        status: DoctorStatus.ok,
        value: 'workspace-member',
        detail:
            'Package "${package.name}" at ${package.directory} is a member of '
            'workspace ${workspace.rootDirectory}.',
      );
  }
}

class _SemVer {
  const _SemVer(this.major, this.minor, this.patch, this.preRelease);

  final int major;
  final int minor;
  final int patch;
  final String? preRelease;

  static final RegExp _pattern = RegExp(
    r'^(\d+)\.(\d+)\.(\d+)(?:-([0-9A-Za-z.-]+))?(?:\+[0-9A-Za-z.-]+)?',
  );

  static _SemVer? tryParse(String input) {
    final match = _pattern.firstMatch(input.trim());
    if (match == null) return null;
    return _SemVer(
      int.parse(match.group(1)!),
      int.parse(match.group(2)!),
      int.parse(match.group(3)!),
      match.group(4),
    );
  }

  int compareTo(_SemVer other) {
    var result = major.compareTo(other.major);
    if (result != 0) return result;
    result = minor.compareTo(other.minor);
    if (result != 0) return result;
    result = patch.compareTo(other.patch);
    if (result != 0) return result;

    if (preRelease == null && other.preRelease == null) return 0;
    if (preRelease == null) return 1;
    if (other.preRelease == null) return -1;

    final left = preRelease!.split('.');
    final right = other.preRelease!.split('.');
    final length = left.length < right.length ? left.length : right.length;
    for (var i = 0; i < length; i++) {
      final a = left[i];
      final b = right[i];
      final aNumber = int.tryParse(a);
      final bNumber = int.tryParse(b);
      if (aNumber != null && bNumber != null) {
        result = aNumber.compareTo(bNumber);
      } else if (aNumber != null) {
        result = -1;
      } else if (bNumber != null) {
        result = 1;
      } else {
        result = a.compareTo(b);
      }
      if (result != 0) return result;
    }
    return left.length.compareTo(right.length);
  }

  @override
  String toString() =>
      '$major.$minor.$patch${preRelease == null ? '' : '-$preRelease'}';
}
