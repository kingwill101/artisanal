import 'dart:async';

import 'package:artisanal/tui.dart';
import 'package:test/test.dart';

import '../../example/tui/agent_counter_demo.dart' as example;

final class _StartInterceptor extends ProgramInterceptor {
  final Completer<void> started = Completer<void>();

  @override
  void onStart(void Function(Msg msg) send) {
    if (!started.isCompleted) started.complete();
  }
}

List<ProgramOption> _programOptions(
  AgentOptions? agent, {
  ProgramInterceptor? interceptor,
}) => [
  .inline(),
  .signalHandlers(false),
  .keepStdinOpen(),
  .noRenderer(),
  if (agent != null) .agent(agent),
  if (interceptor != null) .intercept(interceptor),
];

Future<void> _waitUntil(bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 2));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('Timed out waiting for condition');
    }
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

final class _RunningCounter {
  _RunningCounter(this.program, this.runFuture, this.interceptor);

  final Program<example.AgentCounterModel> program;
  final Future<void> runFuture;
  final _StartInterceptor interceptor;

  AgentRuntime get agent => program.agentRuntime!;

  example.AgentCounterModel get model => program.currentModel!;

  Future<void> stop() async {
    if (program.isRunning) program.quit();
    await runFuture.timeout(const Duration(seconds: 2));
  }
}

Future<_RunningCounter> _startCounter({
  AgentAllow? allow,
  example.AgentCounterModel? model,
  bool allowDefault = true,
}) async {
  final counter = model ?? example.AgentCounterModel();
  final interceptor = _StartInterceptor();
  final program = Program<example.AgentCounterModel>(
    counter,
    options: _programOptions(
      AgentOptions(
        name: 'counter-test',
        semantics: counter.semantics,
        allow: allow ?? (allowDefault ? (_) => true : null),
        transport: const AgentTransportOptions(enabled: false),
      ),
      interceptor: interceptor,
    ),
    terminal: StringTerminal(),
  );
  final runFuture = program.run();
  await interceptor.started.future.timeout(const Duration(seconds: 2));
  final running = _RunningCounter(program, runFuture, interceptor);
  addTearDown(running.stop);
  return running;
}

