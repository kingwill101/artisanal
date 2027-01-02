import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;

import 'package:test/test.dart';

/// Regression test: a program that quits via Cmd.quit() must let the
/// process exit. Program._setupSignalHandlers used to install SIGTERM/
/// SIGHUP watches twice on the stdio path, overwriting the subscription
/// fields and leaking the first watches; a leaked ProcessSignal watch
/// keeps the isolate's event loop alive, so `dart run` apps hung on
/// exit and needed ^C.
///
/// Runs the app in a subprocess because the leak only manifests as the
/// host process failing to terminate (and signal watches must not be
/// installed in the test runner itself).
void main() {
  test(
    'quitting process exits instead of hanging on leaked signal watches',
    () async {
      // Platform.script points into the test runner's temp kernel dir,
      // so resolve the fixture from the working directory instead:
      // package root when run inside pkgs/artisanal, repo root when
      // run via `dart test pkgs/artisanal` from the workspace root.
      io.File? script;
      var dir = io.Directory.current;
      for (var depth = 0; depth < 4 && script == null; depth++) {
        for (final rel in [
          'test/tui/fixtures/program_exit_probe.dart',
          'pkgs/artisanal/test/tui/fixtures/program_exit_probe.dart',
        ]) {
          final candidate = io.File('${dir.path}/$rel');
          if (await candidate.exists()) {
            script = candidate;
            break;
          }
        }
        dir = dir.parent;
      }
      expect(script, isNotNull, reason: 'exit probe fixture not found');
      final scriptFile = script!;

      final process = await io.Process.start(io.Platform.resolvedExecutable, [
        scriptFile.path,
      ]);
      final stdout = StringBuffer();
      unawaited(
        process.stdout
            .transform(utf8.decoder)
            .listen(stdout.write, onError: (_, _) {})
            .asFuture<void>()
            .catchError((_) {}),
      );
      final stderr = StringBuffer();
      unawaited(
        process.stderr
            .transform(utf8.decoder)
            .listen(stderr.write, onError: (_, _) {})
            .asFuture<void>()
            .catchError((_) {}),
      );

      try {
        final deadline = DateTime.now().add(const Duration(minutes: 2));
        while (!stdout.toString().contains('exit probe')) {
          if (DateTime.now().isAfter(deadline)) {
            fail('child never rendered: $stdout stderr: $stderr');
          }
          await Future<void>.delayed(const Duration(milliseconds: 25));
        }

        process.stdin.write('q');
        await process.stdin.flush();

        final exitCode = await process.exitCode.timeout(
          const Duration(seconds: 15),
        );
        expect(
          stderr.toString(),
          contains('MAIN_RETURNED'),
          reason: 'runProgram should complete after q',
        );
        expect(exitCode, 0, reason: 'process should exit cleanly after q');
      } on TimeoutException {
        fail(
          'process did not exit after q '
          '(stdout so far: $stdout; stderr: $stderr)',
        );
      } finally {
        // The child should already have exited; ensure no orphan leaks
        // into the test run if an assertion above failed first.
        try {
          io.Process.killPid(process.pid, io.ProcessSignal.sigkill);
        } catch (_) {}
      }
    },
    timeout: const Timeout(Duration(minutes: 3)),
    skip: io.Platform.isWindows
        ? 'SIGTERM/SIGHUP watching is unsupported on Windows'
        : false,
  );
}
