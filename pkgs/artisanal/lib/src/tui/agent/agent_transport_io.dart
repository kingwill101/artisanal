import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;

import 'agent_options.dart';
import 'agent_protocol.dart';
import 'agent_rendezvous.dart';
import 'agent_request.dart';
import 'agent_runtime.dart';
import 'agent_schema_error.dart';

/// Whether the loopback agent transport is available on this platform.
final bool isAgentTransportSupported = true;

/// Resolves the rendezvous directory path used when no override is supplied.
///
/// Uses a deterministic per-user subdirectory of the system temp directory so
/// the bridge can discover a running app without a server. On POSIX the
/// server creates/chmods the directory to 0700 and its rendezvous file to 0600
/// (best effort via `chmod`); on Windows `%TEMP%` is per-user and POSIX mode
/// bits do not apply. This is documented as defense in depth rather than an
/// OS sandbox; the file still contains the per-run bearer token.
String agentRendezvousDirectoryPath({String? override}) {
  if (override != null && override.isNotEmpty) return override;
  final base = io.Directory.systemTemp.path;
  final rawUser =
      io.Platform.environment['USER'] ??
      io.Platform.environment['USERNAME'] ??
      'user';
  final user = rawUser.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
  return '$base${io.Platform.pathSeparator}artisanal-agent-$user';
}

void _tryChmod(String path, String mode) {
  if (io.Platform.isWindows) return;
  try {
    io.Process.runSync('chmod', <String>[mode, path]);
  } catch (_) {
    // chmod is best effort: some sandboxes/platforms omit the tool.
  }
}

/// Best-effort process liveness probe for stale rendezvous records.
///
/// On POSIX we use `kill -0` (signal 0 checks permission/existence without
/// delivering a signal). On Windows we ask `tasklist` for the PID. If the
/// probe itself fails we return `true` and let the connection attempt reject
/// the endpoint; either way stale records are never accepted silently.
bool isAgentProcessAlive(int pid) {
  if (pid <= 0) return false;
  if (pid == io.pid) return true;
  if (io.Platform.isWindows) {
    try {
      final result = io.Process.runSync('tasklist', <String>[
        '/FI',
        'PID eq $pid',
        '/FO',
        'CSV',
        '/NH',
      ]);
      if (result.exitCode != 0) return true;
      final out = result.stdout.toString();
      return out.contains('"$pid"');
    } catch (_) {
      return true;
    }
  }
  try {
    final result = io.Process.runSync('kill', <String>['-0', '$pid']);
    return result.exitCode == 0;
  } catch (_) {
    if (io.Platform.isLinux) {
      return io.File('/proc/$pid').existsSync();
    }
    return true;
  }
}

/// Loopback TCP server exposing one Program's agent runtime.
///
/// Native-only by design: `ServerSocket` on `127.0.0.1:0` works on every
/// native Dart target (including Windows) without Unix sockets, named pipes,
/// or FFI. Every request must present the per-run bearer token; received lines
/// are capped at [AgentTransportOptions.maxLineBytes], and malformed input is
/// answered with a structured error (or a closed connection on framing abuse)
/// without throwing into the TUI event loop.
///
/// {@category TUI}
final class AgentTransportServer {
  /// Creates a transport server bound to [runtime].
  AgentTransportServer({
    required this.runtime,
    required this.appName,
    this.transport = const AgentTransportOptions(),
  });

  /// Runtime serving transport requests.
  final AgentRuntime runtime;

  /// Application name reported in ping replies and rendezvous files.
  final String appName;

  /// Transport configuration (line cap, rendezvous directory override).
  final AgentTransportOptions transport;

  io.ServerSocket? _server;
  StreamSubscription<io.Socket>? _serverSubscription;
  final Set<io.Socket> _connections = <io.Socket>{};
  String? _rendezvousPath;
  AgentRendezvous? _rendezvous;
  bool _started = false;

  /// Bound loopback port, or `null` before start / after stop.
  int? get port => _server?.port;

  /// Path of the private rendezvous file written on start.
  String? get rendezvousPath => _rendezvousPath;

  /// Rendezvous record written on start (token redacted in `toString`).
  AgentRendezvous? get rendezvous => _rendezvous;

