import 'dart:io';

import 'package:artisanal_editor/src/debug/editor_debug_service.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

/// Locates a CodeLLDB adapter binary: `$ARTISANAL_CODELDB` or
/// `codelldb` on PATH. Null when unavailable.
String? _findCodelldb() {
  final env = Platform.environment['ARTISANAL_CODELDB'];
  if (env != null && File(env).existsSync()) return env;
  final byPath = Process.runSync('which', ['codelldb']);
  if (byPath.exitCode == 0) {
    final path = '${byPath.stdout}'.trim();
    if (path.isNotEmpty) return path;
  }
  return null;
}

bool _clangAvailable() {
  try {
    return Process.runSync('clang', ['--version']).exitCode == 0;
  } catch (_) {
    return false;
  }
}

/// Arguments CodeLLDB needs outside a VS Code extension host:
/// `--liblldb` pointing at its bundled LLDB when that layout is
/// present (VSIX `adapter/` + `lldb/` siblings).
List<String> _codelldbArgs(String codelldbPath) {
  final liblldb = p.join(
    p.dirname(p.dirname(codelldbPath)),
    'lldb',
    'lib',
    'liblldb.dylib',
  );
  return File(liblldb).existsSync() ? ['--liblldb', liblldb] : const [];
}

/// End-to-end proof of the DAP *protocol* `restart` request against
/// a real adapter that advertises `supportsRestartRequest`
/// (CodeLLDB): the debuggee must stop at a breakpoint, restart via
/// the protocol request, and stop again — with the program's file
/// side effect proving it actually ran twice. Skipped when no
/// capable adapter (or clang) is available.
void main() {
  test(
    'protocol restart reruns the debuggee (CodeLLDB)',
    () async {
      final codelldb = _findCodelldb()!;
      final sandbox = await Directory.systemTemp.createTemp('dbg-restart-');
      addTearDown(() async => sandbox.delete(recursive: true));
      final sourcePath = p.join(sandbox.path, 'main.c');
      await File(sourcePath).writeAsString(
        '#include <stdio.h>\n'
        'int main(void) {\n'
        '  FILE *f = fopen("counter.txt", "a");\n'
        '  fputs("run\\n", f);\n'
        '  fclose(f);\n'
        '  int x = 41;\n'
        '  printf("%d\\n", x);\n'
        '  return 0;\n'
        '}\n',
      );
      final programPath = p.join(sandbox.path, 'prog');
      final compile = Process.runSync('clang', [
        '-g',
        '-O0',
        sourcePath,
        '-o',
        programPath,
      ]);
      expect(compile.exitCode, 0, reason: '${compile.stderr}');

      final counter = File(p.join(sandbox.path, 'counter.txt'));
      Future<int> runCount() async => counter.existsSync()
          ? (await counter.readAsString()).split('\n').where((l) => l == 'run').length
          : 0;

      final service = await EditorDebugService.start(
        command: codelldb,
        args: _codelldbArgs(codelldb),
      );
      addTearDown(service.dispose);

      final stopped = <DebugSessionEvent>[];
      service.events.listen((event) {
        if (event.kind == DebugEventKind.stopped) stopped.add(event);
      });
      Future<void> waitStopped(int count) async {
        for (var i = 0; i < 300 && stopped.length < count; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 200));
        }
        expect(
          stopped.length,
          greaterThanOrEqualTo(count),
          reason: 'expected stop #$count',
        );
      }

      await service.initialize(adapterId: 'codelldb');
      expect(
        service.supportsRestartRequest,
        isTrue,
        reason: 'CodeLLDB should advertise restart support',
      );

      const launchExtra = {
        'type': 'codelldb',
        'console': 'internalConsole',
      };
      service
          .launch(
            program: programPath,
            cwd: sandbox.path,
            extraArguments: launchExtra,
          )
          .ignore();
      await service.waitForInitialized();
      await service.setBreakpoints(sourcePath, const [6]);
      await service.configurationDone();
      await waitStopped(1);
      expect(await runCount(), 1);

      // Protocol restart on the same session: re-initialize, redo
      // breakpoint configuration, and the program must run again
      // and stop at the breakpoint a second time.
      await service.restart();
      await service.waitForInitialized();
      await service.setBreakpoints(sourcePath, const [6]);
      await service.configurationDone();
      await waitStopped(2);
      expect(await runCount(), 2);
    },
    skip:
        _findCodelldb() == null || !_clangAvailable()
        ? 'codelldb/clang unavailable'
        : false,
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