void main() {
  group('ProgramConfig agent configuration', () {
    test('agent is inert by default and has builder helpers', () {
      final defaults = ProgramConfig.resolve();
      expect(defaults.agent, isNull);
      const agent = AgentOptions(name: 'demo');
      expect(agent.enabled, isTrue);
      expect(agent.allow, isNull);
      expect(agent.transport.enabled, isTrue);
      final options = ProgramConfig.resolve(options: [.agent(agent)]);
      expect(options.agent, same(agent));
      expect(
        ProgramConfig.resolve(options: [.agent(agent), .fps(30)]).agent,
        same(agent),
      );
      expect(
        ProgramConfig.resolve(options: [.agent(agent), .clearAgent()]).agent,
        isNull,
      );
    });

    test(
      'Program without agent options exposes no runtime and is inert',
      () async {
        final interceptor = _StartInterceptor();
        final program = Program<example.AgentCounterModel>(
          example.AgentCounterModel(),
          options: _programOptions(null, interceptor: interceptor),
          terminal: StringTerminal(),
        );
        final runFuture = program.run();
        await interceptor.started.future.timeout(const Duration(seconds: 2));
        expect(program.agentRuntime, isNull);
        expect(program.agentTransportError, isNull);
        program.quit();
        await runFuture.timeout(const Duration(seconds: 2));
      },
    );
  });

  group('Program agent runtime', () {
    test('snapshot reads do not mutate the model', () async {
      final running = await _startCounter();
      final beforeModel = running.model;
      final snapshot = await running.agent.snapshot();
      expect(snapshot.components.single.ref, 'counter');
      expect(snapshot.components.single.state['count'], 0);
      expect(snapshot.focusedRef, 'counter');
      expect(identical(running.program.currentModel, beforeModel), isTrue);
      expect(running.model.count, 0);
      expect(running.model.commits, 0);
    });

    test('semantic action runs normal update+Cmd and returns fresh source=agent snapshot', () async {
      final running = await _startCounter();
      final result = await running.agent.act(
        AgentActRequest(
          steps: [
            AgentStep(ref: 'counter', action: 'increment', args: {'by': 2}),
          ],
        ),
      );
      expect(result.ok, isTrue);
      expect(result.changes.single.toJson(), {
        'ref': 'counter',
        'action': 'increment',
        'source': 'agent',
      });
      expect(result.snapshot.components.single.state['count'], 2);
      expect(running.model.count, 2);
      // The Cmd returned by update(CountCommittedMsg path) executes through
      // the normal command executor after the act result is produced.
      await _waitUntil(() => running.model.commits == 1);
      final fresh = await running.agent.snapshot();
      expect(fresh.components.single.state['count'], 2);
      expect(fresh.revision, greaterThan(result.snapshot.revision - 1));
    });

    test(
      'refusal mid-batch stops dispatch and keeps completed changes',
      () async {
        final running = await _startCounter(
          allow: (context) => context.action != 'decrement',
        );
        final result = await running.agent.act(
          AgentActRequest(
            steps: [
              AgentStep(ref: 'counter', action: 'increment'),
              AgentStep(ref: 'counter', action: 'decrement'),
              AgentStep(ref: 'counter', action: 'increment'),
            ],
          ),
        );
        expect(result.ok, isFalse);
        expect(result.error, contains('refused'));
        expect(result.changes, hasLength(1));
        expect(result.changes.single.action, 'increment');
        expect(result.changes.single.source, 'agent');
        expect(running.model.count, 1);
        expect(result.snapshot.components.single.state['count'], 1);
      },
    );

    test('default policy allows snapshots and denies acts', () async {
      final running = await _startCounter(allowDefault: false);
      final snapshot = await running.agent.snapshot();
      expect(snapshot.components.single.ref, 'counter');
      final result = await running.agent.act(
        AgentActRequest(
          steps: [AgentStep(ref: 'counter', action: 'increment')],
        ),
      );
      expect(result.ok, isFalse);
      expect(result.error, contains('refused'));
      expect(running.model.count, 0);
    });

    test(
      'explicit key/text fallback routes ordinary messages through update',
      () async {
        final running = await _startCounter();
        final keyResult = await running.agent.act(
          AgentActRequest(
            steps: [
              AgentStep(ref: '', action: 'key', args: {'key': '+'}),
            ],
          ),
        );
        expect(keyResult.ok, isTrue);
        expect(keyResult.changes.single.ref, 'counter');
        expect(keyResult.changes.single.action, 'key');
        expect(keyResult.changes.single.source, 'agent');
        expect(running.model.count, 1);
        expect(keyResult.snapshot.components.single.state['count'], 1);

        final textResult = await running.agent.act(
          AgentActRequest(
            steps: [
              AgentStep(ref: '', action: 'text', args: {'text': '42'}),
            ],
          ),
        );
        expect(textResult.ok, isTrue);
        expect(textResult.changes.single.action, 'text');
        expect(running.model.count, 42);
        expect(textResult.snapshot.components.single.state['count'], 42);
        await _waitUntil(() => running.model.commits == 2);
      },
    );

    test('built-in press maps to a normal TEA update', () async {
      final running = await _startCounter();
      final result = await running.agent.act(
        AgentActRequest(
          steps: [AgentStep(ref: 'counter', action: 'press')],
        ),
      );
      expect(result.ok, isTrue);
      expect(result.changes.single.action, 'press');
      expect(running.model.count, 1);
      expect(result.snapshot.components.single.state['count'], 1);
    });

    test(
      'concurrent act requests serialize without interleaving batches',
      () async {
        final running = await _startCounter();
        final first = running.agent.act(
          AgentActRequest(
            steps: [AgentStep(ref: 'counter', action: 'increment')],
          ),
        );
        final second = running.agent.act(
          AgentActRequest(
            steps: [AgentStep(ref: 'counter', action: 'increment')],
          ),
        );
        final results = await Future.wait([first, second]);
        expect(results[0].ok, isTrue);
        expect(results[1].ok, isTrue);
        expect(results[0].snapshot.components.single.state['count'], 1);
        expect(results[1].snapshot.components.single.state['count'], 2);
        expect(running.model.count, 2);
      },
    );
  });
}
