import 'dart:async';
import 'dart:convert';

import 'package:artisanal/tui.dart';
import 'package:test/test.dart';

import '../../example/tui/agent_chat_demo.dart' as example;

const Duration _streamInterval = example.AgentChatSession.defaultStreamInterval;

KeyMsg _charKey(String char) {
  if (char == ' ') return const KeyMsg(Key(KeyType.space));
  return KeyMsg(Key(KeyType.runes, runes: char.runes.toList()));
}

KeyMsg _enterKey() => const KeyMsg(Key(KeyType.enter));

KeyMsg _escapeKey() => const KeyMsg(Key(KeyType.escape));

KeyMsg _ctrlCKey() =>
    const KeyMsg(Key(KeyType.runes, runes: <int>[0x63], ctrl: true));

final class _StartInterceptor extends ProgramInterceptor {
  final Completer<void> started = Completer<void>();

  @override
  void onStart(void Function(Msg msg) send) {
    if (!started.isCompleted) started.complete();
  }
}

/// Drives [example.AgentChatDemoModel] with a real [AgentRuntime] but no
/// terminal loop: returned Cmds execute immediately and dispatched messages are
/// drained FIFO into the model.
final class _HeadlessChat {
  _HeadlessChat({example.AgentChatSession? session})
    : model = example.AgentChatDemoModel(session: session) {
    final queue = <Msg>[];
    _queue = queue;
    late final AgentRuntime created;
    created = AgentRuntime(
      adapter: model.semantics,
      allow: model.policy.allow,
      name: 'agent-chat-test',
      actTimeout: const Duration(seconds: 1),
      enqueueInternal: (msg) {
        scheduleMicrotask(() => created.handleMessage(msg));
      },
      dispatch: queue.add,
      isRunning: () => true,
    );
    runtime = created;
    model.semantics.bindDispatch(queue.add);
    model.attachRuntime(runtime);
  }

  final example.AgentChatDemoModel model;
  late final AgentRuntime runtime;
  late final List<Msg> _queue;
  int _frame = 0;

  example.AgentChatSession get session => model.session;

  List<Msg> get pendingMessages => List<Msg>.unmodifiable(_queue);

  Future<void> send(Msg msg) async {
    final (_, cmd) = model.update(msg);
    if (cmd != null) {
      final result = await cmd.execute();
      if (result != null) _queue.add(result);
    }
    await drain();
  }

  Future<void> type(String text) async {
    for (final rune in text.runes) {
      await send(_charKey(String.fromCharCode(rune)));
    }
  }

  Future<void> tick([Duration delta = _streamInterval]) async {
    _frame++;
    await send(
      FrameTickMsg(
        time: DateTime.utc(2026, 1, 1),
        frameNumber: _frame,
        delta: delta,
      ),
    );
  }

  Future<void> tickUntil(
    bool Function() condition, {
    int maxTicks = 200,
  }) async {
    var ticks = 0;
    while (!condition()) {
      if (ticks++ >= maxTicks) {
        fail('Condition not met after $maxTicks ticks');
      }
      await tick();
    }
  }

  Future<void> drain() async {
    var guard = 0;
    while (_queue.isNotEmpty) {
      if (guard++ > 1000) fail('Message queue did not settle');
      final msg = _queue.removeAt(0);
      final (_, cmd) = model.update(msg);
      if (cmd != null) {
        final result = await cmd.execute();
        if (result != null) _queue.add(result);
      }
    }
  }
}

example.AgentChatSession _pendingWriteSession() {
  final session = example.AgentChatSession();
  session.handlePaste('write notes.md');
  session.handleKey(_enterKey());
  var ticks = 0;
  while (session.pendingApproval == null) {
    if (ticks++ > 100) fail('Pending approval not reached');
    expect(session.advance(_streamInterval), isEmpty);
  }
  return session;
}

