import 'package:artisanal/src/io/component_theme.dart';
import 'package:artisanal/src/io/console_context.dart';
import 'package:artisanal/src/io/console_operations.dart';
import 'package:artisanal/src/io/console_prompts.dart';
import 'package:artisanal/src/io/operation_results.dart';
import 'package:artisanal/src/style/color.dart';
import 'package:artisanal/src/style/style.dart';
import 'package:artisanal/src/terminal/terminal.dart';
import 'package:artisanal/src/tui/bubbles/components/base.dart';
import 'package:artisanal/src/tui/bubbles/spinner.dart';
import 'package:artisanal/src/tui/bubbles/table.dart' show Column;
import 'package:test/test.dart';

final class _OperationHost
    implements ConsolePromptHost, ConsoleInputTerminalHost {
  _OperationHost({
    required this.interactive,
    bool supportsAnsi = true,
    bool terminalIsTerminal = true,
    Iterable<String?> input = const [],
  }) : _promptTerminal = _TestStringTerminal(
         ansiSupport: supportsAnsi,
         terminal: terminalIsTerminal,
       ),
       _input = input.iterator;

  @override
  final bool interactive;

  @override
  bool get inputIsTerminal => true;

  final StringTerminal _promptTerminal;
  var terminalAccesses = 0;

  @override
  StringTerminal get promptTerminal {
    terminalAccesses++;
    return _promptTerminal;
  }

  final output = StringBuffer();
  final errors = StringBuffer();
  final Iterator<String?> _input;

  @override
  ComponentTheme get componentTheme => ComponentTheme.dark;

  @override
  RenderConfig get renderConfig =>
      const RenderConfig(colorProfile: ColorProfile.ascii);

  @override
  Style? getStyle(String name) => null;

  @override
  String? readConsoleLine() => _input.moveNext() ? _input.current : null;

  @override
  String? readSecretLine() => readConsoleLine();

  @override
  String? readConfiguredSecret(String prompt, {String? fallback}) => null;

  @override
  void write(String text) => output.write(text);

  void Function(void Function() action)? _suspend;

  @override
  void suspendInlineAnimation(void Function() action) {
    final suspend = _suspend;
    if (suspend == null) {
      action();
    } else {
      suspend(action);
    }
  }

  @override
  void Function(void Function() action)? setInlineAnimationSuspend(
    void Function(void Function() action)? suspend,
  ) {
    final previous = _suspend;
    _suspend = suspend;
    return previous;
  }

  @override
  void writeln([String line = '']) =>
      suspendInlineAnimation(() => output.writeln(line));

  @override
  void writelnErr([String line = '']) => errors.writeln(line);

  @override
  void newLine([int count = 1]) {
    for (var index = 0; index < count; index++) {
      writeln();
    }
  }
}

final class _TestStringTerminal extends StringTerminal {
  _TestStringTerminal({super.ansiSupport, required this.terminal});

  final bool terminal;

  @override
  bool get isTerminal => terminal;
}

final class _PromptHost implements ConsolePromptHost, ConsoleInputTerminalHost {
  _PromptHost({
    required this.interactive,
    bool supportsAnsi = false,
    bool terminalIsTerminal = false,
    this.inputIsTerminal = true,
    Iterable<String?> input = const [],
    this.configuredSecret,
  }) : _promptTerminal = _TestStringTerminal(
         ansiSupport: supportsAnsi,
         terminal: terminalIsTerminal,
       ),
       _input = input.iterator;

  @override
  final bool interactive;

  @override
  final bool inputIsTerminal;

  final StringTerminal _promptTerminal;
  final String? configuredSecret;
  final Iterator<String?> _input;
  final output = StringBuffer();
  final errors = StringBuffer();

  @override
  StringTerminal get promptTerminal => _promptTerminal;

  @override
  ComponentTheme get componentTheme => ComponentTheme.dark;

  @override
  RenderConfig get renderConfig =>
      const RenderConfig(colorProfile: ColorProfile.ascii);

  @override
  Style? getStyle(String name) => null;

  @override
  String? readConsoleLine() => _input.moveNext() ? _input.current : null;

