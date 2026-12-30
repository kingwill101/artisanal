import 'agent_mcp.dart';

/// Throws [UnsupportedError]; the MCP stdio bridge is native-only.
///
/// {@category TUI}
Future<void> runAgentMcpBridge({
  Stream<List<int>>? input,
  void Function(String line)? stdoutWrite,
  void Function(String line)? stderrWrite,
  String? rendezvousDirectory,
  String? rendezvousPath,
  String? appName,
  Duration requestTimeout = const Duration(seconds: 15),
  AgentMcpClient? client,
}) => throw UnsupportedError(
  'The Artisanal agent MCP bridge is not supported on this platform',
);
