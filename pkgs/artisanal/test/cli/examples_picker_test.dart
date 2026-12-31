import 'dart:convert';
import 'dart:io';

import 'package:artisanal/src/cli/cli_environment.dart';
import 'package:artisanal/src/cli/examples_picker.dart';
import 'package:artisanal/src/cli/examples_registry.dart';
import 'package:artisanal/terminal.dart' show StringTerminal;
import 'package:artisanal/tui.dart'
    show InterruptMsg, Key, KeyMsg, KeyType, Model, Msg, WindowSizeMsg;
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'cli_test_helpers.dart';

const _entries = <ExampleEntry>[
  ExampleEntry(
    id: 'simple',
    title: 'Simple',
    summary: 'Counts down from five.',
    sourcePath: 'example/simple.dart',
    kind: ExampleKind.tea,
  ),
  ExampleEntry(
    id: 'hello',
    title: 'Hello',
    summary: 'Prints a greeting.',
    sourcePath: 'example/hello.dart',
    kind: ExampleKind.tea,
  ),
  ExampleEntry(
    id: 'hello-widgets',
    title: 'Hello Widgets',
    summary: 'Widgets starter.',
    sourcePath: 'example/hello_widgets.dart',
    kind: ExampleKind.widgets,
  ),
  ExampleEntry(
    id: 'editor',
    title: 'Advanced Editor',
    summary: 'Full-screen editor workbench.',
    sourcePath: 'example/editor.dart',
    kind: ExampleKind.tea,
  ),
];

KeyMsg _rune(String text) => KeyMsg(Key(KeyType.runes, runes: text.codeUnits));

KeyMsg _key(KeyType type) => KeyMsg(Key(type));

void _type(ExamplesPickerModel model, String text) {
  for (final rune in text.runes) {
    model.update(KeyMsg(Key(KeyType.runes, runes: [rune])));
  }
}

void _send(ExamplesPickerModel model, Msg msg) {
  model.update(msg);
}

