import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;

import 'agent_mcp.dart';
import 'agent_protocol.dart';
import 'agent_transport_io.dart';

/// Runs the MCP stdio bridge over the loopback agent transport.
///
/// Reads JSON-RPC from [input] (default stdin), writes only JSON-RPC lines via
/// [stdoutWrite] (default stdout), and sends diagnostics to [stderrWrite]
/// (default stderr). Native-only; browser builds get an explicit unsupported
/// stub. Pass [client] in tests to avoid opening a socket.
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
}) async {
  final writeOut = stdoutWrite ?? ((String line) => io.stdout.writeln(line));
  final writeErr = stderrWrite ?? ((String line) => io.stderr.writeln(line));
  final mcpClient =
      client ??
      AgentLoopbackBridgeClient(
        rendezvousDirectory: rendezvousDirectory,
        rendezvousPath: rendezvousPath,
        appName: appName,
        requestTimeout: requestTimeout,
      );
  final bridge = AgentMcpBridge(
    client: mcpClient,
    writeStdoutLine: writeOut,
    writeStderrLine: writeErr,
    requestTimeout: requestTimeout,
  );
  try {
    await bridge.run(input ?? io.stdin);
  } finally {
    await mcpClient.close();
  }
}

/// Loopback TCP client used by [runAgentMcpBridge].
///
/// Discovers the app rendezvous on each call so the bridge can attach after the
/// app starts or survive an app restart. One connection is opened per request
/// with a bounded response line; the bearer token is never logged or included
/// in errors.
///
/// {@category TUI}
final class AgentLoopbackBridgeClient implements AgentMcpClient {
  /// Creates a client for the rendezvous found in [rendezvousDirectory] or at
  /// [rendezvousPath].
  AgentLoopbackBridgeClient({
    this.rendezvousDirectory,
    this.rendezvousPath,
    this.appName,
    this.requestTimeout = const Duration(seconds: 15),
    this.maxLineBytes = agentDefaultMaxLineBytes,
  });

  /// Rendezvous directory override (or default per-user temp directory).
  final String? rendezvousDirectory;

  /// Explicit rendezvous file override.
  final String? rendezvousPath;

  /// Optional app name filter during discovery.
  final String? appName;

  /// Connect / read / write timeout per request.
  final Duration requestTimeout;

  /// Maximum response line bytes accepted.
  final int maxLineBytes;

  int _nextRequestId = 0;

  @override
  Future<Map<String, Object?>> call(
    String method,
    Map<String, Object?> params,
  ) async {
    final rendezvous = await discoverAgentRendezvous(
      directory: rendezvousDirectory,
      filePath: rendezvousPath,
      appName: appName,
    );
    io.Socket? socket;
    try {
      try {
        socket = await io.Socket.connect(
          rendezvous.host,
          rendezvous.port,
          timeout: requestTimeout,
        );
        socket.setOption(io.SocketOption.tcpNoDelay, true);
      } catch (_) {
        throw const AgentTransportException(
          AgentWireErrorCode.appNotRunning,
          'Application is not running or agent transport is unreachable',
        );
      }
      final id = '${++_nextRequestId}';
      final request = <String, Object?>{
        'protocol': agentProtocolVersion,
        'id': id,
        'token': rendezvous.token,
        'method': method,
        'params': params,
      };
      try {
        socket.add(utf8.encode(jsonEncode(request)));
        socket.add(const <int>[0x0A]);
        await socket.flush();
      } catch (_) {
        throw const AgentTransportException(
          AgentWireErrorCode.appNotRunning,
          'Application is not running or agent transport is unreachable',
        );
      }

      final line = await _readBoundedLine(
        socket,
        maxLineBytes: maxLineBytes,
        timeout: requestTimeout,
      );
      Object? decoded;
      try {
        decoded = jsonDecode(line);
      } catch (_) {
        throw const AgentTransportException(
          AgentWireErrorCode.internal,
          'Agent transport returned malformed JSON',
        );
      }
      if (decoded is! Map) {
        throw const AgentTransportException(
          AgentWireErrorCode.internal,
          'Agent transport returned an invalid response',
        );
      }
      final response = Map<Object?, Object?>.from(decoded);
      final responseId = response['id'];
      if (responseId != null && responseId != id) {
        throw const AgentTransportException(
          AgentWireErrorCode.internal,
          'Agent transport response id mismatch',
        );
      }
      if (response['ok'] == true) {
        final result = response['result'];
        if (result is Map) return Map<String, Object?>.from(result);
        return <String, Object?>{'value': result};
      }
      final error = response['error'];
      if (error is Map) {
        final rawCode = error['code'];
        final rawMessage = error['message'];
        throw AgentTransportException(
          rawCode is String ? rawCode : AgentWireErrorCode.internal,
          rawMessage is String
              ? rawMessage
              : 'Agent transport returned an error',
        );
      }
      throw const AgentTransportException(
        AgentWireErrorCode.internal,
        'Agent transport returned an invalid response',
      );
    } on AgentTransportException {
      rethrow;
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
    } on io.SocketException {
      throw const AgentTransportException(
        AgentWireErrorCode.appNotRunning,
        'Application is not running or agent transport is unreachable',
      );
    } finally {
      try {
        socket?.destroy();
      } catch (_) {}
    }
  }

  @override
  Future<void> close() async {}
}

Future<String> _readBoundedLine(
  io.Socket socket, {
  required int maxLineBytes,
  required Duration timeout,
}) {
  final completer = Completer<String>();
  final bytes = <int>[];
  StreamSubscription<List<int>>? subscription;
  Timer? timer;

  void finishError(Object error) {
    if (completer.isCompleted) return;
    timer?.cancel();
    try {
      subscription?.cancel();
    } catch (_) {}
    completer.completeError(error);
  }

  void finishLine() {
    if (completer.isCompleted) return;
    timer?.cancel();
    try {
      subscription?.cancel();
    } catch (_) {}
    var lineBytes = bytes;
    if (lineBytes.isNotEmpty && lineBytes.last == 0x0D) {
      lineBytes = lineBytes.sublist(0, lineBytes.length - 1);
    }
    try {
      completer.complete(utf8.decode(lineBytes));
    } catch (_) {
      completer.completeError(
        const AgentTransportException(
          AgentWireErrorCode.internal,
          'Agent transport returned malformed UTF-8',
        ),
      );
    }
  }

  subscription = socket.listen(
    (chunk) {
      if (completer.isCompleted) return;
      for (final byte in chunk) {
        if (byte == 0x0A) {
          finishLine();
          return;
        }
        bytes.add(byte);
        if (bytes.length > maxLineBytes) {
          finishError(
            const AgentTransportException(
              AgentWireErrorCode.lineTooLong,
              'Agent response line exceeds maximum size',
            ),
          );
          return;
        }
      }
    },
    onError: (Object error) {
      finishError(
        error is io.SocketException
            ? const AgentTransportException(
                AgentWireErrorCode.appNotRunning,
                'Application is not running or agent transport is unreachable',
              )
            : const AgentTransportException(
                AgentWireErrorCode.internal,
                'Agent transport failed',
              ),
      );
    },
    onDone: () {
      if (!completer.isCompleted) {
        finishError(
          const AgentTransportException(
            AgentWireErrorCode.appNotRunning,
            'Agent transport closed before responding',
          ),
        );
      }
    },
    cancelOnError: true,
  );
  timer = Timer(timeout, () {
    finishError(TimeoutException('Agent response timed out'));
  });
  return completer.future;
}
