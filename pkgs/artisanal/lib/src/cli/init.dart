import 'dart:io';

import 'package:path/path.dart' as p;

import '../runner/command.dart';
import 'cli_environment.dart';
import 'project_layout.dart';

/// Hosted dependency versions used for standalone starters.
const _artisanalHostedVersion = '^0.7.0';
const _artisanalWidgetsHostedVersion = '^0.5.0';
const _fallbackSdkConstraint = '>=3.13.0 <4.0.0';

/// Scaffolds a minimal runnable Artisanal starter project.
class InitCommand extends Command<void> {
  InitCommand(this.environment) {
    argParser
      ..addOption(
        'name',
        help: 'Dart package name (defaults to a sanitized directory name).',
        valueHelp: 'NAME',
      )
      ..addOption(
        'template',
        defaultsTo: 'tea',
        allowed: const ['tea', 'widgets'],
        allowedHelp: const {
          'tea': 'Program / Model / Cmd TEA hello app.',
          'widgets': 'WidgetApp + runWidgetApp hello app.',
        },
        help: 'Starter template to generate.',
      )
      ..addOption(
        'directory',
        defaultsTo: '.',
        help: 'Target directory for the generated project.',
        valueHelp: 'PATH',
      );
  }

  final CliEnvironment environment;

  @override
  String get name => 'init';

  @override
  String get description =>
      'Scaffold a minimal runnable Artisanal starter project.\n'
      '\n'
      'Examples:\n'
      '  artisanal init --name hello_app --template tea --directory hello_app\n'
      '  artisanal init --name hello_widgets --template widgets --directory hello_widgets';

  @override
  String get summary => 'Create a runnable starter project.';

  @override
  bool get takesArguments => false;

  @override
  Future<void> run() async {
    final rawDirectory = option('directory') as String? ?? '.';
    final rawName = option('name') as String?;
    final template = option('template') as String? ?? 'tea';

    final targetDirectory = _resolveDirectory(rawDirectory);
    final defaultName = _sanitizePackageName(p.basename(targetDirectory));
    final packageName = rawName == null || rawName.trim().isEmpty
        ? defaultName
        : rawName.trim();

    if (!_packageNamePattern.hasMatch(packageName)) {
      writeErr(
        'error: invalid package name "$packageName": use lowercase letters, '
        'digits, and underscores, starting with a lowercase letter.',
      );
      setExitCode(1);
      return;
    }

    final targetType = FileSystemEntity.typeSync(targetDirectory);
    if (targetType != FileSystemEntityType.notFound &&
        targetType != FileSystemEntityType.directory) {
      writeErr(
        'error: target path exists and is not a directory: $targetDirectory',
      );
      setExitCode(1);
      return;
    }

    final workspace = findEnclosingWorkspace(targetDirectory);
    final files = _buildStarterFiles(
      packageName: packageName,
      template: template,
      targetDirectory: targetDirectory,
      workspace: workspace,
    );

    final conflicts = <String>[];
    for (final relativePath in files.keys) {
      final path = p.join(targetDirectory, relativePath);
      if (FileSystemEntity.typeSync(path) != FileSystemEntityType.notFound) {
        conflicts.add(relativePath);
        continue;
      }
      // A parent segment such as `lib` could already exist as a file.
      final parent = p.dirname(path);
      if (FileSystemEntity.typeSync(parent) == FileSystemEntityType.file) {
        conflicts.add(p.relative(parent, from: targetDirectory));
      }
    }

    if (conflicts.isNotEmpty) {
      writeErr(
        'error: refusing to overwrite existing paths in $targetDirectory:',
      );
      for (final conflict in conflicts) {
        writeErr('  - $conflict');
      }
      writeErr('No files were written.');
      setExitCode(1);
      return;
    }

    try {
      Directory(targetDirectory).createSync(recursive: true);
      for (final entry in files.entries) {
        final file = File(p.join(targetDirectory, entry.key));
        file.parent.createSync(recursive: true);
        file.writeAsStringSync(entry.value);
      }
    } on FileSystemException catch (error) {
      writeErr('error: failed to write starter project: $error');
      setExitCode(1);
      return;
    }

    writeOut('Created $packageName ($template) in $targetDirectory:');
    for (final relativePath in files.keys) {
      writeOut('  $relativePath');
    }
    if (workspace != null) {
      final relativeMember = _relativePosixPath(
        workspace.rootDirectory,
        targetDirectory,
      );
      writeOut('');
      writeOut('Workspace detected at ${workspace.rootDirectory}.');
      writeOut(
        'Add "$relativeMember" to the `workspace:` list in '
        '${workspace.rootPubspec.path} before running pub get (not modified automatically).',
      );
    }
    writeOut('');
    writeOut('Next steps:');
    writeOut('  cd ${_quotePath(targetDirectory)}');
    writeOut('  dart pub get');
    writeOut('  dart run');
  }

  String _resolveDirectory(String rawDirectory) {
    final raw = rawDirectory.trim();
    final combined = p.isAbsolute(raw) ? raw : p.join(environment.cwd, raw);
    return p.normalize(p.absolute(combined));
  }
}

