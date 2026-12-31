import 'dart:convert';
import 'dart:io';

import 'package:artisanal/src/cli/build.dart';
import 'package:artisanal/src/cli/cli_environment.dart';
import 'package:artisanal/src/cli/run.dart';
import 'package:artisanal/src/cli/targets.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'cli_test_helpers.dart';

Directory _createFixtureRoot() {
  final temp = createTempDir('artisanal_run_build_');
  File(p.join(temp.path, 'example/hello.dart'))
    ..createSync(recursive: true)
    ..writeAsStringSync('void main(List<String> args) {}\n');
  File(p.join(temp.path, 'example/fail.dart'))
    ..createSync(recursive: true)
    ..writeAsStringSync('void main() {}\n');
  File(p.join(temp.path, 'scripts/custom.dart'))
    ..createSync(recursive: true)
    ..writeAsStringSync('void main() {}\n');
  File(p.join(temp.path, 'scripts/notes.txt'))
    ..createSync(recursive: true)
    ..writeAsStringSync('not dart\n');
  File(p.join(temp.path, 'examples_registry.json')).writeAsStringSync(
    jsonEncode({
      'version': 1,
      'entries': [
        {
          'id': 'hello',
          'title': 'Hello',
          'summary': 'Prints arguments.',
          'sourcePath': 'example/hello.dart',
          'kind': 'tea',
        },
        {
          'id': 'fail',
          'title': 'Fail',
          'summary': 'Exits non-zero.',
          'sourcePath': 'example/fail.dart',
          'kind': 'tea',
        },
      ],
    }),
  );
  return temp;
}

CliEnvironment _fixtureEnvironment(
  Directory root, {
  ProcessRunner? runProcess,
}) {
  return CliEnvironment(
    cwd: root.path,
    registryPath: p.join(root.path, 'examples_registry.json'),
    packageRoot: root.path,
    runProcess: runProcess,
  );
}

