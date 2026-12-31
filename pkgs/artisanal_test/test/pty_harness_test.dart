import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:artisanal_test/artisanal_test.dart';
import 'package:test/test.dart';

void main() {
  group('PtySession', () {
    late _FakePtyBackend backend;
    late PtySession session;

    setUp(() async {
      backend = _FakePtyBackend();
      final harness = PtyHarness(backendFactory: (_) => backend);
      session = await harness.spawn(
        PtySpawnRequest(
          executable: 'fixture',
          arguments: const <String>['--interactive'],
          columns: 80,
          rows: 24,
        ),
      );
    });

    tearDown(() async {
      if (!session.isClosed) {
        await session.close(terminate: false);
      }
    });

    test('event byte buffers are defensive unmodifiable copies', () {
      final source = <int>[1, 2, 3];
      final output = PtyOutputEvent(elapsed: Duration.zero, bytes: source);
      source[0] = 99;
      expect(output.bytes, [1, 2, 3]);
      expect(() => output.bytes[0] = 9, throwsUnsupportedError);

      final input = PtyInputEvent(elapsed: Duration.zero, bytes: [4, 5]);
      expect(input.bytes, [4, 5]);
      expect(() => input.bytes[0] = 9, throwsUnsupportedError);
    });

    test(
      'close settles in-flight writes before finalizing the trace',
      () async {
        final gate = Completer<void>();
        backend.writeGate = gate;
        final sending = session.sendText('x');
        await Future<void>.delayed(Duration.zero);

        final closing = session.close(terminate: false);
        gate.complete();
        await sending;

        final trace = await closing.timeout(const Duration(seconds: 5));
        expect(trace.events.whereType<PtyInputEvent>(), hasLength(1));
      },
    );

    test('close does not wait for paused event consumers', () async {
      final subscription = session.events.listen((_) {});
      addTearDown(subscription.cancel);
      subscription.pause();

      final trace = await session
          .close(terminate: false)
          .timeout(const Duration(seconds: 5));
      expect(trace.request.executable, 'fixture');
      subscription.resume();
      await subscription.cancel();
    });

    test('exit failures are preserved for later waitForExit', () async {
      final failure = StateError('exit boom');
      backend.failExit(failure);
      // Give the failure a chance to surface as unhandled if the session
      // did not install an internal observer at attach time.
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      await expectLater(session.waitForExit(), throwsA(same(failure)));
    });

    test('matches output across arbitrary backend chunks', () async {
      final matchFuture = session.waitForText('Count: 1');

      backend.emitText('Count');
      backend.emitText(': ');
      backend.emitText('1');

      final match = await matchFuture;
      expect(match.start, 0);
      expect(match.end, utf8.encode('Count: 1').length);
      expect(utf8.decode(match.output), 'Count: 1');
      expect(session.outputText, 'Count: 1');
    });

    test(
      'records successful input, resize, output, and exit in order',
      () async {
        await session.sendText('j');
        await session.sendBytes(const <int>[0x03]);
        await session.resize(columns: 40, rows: 12);
        backend.emitText('done');
        await backend.finish(0);

        expect(await session.waitForExit(), 0);
        final trace = await session.close(terminate: false);

        expect(backend.writes, <List<int>>[
          utf8.encode('j'),
          const <int>[0x03],
        ]);
        expect(backend.resizes, const <_Resize>[_Resize(40, 12)]);
        expect(trace.events.map((event) => event.type), <String>[
          'input',
          'input',
          'resize',
          'output',
          'exit',
        ]);
        expect(trace.inputBytes, orderedEquals(<int>[0x6a, 0x03]));
        expect(trace.outputText, 'done');
      },
    );

    test(
      'fails immediately when output closes before a pattern appears',
      () async {
        final wait = session.waitForText('never');
        backend.emitText('partial');
        await backend.finish(0);

        await expectLater(wait, throwsA(isA<PtyOutputClosedException>()));
      },
    );

    test('reports timeout with a raw output snapshot', () async {
      backend.emitText('partial');

      await expectLater(
        session.waitForText(
          'complete',
          timeout: const Duration(milliseconds: 20),
        ),
        throwsA(
          isA<PtyTimeoutException>().having(
            (error) => utf8.decode(error.output),
            'output',
            'partial',
          ),
        ),
      );
    });

    test('emulates the current screen from output chunks', () {
      expect(session.screen.text, '');
      expect(session.screenText(), '');
      expect(session.cellAt(0, 0).char, ' ');

      backend.emitText('he');
      backend.emitText('llo ');
      backend.emitText('\x1b[1;31mworld\x1b[0m');
      expect(session.screenText(), 'hello world');
      expect(session.outputText, contains('\x1b[1;31mworld'));

      final matches = session.findText('world');
      expect(matches, hasLength(1));
      expect(matches.single.row, 0);
      expect(matches.single.column, 6);
      expect(session.cellAt(6, 0).char, 'w');
      expect(session.cellAt(6, 0).style.bold, isTrue);
      expect(session.cellAt(6, 0).style.foreground, const PtyBasicColor(1));

      backend.emitText('\r\x1b[2K\x1b[32mnow\x1b[0m');
      expect(session.screenText(), 'now');
      expect(session.screen, allOf(hasText('now'), isNot(hasText('world'))));
      expect(session.outputText, contains('world'));
    });

    test('resize updates the emulated screen dimensions', () async {
      backend.emitText('abcdef');
      await session.resize(columns: 3, rows: 2);

      expect(session.screen.columns, 3);
      expect(session.screen.rows, 2);
      expect(session.screenText(), 'abc');

      backend.emitText('\r\nX');
      expect(session.screenText(), 'abc\nX');
    });

    test('trace screenSnapshot matches the live session screen', () async {
      backend.emitText('\x1b[31mabc');
      await session.resize(columns: 10, rows: 2);
      backend.emitText('\x1b[0m\r\nxy');

      expect(session.trace.screenSnapshot(), equals(session.screen));
      expect(session.screenText(), 'abc\nxy');
    });

    test('waitForScreenText matches current screen with coordinates', () async {
      final waiting = session.waitForScreenText(
        'Count: 1',
        timeout: const Duration(seconds: 2),
      );
      backend.emitText('Count');
      backend.emitText(': ');
      backend.emitText('\x1b[32m1\x1b[0m');

      final match = await waiting;
      expect(match.row, 0);
      expect(match.column, 0);
      expect(match.endRow, 0);
      expect(match.endColumn, 8);
      expect(match.text, 'Count: 1');
      expect(match.screen.text, 'Count: 1');
      expect(session.cellAt(7, 0).style.foreground, const PtyBasicColor(2));
    });

    test('waitForScreenText sees text already on screen', () async {
      backend.emitText('ready');
      final match = await session.waitForScreenText(
        'ready',
        timeout: const Duration(seconds: 2),
      );
      expect(match.row, 0);
      expect(match.column, 0);
      expect(match.screen.text, 'ready');
    });

    test(
      'waitForScreenText ignores text erased from the current screen',
      () async {
        backend.emitText('old');
        expect((await session.waitForText('old')).start, 0);
        backend.emitText('\x1b[2J\x1b[1;1Hnew');

        expect(session.outputText, contains('old'));
        expect(session.screenText(), 'new');
        expect(session.screen, isNot(hasText('old')));
        await expectLater(
          session.waitForScreenText(
            'old',
            timeout: const Duration(milliseconds: 20),
          ),
          throwsA(
            isA<PtyTimeoutException>()
                .having(
                  (error) => error.operation,
                  'operation',
                  contains('screen'),
                )
                .having((error) => error.screen?.text, 'screen text', 'new'),
          ),
        );
        // Historical waits still see the overwritten output.
        expect((await session.waitForText('old')).start, 0);
      },
    );

    test('waitForScreenText timeout carries the current screen', () async {
      backend.emitText('partial');
      try {
        await session.waitForScreenText(
          'complete',
          timeout: const Duration(milliseconds: 20),
        );
        fail('Expected PtyTimeoutException.');
      } on PtyTimeoutException catch (error) {
        expect(error.operation, contains('screen'));
        expect(error.output, isNotEmpty);
        expect(error.screen, isNotNull);
        expect(error.screen!.text, 'partial');
        expect(error.toString(), contains('current screen'));
      }
    });

    test('waitForScreenText fails when output closes before match', () async {
      final waiting = session.waitForScreenText('never');
      backend.emitText('partial');
      await backend.finish(0);

      await expectLater(
        waiting,
        throwsA(
          isA<PtyOutputClosedException>().having(
            (error) => error.screen?.text,
            'screen',
            'partial',
          ),
        ),
      );
    });

    test('waitForScreenText validates input and closure', () async {
      expect(() => session.waitForScreenText(''), throwsArgumentError);
      expect(
        () => session.waitForScreenText('x', timeout: Duration.zero),
        throwsArgumentError,
      );

      await session.close(terminate: false);
      expect(session.screen.text, '');
      expect(
        () => session.waitForScreenText('x'),
        throwsA(isA<PtySessionClosedException>()),
      );
    });

    test('waitForCell succeeds once the cell matches', () async {
      final waiting = session.waitForCell(
        0,
        1,
        hasCell(char: 'Z', foreground: const PtyBasicColor(2), bold: true),
        timeout: const Duration(seconds: 2),
      );
      backend.emitText('\x1b[2;1H\x1b[1;32mZ\x1b[0m');

      final match = await waiting;
      expect(match.x, 0);
      expect(match.y, 1);
      expect(match.cell.char, 'Z');
      expect(match.cell.style.bold, isTrue);
      expect(match.cell.style.foreground, const PtyBasicColor(2));
      expect(match.screen.text, '\nZ');
    });

    test('waitForCell sees a cell already on screen', () async {
      backend.emitText('ready');
      final match = await session.waitForCell(
        0,
        0,
        hasCell(char: 'r', foreground: isNull),
        timeout: const Duration(seconds: 2),
      );
      expect(match.cell.char, 'r');
      expect(match.screen.text, 'ready');
    });

    test('waitForCell timeout carries screen and cell diagnostics', () async {
      backend.emitText('\x1b[1;31mA');
      try {
        await session.waitForCell(
          0,
          0,
          hasCell(char: 'B', foreground: const PtyBasicColor(2), bold: true),
          timeout: const Duration(milliseconds: 20),
        );
        fail('Expected PtyTimeoutException.');
      } on PtyTimeoutException catch (error) {
        expect(error.operation, contains('cell (0, 0)'));
        expect(error.detail, isNotNull);
        final detail = error.detail!;
        expect(
          detail,
          contains(
            'expected a cell with char="B", foreground=basic(2), bold=true',
          ),
        );
        expect(detail, contains('actual cell (0, 0)'));
        expect(detail, contains('char="A"'));
        expect(detail, contains('style=TerminalScreenStyle(fg=basic(1), bold)'));
        expect(error.screen, isNotNull);
        expect(error.screen!.text, 'A');
        expect(error.toString(), contains(detail));
        expect(error.toString(), contains('current screen'));
        expect(error.toString(), isNot(contains('\x1b')));
      }
    });

    test('waitForCell fails when output closes before match', () async {
      final waiting = session.waitForCell(0, 0, hasCell(char: 'Z'));
      backend.emitText('partial');
      await backend.finish(0);

      await expectLater(
        waiting,
        throwsA(
          isA<PtyOutputClosedException>()
              .having((error) => error.screen?.text, 'screen', 'partial')
              .having(
                (error) => error.waitingFor,
                'waitingFor',
                contains('cell (0, 0)'),
              )
              .having(
                (error) => error.toString(),
                'message',
                contains('cell (0, 0)'),
              ),
        ),
      );
    });

    test('waitForCell validates coordinates, timeout, and closure', () async {
      expect(
        () => session.waitForCell(-1, 0, hasCell(char: 'A')),
        throwsRangeError,
      );
      expect(
        () => session.waitForCell(0, -1, hasCell(char: 'A')),
        throwsRangeError,
      );
      expect(
        () => session.waitForCell(
          0,
          0,
          hasCell(char: 'A'),
          timeout: Duration.zero,
        ),
        throwsArgumentError,
      );

      await session.close(terminate: false);
      expect(
        () => session.waitForCell(0, 0, hasCell(char: 'A')),
        throwsA(isA<PtySessionClosedException>()),
      );
    });
  });

  group('PtyTrace', () {
    test('round-trips JSONL and preserves raw bytes', () {
      final request = PtySpawnRequest(
        executable: 'dart',
        arguments: const <String>['run', 'example.dart'],
        workingDirectory: '/workspace',
        environment: const <String, String>{'TOKEN': 'do-not-serialize'},
        columns: 100,
        rows: 30,
      );
      final trace = PtyTrace(
        request: request,
        events: <PtyEvent>[
          PtyOutputEvent(
            elapsed: const Duration(microseconds: 10),
            bytes: const <int>[0x1b, 0x5b, 0x32, 0x4a],
          ),
          PtyInputEvent(
            elapsed: const Duration(microseconds: 20),
            bytes: const <int>[0x03],
          ),
          const PtyResizeEvent(
            elapsed: Duration(microseconds: 30),
            columns: 40,
            rows: 12,
          ),
          const PtyExitEvent(elapsed: Duration(microseconds: 40), exitCode: 0),
        ],
      );

      final encoded = trace.toJsonLines();
      final decoded = PtyTrace.fromJsonLines(encoded);

      expect(encoded, isNot(contains('do-not-serialize')));
      expect(decoded.request.executable, 'dart');
      expect(decoded.request.arguments, <String>['run', 'example.dart']);
      expect(decoded.request.workingDirectory, '/workspace');
      expect(decoded.request.environment, isNull);
      expect(decoded.request.columns, 100);
      expect(decoded.request.rows, 30);
      expect(decoded.outputBytes, orderedEquals(<int>[0x1b, 0x5b, 0x32, 0x4a]));
      expect(decoded.inputBytes, orderedEquals(<int>[0x03]));
      expect(decoded.events.map((event) => event.type), <String>[
        'output',
        'input',
        'resize',
        'exit',
      ]);
      expect(decoded.duration, const Duration(microseconds: 40));
    });

    test('screenSnapshot replays output and resize events in order', () {
      final trace = PtyTrace(
        request: PtySpawnRequest(executable: 'dart', columns: 6, rows: 2),
        events: <PtyEvent>[
          PtyOutputEvent(
            elapsed: const Duration(microseconds: 1),
            bytes: utf8.encode('abcd'),
          ),
          const PtyResizeEvent(
            elapsed: Duration(microseconds: 2),
            columns: 3,
            rows: 2,
          ),
          PtyOutputEvent(
            elapsed: const Duration(microseconds: 3),
            bytes: utf8.encode('\r\nX'),
          ),
          PtyInputEvent(
            elapsed: const Duration(microseconds: 4),
            bytes: const <int>[0x03],
          ),
          const PtyExitEvent(elapsed: Duration(microseconds: 5), exitCode: 0),
        ],
      );

      final snapshot = trace.screenSnapshot();
      expect(snapshot.columns, 3);
      expect(snapshot.rows, 2);
      expect(snapshot.text, 'abc\nX');
      expect(trace.screenSnapshot(), equals(snapshot));
    });

    test('screenSnapshot replays across JSONL round-trip and chunk splits', () {
      final trace = PtyTrace(
        request: PtySpawnRequest(executable: 'dart', columns: 12, rows: 3),
        events: <PtyEvent>[
          PtyOutputEvent(
            elapsed: const Duration(microseconds: 1),
            bytes: utf8.encode('ab\x1b[3'),
          ),
          PtyOutputEvent(
            elapsed: const Duration(microseconds: 2),
            bytes: utf8.encode('1mcd\x1b[0m'),
          ),
          const PtyResizeEvent(
            elapsed: Duration(microseconds: 3),
            columns: 8,
            rows: 2,
          ),
          PtyOutputEvent(
            elapsed: const Duration(microseconds: 4),
            bytes: utf8.encode('\r\n界!'),
          ),
        ],
      );

      final decoded = PtyTrace.fromJsonLines(trace.toJsonLines());
      final live = trace.screenSnapshot();
      final replayed = decoded.screenSnapshot();
      expect(live.text, 'abcd\n界!');
      expect(replayed, equals(live));
      expect(replayed.columns, 8);
      expect(replayed.rows, 2);
      expect(replayed.cellAt(2, 0).style.foreground, const PtyBasicColor(1));
      expect(replayed.cellAt(0, 1).char, '界');
      expect(replayed.cellAt(0, 1).width, 2);
      expect(replayed.cellAt(1, 1).width, 0);
    });
  });
}

