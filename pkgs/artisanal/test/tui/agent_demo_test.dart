import 'dart:async';
import 'dart:convert';

import 'package:artisanal/tui.dart';
import 'package:test/test.dart';

import '../../example/tui/agent_demo.dart' as example;

const Duration _stepInterval = example.PlannerSession.defaultStepInterval;

KeyMsg _charKey(String char) {
  if (char == ' ') return const KeyMsg(Key(KeyType.space));
  return KeyMsg(Key(KeyType.runes, runes: char.runes.toList()));
}

KeyMsg _escapeKey() => const KeyMsg(Key(KeyType.escape));

KeyMsg _ctrlCKey() =>
    const KeyMsg(Key(KeyType.runes, runes: <int>[0x63], ctrl: true));

/// Drives [example.AgentDemoModel] with a real [AgentRuntime] but no terminal
/// loop: returned Cmds execute immediately and dispatched messages drain FIFO
/// into the model.
final class _HeadlessPlanner {
  _HeadlessPlanner({example.PlannerSession? session})
    : model = example.AgentDemoModel(session: session) {
    final queue = <Msg>[];
    _queue = queue;
    late final AgentRuntime created;
    created = AgentRuntime(
      adapter: model.semantics,
      allow: model.policy.allow,
      name: 'agent-demo-test',
      actTimeout: const Duration(seconds: 1),
      enqueueInternal: (msg) {
        scheduleMicrotask(() => created.handleMessage(msg));
      },
      dispatch: queue.add,
      isRunning: () => true,
    );
    runtime = created;
    model.semantics.bindDispatch(queue.add);
    model.attachRuntime(runtime);
  }

  final example.AgentDemoModel model;
  late final AgentRuntime runtime;
  late final List<Msg> _queue;
  int _frame = 0;

  example.PlannerSession get session => model.session;

  Future<void> send(Msg msg) async {
    final (_, cmd) = model.update(msg);
    if (cmd != null) {
      final result = await cmd.execute();
      if (result != null) _queue.add(result);
    }
    await drain();
  }

  Future<void> tick([Duration delta = _stepInterval]) async {
    _frame++;
    await send(
      FrameTickMsg(
        time: DateTime.utc(2026, 1, 1),
        frameNumber: _frame,
        delta: delta,
      ),
    );
  }

  Future<void> tickUntilTerminal({int maxTicks = 40}) async {
    var ticks = 0;
    while (!session.isTerminal) {
      if (ticks++ >= maxTicks) fail('Plan did not reach a terminal status');
      await tick();
    }
  }

  Future<void> drain() async {
    var guard = 0;
    while (_queue.isNotEmpty) {
      if (guard++ > 1000) fail('Message queue did not settle');
      final msg = _queue.removeAt(0);
      final (_, cmd) = model.update(msg);
      if (cmd != null) {
        final result = await cmd.execute();
        if (result != null) _queue.add(result);
      }
    }
  }
}

Map<String, Object?> _planState(AgentSnapshot snapshot) => snapshot.components
    .firstWhere((component) => component.ref == 'plan')
    .state;

