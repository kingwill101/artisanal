import 'dart:io';

import 'package:artisanal/src/cli/check.dart';
import 'package:artisanal/src/cli/cli_environment.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'cli_test_helpers.dart';

void main() {
  group('planCheck', () {
    test('plans dart analyze/test for the current package', () {
      final workspace = _createWorkspace();
      final plan = planCheck(cwd: p.join(workspace.path, 'pkgs/artisanal'));

      expect(plan.packages.map((package) => package.name), ['artisanal']);
      expect(plan.commands.map((command) => command.executable), [
        'dart',
        'dart',
      ]);
      expect(plan.commands.map((command) => command.arguments), [
        ['analyze'],
        ['test'],
      ]);
      expect(plan.commands.any((command) => command.requiresFlutter), isFalse);
    });

    test(
      '--all plans every workspace member with flutter for widget packages',
      () {
        final workspace = _createWorkspace();
        final plan = planCheck(cwd: workspace.path, all: true);

        expect(plan.packages.map((package) => package.name), [
          'artisanal',
          'artisanal_widgets',
          'flutter_app',
        ]);
        final commands = plan.commands
            .map(
              (command) =>
                  '${command.package.name}:${command.executable} '
                  '${command.arguments.join(' ')}',
            )
            .toList();
        expect(commands, [
          'artisanal:dart analyze',
          'artisanal:dart test',
          'artisanal_widgets:flutter analyze',
          'artisanal_widgets:flutter test',
          'flutter_app:flutter analyze',
          'flutter_app:flutter test',
        ]);
      },
    );

    test('running at a workspace root defaults to all members', () {
      final workspace = _createWorkspace();
      final plan = planCheck(cwd: workspace.path);
      expect(plan.packages.length, 3);
    });

    test('--package selects a single member', () {
      final workspace = _createWorkspace();
      final plan = planCheck(
        cwd: workspace.path,
        packageName: 'artisanal_widgets',
      );

      expect(plan.packages.map((package) => package.name), [
        'artisanal_widgets',
      ]);
      expect(
        plan.commands.every((command) => command.executable == 'flutter'),
        isTrue,
      );
    });

    test('rejects conflicting --all and --package', () {
      final workspace = _createWorkspace();
      expect(
        () =>
            planCheck(cwd: workspace.path, all: true, packageName: 'artisanal'),
        throwsA(
          isA<CheckPlanException>().having(
            (error) => error.message,
            'message',
            contains('cannot be combined'),
          ),
        ),
      );
    });

    test('reports available packages for an unknown --package', () {
      final workspace = _createWorkspace();
      expect(
        () => planCheck(cwd: workspace.path, packageName: 'missing'),
        throwsA(
          isA<CheckPlanException>().having(
            (error) => error.message,
            'message',
            allOf(
              contains('missing'),
              contains('artisanal, artisanal_widgets'),
            ),
          ),
        ),
      );
    });

    test('fails clearly outside a Dart package', () {
      final temp = createTempDir('artisanal_check_none_');
      expect(
        () => planCheck(cwd: temp.path),
        throwsA(
          isA<CheckPlanException>().having(
            (error) => error.message,
            'message',
            contains('No pubspec.yaml found'),
          ),
        ),
      );
    });
  });

  group('check command', () {
    test('streams planned commands, preserves child exit codes, and summarizes', () async {
      final workspace = _createWorkspace();
      final calls =
          <({String executable, List<String> arguments, String? cwd})>[];
      final result = await runCli(
        ['check', '--package', 'artisanal'],
        environment: CliEnvironment(
          cwd: workspace.path,
          runProcess:
              (executable, arguments, {workingDirectory, environment}) async {
                calls.add((
                  executable: executable,
                  arguments: arguments,
                  cwd: workingDirectory,
                ));
                return arguments.single == 'test' ? 3 : 0;
              },
        ),
      );

      expect(result.exitCode, 3);
      final packageDirectory = p.join(workspace.path, 'pkgs', 'artisanal');
      expect(
        calls
            .map(
              (call) =>
                  '${call.executable} ${call.arguments.join(' ')} @${call.cwd}',
            )
            .toList(),
        ['dart analyze @$packageDirectory', 'dart test @$packageDirectory'],
      );
      expect(result.stdout, contains('Selected packages:'));
      expect(result.stdout, contains('artisanal'));
      expect(result.stdout, contains('dart analyze'));
      expect(result.stdout, contains('Summary:'));
      expect(result.stdout, contains('analyze ok (0)'));
      expect(result.stdout, contains('test FAILED (3)'));
    });

    test(
      'missing Flutter is an actionable failure for widget packages',
      () async {
        final workspace = _createWorkspace();
        final calls = <String>[];
        final result = await runCli(
          ['check', '--package', 'artisanal_widgets'],
          environment: CliEnvironment(
            cwd: workspace.path,
            flutter: () => null,
            runProcess:
                (executable, arguments, {workingDirectory, environment}) async {
                  calls.add('$executable ${arguments.join(' ')}');
                  return 0;
                },
          ),
        );

        expect(result.exitCode, 1);
        expect(calls, isEmpty);
        expect(result.stderr, contains('Flutter SDK not found'));
        expect(result.stderr, contains('artisanal_widgets'));
        expect(
          result.stderr,
          contains('https://docs.flutter.dev/get-started/install'),
        );
        expect(result.stdout, contains('failed (missing Flutter SDK)'));
      },
    );
  });
}

Directory _createWorkspace() {
  final root = createTempDir('artisanal_check_ws_');
  File(p.join(root.path, 'pubspec.yaml')).writeAsStringSync('''
name: fake_workspace
publish_to: none
workspace:
  - pkgs/artisanal
  - pkgs/artisanal_widgets
  - apps/flutter_app
environment:
  sdk: ">=3.13.0 <4.0.0"
''');

  void member(String relative, String pubspec) {
    File(p.join(root.path, relative, 'pubspec.yaml'))
      ..createSync(recursive: true)
      ..writeAsStringSync(pubspec);
  }

  member(
    'pkgs/artisanal',
    'name: artisanal\nversion: 0.7.0\nresolution: workspace\n',
  );
  member(
    'pkgs/artisanal_widgets',
    'name: artisanal_widgets\nversion: 0.5.0\nresolution: workspace\n',
  );
  member(
    'apps/flutter_app',
    'name: flutter_app\nresolution: workspace\ndependencies:\n'
        '  flutter:\n    sdk: flutter\n',
  );
  return root;
}
