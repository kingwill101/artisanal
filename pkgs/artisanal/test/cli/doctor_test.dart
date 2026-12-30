import 'dart:convert';

import 'package:artisanal/src/cli/cli_environment.dart';
import 'package:artisanal/src/cli/project_layout.dart';
import 'package:artisanal/terminal.dart' show StringTerminal;
import 'package:test/test.dart';

import 'cli_test_helpers.dart';

ProjectInfo _packageProject() => const ProjectInfo.package(
  package: PackageInfo(
    directory: '/work/app',
    pubspec: PubspecInfo(
      path: '/work/app/pubspec.yaml',
      directory: '/work/app',
      name: 'app',
      sdkConstraint: '>=3.13.0 <4.0.0',
    ),
  ),
);

CliEnvironment _env({
  String dartVersion = '3.14.0-164.0.dev',
  FlutterInstallation? flutter = (
    version: '3.52.0',
    path: '/opt/flutter/bin/flutter',
  ),
  StringTerminal? terminal,
  ProjectInfo? project,
}) {
  return CliEnvironment(
    cwd: '/work/app',
    dartVersion: () => dartVersion,
    flutter: () => flutter,
    terminal: () =>
        terminal ?? StringTerminal(terminalWidth: 120, terminalHeight: 40),
    project: (_) => project ?? _packageProject(),
    runProcess: (
      executable,
      arguments, {
      workingDirectory,
      environment,
    }) async => 0,
  );
}

void main() {
  group('doctor --json', () {
    test('emits stable schema and exits zero when checks pass', () async {
      final result = await runCli(['doctor', '--json'], environment: _env());

      expect(result.exitCode, 0);
      expect(result.stderr, isEmpty);
      expect(result.stdout, isNot(contains('\x1b[')));

      final decoded = jsonDecode(result.stdout) as Map<String, dynamic>;
      expect(decoded['version'], 1);
      final checks = decoded['checks'] as List<dynamic>;
      expect(checks.map((check) => (check as Map<String, dynamic>)['id']), [
        'dart_sdk',
        'flutter',
        'terminal',
        'project',
      ]);
      for (final check in checks.cast<Map<String, dynamic>>()) {
        expect(check.keys, containsAll(['id', 'status', 'value', 'detail']));
        expect(check['status'], 'ok');
        expect(check['remediation'], isNull);
      }
    });

    test(
      'required Dart failure exits non-zero but still emits valid JSON',
      () async {
        final result = await runCli(
          ['doctor', '--json'],
          environment: _env(
            dartVersion: '3.12.0',
            flutter: null,
            terminal: NonTtyTerminal(),
            project: const ProjectInfo.none(),
          ),
        );

        expect(result.exitCode, 1);
        expect(result.stderr, isEmpty);
        final decoded = jsonDecode(result.stdout) as Map<String, dynamic>;
        final checks = (decoded['checks'] as List<dynamic>)
            .cast<Map<String, dynamic>>();
        final dart = checks.firstWhere((check) => check['id'] == 'dart_sdk');
        expect(dart['status'], 'fail');
        expect(dart['value'], '3.12.0');
        expect(dart['remediation'], contains('Install Dart SDK'));

        final flutter = checks.firstWhere((check) => check['id'] == 'flutter');
        expect(flutter['status'], 'warn');
        expect(flutter['value'], 'absent');
        expect(flutter['remediation'], contains('Flutter'));

        final terminal = checks.firstWhere(
          (check) => check['id'] == 'terminal',
        );
        expect(terminal['status'], 'warn');
        expect(terminal['value'], contains('tty=no'));

        final project = checks.firstWhere((check) => check['id'] == 'project');
        expect(project['status'], 'warn');
        expect(project['value'], 'none');
      },
    );

    test('accepts prerelease SDK versions within the range', () async {
      final result = await runCli([
        'doctor',
        '--json',
      ], environment: _env(dartVersion: '3.14.0-164.0.dev (dev)'));
      final decoded = jsonDecode(result.stdout) as Map<String, dynamic>;
      final checks = (decoded['checks'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      final dart = checks.firstWhere((check) => check['id'] == 'dart_sdk');
      expect(dart['status'], 'ok');
      expect(dart['value'], '3.14.0-164.0.dev');
    });
  });

  group('doctor human output and exit codes', () {
    test('warnings are non-fatal unless --strict is passed', () async {
      final env = _env(
        flutter: null,
        terminal: NonTtyTerminal(),
        project: const ProjectInfo.none(),
      );
      final normal = await runCli(['doctor'], environment: env);
      expect(normal.exitCode, 0);
      expect(normal.stdout, contains('OK'));
      expect(normal.stdout, contains('WARN'));
      expect(normal.stdout, isNot(contains('FAIL')));
      expect(normal.stdout, contains('fix: Run inside a Dart package'));
      expect(normal.stdout, isNot(contains('\x1b[')));

      final strict = await runCli(['doctor', '--strict'], environment: env);
      expect(strict.exitCode, 1);
    });

    test('groups failures and prints one-line remediation', () async {
      final result = await runCli([
        'doctor',
      ], environment: _env(dartVersion: '4.0.0'));
      expect(result.exitCode, 1);
      expect(result.stderr, isEmpty);
      expect(result.stdout, contains('FAIL'));
      expect(result.stdout, contains('[FAIL] dart_sdk: 4.0.0'));
      final fixLines = result.stdout
          .split('\n')
          .where((line) => line.trimLeft().startsWith('fix:'))
          .toList();
      expect(fixLines, isNotEmpty);
      expect(fixLines.first, contains('Install Dart SDK >=3.13.0 <4.0.0'));
    });

    test('warns when ANSI is unavailable on a TTY', () async {
      final result = await runCli(
        ['doctor', '--json'],
        environment: _env(
          terminal: StringTerminal(
            terminalWidth: 80,
            terminalHeight: 24,
            ansiSupport: false,
          ),
        ),
      );
      final decoded = jsonDecode(result.stdout) as Map<String, dynamic>;
      final terminal = (decoded['checks'] as List<dynamic>)
          .cast<Map<String, dynamic>>()
          .firstWhere((check) => check['id'] == 'terminal');
      expect(terminal['status'], 'warn');
      expect(terminal['value'], contains('ansi=no'));
    });
  });
}