final class _FakePtyBackend implements PtyBackend {
  final StreamController<Uint8List> _outputController =
      StreamController<Uint8List>(sync: true);
  final Completer<int> _exitCompleter = Completer<int>();

  final List<List<int>> writes = <List<int>>[];
  final List<_Resize> resizes = <_Resize>[];

  /// When set, [write] waits for this completer before recording.
  Completer<void>? writeGate;

  bool _outputClosed = false;
  bool _closed = false;

  @override
  Stream<Uint8List> get output => _outputController.stream;

  @override
  Future<int> get exitCode => _exitCompleter.future;

  void emitText(String text) {
    _outputController.add(Uint8List.fromList(utf8.encode(text)));
  }

  void failExit(Object error) {
    if (!_exitCompleter.isCompleted) {
      _exitCompleter.completeError(error);
    }
  }

  Future<void> finish(int exitCode) async {
    if (!_exitCompleter.isCompleted) {
      _exitCompleter.complete(exitCode);
    }
    await _closeOutput();
  }

  @override
  Future<void> write(Uint8List bytes) async {
    _ensureOpen();
    await writeGate?.future;
    writes.add(List<int>.unmodifiable(bytes));
  }

  @override
  Future<void> resize({required int columns, required int rows}) async {
    _ensureOpen();
    resizes.add(_Resize(columns, rows));
  }

  @override
  Future<void> kill() async {
    if (_closed) {
      return;
    }
    await finish(143);
  }

  @override
  Future<void> close() async {
    if (_closed) {
      return;
    }
    _closed = true;
    if (!_exitCompleter.isCompleted) {
      _exitCompleter.complete(0);
    }
    await _closeOutput();
  }

  Future<void> _closeOutput() async {
    if (_outputClosed) {
      return;
    }
    _outputClosed = true;
    await _outputController.close();
  }

  void _ensureOpen() {
    if (_closed) {
      throw StateError('Fake PTY backend is closed.');
    }
  }
}

final class _Resize {
  const _Resize(this.columns, this.rows);

  final int columns;
  final int rows;

  @override
  bool operator ==(Object other) =>
      other is _Resize && other.columns == columns && other.rows == rows;

  @override
  int get hashCode => Object.hash(columns, rows);

  @override
  String toString() => '_Resize($columns, $rows)';
}
