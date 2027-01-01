#!/usr/bin/env dart

import 'dart:async';
import 'dart:io';

import 'package:artisanal/artisanal.dart';
import 'package:artisanal/tui.dart';

const _app = 'program-status-demo';

const _knownConsumers =
    'Known consumers: Ghostty (libghostty) and Rex. Other terminals ignore '
    'unknown OSC 7501 sequences, so the plain-text narration still works.';

const _steps = <String>[
  'working (ticking progress)',
  'blocked / permission',
  'blocked / auth',
  'hierarchical records (deploy)',
  'error',
  'clear',
  'done (end state)',
];

ProgramStatus _workingStatus(int progress) => ProgramStatus(
  state: ProgramStatusState.working,
  app: _app,
  title: 'Demo deploy',
  msg: 'Deploying package',
  progress: progress,
);

ProgramStatus _blockedPermissionStatus() => ProgramStatus(
  state: ProgramStatusState.blocked,
  kind: ProgramStatusKind.permission,
  app: _app,
  title: 'Demo deploy',
  msg: 'Approve production deploy?',
);

ProgramStatus _blockedAuthStatus() => ProgramStatus(
  state: ProgramStatusState.blocked,
  kind: ProgramStatusKind.auth,
  app: _app,
  title: 'Demo login',
  msg: 'Sign in to continue',
);

ProgramStatus _rootDeployStatus() => ProgramStatus(
  state: ProgramStatusState.working,
  app: 'deploy',
  title: 'Deploy',
  msg: 'Deploying to 3 regions',
);

ProgramStatus _usEastStatus() => ProgramStatus(
  state: ProgramStatusState.working,
  id: 'us-east',
  progress: 40,
  title: 'US East',
  msg: 'Pushing image',
);

ProgramStatus _euWestStatus() => ProgramStatus(
  state: ProgramStatusState.blocked,
  id: 'eu-west',
  kind: ProgramStatusKind.permission,
  title: 'EU West',
  msg: 'Approve deploy to eu-west (production)?',
);

ProgramStatus _errorStatus() => ProgramStatus(
  state: ProgramStatusState.error,
  app: _app,
  title: 'Demo deploy',
  msg: 'Health check failed',
);

ProgramStatus _doneStatus() => ProgramStatus(
  state: ProgramStatusState.done,
  app: _app,
  title: 'Demo deploy',
  msg: 'Deployed to 3 regions',
);

String _describe(ProgramStatus status) {
  final parts = <String>[
    'state=${status.state.name}',
    if (status.id != null) 'id=${status.id}',
    if (status.kind != null) 'kind=${status.kind!.name}',
    if (status.progress != null) 'progress=${status.progress}',
    if (status.app != null) 'app=${status.app}',
    if (status.title != null) 'title="${status.title}"',
    if (status.msg != null) 'msg="${status.msg}"',
  ];
  return parts.join(' ');
}

String _stepNarration(int index) => switch (index) {
  0 =>
    'Watch Ghostty/Rex show a working indicator whose progress advances. '
        'The demo emits state=working with progress 0-100 in a loop.',
  1 =>
    'The root record is blocked with kind=permission. A host should show an '
        'attention/permission state and the message.',
  2 =>
    'The root record is blocked with kind=auth, asking the user for a login '
        'or credential.',
  3 =>
    'Three records are active: root Deploy working, us-east working 40%, and '
        'eu-west blocked/permission. Children inherit app=deploy and blocked '
        'outranks working in a summary. Ghostty/Rex may show the blocked child '
        'or the root depending on its UI.',
  4 =>
    'Child records were cleared and the root is now error. Exit as error still '
        'survives process exit in a supporting terminal.',
  5 =>
    'All records are cleared. Any indicator in Ghostty/Rex should disappear.',
  6 =>
    'The root is done and is left visible. Press q to exit; the demo does not '
        'clear on exit, so Ghostty/Rex leaves this done record visible. '
        'Process exit also drops working/blocked automatically, while done and '
        'error survive.',
  _ => '',
};

