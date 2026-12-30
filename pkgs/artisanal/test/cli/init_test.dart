import 'dart:io';

import 'package:artisanal/src/cli/cli_environment.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'cli_test_helpers.dart';

void main() {
  group('artisanal init', () {
    test('generates a standalone tea starter', () async {
      final temp = createTempDir('artisanal_init_tea_');
      final target = p.join(temp.path, 'hello_app');
      final result = await runCli([
        'init',
        '--name',
        'hello_app',
        '--template',
        'tea',
        '--directory',
        target,
      ], environment: CliEnvironment(cwd: temp.path));

      expect(result.exitCode, 0, reason: result.stderr);
      expect(result.stderr, isEmpty);
      expect(result.stdout, contains('Created hello_app (tea)'));
      expect(result.stdout, contains('pubspec.yaml'));
      expect(result.stdout, contains('lib/main.dart'));
      expect(result.stdout, contains('dart pub get'));
      expect(result.stdout, contains('dart run'));

      final pubspec = File(p.join(target, 'pubspec.yaml')).readAsStringSync();
      expect(pubspec, _standaloneTeaPubspec);
      final main = File(p.join(target, 'lib/main.dart')).readAsStringSync();
      expect(main, contains("Program(HelloModel('hello_app'))"));
      expect(main, contains('class HelloModel implements Model'));
    });

    test('generates a standalone widgets starter', () async {
      final temp = createTempDir('artisanal_init_widgets_');
      final target = p.join(temp.path, 'hello_widgets');
      final result = await runCli([
        'init',
        '--name',
        'hello_widgets',
        '--template',
        'widgets',
        '--directory',
        target,
      ], environment: CliEnvironment(cwd: temp.path));

      expect(result.exitCode, 0, reason: result.stderr);
      final pubspec = File(p.join(target, 'pubspec.yaml')).readAsStringSync();
      expect(pubspec, _standaloneWidgetsPubspec);
      final main = File(p.join(target, 'lib/main.dart')).readAsStringSync();
      expect(main, contains('runWidgetApp(WidgetApp(HelloApp()))'));
      expect(main, contains("w.Text('Hello from hello_widgets!'"));
    });

    test('derives and sanitizes the default package name', () async {
      final temp = createTempDir('artisanal_init_name_');
      final target = p.join(temp.path, 'My Cool-App');
      final result = await runCli([
        'init',
        '--directory',
        target,
      ], environment: CliEnvironment(cwd: temp.path));
      expect(result.exitCode, 0, reason: result.stderr);
      expect(result.stdout, contains('Created my_cool_app'));
      expect(
        File(p.join(target, 'pubspec.yaml')).readAsStringSync(),
        contains('name: my_cool_app'),
      );
    });

    test(
      'refuses to overwrite existing files before writing anything',
      () async {
        final temp = createTempDir('artisanal_init_conflict_');
        final target = p.join(temp.path, 'existing');
        Directory(p.join(target, 'lib')).createSync(recursive: true);
        final pubspecFile = File(p.join(target, 'pubspec.yaml'))
          ..writeAsStringSync('name: keep_me\n');
        final mainFile = File(p.join(target, 'lib/main.dart'))
          ..writeAsStringSync('// keep me\n');
        final rootBefore = temp.listSync(recursive: true).length;

        final result = await runCli([
          'init',
          '--directory',
          target,
        ], environment: CliEnvironment(cwd: temp.path));

        expect(result.exitCode, 1);
        expect(result.stdout, isEmpty);
        expect(result.stderr, contains('refusing to overwrite'));
        expect(result.stderr, contains('pubspec.yaml'));
        expect(result.stderr, contains('lib/main.dart'));
        expect(result.stderr, contains('No files were written.'));
        expect(pubspecFile.readAsStringSync(), 'name: keep_me\n');
        expect(mainFile.readAsStringSync(), '// keep me\n');
        expect(temp.listSync(recursive: true).length, rootBefore);
      },
    );

    test('does not write other files when only one path conflicts', () async {
      final temp = createTempDir('artisanal_init_partial_conflict_');
      final target = p.join(temp.path, 'existing');
      Directory(target).createSync(recursive: true);
      final pubspecFile = File(p.join(target, 'pubspec.yaml'))
        ..writeAsStringSync('name: keep_me\n');

      final result = await runCli([
        'init',
        '--directory',
        target,
      ], environment: CliEnvironment(cwd: temp.path));

      expect(result.exitCode, 1);
      expect(result.stderr, contains('pubspec.yaml'));
      expect(pubspecFile.readAsStringSync(), 'name: keep_me\n');
      expect(File(p.join(target, 'lib/main.dart')).existsSync(), isFalse);
    });

    test('rejects invalid package names before creating directories', () async {
      final temp = createTempDir('artisanal_init_bad_name_');
      final target = p.join(temp.path, 'bad-name');
      final result = await runCli([
        'init',
        '--name',
        'Bad-Name',
        '--directory',
        target,
      ], environment: CliEnvironment(cwd: temp.path));

      expect(result.exitCode, 1);
      expect(result.stderr, contains('invalid package name'));
      expect(Directory(target).existsSync(), isFalse);
    });

    test('is workspace-aware and leaves the root pubspec untouched', () async {
      final temp = createTempDir('artisanal_init_workspace_');
      final rootPubspec = File(p.join(temp.path, 'pubspec.yaml'))
        ..writeAsStringSync('''
name: fake_workspace
publish_to: none
workspace:
  - pkgs/artisanal
  - pkgs/artisanal_widgets
environment:
  sdk: ">=3.13.0 <4.0.0"
''');
      final rootBefore = rootPubspec.readAsStringSync();
      File(p.join(temp.path, 'pkgs/artisanal/pubspec.yaml'))
        ..createSync(recursive: true)
        ..writeAsStringSync('''
name: artisanal
version: 0.7.0
resolution: workspace
environment:
  sdk: ">=3.13.0 <4.0.0"
''');
      File(p.join(temp.path, 'pkgs/artisanal_widgets/pubspec.yaml'))
        ..createSync(recursive: true)
        ..writeAsStringSync('''
name: artisanal_widgets
version: 0.5.0
resolution: workspace
environment:
  sdk: ">=3.13.0 <4.0.0"
''');

      final target = p.join(temp.path, 'apps/demo');
      final result = await runCli([
        'init',
        '--name',
        'demo',
        '--template',
        'widgets',
        '--directory',
        target,
      ], environment: CliEnvironment(cwd: temp.path));

      expect(result.exitCode, 0, reason: result.stderr);
      expect(result.stdout, contains('Workspace detected at ${temp.path}'));
      expect(
        result.stdout,
        contains('Add "apps/demo" to the `workspace:` list'),
      );
      expect(rootPubspec.readAsStringSync(), rootBefore);
      final pubspec = File(p.join(target, 'pubspec.yaml')).readAsStringSync();
      expect(pubspec, _workspaceWidgetsPubspec);
      expect(File(p.join(target, 'lib/main.dart')).existsSync(), isTrue);
    });
  });
}

const _standaloneTeaPubspec = '''name: hello_app
description: A minimal Artisanal starter app.
publish_to: none

environment:
  sdk: ">=3.13.0 <4.0.0"

dependencies:
  artisanal: ^0.7.0
''';

const _standaloneWidgetsPubspec = '''name: hello_widgets
description: A minimal Artisanal starter app.
publish_to: none

environment:
  sdk: ">=3.13.0 <4.0.0"

dependencies:
  artisanal: ^0.7.0
  artisanal_widgets: ^0.5.0
''';

const _workspaceWidgetsPubspec = '''name: demo
description: A minimal Artisanal starter app.
publish_to: none
resolution: workspace

environment:
  sdk: ">=3.13.0 <4.0.0"

dependencies:
  artisanal:
    path: ../../pkgs/artisanal
  artisanal_widgets:
    path: ../../pkgs/artisanal_widgets
''';