void main() {
  group('run/build planners', () {
    test('run plan resolves an example id and forwards args', () async {
      final root = _createFixtureRoot();
      final env = _fixtureEnvironment(root);

      final plan = await planRunCommand(
        environment: env,
        target: 'hello',
        forwardedArguments: const ['--name', 'world'],
      );

      expect(plan.executable, 'dart');
      expect(plan.arguments, ['run', 'example/hello.dart', '--name', 'world']);
      expect(plan.workingDirectory, root.path);
      expect(plan.entryPath, 'example/hello.dart');
      expect(plan.target.example?.id, 'hello');
    });

    test('run plan resolves a Dart file path relative to cwd', () async {
      final root = _createFixtureRoot();
      final env = _fixtureEnvironment(root);

      final plan = await planRunCommand(
        environment: env,
        target: 'scripts/custom.dart',
        forwardedArguments: const ['--flag', 'a b'],
      );

      expect(plan.arguments, ['run', 'scripts/custom.dart', '--flag', 'a b']);
      expect(plan.workingDirectory, root.path);
      expect(plan.target.example, isNull);
    });

    test('run plan reports missing targets with id suggestions', () async {
      final root = _createFixtureRoot();
      final env = _fixtureEnvironment(root);

      await expectLater(
        planRunCommand(environment: env, target: 'helo'),
        throwsA(
          isA<CliTargetException>()
              .having(
                (error) => error.message,
                'message',
                contains('neither a registered example id nor an existing'),
              )
              .having(
                (error) => error.suggestions,
                'suggestions',
                contains('hello'),
              ),
        ),
      );
    });

    test('run plan rejects directories and non-Dart files', () async {
      final root = _createFixtureRoot();
      final env = _fixtureEnvironment(root);

      await expectLater(
        planRunCommand(environment: env, target: 'scripts'),
        throwsA(
          isA<CliTargetException>().having(
            (error) => error.message,
            'message',
            contains('is a directory'),
          ),
        ),
      );
      await expectLater(
        planRunCommand(environment: env, target: 'scripts/notes.txt'),
        throwsA(
          isA<CliTargetException>().having(
            (error) => error.message,
            'message',
            contains('is not a Dart file'),
          ),
        ),
      );
    });

    test(
      'build plan constructs dart compile argv with output and target',
      () async {
        final root = _createFixtureRoot();
        final env = _fixtureEnvironment(root);

        final plan = await planBuildCommand(
          environment: env,
          target: 'hello',
          buildTarget: BuildTarget.wasm,
          output: 'out/hello.wasm',
        );

        expect(plan.executable, 'dart');
        expect(plan.arguments, [
          'compile',
          'wasm',
          '-o',
          'out/hello.wasm',
          'example/hello.dart',
        ]);
        expect(plan.workingDirectory, root.path);
      },
    );

    test(
      'build plan defaults to exe without -o and forwards extra args',
      () async {
        final root = _createFixtureRoot();
        final env = _fixtureEnvironment(root);

        final defaultPlan = await planBuildCommand(
          environment: env,
          target: 'scripts/custom.dart',
        );
        expect(defaultPlan.buildTarget, BuildTarget.exe);
        expect(defaultPlan.arguments, [
          'compile',
          'exe',
          'scripts/custom.dart',
        ]);

        final forwardedPlan = await planBuildCommand(
          environment: env,
          target: 'scripts/custom.dart',
          buildTarget: BuildTarget.js,
          output: 'web/main.js',
          forwardedArguments: const ['-O4'],
        );
        expect(forwardedPlan.arguments, [
          'compile',
          'js',
          '-o',
          'web/main.js',
          '-O4',
          'scripts/custom.dart',
        ]);
      },
    );

    test('BuildTarget.tryParse accepts supported targets only', () {
      expect(BuildTarget.tryParse('exe'), BuildTarget.exe);
      expect(BuildTarget.tryParse('JS'), BuildTarget.js);
      expect(BuildTarget.tryParse('wasm'), BuildTarget.wasm);
      expect(BuildTarget.tryParse('apk'), isNull);
    });
  });

  group('artisanal run command', () {
    test(
      'forwards -- args, uses inherited runner, and returns child exit code',
      () async {
        final root = _createFixtureRoot();
        final calls = <({String exe, List<String> args, String? cwd})>[];
        final result = await runCli(
          ['run', 'hello', '--', '--name', 'world'],
          environment: _fixtureEnvironment(
            root,
            runProcess:
                (executable, arguments, {workingDirectory, environment}) async {
                  calls.add((
                    exe: executable,
                    args: arguments,
                    cwd: workingDirectory,
                  ));
                  return 7;
                },
          ),
        );

        expect(result.exitCode, 7);
        expect(result.stdout, isEmpty);
        expect(result.stderr, isEmpty);
        expect(calls, hasLength(1));
        expect(calls.single.exe, 'dart');
        expect(calls.single.args, [
          'run',
          'example/hello.dart',
          '--name',
          'world',
        ]);
        expect(calls.single.cwd, root.path);
      },
    );

    test('runs a Dart file path directly', () async {
      final root = _createFixtureRoot();
      final calls =
          <({String executable, List<String> arguments, String? cwd})>[];
      final result = await runCli(
        ['run', 'scripts/custom.dart', '--', '--flag', 'value'],
        environment: _fixtureEnvironment(
          root,
          runProcess:
              (executable, arguments, {workingDirectory, environment}) async {
                calls.add((
                  executable: executable,
                  arguments: arguments,
                  cwd: workingDirectory,
                ));
                return 0;
              },
        ),
      );

      expect(result.exitCode, 0);
      expect(calls.single.arguments, [
        'run',
        'scripts/custom.dart',
        '--flag',
        'value',
      ]);
      expect(calls.single.cwd, root.path);
    });

    test('-v prints the exact command to stderr', () async {
      final root = _createFixtureRoot();
      final result = await runCli(
        ['-v', 'run', 'hello', '--', '--flag', 'a b'],
        environment: _fixtureEnvironment(
          root,
          runProcess: (
            executable,
            arguments, {
            workingDirectory,
            environment,
          }) async => 0,
        ),
      );

      expect(result.exitCode, 0);
      expect(result.stdout, isEmpty);
      expect(
        result.stderr,
        contains("> dart run example/hello.dart --flag 'a b'"),
      );
    });

    test('missing and unknown targets fail explicitly', () async {
      final root = _createFixtureRoot();
      final env = _fixtureEnvironment(
        root,
        runProcess: (
          executable,
          arguments, {
          workingDirectory,
          environment,
        }) async => 0,
      );

      final missing = await runCli(['run'], environment: env);
      expect(missing.exitCode, 1);
      expect(missing.stderr, contains('missing target'));
      expect(missing.stderr, contains('Usage: artisanal run'));

      final unknown = await runCli(['run', 'helo'], environment: env);
      expect(unknown.exitCode, 1);
      expect(
        unknown.stderr,
        contains('neither a registered example id nor an existing Dart file'),
      );
      expect(unknown.stderr, contains('Did you mean:'));
      expect(unknown.stderr, contains('hello'));
    });
  });

  group('artisanal build command', () {
    test(
      'forwards target/output, runs dart compile, and returns exit code',
      () async {
        final root = _createFixtureRoot();
        final calls = <({String exe, List<String> args, String? cwd})>[];
        final result = await runCli(
          ['build', 'hello', '--target', 'exe', '--output', 'out/hello.exe'],
          environment: _fixtureEnvironment(
            root,
            runProcess:
                (executable, arguments, {workingDirectory, environment}) async {
                  calls.add((
                    exe: executable,
                    args: arguments,
                    cwd: workingDirectory,
                  ));
                  return 9;
                },
          ),
        );

        expect(result.exitCode, 9);
        expect(result.stdout, isEmpty);
        expect(result.stderr, isEmpty);
        expect(calls, hasLength(1));
        expect(calls.single.exe, 'dart');
        expect(calls.single.args, [
          'compile',
          'exe',
          '-o',
          'out/hello.exe',
          'example/hello.dart',
        ]);
        expect(calls.single.cwd, root.path);
      },
    );

    test('defaults to exe and forwards -- compile args', () async {
      final root = _createFixtureRoot();
      final calls = <List<String>>[];
      final result = await runCli(
        ['build', 'scripts/custom.dart', '--target', 'js', '--', '-O4'],
        environment: _fixtureEnvironment(
          root,
          runProcess:
              (executable, arguments, {workingDirectory, environment}) async {
                calls.add(arguments);
                return 0;
              },
        ),
      );

      expect(result.exitCode, 0);
      expect(calls.single, ['compile', 'js', '-O4', 'scripts/custom.dart']);

      final defaultCalls = <List<String>>[];
      await runCli(
        ['build', 'hello'],
        environment: _fixtureEnvironment(
          root,
          runProcess:
              (executable, arguments, {workingDirectory, environment}) async {
                defaultCalls.add(arguments);
                return 0;
              },
        ),
      );
      expect(defaultCalls.single, ['compile', 'exe', 'example/hello.dart']);
    });

    test('-v prints the exact dart compile command to stderr', () async {
      final root = _createFixtureRoot();
      final result = await runCli(
        ['-v', 'build', 'hello', '--target', 'wasm', '--output', 'out.wasm'],
        environment: _fixtureEnvironment(
          root,
          runProcess: (
            executable,
            arguments, {
            workingDirectory,
            environment,
          }) async => 0,
        ),
      );

      expect(result.exitCode, 0);
      expect(result.stdout, isEmpty);
      expect(
        result.stderr,
        contains('> dart compile wasm -o out.wasm example/hello.dart'),
      );
    });

    test('rejects unsupported targets and missing targets clearly', () async {
      final root = _createFixtureRoot();
      var launched = false;
      final env = _fixtureEnvironment(
        root,
        runProcess:
            (executable, arguments, {workingDirectory, environment}) async {
              launched = true;
              return 0;
            },
      );

      final unsupported = await runCli([
        'build',
        'hello',
        '--target',
        'apk',
      ], environment: env);
      expect(unsupported.exitCode, 1);
      expect(unsupported.stderr, contains('unsupported build target "apk"'));
      expect(unsupported.stderr, contains('Supported targets: exe, js, wasm'));
      expect(launched, isFalse);

      final missing = await runCli(['build'], environment: env);
      expect(missing.exitCode, 1);
      expect(missing.stderr, contains('missing target'));
      expect(missing.stderr, contains('Usage: artisanal build'));
      expect(launched, isFalse);
    });
  });
}
