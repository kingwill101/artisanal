import 'dart:async';
import 'dart:convert';

import 'package:ack/ack.dart';

import 'agent_protocol.dart';
import 'agent_request.dart';

/// Transport client used by [AgentMcpBridge].
///
/// The native implementation connects to the app's loopback TCP endpoint with
/// the rendezvous bearer token. Tests can inject an in-memory fake.
abstract interface class AgentMcpClient {
  /// Forwards one framed request to the app and returns its result object.
  ///
  /// Throws [AgentTransportException] with a structured [code] on transport,
  /// policy, or timeout failures.
  Future<Map<String, Object?>> call(
    String method,
    Map<String, Object?> params,
  );

  /// Releases any client resources.
  Future<void> close();
}

/// JSON-RPC error codes used by the MCP stdio bridge.
abstract final class AgentMcpRpcError {
  /// Invalid JSON payload.
  static const int parseError = -32700;

  /// Invalid JSON-RPC request object.
  static const int invalidRequest = -32600;

  /// Unknown JSON-RPC method.
  static const int methodNotFound = -32601;

  /// Invalid method params / tool arguments.
  static const int invalidParams = -32602;

  /// Unexpected internal bridge failure.
  static const int internalError = -32603;

  /// Generic transport/server failure.
  static const int serverError = -32000;

  /// No running app / stale rendezvous.
  static const int appNotRunning = -32001;

  /// App rejected the bearer token.
  static const int unauthorized = -32002;

  /// Started act outcome is unknown (for example timed out).
  static const int unknownOutcome = -32003;

  /// Rendezvous or request protocol mismatch.
  static const int unsupportedProtocol = -32004;
}

/// Model Context Protocol (MCP) stdio JSON-RPC bridge over an app's agent
/// transport.
///
/// Reads one JSON-RPC object per input line, writes ONLY JSON-RPC response
/// objects to `writeStdoutLine` (one line each, no ANSI, no banners), and
/// keeps diagnostics on `writeStderrLine`. Supports `initialize`, `ping`,
/// `tools/list` (`snapshot` read-only + `act` destructive), and `tools/call`.
/// Malformed input becomes a structured JSON-RPC error and never crashes the
/// bridge or the host TUI.
///
/// {@category TUI}
final class AgentMcpBridge {
  /// Creates a bridge over [client].
  AgentMcpBridge({
    required this.client,
    required this.writeStdoutLine,
    this.writeStderrLine,
    this.serverName = 'artisanal-agent-mcp',
    this.serverVersion = '0.7.0',
    this.requestTimeout = const Duration(seconds: 15),
  });

  /// Transport client used to forward tool calls.
  final AgentMcpClient client;

  /// Sink receiving one complete JSON-RPC line per response (no newline).
  final void Function(String line) writeStdoutLine;

  /// Optional diagnostics sink; never receives secrets.
  final void Function(String line)? writeStderrLine;

  /// MCP `serverInfo.name` advertised by `initialize`.
  final String serverName;

  /// MCP `serverInfo.version` advertised by `initialize`.
  final String serverVersion;

  /// Timeout around each transport call; `act` timeouts report unknown outcome.
  final Duration requestTimeout;

  static final Map<String, Object?> _snapshotInputSchema = Ack.object(
    <String, AckSchema<Object, Object>>{},
  ).toJsonSchema();