Future<void> main(List<String> args) async {
  final console = Console();
  final unsupported = args.where(
    (arg) =>
        arg != '--self-check' &&
        arg != '--auto' &&
        arg != '--manual' &&
        arg != '--help',
  );
  if (unsupported.isNotEmpty) {
    console.writeErr('Unknown argument: ${unsupported.first}');
    _printUsage(console);
    exitCode = 64;
    return;
  }
  if (args.contains('--help')) {
    _printUsage(console);
    return;
  }
  if (args.contains('--self-check')) {
    exitCode = _runSelfCheck(console) ? 0 : 1;
    return;
  }
  try {
    exitCode = await _runInteractive(
      console: console,
      // Steps advance automatically unless --manual is passed; any
      // keypress also switches back to manual stepping.
      autoPlayInitially: !args.contains('--manual'),
    );
  } catch (error, stack) {
    console.writeErr('Demo failed: $error\n$stack');
    exitCode = 1;
  }
}

void _printUsage(Console console) {
  console.writeln(
    'Usage: dart run pkgs/artisanal/example/program_status_demo.dart [options]',
  );
  console.writeln('');
  console.writeln('Options:');
  console.writeln(
    '  --self-check  Run the scripted demo against ProgramStatusStore and print records',
  );
  console.writeln(
    '  --auto        Advance interactive steps automatically (default)',
  );
  console.writeln('  --manual      Advance steps only on keypress');
  console.writeln('  --help        Show this help');
  console.writeln('');
  console.writeln(
    'Interactive keys: 1-7 jump to a step, Enter/Space next, a auto-play, c clear, q/Ctrl-C quit.',
  );
  console.writeln(_knownConsumers);
}

Future<int> _runInteractive({
  required Console console,
  required bool autoPlayInitially,
}) async {
  if (!stdin.hasTerminal) {
    console.writeErr(
      'Interactive mode needs a TTY. Run with --self-check for a headless run.',
    );
    return 64;
  }
  await runProgram(
    _DemoModel(autoPlay: autoPlayInitially),
    legacyOptions: const ProgramOptions(),
  );
  console.writeln('');
  console.writeln(
    'Exiting without clearing; done/error records remain visible in Ghostty/Rex.',
  );
  return 0;
}

/// One heartbeat of the demo's progress/auto-advance clock.
final class _DemoTickMsg extends Msg {
  const _DemoTickMsg();
}

/// TEA model for the interactive demo.
///
/// The [Program] runtime owns the terminal entirely: key input arrives
/// as [KeyMsg]s, redraws happen through [view], progress ticks are a
/// chained [Cmd.tick], and every status/title change goes out as a
/// command — no direct stdout or escape-sequence writing.
final class _DemoModel implements Model {
  const _DemoModel({
    this.step = 0,
    this.progress = 0,
    this.autoPlay = true,
    this.ticksInStep = 0,
  });

  final int step;
  final int progress;
  final bool autoPlay;
  final int ticksInStep;

  static const _tickInterval = Duration(milliseconds: 250);
  static const _autoAdvanceTicks = 16; // 4 seconds per step.

  Cmd _tick() => Cmd.tick(_tickInterval, (_) => const _DemoTickMsg());

  List<ProgramStatus> _statusesFor(int index, int progressValue) =>
      switch (index) {
        0 => [_workingStatus(progressValue)],
        1 => [_blockedPermissionStatus()],
        2 => [_blockedAuthStatus()],
        3 => [_rootDeployStatus(), _usEastStatus(), _euWestStatus()],
        4 => [
          ProgramStatus.clear(id: 'us-east'),
          ProgramStatus.clear(id: 'eu-west'),
          _errorStatus(),
        ],
        5 => [ProgramStatus.clear()],
        _ => [
          ProgramStatus.clear(id: 'us-east'),
          ProgramStatus.clear(id: 'eu-west'),
          _doneStatus(),
        ],
      };

