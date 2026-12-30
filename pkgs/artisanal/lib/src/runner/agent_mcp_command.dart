import '../tui/agent/agent_mcp_bridge.dart' show runAgentMcpBridge;
import 'command.dart';

/// Ready-to-register `mcp` command that runs the stdio MCP bridge.
///
/// ```dart
/// final runner = CommandRunner('my-app', 'My app')..addCommand(AgentMcpCommand());
/// await runner.run(args);
/// ```
///
/// The command only forwards MCP JSON-RPC on stdout and keeps diagnostics on
/// stderr; the app itself runs in another process (or another command) with
/// `ProgramOptions.agent` enabled.
///
/// {@category Core}
class AgentMcpCommand extends Command<void> {
  /// Creates the `mcp` command.
  AgentMcpCommand() {
    argParser.addOption(
      'rendezvous-dir',
      help: 'Override the per-user agent rendezvous directory.',
    );
    argParser.addOption(
      'app-name',
      help: 'Only attach to an app with this agent name.',
    );
  }

  @override
  String get name => 'mcp';

  @override
  String get description =>
      'Run the Artisanal agent MCP stdio bridge for a running TUI app.';

  @override
  Future<void> run() async {
    await runAgentMcpBridge(
      rendezvousDirectory: option('rendezvous-dir') as String?,
      appName: option('app-name') as String?,
    );
  }
}
