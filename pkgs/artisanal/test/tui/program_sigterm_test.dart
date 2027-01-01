import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;

import 'package:test/test.dart';

/// Regression test: SIGTERM must take the graceful quit path so program
/// teardown runs (mouse reporting disabled and flushed). Without a
/// SIGTERM watcher the default action kills the process instantly,
/// leaking terminal modes into the shell (mouse-move sequences typed
/// as shell commands after exit).
///
/// Runs the app in a subprocess because delivering SIGTERM to the test
/// runner's own process would kill the runner when no watcher is
/// installed yet.
void main() {
  for (final (name, signal) in [
    ('SIGTERM', io.ProcessSignal.sigterm),
    ('SIGHUP', io.ProcessSignal.sighup),
  ]) {
    test(
      '$name disables mouse reporting during teardown',
      () async {
        // Platform.script points into the test runner's temp kernel dir,
        // so resolve the fixture from the working directory instead:
        // package root when run inside pkgs/artisanal, repo root when
        // run via `dart test pkgs/artisanal` from the workspace root.
        io.File? script;
        var dir = io.Directory.current;
        for (var depth = 0; depth < 4 && script == null; depth++) {
          for (final rel in [
            'test/tui/fixtures/sigterm_app.dart',
            'pkgs/artisanal/test/tui/fixtures/sigterm_app.dart',
          ]) {
            final candidate = io.File('${dir.path}/$rel');
            if (await candidate.exists()) {
              script = candidate;
              break;
            }
          }
          dir = dir.parent;
        }
        expect(script, isNotNull, reason: 'sigterm fixture not found');
        final scriptFile = script!;

        final process = await io.Process.start(io.Platform.resolvedExecutable, [
          scriptFile.path,
        ]);
        final output = StringBuffer();
        final stdoutDone = process.stdout
            .transform(utf8.decoder)
            .listen(output.write)
            .asFuture<void>();
        // Capture stderr so a child startup failure is diagnosable
        // from the failure message instead of a silent timeout.
        final stderr = StringBuffer();
        unawaited(
          process.stderr
              .transform(utf8.decoder)
              .listen(stderr.write)
              .asFuture<void>()
              .catchError((_) {}),
        );

        try {
          // Wait until the child is up and signal handlers are installed
          // (READY prints just before run() starts; handlers install
          // during setup, so add a grace delay after it).
          // Cold compilation of the fixture can exceed the default test
          // timeout. Keep the post-signal teardown deadline independent.
          final deadline = DateTime.now().add(const Duration(minutes: 2));
          while (!output.toString().contains('READY')) {
            if (DateTime.now().isAfter(deadline)) {
              fail('child never became ready: $output stderr: $stderr');
            }
            await Future<void>.delayed(const Duration(milliseconds: 25));
          }
          await Future<void>.delayed(const Duration(milliseconds: 300));

          io.Process.killPid(process.pid, signal);
          final exitCode = await process.exitCode.timeout(
            const Duration(seconds: 10),
          );
          await stdoutDone.timeout(const Duration(seconds: 5));

          expect(exitCode, 0);
          expect(
            output.toString(),
            contains('MOUSE_DISABLE_CALLED=true'),
            reason: 'teardown must disable all-motion mouse reporting',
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
          ? 'Signal watching is unsupported on Windows'
          : false,
    );
  }
}
