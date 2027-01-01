import 'dart:async';

import 'package:artisanal/tui.dart';
import 'package:test/test.dart';

import '../../example/tui/driven_demo.dart' as example;

final class _StartInterceptor extends ProgramInterceptor {
  final Completer<void> started = Completer<void>();

  @override
  void onStart(void Function(Msg msg) send) {
    if (!started.isCompleted) started.complete();
  }
}

final class _RunningDriven {
  _RunningDriven(this.program, this.runFuture);

  final Program<example.DrivenAppModel> program;
  final Future<void> runFuture;

  AgentRuntime get agent => program.agentRuntime!;

  Future<void> stop() async {
    if (program.isRunning) program.quit();
    await runFuture.timeout(const Duration(seconds: 2));
  }
}

Future<_RunningDriven> _startDriven({example.DrivenAppModel? model}) async {
  final app = model ?? example.DrivenAppModel();
  final interceptor = _StartInterceptor();
  final program = Program<example.DrivenAppModel>(
    app,
    legacyOptions: ProgramOptions(
      altScreen: false,
      disableRenderer: true,
      frameTick: false,
      signalHandlers: false,
      shutdownSharedStdinOnExit: false,
      interceptor: interceptor,
      agent: AgentOptions(
        name: 'driven-demo-test',
        semantics: app.semantics,
        allow: example.drivenAllow,
        transport: const AgentTransportOptions(enabled: false),
      ),
    ),
    terminal: StringTerminal(),
  );
  final runFuture = program.run();
  await interceptor.started.future.timeout(const Duration(seconds: 2));
  final running = _RunningDriven(program, runFuture);
  addTearDown(running.stop);
  return running;
}

void main() {
  group('driven demo external driver', () {
    test('default driver script passes against a fresh hosted app', () async {
      final lines = <String>[];
      final running = await _startDriven();

      final result = await example.DrivenDriver().run(
        running.agent,
        onLine: lines.add,
      );

      expect(result.passed, isTrue);
      expect(result.failures, isEmpty);
      expect(result.totalSteps, example.defaultDrivenSteps().length);
      expect(result.stepsRun, result.totalSteps);
      expect(lines, isNotEmpty);
      expect(lines.where((line) => line.contains('PASS')), isNotEmpty);
      expect(lines.where((line) => line.contains('FAIL')), isEmpty);
      expect(
        lines.any((line) => line.contains('refused')),
        isTrue,
        reason: 'the script asserts a policy refusal through runtime.act',
      );
      expect(lines.last, contains('Summary: 6/6 step(s) passed'));

      // The final state is visible through the runtime snapshot alone.
      final snapshot = await running.agent.snapshot();
      final counter = snapshot.components.firstWhere(
        (component) => component.ref == 'counter',
      );
      final list = snapshot.components.firstWhere(
        (component) => component.ref == 'list',
      );
      expect(counter.state['count'], 1);
      expect(list.state['items'], isEmpty);
      expect(snapshot.focusedRef, 'counter');
    });

    test('failing assertion is reported and stops the script', () async {
      final lines = <String>[];
      final running = await _startDriven();
      final driver = example.DrivenDriver(
        script: <example.DrivenStep>[
          example.DrivenStep(
            label: 'increment counter by 1',
            act: <AgentStep>[AgentStep(ref: 'counter', action: 'increment')],
            after: <example.DrivenCheck>[
              example.DrivenCheck(
                'counter.count == 99',
                (snapshot) => snapshot.resolve('counter').state['count'] == 99,
              ),
            ],
          ),
          example.DrivenStep(
            label: 'increment counter again',
            act: <AgentStep>[AgentStep(ref: 'counter', action: 'increment')],
          ),
        ],
      );

      final result = await driver.run(running.agent, onLine: lines.add);

      expect(result.passed, isFalse);
      expect(result.stepsRun, 0);
      expect(result.totalSteps, 2);
      expect(result.failures, hasLength(1));
      expect(result.failures.single, contains('post-check failed'));
      expect(lines.any((line) => line.contains('FAIL post')), isTrue);
      expect(
        lines.any((line) => line.contains('stopped: post-check failed')),
        isTrue,
      );
      expect(lines.last, contains('Summary: 0/2 step(s) passed'));

      // The first act still ran, but the script stopped before the second.
      final snapshot = await running.agent.snapshot();
      final counter = snapshot.components.firstWhere(
        (component) => component.ref == 'counter',
      );
      expect(counter.state['count'], 1);
    });

    test(
      'driver reuses the same script against another fresh instance',
      () async {
        final firstLines = <String>[];
        final first = await _startDriven();
        final firstResult = await example.DrivenDriver().run(
          first.agent,
          onLine: firstLines.add,
        );
        expect(firstResult.passed, isTrue);
        await first.stop();

        final secondLines = <String>[];
        final second = await _startDriven();
        final secondResult = await example.DrivenDriver().run(
          second.agent,
          onLine: secondLines.add,
        );
        expect(secondResult.passed, isTrue);
        expect(
          secondResult.stepsRun,
          firstResult.stepsRun,
          reason: 'fresh instances follow the same deterministic script',
        );
        expect(secondLines.where((line) => line.contains('FAIL')), isEmpty);
      },
    );
  });
}
