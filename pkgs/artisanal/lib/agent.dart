/// Focused Agent semantic surface entrypoint.
///
/// Exposes the Agent DTOs, `AgentRegistry`, policy, semantic adapter, runtime,
/// loopback transport, and MCP bridge without loading unrelated TUI runtime or
/// I/O pieces beyond what the active platform supports.
///
/// {@category TUI}
library;

export 'src/tui/agent/agent.dart';
