import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:artisanal/agent.dart';
import 'package:artisanal/tui.dart' show Msg;
import 'package:test/test.dart';

final class _TestHost {
  _TestHost({
    AgentAllow? allow,
    Duration actTimeout = const Duration(seconds: 1),
    this.process = true,
  }) {
    semantics = AgentSemantics()..focusedRef = 'counter';
    _sync(0);
    late AgentRuntime created;
    created = AgentRuntime(
      adapter: semantics,
      allow: allow ?? (_) => true,
      name: 'test-app',
      actTimeout: actTimeout,
      enqueueInternal: (Msg msg) {
        if (!process) return;
        scheduleMicrotask(() => created.handleMessage(msg));
      },
      dispatch: (_) {},
      isRunning: () => true,
    );
    runtime = created;
  }

  late final AgentSemantics semantics;
  late final AgentRuntime runtime;
  final bool process;
  int handlerCalls = 0;

  void _sync(int count) {
    final registration = AgentComponentRegistration(
      ref: 'counter',
      kind: 'counter',
      label: 'Counter',
      state: {'count': count},
      actionHandlers: {
        'increment': (_) {
          handlerCalls++;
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

Future<Map<String, Object?>> _request(
  int port,
  Map<String, Object?> request, {
  int maxResponseBytes = 1 << 20,
}) async {
  final line = await _rawExchange(
    port,
    utf8.encode(jsonEncode(request)) + const <int>[0x0A],
    maxResponseBytes: maxResponseBytes,
  );
  return Map<String, Object?>.from(jsonDecode(line) as Map);
}

Future<String> _rawExchange(
  int port,
  List<int> bytes, {
  int maxResponseBytes = 1 << 20,
}) async {
  final socket = await Socket.connect(
    InternetAddress.loopbackIPv4,
    port,
    timeout: const Duration(seconds: 2),
  );
  final completer = Completer<String>();
  final buffer = <int>[];
  StreamSubscription<List<int>>? subscription;
  void finish() {
    if (completer.isCompleted) return;
    subscription?.cancel();
    socket.destroy();
    var end = buffer.length;
    if (end > 0 && buffer[end - 1] == 0x0D) end--;
    completer.complete(utf8.decode(buffer.sublist(0, end)));
  }

  subscription = socket.listen(
    (chunk) {
      for (final byte in chunk) {
        if (byte == 0x0A) {
          finish();
          return;
        }
        buffer.add(byte);
        if (buffer.length > maxResponseBytes) {
          finish();
          return;
        }
      }
    },
    onDone: finish,
    onError: (_) => finish(),
  );
  socket.add(bytes);
  await socket.flush();
  return completer.future.timeout(const Duration(seconds: 3));
}

Future<Directory> _tempRendezvousDir() async {
  final dir = Directory.systemTemp.createTempSync('artisanal-agent-transport-');
  addTearDown(() {
    try {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    } catch (_) {}
  });
  return dir;
}

void main() {
  group('AgentTransportServer', () {
    test('binds loopback, writes private rendezvous, serves, and cleans up', () async {
      final dir = await _tempRendezvousDir();
      final host = _TestHost();
      final server = AgentTransportServer(
        runtime: host.runtime,
        appName: 'test-app',
        transport: AgentTransportOptions(rendezvousDirectory: dir.path),
      );
      await server.start();
      addTearDown(server.stop);

      expect(server.port, greaterThan(0));
      final path = server.rendezvousPath!;
      final file = File(path);
      expect(file.existsSync(), isTrue);
      final rendezvous = AgentRendezvous.fromJson(
        Map<Object?, Object?>.from(jsonDecode(file.readAsStringSync()) as Map),
      );
      expect(rendezvous.protocol, agentProtocolVersion);
      expect(rendezvous.pid, pid);
      expect(rendezvous.port, server.port);
      expect(rendezvous.host, '127.0.0.1');
      expect(rendezvous.name, 'test-app');
      expect(rendezvous.token, isNotEmpty);
      expect(rendezvous.toString(), isNot(contains(rendezvous.token)));
      if (!Platform.isWindows) {
        // Server best-effort chmods the rendezvous file 0600 and directory 0700.
        expect(file.statSync().mode & 0x3F, 0);
        expect(dir.statSync().mode & 0x3F, 0);
      }

      final token = rendezvous.token;
      final ping = await _request(server.port!, {
        'protocol': 1,
        'id': 'p1',
        'token': token,
        'method': 'ping',
      });
      expect(ping['ok'], isTrue);
      expect((ping['result']! as Map)['name'], 'test-app');

      final snapshot = await _request(server.port!, {
        'protocol': 1,
        'id': 's1',
        'token': token,
        'method': 'snapshot',
      });
      expect(snapshot['ok'], isTrue);
      final snapshotResult = Map<String, Object?>.from(
        snapshot['result']! as Map,
      );
      expect(snapshotResult['focusedRef'], 'counter');
      final components = snapshotResult['components']! as List;
      expect((components.single as Map)['state'], {'count': 0});

      final act = await _request(server.port!, {
        'protocol': 1,
        'id': 'a1',
        'token': token,
        'method': 'act',
        'params': {
          'steps': [
            {'ref': 'counter', 'action': 'increment'},
          ],
        },
      });
      expect(act['ok'], isTrue);
      final actResult = Map<String, Object?>.from(act['result']! as Map);
      expect(actResult['ok'], isTrue);
      expect((actResult['snapshot']! as Map)['components'], isA<List>());
      expect(host.handlerCalls, 1);

      await server.stop();
      expect(file.existsSync(), isFalse);
      await expectLater(
        discoverAgentRendezvous(directory: dir.path),
        throwsA(
          isA<AgentTransportException>().having(
            (e) => e.code,
            'code',
            AgentWireErrorCode.appNotRunning,
          ),
        ),
      );
    });

    test('requires and rejects bearer tokens without leaking them', () async {
      final dir = await _tempRendezvousDir();
      final host = _TestHost();
      final server = AgentTransportServer(
        runtime: host.runtime,
        appName: 'test-app',
        transport: AgentTransportOptions(rendezvousDirectory: dir.path),
      );
      await server.start();
      addTearDown(server.stop);

      final missing = await _request(server.port!, {
        'id': 'm1',
        'method': 'ping',
      });
      expect(missing['ok'], isFalse);
      expect((missing['error']! as Map)['code'], 'unauthorized');

      final wrong = await _request(server.port!, {
        'id': 'w1',
        'token': 'wrong-token',
        'method': 'ping',
      });
      expect(wrong['ok'], isFalse);
      expect((wrong['error']! as Map)['code'], 'unauthorized');
      expect(jsonEncode(wrong), isNot(contains('wrong-token')));
      expect(jsonEncode(wrong), isNot(contains(server.rendezvous!.token)));
    });

    test('stale pid rendezvous is rejected', () async {
      final dir = await _tempRendezvousDir();
      final stale = AgentRendezvous(
        protocol: agentProtocolVersion,
        pid: 2147483647,
        port: 1,
        host: '127.0.0.1',
        token: 'stale-token-value',
        name: 'stale-app',
        nonce: 'stale',
        startedAt: DateTime.now().toUtc().toIso8601String(),
      );
      final file = File(
        '${dir.path}${Platform.pathSeparator}agent-stale.json',
      );
      file.writeAsStringSync(jsonEncode(stale.toJson()));
      await expectLater(
        discoverAgentRendezvous(directory: dir.path),
        throwsA(
          isA<AgentTransportException>().having(
            (e) => e.code,
            'code',
            AgentWireErrorCode.appNotRunning,
          ),
        ),
      );
      await expectLater(
        discoverAgentRendezvous(filePath: file.path),
        throwsA(
          isA<AgentTransportException>().having(
            (e) => e.code,
            'code',
            AgentWireErrorCode.appNotRunning,
          ),
        ),
      );
    });

    test('malformed and oversized input never crashes and stays framed', () async {
      final dir = await _tempRendezvousDir();
      final host = _TestHost();
      final server = AgentTransportServer(
        runtime: host.runtime,
        appName: 'test-app',
        transport: AgentTransportOptions(
          rendezvousDirectory: dir.path,
          maxLineBytes: 256,
        ),
      );
      await server.start();
      addTearDown(server.stop);
      final token = server.rendezvous!.token;

      final malformed = Map<String, Object?>.from(
        jsonDecode(
              await _rawExchange(
                server.port!,
                utf8.encode('{not-json\n'),
              ),
            )
            as Map,
      );
      expect(malformed['ok'], isFalse);
      expect(
        (malformed['error']! as Map)['code'],
        AgentWireErrorCode.invalidRequest,
      );

      final badUtf8 = Map<String, Object?>.from(
        jsonDecode(
              await _rawExchange(server.port!, const <int>[0xff, 0xfe, 0x0A]),
            )
            as Map,
      );
      expect(badUtf8['ok'], isFalse);
      expect(
        (badUtf8['error']! as Map)['code'],
        AgentWireErrorCode.invalidRequest,
      );

      final huge = '{"x":"${'a' * 400}"}\n';
      final tooLong = Map<String, Object?>.from(
        jsonDecode(
              await _rawExchange(server.port!, utf8.encode(huge)),
            )
            as Map,
      );
      expect(tooLong['ok'], isFalse);
      expect(
        (tooLong['error']! as Map)['code'],
        AgentWireErrorCode.lineTooLong,
      );

      final wrongProtocol = await _request(server.port!, {
        'protocol': 99,
        'id': 'v1',
        'token': token,
        'method': 'ping',
      });
      expect(
        (wrongProtocol['error']! as Map)['code'],
        AgentWireErrorCode.unsupportedProtocol,
      );

      final unknownMethod = await _request(server.port!, {
        'id': 'u1',
        'token': token,
        'method': 'nope',
      });
      expect(
        (unknownMethod['error']! as Map)['code'],
        AgentWireErrorCode.methodNotFound,
      );

      final badAct = await _request(server.port!, {
        'id': 'b1',
        'token': token,
        'method': 'act',
        'params': {
          'steps': [
            {'ref': 'counter'},
          ],
        },
      });
      expect(
        (badAct['error']! as Map)['code'],
        AgentWireErrorCode.invalidParams,
      );
      expect((badAct['error']! as Map)['message'], contains('#/steps/0/action'));

      final ping = await _request(server.port!, {
        'id': 'ok1',
        'token': token,
        'method': 'ping',
      });
      expect(ping['ok'], isTrue);
    });

    test('act timeout reports unknown outcome and never replays', () async {
      final dir = await _tempRendezvousDir();
      final host = _TestHost(
        process: false,
        actTimeout: const Duration(milliseconds: 60),
      );
      final server = AgentTransportServer(
        runtime: host.runtime,
        appName: 'test-app',
        transport: AgentTransportOptions(rendezvousDirectory: dir.path),
      );
      await server.start();
      addTearDown(server.stop);
      final token = server.rendezvous!.token;

      final response = await _request(server.port!, {
        'id': 't1',
        'token': token,
        'method': 'act',
        'params': {
          'steps': [
            {'ref': 'counter', 'action': 'increment'},
          ],
        },
      });
      expect(response['ok'], isFalse);
      final error = response['error']! as Map;
      expect(error['code'], AgentWireErrorCode.unknownOutcome);
      expect(error['message'], contains('unknown'));
      expect(host.handlerCalls, 0);
      // Give any accidental retry a chance to surface before asserting.
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(host.handlerCalls, 0);
    });
  });
}