void main() {
  group('ExamplesPickerModel', () {
    test(
      'reuses ListModel filter to search examples by id, title, summary',
      () {
        final model = ExamplesPickerModel(entries: _entries);
        _send(model, const WindowSizeMsg(80, 12));

        _send(model, _rune('/'));
        expect(model.list.settingFilter, isTrue);
        _type(model, 'hello');

        final visibleIds = model.list.visibleItems
            .cast<ExamplePickerItem>()
            .map((item) => item.entry.id)
            .toList();
        expect(visibleIds, ['hello', 'hello-widgets']);
        expect(model.list.isFiltered, isFalse);

        _send(model, _key(KeyType.enter));
        expect(model.list.settingFilter, isFalse);
        expect(model.list.isFiltered, isTrue);
        expect(
          model.list.visibleItems.cast<ExamplePickerItem>().map(
            (item) => item.entry.id,
          ),
          ['hello', 'hello-widgets'],
        );
      },
    );

    test('Enter records the selected entry and quits the picker program', () {
      final model = ExamplesPickerModel(entries: _entries);
      final (_, cmd) = model.update(_key(KeyType.enter));
      expect(model.pendingRun?.id, 'simple');
      expect(model.takePendingRun()?.id, 'simple');
      expect(model.takePendingRun(), isNull);
      expect(cmd, isNotNull);
      expect(model.exitRequested, isFalse);
    });

    test('q, Esc, Ctrl+C, and InterruptMsg all request quit', () {
      final quitMessages = <Msg>[
        _rune('q'),
        _key(KeyType.escape),
        KeyMsg(Key(KeyType.runes, runes: [0x63], ctrl: true)),
        const InterruptMsg(),
      ];
      for (final message in quitMessages) {
        final model = ExamplesPickerModel(entries: _entries);
        final (_, cmd) = model.update(message);
        expect(model.exitRequested, isTrue, reason: '$message');
        expect(model.pendingRun, isNull, reason: '$message');
        expect(cmd, isNotNull, reason: '$message');
      }
    });

    test('q and Esc edit or cancel the filter before quitting', () {
      final model = ExamplesPickerModel(entries: _entries);
      _send(model, _rune('/'));
      _type(model, 'q');
      expect(model.exitRequested, isFalse);
      expect(model.filterValue, 'q');

      _send(model, _key(KeyType.escape));
      expect(model.exitRequested, isFalse);
      expect(model.list.settingFilter, isFalse);
      expect(model.filterValue, isEmpty);

      _send(model, _key(KeyType.escape));
      expect(model.exitRequested, isTrue);
    });
  });

  group('ExamplesPickerSession', () {
    test('preserves query and selection across child run and surfaces non-zero exit', () async {
      final processCalls =
          <({String executable, List<String> arguments, String? cwd})>[];
      final pickerModels = <ExamplesPickerModel>[];
      ExampleEntry? chosenBefore;
      int? indexBefore;

      Future<void> fakeInteractive(Model model) async {
        final picker = model as ExamplesPickerModel;
        final invocation = pickerModels.length;
        pickerModels.add(picker);
        if (invocation == 0) {
          _send(picker, const WindowSizeMsg(80, 12));
          _send(picker, _rune('/'));
          _type(picker, 'hello');
          _send(picker, _key(KeyType.enter));
          expect(picker.list.isFiltered, isTrue);
          // Move to the second filtered row, then run it.
          _send(picker, _key(KeyType.down));
          chosenBefore = picker.selectedEntry;
          indexBefore = picker.selectedIndex;
          expect(chosenBefore, isNotNull);
          _send(picker, _key(KeyType.enter));
          expect(picker.pendingRun, same(chosenBefore));
        } else {
          // Fresh Program, same model state.
          expect(picker.filterValue, 'hello');
          expect(picker.list.isFiltered, isTrue);
          expect(picker.selectedEntry, same(chosenBefore));
          expect(picker.selectedIndex, indexBefore);
          expect(picker.statusMessage, contains('exited with code 7'));
          expect(picker.statusMessage, contains(chosenBefore!.id));
          _send(picker, _rune('q'));
        }
      }

      var runCount = 0;
      final environment = CliEnvironment(
        cwd: '/work',
        runInteractive: fakeInteractive,
        runProcess:
            (executable, arguments, {workingDirectory, environment}) async {
              processCalls.add((
                executable: executable,
                arguments: arguments,
                cwd: workingDirectory,
              ));
              runCount++;
              return 7;
            },
      );
      final session = ExamplesPickerSession(
        environment: environment,
        registry: const ExamplesRegistry(_entries),
        location: (
          packageRoot: '/pkg/artisanal',
          registryPath: '/pkg/artisanal/examples_registry.json',
        ),
      );

      final exitCode = await session.run();

      expect(exitCode, 0);
      expect(runCount, 1);
      expect(pickerModels, hasLength(2));
      expect(identical(pickerModels[0], pickerModels[1]), isTrue);
      expect(processCalls, hasLength(1));
      expect(processCalls.single.executable, 'dart');
      expect(processCalls.single.arguments, ['run', chosenBefore!.sourcePath]);
      expect(processCalls.single.cwd, '/pkg/artisanal');
    });

    test('zero exit shows success status and picker continues', () async {
      final pickerModels = <ExamplesPickerModel>[];
      Future<void> fakeInteractive(Model model) async {
        final picker = model as ExamplesPickerModel;
        pickerModels.add(picker);
        if (pickerModels.length == 1) {
          _send(picker, _key(KeyType.enter));
        } else if (pickerModels.length == 2) {
          expect(picker.statusMessage, contains('Ran simple'));
          _send(picker, _rune('q'));
        }
      }

      final environment = CliEnvironment(
        cwd: '/work',
        runInteractive: fakeInteractive,
        runProcess: (
          executable,
          arguments, {
          workingDirectory,
          environment,
        }) async => 0,
      );
      final session = ExamplesPickerSession(
        environment: environment,
        registry: const ExamplesRegistry(_entries),
        location: (
          packageRoot: '/pkg/artisanal',
          registryPath: '/pkg/artisanal/examples_registry.json',
        ),
      );

      expect(await session.run(), 0);
      expect(pickerModels, hasLength(2));
    });

    test('quit path does not launch a child process', () async {
      final calls = <String>[];
      final environment = CliEnvironment(
        cwd: '/work',
        runInteractive: (model) async {
          final picker = model as ExamplesPickerModel;
          _send(picker, _key(KeyType.escape));
        },
        runProcess:
            (executable, arguments, {workingDirectory, environment}) async {
              calls.add(executable);
              return 0;
            },
      );
      final session = ExamplesPickerSession(
        environment: environment,
        registry: const ExamplesRegistry(_entries),
        location: (
          packageRoot: '/pkg/artisanal',
          registryPath: '/pkg/artisanal/examples_registry.json',
        ),
      );

      expect(await session.run(), 0);
      expect(calls, isEmpty);
    });
  });

  group('examples picker command', () {
    test('bare examples on a TTY runs the picker with the registry', () async {
      final temp = createTempDir('artisanal_picker_cmd_');
      final registryFile = _writeFixtureRegistry(temp.path);
      final launched = <ExamplesPickerModel>[];
      final result = await runCli(
        ['examples'],
        environment: CliEnvironment(
          cwd: temp.path,
          registryPath: registryFile.path,
          packageRoot: temp.path,
          terminal: () => StringTerminal(
            terminalWidth: 80,
            terminalHeight: 24,
            ansiSupport: true,
          ),
          runInteractive: (model) async {
            final picker = model as ExamplesPickerModel;
            launched.add(picker);
            picker.update(KeyMsg(const Key(KeyType.runes, runes: [0x71])));
          },
          runProcess: (
            executable,
            arguments, {
            workingDirectory,
            environment,
          }) async => 0,
        ),
      );

      expect(result.exitCode, 0, reason: result.stderr);
      expect(result.stderr, isEmpty);
      expect(result.stdout, isEmpty);
      expect(launched, hasLength(1));
      expect(launched.single.entries.length, 2);
    });

    test('--no-interaction forces plain listing even on a TTY', () async {
      var launched = false;
      final result = await runCli(
        ['-n', 'examples'],
        environment: CliEnvironment(
          cwd: '/work',
          terminal: () => StringTerminal(
            terminalWidth: 80,
            terminalHeight: 24,
            ansiSupport: true,
          ),
          runInteractive: (model) async {
            launched = true;
          },
        ),
      );

      expect(result.exitCode, 0, reason: result.stderr);
      expect(launched, isFalse);
      expect(result.stdout, contains('Examples (84):'));
      expect(result.stdout, contains('simple'));
    });
  });
}

File _writeFixtureRegistry(String root) {
  for (final relative in ['example/simple.dart', 'example/hello.dart']) {
    File(p.join(root, relative))
      ..createSync(recursive: true)
      ..writeAsStringSync('void main() {}\n');
  }
  return File(p.join(root, 'examples_registry.json'))
    ..createSync(recursive: true)
    ..writeAsStringSync(
      jsonEncode({
        'version': 1,
        'entries': [
          {
            'id': 'simple',
            'title': 'Simple',
            'summary': 'Counts down.',
            'sourcePath': 'example/simple.dart',
            'kind': 'tea',
          },
          {
            'id': 'hello',
            'title': 'Hello',
            'summary': 'Says hello.',
            'sourcePath': 'example/hello.dart',
            'kind': 'tea',
          },
        ],
      }),
    );
}
