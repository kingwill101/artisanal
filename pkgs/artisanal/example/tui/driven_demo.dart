import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:artisanal/tui.dart';

/// External-driver demo: a deterministic script drives a small hosted TEA app
/// (counter + list) purely through [AgentRuntime.snapshot] and
/// [AgentRuntime.act].
///
/// Run with:
///
/// ```sh
/// dart run example/tui/driven_demo.dart
/// ```
///
/// The hosted app runs in-process with its loopback transport disabled, so the
/// run is headless and deterministic. The driver is a separate async loop that
/// receives only the [AgentRuntime]; it never touches [DrivenAppModel] or any
/// Program state directly. Each scripted step performs the same cycle an
/// external model/MCP client performs:
///
/// 1. `runtime.snapshot()` and assert the pre-state.
/// 2. `runtime.act(AgentActRequest(...))` with one semantic step.
/// 3. `runtime.snapshot()` again and assert the post-state.
///
/// The script also includes one step that the app's [AgentAllow] policy refuses,
/// proving refusals surface through the runtime result instead of the driver
/// bypassing policy.
Future<void> main() async {
  final model = DrivenAppModel();
  final started = _DrivenStartSignal();
  final program = Program<DrivenAppModel>(
    model,
    options: ProgramOptions(
      altScreen: false,
      disableRenderer: true,
      frameTick: false,
      signalHandlers: false,
      shutdownSharedStdinOnExit: false,
      interceptor: started,
      agent: AgentOptions(
        name: 'artisanal-driven-demo',
        semantics: model.semantics,
        allow: drivenAllow,
        // In-process runtime only: no socket, no rendezvous file.
        transport: const AgentTransportOptions(enabled: false),
      ),
    ),
    terminal: StringTerminal(),
  );
  final runFuture = program.run();
  await started.started.future.timeout(const Duration(seconds: 3));

  // The driver is a separate async loop and only ever receives the runtime.
  final result = await DrivenDriver().run(
    program.agentRuntime!,
    onLine: stdout.writeln,
  );

  if (program.isRunning) program.quit();
  await runFuture.timeout(const Duration(seconds: 3));
  if (!result.passed) exitCode = 1;
}

final class _DrivenStartSignal extends ProgramInterceptor {
  final Completer<void> started = Completer<void>();

  @override
  void onStart(void Function(Msg msg) send) {
    if (!started.isCompleted) started.complete();
  }
}

// ---------------------------------------------------------------------------
// Hosted demo app: counter + list
// ---------------------------------------------------------------------------

/// Requests adding [by] to the counter.
final class DrivenIncrementMsg extends Msg {
  const DrivenIncrementMsg([this.by = 1]);

  /// Amount to add.
  final int by;
}

/// Requests subtracting [by] from the counter.
final class DrivenDecrementMsg extends Msg {
  const DrivenDecrementMsg([this.by = 1]);

  /// Amount to subtract.
  final int by;
}

/// Requests appending [text] to the list.
final class DrivenAddItemMsg extends Msg {
  const DrivenAddItemMsg(this.text);

  /// Item text to append.
  final String text;
}

/// Requests clearing the list.
final class DrivenClearListMsg extends Msg {
  const DrivenClearListMsg();
}

/// Small hosted TEA app combining a counter and a list.
///
/// Like `agent_counter_demo.dart`, snapshot state is projected into
/// [AgentSemantics.registry] at the TEA update boundary and semantic handlers
/// dispatch ordinary messages through [AgentSemantics.dispatch], so `update`
/// remains the sole state transition.
class DrivenAppModel implements Model {
  DrivenAppModel._(this.semantics, this.count, this.items);

  /// Builds the app and registers its `counter` and `list` components.
  factory DrivenAppModel({AgentSemantics? semantics}) {
    final resolved = semantics ?? AgentSemantics();
    resolved.focusedRef = 'counter';
    final model = DrivenAppModel._(resolved, 0, const <String>[]);
    model._installSemantics();
    return model;
  }

  /// Shared semantic adapter for this app.
  final AgentSemantics semantics;

  /// Current counter value.
  final int count;

  /// Current list items (immutable).
  final List<String> items;

  void _installSemantics() {
    _syncRegistration();
  }