void main() {
  group('agent demo headless planner', () {
    test(
      'plan executes to completion and snapshot contains plan state',
      () async {
        final harness = _HeadlessPlanner();
        expect(harness.session.status, example.PlanStatus.ready);
        expect(harness.session.steps, hasLength(4));
        expect(
          harness.session.steps.map((step) => step.status),
          everyElement(example.PlanStepStatus.pending),
        );

        await harness.tickUntilTerminal();

        expect(harness.session.status, example.PlanStatus.completed);
        expect(
          harness.session.steps.map((step) => step.status),
          everyElement(example.PlanStepStatus.done),
        );
        expect(harness.session.fileSystem.contains('summary.md'), isTrue);
        expect(
          harness.session.fileSystem.read('summary.md'),
          'Autonomous planner summary: hello.txt was read.\n',
        );

        final view = harness.model.view();
        expect(view, contains('Artisanal Agent Demo'));
        expect(view, contains('Plan completed: 4 of 4 step(s) done'));
        expect(view, contains('[x] 3. write_file'));
        expect(view, contains('space pause/resume'));

        final snapshot = await harness.runtime.snapshot();
        final state = _planState(snapshot);
        expect(state['status'], 'completed');
        expect(state['goal'], example.PlannerSession.defaultGoal);
        expect(state['policy'], contains('writes allowed by policy'));
        final steps = state['steps']! as List;
        expect(steps, hasLength(4));
        expect((steps[0] as Map)['tool'], 'list_files');
        expect((steps[0] as Map)['status'], 'done');
        expect((steps[1] as Map)['tool'], 'read_file');
        expect((steps[2] as Map)['tool'], 'write_file');
        expect((steps[2] as Map)['status'], 'done');
        expect((steps[2] as Map)['result'], contains('Wrote summary.md'));
        expect((steps[3] as Map)['status'], 'done');
        expect((steps[3] as Map)['result'], contains('Autonomous planner'));
        expect(
          (state['files']! as Map)['summary.md'],
          contains('Autonomous planner summary'),
        );
        expect(() => jsonEncode(snapshot.toJson()), returnsNormally);
        final decoded = AgentSnapshot.fromJson(snapshot.toJson());
        expect(_planState(decoded)['status'], 'completed');
        expect((_planState(decoded)['steps']! as List), hasLength(4));
      },
    );

    test('policy denies destructive step and plan marks blocked', () async {
      final harness = _HeadlessPlanner(
        session: example.PlannerSession(
          policy: const example.PlannerPolicy(allowWrites: false),
        ),
      );

      await harness.tickUntilTerminal();

      expect(harness.session.status, example.PlanStatus.blocked);
      final steps = harness.session.steps;
      expect(steps[0].status, example.PlanStepStatus.done);
      expect(steps[1].status, example.PlanStepStatus.done);
      expect(steps[2].status, example.PlanStepStatus.blocked);
      expect(steps[2].result, contains('refused'));
      expect(steps[3].status, example.PlanStepStatus.skipped);
      expect(harness.session.fileSystem.contains('summary.md'), isFalse);

      final view = harness.model.view();
      expect(view, contains('Status: blocked'));
      expect(view, contains('Step blocked by policy/tool failure'));

      // Further ticks are inert and do not crash or resume the plan.
      await harness.tick();
      await harness.tick(_stepInterval * 4);
      expect(harness.session.status, example.PlanStatus.blocked);
      expect(harness.session.fileSystem.contains('summary.md'), isFalse);

      final snapshot = await harness.runtime.snapshot();
      final state = _planState(snapshot);
      expect(state['status'], 'blocked');
      final snapshotSteps = state['steps']! as List;
      expect((snapshotSteps[2] as Map)['status'], 'blocked');
      expect((snapshotSteps[2] as Map)['result'], contains('refused'));
      expect((state['files']! as Map).containsKey('summary.md'), isFalse);
    });

    test('abort stops the plan mid-way and skips remaining steps', () async {
      final harness = _HeadlessPlanner();

      await harness.tick();
      expect(harness.session.steps[0].status, example.PlanStepStatus.done);
      expect(harness.session.status, example.PlanStatus.running);
      expect(harness.session.fileSystem.contains('summary.md'), isFalse);

      await harness.send(_escapeKey());
      expect(harness.session.status, example.PlanStatus.aborted);
      expect(harness.session.steps[0].status, example.PlanStepStatus.done);
      expect(
        harness.session.steps.sublist(1).map((step) => step.status),
        everyElement(example.PlanStepStatus.skipped),
      );

      await harness.tick();
      await harness.tick(_stepInterval * 4);
      expect(harness.session.status, example.PlanStatus.aborted);
      expect(harness.session.fileSystem.contains('summary.md'), isFalse);
      expect(
        harness.model.view(),
        contains('Plan aborted: 1 of 4 step(s) completed'),
      );
      final snapshot = await harness.runtime.snapshot();
      expect(_planState(snapshot)['status'], 'aborted');
    });

    test('space pauses and resumes the tick-driven loop', () async {
      final harness = _HeadlessPlanner();

      await harness.send(_charKey(' '));
      expect(harness.session.status, example.PlanStatus.paused);
      await harness.tick(_stepInterval * 4);
      expect(
        harness.session.steps.map((step) => step.status),
        everyElement(example.PlanStepStatus.pending),
      );
      expect(harness.session.status, example.PlanStatus.paused);

      await harness.send(_charKey(' '));
      expect(harness.session.status, example.PlanStatus.running);
      await harness.tickUntilTerminal();
      expect(harness.session.status, example.PlanStatus.completed);

      // Ctrl+C still asks the TEA wrapper to quit.
      final effects = harness.session.handleKey(_ctrlCKey());
      expect(effects, hasLength(1));
      expect(effects.single, isA<example.PlannerQuitEffect>());
    });

    test('PlannerPolicy allows reads and gates writes by risk', () {
      const readContext = AgentPolicyContext(
        kind: AgentRequestKind.semantic,
        action: 'execute',
        componentRef: 'tool.read_file',
        componentKind: 'tool',
      );
      const writeContext = AgentPolicyContext(
        kind: AgentRequestKind.semantic,
        action: 'execute',
        componentRef: 'tool.write_file',
        componentKind: 'tool',
      );

      const defaults = example.PlannerPolicy();
      expect(defaults.allow(readContext), isTrue);
      expect(defaults.allow(writeContext), isTrue);

      const noWrites = example.PlannerPolicy(allowWrites: false);
      expect(noWrites.allow(readContext), isTrue);
      expect(noWrites.allow(writeContext), isFalse);

      const noReads = example.PlannerPolicy(allowReadOnly: false);
      expect(noReads.allow(readContext), isFalse);
      expect(noReads.allow(writeContext), isTrue);

      expect(
        defaults.allow(
          const AgentPolicyContext(
            kind: AgentRequestKind.keyFallback,
            action: 'key',
          ),
        ),
        isFalse,
      );
      expect(
        defaults.allow(
          const AgentPolicyContext(
            kind: AgentRequestKind.semantic,
            action: 'execute',
            componentRef: 'tool.unknown',
            componentKind: 'tool',
          ),
        ),
        isFalse,
      );
    });
  });
}
