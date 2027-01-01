import 'dart:async';

import 'package:artisanal/tui.dart';
import 'package:test/test.dart';

class _Ready extends Msg {
  const _Ready();
}

class _Model implements Model {
  _Model(this.ready);

  final Completer<void> ready;

  @override
  Cmd? init() => Cmd.message(const _Ready());

  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg is _Ready && !ready.isCompleted) ready.complete();
    return (this, null);
  }

  @override
  Object view() => 'target-fps';
}

void main() {
  group('renderer target FPS wiring', () {
    test('FullScreenTuiRenderer reports configured fps as target', () {
      final renderer = FullScreenTuiRenderer(
        terminal: StringTerminal(terminalWidth: 40, terminalHeight: 8),
        options: const TuiRendererOptions(fps: 30),
      );
      expect(renderer.metrics!.targetFps, 30.0);
    });

    test('InlineTuiRenderer reports configured fps as target', () {
      final renderer = InlineTuiRenderer(
        terminal: StringTerminal(terminalWidth: 40, terminalHeight: 8),
        options: const TuiRendererOptions(fps: 24, altScreen: false),
      );
      expect(renderer.metrics!.targetFps, 24.0);
    });

    test('UltravioletTuiRenderer reports configured fps as target', () {
      final renderer = UltravioletTuiRenderer(
        terminal: StringTerminal(terminalWidth: 40, terminalHeight: 8),
        options: const TuiRendererOptions(fps: 45, altScreen: false),
      );
      renderer.initialize();
      expect(renderer.metrics, isNotNull);
      expect(renderer.metrics!.targetFps, 45.0);
    });

    test(
      'Program applies resolved fps to the active renderer metrics',
      () async {
        final ready = Completer<void>();
        final terminal = StringTerminal(terminalWidth: 40, terminalHeight: 8);
        final renderer = UltravioletTuiRenderer(
          terminal: terminal,
          options: const TuiRendererOptions(fps: 60, altScreen: false),
        );
        final program = Program(
          _Model(ready),
          terminal: terminal,
          renderer: renderer,
          legacyOptions: const ProgramOptions(
            fps: 30,
            altScreen: false,
            startupProbes: false,
            metricsInterval: Duration.zero,
          ),
        );
        final run = program.run();
        try {
          await ready.future.timeout(const Duration(seconds: 2));
          expect(renderer.metrics!.targetFps, 30.0);
        } finally {
          program.quit();
          await run;
        }
      },
    );
  });
}
