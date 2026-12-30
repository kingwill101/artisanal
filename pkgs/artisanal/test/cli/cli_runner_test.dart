import 'dart:io';

import 'package:artisanal/src/cli/cli_environment.dart';
import 'package:test/test.dart';

import 'cli_test_helpers.dart';

void main() {
  group('artisanal CLI runner', () {
    test('global help lists the command tree', () async {
      final result = await runCli([
        '--help',
      ], environment: CliEnvironment(cwd: Directory.current.path));
      expect(result.exitCode, 0);
      expect(result.stderr, isEmpty);
      for (final command in ['doctor', 'init', 'check', 'examples']) {
        expect(result.stdout, contains(command));
      }
      expect(result.stdout, contains('Usage:'));
    });

    test(
      'command --help includes description and copy-pasteable examples',
      () async {
        final result = await runCli([
          'doctor',
          '--help',
        ], environment: CliEnvironment(cwd: Directory.current.path));
        expect(result.exitCode, 0);
        expect(result.stderr, isEmpty);
        expect(result.stdout, contains('Description:'));
        expect(result.stdout, contains('Usage:'));
        expect(result.stdout, contains('Options:'));
        expect(result.stdout, contains('artisanal doctor --json'));
        expect(result.stdout, contains('--strict'));
      },
    );

    test('examples --help lists list/run subcommands', () async {
      final result = await runCli([
        'examples',
        '--help',
      ], environment: CliEnvironment(cwd: Directory.current.path));
      expect(result.exitCode, 0);
      expect(result.stderr, isEmpty);
      expect(result.stdout, contains('Available commands:'));
      expect(result.stdout, contains('list'));
      expect(result.stdout, contains('run'));
    });

    test(
      'unknown command writes an error block to stderr with exit 64',
      () async {
        final result = await runCli([
          'does-not-exist',
        ], environment: CliEnvironment(cwd: Directory.current.path));
        expect(result.exitCode, 64);
        expect(result.stdout, isEmpty);
        expect(result.stderr, contains('Could not find a command named'));
      },
    );
  });
}
