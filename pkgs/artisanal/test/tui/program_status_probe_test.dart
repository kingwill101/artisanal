import 'dart:async';
import 'dart:convert';

import 'package:artisanal/terminal.dart';
import 'package:artisanal/tui.dart';
import 'package:test/test.dart';

final class _ProbeTerminal extends StringTerminal {
  _ProbeTerminal(this.onWrite);

  final void Function(String data, _ProbeTerminal terminal) onWrite;

  @override
  void write(String text) {
    super.write(text);
    onWrite(text, this);
  }
}

final class _TestModel extends Model {
  _TestModel(
    this.onUpdate, {
    this.quitAfter = const Duration(milliseconds: 300),
  });

  final void Function(Msg msg)? onUpdate;
  final Duration quitAfter;

  @override
  Cmd? init() => Cmd.tick(quitAfter, (_) => const QuitMsg());

  @override
  (Model, Cmd?) update(Msg msg) {
    onUpdate?.call(msg);
    return (this, null);
  }

  @override
  String view() => 'program status probe';
}

ProgramOptions _probeOptions({bool? startupProbes = true}) => ProgramOptions(
  altScreen: false,
  hideCursor: false,
  useUltravioletRenderer: true,
  useUltravioletInputDecoder: true,
  startupProbes: startupProbes,
  frameTick: false,
  signalHandlers: false,
  shutdownSharedStdinOnExit: false,
);

void main() {
  group('ProgramStatusProbe startup handshake', () {
    test('detects OSC 7501 support and caches the parsed result', () async {
      final terminal = _ProbeTerminal((data, terminal) {
        void reply(String value) {
          scheduleMicrotask(() {
            terminal.simulateInput(utf8.encode(value));
          });
        }

        switch (data) {
          case Ansi.requestBackgroundColor:
            reply('\x1b]11;rgb:1111/1111/1111\x07');
          case Ansi.requestSecondaryDeviceAttributes:
            reply('\x1b[>1;2;3c');
          case Ansi.requestKittyKeyboard:
            reply('\x1b[?2u');
          case ProgramStatusSupport.query:
            reply(ProgramStatusSupport.all.toOsc());
        }
      });
      ProgramStatusSupportMsg? received;
      final model = _TestModel((msg) {
        if (msg is ProgramStatusSupportMsg) {
          received = msg;
        }
      });

      final program = Program(
        model,
        legacyOptions: _probeOptions(),
        terminal: terminal,
      );
      await program.run();

      expect(terminal.output, contains(ProgramStatusSupport.query));
      expect(terminal.output, contains(Ansi.requestPrimaryDeviceAttributes));
      expect(program.programStatusSupport, isNotNull);
      expect(
        program.programStatusSupport!.supportsState(ProgramStatusState.blocked),
        isTrue,
      );
      expect(received, isNotNull);
      expect(received!.support.supportsKind(ProgramStatusKind.auth), isTrue);
    });

    test('treats DA1-before-feature-reply as unsupported', () async {
      final terminal = _ProbeTerminal((data, terminal) {
        void reply(String value) {
          scheduleMicrotask(() {
            terminal.simulateInput(utf8.encode(value));
          });
        }

        switch (data) {
          case Ansi.requestBackgroundColor:
            reply('\x1b]11;rgb:1111/1111/1111\x07');
          case Ansi.requestSecondaryDeviceAttributes:
            reply('\x1b[>1;2;3c');
          case Ansi.requestKittyKeyboard:
            reply('\x1b[?2u');
          case Ansi.requestPrimaryDeviceAttributes:
            reply('\x1b[?1;2c');
        }
      });
      ProgramStatusSupportMsg? received;
      final model = _TestModel((msg) {
        if (msg is ProgramStatusSupportMsg) received = msg;
      });

      final program = Program(
        model,
        legacyOptions: _probeOptions(),
        terminal: terminal,
      );
      await program.run();

      expect(terminal.output, contains(ProgramStatusSupport.query));
      expect(terminal.output, contains(Ansi.requestPrimaryDeviceAttributes));
      expect(program.programStatusSupport, isNull);
      expect(received, isNull);
    });

    test('is inert when startup probes are disabled', () async {
      final terminal = _ProbeTerminal((data, terminal) {
        if (data == ProgramStatusSupport.query) {
          scheduleMicrotask(() {
            terminal.simulateInput(
              utf8.encode(ProgramStatusSupport.all.toOsc()),
            );
          });
        }
      });

      final program = Program(
        _TestModel(null, quitAfter: const Duration(milliseconds: 20)),
        legacyOptions: _probeOptions(startupProbes: false),
        terminal: terminal,
      );
      await program.run();

      expect(terminal.output, isNot(contains(ProgramStatusSupport.query)));
      expect(
        terminal.output,
        isNot(contains(Ansi.requestPrimaryDeviceAttributes)),
      );
      expect(program.programStatusSupport, isNull);
    });

    test('is inert on non-terminal backends', () async {
      final writes = <String>[];
      final backend = EmbeddedTerminalBackend(
        output: writes.add,
        isTerminal: false,
      );

      final program = Program(
        _TestModel(null, quitAfter: const Duration(milliseconds: 20)),
        legacyOptions: _probeOptions(),
        terminal: BackendTerminal(backend),
      );
      await program.run();

      final output = writes.join();
      expect(output, isNot(contains(ProgramStatusSupport.query)));
      expect(output, isNot(contains(Ansi.requestPrimaryDeviceAttributes)));
      expect(program.programStatusSupport, isNull);
    });
  });
}
