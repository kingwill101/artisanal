import 'agent_options.dart';
import 'agent_rendezvous.dart';
import 'agent_runtime.dart';

/// Whether the loopback agent transport is available on this platform.
const bool isAgentTransportSupported = false;

/// Throws [UnsupportedError]; the agent transport is native-only.
String agentRendezvousDirectoryPath({String? override}) =>
    throw UnsupportedError(
      'The Artisanal agent transport is not supported on this platform',
    );

/// Throws [UnsupportedError]; the agent transport is native-only.
bool isAgentProcessAlive(int pid) => false;

/// Placeholder transport server for browser builds.
///
/// Every operation fails explicitly so browser apps cannot silently believe an
/// agent endpoint is available. Program checks [isAgentTransportSupported] and
/// leaves the in-process [AgentRuntime] usable without a socket instead.
///
/// {@category TUI}
final class AgentTransportServer {
  /// Creates an unsupported server placeholder.
  AgentTransportServer({
    required AgentRuntime runtime,
    required String appName,
    AgentTransportOptions transport = const AgentTransportOptions(),
  });

  /// Always `null`.
  int? get port => null;

  /// Always `null`.
  String? get rendezvousPath => null;

  /// Always `null`.
  AgentRendezvous? get rendezvous => null;

  /// Always throws [UnsupportedError].
  Future<void> start() => throw UnsupportedError(
    'The Artisanal agent transport is not supported on this platform',
  );

  /// Always throws [UnsupportedError].
  Future<void> stop() => throw UnsupportedError(
    'The Artisanal agent transport is not supported on this platform',
  );
}

/// Throws [UnsupportedError]; rendezvous discovery is native-only.
Future<AgentRendezvous> discoverAgentRendezvous({
  String? directory,
  String? filePath,
  String? appName,
}) => throw UnsupportedError(
  'The Artisanal agent transport is not supported on this platform',
);
