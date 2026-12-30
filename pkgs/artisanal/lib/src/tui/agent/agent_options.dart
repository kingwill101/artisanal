import 'agent_policy.dart';
import 'agent_protocol.dart';
import 'agent_semantics.dart';

/// Options for one Program's opt-in agent surface.
///
/// A Program is inert unless [ProgramOptions.agent] is supplied (or supplied
/// with `enabled: false`). Snapshot reads are allowed by default; all `act`
/// steps are denied unless [allow] returns `true`, keeping destructive or
/// unexpected actions opt-in.
///
/// {@category TUI}
class AgentOptions {
  /// Creates agent options.
  const AgentOptions({
    this.enabled = true,
    this.name = 'artisanal-app',
    this.allow,
    this.semantics,
    this.transport = const AgentTransportOptions(),
    this.actTimeout = const Duration(seconds: 5),
  });

  /// Master switch; when `false` the Program behaves as if no agent surface
  /// existed.
  final bool enabled;

  /// Application name exposed in rendezvous files and transport ping replies.
  final String name;

  /// Synchronous pre-dispatch policy. `null` denies all `act` steps while
  /// leaving redacted snapshot reads enabled.
  final AgentAllow? allow;

  /// Application semantic adapter. When omitted, an empty [AgentSemantics]
  /// surface is used so snapshot/act still respond deterministically.
  final AgentSemanticsAdapter? semantics;

  /// Native loopback transport configuration.
  final AgentTransportOptions transport;

  /// Maximum time to wait for a queued `act` request to complete. A timeout is
  /// reported as an unknown outcome and never replayed.
  final Duration actTimeout;

  /// Returns a copy with the supplied fields replaced.
  AgentOptions copyWith({
    bool? enabled,
    String? name,
    AgentAllow? allow,
    AgentSemanticsAdapter? semantics,
    AgentTransportOptions? transport,
    Duration? actTimeout,
  }) {
    return AgentOptions(
      enabled: enabled ?? this.enabled,
      name: name ?? this.name,
      allow: allow ?? this.allow,
      semantics: semantics ?? this.semantics,
      transport: transport ?? this.transport,
      actTimeout: actTimeout ?? this.actTimeout,
    );
  }
}

/// Loopback transport configuration for the agent surface.
///
/// The transport is native-only: it binds TCP on `127.0.0.1:0`, writes a
/// private rendezvous file, and requires a per-run bearer token. Browser builds
/// get an explicit unsupported stub.
///
/// {@category TUI}
class AgentTransportOptions {
  /// Creates transport options.
  const AgentTransportOptions({
    this.enabled = true,
    this.rendezvousDirectory,
    this.maxLineBytes = agentDefaultMaxLineBytes,
    this.requestTimeout = const Duration(seconds: 10),
  });

  /// Whether the Program should start the loopback TCP server.
  ///
  /// Disable this for embedded/test runtimes that drive [Program.agentRuntime]
  /// directly without opening a socket.
  final bool enabled;

  /// Optional rendezvous directory override (mostly for tests and isolated
  /// app instances). When `null`, a private per-user temp directory is used.
  final String? rendezvousDirectory;

  /// Maximum bytes allowed per JSON line in either direction.
  final int maxLineBytes;

  /// Socket connect/read timeout used by clients and server-side guards.
  final Duration requestTimeout;

  /// Returns a copy with the supplied fields replaced.
  AgentTransportOptions copyWith({
    bool? enabled,
    String? rendezvousDirectory,
    int? maxLineBytes,
    Duration? requestTimeout,
  }) {
    return AgentTransportOptions(
      enabled: enabled ?? this.enabled,
      rendezvousDirectory: rendezvousDirectory ?? this.rendezvousDirectory,
      maxLineBytes: maxLineBytes ?? this.maxLineBytes,
      requestTimeout: requestTimeout ?? this.requestTimeout,
    );
  }
}
