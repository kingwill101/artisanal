#!/usr/bin/env dart

import 'dart:async';
import 'dart:io';

import 'package:artisanal/artisanal.dart';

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
  final unsupported = args.where(
    (arg) =>
        arg != '--self-check' &&
        arg != '--auto' &&
        arg != '--manual' &&
        arg != '--help',
  );
  if (unsupported.isNotEmpty) {
    stderr.writeln('Unknown argument: ${unsupported.first}');
    _printUsage();
    exitCode = 64;
    return;
  }
  if (args.contains('--help')) {
    _printUsage();
    return;
  }
  if (args.contains('--self-check')) {
    exitCode = _runSelfCheck() ? 0 : 1;
    return;
  }
  try {
    exitCode = await _runInteractive(
      // Steps advance automatically unless --manual is passed; any
      // keypress also switches back to manual stepping.
      autoPlayInitially: !args.contains('--manual'),
    );
  } catch (error, stack) {
    stderr.writeln('Demo failed: $error\n$stack');
    exitCode = 1;
  }
}

void _printUsage() {
  stdout.writeln(
    'Usage: dart run pkgs/artisanal/example/program_status_demo.dart [options]',
  );
  stdout.writeln('');
  stdout.writeln('Options:');
  stdout.writeln(
    '  --self-check  Run the scripted demo against ProgramStatusStore and print records',
  );
  stdout.writeln(
    '  --auto        Advance interactive steps automatically (default)',
  );
  stdout.writeln('  --manual      Advance steps only on keypress');
  stdout.writeln('  --help        Show this help');
  stdout.writeln('');
  stdout.writeln(
    'Interactive keys: 1-7 jump to a step, Enter/Space next, a auto-play, c clear, q/Ctrl-C quit.',
  );
  stdout.writeln(_knownConsumers);
}

