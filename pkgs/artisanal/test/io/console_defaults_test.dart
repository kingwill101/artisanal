import 'dart:convert';

import 'package:artisanal/style.dart' as style;
import 'package:artisanal/artisanal.dart';
import 'package:test/test.dart';
import 'package:ultraviolet/terminal.dart' show TerminalScreenDriver;

/// Playback-style backend that interprets output through a real screen
/// driver, so animated-task interleavings (prints during a spinner)
/// surface exactly as they do on a terminal.
final class _DriverPlaybackBackend extends ConsoleBackend {
  final TerminalScreenDriver driver = TerminalScreenDriver(
    columns: 80,
    rows: 50,
  );
  final StringBuffer raw = StringBuffer();

  @override
  bool get supportsAnsi => true;

  @override
  bool get inputIsTerminal => true;

  void _ingest(String text) {
    final normalized = text.contains('\n')
        ? text.replaceAll('\n', '\r\n')
        : text;
    driver.feed(utf8.encode(normalized));
  }

  @override
  void writeLine(String line) => _ingest('$line\n');

  @override
  void writeErrorLine(String line) => _ingest('$line\n');

  @override
  void writeRaw(String text) {
    raw.write(text);
    _ingest(text);
  }

  @override
  void writeErrorRaw(String text) => _ingest(text);

  @override
  String? readLine() => null;
}

List<String> _nonEmptyLines(_DriverPlaybackBackend backend) => [
  for (final line in backend.driver.snapshot().lines)
    if (line.trim().isNotEmpty) line,
];

/// Asserts every non-empty screen row is one complete task final line.
void _expectIntactTaskLines(
  _DriverPlaybackBackend backend,
  List<String> descriptions,
) {
  final lines = _nonEmptyLines(backend);
  expect(lines, hasLength(descriptions.length), reason: '$lines');
  for (final line in lines) {
    final matched = descriptions.where(line.contains).toList();
    expect(matched, hasLength(1), reason: 'garbled row: $line in $lines');
    expect(line, contains('DONE'), reason: 'incomplete row: $line');
  }
  for (final description in descriptions) {
    final matches = lines.where((line) => line.contains(description));
    expect(matches, hasLength(1), reason: '$description in $lines');
  }
}

final class _SecretConsoleBackend extends ConsoleBackend {
  _SecretConsoleBackend();

  final List<String> lines = <String>[];
  final List<String> errorLines = <String>[];
  bool readLineCalled = false;

  @override
  void writeLine(String line) => lines.add(line);

  @override
  void writeErrorLine(String line) => errorLines.add(line);

  @override
  String? readLine() {
    readLineCalled = true;
    return 'plain';
  }

  @override
  String? readSecretLine() => 'masked-secret';
}

final class _FakeConsoleBackend extends ConsoleBackend {
  _FakeConsoleBackend({
    this.terminal = false,
    this.ansi = false,
    this.answers = const [],
  });

  final bool terminal;
  final bool ansi;
  final List<String?> answers;

  final List<String> lines = <String>[];
  final List<String> errorLines = <String>[];
  final StringBuffer raw = StringBuffer();
  final StringBuffer errorRaw = StringBuffer();
  int _index = 0;
  String? lastNotificationTitle;

  @override
  void writeLine(String line) => lines.add(line);

  @override
  void writeErrorLine(String line) => errorLines.add(line);

  @override
  void writeRaw(String text) => raw.write(text);

  @override
  void writeErrorRaw(String text) => errorRaw.write(text);

  @override
  String? readLine() => _index < answers.length ? answers[_index++] : null;

  @override
  bool get inputIsTerminal => terminal;

  @override
  bool get supportsAnsi => ansi;

  @override
  Future<bool> notify(
    String title, {
    String body = '',
    String subtitle = '',
    String sound = '',
    String icon = '',
    bool silent = false,
  }) async {
    lastNotificationTitle = title;
    return false;
  }
}

