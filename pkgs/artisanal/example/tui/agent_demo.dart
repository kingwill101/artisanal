import 'package:artisanal/tui.dart';

/// Autonomous agent-loop demo on the Artisanal TEA runtime and agent surface.
///
/// Run with:
///
/// ```sh
/// dart run example/tui/agent_demo.dart
/// ```
///
/// A deterministic fake planner provider emits a plan of tool calls against an
/// in-memory demo filesystem. [PlannerSession] is a tick-driven headless state
/// machine; the TEA wrapper turns its effects into `AgentRuntime.act` Cmds so
/// every step goes through the Program-attached [AgentRuntime] and its
/// [AgentAllow] preflight policy (read-only tools are auto-allowed; writes are
/// decided by [PlannerPolicy] configured in this demo — there are no per-call
/// approval prompts, since that UX is demonstrated by `agent_chat_demo.dart`).
///
/// The view shows the plan list, each step status/result, the current step, and
/// the active policy. A policy refusal marks the step and plan blocked instead
/// of crashing the loop.
///
/// Keys:
/// - `space`: pause/resume plan execution.
/// - `esc`: abort the plan (remaining steps are skipped).
/// - `ctrl+c`: quit.
///
/// Like `agent_chat_demo.dart` this is a self-contained example: it repeats the
/// small tool-catalog / fake-provider / host-binding shapes rather than sharing
/// demo internals across example files.
Future<void> main() async {
  final model = AgentDemoModel();
  final program = Program<AgentDemoModel>(
    model,
    options: [
      .fullScreen(),
      .agent(
        AgentOptions(
          name: 'artisanal-agent-demo',
          semantics: model.semantics,
          allow: model.policy.allow,
        ),
      ),
    ],
  );
  // Program creates its AgentRuntime in the constructor, so the model can bind
  // tool-execution Cmds to the real runtime and allow() policy before run.
  model.attachRuntime(program.agentRuntime!);
  await program.run();
}

// ---------------------------------------------------------------------------
// Demo tool catalog and in-memory filesystem
// ---------------------------------------------------------------------------

/// Risk classification used by [PlannerPolicy].
enum PlannerToolRisk {
  /// Safe to auto-allow when the policy allows reads.
  readOnly,

  /// Destructive; allowed only when the policy allows writes.
  destructive,
}

/// Description of one planner tool registered as an agent component.
final class PlannerToolSpec {
  const PlannerToolSpec({
    required this.name,
    required this.risk,
    required this.description,
  });

  /// Tool name used in plan steps and semantic component refs.
  final String name;

  /// Risk classification.
  final PlannerToolRisk risk;

  /// Human-readable description exposed in snapshots.
  final String description;

  /// Stable semantic component ref (`tool.<name>`).
  String get ref => 'tool.$name';
}

/// The three demo tools. Order is stable for snapshots and tests.
const List<PlannerToolSpec> plannerTools = <PlannerToolSpec>[
  PlannerToolSpec(
    name: 'read_file',
    risk: PlannerToolRisk.readOnly,
    description: 'Read a file from the in-memory demo filesystem',
  ),
  PlannerToolSpec(
    name: 'list_files',
    risk: PlannerToolRisk.readOnly,
    description: 'List files in the in-memory demo filesystem',
  ),
  PlannerToolSpec(
    name: 'write_file',
    risk: PlannerToolRisk.destructive,
    description: 'Write a file in the in-memory demo filesystem',
  ),
];

/// Looks up a demo tool by name.
PlannerToolSpec? plannerToolByName(String name) {
  for (final tool in plannerTools) {
    if (tool.name == name) return tool;
  }
  return null;
}

/// Error raised by [PlannerFileSystem] operations.
final class PlannerFsException implements Exception {
  const PlannerFsException(this.message);

  /// Deterministic error text.
  final String message;

  @override
  String toString() => 'PlannerFsException: $message';
}

/// In-memory filesystem used by the planner tools.
final class PlannerFileSystem {
  PlannerFileSystem({Map<String, String>? initialFiles})
    : _files = <String, String>{
        'hello.txt': 'Hello from the autonomous agent demo!\n',
        'readme.md': 'Artisanal autonomous agent demo filesystem\n',
        ...?initialFiles,
      };

  final Map<String, String> _files;

