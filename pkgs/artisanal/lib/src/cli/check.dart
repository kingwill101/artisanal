import '../runner/command.dart';
import 'cli_environment.dart';
import 'project_layout.dart';

/// One planned child command for `artisanal check`.
typedef PlannedCheckCommand = ({
  PackageInfo package,
  String executable,
  List<String> arguments,
  bool requiresFlutter,
});

/// Selected packages and the ordered child commands to run.
typedef CheckPlan = ({
  List<PackageInfo> packages,
  List<PlannedCheckCommand> commands,
});

/// Raised when `artisanal check` cannot build a selection/plan.
class CheckPlanException implements Exception {
  CheckPlanException(this.message);

  /// Human-readable reason.
  final String message;

  @override
  String toString() => message;
}

/// Plans `artisanal check` without executing any child process.
CheckPlan planCheck({
  required String cwd,
  bool all = false,
  String? packageName,
  ProjectProbe projectProbe = detectProject,
}) {
  if (all && packageName != null) {
    throw CheckPlanException('Options --all and --package cannot be combined.');
  }

  final project = projectProbe(cwd);
  final List<PackageInfo> selected;

  if (all) {
    final workspace = project.workspace;
    if (workspace == null) {
      throw CheckPlanException(
        '--all requires a Dart workspace, but no workspace root was found from "$cwd".',
      );
    }
    if (workspace.members.isEmpty) {
      throw CheckPlanException(
        'Workspace ${workspace.rootDirectory} does not list any member packages.',
      );
    }
    selected = workspace.members;
  } else if (packageName != null) {
    final candidates =
        project.workspace?.members ??
        [if (project.package != null) project.package!];
    final matches = candidates
        .where((package) => package.name == packageName)
        .toList();
    if (matches.isEmpty) {
      final available = candidates.map((package) => package.name).toList()
        ..sort();
      throw CheckPlanException(
        available.isEmpty
            ? 'Package "$packageName" not found; no Dart packages were detected from "$cwd".'
            : 'Package "$packageName" not found. Available packages: ${available.join(', ')}.',
      );
    }
    selected = [matches.first];
  } else {
    switch (project.kind) {
      case ProjectKind.none:
        throw CheckPlanException(
          'No pubspec.yaml found from "$cwd" upward. Run inside a Dart package or workspace.',
        );
      case ProjectKind.package:
      case ProjectKind.workspaceMember:
        selected = [project.package!];
      case ProjectKind.workspaceRoot:
        final workspace = project.workspace!;
        if (workspace.members.isEmpty) {
          throw CheckPlanException(
            'Workspace ${workspace.rootDirectory} does not list any member packages.',
          );
        }
        selected = workspace.members;
    }
  }

  final commands = <PlannedCheckCommand>[];
  for (final package in selected) {
    final requiresFlutter = package.requiresFlutterTooling;
    final executable = requiresFlutter ? 'flutter' : 'dart';
    commands
      ..add((
        package: package,
        executable: executable,
        arguments: const ['analyze'],
        requiresFlutter: requiresFlutter,
      ))
      ..add((
        package: package,
        executable: executable,
        arguments: const ['test'],
        requiresFlutter: requiresFlutter,
      ));
  }

  return (packages: selected, commands: commands);
}

/// Runs analyze/test for selected packages through child processes.
class CheckCommand extends Command<void> {
  CheckCommand(this.environment) {
    argParser
      ..addOption(
        'package',
        help: 'Check a single workspace package by name.',
        valueHelp: 'NAME',
      )
      ..addFlag(
        'all',
        negatable: false,
        help: 'Check every member package in the enclosing workspace.',
      );
  }

  final CliEnvironment environment;

  @override
  String get name => 'check';

  @override
  String get description =>
      'Run dart analyze/test (or flutter analyze/test) for selected packages.\n'
      '\n'
      'Examples:\n'
      '  artisanal check\n'
      '  artisanal check --package artisanal\n'
      '  artisanal check --all';

  @override
  String get summary => 'Run analyze and tests for workspace packages.';

  @override
  bool get takesArguments => false;

  @override
  Future<void> run() async {
    final all = option('all') as bool;
    final packageName = option('package') as String?;

    final CheckPlan plan;
    try {
      plan = planCheck(
        cwd: environment.cwd,
        all: all,
        packageName: packageName,
        projectProbe: environment.project,
      );
    } on CheckPlanException catch (error) {
      writeErr('error: ${error.message}');
      setExitCode(1);
      return;
    }

    writeOut('Selected packages:');
    for (final package in plan.packages) {
      final suffix = package.requiresFlutterTooling ? ' [flutter]' : '';
      writeOut('  ${package.name} (${package.directory})$suffix');
    }
    writeOut('');

    final summaries = <String>[];
    var exitCode = 0;
    bool? flutterAvailable;

    for (final package in plan.packages) {
      final packageCommands = plan.commands
          .where(
            (command) =>
                command.package.name == package.name &&
                command.package.directory == package.directory,
          )
          .toList();

      if (package.requiresFlutterTooling) {
        flutterAvailable ??= environment.flutter() != null;
        if (!flutterAvailable) {
          writeErr(
            'error: Flutter SDK not found, but package "${package.name}" uses `flutter analyze` and `flutter test`.',
          );
          writeErr(
            'Install Flutter (https://docs.flutter.dev/get-started/install) and ensure `flutter` is on PATH, or select a Dart-only package.',
          );
          summaries.add('  ${package.name}: failed (missing Flutter SDK)');
          if (exitCode == 0) exitCode = 1;
          continue;
        }
      }

      final parts = <String>[];
      for (final command in packageCommands) {
        writeOut(
          '> [${package.name}] ${command.executable} ${command.arguments.join(' ')}',
        );
        int code;
        try {
          code = await environment.runProcess(
            command.executable,
            command.arguments,
            workingDirectory: package.directory,
          );
        } catch (error) {
          writeErr(
            'error: failed to launch `${command.executable} ${command.arguments.join(' ')}` for package "${package.name}": $error',
          );
          code = 1;
        }
        parts.add(
          '${command.arguments.join(' ')} ${code == 0 ? 'ok' : 'FAILED'} ($code)',
        );
        if (code != 0 && exitCode == 0) exitCode = code;
      }
      summaries.add('  ${package.name}: ${parts.join(', ')}');
    }

    writeOut('Summary:');
    for (final line in summaries) {
      writeOut(line);
    }
    writeOut(
      exitCode == 0
          ? '  result: all checks passed'
          : '  result: check failed (exit $exitCode)',
    );
    setExitCode(exitCode);
  }
}