  void _syncRegistration() {
    final counterRegistration = AgentComponentRegistration(
      ref: 'counter',
      kind: 'counter',
      label: 'Counter',
      state: <String, Object?>{'count': count},
      actions: const <String>['increment', 'decrement'],
      actionHandlers: <String, AgentActionHandler>{
        'increment': (args) {
          semantics.dispatch(DrivenIncrementMsg(_intArg(args, 'by', 1)));
          return const AgentChange(ref: 'counter', action: 'increment');
        },
        'decrement': (args) {
          semantics.dispatch(DrivenDecrementMsg(_intArg(args, 'by', 1)));
          return const AgentChange(ref: 'counter', action: 'decrement');
        },
      },
    );
    final listRegistration = AgentComponentRegistration(
      ref: 'list',
      kind: 'list',
      label: 'List',
      state: <String, Object?>{'items': items, 'count': items.length},
      items: <AgentItem>[
        for (var i = 0; i < items.length; i++)
          AgentItem(ref: 'item.$i', label: items[i]),
      ],
      actions: const <String>['add', 'clear'],
      actionHandlers: <String, AgentActionHandler>{
        'add': (args) {
          final text = args['text'];
          if (text is! String || text.trim().isEmpty) {
            throw ArgumentError('list add requires a non-empty text argument');
          }
          semantics.dispatch(DrivenAddItemMsg(text));
          return const AgentChange(ref: 'list', action: 'add');
        },
        'clear': (args) {
          semantics.dispatch(const DrivenClearListMsg());
          return const AgentChange(ref: 'list', action: 'clear');
        },
      },
    );
    _upsert(counterRegistration);
    _upsert(listRegistration);
    semantics.screenText =
        'Counter: $count\nItems: ${items.isEmpty ? '(none)' : items.join(', ')}';
  }

  void _upsert(AgentComponentRegistration registration) {
    if (semantics.registry.lookup(registration.ref) == null) {
      semantics.registry.register(registration);
    } else {
      semantics.registry.update(registration);
    }
  }

  int _intArg(Map<String, Object?> args, String name, int fallback) {
    final value = args[name];
    if (value == null) return fallback;
    if (value is int) return value;
    if (value is num) return value.toInt();
    throw ArgumentError('Expected integer argument $name');
  }

  DrivenAppModel _copy({int? count, List<String>? items}) {
    final next = DrivenAppModel._(
      semantics,
      count ?? this.count,
      items ?? this.items,
    );
    next._syncRegistration();
    return next;
  }

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    return switch (msg) {
      DrivenIncrementMsg(:final by) => (_copy(count: count + by), null),
      DrivenDecrementMsg(:final by) => (_copy(count: count - by), null),
      DrivenAddItemMsg(:final text) => (
        _copy(items: List<String>.unmodifiable(<String>[...items, text])),
        null,
      ),
      DrivenClearListMsg() => (_copy(items: const <String>[]), null),
      _ => (this, null),
    };
  }

  @override
  String view() => semantics.screenText;
}

/// Preflight policy for the hosted driven app: semantic actions on `counter`
/// and `list` are allowed; key/text fallback and unknown components are denied.
bool drivenAllow(AgentPolicyContext context) {
  if (context.kind != AgentRequestKind.semantic) return false;
  final ref = context.componentRef;
  if (ref != 'counter' && ref != 'list') return false;
  return switch (context.action) {
    'increment' || 'decrement' => ref == 'counter',
    'add' || 'clear' => ref == 'list',
    _ => false,
  };
}

// ---------------------------------------------------------------------------
// Deterministic external-driver script
// ---------------------------------------------------------------------------

/// One named assertion evaluated against an [AgentSnapshot].
final class DrivenCheck {
  const DrivenCheck(this.description, this.check);

  /// Human-readable assertion label printed in the step log.
  final String description;

  /// Predicate that returns `true` when the snapshot matches.
  final bool Function(AgentSnapshot snapshot) check;
}

/// One deterministic driver step: assert pre-state, act, assert post-state.
final class DrivenStep {
  const DrivenStep({
    required this.label,
    required this.act,
    this.expectOk = true,
    this.errorContains,
    this.before = const <DrivenCheck>[],
    this.after = const <DrivenCheck>[],
  });

  /// Step description printed in the log.
  final String label;

  /// Semantic steps sent in one [AgentRuntime.act] request.
  final List<AgentStep> act;

  /// Whether the act result is expected to succeed.
  final bool expectOk;

  /// Substring the refusal/failure error must contain when [expectOk] is false.
  final String? errorContains;

  /// Snapshot assertions evaluated before the act call.
  final List<DrivenCheck> before;

  /// Snapshot assertions evaluated on a fresh snapshot after the act call.
  final List<DrivenCheck> after;
}

Map<String, Object?> _state(AgentSnapshot snapshot, String ref) =>
    snapshot.resolve(ref).state;