  /// Reads [path], throwing [PlannerFsException] when missing.
  String read(String path) {
    final content = _files[path];
    if (content == null) throw PlannerFsException('File not found: $path');
    return content;
  }

  /// Returns sorted file paths.
  List<String> list() => _files.keys.toList()..sort();

  /// Writes [content] to [path].
  void write(String path, String content) {
    if (path.trim().isEmpty) {
      throw const PlannerFsException('Path must not be empty');
    }
    _files[path] = content;
  }

  /// Whether [path] exists.
  bool contains(String path) => _files.containsKey(path);

  /// Returns a sorted copy of the filesystem contents.
  Map<String, String> snapshot() => <String, String>{
    for (final path in list()) path: _files[path]!,
  };
}

// ---------------------------------------------------------------------------
// Fake planner provider
// ---------------------------------------------------------------------------

/// One tool call emitted by a [PlannerProvider].
final class PlannedToolCall {
  const PlannedToolCall({
    required this.tool,
    this.args = const <String, Object?>{},
  });

  /// Tool name from [plannerTools].
  final String tool;

  /// JSON-safe tool arguments.
  final Map<String, Object?> args;
}

/// Planner seam. Real LLM planners are deferred; this interface only has to
/// turn a goal into an ordered list of deterministic tool calls.
abstract interface class PlannerProvider {
  /// Emits the ordered plan steps for [goal].
  List<PlannedToolCall> planFor(String goal);
}

/// Deterministic scripted planner: no network and no LLM calls.
final class FakePlannerProvider implements PlannerProvider {
  const FakePlannerProvider({this.plan});

  /// Optional override plan; defaults to [defaultPlan].
  final List<PlannedToolCall>? plan;

  /// Default plan: list, read, write a summary, read it back.
  static const List<PlannedToolCall> defaultPlan = <PlannedToolCall>[
    PlannedToolCall(tool: 'list_files'),
    PlannedToolCall(
      tool: 'read_file',
      args: <String, Object?>{'path': 'hello.txt'},
    ),
    PlannedToolCall(
      tool: 'write_file',
      args: <String, Object?>{
        'path': 'summary.md',
        'content': 'Autonomous planner summary: hello.txt was read.\n',
      },
    ),
    PlannedToolCall(
      tool: 'read_file',
      args: <String, Object?>{'path': 'summary.md'},
    ),
  ];

  @override
  List<PlannedToolCall> planFor(String goal) {
    return List<PlannedToolCall>.unmodifiable(plan ?? defaultPlan);
  }
}

// ---------------------------------------------------------------------------
// Policy
// ---------------------------------------------------------------------------

/// Synchronous preflight policy for the autonomous demo.
///
/// Unlike `agent_chat_demo.dart` there are no per-call approval grants: the
/// demo's policy decides by tool risk. Disabling writes is what tests use to
/// prove a destructive step blocks the plan cleanly through `allow()`.
final class PlannerPolicy {
  const PlannerPolicy({this.allowReadOnly = true, this.allowWrites = true});

  /// Whether read-only tools may execute.
  final bool allowReadOnly;

  /// Whether destructive tools (writes) may execute.
  final bool allowWrites;

  /// [AgentAllow] preflight policy passed to `AgentOptions.allow`.
  bool allow(AgentPolicyContext context) {
    if (context.kind != AgentRequestKind.semantic) return false;
    if (context.componentKind != 'tool' || context.action != 'execute') {
      return false;
    }
    final ref = context.componentRef;
    if (ref == null || !ref.startsWith('tool.')) return false;
    final spec = plannerToolByName(ref.substring('tool.'.length));
    if (spec == null) return false;
    return switch (spec.risk) {
      PlannerToolRisk.readOnly => allowReadOnly,
      PlannerToolRisk.destructive => allowWrites,
    };
  }

  /// Human-readable policy summary shown in the UI and snapshot state.
  String describe() {
    final reads = allowReadOnly ? 'reads auto' : 'reads denied';
    final writes = allowWrites
        ? 'writes allowed by policy'
        : 'writes denied by policy';
    return '$reads, $writes';
  }
}

// ---------------------------------------------------------------------------
// Plan DTOs and headless tick-driven session
// ---------------------------------------------------------------------------

/// Lifecycle of the whole autonomous plan.
enum PlanStatus {
  /// Plan emitted, execution not started yet.
  ready,

  /// Executing plan steps.
  running,

