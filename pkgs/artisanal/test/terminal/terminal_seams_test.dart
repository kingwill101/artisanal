import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;

import 'package:artisanal/src/terminal/backend.dart';
import 'package:artisanal/src/terminal/terminal.dart' show StringTerminal;
import 'package:artisanal/src/tui/cmd.dart';
import 'package:artisanal/src/tui/model.dart';
import 'package:artisanal/src/tui/msg.dart';
import 'package:artisanal/src/tui/program.dart';
import 'package:artisanal/src/tui/program_option.dart';
import 'package:test/test.dart';

void main() {
  group('TerminalBridge dispose', () {
    test('dispose closes terminal input and disposes backend', () async {
      final bridge = TerminalBridge();
      final inputDone = expectLater(bridge.terminal.input, emitsDone);

      bridge.dispose();

      await inputDone;
      expect(bridge.isDisposed, isTrue);
      expect(bridge.backend.isDisposed, isTrue);
      // Late host input is dropped, not thrown.
      bridge.addInput([113]);
    });
  });

  group('ProgramHost single-use backends', () {
    test('backend second bind after dispose throws', () {
      final backend = EmbeddedTerminalBackend(output: (_) {});
      final host = ProgramHost.backend(backend);
      final binding = host.bind(ProgramConfig.resolve());
      expect(binding.terminal, isA<BackendTerminal>());

      binding.terminal?.dispose();
      expect(backend.isDisposed, isTrue);
      expect(
        () => host.bind(ProgramConfig.resolve()),
        throwsA(isA<StateError>()),
      );
    });

    test('already-disposed backend throws on first bind', () {
      final backend = EmbeddedTerminalBackend(output: (_) {})..dispose();
      expect(
        () => ProgramHost.backend(backend).bind(ProgramConfig.resolve()),
        throwsA(isA<StateError>()),
      );
    });

    test('bridge binding onClose disposes the bridge', () async {
      final bridge = TerminalBridge();
      final binding = ProgramHost.bridge(bridge).bind(ProgramConfig.resolve());
      expect(binding.onClose, isNotNull);

      await binding.onClose!();
      expect(bridge.isDisposed, isTrue);
      expect(
        () => ProgramHost.bridge(bridge).bind(ProgramConfig.resolve()),
        throwsA(isA<StateError>()),
      );
    });
  });

  group('split host backend lifecycle', () {
    test(
      'split host with backend control receives resize and shutdown',
      () async {
        final backend = EmbeddedTerminalBackend(output: (_) {});
        final control = BackendTerminal(backend);
        final output = StringTerminal();
        final received = <Msg>[];
        var initialized = false;

        final model = _RecordingModel((msg) {
          received.add(msg);
          if (msg is WindowSizeMsg) initialized = true;
          if (msg is InterruptMsg) return Cmd.quit();
          return null;
        });

        final runFuture = runProgram(
          model,
          options: [.inline(), .signalHandlers(false)],
          host: ProgramHost.split(control: control, output: output),
        );

        await _waitUntil(() => initialized);
        backend.notifySizeChanged((width: 120, height: 33));
        await _waitUntil(
          () => received.any(
            (msg) =>
                msg is WindowSizeMsg && msg.width == 120 && msg.height == 33,
          ),
        );

        backend.requestShutdown();
        await runFuture.timeout(const Duration(seconds: 5));

        expect(received.whereType<InterruptMsg>(), isNotEmpty);
      },
    );
  });

  // Both sessions use the default shutdown path: session 1's cleanup
  // shuts shared stdin down, session 2 must restart it (the UV shared
  // stream spawns a fresh stdin worker isolate; the main isolate never
  // listens to dart:io stdin itself).
  test(
    'sequential stdio sessions both restart shared stdin',
    () async {
      io.File? script;
      var dir = io.Directory.current;
      for (var depth = 0; depth < 4 && script == null; depth++) {
        for (final rel in [
          'test/tui/fixtures/sequential_sessions_probe.dart',
          'pkgs/artisanal/test/tui/fixtures/sequential_sessions_probe.dart',
        ]) {
          final candidate = io.File('${dir.path}/$rel');
          if (await candidate.exists()) {
            script = candidate;
            break;
          }
        }
        dir = dir.parent;
      }
      expect(script, isNotNull, reason: 'sequential probe not found');

      final process = await io.Process.start(io.Platform.resolvedExecutable, [
        script!.path,
      ]);
      final stdout = StringBuffer();
      final stderr = StringBuffer();
      unawaited(
        process.stdout
            .transform(utf8.decoder)
            .listen(stdout.write, onError: (_, _) {})
            .asFuture<void>()
            .catchError((_) {}),
      );
      unawaited(
        process.stderr
            .transform(utf8.decoder)
            .listen(stderr.write, onError: (_, _) {})
            .asFuture<void>()
            .catchError((_) {}),
      );

      int occurrences(String haystack, String needle) {
        var count = 0;
        var from = 0;
        while (true) {
          final at = haystack.indexOf(needle, from);
          if (at < 0) return count;
          count++;
          from = at + needle.length;
        }
      }

      Future<void> waitUntil(bool Function() done, String what) async {
        final deadline = DateTime.now().add(const Duration(minutes: 2));
        while (!done()) {
          if (DateTime.now().isAfter(deadline)) {
            fail(
              'child never reached $what (stdout: $stdout; stderr: $stderr)',
            );
          }
          await Future<void>.delayed(const Duration(milliseconds: 25));
        }
      }

      Future<void> sendQ() async {
        process.stdin.write('q');
        await process.stdin.flush();
      }

      try {
        await waitUntil(
          () => occurrences(stdout.toString(), 'sequential probe') >= 1,
          'session 1 render',
        );
        await sendQ();
        await waitUntil(
          () => stderr.toString().contains('SESSION1_DONE'),
          'session 1 done',
        );

        await waitUntil(
          () => occurrences(stdout.toString(), 'sequential probe') >= 2,
          'session 2 render',
        );
        await sendQ();

        final exitCode = await process.exitCode.timeout(
          const Duration(seconds: 20),
        );
        expect(stderr.toString(), contains('SESSION2_DONE'));
        expect(exitCode, 0);
      } on TimeoutException {
        fail('child did not exit (stdout: $stdout; stderr: $stderr)');
      } finally {
        try {
          io.Process.killPid(process.pid, io.ProcessSignal.sigkill);
        } catch (_) {}
      }
    },
    timeout: const Timeout(Duration(minutes: 3)),
    skip: io.Platform.isWindows
        ? 'subprocess stdio probe; POSIX stdin semantics under test'
        : false,
  );
}

Future<void> _waitUntil(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 5),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('Timed out waiting for test condition');
    }
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

class _RecordingModel extends Model {
  _RecordingModel(this._onUpdate);

  final Cmd? Function(Msg msg) _onUpdate;

  @override
  (Model, Cmd?) update(Msg msg) => (this, _onUpdate(msg));

  @override
  String view() => 'split probe';
}