void main() {
  group('agent chat headless session', () {
    test('input line editing reuses TextEditingBehavior and enter submits', () {
      final session = example.AgentChatSession();
      expect(session.entries.single.kind, example.ChatEntryKind.system);
      for (final char in 'helo'.split('')) {
        expect(session.handleKey(_charKey(char)), isEmpty);
      }
      expect(session.inputText, 'helo');

      session.handleKey(const KeyMsg(Key(KeyType.left)));
      session.handleKey(_charKey('l'));
      expect(session.inputText, 'hello');

      session.handleKey(const KeyMsg(Key(KeyType.right)));
      session.handleKey(const KeyMsg(Key(KeyType.backspace)));
      expect(session.inputText, 'hell');
      session.handleKey(_charKey('o'));
      expect(session.inputText, 'hello');

      expect(session.handlePaste(' world'), isEmpty);
      expect(session.inputText, 'hello world');

      expect(session.handleKey(_enterKey()), isEmpty);
      expect(session.inputText, isEmpty);
      expect(session.entries.last.kind, example.ChatEntryKind.user);
      expect(session.entries.last.text, 'hello world');
      expect(session.isTurnActive, isTrue);

      expect(session.handleKey(_ctrlCKey()), <Matcher>[
        isA<example.ChatQuitEffect>(),
      ]);
    });

    test('tick-driven streaming is deterministic and interval-gated', () {
      final a = example.AgentChatSession();
      final b = example.AgentChatSession();
      for (final session in <example.AgentChatSession>[a, b]) {
        session.handlePaste('hello');
        session.handleKey(_enterKey());
      }
      expect(a.isTurnActive, isTrue);
      expect(
        a.entries.where((e) => e.kind == example.ChatEntryKind.assistant),
        isEmpty,
      );

      a.advance(const Duration(milliseconds: 39));
      expect(
        a.entries.where((e) => e.kind == example.ChatEntryKind.assistant),
        isEmpty,
      );
      b.advance(const Duration(milliseconds: 39));

      a.advance(const Duration(milliseconds: 1));
      b.advance(const Duration(milliseconds: 1));
      expect(a.entries.last.kind, example.ChatEntryKind.assistant);
      expect(a.entries.last.text, 'Hello! ');
      expect(
        a.entries.map((e) => e.toJson()).toList(),
        b.entries.map((e) => e.toJson()).toList(),
      );

      var guard = 0;
      while (a.isTurnActive) {
        if (guard++ > 100) fail('Stream did not finish');
        a.advance(_streamInterval);
        b.advance(_streamInterval);
        expect(
          a.entries.map((e) => e.toJson()).toList(),
          b.entries.map((e) => e.toJson()).toList(),
        );
      }
      expect(a.isTurnActive, isFalse);
      expect(
        a.entries.last.text,
        'Hello! Ask me to read hello.txt, list files, or write notes.md.',
      );

      // One large delta consumes multiple scripted steps deterministically.
      final c = example.AgentChatSession();
      c.handlePaste('hello');
      c.handleKey(_enterKey());
      c.advance(_streamInterval * 2);
      expect(c.entries.last.text, 'Hello! Ask ');
    });

    test('FrameTickMsg advances streaming through the model wrapper', () {
      final model = example.AgentChatDemoModel();
      for (final char in 'hello'.split('')) {
        model.update(_charKey(char));
      }
      model.update(_enterKey());

      final (_, firstCmd) = model.update(
        FrameTickMsg(
          time: DateTime.utc(2026, 1, 1),
          frameNumber: 1,
          delta: const Duration(milliseconds: 39),
        ),
      );
      expect(firstCmd, isNull);
      expect(
        model.session.entries.where(
          (e) => e.kind == example.ChatEntryKind.assistant,
        ),
        isEmpty,
      );

      final (_, secondCmd) = model.update(
        FrameTickMsg(
          time: DateTime.utc(2026, 1, 1),
          frameNumber: 2,
          delta: const Duration(milliseconds: 1),
        ),
      );
      expect(secondCmd, isNull);
      expect(model.session.entries.last.text, 'Hello! ');
    });

    test('approval keys: y/enter approve and n/esc deny', () {
      for (final key in <KeyMsg>[_charKey('y'), _enterKey()]) {
        final session = _pendingWriteSession();
        final pending = session.pendingApproval!;
        expect(pending.toolName, 'write_file');
        expect(pending.risk, example.ToolRisk.destructive);
        expect(pending.args, <String, Object?>{
          'path': 'notes.md',
          'content': 'Notes from the agent chat demo\n',
        });

        // Input editing is frozen while approval is pending.
        expect(session.handleKey(_charKey('x')), isEmpty);
        expect(session.inputText, isEmpty);

        final effects = session.handleKey(key);
        expect(session.pendingApproval, isNull);
        expect(effects, hasLength(1));
        final effect = effects.single as example.ChatToolExecutionEffect;
        expect(effect.approved, isTrue);
        expect(effect.callId, pending.callId);
        expect(effect.toolName, 'write_file');
        expect(session.policy.isApproved(pending.callId), isTrue);

        session.handleKey(_charKey('a'));
        expect(session.inputText, 'a');
      }

      for (final key in <KeyMsg>[_charKey('n'), _escapeKey()]) {
        final session = _pendingWriteSession();
        final pending = session.pendingApproval!;
        final effects = session.handleKey(key);
        expect(effects, isEmpty);
        expect(session.pendingApproval, isNull);
        expect(session.policy.isApproved(pending.callId), isFalse);

        final result = session.entries.last;
        expect(result.kind, example.ChatEntryKind.toolResult);
        expect(result.toolStatus, example.ToolCallStatus.denied);
        expect(result.text, contains('not executed'));
        expect(session.isTurnActive, isTrue);

        var guard = 0;
        while (session.isTurnActive) {
          if (guard++ > 100) fail('Deny follow-up did not finish');
          session.advance(_streamInterval);
        }
        expect(session.entries.last.text, contains('Understood'));
      }
    });
  });

  group('agent chat policy and runtime', () {
    test('ChatToolPolicy gates destructive tools and binds approvals', () {
      final policy = example.ChatToolPolicy(autoAllowReadOnly: true);
      bool allow(String ref, Map<String, Object?> args) => policy.allow(
        AgentPolicyContext(
          kind: AgentRequestKind.semantic,
          action: 'execute',
          componentRef: ref,
          componentKind: 'tool',
          args: args,
        ),
      );

      expect(
        allow('tool.read_file', const <String, Object?>{
          'callId': 'r',
          'path': 'hello.txt',
        }),
        isTrue,
      );
      expect(
        allow('tool.list_files', const <String, Object?>{'callId': 'l'}),
        isTrue,
      );
      expect(
        allow('tool.write_file', const <String, Object?>{
          'callId': 'w',
          'path': 'notes.md',
          'content': 'x',
        }),
        isFalse,
      );

      policy.grantApproval(
        callId: 'w',
        toolName: 'write_file',
        args: const <String, Object?>{'path': 'notes.md', 'content': 'x'},
      );
      expect(
        allow('tool.write_file', const <String, Object?>{
          'callId': 'w',
          'path': 'notes.md',
          'content': 'x',
        }),
        isTrue,
      );
      // Different call id or tampered args never unlock the destructive tool.
      expect(
        allow('tool.write_file', const <String, Object?>{
          'callId': 'w',
          'path': 'other.md',
          'content': 'x',
        }),
        isFalse,
      );
      expect(
        allow('tool.write_file', const <String, Object?>{
          'callId': 'w2',
          'path': 'notes.md',
          'content': 'x',
        }),
        isFalse,
      );

      policy.revokeApproval('w');
      expect(
        allow('tool.write_file', const <String, Object?>{
          'callId': 'w',
          'path': 'notes.md',
          'content': 'x',
        }),
        isFalse,
      );

      final strict = example.ChatToolPolicy(autoAllowReadOnly: false);
      bool strictAllow(String ref, Map<String, Object?> args) => strict.allow(
        AgentPolicyContext(
          kind: AgentRequestKind.semantic,
          action: 'execute',
          componentRef: ref,
          componentKind: 'tool',
          args: args,
        ),
      );
      expect(
        strictAllow('tool.read_file', const <String, Object?>{
          'callId': 'r',
          'path': 'hello.txt',
        }),
        isFalse,
      );
      strict.grantApproval(
        callId: 'r',
        toolName: 'read_file',
        args: const <String, Object?>{'path': 'hello.txt'},
      );
      expect(
        strictAllow('tool.read_file', const <String, Object?>{
          'callId': 'r',
          'path': 'hello.txt',
        }),
        isTrue,
      );

      expect(
        policy.allow(
          const AgentPolicyContext(
            kind: AgentRequestKind.keyFallback,
            action: 'key',
          ),
        ),
        isFalse,
      );
    });

    test('scripted read flow auto-allows read_file, records result, and streams final answer', () async {
      final chat = _HeadlessChat();
      await chat.type('read hello.txt');
      await chat.send(_enterKey());
      expect(chat.session.inputText, isEmpty);

      var sawPending = false;
      var ticks = 0;
      while (!chat.session.entries.any(
        (e) => e.kind == example.ChatEntryKind.toolResult,
      )) {
        if (chat.session.pendingApproval != null) sawPending = true;
        if (ticks++ >= 100) fail('Read tool did not complete');
        await chat.tick();
      }
      expect(sawPending, isFalse);

      final call = chat.session.entries.firstWhere(
        (e) => e.kind == example.ChatEntryKind.toolCall,
      );
      expect(call.toolName, 'read_file');
      expect(call.risk, example.ToolRisk.readOnly);
      expect(call.toolStatus, example.ToolCallStatus.succeeded);

      final result = chat.session.entries.firstWhere(
        (e) => e.kind == example.ChatEntryKind.toolResult,
      );
      expect(result.toolStatus, example.ToolCallStatus.succeeded);
      expect(result.text, 'Hello from the in-memory demo filesystem!');

      await chat.tickUntil(() => !chat.session.isTurnActive);
      final assistantTexts = chat.session.entries
          .where((e) => e.kind == example.ChatEntryKind.assistant)
          .map((e) => e.text)
          .toList();
      expect(assistantTexts, <String>[
        'Let me read hello.txt for you.',
        'The file says: Hello from the in-memory demo filesystem!',
      ]);
      expect(
        [for (final entry in chat.session.entries) entry.kind],
        <example.ChatEntryKind>[
          example.ChatEntryKind.system,
          example.ChatEntryKind.user,
          example.ChatEntryKind.assistant,
          example.ChatEntryKind.toolCall,
          example.ChatEntryKind.toolResult,
          example.ChatEntryKind.assistant,
        ],
      );

      final snapshot = await chat.runtime.snapshot();
      final chatComponent = snapshot.components.firstWhere(
        (c) => c.ref == 'chat',
      );
      final transcript = chatComponent.state['transcript']! as List;
      expect(transcript, hasLength(chat.session.entries.length));
      expect(chatComponent.state['pendingApproval'], isNull);
      expect(
        (chatComponent.state['files']! as Map)['hello.txt'],
        'Hello from the in-memory demo filesystem!',
      );
      expect(snapshot.focusedRef, 'chat');
      expect(
        snapshot.components.map((c) => c.ref),
        containsAll(<String>[
          'tool.read_file',
          'tool.list_files',
          'tool.write_file',
        ]),
      );
    });

    test(
      'read-only tool is auto-allowed through the runtime allow() policy',
      () async {
        final chat = _HeadlessChat();
        final result = await chat.runtime.act(
          AgentActRequest(
            steps: <AgentStep>[
              AgentStep(
                ref: 'tool.read_file',
                action: 'execute',
                args: const <String, Object?>{
                  'callId': 'direct-read',
                  'tool': 'read_file',
                  'path': 'hello.txt',
                },
              ),
            ],
          ),
        );
        expect(result.ok, isTrue);
        expect(result.changes.single.ref, 'tool.read_file');
        final dispatched = chat.pendingMessages
            .whereType<example.ChatToolResultMsg>()
            .toList();
        expect(dispatched, hasLength(1));
        expect(dispatched.single.ok, isTrue);
        expect(
          dispatched.single.output,
          'Hello from the in-memory demo filesystem!',
        );
        await chat.drain();
      },
    );

    test('write flow requires approval, executes through runtime after approval, and finishes', () async {
      final chat = _HeadlessChat();
      await chat.type('write notes.md');
      await chat.send(_enterKey());
      await chat.tickUntil(() => chat.session.pendingApproval != null);

      const writeContent = 'Notes from the agent chat demo\n';
      final pending = chat.session.pendingApproval!;
      expect(pending.toolName, 'write_file');
      expect(pending.risk, example.ToolRisk.destructive);
      expect(pending.args, <String, Object?>{
        'path': 'notes.md',
        'content': writeContent,
      });
      expect(
        chat.session.fileSystem.contains('notes.md'),
        isFalse,
        reason: 'write must not run before approval',
      );

      final pendingSnapshot = await chat.runtime.snapshot();
      expect(
        () => jsonEncode(pendingSnapshot.toJson()),
        returnsNormally,
        reason: 'snapshot state must encode through agent DTO schemas',
      );
      final pendingChat = pendingSnapshot.components.firstWhere(
        (c) => c.ref == 'chat',
      );
      final pendingState = Map<String, Object?>.from(
        pendingChat.state['pendingApproval']! as Map,
      );
      expect(pendingState['tool'], 'write_file');
      expect(pendingState['risk'], 'destructive');
      expect((pendingState['args']! as Map)['path'], 'notes.md');
      final pendingTranscript = pendingChat.state['transcript']! as List;
      expect(
        pendingTranscript.any((entry) => (entry as Map)['kind'] == 'toolCall'),
        isTrue,
      );
      expect(
        (pendingChat.state['files']! as Map).containsKey('notes.md'),
        isFalse,
      );

      // Enter approves the pending call.
      await chat.send(_enterKey());
      expect(chat.session.pendingApproval, isNull);
      expect(chat.session.fileSystem.contains('notes.md'), isTrue);
      expect(chat.session.fileSystem.read('notes.md'), writeContent);
      expect(
        chat.session.policy.isApproved(pending.callId),
        isFalse,
        reason: 'approval grants are single-use',
      );

      final toolResult = chat.session.entries.lastWhere(
        (e) => e.kind == example.ChatEntryKind.toolResult,
      );
      expect(toolResult.toolStatus, example.ToolCallStatus.succeeded);
      expect(toolResult.text, 'Wrote notes.md (${writeContent.length} chars)');

      await chat.tickUntil(() => !chat.session.isTurnActive);
      final assistantTexts = chat.session.entries
          .where((e) => e.kind == example.ChatEntryKind.assistant)
          .map((e) => e.text)
          .toList();
      expect(assistantTexts.last, contains('Wrote notes.md'));
      expect(assistantTexts.last, contains(toolResult.text));

      final finalSnapshot = await chat.runtime.snapshot();
      final finalChat = finalSnapshot.components.firstWhere(
        (c) => c.ref == 'chat',
      );
      expect(finalChat.state['pendingApproval'], isNull);
      expect((finalChat.state['files']! as Map)['notes.md'], writeContent);
      final finalKinds = [
        for (final entry in finalChat.state['transcript']! as List)
          (entry as Map)['kind'],
      ];
      expect(
        finalKinds,
        containsAllInOrder(<String>[
          'system',
          'user',
          'assistant',
          'toolCall',
          'toolResult',
          'assistant',
        ]),
      );
    });

    test(
      'deny path records denial and streams assistant acknowledgement',
      () async {
        final chat = _HeadlessChat();
        await chat.type('write notes.md');
        await chat.send(_enterKey());
        await chat.tickUntil(() => chat.session.pendingApproval != null);

        await chat.send(_charKey('n'));
        expect(chat.session.pendingApproval, isNull);
        expect(chat.session.fileSystem.contains('notes.md'), isFalse);

        final result = chat.session.entries.lastWhere(
          (e) => e.kind == example.ChatEntryKind.toolResult,
        );
        expect(result.toolStatus, example.ToolCallStatus.denied);
        expect(result.text, contains('not executed'));

        await chat.tickUntil(() => !chat.session.isTurnActive);
        final assistantTexts = chat.session.entries
            .where((e) => e.kind == example.ChatEntryKind.assistant)
            .map((e) => e.text)
            .toList();
        expect(assistantTexts.last, 'Understood — I will not write notes.md.');

        final snapshot = await chat.runtime.snapshot();
        final chatComponent = snapshot.components.firstWhere(
          (c) => c.ref == 'chat',
        );
        expect(chatComponent.state['pendingApproval'], isNull);
        expect(
          (chatComponent.state['files']! as Map).containsKey('notes.md'),
          isFalse,
        );
      },
    );

    test(
      'destructive write without approval is refused and never executes',
      () async {
        final chat = _HeadlessChat();
        final result = await chat.runtime.act(
          AgentActRequest(
            steps: <AgentStep>[
              AgentStep(
                ref: 'tool.write_file',
                action: 'execute',
                args: const <String, Object?>{
                  'callId': 'unapproved-write',
                  'tool': 'write_file',
                  'path': 'blocked.txt',
                  'content': 'should not be written',
                },
              ),
            ],
          ),
        );
        expect(result.ok, isFalse);
        expect(result.error, contains('refused'));
        expect(chat.session.fileSystem.contains('blocked.txt'), isFalse);
        expect(
          chat.session.entries.where(
            (e) => e.kind == example.ChatEntryKind.toolResult,
          ),
          isEmpty,
        );

        // A stale approval for different args or a different call id stays locked.
        chat.session.policy.grantApproval(
          callId: 'approved-write',
          toolName: 'write_file',
          args: const <String, Object?>{
            'path': 'notes.md',
            'content': 'Notes from the agent chat demo\n',
          },
        );
        final mismatch = await chat.runtime.act(
          AgentActRequest(
            steps: <AgentStep>[
              AgentStep(
                ref: 'tool.write_file',
                action: 'execute',
                args: const <String, Object?>{
                  'callId': 'approved-write',
                  'tool': 'write_file',
                  'path': 'blocked.txt',
                  'content': 'tampered',
                },
              ),
            ],
          ),
        );
        expect(mismatch.ok, isFalse);
        expect(chat.session.fileSystem.contains('blocked.txt'), isFalse);
        chat.session.policy.revokeApproval('approved-write');
      },
    );
  });

  group('agent chat view and Program host', () {
    test(
      'render smoke shows transcript, approval prompt, and final result',
      () async {
        final chat = _HeadlessChat();
        await chat.type('write notes.md');
        await chat.send(_enterKey());
        await chat.tickUntil(() => chat.session.pendingApproval != null);

        final pendingView = chat.model.view();
        expect(pendingView, contains('Artisanal Agent Chat'));
        expect(pendingView, contains('you> write notes.md'));
        expect(pendingView, contains('Approval required: write_file'));
        expect(pendingView, contains('destructive'));
        expect(pendingView, contains('path=notes.md'));
        expect(pendingView, contains('y or enter'));
        expect(pendingView, contains('n or esc'));

        final pendingScreen = await _render(pendingView);
        expect(pendingScreen, contains('Artisanal Agent Chat'));
        expect(pendingScreen, contains('write_file'));

        await chat.send(_charKey('y'));
        await chat.tickUntil(() => !chat.session.isTurnActive);
        final finalView = chat.model.view();
        expect(finalView, contains('tool-result>'));
        expect(finalView, contains('Wrote notes.md'));
        expect(finalView, contains('ctrl+c quit'));

        final finalScreen = await _render(finalView);
        expect(finalScreen, contains('tool-result>'));
      },
    );

    test(
      'ProgramOptions.agent host composes the demo model and runtime',
      () async {
        final model = example.AgentChatDemoModel();
        final interceptor = _StartInterceptor();
        final program = Program<example.AgentChatDemoModel>(
          model,
          legacyOptions: ProgramOptions(
            altScreen: false,
            disableRenderer: true,
            frameTick: false,
            signalHandlers: false,
            shutdownSharedStdinOnExit: false,
            interceptor: interceptor,
            agent: AgentOptions(
              name: 'agent-chat-program-test',
              semantics: model.semantics,
              allow: model.policy.allow,
              transport: const AgentTransportOptions(enabled: false),
            ),
          ),
          terminal: StringTerminal(),
        );
        model.attachRuntime(program.agentRuntime!);
        final runFuture = program.run();
        await interceptor.started.future.timeout(const Duration(seconds: 2));
        addTearDown(() async {
          if (program.isRunning) program.quit();
          await runFuture.timeout(const Duration(seconds: 2));
        });

        for (final char in 'read hello.txt'.split('')) {
          program.send(_charKey(char));
        }
        program.send(_enterKey());
        var frame = 0;
        final deadline = DateTime.now().add(const Duration(seconds: 3));
        while (!model.session.entries.any(
              (e) => e.kind == example.ChatEntryKind.toolResult,
            ) ||
            model.session.isTurnActive) {
          if (DateTime.now().isAfter(deadline)) {
            fail('Program chat flow timed out');
          }
          program.send(
            FrameTickMsg(
              time: DateTime.utc(2026, 1, 1),
              frameNumber: ++frame,
              delta: _streamInterval,
            ),
          );
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }

        expect(
          model.session.entries
              .where((e) => e.kind == example.ChatEntryKind.toolResult)
              .single
              .text,
          contains('Hello from the in-memory demo filesystem!'),
        );
        expect(
          model.session.entries.last.kind,
          example.ChatEntryKind.assistant,
        );
        expect(
          model.session.entries.last.text,
          contains('Hello from the in-memory demo filesystem!'),
        );

        final snapshot = await program.agentRuntime!.snapshot();
        final chat = snapshot.components.firstWhere((c) => c.ref == 'chat');
        expect(chat.state['transcript']! as List, isNotEmpty);
        expect(chat.state['pendingApproval'], isNull);

        program.quit();
        await runFuture.timeout(const Duration(seconds: 2));
      },
    );
  });
}

Future<String> _render(Object view) async {
  final terminal = StringTerminal(terminalWidth: 100, terminalHeight: 40);
  final renderer = UltravioletTuiRenderer(
    terminal: terminal,
    options: const TuiRendererOptions(altScreen: false),
  );
  renderer.render(view);
  await renderer.flush();
  final screen = renderer.screenBuffer!;
  final lines = <String>[];
  for (var y = 0; y < screen.height(); y++) {
    final line = StringBuffer();
    for (var x = 0; x < screen.width(); x++) {
      line.write(screen.cellAt(x, y)?.content ?? ' ');
    }
    lines.add(line.toString());
  }
  renderer.dispose();
  return lines.join('\n');
}
