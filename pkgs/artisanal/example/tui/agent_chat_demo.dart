import 'dart:convert';

import 'package:artisanal/tui.dart';

/// A scripted agent-chat demo built on the Artisanal TEA runtime and agent
/// semantic surface.
///
/// Run with:
///
/// ```sh
/// dart run example/tui/agent_chat_demo.dart
/// ```
///
/// The provider is a deterministic fake: no network, no LLM. It streams
/// scripted tokens on frame ticks and may request tools from the in-memory demo
/// filesystem. Tool calls go through the Program-attached [AgentRuntime] and
/// its [AgentAllow] preflight policy:
///
/// - `read_file` and `list_files` are read-only and auto-allowed by policy.
/// - `write_file` is destructive: the UI asks for approval and the policy only
///   allows the step after the user approves that exact call.
///
/// Keys:
/// - `enter`: send the input line (while idle) or approve a pending tool call.
/// - `y`: approve a pending tool call.
/// - `n` / `esc`: deny a pending tool call (the denial feeds back to the fake
///   provider loop and no tool executes).
/// - `ctrl+c`: quit.
/// - Printable keys, arrows, home/end, backspace/delete, and word/line editing
///   shortcuts are delegated to [TextEditingBehavior] for the input line.
///
/// Composition: [AgentChatDemoModel] owns an [AgentSemantics] adapter and
/// registers a `chat` snapshot component plus one `tool.<name>` component per
/// demo tool. `main` creates [Program] with `ProgramOptions.agent` and binds
/// `program.agentRuntime` to the model before `run()`. Tool calls dispatch as
/// `AgentActRequest` steps through `AgentRuntime.act`, so `allow()` runs before
/// any semantic handler and snapshots expose the transcript and pending
/// approval without mutating the model.
Future<void> main() async {
  final model = AgentChatDemoModel();
  final program = Program<AgentChatDemoModel>(
    model,
    options: ProgramOptions(
      altScreen: true,
      agent: AgentOptions(
        name: 'artisanal-agent-chat',
        semantics: model.semantics,
        allow: model.policy.allow,
      ),
    ),
  );
  // Program creates its AgentRuntime in the constructor, so the model can bind
  // its tool-execution Cmds to the real runtime and allow() policy before run.
  model.attachRuntime(program.agentRuntime!);
  await program.run();
}

// ---------------------------------------------------------------------------
// Demo tool catalog and in-memory filesystem
// ---------------------------------------------------------------------------

/// Risk classification used by the demo policy and approval UI.
enum ToolRisk {
  /// Safe to auto-allow; no user confirmation required.
  readOnly,

  /// Destructive; requires explicit UI approval before execution.
  destructive,
}

/// Description of one demo tool registered as an agent component.
final class DemoToolSpec {
  const DemoToolSpec({
    required this.name,
    required this.risk,
    required this.description,
  });

  /// Tool name used in provider requests and semantic component refs.
  final String name;

  /// Risk classification.
  final ToolRisk risk;

  /// Human-readable description exposed in snapshots.
  final String description;

  /// Stable semantic component ref (`tool.<name>`).
  String get ref => 'tool.$name';
}

/// The three demo tools. Order is stable for snapshots and tests.
const List<DemoToolSpec> demoTools = <DemoToolSpec>[
  DemoToolSpec(
    name: 'read_file',
    risk: ToolRisk.readOnly,
    description: 'Read a file from the in-memory demo filesystem',
  ),
  DemoToolSpec(
    name: 'list_files',
    risk: ToolRisk.readOnly,
    description: 'List files in the in-memory demo filesystem',
  ),
  DemoToolSpec(
    name: 'write_file',
    risk: ToolRisk.destructive,
    description: 'Write a file in the in-memory demo filesystem',
  ),
];

/// Looks up a demo tool by name.
DemoToolSpec? demoToolByName(String name) {
  for (final tool in demoTools) {
    if (tool.name == name) return tool;
  }
  return null;
}

/// Error raised by [DemoFileSystem] operations.
final class DemoFsException implements Exception {
  const DemoFsException(this.message);

  /// Deterministic error text.
  final String message;

  @override
  String toString() => 'DemoFsException: $message';
}

/// In-memory filesystem used by the demo tools.
final class DemoFileSystem {
  DemoFileSystem({Map<String, String>? initialFiles})
    : _files = <String, String>{
        'hello.txt': 'Hello from the in-memory demo filesystem!',
        'readme.md': 'Artisanal agent chat demo\n',
        ...?initialFiles,
      };

  final Map<String, String> _files;

  /// Reads [path], throwing [DemoFsException] when missing.
  String read(String path) {
    final content = _files[path];
    if (content == null) throw DemoFsException('File not found: $path');
    return content;
  }

  /// Returns sorted file paths.
  List<String> list() => _files.keys.toList()..sort();