bool _counterIs(AgentSnapshot snapshot, int expected) =>
    _state(snapshot, 'counter')['count'] == expected;

bool _listIs(AgentSnapshot snapshot, List<String> expected) =>
    jsonEncode(_state(snapshot, 'list')['items']) == jsonEncode(expected);

/// Default deterministic driver step list used by `main` and tests.
List<DrivenStep> defaultDrivenSteps() => <DrivenStep>[
  DrivenStep(
    label: 'increment counter by 2',
    act: <AgentStep>[
      AgentStep(
        ref: 'counter',
        action: 'increment',
        args: const <String, Object?>{'by': 2},
      ),
    ],
    before: <DrivenCheck>[
      DrivenCheck('counter.count == 0', (s) => _counterIs(s, 0)),
      DrivenCheck('list.items is empty', (s) => _listIs(s, const <String>[])),
    ],
    after: <DrivenCheck>[
      DrivenCheck('counter.count == 2', (s) => _counterIs(s, 2)),
    ],
  ),
  DrivenStep(
    label: 'add first list item',
    act: <AgentStep>[
      AgentStep(
        ref: 'list',
        action: 'add',
        args: const <String, Object?>{'text': 'drive runtime'},
      ),
    ],
    before: <DrivenCheck>[
      DrivenCheck('list.count == 0', (s) => _state(s, 'list')['count'] == 0),
    ],
    after: <DrivenCheck>[
      DrivenCheck(
        "list.items == ['drive runtime']",
        (s) => _listIs(s, const <String>['drive runtime']),
      ),
    ],
  ),
  DrivenStep(
    label: 'add second list item',
    act: <AgentStep>[
      AgentStep(
        ref: 'list',
        action: 'add',
        args: const <String, Object?>{'text': 'assert snapshots'},
      ),
    ],
    after: <DrivenCheck>[
      DrivenCheck(
        'list.items has two entries',
        (s) => _listIs(s, const <String>['drive runtime', 'assert snapshots']),
      ),
    ],
  ),
  DrivenStep(
    label: 'decrement counter by 1 via label "Counter"',
    act: <AgentStep>[
      AgentStep(
        ref: 'Counter',
        action: 'decrement',
        args: const <String, Object?>{'by': 1},
      ),
    ],
    before: <DrivenCheck>[
      DrivenCheck('counter.count == 2', (s) => _counterIs(s, 2)),
    ],
    after: <DrivenCheck>[
      DrivenCheck('counter.count == 1', (s) => _counterIs(s, 1)),
    ],
  ),
  DrivenStep(
    label: 'clear the list',
    act: <AgentStep>[AgentStep(ref: 'list', action: 'clear')],
    before: <DrivenCheck>[
      DrivenCheck('list.count == 2', (s) => _state(s, 'list')['count'] == 2),
    ],
    after: <DrivenCheck>[
      DrivenCheck('list.items is empty', (s) => _listIs(s, const <String>[])),
      DrivenCheck('counter.count stays 1', (s) => _counterIs(s, 1)),
    ],
  ),
  DrivenStep(
    label: 'policy refuses key fallback',
    act: <AgentStep>[
      AgentStep(
        ref: '',
        action: 'key',
        args: const <String, Object?>{'key': 'q'},
      ),
    ],
    expectOk: false,
    errorContains: 'refused',
    before: <DrivenCheck>[
      DrivenCheck('counter.count == 1', (s) => _counterIs(s, 1)),
    ],
    after: <DrivenCheck>[
      DrivenCheck('counter.count still 1', (s) => _counterIs(s, 1)),
    ],
  ),
];

// ---------------------------------------------------------------------------
// Driver
// ---------------------------------------------------------------------------

/// Outcome of one [DrivenDriver.run] pass.
final class DrivenRunResult {
  const DrivenRunResult({
    required this.passed,
    required this.stepsRun,
    required this.totalSteps,
    required this.failures,
    required this.log,
  });

  /// Whether every script step and assertion passed.
  final bool passed;

  /// Number of script steps that completed all assertions.
  final int stepsRun;

  /// Total number of script steps.
  final int totalSteps;

  /// Human-readable failure messages (empty when [passed]).
  final List<String> failures;

  /// Printed step log lines.
  final List<String> log;
}

/// External driver loop that executes a deterministic [DrivenStep] script
/// against an [AgentRuntime] snapshot/act contract.
///
/// The driver intentionally accepts only [AgentRuntime]: there is no model,
/// terminal, or Program reference through which it could mutate app state
/// directly. Tests reuse this class unchanged against a fresh hosted app.
final class DrivenDriver {
  DrivenDriver({List<DrivenStep>? script})
    : script = List<DrivenStep>.unmodifiable(script ?? defaultDrivenSteps());