  /// Starts listening and writes the rendezvous file.
  Future<void> start() async {
    if (_started) return;
    final directory = io.Directory(
      agentRendezvousDirectoryPath(override: transport.rendezvousDirectory),
    );
    if (!directory.existsSync()) {
      directory.createSync(recursive: true);
    }
    _tryChmod(directory.path, '700');

    final server = await io.ServerSocket.bind(
      io.InternetAddress.loopbackIPv4,
      0,
      shared: false,
    );
    try {
      final token = generateAgentToken();
      final nonce = generateAgentToken(bytes: 12);
      final rendezvous = AgentRendezvous(
        protocol: agentProtocolVersion,
        pid: io.pid,
        port: server.port,
        host: '127.0.0.1',
        token: token,
        name: appName,
        nonce: nonce,
        startedAt: DateTime.now().toUtc().toIso8601String(),
      );
      final path =
          '${directory.path}${io.Platform.pathSeparator}'
          'agent-${io.pid}-$nonce.json';
      final file = io.File(path);
      file.writeAsStringSync(jsonEncode(rendezvous.toJson()), flush: true);
      _tryChmod(path, '600');
      _rendezvous = rendezvous;
      _rendezvousPath = path;
      _server = server;
      _started = true;
      _serverSubscription = server.listen(
        _handleSocket,
        onError: (Object _) {},
      );
    } catch (_) {
      try {
        await server.close();
      } catch (_) {}
      rethrow;
    }
  }

  /// Stops listening, closes connections, and deletes the rendezvous file.
  ///
  /// Idempotent; safe to call from Program cleanup even if start never ran.
  Future<void> stop() async {
    _started = false;
    final subscription = _serverSubscription;
    _serverSubscription = null;
    if (subscription != null) {
      try {
        await subscription.cancel();
      } catch (_) {}
    }
    final server = _server;
    _server = null;
    if (server != null) {
      try {
        await server.close();
      } catch (_) {}
    }
    for (final socket in _connections.toList()) {
      try {
        socket.destroy();
      } catch (_) {}
    }
    _connections.clear();
    final path = _rendezvousPath;
    if (path != null) {
      try {
        final file = io.File(path);
        if (file.existsSync()) file.deleteSync();
      } catch (_) {}
    }
    // Drop the in-memory bearer token once the file is gone.
    _rendezvous = null;
  }

  void _handleSocket(io.Socket socket) {
    _connections.add(socket);
    final maxLineBytes = transport.maxLineBytes;
    final buffer = <int>[];
    StreamSubscription<List<int>>? subscription;
    var closed = false;
    Future<void> chain = Future<void>.value();

    void closeSocket() {
      if (closed) return;
      closed = true;
      _connections.remove(socket);
      try {
        subscription?.cancel();
      } catch (_) {}
      try {
        socket.destroy();
      } catch (_) {}
    }

    Future<void> sendLine(Map<String, Object?> response) async {
      if (closed) return;
      try {
        socket.add(utf8.encode(jsonEncode(response)));
        socket.add(const <int>[0x0A]);
        await socket.flush();
      } catch (_) {
        closeSocket();
      }
    }

    void queueLine(List<int> lineBytes) {
      chain = chain.then((_) async {
        if (closed) return;
        try {
          await _processLine(
            lineBytes,
            sendLine: (response) => sendLine(response),
            closeSocket: closeSocket,
          );
        } catch (_) {
          // Never let a malformed request crash the TUI event loop.
          await sendLine(
            agentWireError(
              null,
              AgentWireErrorCode.internal,
              'Agent request failed',
            ),
          );
        }
      });
    }

    subscription = socket.listen(
      (chunk) {
        if (closed) return;
        buffer.addAll(chunk);
        var index = buffer.indexOf(0x0A);
        while (index != -1) {
          final lineBytes = buffer.sublist(0, index);
          buffer.removeRange(0, index + 1);
          if (lineBytes.length > maxLineBytes) {
            chain = chain.then((_) async {
              await sendLine(
                agentWireError(
                  null,
                  AgentWireErrorCode.lineTooLong,
                  'Request line exceeds maximum size',
                ),
              );
              closeSocket();
            });
            buffer.clear();
            return;
          }
          var end = lineBytes.length;
          if (end > 0 && lineBytes[end - 1] == 0x0D) end--;
          if (end > 0) queueLine(lineBytes.sublist(0, end));
          index = buffer.indexOf(0x0A);
        }
        if (buffer.length > maxLineBytes) {
          chain = chain.then((_) async {
            await sendLine(
              agentWireError(
                null,
                AgentWireErrorCode.lineTooLong,
                'Request line exceeds maximum size',
              ),
            );
            closeSocket();
          });
          buffer.clear();
        }
      },
      onError: (Object _) => closeSocket(),
      onDone: closeSocket,
      cancelOnError: true,
    );
  }