  /// Paused between steps; ticks do not dispatch new steps.
  paused,

  /// Every plan step completed successfully.
  completed,

  /// A step was refused by policy or failed; remaining steps are skipped.
  blocked,

  /// Aborted by the user; remaining steps are skipped.
  aborted,
}

/// Lifecycle of one plan step.
enum PlanStepStatus {
  /// Not dispatched yet.
  pending,

  /// Tool execution requested through the agent runtime.
  running,

  /// Tool executed successfully.
  done,

  /// Tool was refused by policy or failed.
  blocked,

  /// Not executed because the plan halted (abort or earlier block).
  skipped,
}

/// Immutable snapshot of one plan step.
final class PlanStep {
  const PlanStep._({
    required this.tool,
    required this.args,
    required this.status,
    required this.result,
  });

  /// Tool name from [plannerTools].
  final String tool;

  /// JSON-safe tool arguments.
  final Map<String, Object?> args;

  /// Current step status.
  final PlanStepStatus status;

  /// Tool output, refusal/failure text, or empty string.
  final String result;

  PlanStep _copyWith({required PlanStepStatus status, String? result}) =>
      PlanStep._(
        tool: tool,
        args: args,
        status: status,
        result: result ?? this.result,
      );
}

/// Side effect requested by the headless [PlannerSession].
sealed class PlannerEffect {
  const PlannerEffect();
}

/// Request the TEA wrapper to quit.
final class PlannerQuitEffect extends PlannerEffect {
  const PlannerQuitEffect();
}

/// Request execution of one planned tool call through the agent runtime.
final class PlannerToolEffect extends PlannerEffect {
  const PlannerToolEffect({
    required this.callId,
    required this.tool,
    required this.args,
  });

  /// Deterministic call identifier correlated with completion messages.
  final String callId;

  /// Tool to execute.
  final String tool;

  /// JSON-safe tool arguments.
  final Map<String, Object?> args;
}

/// Headless autonomous planner state machine: plan list, current step, pause and
/// abort, and tick-gated step dispatch. Independent of any terminal or Program
/// loop, so tests can drive it with deterministic ticks and keys.
final class PlannerSession {
  PlannerSession({
    PlannerProvider? provider,
    PlannerPolicy? policy,
    PlannerFileSystem? fileSystem,
    this.stepInterval = defaultStepInterval,
    this.goal = defaultGoal,
  }) : provider = provider ?? const FakePlannerProvider(),
       policy = policy ?? const PlannerPolicy(),
       fileSystem = fileSystem ?? PlannerFileSystem() {
    if (stepInterval <= Duration.zero) {
      throw ArgumentError.value(
        stepInterval,
        'stepInterval',
        'must be positive',
      );
    }
    final planned = this.provider.planFor(goal);
    _steps = <PlanStep>[
      for (final call in planned)
        PlanStep._(
          tool: call.tool,
          args: Map<String, Object?>.unmodifiable(call.args),
          status: PlanStepStatus.pending,
          result: '',
        ),
    ];
  }

  /// Default plan goal.
  static const String defaultGoal = 'Summarize hello.txt into summary.md';

  /// Default time between dispatched plan steps.
  static const Duration defaultStepInterval = Duration(milliseconds: 120);

  /// Task description shown in the UI.
  final String goal;

  /// Scripted planner provider that emitted the plan.
  final PlannerProvider provider;

  /// Preflight policy used by `AgentOptions.allow`.
  final PlannerPolicy policy;

  /// In-memory filesystem used by the demo tools.
  final PlannerFileSystem fileSystem;

  /// Minimum time between dispatched plan steps.
  final Duration stepInterval;

  late final List<PlanStep> _steps;
  PlanStatus _status = PlanStatus.ready;
  Duration _accumulator = Duration.zero;
  String? _awaitingCallId;
  int? _awaitingIndex;
  int _callCounter = 0;

  /// Current plan status.
  PlanStatus get status => _status;

  /// Immutable snapshot of the plan steps.
  List<PlanStep> get steps => List<PlanStep>.unmodifiable(_steps);

  /// Call id currently awaiting a runtime result, or `null` when idle.
  String? get awaitingCallId => _awaitingCallId;

  /// Whether the plan cannot make further progress.
  bool get isTerminal =>
      _status == PlanStatus.completed ||
      _status == PlanStatus.blocked ||
      _status == PlanStatus.aborted;

