/// Loopback rendezvous record written by the app and discovered by bridges.
///
/// The file contains the per-run bearer token, so it must live in a private
/// per-user directory (0700) with file permissions 0600 where the platform
/// supports POSIX permissions. [toString] redacts the token so accidental
/// logging cannot leak it.
///
/// JSON keys (stable): `protocol`, `pid`, `port`, `host`, `token`, `name`,
/// `nonce`, `startedAt`.
///
/// {@category TUI}
final class AgentRendezvous {
  /// Creates a rendezvous record.
  const AgentRendezvous({
    required this.protocol,
    required this.pid,
    required this.port,
    required this.host,
    required this.token,
    required this.name,
    required this.nonce,
    required this.startedAt,
  });

  /// Wire protocol version advertised by the app.
  final int protocol;

  /// Owning app process id; used to reject stale files.
  final int pid;

  /// Loopback TCP port bound by the app.
  final int port;

  /// Loopback host (currently always `127.0.0.1`).
  final String host;

  /// Per-run bearer token (secret; never log).
  final String token;

  /// User-visible application name.
  final String name;

  /// Per-run nonce used to make the file name unique.
  final String nonce;

  /// UTC ISO-8601 start timestamp.
  final String startedAt;

  /// Serializes this rendezvous record.
  Map<String, Object?> toJson() => <String, Object?>{
    'protocol': protocol,
    'pid': pid,
    'port': port,
    'host': host,
    'token': token,
    'name': name,
    'nonce': nonce,
    'startedAt': startedAt,
  };

  /// Parses and validates a rendezvous JSON object.
  ///
  /// Throws [FormatException] for malformed records. Error messages never echo
  /// the token value.
  factory AgentRendezvous.fromJson(Map<Object?, Object?> json) {
    Object? field(String key) => json[key];
    final protocol = field('protocol');
    final pid = field('pid');
    final port = field('port');
    final host = field('host');
    final token = field('token');
    final name = field('name');
    final nonce = field('nonce');
    final startedAt = field('startedAt');
    if (protocol is! int || protocol < 1) {
      throw const FormatException('Agent rendezvous: invalid protocol');
    }
    if (pid is! int || pid <= 0) {
      throw const FormatException('Agent rendezvous: invalid pid');
    }
    if (port is! int || port < 1 || port > 65535) {
      throw const FormatException('Agent rendezvous: invalid port');
    }
    if (host is! String || host.isEmpty) {
      throw const FormatException('Agent rendezvous: invalid host');
    }
    if (token is! String || token.isEmpty) {
      throw const FormatException('Agent rendezvous: invalid token');
    }
    if (name is! String || name.isEmpty) {
      throw const FormatException('Agent rendezvous: invalid name');
    }
    if (nonce is! String || nonce.isEmpty) {
      throw const FormatException('Agent rendezvous: invalid nonce');
    }
    if (startedAt is! String || startedAt.isEmpty) {
      throw const FormatException('Agent rendezvous: invalid startedAt');
    }
    return AgentRendezvous(
      protocol: protocol,
      pid: pid,
      port: port,
      host: host,
      token: token,
      name: name,
      nonce: nonce,
      startedAt: startedAt,
    );
  }

  /// Parses a decoded JSON value, returning `null` when invalid.
  static AgentRendezvous? tryParse(Object? json) {
    if (json is! Map) return null;
    try {
      return AgentRendezvous.fromJson(Map<Object?, Object?>.from(json));
    } on FormatException {
      return null;
    }
  }

  @override
  String toString() =>
      'AgentRendezvous(protocol: $protocol, pid: $pid, port: $port, '
      'host: $host, name: $name, nonce: $nonce, token: <redacted>)';
}