  /// Commands emitted when entering [step]: the status reports for the
  /// step plus a window-title sync (OSC 2) from the root record's title.
  Cmd _stepCmds() {
    final statuses = _statusesFor(step, progress);
    final root = statuses.lastWhere(
      (status) => status.id == null,
      orElse: () => statuses.last,
    );
    final title = root.state == ProgramStatusState.clear
        ? 'OSC 7501 demo'
        : '${root.title} · ${root.state.name}';
    return Cmd.batch([
      for (final status in statuses) Cmd.programStatusChange(status),
      Cmd.setWindowTitle(title),
    ]);
  }

  (Model, Cmd?) _enterStep(int index, {required bool autoPlay}) {
    final model = _DemoModel(
      step: index.clamp(0, _steps.length - 1),
      autoPlay: autoPlay,
    );
    return (model, model._stepCmds());
  }

  /// The next tick to schedule, plus a working-progress report while the
  /// demo is on the ticking step.
  Cmd _nextTick(int progressValue) {
    final tick = _tick();
    if (step != 0) return tick;
    return Cmd.batch([
      tick,
      Cmd.programStatusChange(_workingStatus(progressValue)),
    ]);
  }

  @override
  Cmd? init() => Cmd.batch([_tick(), _stepCmds()]);

  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg is _DemoTickMsg) {
      final nextProgress = step == 0
          ? (progress >= 100 ? 10 : progress + 10)
          : progress;
      final ticks = ticksInStep + 1;
      if (autoPlay && step < _steps.length - 1 && ticks >= _autoAdvanceTicks) {
        return _enterStep(step + 1, autoPlay: true);
      }
      final model = _DemoModel(
        step: step,
        progress: nextProgress,
        autoPlay: autoPlay,
        ticksInStep: ticks,
      );
      return (model, model._nextTick(nextProgress));
    }

    if (msg is KeyMsg) {
      final key = msg.key;
      if (key.ctrl && key.runes.contains(0x63)) {
        return (this, Cmd.quit());
      }
      if (key.type == KeyType.enter || key.type == KeyType.space) {
        if (step >= _steps.length - 1) return (this, null);
        return _enterStep(step + 1, autoPlay: false);
      }
      if (key.type == KeyType.runes && key.runes.length == 1) {
        final ch = key.runes.first;
        if (ch == 0x71 || ch == 0x51) return (this, Cmd.quit()); // q / Q
        if (ch >= 0x31 && ch <= 0x37) {
          return _enterStep(ch - 0x31, autoPlay: false); // 1-7
        }
        if (ch == 0x61 || ch == 0x41) {
          // a / A: toggle auto-play.
          return (
            _DemoModel(
              step: step,
              progress: progress,
              autoPlay: !autoPlay,
              ticksInStep: 0,
            ),
            null,
          );
        }
        if (ch == 0x63 || ch == 0x43) {
          return _enterStep(5, autoPlay: false); // c / C: clear step
        }
      }
    }

    return (this, null);
  }

  @override
  String view() {
    final current = _statusesFor(step, progress).map(_describe).join('\n  -> ');
    final lines = <String>[
      'OSC 7501 Program Status demo',
      _knownConsumers,
      '',
      '=== Step ${step + 1}/7: ${_steps[step]} ===',
      _stepNarration(step),
      '  -> OSC 7501 $current',
    ];
    if (step == _steps.length - 1) {
      lines.add('Demo reached the done end state; press q to exit.');
    }
    lines.add('');
    lines.add(
      autoPlay
          ? 'Auto-play on (steps advance every few seconds; any key switches to manual).'
          : 'Manual: Enter/Space next, 1-7 jump, a auto-play, c clear, q quit.',
    );
    lines.add(
      'Window title is updated alongside each record (OSC 2); exit leaves '
      'the current record — done survives process exit.',
    );
    return lines.join('\n');
  }
}

