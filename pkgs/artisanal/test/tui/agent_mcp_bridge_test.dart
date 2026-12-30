import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:artisanal/agent.dart';
import 'package:artisanal/args.dart' as args;
import 'package:test/test.dart';

final class _FakeMcpClient implements AgentMcpClient {
  final List<(String, Map<String, Object?>)> calls =
      <(String, Map<String, Object?>)>[];
  Future<Map<String, Object?>> Function(String, Map<String, Object?>)? handler;
  AgentTransportException? error;

  @override
  Future<Map<String, Object?>> call(
    String method,
    Map<String, Object?> params,
  ) async {
    calls.add((method, Map<String, Object?>.from(params)));
    final pending = error;
    if (pending != null) throw pending;
    return handler?.call(method, params) ?? const <String, Object?>{};
  }

  @override
  Future<void> close() async {}
}

List<Map<String, Object?>> _decodeOutput(List<String> lines) {
  final decoded = <Map<String, Object?>>[];
  for (final line in lines) {
    expect(line, isNot(contains('\x1b')), reason: 'stdout must be ANSI-free');
    final value = jsonDecode(line);
    expect(value, isA<Map>());
    final map = Map<String, Object?>.from(value as Map);
    expect(map['jsonrpc'], '2.0');
    decoded.add(map);
  }
  return decoded;
}

Future<List<Map<String, Object?>>> _runLines(
  List<String> lines, {
  required _FakeMcpClient client,
}) async {
  final output = <String>[];
  final bridge = AgentMcpBridge(
    client: client,
    writeStdoutLine: output.add,
    writeStderrLine: (_) {},
  );
  await bridge.run(Stream<List<int>>.value(utf8.encode(lines.join('\n'))));
  return _decodeOutput(output);
}

final class _TransportHost {
  _TransportHost() {
    semantics = AgentSemantics()..focusedRef = 'counter';
    _sync(0);
    late AgentRuntime created;
    created = AgentRuntime(
      adapter: semantics,
      allow: (_) => true,
      name: 'bridge-test-app',
      actTimeout: const Duration(seconds: 1),
      enqueueInternal: (msg) {
        scheduleMicrotask(() => created.handleMessage(msg));
      },
      dispatch: (_) {},
      isRunning: () => true,
    );
    runtime = created;
  }

  late final AgentSemantics semantics;
  late final AgentRuntime runtime;

  void _sync(int count) {
    final registration = AgentComponentRegistration(
      ref: 'counter',
      kind: 'counter',
      label: 'Counter',
      state: {'count': count},
      actionHandlers: {
        'increment': (_) {
          _sync(count + 1);
          return const AgentChange(ref: 'counter', action: 'increment');
        },
      },
    );
    if (semantics.registry.lookup('counter') == null) {
      semantics.registry.register(registration);
    } else {
      semantics.registry.update(registration);
    }
  }
}