  Future<void> _processLine(
    List<int> lineBytes, {
    required Future<void> Function(Map<String, Object?> response) sendLine,
    required void Function() closeSocket,
  }) async {
    final String line;
    try {
      line = utf8.decode(lineBytes);
    } catch (_) {
      await sendLine(
        agentWireError(
          null,
          AgentWireErrorCode.invalidRequest,
          'Malformed UTF-8 request line',
        ),
      );
      return;
    }
    Object? decoded;
    try {
      decoded = jsonDecode(line);
    } catch (_) {
      await sendLine(
        agentWireError(
          null,
          AgentWireErrorCode.invalidRequest,
          'Malformed JSON request',
        ),
      );
      return;
    }
    if (decoded is! Map) {
      await sendLine(
        agentWireError(
          null,
          AgentWireErrorCode.invalidRequest,
          'Request must be a JSON object',
        ),
      );
      return;
    }
    final map = Map<Object?, Object?>.from(decoded);
    final id = map['id'];
    if (id is! String && id is! int) {
      await sendLine(
        agentWireError(
          null,
          AgentWireErrorCode.invalidRequest,
          'Request id must be a string or integer',
        ),
      );
      return;
    }
    final expectedToken = _rendezvous?.token;
    final token = map['token'];
    if (expectedToken == null ||
        token is! String ||
        !constantTimeStringEquals(token, expectedToken)) {
      await sendLine(
        agentWireError(
          id,
          AgentWireErrorCode.unauthorized,
          'Unauthorized',
        ),
      );
      closeSocket();
      return;
    }
    final protocol = map['protocol'];
    if (protocol != null && protocol != agentProtocolVersion) {
      await sendLine(
        agentWireError(
          id,
          AgentWireErrorCode.unsupportedProtocol,
          'Unsupported protocol version',
        ),
      );
      return;
    }
    final method = map['method'];
    if (method is! String || method.isEmpty) {
      await sendLine(
        agentWireError(
          id,
          AgentWireErrorCode.invalidRequest,
          'Request method must be a string',
        ),
      );
      return;
    }
    final rawParams = map['params'];
    if (rawParams != null && rawParams is! Map) {
      await sendLine(
        agentWireError(
          id,
          AgentWireErrorCode.invalidParams,
          'Request params must be an object',
        ),
      );
      return;
    }
    final params = rawParams == null
        ? const <String, Object?>{}
        : Map<String, Object?>.from(rawParams as Map);

    switch (method) {
      case 'ping':
        await sendLine(
          agentWireSuccess(id, <String, Object?>{
            'protocol': agentProtocolVersion,
            'name': appName,
            'pid': io.pid,
          }),
        );
        return;
      case 'snapshot':
        try {
          final snapshot = await runtime.snapshot();
          await sendLine(agentWireSuccess(id, snapshot.toJson()));
        } on AgentUnknownOutcomeException catch (error) {
          await sendLine(
            agentWireError(id, AgentWireErrorCode.unknownOutcome, error.message),
          );
        } on AgentRuntimeUnavailableException catch (error) {
          await sendLine(
            agentWireError(id, AgentWireErrorCode.appNotRunning, error.message),
          );
        } catch (_) {
          await sendLine(
            agentWireError(
              id,
              AgentWireErrorCode.internal,
              'Snapshot request failed',
            ),
          );
        }
        return;
      case 'act':
        final parsed = AgentActRequest.safeParseJson(params);
        if (parsed.isFail) {
          await sendLine(
            agentWireError(
              id,
              AgentWireErrorCode.invalidParams,
              formatAgentSchemaError(parsed.getError()),
            ),
          );
          return;
        }
        final request = parsed.getOrNull();
        if (request == null) {
          await sendLine(
            agentWireError(
              id,
              AgentWireErrorCode.invalidParams,
              'Invalid act parameters',
            ),
          );
          return;
        }
        try {
          final result = await runtime.act(request);
          await sendLine(agentWireSuccess(id, result.toJson()));
        } on AgentUnknownOutcomeException catch (error) {
          // Started-but-lost acts report unknown and are never replayed.
          await sendLine(
            agentWireError(id, AgentWireErrorCode.unknownOutcome, error.message),
          );
        } on AgentRuntimeUnavailableException catch (error) {
          await sendLine(
            agentWireError(id, AgentWireErrorCode.appNotRunning, error.message),
          );
        } catch (_) {
          await sendLine(
            agentWireError(
              id,
              AgentWireErrorCode.internal,
              'Agent request failed',
            ),
          );
        }
        return;
      default:
        await sendLine(
          agentWireError(
            id,
            AgentWireErrorCode.methodNotFound,
            'Unknown agent transport method',
          ),
        );
        return;
    }
  }
}

