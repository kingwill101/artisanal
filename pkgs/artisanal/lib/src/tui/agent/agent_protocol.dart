import 'dart:convert';
import 'dart:math';

/// Wire protocol version for the loopback agent transport and rendezvous file.
const int agentProtocolVersion = 1;

/// Default maximum bytes accepted for one JSON line on either side.
const int agentDefaultMaxLineBytes = 1024 * 1024;

/// Compact human-readable protocol version for diagnostics.
const String agentProtocolVersionString = '1';

/// Error codes used by the agent wire protocol, bridge, and MCP errors.
///
/// Kept as plain strings so they survive JSON round-trips and map directly to
/// MCP JSON-RPC `error.data.code` values.
abstract final class AgentWireErrorCode {
  /// Missing or wrong bearer token.
  static const String unauthorized = 'unauthorized';

  /// Malformed UTF-8, JSON, or envelope shape.
  static const String invalidRequest = 'invalidRequest';

  /// Valid envelope but bad method parameters.
  static const String invalidParams = 'invalidParams';

  /// Unknown transport method.
  static const String methodNotFound = 'methodNotFound';

  /// One line exceeded the configured framing cap.
  static const String lineTooLong = 'lineTooLong';

  /// Rendezvous / request protocol version is not supported.
  static const String unsupportedProtocol = 'unsupportedProtocol';

  /// No running app / stale rendezvous / connection refused.
  static const String appNotRunning = 'app-not-running';

  /// A started action was lost (for example timed out); outcome is unknown.
  static const String unknownOutcome = 'unknown';

  /// Unexpected internal failure.
  static const String internal = 'internal';
}

/// Structured error shared by agent transport, discovery, and MCP bridging.
///
/// Messages are safe to surface: they never include tokens, secret state, or
/// rejected argument values.
///
/// {@category TUI}
final class AgentTransportException implements Exception {
  /// Creates a transport exception.
  const AgentTransportException(this.code, this.message);

  /// Stable machine-readable error code (see [AgentWireErrorCode]).
  final String code;

  /// Human-readable description safe for logs and JSON-RPC errors.
  final String message;

  @override
  String toString() => 'AgentTransportException($code): $message';
}

/// Generates a cryptographically strong URL-safe bearer token.
String generateAgentToken({int bytes = 32}) {
  final random = Random.secure();
  final data = List<int>.generate(bytes, (_) => random.nextInt(256));
  return base64UrlEncode(data).replaceAll('=', '');
}

/// Compares two strings without early exit on content mismatch.
///
/// Length is compared first for simplicity; token content comparisons stay
/// constant-time so rejected guesses do not reveal prefix matches. Callers must
/// never include either value in errors or logs.
bool constantTimeStringEquals(String a, String b) {
  // Same instance is equal by definition; distinct instances still go through
  // the constant-time byte loop below (JSON decoding always yields a new
  // string, so real token checks never take this fast path).
  if (identical(a, b)) return true;
  final aBytes = utf8.encode(a);
  final bBytes = utf8.encode(b);
  var diff = aBytes.length ^ bBytes.length;
  final length = aBytes.length > bBytes.length
      ? aBytes.length
      : bBytes.length;
  for (var i = 0; i < length; i++) {
    final av = i < aBytes.length ? aBytes[i] : 0;
    final bv = i < bBytes.length ? bBytes[i] : 0;
    diff |= av ^ bv;
  }
  return diff == 0;
}

/// Builds a successful transport response envelope.
Map<String, Object?> agentWireSuccess(Object? id, Object? result) =>
    <String, Object?>{
      'protocol': agentProtocolVersion,
      'id': id,
      'ok': true,
      'result': result,
    };

/// Builds a structured error transport response envelope.
///
/// Error messages must never contain tokens, secret component state, or
/// rejected argument text.
Map<String, Object?> agentWireError(
  Object? id,
  String code,
  String message, {
  Map<String, Object?>? data,
}) => <String, Object?>{
  'protocol': agentProtocolVersion,
  'id': id,
  'ok': false,
  'error': <String, Object?>{
    'code': code,
    'message': message,
    'data': ?data,
  },
};