  /// Index of the running, blocked, next pending, or last step.
  int get currentStepIndex {
    final running = _steps.indexWhere(
      (step) => step.status == PlanStepStatus.running,
    );
    if (running >= 0) return running;
    final blocked = _steps.indexWhere(
      (step) => step.status == PlanStepStatus.blocked,
    );
    if (blocked >= 0) return blocked;
    final pending = _steps.indexWhere(
      (step) => step.status == PlanStepStatus.pending,
    );
    if (pending >= 0) return pending;
    return _steps.isEmpty ? -1 : _steps.length - 1;
  }

  /// JSON-safe plan state exposed through the `plan` agent snapshot component.
  Map<String, Object?> toSnapshotState() => <String, Object?>{
    'goal': goal,
    'status': _status.name,
    'policy': policy.describe(),
    'currentStep': currentStepIndex,
    'steps': <Map<String, Object?>>[
      for (var i = 0; i < _steps.length; i++)
        <String, Object?>{
          'index': i,
          'tool': _steps[i].tool,
          'args': Map<String, Object?>.from(_steps[i].args),
          'status': _steps[i].status.name,
          'result': _steps[i].result,
        },
    ],
    'files': fileSystem.snapshot(),
  };

  /// Handles one key message and returns any resulting effects.
  List<PlannerEffect> handleKey(KeyMsg msg) {
    final key = msg.key;
    if (_isCtrlC(key)) return const <PlannerEffect>[PlannerQuitEffect()];
    if (_isSpace(key)) {
      if (_status == PlanStatus.ready || _status == PlanStatus.running) {
        _status = PlanStatus.paused;
      } else if (_status == PlanStatus.paused) {
        _status = PlanStatus.running;
      }
      return const <PlannerEffect>[];
    }
    if (_isEscape(key)) {
      _abort();
      return const <PlannerEffect>[];
    }
    return const <PlannerEffect>[];
  }

  /// Advances the plan by [delta] and returns any dispatch effects.
  ///
  /// At most one step is dispatched per call: once a step is in flight the
  /// session waits for [toolCompleted] / [actFinished]. Paused, terminal, and
  /// in-flight sessions consume no further steps.
  List<PlannerEffect> advance(Duration delta) {
    if (_status != PlanStatus.ready && _status != PlanStatus.running) {
      return const <PlannerEffect>[];
    }
    if (_awaitingCallId != null) return const <PlannerEffect>[];
    _accumulator += delta.isNegative ? Duration.zero : delta;
    if (_accumulator < stepInterval) return const <PlannerEffect>[];
    final index = _steps.indexWhere(
      (step) => step.status == PlanStepStatus.pending,
    );
    if (index < 0) {
      _status = PlanStatus.completed;
      return const <PlannerEffect>[];
    }
    _accumulator -= stepInterval;
    _status = PlanStatus.running;
    final callId = 'plan-call-${++_callCounter}';
    final step = _steps[index];
    _steps[index] = step._copyWith(status: PlanStepStatus.running);
    _awaitingCallId = callId;
    _awaitingIndex = index;
    return <PlannerEffect>[
      PlannerToolEffect(callId: callId, tool: step.tool, args: step.args),
    ];
  }

  /// Records a semantic tool result dispatched by the tool handler.
  void toolCompleted({
    required String callId,
    required bool ok,
    required String output,
  }) {
    if (_awaitingCallId != callId) return;
    final index = _awaitingIndex!;
    _awaitingCallId = null;
    _awaitingIndex = null;
    if (ok) {
      _markDone(index, output);
    } else {
      _markBlocked(index, output);
    }
  }

  /// Records the runtime act result after the `AgentRuntime.act` Cmd finishes.
  ///
  /// Policy refusals never reach a semantic handler, so no [toolCompleted]
  /// callback fires and this marks the step/plan blocked instead.
  void actFinished({required String callId, required bool ok, String? error}) {
    if (_awaitingCallId != callId) return;
    final index = _awaitingIndex!;
    _awaitingCallId = null;
    _awaitingIndex = null;
    if (ok) {
      _markDone(index, '(no tool result)');
    } else {
      _markBlocked(index, error ?? 'Agent action refused or failed');
    }
  }

