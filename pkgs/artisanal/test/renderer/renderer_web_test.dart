import 'package:artisanal/artisanal.dart';
import 'package:artisanal/src/renderer/renderer_default_stub.dart' as web_default;
import 'package:artisanal/src/renderer/renderer_stub.dart' as web_renderer;
import 'package:test/test.dart';

final class _RawCaptureBackend extends ConsoleBackend {
  final StringBuffer raw = StringBuffer();
  final List<String> lines = <String>[];
  final List<String> errorLines = <String>[];

  @override
  void writeRaw(String text) => raw.write(text);

  @override
  void writeLine(String line) => lines.add(line);

  @override
  void writeErrorLine(String line) => errorLines.add(line);
}

void main() {
  group('TerminalRenderer (web backend routing)', () {
    test('forwards raw writes through the installed ConsoleDefaults.backend', () {
      final previous = ConsoleDefaults.backend;
      final backend = _RawCaptureBackend();
      ConsoleDefaults.backend = backend;
      addTearDown(() => ConsoleDefaults.backend = previous);

      final renderer = web_renderer.TerminalRenderer(
        forceProfile: ColorProfile.ansi256,
      );
      expect(renderer.colorProfile, ColorProfile.ansi256);
      expect(renderer.output, isNull);

      renderer.write('Hello');
      renderer.writeln(' world');
      renderer.writeln();

      expect(backend.raw.toString(), 'Hello world\n\n');
      expect(backend.lines, isEmpty);
    });

    test('routes each write through the backend active at write time', () {
      final previous = ConsoleDefaults.backend;
      final first = _RawCaptureBackend();
      final second = _RawCaptureBackend();
      ConsoleDefaults.backend = first;
      addTearDown(() => ConsoleDefaults.backend = previous);

      final renderer = web_renderer.TerminalRenderer(
        forceProfile: ColorProfile.trueColor,
      );
      renderer.writeln('one');
      ConsoleDefaults.backend = second;
      renderer.writeln('two');

      expect(first.raw.toString(), 'one\n');
      expect(second.raw.toString(), 'two\n');
    });

    test('auto-detection reports ascii and strips ANSI on a non-TTY target', () {
      final previous = ConsoleDefaults.backend;
      final backend = _RawCaptureBackend();
      ConsoleDefaults.backend = backend;
      addTearDown(() => ConsoleDefaults.backend = previous);

      final renderer = web_renderer.TerminalRenderer();
      expect(renderer.colorProfile, ColorProfile.ascii);
      expect(renderer.hasDarkBackground, isTrue);

      renderer.writeln('\x1b[31mred\x1b[0m');
      expect(backend.raw.toString(), 'red\n');
    });

    test('forceNoAnsi and forced options are honored on web', () {
      final previous = ConsoleDefaults.backend;
      final backend = _RawCaptureBackend();
      ConsoleDefaults.backend = backend;
      addTearDown(() => ConsoleDefaults.backend = previous);

      final renderer = web_renderer.TerminalRenderer(
        forceProfile: ColorProfile.trueColor,
        forceDarkBackground: false,
        forceNoAnsi: true,
      );
      expect(renderer.colorProfile, ColorProfile.trueColor);
      expect(renderer.hasDarkBackground, isFalse);

      renderer.writeln('\x1b[1mbold\x1b[0m');
      expect(backend.raw.toString(), 'bold\n');

      renderer.colorProfile = ColorProfile.ansi;
      expect(renderer.colorProfile, ColorProfile.ansi);
      renderer.hasDarkBackground = true;
      expect(renderer.hasDarkBackground, isTrue);
      expect(renderer.toString(), contains('TerminalRenderer'));
    });

    test('web defaultRenderer is a web TerminalRenderer', () {
      final previous = ConsoleDefaults.backend;
      ConsoleDefaults.backend = _RawCaptureBackend();
      addTearDown(() => ConsoleDefaults.backend = previous);

      expect(
        web_default.createDefaultRenderer(),
        isA<web_renderer.TerminalRenderer>(),
      );
    });
  });
}