/// Discovers the rendezvous record for a running app.
///
/// Pass [filePath] for a direct file or [directory] to scan `*.json` entries.
/// Stale records (dead pid), protocol mismatches, and missing files are
/// rejected with structured [AgentTransportException]s that never include the
/// token or other secret state.
///
/// {@category TUI}
Future<AgentRendezvous> discoverAgentRendezvous({
  String? directory,
  String? filePath,
  String? appName,
}) async {
  if (filePath != null) {
    final file = io.File(filePath);
    if (!file.existsSync()) {
      throw const AgentTransportException(
        AgentWireErrorCode.appNotRunning,
        'Agent rendezvous file not found',
      );
    }
    final AgentRendezvous rendezvous;
    try {
      final decoded = jsonDecode(file.readAsStringSync());
      if (decoded is! Map) {
        throw const FormatException('not an object');
      }
      rendezvous = AgentRendezvous.fromJson(
        Map<Object?, Object?>.from(decoded),
      );
    } catch (_) {
      throw const AgentTransportException(
        AgentWireErrorCode.appNotRunning,
        'Invalid agent rendezvous file',
      );
    }
    _validateRendezvous(rendezvous, appName: appName);
    return rendezvous;
  }

  final dirPath = agentRendezvousDirectoryPath(override: directory);
  final dir = io.Directory(dirPath);
  if (!dir.existsSync()) {
    throw const AgentTransportException(
      AgentWireErrorCode.appNotRunning,
      'No running Artisanal agent application found',
    );
  }
  final files = <io.File>[];
  try {
    for (final entity in dir.listSync()) {
      if (entity is io.File && entity.path.endsWith('.json')) {
        files.add(entity);
      }
    }
  } catch (_) {
    throw const AgentTransportException(
      AgentWireErrorCode.appNotRunning,
      'No running Artisanal agent application found',
    );
  }
  files.sort((a, b) {
    try {
      return b.statSync().modified.compareTo(a.statSync().modified);
    } catch (_) {
      return 0;
    }
  });

  var sawStale = false;
  var sawUnsupported = false;
  for (final file in files) {
    AgentRendezvous? rendezvous;
    try {
      final decoded = jsonDecode(file.readAsStringSync());
      if (decoded is Map) {
        rendezvous = AgentRendezvous.tryParse(decoded);
      }
    } catch (_) {
      rendezvous = null;
    }
    if (rendezvous == null) continue;
    if (appName != null && rendezvous.name != appName) continue;
    if (rendezvous.protocol != agentProtocolVersion) {
      sawUnsupported = true;
      continue;
    }
    if (!isAgentProcessAlive(rendezvous.pid)) {
      sawStale = true;
      continue;
    }
    return rendezvous;
  }
  if (sawStale) {
    throw const AgentTransportException(
      AgentWireErrorCode.appNotRunning,
      'Agent rendezvous is stale (pid is not running)',
    );
  }
  if (sawUnsupported) {
    throw const AgentTransportException(
      AgentWireErrorCode.unsupportedProtocol,
      'Agent rendezvous protocol version is not supported',
    );
  }
  throw const AgentTransportException(
    AgentWireErrorCode.appNotRunning,
    'No running Artisanal agent application found',
  );
}

void _validateRendezvous(AgentRendezvous rendezvous, {String? appName}) {
  if (rendezvous.protocol != agentProtocolVersion) {
    throw const AgentTransportException(
      AgentWireErrorCode.unsupportedProtocol,
      'Agent rendezvous protocol version is not supported',
    );
  }
  if (appName != null && rendezvous.name != appName) {
    throw const AgentTransportException(
      AgentWireErrorCode.appNotRunning,
      'No matching Artisanal agent application found',
    );
  }
  if (!isAgentProcessAlive(rendezvous.pid)) {
    throw const AgentTransportException(
      AgentWireErrorCode.appNotRunning,
      'Agent rendezvous is stale (pid is not running)',
    );
  }
}