  /// Plain-text view: header, plan list with results, current step, footer.
  String renderView() {
    final buffer = StringBuffer()
      ..writeln(
        'Artisanal Agent Demo — autonomous planner loop '
        '(scripted fake planner)',
      )
      ..writeln(
        '─────────────────────────────────────────────────────────────'
        '───────────',
      )
      ..writeln('Goal: $goal')
      ..writeln('Status: ${_status.name}    Policy: ${policy.describe()}')
      ..writeln()
      ..writeln('Plan:');
    for (var i = 0; i < _steps.length; i++) {
      final step = _steps[i];
      final marker = switch (step.status) {
        PlanStepStatus.pending => '[ ]',
        PlanStepStatus.running => '[>]',
        PlanStepStatus.done => '[x]',
        PlanStepStatus.blocked => '[!]',
        PlanStepStatus.skipped => '[-]',
      };
      final current = i == currentStepIndex && !isTerminal ? ' ← current' : '';
      final args = _formatArgs(step.args);
      buffer.writeln(
        '  $marker ${i + 1}. ${step.tool}'
        '${args.isEmpty ? '' : ' $args'} [${step.status.name}]$current',
      );
      if (step.result.isNotEmpty) {
        buffer.writeln('        result: ${_singleLine(step.result)}');
      }
    }
    buffer.writeln();
    buffer.writeln('Results:');
    final results = <String>[
      for (var i = 0; i < _steps.length; i++)
        if (_steps[i].status == PlanStepStatus.done ||
            _steps[i].status == PlanStepStatus.blocked)
          '  • ${_steps[i].tool}: ${_singleLine(_steps[i].result)}',
    ];
    if (results.isEmpty) {
      buffer.writeln('  (no tool results yet)');
    } else {
      buffer.writeln(results.join('\n'));
    }
    buffer.writeln();
    switch (_status) {
      case PlanStatus.ready ||
          PlanStatus.running ||
          PlanStatus.paused ||
          PlanStatus.blocked:
        final index = currentStepIndex;
        if (index >= 0) {
          final step = _steps[index];
          final args = _formatArgs(step.args);
          buffer.writeln(
            'Current step: ${index + 1} of ${_steps.length} — '
            '${step.tool}${args.isEmpty ? '' : ' $args'}'
            '${step.status == PlanStepStatus.blocked ? ' (blocked)' : ''}',
          );
        }
      case PlanStatus.completed:
        final done = _steps
            .where((step) => step.status == PlanStepStatus.done)
            .length;
        buffer.writeln(
          'Plan completed: $done of ${_steps.length} step(s) done',
        );
      case PlanStatus.aborted:
        final done = _steps
            .where((step) => step.status == PlanStepStatus.done)
            .length;
        buffer.writeln(
          'Plan aborted: $done of ${_steps.length} step(s) completed',
        );
    }
    buffer
      ..writeln()
      ..write(
        _status == PlanStatus.blocked
            ? 'Step blocked by policy/tool failure. '
                  'space pause/resume | esc abort | ctrl+c quit'
            : 'space pause/resume | esc abort | ctrl+c quit',
      );
    return buffer.toString();
  }

  void _markDone(int index, String output) {
    _steps[index] = _steps[index]._copyWith(
      status: PlanStepStatus.done,
      result: output,
    );
    final hasRemaining = _steps.any(
      (step) =>
          step.status == PlanStepStatus.pending ||
          step.status == PlanStepStatus.running,
    );
    if (!hasRemaining) _status = PlanStatus.completed;
  }

  void _markBlocked(int index, String error) {
    _steps[index] = _steps[index]._copyWith(
      status: PlanStepStatus.blocked,
      result: error,
    );
    _skipRemaining();
    _awaitingCallId = null;
    _awaitingIndex = null;
    _status = PlanStatus.blocked;
  }

  void _abort() {
    if (isTerminal) return;
    _awaitingCallId = null;
    _awaitingIndex = null;
    _accumulator = Duration.zero;
    _skipRemaining();
    _status = PlanStatus.aborted;
  }

  void _skipRemaining() {
    for (var i = 0; i < _steps.length; i++) {
      final step = _steps[i];
      if (step.status == PlanStepStatus.pending ||
          step.status == PlanStepStatus.running) {
        _steps[i] = step._copyWith(status: PlanStepStatus.skipped);
      }
    }
  }