  /// Writes [content] to [path].
  void write(String path, String content) {
    if (path.trim().isEmpty) {
      throw const DemoFsException('Path must not be empty');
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
// Provider seam and deterministic fake provider
// ---------------------------------------------------------------------------

/// One scripted event streamed by a [ChatProvider].
sealed class ProviderEvent {
  const ProviderEvent();
}

/// A chunk of assistant text (one token-ish step).
final class ProviderTextDelta extends ProviderEvent {
  const ProviderTextDelta(this.text);

  /// Text appended to the open assistant transcript entry.
  final String text;
}

/// A request for the host to invoke a tool.
final class ProviderToolRequest extends ProviderEvent {
  const ProviderToolRequest({
    required this.callId,
    required this.toolName,
    required this.args,
  });

  /// Caller-supplied identifier used for approval and result correlation.
  final String callId;

  /// Name of the requested demo tool.
  final String toolName;

  /// JSON-safe tool arguments.
  final Map<String, Object?> args;
}

/// Marks the end of a provider turn.
final class ProviderDone extends ProviderEvent {
  const ProviderDone();
}

/// Result fed back to the provider loop after a tool call resolves.
enum ToolOutcomeStatus {
  /// The tool executed successfully.
  succeeded,

  /// The user denied approval; the tool did not execute.
  denied,

  /// The tool failed or was refused by policy.
  failed,
}

/// Outcome passed to [ChatProvider.resumeAfterTool].
final class ToolOutcome {
  const ToolOutcome._(this.status, this.output);

  /// Successful execution with deterministic [output].
  const ToolOutcome.succeeded(String output)
    : this._(ToolOutcomeStatus.succeeded, output);

  /// User denied the call; no tool ran.
  const ToolOutcome.denied()
    : this._(ToolOutcomeStatus.denied, 'Denied by user');

  /// Execution failed with [output].
  const ToolOutcome.failed(String output)
    : this._(ToolOutcomeStatus.failed, output);

  /// Outcome category.
  final ToolOutcomeStatus status;

  /// Deterministic output or error text.
  final String output;

  /// Whether the tool executed successfully.
  bool get ok => status == ToolOutcomeStatus.succeeded;

  /// Whether the user denied the call.
  bool get denied => status == ToolOutcomeStatus.denied;
}

/// Minimal provider seam for the demo. Real LLM adapters are deferred; this
/// interface only has to drive a scripted turn and resume after a tool result.
abstract interface class ChatProvider {
  /// Starts a turn for [prompt] and returns its scripted events.
  List<ProviderEvent> startTurn(String prompt);

  /// Returns follow-up events after [callId] resolves with [outcome].
  List<ProviderEvent> resumeAfterTool(String callId, ToolOutcome outcome);
}

/// One deterministic scripted provider scenario.
final class ChatScenario {
  ChatScenario({
    required this.id,
    required this.triggers,
    required this.script,
    required this.followUp,
  });

  /// Stable scenario identifier.
  final String id;

  /// Case-insensitive substrings matched against the user prompt. Empty means
  /// this scenario is the fallback.
  final List<String> triggers;

  /// Initial events for a turn. Tool scenarios end with [ProviderToolRequest]
  /// (the provider pauses until the tool resolves).
  final List<ProviderEvent> script;

  /// Events streamed after the tool call resolves.
  final List<ProviderEvent> Function(ToolOutcome outcome) followUp;

  /// Whether this scenario matches [prompt].
  bool matches(String prompt) {
    if (triggers.isEmpty) return true;
    final lower = prompt.toLowerCase();
    return triggers.any(lower.contains);
  }
}

List<ProviderEvent> _streamText(String text) {
  final chunks = RegExp(r'\S+\s*')
      .allMatches(text)
      .map((match) => match.group(0)!)
      .toList(growable: false);
  return <ProviderEvent>[for (final chunk in chunks) ProviderTextDelta(chunk)];
}

List<ProviderEvent> _finishTurn(List<ProviderEvent> events) => <ProviderEvent>[
  ...events,
  const ProviderDone(),
];

/// Deterministic scripted provider: no network and no LLM calls.
final class FakeChatProvider implements ChatProvider {
  FakeChatProvider({List<ChatScenario>? scenarios})
    : scenarios = List<ChatScenario>.unmodifiable(
        scenarios ?? defaultScenarios,
      ) {
    if (this.scenarios.isEmpty) {
      throw ArgumentError.value(scenarios, 'scenarios', 'must not be empty');
    }
  }

  /// Scripted scenarios used by the demo.
  static final List<ChatScenario> defaultScenarios = <ChatScenario>[
    ChatScenario(
      id: 'read',
      triggers: const <String>['read', 'hello.txt'],
      script: <ProviderEvent>[
        ..._streamText('Let me read hello.txt for you.'),
        const ProviderToolRequest(
          callId: 'call-read-1',
          toolName: 'read_file',
          args: <String, Object?>{'path': 'hello.txt'},
        ),
      ],
      followUp: (outcome) => _finishTurn(<ProviderEvent>[
        ..._streamText(
          outcome.ok
              ? 'The file says: ${outcome.output.trim()}'
              : 'I could not read hello.txt: ${outcome.output}',
        ),
      ]),
    ),
    ChatScenario(
      id: 'write',
      triggers: const <String>['write', 'save', 'notes'],
      script: <ProviderEvent>[
        ..._streamText('I will write notes.md.'),
        const ProviderToolRequest(
          callId: 'call-write-1',
          toolName: 'write_file',
          args: <String, Object?>{
            'path': 'notes.md',
            'content': 'Notes from the agent chat demo\n',
          },
        ),
      ],
      followUp: (outcome) => _finishTurn(<ProviderEvent>[
        ..._streamText(switch (outcome.status) {
          ToolOutcomeStatus.succeeded => 'Wrote notes.md. ${outcome.output}',
          ToolOutcomeStatus.denied => 'Understood — I will not write notes.md.',
          ToolOutcomeStatus.failed =>
            'I could not write notes.md: ${outcome.output}',
        }),
      ]),
    ),
    ChatScenario(
      id: 'list',
      triggers: const <String>['list', 'files'],
      script: <ProviderEvent>[
        ..._streamText('Here are the demo files.'),
        const ProviderToolRequest(
          callId: 'call-list-1',
          toolName: 'list_files',
          args: <String, Object?>{},
        ),
      ],
      followUp: (outcome) => _finishTurn(<ProviderEvent>[
        ..._streamText(
          outcome.ok
              ? 'Files: ${outcome.output.replaceAll('\n', ', ')}'
              : 'I could not list the files: ${outcome.output}',
        ),
      ]),
    ),
    ChatScenario(
      id: 'greeting',
      triggers: const <String>[],
      script: _finishTurn(
        _streamText(
          'Hello! Ask me to read hello.txt, list files, or write notes.md.',
        ),
      ),
      followUp: (outcome) =>
          _finishTurn(_streamText('No tool call was requested.')),
    ),
  ];

  /// Ordered scenario list; the first match wins and the last is the fallback.
  final List<ChatScenario> scenarios;

  ChatScenario? _activeScenario;

  @override
  List<ProviderEvent> startTurn(String prompt) {
    final scenario = scenarios.firstWhere(
      (candidate) => candidate.matches(prompt),
      orElse: () => scenarios.last,
    );
    _activeScenario = scenario;
    return List<ProviderEvent>.of(scenario.script);
  }

  @override
  List<ProviderEvent> resumeAfterTool(String callId, ToolOutcome outcome) {
    final scenario = _activeScenario;
    if (scenario == null) return const <ProviderEvent>[];
    return List<ProviderEvent>.of(scenario.followUp(outcome));
  }
}

// ---------------------------------------------------------------------------
// Policy
// ---------------------------------------------------------------------------

/// Synchronous preflight policy for the demo's agent surface.
///
/// Read-only tools are auto-allowed when [autoAllowReadOnly] is true.
/// Destructive tools are allowed only when the model granted approval for that
/// exact `(callId, toolName, args)` tuple. Approval grants are single-use and
/// revoked by the write handler after it executes.
final class ChatToolPolicy {
  ChatToolPolicy({this.autoAllowReadOnly = true});

  /// Whether read-only tools bypass UI approval.
  final bool autoAllowReadOnly;

  final Map<String, String> _approvals = <String, String>{};

  /// Whether [tool] must be approved in the UI before dispatch.
  bool requiresApproval(DemoToolSpec tool) {
    if (tool.risk == ToolRisk.destructive) return true;
    return !autoAllowReadOnly;
  }

  /// Grants approval for one exact tool call.
  void grantApproval({
    required String callId,
    required String toolName,
    required Map<String, Object?> args,
  }) {
    _approvals[callId] = _signature(toolName, args);
  }

  /// Revokes any approval for [callId].
  void revokeApproval(String callId) {
    _approvals.remove(callId);
  }

  /// Whether [callId] currently has an approval grant.
  bool isApproved(String callId) => _approvals.containsKey(callId);

  /// [AgentAllow] preflight policy passed to `AgentOptions.allow`.
  bool allow(AgentPolicyContext context) {
    if (context.kind != AgentRequestKind.semantic) return false;
    if (context.componentKind != 'tool' || context.action != 'execute') {
      return false;
    }
    final ref = context.componentRef;
    if (ref == null || !ref.startsWith('tool.')) return false;
    final toolName = ref.substring('tool.'.length);
    final spec = demoToolByName(toolName);
    if (spec == null) return false;
    if (spec.risk == ToolRisk.readOnly && autoAllowReadOnly) return true;
    final callId = context.args['callId'];
    if (callId is! String || callId.isEmpty) return false;
    final expected = _approvals[callId];
    if (expected == null) return false;
    return expected == _signature(toolName, context.args);
  }

  static String _signature(String toolName, Map<String, Object?> args) {
    final keys =
        args.keys.where((key) => key != 'callId' && key != 'tool').toList()
          ..sort();
    final normalized = <String, Object?>{
      for (final key in keys) key: args[key],
    };
    return '$toolName:${jsonEncode(normalized)}';
  }
}

// ---------------------------------------------------------------------------
// Transcript DTOs
// ---------------------------------------------------------------------------

/// Kind of one transcript entry.
enum ChatEntryKind {
  /// Prompt submitted by the user.
  user,

  /// Streamed provider response text.
  assistant,

  /// A tool call requested by the provider.
  toolCall,

  /// The result (or denial/failure) of a tool call.
  toolResult,

  /// Local system guidance or status text.
  system,
}

/// Lifecycle status of a tool call transcript entry.
enum ToolCallStatus {
  /// Waiting for the user's y/enter approval.
  pendingApproval,

  /// Approved or auto-allowed; dispatch is in flight.
  running,

  /// The tool executed successfully.
  succeeded,

  /// The user denied the call; it did not execute.
  denied,

  /// The tool failed or was refused by policy.
  failed,
}

/// One immutable transcript entry.
final class ChatEntry {
  const ChatEntry({
    required this.id,
    required this.kind,
    required this.text,
    this.toolCallId,
    this.toolName,
    this.toolArgs = const <String, Object?>{},
    this.risk,
    this.toolStatus,
  });

  /// Monotonic entry identifier.
  final int id;

  /// Entry kind.
  final ChatEntryKind kind;

  /// Rendered text (assistant text accumulates tokens while streaming).
  final String text;

  /// Provider call id for tool-call/tool-result entries.
  final String? toolCallId;

  /// Tool name for tool-call/tool-result entries.
  final String? toolName;

  /// JSON-safe tool arguments for tool-call entries.
  final Map<String, Object?> toolArgs;

  /// Tool risk classification for tool-call entries.
  final ToolRisk? risk;

  /// Tool call lifecycle status.
  final ToolCallStatus? toolStatus;

  /// Returns a copy with [text] and/or [toolStatus] replaced.
  ChatEntry copyWith({String? text, ToolCallStatus? toolStatus}) {
    return ChatEntry(
      id: id,
      kind: kind,
      text: text ?? this.text,
      toolCallId: toolCallId,
      toolName: toolName,
      toolArgs: toolArgs,
      risk: risk,
      toolStatus: toolStatus ?? this.toolStatus,
    );
  }

  /// JSON-safe snapshot representation.
  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'kind': kind.name,
    'text': text,
    if (toolCallId != null) 'toolCallId': toolCallId,
    if (toolName != null) 'tool': toolName,
    if (toolArgs.isNotEmpty) 'args': Map<String, Object?>.from(toolArgs),
    if (risk != null) 'risk': risk!.name,
    if (toolStatus != null) 'status': toolStatus!.name,
  };
}

/// Pending destructive-tool approval shown in the UI and snapshot.
final class PendingApproval {
  const PendingApproval({
    required this.callId,
    required this.toolName,
    required this.args,
    required this.risk,
  });

  /// Provider call id.
  final String callId;

  /// Tool waiting for approval.
  final String toolName;

  /// Tool arguments shown to the user.
  final Map<String, Object?> args;

  /// Risk classification (always destructive in the default demo policy).
  final ToolRisk risk;

  /// JSON-safe snapshot representation.
  Map<String, Object?> toJson() => <String, Object?>{
    'callId': callId,
    'tool': toolName,
    'args': Map<String, Object?>.from(args),
    'risk': risk.name,
  };
}

// ---------------------------------------------------------------------------
// Effects and session
// ---------------------------------------------------------------------------

/// Side effect requested by the headless [AgentChatSession].
sealed class ChatEffect {
  const ChatEffect();
}

/// Request the TEA wrapper to quit.
final class ChatQuitEffect extends ChatEffect {
  const ChatQuitEffect();
}

/// Request tool execution through the agent runtime.
final class ChatToolExecutionEffect extends ChatEffect {
  const ChatToolExecutionEffect({
    required this.callId,
    required this.toolName,
    required this.args,
    required this.approved,
  });

  /// Provider call id.
  final String callId;

  /// Tool to execute.
  final String toolName;

  /// JSON-safe provider arguments.
  final Map<String, Object?> args;

  /// Whether this call was explicitly approved by the user (false when the
  /// policy auto-allowed a read-only tool).
  final bool approved;
}

/// Headless chat state machine: transcript, input editing, fake streaming,
/// pending approval, and provider loop. It is independent of any terminal or
/// Program loop, so tests can drive it with deterministic ticks and keys.
final class AgentChatSession {
  AgentChatSession({
    DemoFileSystem? fileSystem,
    ChatProvider? provider,
    ChatToolPolicy? policy,
    this.streamInterval = defaultStreamInterval,
  }) : fileSystem = fileSystem ?? DemoFileSystem(),
       policy = policy ?? ChatToolPolicy(),
       provider = provider ?? FakeChatProvider() {
    if (streamInterval <= Duration.zero) {
      throw ArgumentError.value(
        streamInterval,
        'streamInterval',
        'must be positive',
      );
    }
    _entries.add(
      ChatEntry(
        id: _nextEntryId++,
        kind: ChatEntryKind.system,
        text: 'Fake provider ready. Try "read hello.txt", "list files", or "write notes.md".',
      ),
    );
  }

  /// Default time between scripted provider events (one token/chunk per tick).
  static const Duration defaultStreamInterval = Duration(milliseconds: 40);

  /// In-memory filesystem used by the demo tools.
  final DemoFileSystem fileSystem;

  /// Preflight policy used by the agent runtime and approval flow.
  final ChatToolPolicy policy;

  /// Scripted provider seam.
  final ChatProvider provider;

  /// Time between streamed scripted events.
  final Duration streamInterval;

  final List<ChatEntry> _entries = <ChatEntry>[];
  final List<ProviderEvent> _pendingEvents = <ProviderEvent>[];
  final Map<String, _ActiveToolCall> _activeCalls = <String, _ActiveToolCall>{};
  final TextEditingBehavior _editing = TextEditingBehavior();
  PendingApproval? _pendingApproval;
  String? _awaitingCallId;
  int? _openAssistantEntryId;
  int _nextEntryId = 1;
  bool _turnActive = false;
  Duration _streamAccumulator = Duration.zero;

  /// Immutable view of transcript entries in order.
  List<ChatEntry> get entries => List<ChatEntry>.unmodifiable(_entries);

  /// Pending tool approval, or `null`.
  PendingApproval? get pendingApproval => _pendingApproval;

  /// Current input line text.
  String get inputText => _editing.text;

  /// Cursor position in graphemes for the input line.
  int get inputCursor => _editing.cursor;

  /// Whether a provider turn is in flight.
  bool get isTurnActive => _turnActive;

  /// Whether an assistant entry is currently receiving streamed tokens.
  bool get isStreaming => _openAssistantEntryId != null;

  /// Whether the session is busy (turn active or approval pending).
  bool get isBusy => _turnActive || _pendingApproval != null;

  /// Whether a dispatched tool call is awaiting its result.
  bool get isAwaitingTool => _awaitingCallId != null;

  /// JSON-safe state exposed through the `chat` agent component snapshot.
  Map<String, Object?> toSnapshotState() => <String, Object?>{
    'transcript': <Map<String, Object?>>[
      for (final entry in _entries) entry.toJson(),
    ],
    'pendingApproval': _pendingApproval?.toJson(),
    'input': inputText,
    'streaming': isStreaming,
    'turnActive': _turnActive,
    'files': fileSystem.snapshot(),
  };

  /// Handles one key message and returns any resulting effects.
  List<ChatEffect> handleKey(KeyMsg msg) {
    final key = msg.key;
    if (_isCtrlC(key)) return const <ChatEffect>[ChatQuitEffect()];
    if (_pendingApproval != null) {
      if (_isApproveKey(key)) return approvePending();
      if (_isDenyKey(key)) return denyPending();
      return const <ChatEffect>[];
    }
    final context = _ChatInputContext();
    final result = _editing.onKey(msg, context);
    if (result is! Handled) return const <ChatEffect>[];
    return _collectInputEffects(result, context);
  }

  /// Inserts pasted text into the input line (newlines become spaces).
  List<ChatEffect> handlePaste(String text) {
    if (_pendingApproval != null) return const <ChatEffect>[];
    final sanitized = text.replaceAll(RegExp(r'[\r\n]+'), ' ');
    if (sanitized.isEmpty) return const <ChatEffect>[];
    final context = _ChatInputContext();
    final result = _editing.insertText(sanitized, context);
    if (result is! Handled) return const <ChatEffect>[];
    return _collectInputEffects(result, context);
  }

  /// Approves the pending tool call and returns its execution effect.
  List<ChatEffect> approvePending() {
    final pending = _pendingApproval;
    if (pending == null) return const <ChatEffect>[];
    policy.grantApproval(
      callId: pending.callId,
      toolName: pending.toolName,
      args: pending.args,
    );
    _pendingApproval = null;
    final call = _activeCalls[pending.callId];
    if (call != null) {
      _updateEntry(
        call.entryId,
        (entry) => entry.copyWith(toolStatus: ToolCallStatus.running),
      );
    }
    return <ChatEffect>[
      ChatToolExecutionEffect(
        callId: pending.callId,
        toolName: pending.toolName,
        args: Map<String, Object?>.unmodifiable(pending.args),
        approved: true,
      ),
    ];
  }

  /// Denies the pending tool call, records the denial, and resumes the
  /// provider loop with a denied [ToolOutcome].
  List<ChatEffect> denyPending() {
    final pending = _pendingApproval;
    if (pending == null) return const <ChatEffect>[];
    _pendingApproval = null;
    final call = _activeCalls.remove(pending.callId);
    _awaitingCallId = null;
    if (call != null) {
      _updateEntry(
        call.entryId,
        (entry) => entry.copyWith(toolStatus: ToolCallStatus.denied),
      );
    }
    _appendEntry(
      ChatEntryKind.toolResult,
      'Denied by user; ${pending.toolName} was not executed.',
      toolCallId: pending.callId,
      toolName: pending.toolName,
      toolStatus: ToolCallStatus.denied,
    );
    _resumeAfterTool(pending.callId, const ToolOutcome.denied());
    return const <ChatEffect>[];
  }

  /// Advances scripted streaming by [delta] and returns any effects.
  ///
  /// One provider event is consumed per [streamInterval] elapsed; partial
  /// time is carried across ticks. While an approval or tool call is pending,
  /// time does not advance the provider loop.
  List<ChatEffect> advance(Duration delta) {
    final elapsed = delta.isNegative ? Duration.zero : delta;
    if (!_turnActive ||
        _pendingEvents.isEmpty ||
        _awaitingCallId != null ||
        _pendingApproval != null) {
      return const <ChatEffect>[];
    }
    _streamAccumulator += elapsed;
    final effects = <ChatEffect>[];
    var steps = 0;
    while (_turnActive &&
        _streamAccumulator >= streamInterval &&
        _pendingEvents.isNotEmpty &&
        _awaitingCallId == null &&
        _pendingApproval == null &&
        steps < 1000) {
      _streamAccumulator -= streamInterval;
      _processProviderEvent(_pendingEvents.removeAt(0), effects);
      steps++;
    }
    return effects;
  }

  /// Records a successful/failed tool result from the semantic handler and
  /// resumes the provider loop with the outcome.
  void toolCompleted({
    required String callId,
    required bool ok,
    required String output,
  }) {
    final call = _activeCalls.remove(callId);
    if (call == null) return;
    _awaitingCallId = null;
    policy.revokeApproval(callId);
    final outcome = ok
        ? ToolOutcome.succeeded(output)
        : ToolOutcome.failed(output);
    final status = ok ? ToolCallStatus.succeeded : ToolCallStatus.failed;
    _updateEntry(call.entryId, (entry) => entry.copyWith(toolStatus: status));
    _appendEntry(
      ChatEntryKind.toolResult,
      output,
      toolCallId: callId,
      toolName: call.toolName,
      toolStatus: status,
    );
    _resumeAfterTool(callId, outcome);
  }

  /// Records a refusal/failure from the agent runtime (for example policy
  /// refusal or an unknown outcome) when no handler result was dispatched.
  void toolFailed({required String callId, required String error}) {
    if (!_activeCalls.containsKey(callId)) return;
    toolCompleted(
      callId: callId,
      ok: false,
      output: 'Tool call refused or failed: $error',
    );
  }

  /// Plain-text transcript (header + entries), used for view and screenText.
  String renderTranscript() {
    final buffer = StringBuffer()
      ..writeln(
        'Artisanal Agent Chat — scripted fake provider (no network/LLM)',
      )
      ..writeln('────────────────────────────────────────────────────────────');
    for (final entry in _entries) {
      buffer.writeln(_formatEntry(entry));
    }
    return buffer.toString().trimRight();
  }

  /// Full plain-text view: transcript, approval prompt, footer, and input line.
  String renderView() {
    final buffer = StringBuffer()..writeln(renderTranscript());
    final pending = _pendingApproval;
    if (pending != null) {
      buffer
        ..writeln()
        ..writeln(
          'Approval required: ${pending.toolName} (${pending.risk.name})',
        )
        ..writeln('  args: ${_formatArgs(pending.args)}')
        ..writeln('  press y or enter to approve; n or esc to deny');
    } else if (_turnActive) {
      buffer
        ..writeln()
        ..writeln(
          _awaitingCallId != null
              ? 'Waiting for tool execution…'
              : 'Assistant is responding…',
        );
    }
    buffer
      ..writeln()
      ..writeln('enter send | y/enter approve | n/esc deny | ctrl+c quit')
      ..write('> $inputText');
    return buffer.toString();
  }

  List<ChatEffect> _collectInputEffects(
    Handled result,
    _ChatInputContext context,
  ) {
    final submitted = <String>[];
    for (final effect in result.effects) {
      if (effect is Emit && effect.message is TextSubmittedMsg) {
        submitted.add((effect.message as TextSubmittedMsg).text);
      }
    }
    for (final message in context.emitted) {
      if (message is TextSubmittedMsg) submitted.add(message.text);
    }
    final effects = <ChatEffect>[];
    for (final text in submitted) {
      effects.addAll(_submitPrompt(text));
    }
    return effects;
  }

  List<ChatEffect> _submitPrompt(String raw) {
    final prompt = raw.trim();
    if (prompt.isEmpty || _turnActive || _pendingApproval != null) {
      return const <ChatEffect>[];
    }
    _editing.setText('');
    _appendEntry(ChatEntryKind.user, prompt);
    _pendingEvents.addAll(provider.startTurn(prompt));
    _turnActive = true;
    _streamAccumulator = Duration.zero;
    return const <ChatEffect>[];
  }

  void _processProviderEvent(ProviderEvent event, List<ChatEffect> effects) {
    switch (event) {
      case ProviderTextDelta(:final text):
        final openId = _openAssistantEntryId;
        if (openId == null) {
          final entry = _appendEntry(ChatEntryKind.assistant, text);
          _openAssistantEntryId = entry.id;
        } else {
          _updateEntry(
            openId,
            (entry) => entry.copyWith(text: entry.text + text),
          );
        }
      case ProviderToolRequest(:final callId, :final toolName, :final args):
        _closeAssistantEntry();
        final spec = demoToolByName(toolName);
        if (spec == null) {
          _appendEntry(
            ChatEntryKind.toolCall,
            'Requested $toolName',
            toolCallId: callId,
            toolName: toolName,
            toolArgs: Map<String, Object?>.from(args),
            risk: ToolRisk.destructive,
            toolStatus: ToolCallStatus.failed,
          );
          _appendEntry(
            ChatEntryKind.toolResult,
            'Unknown tool: $toolName',
            toolCallId: callId,
            toolName: toolName,
            toolStatus: ToolCallStatus.failed,
          );
          _resumeAfterTool(
            callId,
            ToolOutcome.failed('Unknown tool: $toolName'),
          );
          return;
        }
        final requiresApproval = policy.requiresApproval(spec);
        final callEntry = _appendEntry(
          ChatEntryKind.toolCall,
          'Requested ${spec.name}',
          toolCallId: callId,
          toolName: spec.name,
          toolArgs: Map<String, Object?>.from(args),
          risk: spec.risk,
          toolStatus: requiresApproval
              ? ToolCallStatus.pendingApproval
              : ToolCallStatus.running,
        );
        _awaitingCallId = callId;
        _activeCalls[callId] = _ActiveToolCall(
          entryId: callEntry.id,
          toolName: spec.name,
        );
        if (requiresApproval) {
          _pendingApproval = PendingApproval(
            callId: callId,
            toolName: spec.name,
            args: Map<String, Object?>.unmodifiable(args),
            risk: spec.risk,
          );
        } else {
          effects.add(
            ChatToolExecutionEffect(
              callId: callId,
              toolName: spec.name,
              args: Map<String, Object?>.unmodifiable(args),
              approved: false,
            ),
          );
        }
      case ProviderDone():
        _closeAssistantEntry();
        _turnActive = false;
        _streamAccumulator = Duration.zero;
        _pendingEvents.clear();
    }
  }

  void _resumeAfterTool(String callId, ToolOutcome outcome) {
    final followUp = provider.resumeAfterTool(callId, outcome);
    _pendingEvents.addAll(followUp);
    _streamAccumulator = Duration.zero;
    if (_pendingEvents.isNotEmpty) {
      _turnActive = true;
    } else if (_awaitingCallId == null && _pendingApproval == null) {
      _turnActive = false;
    }
  }

  void _closeAssistantEntry() {
    _openAssistantEntryId = null;
  }

  ChatEntry _appendEntry(
    ChatEntryKind kind,
    String text, {
    String? toolCallId,
    String? toolName,
    Map<String, Object?>? toolArgs,
    ToolRisk? risk,
    ToolCallStatus? toolStatus,
  }) {
    final entry = ChatEntry(
      id: _nextEntryId++,
      kind: kind,
      text: text,
      toolCallId: toolCallId,
      toolName: toolName,
      toolArgs: toolArgs == null
          ? const <String, Object?>{}
          : Map<String, Object?>.unmodifiable(toolArgs),
      risk: risk,
      toolStatus: toolStatus,
    );
    _entries.add(entry);
    return entry;
  }

  void _updateEntry(int id, ChatEntry Function(ChatEntry entry) update) {
    final index = _entries.indexWhere((entry) => entry.id == id);
    if (index >= 0) _entries[index] = update(_entries[index]);
  }

  static bool _isCtrlC(Key key) =>
      key.ctrl &&
      !key.alt &&
      !key.meta &&
      !key.hyper &&
      !key.superKey &&
      key.type == KeyType.runes &&
      key.runes.length == 1 &&
      key.runes.first == 0x63;

  static bool _isPlainRune(Key key, String lower) {
    if (key.type != KeyType.runes || key.runes.length != 1) return false;
    if (key.ctrl || key.alt || key.meta || key.hyper || key.superKey) {
      return false;
    }
    return String.fromCharCode(key.runes.first).toLowerCase() == lower;
  }

  static bool _isApproveKey(Key key) =>
      (key.type == KeyType.enter &&
          !key.ctrl &&
          !key.alt &&
          !key.meta &&
          !key.hyper &&
          !key.superKey) ||
      _isPlainRune(key, 'y');

  static bool _isDenyKey(Key key) =>
      (key.type == KeyType.escape &&
          !key.ctrl &&
          !key.alt &&
          !key.meta &&
          !key.hyper &&
          !key.superKey) ||
      _isPlainRune(key, 'n');
}

final class _ActiveToolCall {
  const _ActiveToolCall({required this.entryId, required this.toolName});

  final int entryId;
  final String toolName;
}

final class _ChatInputContext implements BehaviorContext {
  final List<Msg> emitted = <Msg>[];

  @override
  String get ownerId => 'agent-chat-input';

  @override
  bool get isFocused => true;

  @override
  BehaviorLayout? get layout => null;

  @override
  void requestRebuild() {}

  @override
  void requestRepaint() {}

  @override
  void capturePointer() {}

  @override
  void releasePointer() {}

  @override
  LayerHost? get layerHost => null;

  @override
  void pushLayer(Object layer) {}

  @override
  void popLayer(Object layer) {}

  @override
  String? get currentFocus => null;

  @override
  bool requestFocus(String focusId) => false;

  @override
  bool restoreFocus(String? focusId) => false;

  @override
  void emit(Msg message) => emitted.add(message);

  @override
  void run(Cmd command) {}
}

String _formatEntry(ChatEntry entry) {
  switch (entry.kind) {
    case ChatEntryKind.user:
      return 'you> ${entry.text}';
    case ChatEntryKind.assistant:
      return 'assistant> ${entry.text}';
    case ChatEntryKind.toolCall:
      final risk = entry.risk?.name ?? 'unknown';
      final status = entry.toolStatus?.name ?? 'requested';
      return 'tool-call> ${entry.toolName} [$risk] ($status) '
          'args: ${_formatArgs(entry.toolArgs)}';
    case ChatEntryKind.toolResult:
      final status = entry.toolStatus?.name ?? 'result';
      return 'tool-result> [${entry.toolName ?? 'tool'}/$status] '
          '${entry.text}';
    case ChatEntryKind.system:
      return 'system> ${entry.text}';
  }
}

String _formatArgs(Map<String, Object?> args) {
  if (args.isEmpty) return '(none)';
  final keys = args.keys.toList()..sort();
  return keys.map((key) => '$key=${_formatArgValue(args[key])}').join(', ');
}

String _formatArgValue(Object? value) {
  if (value is String) return value.replaceAll('\n', r'\n');
  return '$value';
}

// ---------------------------------------------------------------------------
// TEA wrapper and Program host integration
// ---------------------------------------------------------------------------

/// Dispatched by a semantic tool handler with the deterministic tool result.
final class ChatToolResultMsg extends Msg {
  const ChatToolResultMsg({
    required this.callId,
    required this.ok,
    required this.output,
  });

  /// Provider call id.
  final String callId;

  /// Whether the tool succeeded.
  final bool ok;

  /// Tool output or deterministic error message.
  final String output;
}

/// Result of the `AgentRuntime.act` Cmd for a tool execution.
final class ChatActFinishedMsg extends Msg {
  const ChatActFinishedMsg({
    required this.callId,
    required this.ok,
    this.error,
  });

  /// Provider call id.
  final String callId;

  /// Whether the runtime accepted and dispatched the step.
  final bool ok;

  /// Failure description when [ok] is false.
  final String? error;
}

/// Mutable binding between the demo model and its Program-attached
/// [AgentRuntime].
final class ChatAgentHost {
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
      throw StateError('AgentChatDemoModel is not attached to an AgentRuntime');
    }
    return runtime.act(request);
  }
}

