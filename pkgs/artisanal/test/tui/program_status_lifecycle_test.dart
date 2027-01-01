import 'dart:async';

import 'package:artisanal/tui.dart';
import 'package:test/test.dart';

final class _QuitModel extends Model {
  @override
  Cmd? init() => Cmd.quit();

  @override
  (Model, Cmd?) update(Msg msg) => (this, null);

  @override
  String view() => 'auto program status';
}

final class _ThrowingModel extends Model {
  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) => throw StateError('boom');

  @override
  String view() => 'failing program';
}

ProgramOptions _lifecycleOptions({
  bool autoProgramStatus = true,
  String? app,
  bool catchPanics = true,
  Future<void>? cancelSignal,
}) => ProgramOptions(
  altScreen: false,
  hideCursor: false,
  disableRenderer: true,
  frameTick: false,
  signalHandlers: false,
  shutdownSharedStdinOnExit: false,
  autoProgramStatus: autoProgramStatus,
  programStatusApp: app,
  catchPanics: catchPanics,
  cancelSignal: cancelSignal,
);

void main() {
  group('Program auto program status', () {
    test('options builders configure and clear automatic reporting', () {
      const defaults = ProgramOptions();
      expect(defaults.autoProgramStatus, isFalse);
      expect(defaults.programStatusApp, isNull);

      final enabled = defaults.withAutoProgramStatus(app: 'demo');
      expect(enabled.autoProgramStatus, isTrue);
      expect(enabled.programStatusApp, 'demo');
      expect(enabled.copyWith(fps: 30).programStatusApp, 'demo');

      final disabled = enabled.withoutAutoProgramStatus();
      expect(disabled.autoProgramStatus, isFalse);
      expect(disabled.programStatusApp, isNull);

      final clearedApp = enabled.withAutoProgramStatus();
      expect(clearedApp.autoProgramStatus, isTrue);
      expect(clearedApp.programStatusApp, isNull);
    });

    test('normal exit reports done with the configured app', () async {
      final terminal = StringTerminal();
      final program = Program(
        _QuitModel(),
        legacyOptions: _lifecycleOptions(app: 'demo'),
        terminal: terminal,
      );

      await program.run();

      expect(
        terminal.output,
        contains(
          ProgramStatus(state: ProgramStatusState.done, app: 'demo').toOsc(),
        ),
      );
      expect(
        terminal.output,
        isNot(
          contains(
            ProgramStatus(state: ProgramStatusState.error, app: 'demo').toOsc(),
          ),
        ),
      );
    });

    test('caught failure reports error', () async {
      final terminal = StringTerminal();
      final program = Program(
        _ThrowingModel(),
        legacyOptions: _lifecycleOptions(app: 'demo'),
        terminal: terminal,
      );

      await program.run();

      expect(
        terminal.output,
        contains(
          ProgramStatus(state: ProgramStatusState.error, app: 'demo').toOsc(),
        ),
      );
    });

    test('uncaught failure still reports error before rethrowing', () async {
      final terminal = StringTerminal();
      final program = Program(
        _ThrowingModel(),
        legacyOptions: _lifecycleOptions(app: 'demo', catchPanics: false),
        terminal: terminal,
      );

      await expectLater(program.run(), throwsA(isA<StateError>()));

      expect(
        terminal.output,
        contains(
          ProgramStatus(state: ProgramStatusState.error, app: 'demo').toOsc(),
        ),
      );
    });

    test('automatic reporting is off by default', () async {
      final terminal = StringTerminal();
      final program = Program(
        _QuitModel(),
        legacyOptions: _lifecycleOptions(autoProgramStatus: false),
        terminal: terminal,
      );

      await program.run();

      expect(terminal.output, isNot(contains('\x1b]7501;')));
    });

    test('invalid app falls back to a state-only report', () async {
      final terminal = StringTerminal();
      final program = Program(
        _QuitModel(),
        legacyOptions: _lifecycleOptions(app: 'bad app'),
        terminal: terminal,
      );

      await program.run();

      expect(
        terminal.output,
        contains(ProgramStatus(state: ProgramStatusState.done).toOsc()),
      );
    });
  });
}