  static String _formatArgs(Map<String, Object?> args) {
    if (args.isEmpty) return '';
    final keys = args.keys.toList()..sort();
    return keys
        .map((key) {
          final value = args[key];
          final text = value is String
              ? value.replaceAll('\n', r'\n')
              : '$value';
          return '$key=$text';
        })
        .join(' ');
  }

  static String _singleLine(String text) =>
      text.replaceAll('\r\n', ' / ').replaceAll('\n', ' / ');

  static bool _isCtrlC(Key key) =>
      key.ctrl &&
      !key.alt &&
      !key.meta &&
      !key.hyper &&
      !key.superKey &&
      key.type == KeyType.runes &&
      key.runes.length == 1 &&
      key.runes.first == 0x63;

  static bool _isSpace(Key key) =>
      key.type == KeyType.space &&
      !key.ctrl &&
      !key.alt &&
      !key.meta &&
      !key.hyper &&
      !key.superKey;

  static bool _isEscape(Key key) =>
      key.type == KeyType.escape &&
      !key.ctrl &&
      !key.alt &&
      !key.meta &&
      !key.hyper &&
      !key.superKey;
}

// ---------------------------------------------------------------------------
// TEA wrapper and Program host integration
// ---------------------------------------------------------------------------

/// Dispatched by a semantic tool handler with the deterministic tool result.
final class PlannerToolResultMsg extends Msg {
  const PlannerToolResultMsg({
    required this.callId,
    required this.ok,
    required this.output,
  });

  /// Plan step call id.
  final String callId;

  /// Whether the tool succeeded.
  final bool ok;

  /// Tool output or deterministic error message.
  final String output;
}

/// Result of the `AgentRuntime.act` Cmd for a plan step.
final class PlannerActFinishedMsg extends Msg {
  const PlannerActFinishedMsg({
    required this.callId,
    required this.ok,
    this.error,
  });

  /// Plan step call id.
  final String callId;

  /// Whether the runtime accepted and dispatched the step.
  final bool ok;

  /// Failure description when [ok] is false.
  final String? error;
}

/// Mutable binding between the demo model and its Program-attached
/// [AgentRuntime].
final class PlannerAgentHost {
  AgentRuntime? _runtime;

  /// Attached runtime, or `null` before [attach].
  AgentRuntime? get runtime => _runtime;

  /// Whether a runtime has been attached.
  bool get isAttached => _runtime != null;

  /// Binds [runtime] for tool-execution Cmds.
  void attach(AgentRuntime runtime) {
    _runtime = runtime;
  }

  /// Dispatches [request] through the attached runtime.
  Future<AgentResult> act(AgentActRequest request) {
    final runtime = _runtime;
    if (runtime == null) {
      throw StateError('AgentDemoModel is not attached to an AgentRuntime');
    }
    return runtime.act(request);
  }
}

/// TEA wrapper around the headless [PlannerSession].
///
/// The model owns the [AgentSemantics] adapter and registers one `plan`
/// snapshot component plus one `tool.<name>` component per planner tool. Plan
/// steps execute through the Program-attached [AgentRuntime], so `allow()`
/// policy is consulted before any semantic handler runs. State is synced into
/// the registry at each `update` boundary; snapshots therefore contain the plan
/// status/steps/results without mutating the model.
final class AgentDemoModel implements Model, FrameTickModel {
  AgentDemoModel({PlannerSession? session})
    : session = session ?? PlannerSession() {
    semantics = AgentSemantics()..focusedRef = 'plan';
    _registerTools();
    _syncSemantics();
  }

  /// Headless planner state machine.
  final PlannerSession session;

  /// Agent semantic adapter shared with `ProgramOptions.agent`.
  late final AgentSemantics semantics;

  /// Binding to the Program-attached [AgentRuntime].
  final PlannerAgentHost host = PlannerAgentHost();

  /// Preflight policy used by `AgentOptions.allow`.
  PlannerPolicy get policy => session.policy;

  /// Binds the runtime created by [Program] so tool Cmds can dispatch.
  void attachRuntime(AgentRuntime runtime) => host.attach(runtime);

  void _registerTools() {
    for (final tool in plannerTools) {
      semantics.register(
        AgentComponentRegistration(
          ref: tool.ref,
          kind: 'tool',
          label: '${tool.name} tool',
          state: <String, Object?>{
            'name': tool.name,
            'risk': tool.risk.name,
            'description': tool.description,
          },
          actions: const <String>['execute'],
          actionHandlers: <String, AgentActionHandler>{
            'execute': _toolHandler(tool),
          },
        ),
      );
    }
  }

