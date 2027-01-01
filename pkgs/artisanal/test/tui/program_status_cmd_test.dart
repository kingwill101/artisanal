import 'package:artisanal/src/tui/cmd.dart' show WriteRawMsg;
import 'package:artisanal/tui.dart';
import 'package:test/test.dart';

void main() {
  group('ProgramStatus Cmd integration', () {
    test('ProgramStatusChangeCmd writes encoded OSC 7501', () async {
      final status = ProgramStatus(
        state: ProgramStatusState.working,
        id: 'us-east',
        progress: 40,
      );
      final command = ProgramStatusChangeCmd(status);

      final msg = await command.execute();

      expect(msg, isA<WriteRawMsg>());
      expect((msg as WriteRawMsg).data, status.toOsc());
      expect(command, isA<Cmd>());
    });

    test('Cmd.programStatusChange delegates to the command', () async {
      final status = ProgramStatus(
        state: ProgramStatusState.done,
        app: 'brew',
        msg: 'Upgraded 12 packages',
      );

      final msg = await Cmd.programStatusChange(status).execute();

      expect((msg as WriteRawMsg).data, status.toOsc());
    });

    test('ClearProgramStatusCmd writes clear reports', () async {
      final rootMsg = await ClearProgramStatusCmd().execute();
      final scopedMsg = await Cmd.clearProgramStatus(id: 'us-east').execute();

      expect((rootMsg as WriteRawMsg).data, '\x1b]7501;state=clear\x1b\\');
      expect(
        (scopedMsg as WriteRawMsg).data,
        '\x1b]7501;state=clear:id=us-east\x1b\\',
      );
      expect(() => ClearProgramStatusCmd(id: 'bad/id!'), throwsArgumentError);
    });

    test('Cmd.requestProgramStatusSupport writes the query sequence', () async {
      final msg = await Cmd.requestProgramStatusSupport().execute();

      expect(msg, isA<WriteRawMsg>());
      expect((msg as WriteRawMsg).data, ProgramStatusSupport.query);
    });

    test('Program emits status reports through the terminal writer', () async {
      final status = ProgramStatus(
        state: ProgramStatusState.working,
        app: 'deploy',
      );
      final terminal = StringTerminal();
      final program = Program(
        _InitStatusModel(() => Cmd.programStatusChange(status)),
        legacyOptions: const ProgramOptions(altScreen: false),
        terminal: terminal,
      );

      await program.run();

      expect(terminal.output, contains(status.toOsc()));
      expect(terminal.operations, contains('write: ${status.toOsc()}'));
    });
  });
}

final class _InitStatusModel implements Model {
  _InitStatusModel(this._init);

  final Cmd Function() _init;

  @override
  Cmd? init() => Cmd.batch([
    _init(),
    Cmd.tick(const Duration(milliseconds: 10), (_) => const QuitMsg()),
  ]);

  @override
  (Model, Cmd?) update(Msg msg) => (this, null);

  @override
  String view() => 'status';
}
