import 'dart:convert';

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
    const reply =
        '\x1b]7501;?:states=idle,working,done,blocked,error:'
        'kinds=permission,question,auth\x1b\\';

    terminal.writeText('\x1b]7501;?\x1b\\');
    expect(terminal.takePendingResponses(), reply);
    expect(terminal.takePendingResponses(), isEmpty);

    terminal.writeText('\x1b]7501');
    terminal.writeText(';?\x1b\\');
    expect(terminal.takePendingResponses(), reply);

    terminal.writeText('\x1b]7501;?\x07');
    expect(terminal.takePendingResponses(), reply);

    terminal.writeText('\x1b]7501;state=working\x1b\\');
    expect(terminal.takePendingResponses(), isEmpty);
    expect(terminal.programStatus.root!.state, ProgramStatusState.working);
  });

  test('tracks root and child hierarchy with inheritance and clear', () {
    final terminal = VirtualTerminal();
    terminal.writeText('\x1b]7501;state=working:app=deploy\x1b\\');
    terminal.writeText('\x1b]7501;state=done:id=api\x1b\\');
    terminal.writeText(
      '\x1b]7501;state=blocked:id=api/db:kind=permission:progress=40\x1b\\',
    );

    expect(terminal.programStatus.root!.state, ProgramStatusState.working);
    expect(
      terminal.programStatus.recordFor('api')!.state,
      ProgramStatusState.done,
    );
    expect(terminal.programStatus.recordFor('api')!.effectiveApp, 'deploy');
    final grandchild = terminal.programStatus.recordFor('api/db')!;
    expect(grandchild.state, ProgramStatusState.blocked);
    expect(grandchild.kind, ProgramStatusKind.permission);
    expect(grandchild.progress, 40);
    expect(grandchild.effectiveApp, 'deploy');
    expect(terminal.programStatus.records.map((record) => record.id), [
      null,
      'api',
      'api/db',
    ]);

    terminal.writeText(ProgramStatus.clear(id: 'api').toOsc());
    expect(terminal.programStatus.recordFor('api'), isNull);
    expect(terminal.programStatus.recordFor('api/db'), isNull);
    expect(terminal.programStatus.root, isNotNull);

    terminal.writeText(ProgramStatus.clear().toOsc());
    expect(terminal.programStatus.isEmpty, isTrue);
  });

  test('skips non-7501 OSC sequences without records or replies', () {
    final terminal = VirtualTerminal(width: 10, height: 1);

    terminal.writeText('a\x1b]0;title\x07b\x1b]52;c;?\x07c');

    expect(terminal.render(), startsWith('abc'));
    expect(terminal.programStatus.isEmpty, isTrue);
    expect(terminal.takePendingResponses(), isEmpty);
  });

  test('parses OSC 7501 split across write byte chunks', () {
    final terminal = VirtualTerminal();

    terminal.write(utf8.encode('\x1b]7501;state=working:id=bu'));
    terminal.write(utf8.encode('ild\x1b'));
    expect(terminal.programStatus.recordFor('build'), isNull);

    terminal.write(utf8.encode('\\'));
    expect(
      terminal.programStatus.recordFor('build')?.state,
      ProgramStatusState.working,
    );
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

    terminal.writeText('\x1b]133;D;0\x07');
    expect(terminal.programStatus.root, isNotNull);
    expect(terminal.programStatus.recordFor('blocked-job'), isNotNull);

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

  test('maps OSC 9;4 into root and suppresses after real reports', () {
    final terminal = VirtualTerminal();

    terminal.writeText('\x1b]9;4;4;40\x07');
    expect(terminal.programStatus.root!.state, ProgramStatusState.working);
    expect(terminal.programStatus.root!.progress, 40);

    terminal.writeText('\x1b]9;4;0\x07');
    expect(terminal.programStatus.isEmpty, isTrue);

    terminal.writeText('\x1b]9;4;2\x07');
    expect(terminal.programStatus.root!.state, ProgramStatusState.error);

    terminal.writeText('\x1b]7501;state=blocked:kind=permission\x1b\\');
    terminal.writeText('\x1b]9;4;4;80\x07');
    expect(terminal.programStatus.root!.state, ProgramStatusState.blocked);
    expect(terminal.programStatus.root!.progress, isNull);

    terminal.writeText('\x1bc');
    terminal.writeText('\x1b]9;4;4;15\x07');
    expect(terminal.programStatus.root!.state, ProgramStatusState.working);
    expect(terminal.programStatus.root!.progress, 15);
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
    expect(
      terminal.programStatus.recordFor('done-job')?.state,
      ProgramStatusState.done,
    );

    terminal.writeText('\x1bc'); // RIS full reset
    expect(terminal.programStatus.isEmpty, isTrue);
    expect(terminal.programStatus.records, isEmpty);
  });
}
