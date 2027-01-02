import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;

import 'package:test/test.dart';
import 'package:ultraviolet/src/uv/uv.dart';

Future<void> _pump() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

Future<io.ProcessResult> _runProbe(
  String relPath, {
  Duration timeout = const Duration(seconds: 20),
}) async {
  io.File? script;
  var dir = io.Directory.current;
  for (var depth = 0; depth < 4 && script == null; depth++) {
    for (final rel in [
      'test/support/$relPath',
      'pkgs/ultraviolet/test/support/$relPath',
    ]) {
      final candidate = io.File('${dir.path}/$rel');
      if (await candidate.exists()) {
        script = candidate;
        break;
      }
    }
    dir = dir.parent;
  }
  expect(script, isNotNull, reason: 'probe fixture $relPath not found');
  final process = await io.Process.start(io.Platform.resolvedExecutable, [
    script!.path,
  ]);
  final stderr = StringBuffer();
  final stdout = StringBuffer();
  unawaited(
    process.stderr
        .transform(utf8.decoder)
        .listen(stderr.write, onError: (_, _) {})
        .asFuture<void>()
        .catchError((_) {}),
  );
  unawaited(
    process.stdout
        .transform(utf8.decoder)
        .listen(stdout.write, onError: (_, _) {})
        .asFuture<void>()
        .catchError((_) {}),
  );
  try {
    final exitCode = await process.exitCode.timeout(timeout);
    return io.ProcessResult(
      process.pid,
      exitCode,
      stdout.toString(),
      stderr.toString(),
    );
  } on TimeoutException {
    process.kill(io.ProcessSignal.sigkill);
    fail('probe $relPath did not exit (stderr: $stderr)');
  }
}

void main() {
  group('CancelReader restart', () {
    test('start after cancel resumes reading', () async {
      final source = StreamController<List<int>>.broadcast();
      addTearDown(source.close);
      final reader = CancelReader(source.stream);
      final received = <int>[];
      final sub = reader.stream.listen((d) => received.addAll(d));
      addTearDown(sub.cancel);

      reader.start();
      source.add([1]);
      await Future<void>.delayed(Duration.zero);
      await reader.cancel();
      expect(reader.isCanceled, isTrue);

      reader.start();
      expect(reader.isCanceled, isFalse);
      source.add([2]);
      await Future<void>.delayed(Duration.zero);
      expect(received, equals([1, 2]));
      await reader.close();
    });

    test('start after close resumes reading', () async {
      final source = StreamController<List<int>>.broadcast();
      addTearDown(source.close);
      final reader = CancelReader(source.stream);

      reader.start();
      await reader.close();

      reader.start();
      final received = <int>[];
      final sub = reader.stream.listen((d) => received.addAll(d));
      addTearDown(sub.cancel);
      source.add([7]);
      await _pump();
      expect(received, equals([7]));
      await sub.cancel();
      await reader.close();
    });
  });

  group('TerminalReader restart', () {
    test('start after close decodes again', () async {
      final source = StreamController<List<int>>.broadcast();
      addTearDown(source.close);
      final reader = TerminalReader(CancelReader(source.stream));

      final first = <Object?>[];
      final sub1 = reader.events.listen(first.add);
      reader.start();
      source.add('a'.codeUnits);
      await Future<void>.delayed(Duration.zero);
      await sub1.cancel();
      await reader.close();

      reader.start();
      final second = <Object?>[];
      final sub2 = reader.events.listen(second.add);
      source.add('b'.codeUnits);
      await _pump();
      expect(first.length, 1);
      expect(second.length, 1);
      await sub2.cancel();
      await reader.close();
    });
  });

  test('SizeNotifier double-start then stop allows exit', () async {
    final result = await _runProbe('size_notifier_probe.dart');
    expect(result.exitCode, 0);
    expect(result.stderr, contains('SIZE_NOTIFIER_DONE'));
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('default Terminal stop allows clean exit', () async {
    final result = await _runProbe('terminal_stop_probe.dart');
    expect(result.exitCode, 0);
    expect(result.stderr, contains('TERMINAL_STOP_DONE'));
  }, timeout: const Timeout(Duration(minutes: 2)));

  test(
    'default Terminal starts twice sequentially after stop',
    () async {
      // Generous: JIT compile plus two worker-isolate spawns.
      final result = await _runProbe(
        'terminal_sequential_probe.dart',
        timeout: const Duration(seconds: 90),
      );
      expect(result.exitCode, 0);
      expect(result.stderr, contains('TERMINAL_SESSION1_DONE'));
      expect(result.stderr, contains('TERMINAL_SESSION2_DONE'));
      expect(result.stderr, contains('TERMINAL_SEQUENTIAL_DONE'));
    },
    timeout: const Timeout(Duration(minutes: 2)),
    skip: io.Platform.isWindows
        ? 'POSIX stdin restart semantics under test; Windows rides the '
              'native CONIN reader instead'
        : false,
  );
}
