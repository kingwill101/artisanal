// Regression tests for confirmed core Program blockers: panic escape from
// update/view/filter, Cmd.sequence dispatch, exec stdio inheritance,
// untracked tick timers, unbounded cleanup awaits, StreamCmd double-start,
// agent timeout late execution, second run(), cursor reset on quit, input
// EOF, and batch processing after quit.

import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;

import 'package:artisanal/src/tui/cmd.dart' show DelayedCmd;
import 'package:artisanal/tui.dart';
import 'package:test/test.dart';
import 'package:ultraviolet/ultraviolet.dart' show Cursor, CursorShape;

import 'program_test.dart'
    show MockTerminal, TriggerPanicMsg, UpdatePanicModel, ViewPanicModel;

final class _ValueMsg extends Msg {
  const _ValueMsg(this.value);

  final String value;

  @override
  bool operator ==(Object other) =>
      identical(this, other) || (other is _ValueMsg && other.value == value);

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => '_ValueMsg($value)';
}

final class _ExecDoneMsg extends Msg {
  const _ExecDoneMsg(this.result);

  final ExecResult result;
}

/// Flexible callback model recording every message it receives.
final class _TestModel implements Model {
  _TestModel({this.initCmd, this.onMsg, this.viewFn, this.records});

  final Cmd? Function()? initCmd;
  final Cmd? Function(Msg msg)? onMsg;
  final Object Function()? viewFn;
  final List<Msg>? records;

  @override
  Cmd? init() => initCmd?.call();

  @override
  (Model, Cmd?) update(Msg msg) {
    records?.add(msg);
    return (this, onMsg?.call(msg));
  }

  @override
  Object view() => viewFn?.call() ?? 'test';
}

Future<void> _waitUntil(bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 3));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('Timed out waiting for condition');
    }
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

List<String> _valuesOf(List<Msg> records) =>
    records.whereType<_ValueMsg>().map((m) => m.value).toList();

final class _NeverFlushTerminal extends MockTerminal {
  @override
  Future<void> flush() => Completer<void>().future;
}

String _findPackageConfigPath() {
  final starts = <io.Directory>[io.Directory.current];
  if (io.Platform.script.scheme == 'file') {
    starts.add(io.File.fromUri(io.Platform.script).parent);
  }
  for (final start in starts) {
    var dir = start;
    while (true) {
      final candidate = io.File('${dir.path}/.dart_tool/package_config.json');
      if (candidate.existsSync()) return candidate.path;
      final parent = dir.parent;
      if (parent.path == dir.path) break;
      dir = parent;
    }
  }
  throw StateError(
    'package_config.json not found above ${starts.map((d) => d.path).join(', ')}',
  );
}

Future<
  ({
    int exitCode,
    String output,
    Duration elapsed,
    Duration lingerAfterReturned,
  })
>
_runHelperScript(
  String source, {
  List<String> args = const [],
  void Function(io.Process process)? onStarted,
  Duration timeout = const Duration(seconds: 30),
}) async {
  final tempDir = await io.Directory.systemTemp.createTemp(
    'artisanal_program_regression_',
  );
  io.Process? process;
  try {
    final script = io.File('${tempDir.path}/helper.dart');
    await script.writeAsString(source);
    final stopwatch = Stopwatch()..start();
    process = await io.Process.start(io.Platform.resolvedExecutable, [
      '--packages=${_findPackageConfigPath()}',
      script.path,
      ...args,
    ]);
    onStarted?.call(process);
    final buffer = StringBuffer();
    var markerAt = Duration.zero;
    var markerSeen = false;
    final stdoutDone = process.stdout.transform(utf8.decoder).listen((chunk) {
      buffer.write(chunk);
      if (!markerSeen && buffer.toString().contains('RETURNED')) {
        markerSeen = true;
        markerAt = stopwatch.elapsed;
      }
    }).asFuture();
    final stderrDone = process.stderr
        .transform(utf8.decoder)
        .listen(buffer.write)
        .asFuture();
    final exitCode = await process.exitCode.timeout(
      timeout,
      onTimeout: () {
        process!.kill(io.ProcessSignal.sigkill);
        throw TimeoutException('helper script timed out');
      },
    );
    try {
      await Future.wait([stdoutDone, stderrDone])
          .timeout(const Duration(seconds: 5));
    } on TimeoutException {
      // Output streams may stay open if a grandchild inherited them.
    }
    stopwatch.stop();
    return (
      exitCode: exitCode,
      output: buffer.toString(),
      elapsed: stopwatch.elapsed,
      lingerAfterReturned: markerSeen
          ? stopwatch.elapsed - markerAt
          : stopwatch.elapsed,
    );
  } finally {
    try {
      await process?.stdin.close();
    } catch (_) {}
    await tempDir.delete(recursive: true);
  }
}

