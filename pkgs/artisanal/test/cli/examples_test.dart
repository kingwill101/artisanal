import 'dart:convert';
import 'dart:io';

import 'package:artisanal/src/cli/cli_environment.dart';
import 'package:artisanal/src/cli/examples_registry.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'cli_test_helpers.dart';

void main() {
  group('shipped examples registry', () {
    test('loads and validates from the package root', () async {
      final location = await resolveExamplesRegistryLocation(
        CliEnvironment(cwd: Directory.current.path),
      );
      expect(p.basename(location.registryPath), 'examples_registry.json');
      expect(p.basename(location.packageRoot), 'artisanal');

      final registry = await loadExamplesRegistry(
        CliEnvironment(cwd: Directory.current.path),
      );
      expect(registry.entries.length, 84);
      expect(registry.byId('simple'), isNotNull);
      expect(registry.byId('lipgloss-table'), isNotNull);
      expect(registry.byId('advanced-editor'), isNotNull);
      final simple = registry.byId('simple')!;
      expect(simple.sourcePath, 'example/tui/examples/simple/main.dart');
      expect(simple.kind, ExampleKind.tea);
      expect(simple.requiresFlutter, isFalse);
    });

    test('reports duplicate ids, missing files, and traversal together', () {
      final temp = createTempDir('artisanal_registry_invalid_');
      File(p.join(temp.path, 'example/ok.dart'))
        ..createSync(recursive: true)
        ..writeAsStringSync('void main() {}\n');
      final registryFile = File(p.join(temp.path, 'examples_registry.json'))
        ..writeAsStringSync(
          jsonEncode({
            'version': 1,
            'entries': [
              {
                'id': 'dup',
                'title': 'Dup',
                'summary': 'First',
                'sourcePath': 'example/ok.dart',
                'kind': 'tea',
              },
              {
                'id': 'dup',
                'title': 'Dup',
                'summary': 'Second',
                'sourcePath': 'example/ok.dart',
                'kind': 'tea',
              },
              {
                'id': 'missing',
                'title': 'Missing',
                'summary': 'Missing source',
                'sourcePath': 'example/missing.dart',
                'kind': 'tea',
              },
              {
                'id': 'escape',
                'title': 'Escape',
                'summary': 'Traversal',
                'sourcePath': '../outside.dart',
                'kind': 'tea',
              },
            ],
          }),
        );

      expect(
        () => loadExamplesRegistryAt(
          registryPath: registryFile.path,
          packageRoot: temp.path,
        ),
        throwsA(
          isA<ExamplesRegistryException>().having(
            (error) => error.problems.join('\n'),
            'problems',
            allOf(
              contains('duplicate id "dup"'),
              contains('missing source file "example/missing.dart"'),
              contains('outside the package root'),
            ),
          ),
        ),
      );
    });

    test(
      'examples list reports every validation problem and exits 1',
      () async {
        final temp = createTempDir('artisanal_registry_list_invalid_');
        final registryFile = File(p.join(temp.path, 'examples_registry.json'))
          ..writeAsStringSync(
            jsonEncode({
              'entries': [
                {
                  'id': 'missing',
                  'title': 'Missing',
                  'summary': 'Missing source',
                  'sourcePath': 'example/missing.dart',
                  'kind': 'tea',
                },
                {
                  'id': 'escape',
                  'title': 'Escape',
                  'summary': 'Traversal',
                  'sourcePath': '../outside.dart',
                  'kind': 'tea',
                },
              ],
            }),
          );
        final result = await runCli(
          ['examples', 'list'],
          environment: CliEnvironment(
            cwd: temp.path,
            registryPath: registryFile.path,
            packageRoot: temp.path,
          ),
        );

        expect(result.exitCode, 1);
        expect(result.stdout, isEmpty);
        expect(result.stderr, contains('examples registry is invalid'));
        expect(result.stderr, contains('missing source file'));
        expect(result.stderr, contains('outside the package root'));
      },
    );
  });

  group('examples commands', () {
    test('bare examples and examples list are non-TTY safe', () async {
      final env = CliEnvironment(
        cwd: Directory.current.path,
        terminal: NonTtyTerminal.new,
      );
      final listed = await runCli(['examples', 'list'], environment: env);
      expect(listed.exitCode, 0);
      expect(listed.stderr, isEmpty);
      expect(listed.stdout, contains('Examples (84):'));
      expect(listed.stdout, contains('simple'));
      expect(listed.stdout, isNot(contains('\x1b[')));

      final bare = await runCli(['examples'], environment: env);
      expect(bare.exitCode, 0);
      expect(bare.stdout, contains('Examples (84):'));
      expect(bare.stdout, contains('simple'));
      expect(bare.stderr, isEmpty);
    });

    test('examples list --json emits parseable registry JSON', () async {
      final result = await runCli([
        'examples',
        'list',
        '--json',
      ], environment: CliEnvironment(cwd: Directory.current.path));
      expect(result.exitCode, 0);
      expect(result.stdout, isNot(contains('\x1b[')));
      final decoded = jsonDecode(result.stdout) as Map<String, dynamic>;
      expect(decoded['version'], 1);
      final entries = (decoded['entries'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      expect(entries.length, 84);
      final simple = entries.firstWhere((entry) => entry['id'] == 'simple');
      expect(simple['title'], 'Simple');
      expect(simple['sourcePath'], 'example/tui/examples/simple/main.dart');
      expect(simple['kind'], 'tea');
      expect(simple['requiresFlutter'], isFalse);
    });

    test('unknown id suggests close matches and the list hint', () async {
      final calls = <String>[];
      final result = await runCli(
        ['examples', 'run', 'simpl'],
        environment: CliEnvironment(
          cwd: Directory.current.path,
          runProcess:
              (executable, arguments, {workingDirectory, environment}) async {
                calls.add('$executable ${arguments.join(' ')}');
                return 0;
              },
        ),
      );

      expect(result.exitCode, 1);
      expect(calls, isEmpty);
      expect(result.stderr, contains('unknown example id "simpl"'));
      expect(result.stderr, contains('Did you mean:'));
      expect(result.stderr, contains('simple'));
      expect(result.stderr, contains('artisanal examples list'));
    });

    test(
      'runs a registry fixture through dart run and forwards -- args',
      () async {
        final temp = _createFixtureRoot();
        final calls =
            <({String executable, List<String> arguments, String? cwd})>[];
        String captured = '';
        final result = await runCli(
          ['examples', 'run', 'hello', '--', '--name', 'world'],
          environment: CliEnvironment(
            cwd: temp.path,
            registryPath: p.join(temp.path, 'examples_registry.json'),
            packageRoot: temp.path,
            runProcess:
                (executable, arguments, {workingDirectory, environment}) async {
                  calls.add((
                    executable: executable,
                    arguments: arguments,
                    cwd: workingDirectory,
                  ));
                  final process = await Process.run(
                    executable,
                    arguments,
                    workingDirectory: workingDirectory,
                    environment: environment,
                    runInShell: Platform.isWindows,
                  );
                  captured = '${process.stdout}${process.stderr}'.trim();
                  return process.exitCode;
                },
          ),
        );

        expect(result.exitCode, 0);
        expect(result.stderr, isEmpty);
        expect(calls, hasLength(1));
        expect(calls.single.executable, 'dart');
        expect(calls.single.arguments, [
          'run',
          'example/hello.dart',
          '--name',
          'world',
        ]);
        expect(calls.single.cwd, temp.path);
        expect(captured, 'hello:--name|world');
      },
    );

    test('returns the child exit code', () async {
      final temp = _createFixtureRoot();
      final result = await runCli(
        ['examples', 'run', 'fail'],
        environment: CliEnvironment(
          cwd: temp.path,
          registryPath: p.join(temp.path, 'examples_registry.json'),
          packageRoot: temp.path,
          runProcess:
              (executable, arguments, {workingDirectory, environment}) async {
                final process = await Process.run(
                  executable,
                  arguments,
                  workingDirectory: workingDirectory,
                  environment: environment,
                  runInShell: Platform.isWindows,
                );
                return process.exitCode;
              },
        ),
      );
      expect(result.exitCode, 7);
    });
  });
}

Directory _createFixtureRoot() {
  final temp = createTempDir('artisanal_examples_fixture_');
  File(p.join(temp.path, 'example/hello.dart'))
    ..createSync(recursive: true)
    ..writeAsStringSync(
      "void main(List<String> args) { print('hello:\${args.join('|')}'); }\n",
    );
  File(p.join(temp.path, 'example/fail.dart'))
    ..createSync(recursive: true)
    ..writeAsStringSync('import \'dart:io\';\nvoid main() { exitCode = 7; }\n');
  File(p.join(temp.path, 'examples_registry.json')).writeAsStringSync(
    jsonEncode({
      'version': 1,
      'entries': [
        {
          'id': 'hello',
          'title': 'Hello',
          'summary': 'Prints its arguments.',
          'sourcePath': 'example/hello.dart',
          'kind': 'tea',
        },
        {
          'id': 'fail',
          'title': 'Fail',
          'summary': 'Exits with code 7.',
          'sourcePath': 'example/fail.dart',
          'kind': 'tea',
        },
      ],
    }),
  );
  return temp;
}
