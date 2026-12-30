/// Semantic agent surface for Artisanal TUI applications.
///
/// Core surface:
/// - Immutable, JSON-safe DTOs ([AgentSnapshot], [AgentComponent],
///   [AgentItem], [AgentStep], [AgentResult], [AgentChange]) validated and
///   encoded with `package:ack` schemas ([agentItemSchema],
///   [agentComponentSchema], [agentChangeSchema], [agentSnapshotSchema],
///   [agentStepSchema], [agentResultSchema], [agentActRequestSchema]), which
///   also export Draft-7 JSON Schema via `toJsonSchema()`.
/// - [AgentRegistry] with explicit refs, revisioned snapshots, ref/label
///   resolution, and snapshot-boundary redaction (`hidden` omission, `secret`
///   stripping).
/// - [AgentAllow] / [AgentPolicyContext] pre-dispatch policy (deny-by-default
///   for `act`; snapshot reads always available and redacted).
/// - [AgentSemanticsAdapter] / [AgentSemantics] registration seam for app
///   components and named action handlers.
/// - [AgentRuntime] Program-attached dispatcher: serialized through the TEA
///   message queue, with batch refusal semantics and unknown-outcome timeouts.
/// - [AgentOptions] / [AgentTransportOptions] opt-in `ProgramOptions.agent`
///   configuration.
/// - Loopback TCP transport ([AgentTransportServer], [AgentRendezvous]) and the
///   MCP stdio bridge ([AgentMcpBridge], [runAgentMcpBridge]) on native
///   platforms; browser builds get explicit unsupported stubs.
///
/// ```dart
/// import 'package:artisanal/agent.dart';
///
/// final registry = AgentRegistry()
///   ..register(
///     AgentComponentRegistration(
///       ref: 'counter',
///       kind: 'counter',
///       label: 'Counter',
///       state: {'count': 0},
///       actions: ['increment'],
///     ),
///   );
/// final snapshot = registry.snapshot(focusedRef: 'counter');
/// print(snapshot.resolveRef('')); // 'counter'
/// ```
///
/// {@category TUI}
library;

export 'agent_dto.dart';
export 'agent_mcp.dart';
export 'agent_mcp_bridge.dart';
export 'agent_options.dart';
export 'agent_policy.dart';
export 'agent_protocol.dart';
export 'agent_registry.dart';
export 'agent_rendezvous.dart';
export 'agent_request.dart';
export 'agent_runtime.dart' hide AgentActionMsg, AgentRuntimeMessage;
export 'agent_schema_error.dart';
export 'agent_semantics.dart';
export 'agent_transport.dart';