bool _runSelfCheck(Console console) {
  final store = ProgramStatusStore();
  final emitted = <ProgramStatus>[];
  var ok = true;

  void emit(ProgramStatus status) {
    emitted.add(status);
    store.applyOsc(status.toOsc());
  }

  void expectCheck(bool condition, String message) {
    if (!condition) {
      ok = false;
      console.writeErr('SELF-CHECK FAILED: $message');
    }
  }

  void printSection(String title) {
    console.writeln('');
    console.writeln('[$title]');
    _printRecords(console, store.records);
  }

  console.writeln('OSC 7501 self-check (no terminal required)');
  console.writeln(_knownConsumers);

  for (final value in [25, 50, 75, 100]) {
    emit(_workingStatus(value));
  }
  printSection('working ticking');
  expectCheck(store.length == 1, 'working should create one root record');
  expectCheck(
    store.root?.state == ProgramStatusState.working &&
        store.root?.progress == 100,
    'root should be working at 100%',
  );

  emit(_blockedPermissionStatus());
  printSection('blocked permission');
  expectCheck(
    store.root?.state == ProgramStatusState.blocked &&
        store.root?.kind == ProgramStatusKind.permission,
    'root should be blocked/permission',
  );

  emit(_blockedAuthStatus());
  printSection('blocked auth');
  expectCheck(
    store.root?.kind == ProgramStatusKind.auth,
    'kind should be auth',
  );

  emit(_rootDeployStatus());
  emit(_usEastStatus());
  emit(_euWestStatus());
  printSection('hierarchical records');
  expectCheck(store.length == 3, 'hierarchy should hold three records');
  expectCheck(store.root?.state == ProgramStatusState.working, 'root working');
  expectCheck(
    store.recordFor('us-east')?.state == ProgramStatusState.working &&
        store.recordFor('us-east')?.progress == 40,
    'us-east should be working at 40%',
  );
  expectCheck(
    store.recordFor('us-east')?.effectiveApp == 'deploy',
    'us-east should inherit app=deploy',
  );
  expectCheck(
    store.recordFor('eu-west')?.state == ProgramStatusState.blocked &&
        store.recordFor('eu-west')?.kind == ProgramStatusKind.permission,
    'eu-west should be blocked/permission',
  );
  expectCheck(
    store.presentation.state == ProgramStatusState.blocked,
    'presentation should prefer blocked over working',
  );

  emit(ProgramStatus.clear(id: 'us-east'));
  emit(ProgramStatus.clear(id: 'eu-west'));
  emit(_errorStatus());
  printSection('error after child clear');
  expectCheck(store.length == 1, 'children should be cleared');
  expectCheck(store.root?.state == ProgramStatusState.error, 'root error');

  emit(ProgramStatus.clear());
  printSection('clear');
  expectCheck(store.isEmpty, 'clear should remove every record');

  emit(_doneStatus());
  printSection('done end state');
  expectCheck(store.length == 1, 'done should leave one root record');
  expectCheck(
    store.root?.state == ProgramStatusState.done && store.root?.app == _app,
    'root should be done with app=$_app',
  );

  console.writeln('');
  console.writeln(
    'Self-check ${ok ? 'PASSED' : 'FAILED'}: parsed ${emitted.length} OSC 7501 '
    'reports into ProgramStatusStore; final record is done.',
  );
  return ok;
}

void _printRecords(Console console, List<ProgramStatusRecord> records) {
  if (records.isEmpty) {
    console.writeln('  (no records)');
    return;
  }
  console.writeln(
    '  id | state | kind | progress | app | effectiveApp | title | msg',
  );
  console.writeln(
    '  ---+-------+------+----------+-----+--------------+-------+----',
  );
  for (final record in records) {
    console.writeln(
      '  ${record.id ?? '(root)'} | ${record.state.name} | '
      '${record.kind?.name ?? '-'} | ${record.progress ?? '-'} | '
      '${record.app ?? '-'} | ${record.effectiveApp ?? '-'} | '
      '${record.title ?? '-'} | ${record.msg ?? '-'}',
    );
  }
}