Future<int> _runInteractive({required bool autoPlayInitially}) async {
  final input = stdin;
  if (!input.hasTerminal) {
    stderr.writeln(
      'Interactive mode needs a TTY. Run with --self-check for a headless run.',
    );
    return 64;
  }

  final console = Console();
  final previousEcho = input.echoMode;
  final previousLine = input.lineMode;
  final done = Completer<void>();
  StreamSubscription<List<int>>? inputSub;
  Timer? tickTimer;
  Timer? autoTimer;
  var stepIndex = 0;
  var progress = 0;
  var autoPlay = autoPlayInitially;
  var inEscape = false;

  void emit(ProgramStatus status, {bool narrate = true}) {
    console.setProgramStatus(status);
    // OSC 7501 `title` is the record label; terminals are free to ignore
    // it for their window/tab title (Rex names tabs after the program).
    // Mirror root titles into the OSC 2 window title so the change is
    // visible in Ghostty's title bar as well.
    if (status.state == ProgramStatusState.clear && status.id == null) {
      console.setTerminalTitle('OSC 7501 demo');
    } else if (status.id == null && status.title != null) {
      console.setTerminalTitle('${status.title} · ${status.state.name}');
    }
    if (narrate) {
      stdout.writeln('  -> OSC 7501 ${_describe(status)}');
    } else {
      // Progress ticks rewrite one short line in place instead of
      // flooding scrollback or wrapping mid-description at narrow widths.
      final progress = status.progress;
      stdout.write(
        '\r\x1b[2K  -> ${status.state.name}'
        '${progress == null ? '' : ' $progress%'}\x1b[0K',
      );
      stdout.flush();
    }
  }

  void cancelTick() {
    tickTimer?.cancel();
    tickTimer = null;
  }

  void cancelAuto() {
    autoTimer?.cancel();
    autoTimer = null;
  }

  void quit() {
    if (done.isCompleted) return;
    cancelTick();
    cancelAuto();
    done.complete();
  }

  void printHeader(int index) {
    stdout.writeln('');
    stdout.writeln('=== Step ${index + 1}/7: ${_steps[index]} ===');
    stdout.writeln(_stepNarration(index));
  }

  late final void Function(int index) enterStep;

  void scheduleAuto() {
    cancelAuto();
    if (!autoPlay || stepIndex == _steps.length - 1) return;
    autoTimer = Timer(const Duration(seconds: 4), () {
      if (!done.isCompleted && autoPlay) {
        enterStep(stepIndex + 1);
      }
    });
  }

  enterStep = (int index) {
    cancelTick();
    cancelAuto();
    stepIndex = index.clamp(0, _steps.length - 1);
    printHeader(stepIndex);

    switch (stepIndex) {
      case 0:
        progress = 0;
        emit(_workingStatus(progress));
        tickTimer = Timer.periodic(const Duration(milliseconds: 250), (_) {
          if (done.isCompleted) return;
          progress = (progress + 10).clamp(0, 100);
          emit(_workingStatus(progress), narrate: false);
          if (progress >= 100) progress = 0;
        });
      case 1:
        emit(_blockedPermissionStatus());
      case 2:
        emit(_blockedAuthStatus());
      case 3:
        emit(_rootDeployStatus());
        emit(_usEastStatus());
        emit(_euWestStatus());
      case 4:
        emit(ProgramStatus.clear(id: 'us-east'));
        emit(ProgramStatus.clear(id: 'eu-west'));
        emit(_errorStatus());
      case 5:
        emit(ProgramStatus.clear());
      case 6:
        emit(ProgramStatus.clear(id: 'us-east'));
        emit(ProgramStatus.clear(id: 'eu-west'));
        emit(_doneStatus());
        cancelAuto();
        autoPlay = false;
    }

    if (stepIndex == _steps.length - 1) {
      stdout.writeln(
        'Demo reached the done end state; press q to exit (done is left visible).',
      );
    } else {
      scheduleAuto();
    }
  };

  void handleInput(List<int> bytes) {
    for (final byte in bytes) {
      if (inEscape) {
        if (byte >= 0x40 && byte <= 0x7e) inEscape = false;
        continue;
      }
      if (byte == 0x1b) {
        inEscape = true;
        continue;
      }
      if (byte == 0x03 || byte == 0x71 || byte == 0x51) {
        quit();
        return;
      }
      if (byte >= 0x31 && byte <= 0x37) {
        autoPlay = false;
        enterStep(byte - 0x31);
        continue;
      }
      if (byte == 0x0d || byte == 0x0a || byte == 0x20) {
        autoPlay = false;
        if (stepIndex < _steps.length - 1) {
          enterStep(stepIndex + 1);
        } else {
          stdout.write(
            '\r\x1b[2KAlready at the done end state; press q to exit.',
          );
          stdout.flush();
        }
        continue;
      }
      if (byte == 0x63 || byte == 0x43) {
        autoPlay = false;
        enterStep(5);
        continue;
      }
      if (byte == 0x61 || byte == 0x41) {
        autoPlay = !autoPlay;
        stdout.writeln(autoPlay ? 'Auto-play on.' : 'Auto-play off.');
        scheduleAuto();
      }
    }
  }

  try {
    // Some PTYs (nested/Rex panes) reject mode changes after stdin has
    // reached EOF; never let terminal-mode bookkeeping kill the demo.
    try {
      input.echoMode = false;
    } on StdinException {
      // Leave terminal modes untouched and continue.
    }
    try {
      input.lineMode = false;
    } on StdinException {
      // As above.
    }
    stdout.writeln('OSC 7501 Program Status demo');
    stdout.writeln(_knownConsumers);
    stdout.writeln(
      'Controls: 1-7 jump, Enter/Space next, a auto-play, c clear, q/Ctrl-C quit. '
      'Exit leaves the current record; done survives process exit.',
    );
    stdout.writeln(
      'Steps auto-advance every few seconds (any key switches to manual). '
      'The window title is updated alongside each record (OSC 2), so title '
      'changes are visible even where a terminal keeps its own tab naming.',
    );
    inputSub = input.listen(handleInput, onDone: quit, onError: (_) => quit());
    enterStep(0);
    await done.future;
    stdout.writeln('');
    stdout.writeln(
      'Exiting without clearing; done/error records remain visible in Ghostty/Rex.',
    );
    return 0;
  } finally {
    cancelTick();
    cancelAuto();
    await inputSub?.cancel();
    // Restoring modes can fail with EBADF when the PTY stdin is already
    // gone (observed in Rex panes on exit); exiting cleanly matters more
    // than restoring a terminal that no longer exists.
    try {
      input.echoMode = previousEcho;
    } on StdinException {
      // Terminal already gone.
    }
    try {
      input.lineMode = previousLine;
    } on StdinException {
      // As above.
    }
  }
}

bool _runSelfCheck() {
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
      stderr.writeln('SELF-CHECK FAILED: $message');
    }
  }

  void printSection(String title) {
    stdout.writeln('');
    stdout.writeln('[$title]');
    _printRecords(store.records);
  }

  stdout.writeln('OSC 7501 self-check (no terminal required)');
  stdout.writeln(_knownConsumers);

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

  stdout.writeln('');
  stdout.writeln(
    'Self-check ${ok ? 'PASSED' : 'FAILED'}: parsed ${emitted.length} OSC 7501 '
    'reports into ProgramStatusStore; final record is done.',
  );
  return ok;
}

void _printRecords(List<ProgramStatusRecord> records) {
  if (records.isEmpty) {
    stdout.writeln('  (no records)');
    return;
  }
  stdout.writeln(
    '  id | state | kind | progress | app | effectiveApp | title | msg',
  );
  stdout.writeln(
    '  ---+-------+------+----------+-----+--------------+-------+----',
  );
  for (final record in records) {
    stdout.writeln(
      '  ${record.id ?? '(root)'} | ${record.state.name} | '
      '${record.kind?.name ?? '-'} | ${record.progress ?? '-'} | '
      '${record.app ?? '-'} | ${record.effectiveApp ?? '-'} | '
      '${record.title ?? '-'} | ${record.msg ?? '-'}',
    );
  }
}