  AgentActionHandler _toolHandler(PlannerToolSpec tool) {
    return (args) {
      final callId = args['callId'];
      if (callId is! String || callId.isEmpty) {
        throw ArgumentError('Tool execute requires a callId argument');
      }
      try {
        final output = switch (tool.name) {
          'read_file' => session.fileSystem.read(_stringArg(args, 'path')),
          'list_files' => _listFilesOutput(),
          'write_file' => _writeFile(args),
          _ => throw StateError('Unknown demo tool ${tool.name}'),
        };
        semantics.dispatch(
          PlannerToolResultMsg(callId: callId, ok: true, output: output),
        );
      } on Object catch (error) {
        final message = error is PlannerFsException
            ? error.message
            : 'Tool failed: ${error.runtimeType}';
        semantics.dispatch(
          PlannerToolResultMsg(callId: callId, ok: false, output: message),
        );
      }
      return AgentChange(ref: tool.ref, action: 'execute');
    };
  }

  String _listFilesOutput() {
    final files = session.fileSystem.list();
    return files.isEmpty ? '(no files)' : files.join('\n');
  }

  String _writeFile(Map<String, Object?> args) {
    final path = _stringArg(args, 'path');
    final content = _stringArg(args, 'content');
    session.fileSystem.write(path, content);
    return 'Wrote $path (${content.length} chars)';
  }

  String _stringArg(Map<String, Object?> args, String name) {
    final value = args[name];
    if (value is String) return value;
    throw ArgumentError('Tool argument "$name" must be a string');
  }

  void _syncSemantics() {
    final registration = AgentComponentRegistration(
      ref: 'plan',
      kind: 'planner',
      label: 'Agent Plan',
      state: session.toSnapshotState(),
    );
    if (semantics.registry.lookup('plan') == null) {
      semantics.registry.register(registration);
    } else {
      semantics.registry.update(registration);
    }
    semantics.screenText = session.renderView();
  }

  Cmd? _cmdForEffects(List<PlannerEffect> effects) {
    if (effects.isEmpty) return null;
    final commands = <Cmd>[];
    for (final effect in effects) {
      switch (effect) {
        case PlannerQuitEffect():
          commands.add(Cmd.quit());
        case PlannerToolEffect(:final callId, :final tool, :final args):
          commands.add(
            _toolExecutionCmd(callId: callId, tool: tool, args: args),
          );
      }
    }
    if (commands.isEmpty) return null;
    return commands.length == 1 ? commands.single : Cmd.batch(commands);
  }

  Cmd _toolExecutionCmd({
    required String callId,
    required String tool,
    required Map<String, Object?> args,
  }) {
    final stepArgs = <String, Object?>{...args, 'callId': callId, 'tool': tool};
    final request = AgentActRequest(
      steps: <AgentStep>[
        AgentStep(ref: 'tool.$tool', action: 'execute', args: stepArgs),
      ],
    );
    return Cmd.perform<AgentResult>(
      () => host.act(request),
      onSuccess: (result) => PlannerActFinishedMsg(
        callId: callId,
        ok: result.ok,
        error: result.error,
      ),
      onError: (error, _) => PlannerActFinishedMsg(
        callId: callId,
        ok: false,
        error: error.toString(),
      ),
    );
  }

  /// Ticks only dispatch while the plan can run; pausing/finishing stops them.
  @override
  bool get wantsFrameTicks =>
      session.status == PlanStatus.ready ||
      session.status == PlanStatus.running;

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    List<PlannerEffect> effects = const <PlannerEffect>[];
    switch (msg) {
      case FrameTickMsg(:final delta):
        effects = session.advance(delta);
      case KeyMsg keyMsg:
        effects = session.handleKey(keyMsg);
      case PlannerToolResultMsg(:final callId, :final ok, :final output):
        session.toolCompleted(callId: callId, ok: ok, output: output);
      case PlannerActFinishedMsg(:final callId, :final ok, :final error):
        session.actFinished(callId: callId, ok: ok, error: error);
      case _:
        break;
    }
    _syncSemantics();
    return (this, _cmdForEffects(effects));
  }

  @override
  String view() => session.renderView();
}