void main() {
  group('panic escape from update/view/filter', () {
    test('update panic with catchPanics restores terminal and exits', () async {
      final terminal = MockTerminal();
      final program = Program<UpdatePanicModel>(
        const UpdatePanicModel(),
        options: [.inline(), .catchPanics(true), .signalHandlers(false)],
        terminal: terminal,
      );

      final runFuture = program.run();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      program.send(const TriggerPanicMsg());

      await runFuture.timeout(const Duration(seconds: 3));
      expect(terminal.disposed, isTrue);
    });

    test('update panic with catchPanics false rethrows from send', () async {
      final terminal = MockTerminal();
      final program = Program<UpdatePanicModel>(
        const UpdatePanicModel(),
        options: [.inline(), .catchPanics(false), .signalHandlers(false)],
        terminal: terminal,
      );

      final runFuture = program.run();
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(
        () => program.send(const TriggerPanicMsg()),
        throwsA(isA<ArgumentError>()),
      );

      program.kill();
      await runFuture.timeout(const Duration(seconds: 3));
      expect(terminal.disposed, isTrue);
    });

    test('view panic with catchPanics restores terminal and exits', () async {
      final terminal = MockTerminal();
      final program = Program<ViewPanicModel>(
        const ViewPanicModel(),
        options: [.inline(), .catchPanics(true), .signalHandlers(false)],
        terminal: terminal,
      );

      final runFuture = program.run();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      program.send(const TriggerPanicMsg());

      await runFuture.timeout(const Duration(seconds: 3));
      expect(terminal.disposed, isTrue);
    });

    test('view panic with catchPanics false rethrows from send', () async {
      final terminal = MockTerminal();
      final program = Program<ViewPanicModel>(
        const ViewPanicModel(),
        options: [.inline(), .catchPanics(false), .signalHandlers(false)],
        terminal: terminal,
      );

      final runFuture = program.run();
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(
        () => program.send(const TriggerPanicMsg()),
        throwsA(isA<FormatException>()),
      );

      program.kill();
      await runFuture.timeout(const Duration(seconds: 3));
      expect(terminal.disposed, isTrue);
    });

    test('filter panic with catchPanics restores terminal and exits', () async {
      final terminal = MockTerminal();
      final program = Program<_TestModel>(
        _TestModel(),
        options: [
          .inline(),
          .catchPanics(true),
          .signalHandlers(false),
          .filter((model, msg) {
            if (msg is TriggerPanicMsg) {
              throw StateError('filter boom');
            }
            return msg;
          }),
        ],
        terminal: terminal,
      );

      final runFuture = program.run();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      program.send(const TriggerPanicMsg());

      await runFuture.timeout(const Duration(seconds: 3));
      expect(terminal.disposed, isTrue);
    });
  });

  group('Cmd.sequence through Program', () {
    test('throwing step stops sequence and exits under catchPanics', () async {
      final terminal = MockTerminal();
      final records = <Msg>[];
      final model = _TestModel(
        records: records,
        initCmd: () => Cmd.sequence([
          Cmd.perform(() async => 'first', onSuccess: (v) => _ValueMsg(v)),
          Cmd.perform(() async => 'second', onSuccess: (v) => _ValueMsg(v)),
          Cmd.perform<void>(
            () async => throw StateError('sequence boom'),
            onSuccess: (_) => const _ValueMsg('never'),
          ),
          Cmd.message(const _ValueMsg('after-error')),
        ]),
      );
      final program = Program<_TestModel>(
        model,
        options: [.inline(), .catchPanics(true), .signalHandlers(false)],
        terminal: terminal,
      );

      await program.run().timeout(const Duration(seconds: 3));

      expect(_valuesOf(records), ['first', 'second']);
      expect(terminal.disposed, isTrue);
    });

    test(
      'batch and tick inside sequence deliver every result in order',
      () async {
        final terminal = MockTerminal();
        final records = <Msg>[];
        final model = _TestModel(
          records: records,
          initCmd: () => Cmd.sequence([
            Cmd.batch([
              Cmd.message(const _ValueMsg('a')),
              Cmd.tick(
                const Duration(milliseconds: 20),
                (_) => const _ValueMsg('tick'),
              ),
            ]),
            Cmd.message(const _ValueMsg('c')),
            Cmd.message(const _ValueMsg('done')),
          ]),
          onMsg: (msg) =>
              msg is _ValueMsg && msg.value == 'done' ? Cmd.quit() : null,
        );
        final program = Program<_TestModel>(
          model,
          options: [.inline(), .signalHandlers(false)],
          terminal: terminal,
        );

        await program.run().timeout(const Duration(seconds: 3));

        expect(_valuesOf(records), ['a', 'tick', 'c', 'done']);
      },
    );

    test(
      'StreamCmd inside sequence starts without blocking the sequence',
      () async {
        final terminal = MockTerminal();
        final records = <Msg>[];
        final controller = StreamController<_ValueMsg>();
        addTearDown(controller.close);
        final model = _TestModel(
          records: records,
          initCmd: () => Cmd.sequence([
            Cmd.listen<_ValueMsg>(controller.stream, onData: (value) => value),
            Cmd.message(const _ValueMsg('after')),
          ]),
          onMsg: (msg) =>
              msg is _ValueMsg && msg.value == 'streamed' ? Cmd.quit() : null,
        );
        final program = Program<_TestModel>(
          model,
          options: [.inline(), .signalHandlers(false)],
          terminal: terminal,
        );

        final runFuture = program.run();
        await _waitUntil(() => _valuesOf(records).contains('after'));

        controller.add(const _ValueMsg('streamed'));
        await runFuture.timeout(const Duration(seconds: 3));

        expect(_valuesOf(records), containsAllInOrder(['after', 'streamed']));
      },
    );
  });

  group('Cmd.exec stdio inheritance', () {
    test('released exec inherits stdio so the child can read a line', () async {
      final tempDir = await io.Directory.systemTemp.createTemp(
        'artisanal_exec_child_',
      );
      addTearDown(() => tempDir.delete(recursive: true));
      final child = io.File('${tempDir.path}/child.dart');
      await child.writeAsString('''
import 'dart:io';
void main() {
  final line = stdin.readLineSync();
  stdout.writeln('GOTLINE:\${line ?? 'NULL'}');
}
''');

      const helper = r'''
import 'dart:io' as io;
import 'package:artisanal/tui.dart';

class _DoneMsg extends Msg {
  const _DoneMsg(this.result);
  final ExecResult result;
}

ExecResult? _lastResult;

class _ExecModel implements Model {
  _ExecModel(this.childScript);
  final String childScript;

  @override
  Cmd? init() => Cmd.exec(
        io.Platform.resolvedExecutable,
        [childScript],
        onComplete: (result) => _DoneMsg(result),
      );

  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg is _DoneMsg) {
      _lastResult = msg.result;
      return (this, Cmd.quit());
    }
    return (this, null);
  }

  @override
  String view() => 'exec helper';
}

Future<void> main(List<String> args) async {
  final program = Program<_ExecModel>(
    _ExecModel(args[0]),
    options: [
      .inline(),
      .noRenderer(),
      .noInput(),
      .signalHandlers(false),
      .startupProbes(false),
    ],
    terminal: StringTerminal(),
  );
  await program.run();
  final result = _lastResult;
  io.stdout.writeln(
    'EXEC_DONE:${result?.exitCode}:${result?.stdout.isEmpty}:${result?.stderr.isEmpty}',
  );
}
''';

      final run = await _runHelperScript(
        helper,
        args: [child.path],
        onStarted: (process) {
          process.stdin.write('hello-line\n');
          unawaited(process.stdin.flush());
        },
        timeout: const Duration(seconds: 120),
      );

      expect(run.exitCode, 0, reason: run.output);
      expect(run.output, contains('GOTLINE:hello-line'), reason: run.output);
      expect(run.output, contains('EXEC_DONE:0:true:true'), reason: run.output);
    }, timeout: const Timeout(Duration(seconds: 180)));

    test('released exec reports empty captured output', () async {
      final terminal = MockTerminal();
      ExecResult? received;
      final model = _TestModel(
        initCmd: () => Cmd.exec('echo', [
          'hello',
        ], onComplete: (result) => _ExecDoneMsg(result)),
        onMsg: (msg) {
          if (msg is _ExecDoneMsg) {
            received = msg.result;
            return Cmd.quit();
          }
          return null;
        },
      );
      final program = Program<_TestModel>(
        model,
        options: [.inline(), .signalHandlers(false)],
        terminal: terminal,
      );

      await program.run().timeout(const Duration(seconds: 10));

      expect(received, isNotNull);
      expect(received!.exitCode, 0);
      expect(received!.stdout, isEmpty);
      expect(received!.stderr, isEmpty);
    });
  });

  group('tick/delayed timer tracking', () {
    test('cancel completes the pending tick with null', () async {
      final tick = Cmd.tick(
        const Duration(seconds: 30),
        (_) => const _ValueMsg('tick'),
      ) as DelayedCmd;
      final future = tick.execute();
      expect(tick.isActive, isTrue);

      tick.cancel();

      expect(await future.timeout(const Duration(seconds: 1)), isNull);
      expect(tick.isActive, isFalse);
    });

    test('cancel completes the pending delayed command with null', () async {
      final delayed = Cmd.delayed(
        const Duration(seconds: 30),
        () => const _ValueMsg('x'),
      ) as DelayedCmd;
      final future = delayed.execute();
      expect(delayed.isActive, isTrue);

      delayed.cancel();

      expect(await future.timeout(const Duration(seconds: 1)), isNull);
      expect(delayed.isActive, isFalse);
    });

    test('pending tick does not keep the process alive after quit', () async {
      const helper = r'''
import 'dart:async';
import 'package:artisanal/tui.dart';

class _GoMsg extends Msg {
  const _GoMsg();
}

class _TickModel implements Model {
  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg is _GoMsg) {
      return (
        this,
        Cmd.tick(const Duration(seconds: 8), (_) => const QuitMsg()),
      );
    }
    return (this, null);
  }

  @override
  String view() => 'tick helper';
}

Future<void> main() async {
  final program = Program<_TickModel>(
    _TickModel(),
    options: [
      .inline(),
      .noRenderer(),
      .noInput(),
      .signalHandlers(false),
      .startupProbes(false),
    ],
    terminal: StringTerminal(),
  );
  final runFuture = program.run();
  await Future<void>.delayed(const Duration(milliseconds: 300));
  program.send(const _GoMsg());
  await Future<void>.delayed(const Duration(milliseconds: 300));
  program.quit();
  await runFuture;
  print('RETURNED');
}
''';

      final run = await _runHelperScript(
        helper,
        timeout: const Duration(seconds: 90),
      );

      expect(run.exitCode, 0, reason: run.output);
      expect(run.output, contains('RETURNED'), reason: run.output);
      // Startup compile time is excluded: measure RETURNED -> exit. A
      // leaked 8s tick keeps the VM alive for roughly 7s after RETURNED.
      expect(
        run.lingerAfterReturned,
        lessThan(const Duration(seconds: 3)),
        reason:
            'process lingered on the pending tick: '
            '${run.lingerAfterReturned} (total ${run.elapsed})',
      );
    }, timeout: const Timeout(Duration(seconds: 120)));
  });

  group('cleanup bounds', () {
    test(
      'replay cancel does not block exit on a suspended generator',
      () async {
        final terminal = MockTerminal();
        final records = <Msg>[];

        Stream<Msg> suspended() async* {
          yield const _ValueMsg('hello');
          await Future<void>.delayed(const Duration(seconds: 4));
          yield const _ValueMsg('late');
        }

        final program = Program<_TestModel>(
          _TestModel(records: records),
          options: [
            .inline(),
            .signalHandlers(false),
            .replay(ProgramReplay.stream(suspended())),
          ],
          terminal: terminal,
        );

        final runFuture = program.run();
        await _waitUntil(() => _valuesOf(records).contains('hello'));

        final stopwatch = Stopwatch()..start();
        program.quit();
        await runFuture.timeout(const Duration(milliseconds: 2500));
        stopwatch.stop();

        expect(stopwatch.elapsed, lessThan(const Duration(seconds: 2)));
      },
    );

    test('terminal flush timeout is recorded and cleanup proceeds', () async {
      final terminal = _NeverFlushTerminal();
      final program = Program<_TestModel>(
        _TestModel(initCmd: () => Cmd.quit()),
        options: [.inline(), .signalHandlers(false)],
        terminal: terminal,
      );

      await program.run().timeout(const Duration(seconds: 6));

      expect(
        program.cleanupErrors.whereType<TimeoutException>(),
        isNotEmpty,
        reason: 'flush timeout should be collected in cleanupErrors',
      );
      expect(terminal.disposed, isTrue);
    });
  });

  group('StreamCmd lifecycle', () {
    test('double start delivers each event once', () async {
      final controller = StreamController<String>.broadcast();
      addTearDown(controller.close);
      final received = <Msg>[];
      final cmd = Cmd.listen<String>(
        controller.stream,
        onData: (data) => _ValueMsg(data),
      );

      cmd.start(received.add);
      cmd.start(received.add);
      await Future<void>.delayed(const Duration(milliseconds: 10));

      controller.add('one');
      await Future<void>.delayed(const Duration(milliseconds: 10));

      expect(received, hasLength(1));
      await cmd.cancel();
    });

    test('subscription clears on done and on error', () async {
      final doneController = StreamController<String>.broadcast();
      addTearDown(doneController.close);
      final doneCmd = Cmd.listen<String>(
        doneController.stream,
        onData: (data) => _ValueMsg(data),
      );
      doneCmd.start((_) {});
      expect(doneCmd.isActive, isTrue);
      await doneController.close();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(doneCmd.isActive, isFalse);

      final errorController = StreamController<String>.broadcast();
      addTearDown(errorController.close);
      final errorCmd = Cmd.listen<String>(
        errorController.stream,
        onData: (data) => _ValueMsg(data),
        onError: (error, _) => _ValueMsg('error'),
      );
      errorCmd.start((_) {});
      expect(errorCmd.isActive, isTrue);
      errorController.addError(StateError('boom'));
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(errorCmd.isActive, isFalse);
      await errorCmd.cancel();
    });
  });

  group('agent act timeout', () {
    test('timed-out batch does not execute steps later', () async {
      final adapter = _CountingAdapter();
      final queued = <Msg>[];
      final runtime = AgentRuntime(
        adapter: adapter,
        allow: (_) => true,
        name: 'regression-test',
        actTimeout: const Duration(milliseconds: 30),
        enqueueInternal: queued.add,
        dispatch: (_) {},
        isRunning: () => true,
      );
      addTearDown(runtime.close);

      final future = runtime.act(
        AgentActRequest(
          steps: [
            AgentStep(ref: 'counter', action: 'increment'),
            AgentStep(ref: 'counter', action: 'increment'),
            AgentStep(ref: 'counter', action: 'increment'),
          ],
        ),
      );
      final assertion = expectLater(
        future,
        throwsA(isA<AgentUnknownOutcomeException>()),
      );

      // Let the timeout fire while the batch is still queued unprocessed.
      await Future<void>.delayed(const Duration(milliseconds: 60));
      await assertion;

      // Now simulate the Program queue draining the queued internal msgs.
      var guard = 0;
      while (queued.isNotEmpty && guard++ < 100) {
        runtime.handleMessage(queued.removeAt(0));
      }

      expect(adapter.performCount, 0);
    });
  });

  group('single-use and shutdown paths', () {
    test('second run() throws StateError', () async {
      final terminal = MockTerminal();
      final program = Program<_TestModel>(
        _TestModel(initCmd: () => Cmd.quit()),
        options: [.inline(), .signalHandlers(false)],
        terminal: terminal,
      );

      await program.run();

      expect(() => program.run(), throwsStateError);
    });

    test(
      'SIGHUP escalates past a QuitMsg filter on backend hosts',
      () async {
        final writes = <String>[];
        final backend = EmbeddedTerminalBackend(output: writes.add);
        final terminal = BackendTerminal(backend);
        final records = <Msg>[];
        final program = Program<_TestModel>(
          _TestModel(records: records),
          options: [
            .inline(),
            .filter((model, msg) => msg is QuitMsg ? null : msg),
          ],
          terminal: terminal,
        );

        final runFuture = program.run();
        await _waitUntil(() => records.any((m) => m is WindowSizeMsg));

        io.Process.killPid(io.pid, io.ProcessSignal.sighup);
        await runFuture.timeout(const Duration(seconds: 5));

        expect(records.whereType<InterruptMsg>(), isNotEmpty);
        expect(program.wasKilled, isTrue);
      },
      skip: io.Platform.isWindows
          ? 'SIGHUP watch unavailable on Windows'
          : false,
    );

    test('cursor style is reset on quit', () async {
      final terminal = MockTerminal();
      final program = Program<_TestModel>(
        _TestModel(
          viewFn: () => View(
            content: 'cursor test',
            cursor: Cursor.at(0, 0)..shape = CursorShape.bar,
          ),
        ),
        options: [.inline(), .signalHandlers(false)],
        terminal: terminal,
      );

      final runFuture = program.run();
      await _waitUntil(() => terminal.output.join().contains('\x1b[5 q'));

      program.quit();
      await runFuture.timeout(const Duration(seconds: 3));

      expect(terminal.output.join(), contains('\x1b[1 q'));
    });

    test('input EOF quits the program', () async {
      final terminal = MockTerminal();
      final controller = StreamController<List<int>>();
      final program = Program<_TestModel>(
        _TestModel(),
        options: [.inline(), .signalHandlers(false), .input(controller.stream)],
        terminal: terminal,
      );

      final runFuture = program.run();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await controller.close();

      await runFuture.timeout(const Duration(seconds: 3));
      expect(program.isRunning, isFalse);
      expect(terminal.disposed, isTrue);
    });

    test('batch stops processing after QuitMsg', () async {
      final terminal = MockTerminal();
      final records = <Msg>[];
      final program = Program<_TestModel>(
        _TestModel(records: records),
        options: [.inline(), .signalHandlers(false)],
        terminal: terminal,
      );

      final runFuture = program.run();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      program.send(const BatchMsg([QuitMsg(), _ValueMsg('after')]));

      await runFuture.timeout(const Duration(seconds: 3));
      expect(_valuesOf(records), isNot(contains('after')));
    });
  });
}

final class _CountingAdapter extends AgentSemanticsAdapter {
  int performCount = 0;

  @override
  AgentSnapshot snapshot() => AgentSnapshot(
    revision: 1,
    components: [
      AgentComponent(
        ref: 'counter',
        kind: 'counter',
        actions: const ['increment'],
      ),
    ],
    focusedRef: 'counter',
  );

  @override
  bool supportsAction(String ref, String action) => true;

  @override
  AgentChange? performAction(
    String ref,
    String action,
    Map<String, Object?> args,
  ) {
    performCount++;
    return AgentChange(ref: ref, action: action);
  }
}
