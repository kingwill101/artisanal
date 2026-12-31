import 'package:artisanal/src/io/console_context.dart';
import 'package:artisanal/src/terminal/terminal.dart';
import 'package:test/test.dart';

final class _NonTtyTerminal extends StringTerminal {
  _NonTtyTerminal({super.ansiSupport});

  @override
  bool get isTerminal => false;
}

void main() {
  group('supportsInteractiveConsole', () {
    test('requires both interactivity and ANSI support', () {
      expect(
        supportsInteractiveConsole(
          true,
          () => StringTerminal(ansiSupport: true),
        ),
        isTrue,
      );
      expect(
        supportsInteractiveConsole(
          true,
          () => StringTerminal(ansiSupport: false),
        ),
        isFalse,
      );
      expect(
        supportsInteractiveConsole(
          false,
          () => StringTerminal(ansiSupport: true),
        ),
        isFalse,
      );
    });

    test('requires a terminal, not only ANSI support', () {
      expect(
        supportsInteractiveConsole(
          true,
          () => _NonTtyTerminal(ansiSupport: true),
        ),
        isFalse,
      );
    });

    test('does not resolve a terminal for a non-interactive console', () {
      var resolved = false;

      final supported = supportsInteractiveConsole(false, () {
        resolved = true;
        return StringTerminal();
      });

      expect(supported, isFalse);
      expect(resolved, isFalse);
    });
  });

  group('supportsInteractivePrompts', () {
    test('requires terminal input and output capabilities', () {
      expect(
        supportsInteractivePrompts(
          true,
          () => StringTerminal(ansiSupport: true),
          inputIsTerminal: true,
        ),
        isTrue,
      );
      expect(
        supportsInteractivePrompts(
          true,
          () => StringTerminal(ansiSupport: true),
          inputIsTerminal: false,
        ),
        isFalse,
      );
      expect(
        supportsInteractivePrompts(
          true,
          () => StringTerminal(ansiSupport: false),
          inputIsTerminal: true,
        ),
        isFalse,
      );
      expect(
        supportsInteractivePrompts(
          false,
          () => StringTerminal(ansiSupport: true),
          inputIsTerminal: true,
        ),
        isFalse,
      );
    });

    test('does not resolve a terminal when input is not a terminal', () {
      var resolved = false;

      final supported = supportsInteractivePrompts(true, () {
        resolved = true;
        return StringTerminal();
      }, inputIsTerminal: false);

      expect(supported, isFalse);
      expect(resolved, isFalse);
    });
  });
}