final _packageNamePattern = RegExp(r'^[a-z][a-z0-9_]*$');

String _sanitizePackageName(String raw) {
  var value = raw.toLowerCase().replaceAll(RegExp(r'[^a-z0-9_]'), '_');
  value = value.replaceAll(RegExp(r'_+'), '_');
  value = value.replaceAll(RegExp(r'^_+|_+$'), '');
  if (value.isEmpty) return 'artisanal_app';
  if (!RegExp(r'^[a-z]').hasMatch(value)) value = 'app_$value';
  return value;
}

Map<String, String> _buildStarterFiles({
  required String packageName,
  required String template,
  required String targetDirectory,
  required WorkspaceInfo? workspace,
}) {
  final files = <String, String>{
    'pubspec.yaml': _buildPubspec(
      packageName: packageName,
      widgets: template == 'widgets',
      targetDirectory: targetDirectory,
      workspace: workspace,
    ),
  };
  files['lib/main.dart'] = template == 'widgets'
      ? _widgetsMainTemplate.replaceAll('__APP_NAME__', packageName)
      : _teaMainTemplate.replaceAll('__APP_NAME__', packageName);
  return files;
}

String _buildPubspec({
  required String packageName,
  required bool widgets,
  required String targetDirectory,
  required WorkspaceInfo? workspace,
}) {
  final buffer = StringBuffer()
    ..writeln('name: $packageName')
    ..writeln('description: A minimal Artisanal starter app.')
    ..writeln('publish_to: none');
  if (workspace != null) buffer.writeln('resolution: workspace');
  buffer.writeln();

  String? sdkConstraint = workspace?.rootPubspec.sdkConstraint;
  if (sdkConstraint == null && workspace != null) {
    for (final member in workspace.members) {
      sdkConstraint ??= member.pubspec.sdkConstraint;
    }
  }
  buffer
    ..writeln('environment:')
    ..writeln('  sdk: "${sdkConstraint ?? _fallbackSdkConstraint}"')
    ..writeln()
    ..writeln('dependencies:');

  void writeDependency(String package, String hostedConstraint) {
    PackageInfo? member;
    if (workspace != null) {
      for (final candidate in workspace.members) {
        if (candidate.name == package) {
          member = candidate;
          break;
        }
      }
    }
    if (member != null) {
      final relativePath = _relativePosixPath(
        targetDirectory,
        member.directory,
      );
      buffer
        ..writeln('  $package:')
        ..writeln('    path: $relativePath');
    } else {
      buffer.writeln('  $package: $hostedConstraint');
    }
  }

  writeDependency('artisanal', _artisanalHostedVersion);
  if (widgets) {
    writeDependency('artisanal_widgets', _artisanalWidgetsHostedVersion);
  }
  return buffer.toString();
}

String _relativePosixPath(String from, String to) {
  final relative = p.relative(to, from: from);
  return p.split(relative).join('/');
}

String _quotePath(String path) {
  if (!path.contains(' ') && !path.contains('	')) return path;
  return '"$path"';
}

const _teaMainTemplate = r'''import 'package:artisanal/tui.dart';

/// Minimal TEA starter generated by `artisanal init`.
void main() async {
  await Program(HelloModel('__APP_NAME__')).run();
}

class HelloModel implements Model {
  const HelloModel(this.name);

  final String name;

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg is KeyMsg) {
      final key = msg.key;
      if (key.isChar('q', caseSensitive: false) ||
          (key.ctrl && key.char == 'c')) {
        return (this, Cmd.quit());
      }
    }
    return (this, null);
  }

  @override
  String view() => 'Hello from $name!\n\nPress q to quit.\n';
}
''';

const _widgetsMainTemplate = r'''import 'package:artisanal/tui.dart' as tui;
import 'package:artisanal_widgets/app.dart';
import 'package:artisanal_widgets/widgets.dart' as w;

/// Minimal widgets starter generated by `artisanal init`.
void main() async {
  await runWidgetApp(WidgetApp(HelloApp()));
}

class HelloApp extends w.StatefulWidget {
  HelloApp({super.key});

  @override
  w.State<HelloApp> createState() => _HelloAppState();
}

class _HelloAppState extends w.State<HelloApp> {
  @override
  tui.Cmd? handleUpdate(tui.Msg msg) {
    if (msg is tui.KeyMsg && msg.key.isChar('q', caseSensitive: false)) {
      return tui.Cmd.quit();
    }
    return null;
  }

  @override
  w.Widget build(w.BuildContext context) {
    final theme = w.ThemeScope.of(context);
    return w.Container(
      padding: const w.EdgeInsets.all(1),
      child: w.Column(
        crossAxisAlignment: w.CrossAxisAlignment.start,
        gap: 1,
        children: [
          w.Text('Hello from __APP_NAME__!', style: theme.titleLarge),
          w.Text('Press q to quit.', style: theme.bodyMedium),
        ],
      ),
    );
  }
}
''';