void main() {
  test('overlapping async runs isolate console and styled output', () async {
    final backend = ConsoleDefaults.backend;
    final writer = style.Writer;
    Future<void> run(String label) async {
      final capture = _FakeConsoleBackend(terminal: true);
      final renderer = StringRenderer();
      await ConsoleDefaults.runWithBackend(
        capture,
        () => style.runWithWriter(renderer, () async {
          await Future<void>.delayed(Duration.zero);
          Console().writeln(label);
          style.Println(label);
          style.Writer = StringRenderer();
          ConsoleDefaults.backend = _FakeConsoleBackend();
        }),
      );
      expect(capture.lines, [label]);
      expect(renderer.stringOutput, '$label\n');
    }

    await Future.wait([run('first'), run('second')]);
    expect(ConsoleDefaults.backend, same(backend));
    expect(style.Writer, same(writer));
  });

  test('Console() routes implicit I/O through the installed backend', () async {
    final previous = ConsoleDefaults.backend;
    final backend = _FakeConsoleBackend(answers: <String?>['Ada', null]);
    ConsoleDefaults.backend = backend;
    addTearDown(() => ConsoleDefaults.backend = previous);

    final console = Console(
      renderer: StringRenderer(colorProfile: ColorProfile.ascii),
    );
    expect(console.inputIsTerminal, isFalse);

    console.writeln('hello');
    console.write('partial');
    console.writelnErr('bad');
    console.writeErr('oops');
    expect(backend.lines, <String>['hello']);
    expect(backend.raw.toString(), 'partial');
    expect(backend.errorLines, <String>['bad']);
    expect(backend.errorRaw.toString(), 'oops');

    expect(console.readConsoleLine(), 'Ada');
    expect(console.readConsoleLine(), isNull);

    expect(await console.notify('Build done', body: 'ok'), isFalse);
    expect(backend.lastNotificationTitle, 'Build done');

    final embedded = ConsoleBackendTerminal(
      backend,
      terminalWidth: 42,
      terminalHeight: 12,
    );
    expect(embedded.size, (width: 42, height: 12));
    final terminal = console.promptTerminal;
    expect(terminal, isA<ConsoleBackendTerminal>());
    expect(terminal.isTerminal, isFalse);
    expect(terminal.supportsAnsi, isFalse);
    terminal.writeln('via terminal');
    await terminal.flush();
    expect(backend.raw.toString(), 'partialvia terminal\n');
    console.dispose();
  });

  test('explicit Console callbacks bypass the installed backend', () {
    final previous = ConsoleDefaults.backend;
    final backend = _FakeConsoleBackend(answers: <String?>['backend']);
    ConsoleDefaults.backend = backend;
    addTearDown(() => ConsoleDefaults.backend = previous);

    final lines = <String>[];
    final console = Console(
      renderer: StringRenderer(colorProfile: ColorProfile.ascii),
      out: lines.add,
      readLine: () => 'explicit',
    );
    console.writeln('custom');
    expect(lines, <String>['custom']);
    expect(backend.lines, isEmpty);
    expect(console.readConsoleLine(), 'explicit');
    console.dispose();
  });

  test(
    'capable backend facade reports terminal + ANSI and emits cursor sequences',
    () {
      final backend = _FakeConsoleBackend(terminal: true, ansi: true);
      final terminal = backend.createPromptTerminal();
      expect(terminal, isA<ConsoleBackendTerminal>());
      expect(terminal.isTerminal, isTrue);
      expect(terminal.supportsAnsi, isTrue);

      terminal.cursorToColumn(1);
      terminal.write('frame');
      terminal.clearLineToEnd();
      expect(backend.raw.toString(), '\x1b[1Gframe\x1b[K');
    },
  );

  test('InlineAnimation redraws in place through a capable facade', () async {
    final backend = _FakeConsoleBackend(terminal: true, ansi: true);
    final animation = InlineAnimation(terminal: backend.createPromptTerminal());
    await animation.spin(
      message: 'Loading',
      task: () async {
        await Future<void>.delayed(const Duration(milliseconds: 30));
        return 1;
      },
    );
    final raw = backend.raw.toString();
    // Cursor-to-column redraws + hide cursor, not plain status lines.
    expect(raw, contains('\x1b[1G'));
    expect(raw, contains('\x1b[?25l'));
    expect(raw, contains('Loading'));
  });

  test(
    'InlineAnimation progress homes the cursor before the done message',
    () async {
      final backend = _FakeConsoleBackend(terminal: true, ansi: true);
      final animation = InlineAnimation(
        terminal: backend.createPromptTerminal(),
      );
      await animation.progress(
        message: 'Downloading',
        doneMessage: '100% complete',
        task: (setProgress) async {
          setProgress(0.5);
          return 1;
        },
      );
      // Completion rewinds to the frame line and returns to column 1 before
      // writing, so the done message starts at the line start instead of
      // mid-line at the frame end.
      expect(backend.raw.toString(), contains('\x1b[1A\r100% complete'));
    },
  );

  test(
    'InlineAnimation falls back to plain lines through a plain facade',
    () async {
      final backend = _FakeConsoleBackend();
      final animation = InlineAnimation(
        terminal: backend.createPromptTerminal(),
      );
      await animation.spin(
        message: 'Loading',
        task: () async {
          await Future<void>.delayed(const Duration(milliseconds: 30));
          return 1;
        },
      );
      final raw = backend.raw.toString();
      expect(raw, isNot(contains('\x1b[1G')));
      expect(raw, contains('Loading'));
    },
  );

  test(
    'base ConsoleBackend defaults are no-op writers and EOF reads',
    () async {
      const backend = ConsoleBackend();
      expect(backend.inputIsTerminal, isFalse);
      expect(backend.readLine(), isNull);
      expect(backend.readSecretLine(), isNull);
      expect(await backend.notify('title'), isFalse);
      backend.writeLine('dropped');
      backend.writeErrorLine('dropped');
      backend.writeRaw('dropped');
      backend.writeErrorRaw('dropped');

      final terminal = backend.createPromptTerminal();
      expect(terminal.isTerminal, isFalse);
      expect(terminal.supportsAnsi, isFalse);
      expect(terminal.readByte(), -1);
      expect(terminal.readLine(), isNull);
    },
  );

  test('Console.secret plain path reads the backend secret seam', () async {
    final previous = ConsoleDefaults.backend;
    final backend = _SecretConsoleBackend();
    ConsoleDefaults.backend = backend;
    addTearDown(() => ConsoleDefaults.backend = previous);

    final console = Console(
      renderer: StringRenderer(colorProfile: ColorProfile.ascii),
    );
    expect(await console.secret('Password:'), 'masked-secret');
    expect(backend.errorLines, contains('Password:'));
    expect(backend.readLineCalled, isFalse);
    console.dispose();
  });

  test('animated task redraws in place without staircasing', () async {
    final backend = _DriverPlaybackBackend();
    await ConsoleDefaults.runWithBackend(backend, () async {
      final console = Console();
      await console.task(
        'Processing files',
        run: () async {
          await Future<void>.delayed(const Duration(milliseconds: 300));
          return TaskResult.success;
        },
      );
    }, terminalWidth: 80);
    final raw = backend.raw.toString();
    // The program renderer rewinds to the frame line for every update.
    final redraws = '\x1b[1A\r'.allMatches(raw).length;
    expect(
      redraws,
      greaterThan(1),
      reason: 'expected spinner redraws in: $raw',
    );
    // After the pending-wrap redraws the terminal still shows a single task
    // row (final status), with no staircased spinner frames left behind.
    final nonEmpty = [
      for (final line in backend.driver.snapshot().lines)
        if (line.trim().isNotEmpty) line,
    ];
    expect(nonEmpty, hasLength(1), reason: '$nonEmpty');
    expect(nonEmpty.single, contains('DONE'));
  });

  test('prints during an animated task land on their own lines', () async {
    final backend = _DriverPlaybackBackend();
    await ConsoleDefaults.runWithBackend(backend, () async {
      final console = Console();
      await console.task(
        'Deploying application',
        run: () async {
          console.text('Step 1: Preparing');
          await Future<void>.delayed(const Duration(milliseconds: 300));
          console.text('Step 2: Deploying');
          await Future<void>.delayed(const Duration(milliseconds: 300));
          return TaskResult.success;
        },
      );
    }, terminalWidth: 80);
    final lines = backend.driver.snapshot().lines;
    // Each step note survives intact on its own row (not spliced into
    // the spinner frame line), above the task frame, and the task completes
    // with DONE.
    final step1 = lines.indexWhere((l) => l.trim() == 'Step 1: Preparing');
    final step2 = lines.indexWhere((l) => l.trim() == 'Step 2: Deploying');
    expect(step1, isNonNegative, reason: '$lines');
    expect(step2, greaterThan(step1), reason: '$lines');
    expect(lines.last, contains('Deploying application'));
    expect(lines.last, contains('DONE'));
    final done = lines.length - 1;
    expect(done, greaterThan(step2), reason: '$lines');
  });

  test('nested animated tasks keep both final lines intact', () async {
    final backend = _DriverPlaybackBackend();
    await ConsoleDefaults.runWithBackend(backend, () async {
      final console = Console();
      await console.task(
        'Outer job',
        run: () async {
          await Future<void>.delayed(const Duration(milliseconds: 60));
          await console.task(
            'Inner job',
            run: () async {
              await Future<void>.delayed(const Duration(milliseconds: 160));
              return TaskResult.success;
            },
          );
          await Future<void>.delayed(const Duration(milliseconds: 60));
          return TaskResult.success;
        },
      );
    }, terminalWidth: 80);
    _expectIntactTaskLines(backend, ['Outer job', 'Inner job']);
    final lines = _nonEmptyLines(backend);
    final inner = lines.indexWhere((l) => l.contains('Inner job'));
    final outer = lines.indexWhere((l) => l.contains('Outer job'));
    expect(inner, lessThan(outer), reason: '$lines');
  });

  test(
    'concurrent animated tasks keep both final lines intact in either order',
    () async {
      for (final (firstMs, secondMs) in [(200, 80), (80, 200)]) {
        final backend = _DriverPlaybackBackend();
        await ConsoleDefaults.runWithBackend(backend, () async {
          final console = Console();
          await Future.wait([
            console.task(
              'First job',
              run: () async {
                await Future<void>.delayed(Duration(milliseconds: firstMs));
                return TaskResult.success;
              },
            ),
            console.task(
              'Second job',
              run: () async {
                await Future<void>.delayed(Duration(milliseconds: secondMs));
                return TaskResult.success;
              },
            ),
          ]);
        }, terminalWidth: 80);
        _expectIntactTaskLines(backend, ['First job', 'Second job']);
      }
    },
  );

  test('triple-nested animated tasks keep all final lines intact', () async {
    final backend = _DriverPlaybackBackend();
    await ConsoleDefaults.runWithBackend(backend, () async {
      final console = Console();
      await console.task(
        'Outer job',
        run: () async {
          await Future<void>.delayed(const Duration(milliseconds: 40));
          await console.task(
            'Middle job',
            run: () async {
              await Future<void>.delayed(const Duration(milliseconds: 40));
              await console.task(
                'Inner job',
                run: () async {
                  await Future<void>.delayed(const Duration(milliseconds: 120));
                  return TaskResult.success;
                },
              );
              await Future<void>.delayed(const Duration(milliseconds: 40));
              return TaskResult.success;
            },
          );
          await Future<void>.delayed(const Duration(milliseconds: 40));
          return TaskResult.success;
        },
      );
    }, terminalWidth: 80);
    _expectIntactTaskLines(backend, ['Outer job', 'Middle job', 'Inner job']);
    final lines = _nonEmptyLines(backend);
    final outer = lines.indexWhere((l) => l.contains('Outer job'));
    final middle = lines.indexWhere((l) => l.contains('Middle job'));
    final inner = lines.indexWhere((l) => l.contains('Inner job'));
    expect(inner, lessThan(middle), reason: '$lines');
    expect(middle, lessThan(outer), reason: '$lines');
  });

  test('progressIterate homes the done message at line start', () {
    final backend = _DriverPlaybackBackend();
    InlineAnimation(terminal: backend.createPromptTerminal())
        .progressIterate(
          [1, 2, 3],
          message: 'Downloading',
          doneMessage: '✓ All done',
        )
        .toList();
    final lines = _nonEmptyLines(backend);
    expect(lines, hasLength(1), reason: '$lines');
    expect(lines.single, '✓ All done');
  });

  test('Console.progressIterate leaves the final bar on one row', () async {
    final backend = _DriverPlaybackBackend();
    await ConsoleDefaults.runWithBackend(backend, () async {
      Console().progressIterate([1, 2, 3]).toList();
    }, terminalWidth: 80);
    final lines = _nonEmptyLines(backend);
    expect(lines, hasLength(1), reason: '$lines');
    expect(lines.single, contains('3/3'));
    expect(lines.single, contains('100%'));
  });

  test('ambient ConsoleDefaults width sizes new consoles', () {
    final backend = _FakeConsoleBackend();
    ConsoleDefaults.runWithBackend(backend, () {
      expect(Console().terminalWidth, 42);
      // An explicit width still wins over the ambient one.
      expect(Console(terminalWidth: 7).terminalWidth, 7);
    }, terminalWidth: 42);
    expect(ConsoleDefaults.terminalWidth, isNull);
  });
}
