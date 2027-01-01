import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:artisanal/tui.dart';
import 'package:test/test.dart';

import '../../example/tui/agent_counter_demo.dart' as example;

final class _StartInterceptor extends ProgramInterceptor {
  final Completer<void> started = Completer<void>();

  @override
  void onStart(void Function(Msg msg) send) {
    if (!started.isCompleted) started.complete();
  }
}

Future<void> _waitUntil(bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 3));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('Timed out waiting for condition');
    }
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

void main() {
  group('example agent counter app', () {
    test('model transitions stay normal TEA messages', () {
      final model = example.AgentCounterModel();
      expect(model.view(), contains('Counter: 0'));
      final (next, cmd) = model.update(const example.IncrementCountMsg(2));
      expect(next, isA<example.AgentCounterModel>());
      expect((next as example.AgentCounterModel).count, 2);
      expect(next.semantics.registry.lookup('counter')!.state['count'], 2);
      expect(cmd, isNotNull);
      final (keyNext, _) = next.update(
        const KeyMsg(Key(KeyType.runes, runes: [0x2B])),
      );
      expect((keyNext as example.AgentCounterModel).count, 3);
      final (textNext, _) = keyNext.update(const PasteTextMsg('11'));
      expect((textNext as example.AgentCounterModel).count, 11);
    });

    test(
      'simulated agent session drives the running app through MCP bridge',
      () async {
        final dir = Directory.systemTemp.createTempSync(
          'artisanal-agent-example-',
        );
        addTearDown(() {
          try {
            if (dir.existsSync()) dir.deleteSync(recursive: true);
          } catch (_) {}
        });
        final model = example.AgentCounterModel();
        final interceptor = _StartInterceptor();
        final program = Program<example.AgentCounterModel>(
          model,
          options: [
            .inline(),
            .noRenderer(),
            .signalHandlers(false),
            .keepStdinOpen(),
            .intercept(interceptor),
            .agent(
              AgentOptions(
                name: 'agent-counter-e2e',
                semantics: model.semantics,
                // Same policy shape as the example main: semantic/built-in
                // actions on the counter are allowed, fallback key/text is denied.
                allow: (context) =>
                    context.componentRef == 'counter' &&
                    (context.kind == AgentRequestKind.semantic ||
                        context.kind == AgentRequestKind.builtin),
                transport: AgentTransportOptions(rendezvousDirectory: dir.path),
              ),
            ),
          ],
          terminal: StringTerminal(),
        );
        final runFuture = program.run();
        await interceptor.started.future.timeout(const Duration(seconds: 3));
        addTearDown(() async {
          if (program.isRunning) program.quit();
          await runFuture.timeout(const Duration(seconds: 2));
        });

        final inputLines = <String>[
          jsonEncode({
            'jsonrpc': '2.0',
            'id': 1,
            'method': 'initialize',
            'params': {'protocolVersion': '2024-11-05'},
          }),
          jsonEncode({'jsonrpc': '2.0', 'id': 2, 'method': 'tools/list'}),
          jsonEncode({
            'jsonrpc': '2.0',
            'id': 3,
            'method': 'tools/call',
            'params': {'name': 'snapshot', 'arguments': {}},
          }),
          jsonEncode({
            'jsonrpc': '2.0',
            'id': 4,
            'method': 'tools/call',
            'params': {
              'name': 'act',
              'arguments': {
                'steps': [
                  {
                    'ref': 'counter',
                    'action': 'increment',
                    'args': {'by': 3},
                  },
                ],
              },
            },
          }),
          jsonEncode({
            'jsonrpc': '2.0',
            'id': 5,
            'method': 'tools/call',
            'params': {
              'name': 'act',
              'arguments': {
                'steps': [
                  {
                    'ref': 'Counter',
                    'action': 'decrement',
                    'args': {'by': 1},
                  },
                ],
              },
            },
          }),
          jsonEncode({
            'jsonrpc': '2.0',
            'id': 6,
            'method': 'tools/call',
            'params': {
              'name': 'act',
              'arguments': {
                'steps': [
                  {
                    'ref': '',
                    'action': 'key',
                    'args': {'key': '+'},
                  },
                ],
              },
            },
          }),
          jsonEncode({
            'jsonrpc': '2.0',
            'id': 7,
            'method': 'tools/call',
            'params': {'name': 'snapshot', 'arguments': {}},
          }),
        ];
        final stdoutLines = <String>[];
        final stderrLines = <String>[];
        await runAgentMcpBridge(
          input: Stream<List<int>>.value(
            utf8.encode('${inputLines.join('\n')}\n'),
          ),
          stdoutWrite: stdoutLines.add,
          stderrWrite: stderrLines.add,
          rendezvousDirectory: dir.path,
          appName: 'agent-counter-e2e',
          requestTimeout: const Duration(seconds: 3),
        );
        expect(stderrLines, isEmpty);
        expect(stdoutLines, hasLength(7));
        for (final line in stdoutLines) {
          expect(line, isNot(contains('\x1b')));
        }
        final responses = [
          for (final line in stdoutLines)
            Map<String, Object?>.from(jsonDecode(line) as Map),
        ];
        expect(responses.map((r) => r['id']).toList(), [1, 2, 3, 4, 5, 6, 7]);
        final tools = (responses[1]['result']! as Map)['tools']! as List;
        expect(tools, hasLength(2));

        Map<String, Object?> toolPayload(int index) =>
            Map<String, Object?>.from(
              ((responses[index]['result']! as Map)['structuredContent']!
                  as Map),
            );

        final snapshotBefore = toolPayload(2);
        expect(
          ((snapshotBefore['components']! as List).single as Map)['state'],
          {'count': 0},
        );

        final incrementResult = toolPayload(3);
        expect(incrementResult['ok'], isTrue);
        expect((incrementResult['changes']! as List).single, {
          'ref': 'counter',
          'action': 'increment',
          'source': 'agent',
        });
        expect(
          ((incrementResult['snapshot']! as Map)['components']! as List).single,
          containsPair('state', {'count': 3}),
        );

        // Resolved by label ('Counter') and dispatched through update/Cmd.
        final decrementResult = toolPayload(4);
        expect(decrementResult['ok'], isTrue);
        expect((decrementResult['changes']! as List).single, {
          'ref': 'counter',
          'action': 'decrement',
          'source': 'agent',
        });
        expect(program.currentModel!.count, 2);
        expect(
          ((decrementResult['snapshot']! as Map)['components']! as List).single,
          containsPair('state', {'count': 2}),
        );

        final refusedResult = toolPayload(5);
        expect(refusedResult['ok'], isFalse);
        expect(refusedResult['error'], contains('refused'));
        expect(responses[5]['result']! as Map, containsPair('isError', true));
        expect(program.currentModel!.count, 2);

        final snapshotAfter = toolPayload(6);
        expect(
          ((snapshotAfter['components']! as List).single as Map)['state'],
          {'count': 2},
        );
        // The Cmd returned by update ran normally for both successful acts.
        await _waitUntil(() => program.currentModel!.commits == 2);

        program.quit();
        await runFuture.timeout(const Duration(seconds: 3));
        // Cleanup removed the rendezvous file.
        final leftover = dir
            .listSync()
            .whereType<File>()
            .where((file) => file.path.endsWith('.json'))
            .toList();
        expect(leftover, isEmpty);
      },
    );
  });
}