  /// Step list executed in order.
  final List<DrivenStep> script;

  /// Runs the script against [runtime], printing one block per step.
  ///
  /// Returns a report instead of throwing on assertion failures. Execution
  /// stops at the first failing step so the log shows where the contract broke.
  Future<DrivenRunResult> run(
    AgentRuntime runtime, {
    void Function(String line)? onLine,
  }) async {
    final log = <String>[];
    final failures = <String>[];
    final emit = onLine ?? stdout.writeln;

    void write(String line) {
      log.add(line);
      emit(line);
    }

    final total = script.length;
    write('Artisanal driven demo — external AgentRuntime driver');
    write('transport: disabled (in-process runtime)');
    write('script: $total step(s)');

    var stepsRun = 0;
    for (var index = 0; index < script.length; index++) {
      final step = script[index];
      final position = index + 1;
      write('[$position/$total] ${step.label}');

      // 1. snapshot
      final before = await runtime.snapshot();
      write('  snapshot rev=${before.revision}');

      // 2. assert pre-state
      var preOk = true;
      for (final check in step.before) {
        final failure = _evaluateCheck(check, before);
        if (failure == null) {
          write('  PASS pre: ${check.description}');
        } else {
          write('  FAIL pre: $failure');
          failures.add('step $position pre-check failed: $failure');
          preOk = false;
        }
      }
      if (!preOk) {
        write('  stopped: pre-check failed');
        break;
      }

      // 3. act
      final result = await runtime.act(AgentActRequest(steps: step.act));
      final changeSummary = result.changes.isEmpty
          ? ''
          : ' [${result.changes.map((c) => '${c.ref}.${c.action} '
                '(${c.source})').join(', ')}]';
      write(
        '  act: ${_describeSteps(step.act)} -> '
        '${result.ok ? 'ok' : 'error: ${result.error}'}$changeSummary',
      );
      if (result.ok != step.expectOk) {
        final expected = step.expectOk ? 'ok' : 'failure';
        final actual = result.ok ? 'ok' : 'error: ${result.error}';
        final failure =
            'step $position act expectation failed: '
            'expected $expected, got $actual';
        write('  FAIL act: $failure');
        failures.add(failure);
        write('  stopped: act assertion failed');
        break;
      }
      if (!result.ok &&
          step.errorContains != null &&
          !(result.error ?? '').contains(step.errorContains!)) {
        final failure =
            'step $position error text mismatch: '
            'expected "${step.errorContains}", got "${result.error}"';
        write('  FAIL act: $failure');
        failures.add(failure);
        write('  stopped: act assertion failed');
        break;
      }

      // 4. snapshot again
      final after = await runtime.snapshot();
      write('  snapshot rev=${after.revision}');

      // 5. assert post-state
      var postOk = true;
      for (final check in step.after) {
        final failure = _evaluateCheck(check, after);
        if (failure == null) {
          write('  PASS post: ${check.description}');
        } else {
          write('  FAIL post: $failure');
          failures.add('step $position post-check failed: $failure');
          postOk = false;
        }
      }
      if (!postOk) {
        write('  stopped: post-check failed');
        break;
      }

      stepsRun++;
      write('  PASS step $position/$total: ${step.label}');
    }

    final passed = failures.isEmpty && stepsRun == total;
    write(
      'Summary: $stepsRun/$total step(s) passed'
      '${passed ? '' : ' (${failures.length} failure(s))'}',
    );
    return DrivenRunResult(
      passed: passed,
      stepsRun: stepsRun,
      totalSteps: total,
      failures: List<String>.unmodifiable(failures),
      log: List<String>.unmodifiable(log),
    );
  }

  static String? _evaluateCheck(DrivenCheck check, AgentSnapshot snapshot) {
    try {
      if (check.check(snapshot)) return null;
      return check.description;
    } on Object catch (error) {
      return '${check.description} (threw $error)';
    }
  }

  static String _describeSteps(List<AgentStep> steps) {
    return steps
        .map((step) {
          final ref = step.ref.isEmpty ? '<focused>' : step.ref;
          final args = step.args.isEmpty ? '' : ' ${_formatArgs(step.args)}';
          return '$ref:${step.action}$args';
        })
        .join('; ');
  }

  static String _formatArgs(Map<String, Object?> args) {
    final keys = args.keys.toList()..sort();
    return keys.map((key) => '$key=${args[key]}').join(' ');
  }
}