  /// Runs the bridge until [input] closes.
  Future<void> run(Stream<List<int>> input) async {
    final lines = input
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter());
    await for (final line in lines) {
      await handleLine(line);
    }
  }

  /// Handles one JSON-RPC line. Exposed for in-memory protocol tests.
  Future<void> handleLine(String line) async {
    final trimmed = line.trim();
    if (trimmed.isEmpty) return;
    Object? decoded;
    try {
      decoded = jsonDecode(trimmed);
    } catch (_) {
      _writeJson(
        _rpcError(null, AgentMcpRpcError.parseError, 'Parse error'),
      );
      return;
    }
    if (decoded is! Map) {
      _writeJson(
        _rpcError(null, AgentMcpRpcError.invalidRequest, 'Invalid Request'),
      );
      return;
    }
    final message = Map<Object?, Object?>.from(decoded);
    final hasId = message.containsKey('id');
    final id = message['id'];
    final method = message['method'];
    if (method is! String || method.isEmpty) {
      if (hasId) {
        _writeJson(
          _rpcError(id, AgentMcpRpcError.invalidRequest, 'Invalid Request'),
        );
      }
      return;
    }
    final rawParams = message['params'];
    if (rawParams != null && rawParams is! Map) {
      if (hasId) {
        _writeJson(
          _rpcError(
            id,
            AgentMcpRpcError.invalidParams,
            'params must be an object',
          ),
        );
      }
      return;
    }
    final params = rawParams == null
        ? const <String, Object?>{}
        : Map<String, Object?>.from(rawParams as Map);

    // JSON-RPC notifications (for example notifications/initialized) never
    // receive a response.
    if (!hasId) return;

    try {
      switch (method) {
        case 'initialize':
          final requested = params['protocolVersion'];
          _writeJson(
            _rpcResult(id, <String, Object?>{
              'protocolVersion': requested is String && requested.isNotEmpty
                  ? requested
                  : '2024-11-05',
              'capabilities': <String, Object?>{'tools': <String, Object?>{}},
              'serverInfo': <String, Object?>{
                'name': serverName,
                'version': serverVersion,
              },
              'instructions':
                  'Bridge to a running Artisanal TUI agent surface. '
                  'Use snapshot to read redacted state and act to dispatch '
                  'semantic steps; policy may refuse actions.',
            }),
          );
          return;
        case 'ping':
          _writeJson(_rpcResult(id, const <String, Object?>{}));
          return;
        case 'tools/list':
          _writeJson(
            _rpcResult(id, <String, Object?>{
              'tools': <Map<String, Object?>>[
                <String, Object?>{
                  'name': 'snapshot',
                  'description':
                      'Read the current redacted semantic snapshot of the '
                      'running application (components, state, actions, '
                      'focus). Does not mutate the model.',
                  'inputSchema': _snapshotInputSchema,
                  'annotations': <String, Object?>{
                    'readOnlyHint': true,
                    'destructiveHint': false,
                    'idempotentHint': true,
                    'openWorldHint': false,
                  },
                },
                <String, Object?>{
                  'name': 'act',
                  'description':
                      'Dispatch ordered semantic steps to the running '
                      'application. Each step targets a component ref/label '
                      'with an action name and JSON args; explicit key/text '
                      'fallback steps are also supported. Policy may refuse '
                      'actions and stop a batch mid-way without rollback.',
                  'inputSchema': agentActRequestSchema.toJsonSchema(),
                  'annotations': <String, Object?>{
                    'readOnlyHint': false,
                    'destructiveHint': true,
                    'idempotentHint': false,
                    'openWorldHint': false,
                  },
                },
              ],
            }),
          );
          return;
        case 'tools/call':
          await _handleToolsCall(id, params);
          return;
        default:
          if (method.startsWith('notifications/')) return;
          _writeJson(
            _rpcError(
              id,
              AgentMcpRpcError.methodNotFound,
              'Method not found: $method',
            ),
          );
          return;
      }
    } on AgentTransportException catch (error) {
      _writeJson(_rpcErrorForTransport(id, error));
    } catch (error) {
      writeStderrLine?.call(
        'agent-mcp: internal error: ${error.runtimeType}',
      );
      _writeJson(
        _rpcError(id, AgentMcpRpcError.internalError, 'Internal error'),
      );
    }
  }

  Future<void> _handleToolsCall(Object? id, Map<String, Object?> params) async {
    final name = params['name'];
    if (name is! String || name.isEmpty) {
      _writeJson(
        _rpcError(
          id,
          AgentMcpRpcError.invalidParams,
          'tools/call requires a string name',
        ),
      );
      return;
    }
    final rawArgs = params['arguments'];
    if (rawArgs != null && rawArgs is! Map) {
      _writeJson(
        _rpcError(
          id,
          AgentMcpRpcError.invalidParams,
          'tools/call arguments must be an object',
        ),
      );
      return;
    }
    final args = rawArgs == null
        ? const <String, Object?>{}
        : Map<String, Object?>.from(rawArgs as Map);

    switch (name) {
      case 'snapshot':
        final result = await _callTransport('snapshot', const <String, Object?>{});
        _writeJson(
          _rpcResult(id, _toolResult(result, isError: false)),
        );
        return;
      case 'act':
        final result = await _callTransport('act', args);
        _writeJson(
          _rpcResult(
            id,
            _toolResult(result, isError: result['ok'] != true),
          ),
        );
        return;
      default:
        _writeJson(
          _rpcError(
            id,
            AgentMcpRpcError.invalidParams,
            'Unknown tool: $name',
          ),
        );
        return;
    }
  }

  Future<Map<String, Object?>> _callTransport(
    String method,
    Map<String, Object?> params,
  ) async {
    try {
      return await client.call(method, params).timeout(requestTimeout);
    } on TimeoutException {
      if (method == 'act') {
        throw const AgentTransportException(
          AgentWireErrorCode.unknownOutcome,
          'Agent action outcome unknown (timed out); it was not replayed',
        );
      }
      throw const AgentTransportException(
        AgentWireErrorCode.internal,
        'Agent request timed out',
      );
    }
  }

  Map<String, Object?> _toolResult(
    Map<String, Object?> payload, {
    required bool isError,
  }) => <String, Object?>{
    'content': <Map<String, Object?>>[
      <String, Object?>{'type': 'text', 'text': jsonEncode(payload)},
    ],
    'structuredContent': payload,
    'isError': isError,
  };

  Map<String, Object?> _rpcErrorForTransport(
    Object? id,
    AgentTransportException error,
  ) {
    final (code, message) = switch (error.code) {
      AgentWireErrorCode.invalidParams => (
        AgentMcpRpcError.invalidParams,
        error.message,
      ),
      AgentWireErrorCode.unknownOutcome => (
        AgentMcpRpcError.unknownOutcome,
        error.message,
      ),
      AgentWireErrorCode.appNotRunning => (
        AgentMcpRpcError.appNotRunning,
        error.message,
      ),
      AgentWireErrorCode.unauthorized => (
        AgentMcpRpcError.unauthorized,
        error.message,
      ),
      AgentWireErrorCode.unsupportedProtocol => (
        AgentMcpRpcError.unsupportedProtocol,
        error.message,
      ),
      AgentWireErrorCode.methodNotFound => (
        AgentMcpRpcError.methodNotFound,
        error.message,
      ),
      _ => (AgentMcpRpcError.serverError, error.message),
    };
    return _rpcError(
      id,
      code,
      message,
      data: <String, Object?>{'code': error.code},
    );
  }

  void _writeJson(Map<String, Object?> response) {
    writeStdoutLine(jsonEncode(response));
  }

  Map<String, Object?> _rpcResult(Object? id, Map<String, Object?> result) =>
      <String, Object?>{
        'jsonrpc': '2.0',
        'id': id,
        'result': result,
      };

  Map<String, Object?> _rpcError(
    Object? id,
    int code,
    String message, {
    Map<String, Object?>? data,
  }) => <String, Object?>{
    'jsonrpc': '2.0',
    'id': id,
    'error': <String, Object?>{
      'code': code,
      'message': message,
      'data': ?data,
    },
  };
}
