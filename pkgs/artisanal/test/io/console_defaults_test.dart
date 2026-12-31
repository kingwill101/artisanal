import 'package:artisanal/style.dart' as style;
import 'package:artisanal/artisanal.dart';
import 'package:test/test.dart';

final class _FakeConsoleBackend extends ConsoleBackend {
  _FakeConsoleBackend({this.terminal = false, this.answers = const []});

  final bool terminal;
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
    'base ConsoleBackend defaults are no-op writers and EOF reads',
    () async {
      const backend = ConsoleBackend();
      expect(backend.inputIsTerminal, isFalse);
      expect(backend.readLine(), isNull);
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
}
