import 'dart:convert';

import 'package:artisanal/style.dart' as style;
import 'package:artisanal/artisanal.dart';
import 'package:test/test.dart';
import 'package:ultraviolet/terminal.dart' show TerminalScreenDriver;

/// Playback-style backend that interprets output through a real screen
/// driver, so animated-task interleavings (prints during a spinner)
/// surface exactly as they do on a terminal.
final class _DriverPlaybackBackend extends ConsoleBackend {
  final TerminalScreenDriver driver = TerminalScreenDriver(columns: 80, rows: 50);

  @override
  bool get supportsAnsi => true;

  @override
  bool get inputIsTerminal => true;

  void _ingest(String text) {
    final normalized = text.contains('\n') ? text.replaceAll('\n', '\r\n') : text;
    driver.feed(utf8.encode(normalized));
  }

  @override
  void writeLine(String line) => _ingest('$line\n');

  @override
  void writeErrorLine(String line) => _ingest('$line\n');

  @override
  void writeRaw(String text) => _ingest(text);

  @override
  void writeErrorRaw(String text) => _ingest(text);

  @override
  String? readLine() => null;
}

final class _SecretConsoleBackend extends ConsoleBackend {
  _SecretConsoleBackend();

  final List<String> lines = <String>[];
  bool readLineCalled = false;

  @override
  void writeLine(String line) => lines.add(line);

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
      // Completion clears at column 1 (CSI 1G + CSI 2K), so the done message
      // starts at the line start instead of mid-line at the frame end.
      expect(backend.raw.toString(), contains('\x1b[1G\x1b[2K100% complete'));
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
    expect(backend.lines, contains('Password:'));
    expect(backend.readLineCalled, isFalse);
    console.dispose();
  });

  test('animated task homes the cursor before every erase/redraw', () async {
    final backend = _FakeConsoleBackend(terminal: true, ansi: true);
    await ConsoleDefaults.runWithBackend(backend, () async {
      final console = Console();
      await console.task(
        'Processing files',
        run: () async {
          await Future<void>.delayed(const Duration(milliseconds: 300));
          return TaskResult.success;
        },
      );
    });
    final raw = backend.raw.toString();
    final erases = '\x1b[2K'.allMatches(raw).length;
    final homedErases = '\x1b[1G\x1b[2K'.allMatches(raw).length;
    expect(erases, greaterThan(1), reason: 'expected spinner redraws in: $raw');
    // A full-width frame leaves the cursor in pending-wrap at the line
    // end; erasing without homing first staircases every redraw.
    expect(homedErases, erases, reason: 'every erase must be preceded by a home: $raw');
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
    // the spinner frame line), and the task completes with DONE.
    expect(lines.any((l) => l.trim() == 'Step 1: Preparing'), isTrue, reason: '$lines');
    expect(lines.any((l) => l.trim() == 'Step 2: Deploying'), isTrue, reason: '$lines');
    expect(lines.last, contains('DONE'));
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
