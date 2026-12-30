/// Semantic agent surface for Artisanal TUI applications.
///
/// Phase 1 provides immutable, JSON-safe DTOs ([AgentSnapshot],
/// [AgentComponent], [AgentItem], [AgentStep], [AgentResult], [AgentChange]),
/// an explicit-ref semantic registry ([AgentRegistry]), revisioned snapshot
/// building, ref/label resolution, and snapshot-boundary redaction (`hidden`
/// omission and `secret` stripping).
///
/// Wire shapes are validated and encoded with `package:ack` schemas
/// ([agentItemSchema], [agentComponentSchema], [agentChangeSchema],
/// [agentSnapshotSchema], [agentStepSchema], [agentResultSchema]), which also
/// export Draft-7 JSON Schema via `toJsonSchema()` for future MCP tool
/// descriptions. [formatAgentSchemaError] maps ack's nested schema errors to
/// field-aware strings for [AgentResult.error].
///
/// Transport, MCP bridging, `allow()` policy, and Program wiring are
/// intentionally deferred to later phases; this library has no TTY or
/// ProgramOptions dependency.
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
export 'agent_registry.dart';
export 'agent_schema_error.dart';