  @override
  String? readSecretLine() => readConsoleLine();

  @override
  String? readConfiguredSecret(String prompt, {String? fallback}) =>
      configuredSecret;

  @override
  void write(String text) => output.write(text);

  void Function(void Function() action)? _suspend;

  @override
  void suspendInlineAnimation(void Function() action) {
    final suspend = _suspend;
    if (suspend == null) {
      action();
    } else {
      suspend(action);
    }
  }

  @override
  void Function(void Function() action)? setInlineAnimationSuspend(
    void Function(void Function() action)? suspend,
  ) {
    final previous = _suspend;
    _suspend = suspend;
    return previous;
  }

  @override
  void writeln([String line = '']) =>
      suspendInlineAnimation(() => output.writeln(line));

  @override
  void writelnErr([String line = '']) => errors.writeln(line);

  @override
  void newLine([int count = 1]) {
    for (var index = 0; index < count; index++) {
      writeln();
    }
  }
}

void main() {
  group('ConsolePrompts', () {
    test('uses deterministic non-interactive selection fallbacks', () async {
      final prompts = ConsolePrompts(_OperationHost(interactive: false));

      expect(
        await prompts.selectChoice(
          'Select',
          choices: ['zero', 'one'],
          defaultIndex: 1,
        ),
        'one',
      );
      expect(
        await prompts.search('Search', items: ['first', 'second']),
        'first',
      );
      expect(await prompts.multiSearch('Search', items: ['first']), isEmpty);
      expect(
        await prompts.suggest(
          'Suggest',
          options: ['first'],
          defaultValue: 'fallback',
        ),
        'fallback',
      );
    });

    test('reports non-interactive selection errors asynchronously', () async {
      final prompts = ConsolePrompts(_OperationHost(interactive: false));

      final result = prompts.selectChoice('Select', choices: ['only']);

      await expectLater(result, throwsStateError);
    });

    test('uses non-interactive numeric defaults', () async {
      final host = _OperationHost(interactive: false);

      final result = await ConsolePrompts(host)
          .number('Port', defaultValue: 8080, min: 1);

      expect(result, 8080);
      expect(host.promptTerminal.operations, isEmpty);
    });

    test('validates non-interactive numeric defaults', () async {
      final prompts = ConsolePrompts(_OperationHost(interactive: false));

      await expectLater(
        prompts.number('Port', defaultValue: 0, min: 1),
        throwsStateError,
      );
    });

    test('filters invalid non-interactive multi-select defaults', () async {
      final prompts = ConsolePrompts(_OperationHost(interactive: false));

      expect(
        await prompts.multiSelectChoice(
          'Select',
          choices: ['zero', 'one'],
          defaultSelected: [-1, 1, 2],
        ),
        ['one'],
      );
    });

    test('uses a non-interactive secret fallback', () async {
      final host = _OperationHost(interactive: false);

      final result = await ConsolePrompts(host)
          .secret('Token', fallback: 'configured');

      expect(result, 'configured');
      expect(host.promptTerminal.operations, isEmpty);
    });

    test('validates text through the shared input host', () {
      final host = _OperationHost(interactive: true, input: ['bad', 'good']);

      final result = ConsolePrompts(
        host,
      ).ask('Value', validator: (value) => value == 'good' ? null : 'invalid');

      expect(result, 'good');
      expect(host.errors.toString(), contains('Error: invalid'));
    });

    test('parses numbered multi-select choices', () {
      final host = _OperationHost(interactive: true, input: ['0, 2']);

      final result = ConsolePrompts(host)
          .choice('Select', choices: ['zero', 'one', 'two'], multiSelect: true);

      expect(result, ['zero', 'two']);
    });
  });

  group('ConsoleOperations', () {
    test('progress iteration renders through the operation terminal', () {
      final host = _OperationHost(interactive: true);

      final values = ConsoleOperations(host)
          .progressIterate([1, 2], clearOnDone: true)
          .toList();

      expect(values, [1, 2]);
      expect(host.promptTerminal.operations, contains('hideCursor'));
      // The inline renderer clears by rewinding over the progress row.
      expect(host.promptTerminal.output, contains('\x1b[A\x1b[2K\r'));
      expect(host.promptTerminal.operations.last, 'showCursor');
    });

    test('countdown uses the plain fallback and invokes completion', () async {
      final host = _OperationHost(interactive: false);
      var completed = false;

      final result = await ConsoleOperations(host).countdown(
        'Starting in',
        seconds: 0,
        onComplete: () {
          completed = true;
        },
      );

      expect(result, isTrue);
      expect(completed, isTrue);
      expect(host.output.toString(), contains('Starting in 0 seconds...'));
      expect(host.terminalAccesses, 0);
    });

    test('plain progress APIs do not resolve or write to a terminal', () async {
      final host = _OperationHost(interactive: false);
      final operations = ConsoleOperations(host);

      expect(operations.progressIterate([1, 2]).toList(), [1, 2]);
      expect(
        await operations.progress(
          'Loading',
          run: (setProgress) async {
            setProgress(0.5);
            return 42;
          },
        ),
        42,
      );

      expect(host.terminalAccesses, 0);
      expect(host.output.toString(), 'Loading \n');
    });

    test('steps account for unrun plain operations as skipped', () async {
      final host = _OperationHost(interactive: false);
      var skippedOperationRan = false;

      final result = await ConsoleOperations(host).steps(
        title: 'Deploy',
        steps: [
          ('Build', () async {}),
          ('Test', () async => throw StateError('failed')),
          (
            'Publish',
            () async {
              skippedOperationRan = true;
            },
          ),
        ],
      );

      expect(result.completed, ['Build']);
      expect(result.failed.single.$1, 'Test');
      expect(result.skipped, ['Publish']);
      expect(skippedOperationRan, isFalse);
      expect(host.output.toString(), contains('[3/3] Publish'));
      expect(host.output.toString(), contains('1 failed, 1 skipped'));
    });

    test('steps restore the cursor after an interactive failure', () async {
      final host = _OperationHost(interactive: true);

      final result = await ConsoleOperations(host)
          .steps(steps: [('Build', () async => throw StateError('failed'))]);

      expect(result.failed.single.$1, 'Build');
      expect(host.promptTerminal.output, contains('✗'));
      expect(host.promptTerminal.operations.last, 'showCursor');
    });

    test('task groups preserve failures and skipped operations', () async {
      final host = _OperationHost(interactive: false);
      var skippedOperationRan = false;

      final result = await ConsoleOperations(host).taskGroup(
        title: 'Deploy',
        tasks: [
          ('Build', () async {}),
          ('Test', () async => throw StateError('failed')),
          (
            'Publish',
            () async {
              skippedOperationRan = true;
            },
          ),
        ],
      );

      expect(result.completed, ['Build']);
      expect(result.failed.single.$1, 'Test');
      expect(result.skipped, ['Publish']);
      expect(skippedOperationRan, isFalse);
      expect(host.output.toString(), contains('1, failed 1, skipped 1'));
    });

    test('renders a plain task through the shared operation host', () async {
      final host = _OperationHost(interactive: false);

      final result = await ConsoleOperations(host)
          .task('Build', run: () async => TaskResult.success);

      expect(result, TaskResult.success);
      expect(host.output.toString(), contains('Build'));
      expect(host.output.toString(), contains('DONE'));
    });

    test('clear-on-done plain operations emit no prefix', () async {
      final host = _OperationHost(interactive: false);
      final operations = ConsoleOperations(host);

      await operations.task(
        'Build',
        run: () async => TaskResult.success,
        clearOnDone: true,
      );
      await operations.spin('Loading', run: () async => 42, clearOnDone: true);

      expect(host.output.toString(), isEmpty);
      expect(host.terminalAccesses, 0);
    });

    test('restores the cursor when an interactive task fails', () async {
      final host = _OperationHost(interactive: true);

      await expectLater(
        ConsoleOperations(host)
            .task('Build', run: () async => throw StateError('failed')),
        throwsStateError,
      );

      expect(host.promptTerminal.output, contains('FAIL'));
      expect(host.promptTerminal.operations.last, 'showCursor');
    });

    test('uses plain output when the host is non-interactive', () async {
      final host = _OperationHost(interactive: false);

      final result = await ConsoleOperations(host)
          .spin('Loading', run: () async => 42, doneMessage: 'Loaded');

      expect(result, 42);
      expect(host.output.toString(), contains('Loading Loaded'));
      expect(host.promptTerminal.operations, isEmpty);
    });

    test('uses one inline lifecycle for an interactive spinner', () async {
      final host = _OperationHost(interactive: true);

      await ConsoleOperations(host).spin(
        'Loading',
        run: () async => 42,
        spinner: Spinners.line,
        doneMessage: 'Loaded',
      );

      expect(host.promptTerminal.output, contains('Loaded'));
      expect(host.promptTerminal.operations, contains('hideCursor'));
      expect(host.promptTerminal.operations.last, 'showCursor');
      expect(host.output.toString(), isEmpty);
    });
  });

  group('ConsolePrompts line-mode fallback', () {
    test('renders plain questions and options without ANSI', () async {
      final host = _PromptHost(
        interactive: true,
        supportsAnsi: false,
        terminalIsTerminal: false,
        input: ['1'],
      );
      final prompts = ConsolePrompts(host);

      final selected = await prompts.selectChoice(
        'Pick one',
        choices: ['zero', 'one'],
      );

      expect(selected, 'one');
      expect(host.errors.toString(), contains('Pick one'));
      expect(host.errors.toString(), contains('[0] zero'));
      expect(host.errors.toString(), contains('[1] one'));
      expect(host.errors.toString(), isNot(contains('\x1b')));
      expect(host.promptTerminal.operations, isEmpty);
    });

    test('also uses line mode when stdin is not a terminal', () async {
      final host = _PromptHost(
        interactive: true,
        supportsAnsi: true,
        terminalIsTerminal: true,
        inputIsTerminal: false,
        input: ['1'],
      );
      final prompts = ConsolePrompts(host);

      final selected = await prompts.selectChoice(
        'Pick one',
        choices: ['zero', 'one'],
      );

      expect(selected, 'one');
      expect(host.errors.toString(), contains('[0] zero'));
      expect(host.promptTerminal.operations, isEmpty);
    });

    test('ask retries invalid lines and accepts valid text', () {
      final host = _PromptHost(interactive: true, input: ['bad', 'good']);
      final prompts = ConsolePrompts(host);

      final value = prompts.ask(
        'Value',
        validator: (value) => value == 'good' ? null : 'invalid',
      );

      expect(value, 'good');
      expect(host.errors.toString(), contains('Value:'));
      expect(host.errors.toString(), contains('Error: invalid'));
      expect(host.output.toString(), isNot(contains('\x1b')));
    });

    test('ask bounds retries and throws after attempts', () {
      final host = _PromptHost(
        interactive: true,
        input: ['bad', 'bad', 'bad', 'good'],
      );
      final prompts = ConsolePrompts(host);

      expect(
        () => prompts.ask(
          'Value',
          attempts: 3,
          validator: (value) => value == 'good' ? null : 'invalid',
        ),
        throwsStateError,
      );
    });

    test('ask EOF returns a valid default or aborts without one', () {
      final withDefault = _PromptHost(interactive: true, input: const []);
      expect(
        ConsolePrompts(withDefault).ask('Value', defaultValue: 'fallback'),
        'fallback',
      );

      final withoutDefault = _PromptHost(interactive: true, input: const []);
      expect(
        () => ConsolePrompts(withoutDefault).ask('Value'),
        throwsStateError,
      );
    });

    test('confirm reads y/n, falls back on invalid input and EOF', () {
      final host = _PromptHost(
        interactive: true,
        input: ['y', 'n', 'maybe', null],
      );
      final prompts = ConsolePrompts(host);

      expect(prompts.confirm('Continue?'), isTrue);
      expect(prompts.confirm('Continue?'), isFalse);
      expect(prompts.confirm('Continue?', defaultValue: true), isTrue);
      expect(prompts.confirm('Continue?', defaultValue: false), isFalse);
      expect(host.errors.toString(), contains('[Y/n]'));
      expect(host.errors.toString(), contains('[y/N]'));
    });

    test(
      'secret reads a plain line, uses fallback or cancels on EOF',
      () async {
        final host = _PromptHost(interactive: true, input: ['s3cr3t']);
        expect(await ConsolePrompts(host).secret('Password:'), 's3cr3t');
        expect(host.errors.toString(), contains('Password:'));
        expect(host.errors.toString(), isNot(contains('\x1b')));
        expect(host.promptTerminal.operations, isEmpty);

        final fallbackHost = _PromptHost(interactive: true, input: const []);
        expect(
          await ConsolePrompts(fallbackHost)
              .secret('Password:', fallback: 'fb'),
          'fb',
        );

        final eofHost = _PromptHost(interactive: true, input: const []);
        await expectLater(
          ConsolePrompts(eofHost).secret('Password:'),
          throwsStateError,
        );
      },
    );

    test(
      'secret keeps configured secret providers ahead of line mode',
      () async {
        final host = _PromptHost(
          interactive: true,
          input: const [],
          configuredSecret: 'from-store',
        );

        expect(await ConsolePrompts(host).secret('Password:'), 'from-store');
        expect(host.output.toString(), isEmpty);
      },
    );

    test('choice retries invalid selections and handles EOF defaults', () {
      final host = _PromptHost(interactive: true, input: ['5', '1']);
      final selected = ConsolePrompts(host)
          .choice('Pick', choices: ['zero', 'one']);

      expect(selected, 'one');
      expect(host.errors.toString(), contains('Invalid selection: 5'));
      expect(host.errors.toString(), contains('[0] zero'));
      expect(host.errors.toString(), contains('[1] one'));

      final eofDefault = _PromptHost(interactive: true, input: const []);
      expect(
        ConsolePrompts(eofDefault)
            .choice('Pick', choices: ['zero', 'one'], defaultIndex: 1),
        'one',
      );

      final eofAbort = _PromptHost(interactive: true, input: const []);
      expect(
        () => ConsolePrompts(eofAbort).choice('Pick', choices: ['zero']),
        throwsStateError,
      );
    });

    test('choice multi-select retries invalid indices', () {
      final host = _PromptHost(interactive: true, input: ['1,9', '0,2']);

      final selected = ConsolePrompts(host)
          .choice('Pick', choices: ['zero', 'one', 'two'], multiSelect: true);

      expect(selected, ['zero', 'two']);
      expect(host.errors.toString(), contains('Invalid selection: 9'));
    });

    test('number validates lines with the shared number validator', () async {
      final host = _PromptHost(interactive: true, input: ['abc', '0', '5']);

      final value = await ConsolePrompts(host).number('Port', min: 1, max: 10);

      expect(value, 5);
      expect(host.errors.toString(), contains('Error: Must be a number.'));
      expect(host.errors.toString(), contains('Error: Must be at least 1.'));
      expect(host.errors.toString(), contains('Port:'));
    });

    test('number bounds retries and handles EOF defaults', () async {
      final retryHost = _PromptHost(
        interactive: true,
        input: ['abc', 'abc', 'abc', '5'],
      );
      await expectLater(
        ConsolePrompts(retryHost).number('Port', attempts: 3),
        throwsStateError,
      );

      final defaultHost = _PromptHost(interactive: true, input: const []);
      expect(
        await ConsolePrompts(defaultHost)
            .number('Port', defaultValue: 7, min: 1),
        7,
      );

      final invalidDefaultHost = _PromptHost(
        interactive: true,
        input: const [],
      );
      await expectLater(
        ConsolePrompts(invalidDefaultHost)
            .number('Port', defaultValue: 0, min: 1),
        throwsStateError,
      );

      final eofHost = _PromptHost(interactive: true, input: const []);
      await expectLater(
        ConsolePrompts(eofHost).number('Port'),
        throwsStateError,
      );
    });

    test(
      'selectChoice re-prompts invalid indices and returns null on EOF',
      () async {
        final host = _PromptHost(interactive: true, input: ['9', '1']);
        final selected = await ConsolePrompts(host)
            .selectChoice('Pick', choices: ['zero', 'one']);
        expect(selected, 'one');
        expect(host.errors.toString(), contains('Invalid selection: 9'));

        final eofHost = _PromptHost(interactive: true, input: const []);
        expect(
          await ConsolePrompts(eofHost)
              .selectChoice('Pick', choices: ['zero', 'one']),
          isNull,
        );
      },
    );

    test('multiSelectChoice parses lists, defaults and EOF', () async {
      final listHost = _PromptHost(interactive: true, input: ['0, 2']);
      expect(
        await ConsolePrompts(listHost)
            .multiSelectChoice('Pick', choices: ['zero', 'one', 'two']),
        ['zero', 'two'],
      );

      final defaultHost = _PromptHost(interactive: true, input: ['']);
      expect(
        await ConsolePrompts(defaultHost).multiSelectChoice(
          'Pick',
          choices: ['zero', 'one', 'two'],
          defaultSelected: [0, 2],
        ),
        ['zero', 'two'],
      );

      final retryHost = _PromptHost(interactive: true, input: ['9', '1']);
      expect(
        await ConsolePrompts(retryHost)
            .multiSelectChoice('Pick', choices: ['zero', 'one']),
        ['one'],
      );
      expect(retryHost.errors.toString(), contains('Invalid selection: 9'));

      final eofHost = _PromptHost(interactive: true, input: const []);
      expect(
        await ConsolePrompts(eofHost).multiSelectChoice(
          'Pick',
          choices: ['zero', 'one'],
          defaultSelected: [0],
        ),
        isEmpty,
      );
    });

    test(
      'search and multiSearch use line mode with EOF cancellation',
      () async {
        final searchHost = _PromptHost(interactive: true, input: ['9', '1']);
        expect(
          await ConsolePrompts(searchHost).search('Find', items: ['a', 'b']),
          'b',
        );
        expect(searchHost.errors.toString(), contains('Invalid selection: 9'));

        final searchEof = _PromptHost(interactive: true, input: const []);
        expect(
          await ConsolePrompts(searchEof).search('Find', items: ['a', 'b']),
          isNull,
        );

        final multiHost = _PromptHost(interactive: true, input: ['9', '0,1']);
        expect(
          await ConsolePrompts(multiHost)
              .multiSearch('Find', items: ['a', 'b']),
          ['a', 'b'],
        );
        expect(multiHost.errors.toString(), contains('Invalid selection: 9'));

        final multiEof = _PromptHost(interactive: true, input: const []);
        expect(
          await ConsolePrompts(multiEof).multiSearch('Find', items: ['a', 'b']),
          isEmpty,
        );
      },
    );

    test('dataTable renders plain rows and selects by index', () async {
      final host = _PromptHost(interactive: true, input: ['9', '1']);
      final selected = await ConsolePrompts(host).dataTable<String>(
        'Pick user',
        columns: [Column(title: 'Name', width: 10)],
        items: ['alice', 'bob'],
        rowBuilder: (item) => [item],
      );

      expect(selected, 'bob');
      expect(host.errors.toString(), contains('Invalid selection: 9'));
      expect(host.errors.toString(), contains('Name'));
      expect(host.errors.toString(), contains('[0] alice'));
      expect(host.errors.toString(), contains('[1] bob'));

      final eofHost = _PromptHost(interactive: true, input: const []);
      expect(
        await ConsolePrompts(eofHost).dataTable<String>(
          'Pick user',
          columns: [Column(title: 'Name', width: 10)],
          items: ['alice'],
          rowBuilder: (item) => [item],
        ),
        isNull,
      );
    });

    test('suggest returns typed text, default, or null on EOF', () async {
      final typedHost = _PromptHost(interactive: true, input: ['custom']);
      expect(
        await ConsolePrompts(typedHost)
            .suggest('Pick language', options: ['Dart', 'Ruby']),
        'custom',
      );
      expect(typedHost.errors.toString(), contains('  - Dart'));

      final defaultHost = _PromptHost(interactive: true, input: ['']);
      expect(
        await ConsolePrompts(defaultHost)
            .suggest('Pick language', options: ['Dart'], defaultValue: 'Dart'),
        'Dart',
      );

      final eofHost = _PromptHost(interactive: true, input: const []);
      expect(
        await ConsolePrompts(eofHost).suggest('Pick language', options: []),
        isNull,
      );
    });
  });

  group('ConsoleOperations non-TTY line mode', () {
    test(
      'plain task/spin/progress emit no terminal cursor operations',
      () async {
        final taskHost = _OperationHost(
          interactive: true,
          supportsAnsi: false,
          terminalIsTerminal: false,
        );
        final spinHost = _OperationHost(
          interactive: true,
          supportsAnsi: false,
          terminalIsTerminal: false,
        );
        final progressHost = _OperationHost(
          interactive: true,
          supportsAnsi: false,
          terminalIsTerminal: false,
        );

        expect(
          await ConsoleOperations(taskHost)
              .task('Build', run: () async => TaskResult.success),
          TaskResult.success,
        );
        expect(
          await ConsoleOperations(spinHost)
              .spin('Loading', run: () async => 42, doneMessage: 'Loaded'),
          42,
        );
        expect(
          await ConsoleOperations(progressHost).progress(
            'Working',
            run: (setProgress) async {
              setProgress(0.5);
              return 'done';
            },
          ),
          'done',
        );

        expect(taskHost.output.toString(), contains('Build'));
        expect(taskHost.output.toString(), contains('DONE'));
        expect(spinHost.output.toString(), contains('Loading Loaded'));
        expect(progressHost.output.toString(), contains('Working'));
        expect(progressHost.output.toString(), contains('100%'));
        for (final host in [taskHost, spinHost, progressHost]) {
          expect(host.output.toString(), isNot(contains('\x1b')));
          expect(host.promptTerminal.operations, isEmpty);
        }
      },
    );

    test('long non-TTY operations emit plain periodic status lines', () async {
      final progressHost = _OperationHost(
        interactive: true,
        supportsAnsi: false,
        terminalIsTerminal: false,
      );
      final spinHost = _OperationHost(
        interactive: true,
        supportsAnsi: false,
        terminalIsTerminal: false,
      );
      final taskHost = _OperationHost(
        interactive: true,
        supportsAnsi: false,
        terminalIsTerminal: false,
      );

      final delay = Future<void>.delayed(const Duration(milliseconds: 1200));
      await Future.wait([
        ConsoleOperations(progressHost).progress(
          'Downloading',
          run: (setProgress) async {
            setProgress(0.5);
            await delay;
            return 1;
          },
        ),
        ConsoleOperations(spinHost).spin(
          'Connecting',
          run: () async {
            await delay;
            return 2;
          },
        ),
        ConsoleOperations(taskHost).task(
          'Building',
          run: () async {
            await delay;
            return TaskResult.success;
          },
        ),
      ]);

      expect(progressHost.output.toString(), contains('50%'));
      expect(spinHost.output.toString(), contains('Connecting'));
      expect(spinHost.output.toString(), contains('s'));
      expect(taskHost.output.toString(), contains('Building'));
      for (final host in [progressHost, spinHost, taskHost]) {
        expect(host.promptTerminal.operations, isEmpty);
      }
    });

    test('non-TTY progressIterate prints plain milestone lines', () {
      final host = _OperationHost(
        interactive: true,
        supportsAnsi: false,
        terminalIsTerminal: false,
      );

      final values = ConsoleOperations(host)
          .progressIterate([1, 2, 3, 4])
          .toList();

      expect(values, [1, 2, 3, 4]);
      expect(host.output.toString(), contains('2/4 50%'));
      expect(host.output.toString(), contains('4/4 100%'));
      expect(host.output.toString(), isNot(contains('\x1b')));
      expect(host.promptTerminal.operations, isEmpty);

      final clearHost = _OperationHost(
        interactive: true,
        supportsAnsi: false,
        terminalIsTerminal: false,
      );
      expect(
        ConsoleOperations(clearHost)
            .progressIterate([1, 2], clearOnDone: true)
            .toList(),
        [1, 2],
      );
      expect(clearHost.output.toString(), isEmpty);
    });
  });
}
