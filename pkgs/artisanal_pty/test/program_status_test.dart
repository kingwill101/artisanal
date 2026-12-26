import 'package:artisanal/terminal.dart';
import 'package:artisanal_pty/artisanal_pty.dart';
import 'package:test/test.dart';

void main() {
  test('emitted reports populate VirtualTerminal.programStatus', () {
    final terminal = VirtualTerminal(width: 20, height: 2);
    final status = ProgramStatus(
      state: ProgramStatusState.blocked,
      id: 'eu-west',
      kind: ProgramStatusKind.permission,
      progress: 75,
      app: 'deploy',
      title: 'EU West',
      msg: 'Approve deploy?',
    );

    terminal.writeText('hello');
    terminal.writeText(status.toOsc());

    final record = terminal.programStatus.recordFor('eu-west')!;
    expect(record.id, 'eu-west');
    expect(record.state, ProgramStatusState.blocked);
    expect(record.kind, ProgramStatusKind.permission);
    expect(record.progress, 75);
    expect(record.app, 'deploy');
    expect(record.effectiveApp, 'deploy');
    expect(record.title, 'EU West');
    expect(record.msg, 'Approve deploy?');
    expect(terminal.render(), startsWith('hello'));

    terminal.writeText(ProgramStatus.clear(id: 'eu-west').toOsc());
    expect(terminal.programStatus.recordFor('eu-west'), isNull);
  });

  test('answers OSC 7501 feature queries and ignores reports', () {
    final terminal = VirtualTerminal();

    terminal.writeText('\x1b]7501;?\x1b\\');
    expect(terminal.takePendingResponses(), ProgramStatusSupport.all.toOsc());
    expect(terminal.takePendingResponses(), isEmpty);

    terminal.writeText('\x1b]7501;?\x07');
    expect(terminal.takePendingResponses(), ProgramStatusSupport.all.toOsc());

    terminal.writeText('\x1b]7501;state=working\x1b\\');
    expect(terminal.takePendingResponses(), isEmpty);
    expect(terminal.programStatus.root!.state, ProgramStatusState.working);
  });

  test('handles OSC 7501 sequences split across writes', () {
    final terminal = VirtualTerminal();

    terminal.writeText('\x1b]7501;state=working\x1b');
    expect(terminal.programStatus.isEmpty, isTrue);

    terminal.writeText('\\');
    expect(terminal.programStatus.root!.state, ProgramStatusState.working);
  });

  test('drops transient records on OSC 133 A and process exit', () {
    final terminal = VirtualTerminal();
    terminal.writeText('\x1b]7501;state=working:app=deploy\x1b\\');
    terminal.writeText(
      '\x1b]7501;state=blocked:id=blocked-job:kind=question\x1b\\',
    );
    terminal.writeText('\x1b]7501;state=idle:id=idle-job\x1b\\');
    terminal.writeText('\x1b]7501;state=done:id=done-job\x1b\\');
    terminal.writeText('\x1b]7501;state=error:id=error-job\x1b\\');

    terminal.writeText('\x1b]133;A\x1b\\');

    expect(terminal.programStatus.root, isNull);
    expect(terminal.programStatus.recordFor('blocked-job'), isNull);
    expect(terminal.programStatus.recordFor('idle-job'), isNotNull);
    expect(terminal.programStatus.recordFor('done-job'), isNotNull);
    expect(terminal.programStatus.recordFor('error-job'), isNotNull);

    terminal.writeText('\x1b]7501;state=working:id=exit-job\x1b\\');
    terminal.dropTransientProgramStatuses();
    expect(terminal.programStatus.recordFor('exit-job'), isNull);
    expect(terminal.programStatus.recordFor('done-job'), isNotNull);
  });

  test('RIS clears records; DECSTR and screen changes retain them', () {
    final terminal = VirtualTerminal();
    terminal.writeText('\x1b]7501;state=working:app=deploy\x1b\\');
    terminal.writeText('\x1b]7501;state=done:id=done-job\x1b\\');

    terminal.writeText('\x1b[!p'); // DECSTR soft reset
    expect(terminal.programStatus.length, 2);

    terminal.writeText('\x1b[?1049h');
    expect(terminal.programStatus.length, 2);
    terminal.writeText('\x1b[?1049l');
    expect(terminal.programStatus.length, 2);

    terminal.writeText('\x1b[2J');
    expect(terminal.programStatus.length, 2);

    terminal.writeText('\x1bc'); // RIS full reset
    expect(terminal.programStatus.isEmpty, isTrue);
    expect(terminal.programStatus.records, isEmpty);
  });
}