/// TEA wrapper around the headless [AgentChatSession].
///
/// The model owns the [AgentSemantics] adapter and registers one `chat`
/// snapshot component plus one `tool.<name>` component per demo tool. Tool
/// execution is dispatched through the Program-attached [AgentRuntime], so
/// `allow()` policy is consulted before any semantic handler runs. State is
/// synced into the registry at each `update` boundary; snapshots therefore
/// contain the transcript and pending approval without mutating the model.
final class AgentChatDemoModel implements Model {
  AgentChatDemoModel({AgentChatSession? session})
    : session = session ?? AgentChatSession() {
    semantics = AgentSemantics()..focusedRef = 'chat';
    _registerComponents();
    _syncSemantics();
  }

  /// Headless chat state machine.
  final AgentChatSession session;

  /// Agent semantic adapter shared with `ProgramOptions.agent`.
  late final AgentSemantics semantics;

  /// Binding to the Program-attached [AgentRuntime].
  final ChatAgentHost host = ChatAgentHost();

  /// Preflight policy used by `AgentOptions.allow`.
  ChatToolPolicy get policy => session.policy;

  /// Binds the runtime created by [Program] so tool Cmds can dispatch.
  void attachRuntime(AgentRuntime runtime) => host.attach(runtime);

  void _registerComponents() {
    for (final tool in demoTools) {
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

  AgentActionHandler _toolHandler(DemoToolSpec tool) {
    return (args) {
      final callId = args['callId'];
      if (callId is! String || callId.isEmpty) {
        throw ArgumentError('Tool execute requires a callId argument');
      }
      try {
        final output = switch (tool.name) {
          'read_file' => session.fileSystem.read(_stringArg(args, 'path')),
          'list_files' => _listFilesOutput(),
          'write_file' => _writeFile(callId, args),
          _ => throw StateError('Unknown demo tool ${tool.name}'),
        };
        semantics.dispatch(
          ChatToolResultMsg(callId: callId, ok: true, output: output),
        );
      } on Object catch (error) {
        final message = error is DemoFsException
            ? error.message
            : 'Tool failed: ${error.runtimeType}';
        semantics.dispatch(
          ChatToolResultMsg(callId: callId, ok: false, output: message),
        );
      }
      return AgentChange(ref: tool.ref, action: 'execute');
    };
  }

  String _listFilesOutput() {
    final files = session.fileSystem.list();
    return files.isEmpty ? '(no files)' : files.join('\n');
  }

  String _writeFile(String callId, Map<String, Object?> args) {
    session.policy.revokeApproval(callId);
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
      ref: 'chat',
      kind: 'chat',
      label: 'Agent Chat',
      state: session.toSnapshotState(),
    );
    if (semantics.registry.lookup('chat') == null) {
      semantics.registry.register(registration);
    } else {
      semantics.registry.update(registration);
    }
    semantics.screenText = session.renderTranscript();
  }

  Cmd? _cmdForEffects(List<ChatEffect> effects) {
    if (effects.isEmpty) return null;
    final commands = <Cmd>[];
    for (final effect in effects) {
      switch (effect) {
        case ChatQuitEffect():
          commands.add(Cmd.quit());
        case ChatToolExecutionEffect(
          :final callId,
          :final toolName,
          :final args,
        ):
          commands.add(
            _toolExecutionCmd(callId: callId, toolName: toolName, args: args),
          );
      }
    }
    if (commands.isEmpty) return null;
    return commands.length == 1 ? commands.single : Cmd.batch(commands);
  }

  Cmd _toolExecutionCmd({
    required String callId,
    required String toolName,
    required Map<String, Object?> args,
  }) {
    final stepArgs = <String, Object?>{
      ...args,
      'callId': callId,
      'tool': toolName,
    };
    final request = AgentActRequest(
      steps: <AgentStep>[
        AgentStep(ref: 'tool.$toolName', action: 'execute', args: stepArgs),
      ],
    );
    return Cmd.perform<AgentResult>(
      () => host.act(request),
      onSuccess: (result) => ChatActFinishedMsg(
        callId: callId,
        ok: result.ok,
        error: result.error,
      ),
      onError: (error, _) => ChatActFinishedMsg(
        callId: callId,
        ok: false,
        error: error.toString(),
      ),
    );
  }

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    List<ChatEffect> effects = const <ChatEffect>[];
    switch (msg) {
      case FrameTickMsg(:final delta):
        effects = session.advance(delta);
      case KeyMsg keyMsg:
        effects = session.handleKey(keyMsg);
      case PasteTextMsg(:final content):
        effects = session.handlePaste(content);
      case ChatToolResultMsg(:final callId, :final ok, :final output):
        session.toolCompleted(callId: callId, ok: ok, output: output);
      case ChatActFinishedMsg(:final callId, :final ok, :final error):
        if (!ok) {
          session.toolFailed(callId: callId, error: error ?? 'unknown error');
        }
      case _:
        break;
    }
    _syncSemantics();
    return (this, _cmdForEffects(effects));
  }

  @override
  String view() => session.renderView();
}
