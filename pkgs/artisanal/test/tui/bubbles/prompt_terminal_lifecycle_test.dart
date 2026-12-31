// VM-level verification for the terminal lifecycle used by browser-hosted
// snippet terminals: prompt Programs receive keys, capture output, and a
// single terminal instance can be reused across two prompts after the first
// Program's dispose pass.

import 'dart:async';

import 'package:artisanal/src/tui/bubbles/prompt.dart';
import 'package:artisanal/src/tui/bubbles/select.dart';
import 'package:artisanal/src/tui/bubbles/textinput.dart';
import 'package:artisanal/src/tui/program.dart';
import 'package:artisanal/src/tui/terminal.dart';
import 'package:artisanal/src/terminal/terminal_base.dart';
import 'package:test/test.dart';

final RegExp _ansi = RegExp(r'\x1b\[[0-9;?]*[ -/]*[@-~]');

const _options = ProgramOptions(
  altScreen: false,
  hideCursor: false,
  fps: 60,
  mouse: false,
  bracketedPaste: false,
  signalHandlers: false,
  sendInterrupt: false,
  useUltravioletRenderer: false,
  useUltravioletInputDecoder: false,
  shutdownSharedStdinOnExit: false,
);

final class _ReusableTerminal extends StringTerminal {
  int disposeCount = 0;

  @override
  void dispose() {
    disposeCount += 1;
    operations.add('dispose');
  }
}

Future<void> _waitFor(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 5),
}) async {
  final stopwatch = Stopwatch()..start();
  while (!condition()) {
    if (stopwatch.elapsed > timeout) {
      throw StateError('Timed out waiting for terminal output.');
    }
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

String _plain(String output) => output.replaceAll(_ansi, '');

void main() {
  group('prompt terminal lifecycle', () {
    test('receives keys, captures output, and survives reuse across prompts', () async {
      final terminal = _ReusableTerminal();

      final first = runTextInputPrompt(
        TextInputModel(prompt: 'Name: '),
        terminal,
        options: _options,
      );
      await _waitFor(() => _plain(terminal.output).contains('Name:'));
      terminal.simulateTyping('Ada');
      await _waitFor(() => _plain(terminal.output).contains('Ada'));
      terminal.simulateInput(const <int>[13]);
      expect(await first, 'Ada');
      expect(terminal.disposeCount, 1);
      terminal.writeln('Hello Ada');
      expect(_plain(terminal.output), contains('Hello Ada'));

      // Second prompt on the same widget: its Program disposes the terminal
      // again but the captured output continues to accumulate.
      final second = runSelectPrompt(
        SelectModel<String>(
          items: const <String>['alpha', 'beta'],
          title: 'Choose one',
        ),
        terminal,
        options: _options,
      );
      await _waitFor(() => _plain(terminal.output).contains('Choose one'));
      terminal.simulateInput(const <int>[0x1b, 0x5b, 0x42]); // ArrowDown
      await Future<void>.delayed(const Duration(milliseconds: 60));
      terminal.simulateInput(const <int>[13]);
      expect(await second, 'beta');
      expect(terminal.disposeCount, 2);
      expect(_plain(terminal.output), contains('Hello Ada'));
      expect(_plain(terminal.output), contains('beta'));
    });
  });
}
