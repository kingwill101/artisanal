import 'package:args/command_runner.dart' as args;

/// Browser placeholder for the native-only `mcp` command.
///
/// {@category Core}
class AgentMcpCommand extends args.Command<void> {
  @override
  String get name => 'mcp';

  @override
  String get description =>
      'Run the Artisanal agent MCP stdio bridge for a running TUI app.';

  @override
  Future<void> run() async => throw UnsupportedError(
    'The Artisanal agent MCP bridge is not supported on this platform',
  );
}
