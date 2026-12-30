@Tags(['native-pty'])
library;

import 'dart:io';

import 'package:artisanal_test/artisanal_test.dart';
import 'package:test/test.dart';

/// Locates the fixture regardless of whether the test runner's working
/// directory is the workspace root or this package's directory.
String _fixturePath() {
  var dir = Directory.current;
  while (true) {
    for (final sub in [
      'test/fixtures/echo_app.dart',
      'pkgs/artisanal_test/test/fixtures/echo_app.dart',
    ]) {
      final candidate = File('${dir.path}/$sub');
      if (candidate.existsSync()) return candidate.absolute.path;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError('Could not locate test/fixtures/echo_app.dart');
    }
    dir = parent;
  }
}

void main() {
  test(
    'spawns a real process, exchanges bytes, resizes, and records a trace',
    () async {
      final harness = PtyHarness(backendFactory: Pty2Backend.spawn);
      final session = await harness.spawn(
        PtySpawnRequest(
          executable: Platform.resolvedExecutable,
          arguments: [_fixturePath()],
          columns: 80,
          rows: 24,
        ),
      );
      addTearDown(() async {
        try {
          await session.close();
        } catch (_) {
          // Already closed by the test body.
        }
      });

      try {
        await session.waitForText(
          'ready',
          timeout: const Duration(seconds: 15),
        );
        // CRLF: ConPTY only submits the line on CR (Enter); Unix PTYs
        // translate CR to NL via ICRNL, so this works on both.
        await session.sendText('hello\r\n');
        await session.waitForText(
          'echo: hello',
          timeout: const Duration(seconds: 15),
        );
        // Strictly stronger than the historical substring wait above: the
        // echoed line must also be present on the current emulated screen.
        expect(session.screen, allOf(hasText('ready'), hasText('echo: hello')));
      } on PtyTimeoutException {
        // Surface what the child actually emitted (e.g. platform-specific
        // startup errors) instead of only the timeout summary.
        print('captured output:\n${session.outputText}');
        rethrow;
      }
      // A multibyte character split across writes must arrive intact:
      // the adapter decodes writes incrementally instead of per chunk.
      await session.sendBytes([0xC3]);
      await session.sendBytes([0xA9, 0x0D, 0x0A]); // completes 'é' + CRLF
      await session.waitForText(
        'echo: é',
        timeout: const Duration(seconds: 15),
      );

      // Invalid UTF-8 input is replaced, not thrown as an uncaught
      // asynchronous error from the decoder stream.
      await session.sendBytes([0xFF, 0x0D, 0x0A]);
      await session.waitForText(
        'echo: \uFFFD',
        timeout: const Duration(seconds: 15),
      );

      await session.resize(columns: 40, rows: 10);
      await session.sendText('quit\r\n');

      final exitCode = await session.waitForExit(
        timeout: const Duration(seconds: 15),
      );
      // pty2 reports -1 when the host process already reaped the child
      // (waitpid ECHILD), which happens under `dart test` on Unix; the
      // same flow in a plain Dart program reports the real code (0).
      // The exit event itself is asserted below via the trace.
      expect(exitCode, anyOf(0, -1));
      expect(session.outputText, contains('echo: hello'));

      final trace = session.trace;
      expect(trace.events.whereType<PtyInputEvent>(), isNotEmpty);
      expect(trace.events.whereType<PtyOutputEvent>(), isNotEmpty);
      expect(trace.events.whereType<PtyResizeEvent>().single.columns, 40);
      expect(
        trace.events.whereType<PtyExitEvent>().single.exitCode,
        anyOf(0, -1),
      );
    },
    timeout: const Timeout(Duration(seconds: 60)),
  );

  test('close completes without an output subscriber', () async {
    // A caller may use the backend directly from spawn() and close it
    // without ever listening to output; close must not depend on a
    // consumer draining the output controller.
    final backend = await Pty2Backend.spawn(
      PtySpawnRequest(
        executable: Platform.resolvedExecutable,
        arguments: [_fixturePath()],
        columns: 80,
        rows: 24,
      ),
    );
    await backend.close().timeout(const Duration(seconds: 10));
  }, timeout: const Timeout(Duration(seconds: 60)));
}