void main() {
  group('AgentMcpBridge protocol', () {
    test('initialize, notifications, and ping shape', () async {
      final client = _FakeMcpClient();
      final responses = await _runLines(
        [
          jsonEncode({
            'jsonrpc': '2.0',
            'id': 1,
            'method': 'initialize',
            'params': {
              'protocolVersion': '2025-06-18',
              'capabilities': {},
              'clientInfo': {'name': 'test', 'version': '1'},
            },
          }),
          jsonEncode({
            'jsonrpc': '2.0',
            'method': 'notifications/initialized',
          }),
          jsonEncode({'jsonrpc': '2.0', 'id': 2, 'method': 'ping'}),
        ],
        client: client,
      );
      expect(responses, hasLength(2));
      expect(responses.first['id'], 1);
      final init = responses.first['result']! as Map;
      expect(init['protocolVersion'], '2025-06-18');
      expect((init['capabilities']! as Map)['tools'], isA<Map>());
      expect((init['serverInfo']! as Map)['name'], 'artisanal-agent-mcp');
      expect(responses.last['id'], 2);
      expect(responses.last['result'], isEmpty);
      expect(client.calls, isEmpty);
    });

    test('tools/list exposes snapshot readOnly and act destructive with ack schemas', () async {
      final client = _FakeMcpClient();
      final responses = await _runLines(
        [
          jsonEncode({'jsonrpc': '2.0', 'id': 't1', 'method': 'tools/list'}),
        ],
        client: client,
      );
      expect(responses, hasLength(1));
      final tools = (responses.single['result']! as Map)['tools']! as List;
      expect(tools, hasLength(2));
      final snapshot = Map<String, Object?>.from(tools[0] as Map);
      final act = Map<String, Object?>.from(tools[1] as Map);
      expect(snapshot['name'], 'snapshot');
      expect((snapshot['annotations']! as Map)['readOnlyHint'], isTrue);
      expect((snapshot['inputSchema']! as Map)['type'], 'object');
      expect(act['name'], 'act');
      expect((act['annotations']! as Map)['readOnlyHint'], isFalse);
      expect((act['annotations']! as Map)['destructiveHint'], isTrue);
      expect(act['inputSchema'], agentActRequestSchema.toJsonSchema());
      expect(client.calls, isEmpty);
    });

    test('tools/call forwards snapshot/act and wraps structured results', () async {
      final client = _FakeMcpClient();
      final snapshotPayload = <String, Object?>{
        'revision': 2,
        'components': <Object?>[],
        'screenText': '',
        'focusedRef': 'counter',
      };
      final actPayload = <String, Object?>{
        'ok': true,
        'error': null,
        'changes': [
          {'ref': 'counter', 'action': 'increment', 'source': 'agent'},
        ],
        'snapshot': snapshotPayload,
      };
      client.handler = (method, params) async => switch (method) {
        'snapshot' => snapshotPayload,
        'act' => actPayload,
        _ => <String, Object?>{},
      };
      final responses = await _runLines(
        [
          jsonEncode({
            'jsonrpc': '2.0',
            'id': 1,
            'method': 'tools/call',
            'params': {'name': 'snapshot', 'arguments': <String, Object?>{}},
          }),
          jsonEncode({
            'jsonrpc': '2.0',
            'id': 2,
            'method': 'tools/call',
            'params': {
              'name': 'act',
              'arguments': {
                'steps': [
                  {'ref': 'counter', 'action': 'increment'},
                ],
              },
            },
          }),
        ],
        client: client,
      );
      expect(responses, hasLength(2));
      final snapshotResult = responses.first['result']! as Map;
      expect(snapshotResult['isError'], isFalse);
      expect(snapshotResult['structuredContent'], snapshotPayload);
      final content = snapshotResult['content']! as List;
      expect((content.single as Map)['type'], 'text');
      expect(
        jsonDecode((content.single as Map)['text']! as String),
        snapshotPayload,
      );
      final actResult = responses.last['result']! as Map;
      expect(actResult['isError'], isFalse);
      expect(actResult['structuredContent'], actPayload);
      expect(client.calls.map((c) => c.$1).toList(), ['snapshot', 'act']);
      expect(client.calls.last.$2, {
        'steps': [
          {'ref': 'counter', 'action': 'increment'},
        ],
      });
    });

    test('refused act is a tool result with isError, not a protocol crash', () async {
      final client = _FakeMcpClient();
      client.handler = (method, params) async => <String, Object?>{
        'ok': false,
        'error': 'Agent action refused by policy: increment',
        'changes': <Object?>[],
        'snapshot': {'revision': 1, 'components': <Object?>[]},
      };
      final responses = await _runLines(
        [
          jsonEncode({
            'jsonrpc': '2.0',
            'id': 7,
            'method': 'tools/call',
            'params': {
              'name': 'act',
              'arguments': {
                'steps': [
                  {'ref': 'counter', 'action': 'increment'},
                ],
              },
            },
          }),
        ],
        client: client,
      );
      final result = responses.single['result']! as Map;
      expect(result['isError'], isTrue);
      expect(
        (result['structuredContent']! as Map)['error'],
        contains('refused'),
      );
    });

    test('structured transport errors map to JSON-RPC errors', () async {
      Future<Map<String, Object?>> callWithError(
        String tool,
        Map<String, Object?> args,
        AgentTransportException error,
      ) async {
        final client = _FakeMcpClient()..error = error;
        final responses = await _runLines(
          [
            jsonEncode({
              'jsonrpc': '2.0',
              'id': 1,
              'method': 'tools/call',
              'params': {'name': tool, 'arguments': args},
            }),
          ],
          client: client,
        );
        return responses.single;
      }

      final appNotRunning = await callWithError(
        'snapshot',
        const <String, Object?>{},
        const AgentTransportException(
          AgentWireErrorCode.appNotRunning,
          'No running Artisanal agent application found',
        ),
      );
      expect((appNotRunning['error']! as Map)['code'], -32001);
      expect((appNotRunning['error']! as Map)['data'], {
        'code': 'app-not-running',
      });

      final invalidParams = await callWithError(
        'act',
        const <String, Object?>{'steps': <Object?>[]},
        const AgentTransportException(
          AgentWireErrorCode.invalidParams,
          '#/steps: Required property is missing.',
        ),
      );
      expect((invalidParams['error']! as Map)['code'], -32602);
      expect((invalidParams['error']! as Map)['data'], {
        'code': 'invalidParams',
      });

      final unknownOutcome = await callWithError(
        'act',
        const <String, Object?>{
          'steps': [
            {'ref': 'counter', 'action': 'increment'},
          ],
        },
        const AgentTransportException(
          AgentWireErrorCode.unknownOutcome,
          'Agent action outcome unknown (timed out); it was not replayed',
        ),
      );
      expect((unknownOutcome['error']! as Map)['code'], -32003);
      expect((unknownOutcome['error']! as Map)['data'], {'code': 'unknown'});

      final client = _FakeMcpClient();
      final unknownTool = await _runLines(
        [
          jsonEncode({
            'jsonrpc': '2.0',
            'id': 3,
            'method': 'tools/call',
            'params': {'name': 'nope', 'arguments': {}},
          }),
        ],
        client: client,
      );
      expect((unknownTool.single['error']! as Map)['code'], -32602);
      expect(client.calls, isEmpty);
    });

    test('parse errors, invalid requests, unknown methods stay JSON-RPC', () async {
      final client = _FakeMcpClient();
      final responses = await _runLines(
        [
          '{bad json',
          jsonEncode(['not', 'an', 'object']),
          jsonEncode({'jsonrpc': '2.0', 'id': 4, 'method': 'unknown/method'}),
        ],
        client: client,
      );
      expect(responses, hasLength(3));
      expect((responses[0]['error']! as Map)['code'], -32700);
      expect((responses[1]['error']! as Map)['code'], -32600);
      expect((responses[2]['error']! as Map)['code'], -32601);
    });
  });

  group('AgentMcpCommand', () {
    test('is exported from args.dart as the mcp command', () {
      final command = args.AgentMcpCommand();
      expect(command.name, 'mcp');
      expect(command.description, contains('MCP'));
    });
  });

  group('runAgentMcpBridge over loopback transport', () {
    test('runs an end-to-end snapshot/act session with pure stdout', () async {
      final dir = Directory.systemTemp.createTempSync('artisanal-agent-mcp-');
      addTearDown(() {
        try {
          if (dir.existsSync()) dir.deleteSync(recursive: true);
        } catch (_) {}
      });
      final host = _TransportHost();
      final server = AgentTransportServer(
        runtime: host.runtime,
        appName: 'bridge-test-app',
        transport: AgentTransportOptions(rendezvousDirectory: dir.path),
      );
      await server.start();
      addTearDown(server.stop);

      final input = <String>[
        jsonEncode({
          'jsonrpc': '2.0',
          'id': 1,
          'method': 'initialize',
          'params': {'protocolVersion': '2024-11-05'},
        }),
        jsonEncode({
          'jsonrpc': '2.0',
          'id': 2,
          'method': 'tools/call',
          'params': {'name': 'snapshot', 'arguments': {}},
        }),
        jsonEncode({
          'jsonrpc': '2.0',
          'id': 3,
          'method': 'tools/call',
          'params': {
            'name': 'act',
            'arguments': {
              'steps': [
                {'ref': 'counter', 'action': 'increment'},
              ],
            },
          },
        }),
        jsonEncode({
          'jsonrpc': '2.0',
          'id': 4,
          'method': 'tools/call',
          'params': {'name': 'snapshot', 'arguments': {}},
        }),
      ];
      final stdoutLines = <String>[];
      final stderrLines = <String>[];
      await runAgentMcpBridge(
        input: Stream<List<int>>.value(
          utf8.encode('${input.join('\n')}\n'),
        ),
        stdoutWrite: stdoutLines.add,
        stderrWrite: stderrLines.add,
        rendezvousDirectory: dir.path,
        appName: 'bridge-test-app',
        requestTimeout: const Duration(seconds: 3),
      );
      final responses = _decodeOutput(stdoutLines);
      expect(responses, hasLength(4));
      expect(stderrLines, isEmpty);
      expect(responses[0]['id'], 1);
      final snapshotBefore = Map<String, Object?>.from(
        ((responses[1]['result']! as Map)['structuredContent']! as Map),
      );
      expect(
        ((snapshotBefore['components']! as List).single as Map)['state'],
        {'count': 0},
      );
      final actResult = Map<String, Object?>.from(
        ((responses[2]['result']! as Map)['structuredContent']! as Map),
      );
      expect(actResult['ok'], isTrue);
      expect((actResult['changes']! as List).single, {
        'ref': 'counter',
        'action': 'increment',
        'source': 'agent',
      });
      final snapshotAfter = Map<String, Object?>.from(
        ((responses[3]['result']! as Map)['structuredContent']! as Map),
      );
      expect(
        ((snapshotAfter['components']! as List).single as Map)['state'],
        {'count': 1},
      );
    });

    test('app-not-running is a clean JSON-RPC error and stdout stays pure', () async {
      final dir = Directory.systemTemp.createTempSync('artisanal-agent-mcp-');
      addTearDown(() {
        try {
          if (dir.existsSync()) dir.deleteSync(recursive: true);
        } catch (_) {}
      });
      final stdoutLines = <String>[];
      await runAgentMcpBridge(
        input: Stream<List<int>>.value(
          utf8.encode(
            '${jsonEncode({'jsonrpc': '2.0', 'id': 1, 'method': 'ping'})}\n'
            '${jsonEncode({'jsonrpc': '2.0', 'id': 2, 'method': 'tools/call', 'params': {'name': 'snapshot', 'arguments': {}}})}\n',
          ),
        ),
        stdoutWrite: stdoutLines.add,
        stderrWrite: (_) {},
        rendezvousDirectory: dir.path,
        requestTimeout: const Duration(seconds: 1),
      );
      final responses = _decodeOutput(stdoutLines);
      expect(responses, hasLength(2));
      expect(responses.first['result'], isEmpty);
      final error = responses.last['error']! as Map;
      expect(error['code'], -32001);
      expect((error['data']! as Map)['code'], 'app-not-running');
    });
  });
}
