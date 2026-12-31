import 'package:artisanal/args.dart';
import 'package:artisanal/artisanal.dart' show ConsoleBackend, ConsoleDefaults;
import 'package:artisanal/src/runner/runner_platform_web.dart' as web_platform;
import 'package:artisanal/src/runner/shell_completion_web.dart' as web_completion;
import 'package:test/test.dart';

final class _FakeBackend extends ConsoleBackend {
  final List<String> lines = <String>[];
  final List<String> errorLines = <String>[];
  final StringBuffer raw = StringBuffer();
  final StringBuffer errorRaw = StringBuffer();
  final List<String?> answers = <String?>[];
  int _answerIndex = 0;

  @override
  void writeLine(String line) => lines.add(line);

  @override
  void writeErrorLine(String line) => errorLines.add(line);

  @override
  void writeRaw(String text) => raw.write(text);

  @override
  void writeErrorRaw(String text) => errorRaw.write(text);

  @override
  String? readLine() =>
      _answerIndex < answers.length ? answers[_answerIndex++] : null;
}

class _EchoCommand extends Command<void> {
  @override
  String get name => 'echo';

  @override
  String get description => 'Print through the command console.';

  @override
  void run() {
    io.writeln('via io');
  }
}

class _StandaloneCommand extends Command<void> {
  @override
  String get name => 'standalone';

  @override
  String get description => 'Standalone command.';

  @override
  void run() {}
}

void main() {
  group('CommandRunner backend seam', () {
    test('default output routes through the installed backend', () async {
      final previous = ConsoleDefaults.backend;
      final backend = _FakeBackend();
      ConsoleDefaults.backend = backend;
      addTearDown(() => ConsoleDefaults.backend = previous);

      final runner = CommandRunner<void>(
        'mycli',
        'My CLI',
        ansi: false,
        setExitCode: (_) {},
      )..addCommand(_EchoCommand());

      await runner.run(<String>[]);

      expect(backend.lines.join('\n'), contains('My CLI'));
      expect(backend.lines.join('\n'), contains('Usage:'));
      expect(backend.lines.join('\n'), contains('echo'));
    });

    test('command io writes through the runner backend', () async {
      final previous = ConsoleDefaults.backend;
      final backend = _FakeBackend();
      ConsoleDefaults.backend = backend;
      addTearDown(() => ConsoleDefaults.backend = previous);

      final runner = CommandRunner<void>(
        'mycli',
        'My CLI',
        ansi: false,
        setExitCode: (_) {},
      )..addCommand(_EchoCommand());

      await runner.run(<String>['echo']);

      expect(backend.lines.join('\n'), contains('via io'));
    });

    test('explicit callbacks bypass the installed backend', () async {
      final previous = ConsoleDefaults.backend;
      final backend = _FakeBackend();
      ConsoleDefaults.backend = backend;
      addTearDown(() => ConsoleDefaults.backend = previous);

      final out = <String>[];
      final runner = CommandRunner<void>(
        'mycli',
        'My CLI',
        ansi: false,
        out: out.add,
        err: out.add,
        setExitCode: (_) {},
      )..addCommand(_EchoCommand());

      await runner.run(<String>['echo']);

      expect(out.join('\n'), contains('via io'));
      expect(backend.lines, isEmpty);
    });

    test('runner readLine defaults to the installed backend', () async {
      final previous = ConsoleDefaults.backend;
      final backend = _FakeBackend()..answers.addAll(<String?>['Ada', null]);
      ConsoleDefaults.backend = backend;
      addTearDown(() => ConsoleDefaults.backend = previous);

      final readLines = <String?>[];
      final runner = CommandRunner<void>(
        'mycli',
        'My CLI',
        ansi: false,
        setExitCode: (_) {},
        out: (_) {},
        err: (_) {},
      );
      runner.addCommand(_ReadCommand(readLines));

      await runner.run(<String>['read']);

      expect(readLines, <String?>['Ada']);
    });

    test('standalone Command fallbacks route through the backend', () {
      final previous = ConsoleDefaults.backend;
      final backend = _FakeBackend();
      ConsoleDefaults.backend = backend;
      addTearDown(() => ConsoleDefaults.backend = previous);

      final command = _StandaloneCommand();
      command.io.writeln('standalone io');
      command.writeOut('raw out');
      command.writeErr('raw err');

      expect(backend.lines, contains('standalone io'));
      expect(backend.lines, contains('raw out'));
      expect(backend.errorLines, contains('raw err'));
    });

    test('web platform helpers provide deterministic fallbacks', () {
      expect(web_platform.detectExecutableName(), 'artisanal');
      expect(web_platform.stdoutSupportsAnsiEscapes, isFalse);
      expect(web_platform.stdoutTerminalColumns, isNull);
      web_platform.setProcessExitCode(7);
    });

    test('web shell completion is a no-op/ineligible', () {
      final completer = web_completion.ShellCompleter(ArgParser());
      expect(
        () => completer.complete(<String>[], '', 0),
        throwsA(isA<UnsupportedError>()),
      );
      expect(
        () => web_completion.ShellCompleter.generate('mycli'),
        throwsA(isA<UnsupportedError>()),
      );
      web_completion.tryShellCompletion(<String>['completion'], (_, _, _) => <String>[]);
    });
  });
}

class _ReadCommand extends Command<void> {
  _ReadCommand(this.readLines);

  final List<String?> readLines;

  @override
  String get name => 'read';

  @override
  String get description => 'Read a line.';

  @override
  void run() {
    readLines.add(io.readConsoleLine());
  }
}
