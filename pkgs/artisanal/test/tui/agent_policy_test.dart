import 'dart:async';
import 'dart:convert';

import 'package:artisanal/agent.dart';
import 'package:artisanal/tui.dart' show KeyMsg, KeyType, Msg, PasteTextMsg;
import 'package:test/test.dart';

AgentRuntime _runtime(
  AgentSemantics semantics, {
  AgentAllow? allow,
  Duration actTimeout = const Duration(seconds: 1),
  void Function(Msg msg)? dispatch,
}) {
  late AgentRuntime runtime;
  runtime = AgentRuntime(
    adapter: semantics,
    allow: allow,
    name: 'policy-test',
    actTimeout: actTimeout,
    enqueueInternal: (msg) {
      scheduleMicrotask(() => runtime.handleMessage(msg));
    },
    dispatch: dispatch ?? (_) {},
    isRunning: () => true,
  );
  return runtime;
}

AgentComponentRegistration _component(
  String ref, {
  String kind = 'component',
  String? label,
  Map<String, Object?> state = const <String, Object?>{},
  List<String> actions = const <String>[],
  Map<String, AgentActionHandler> handlers =
      const <String, AgentActionHandler>{},
  bool secret = false,
}) => AgentComponentRegistration(
  ref: ref,
  kind: kind,
  label: label ?? ref,
  state: state,
  actions: actions,
  actionHandlers: handlers,
  secret: secret,
);

void main() {
  group('policy and semantics', () {
    test('action handlers are exposed as actions and survive copyWith', () {
      final registration = _component(
        'counter',
        actions: ['increment'],
        handlers: {
          'decrement': (_) => const AgentChange(ref: 'counter', action: 'decrement'),
        },
      );
      expect(registration.actions, ['increment', 'decrement']);
      final copy = registration.copyWith(state: {'count': 3});
      expect(copy.actions, ['increment', 'decrement']);
      expect(copy.actionHandlers.keys, ['decrement']);
    });

    test('act is denied by default and handler is never invoked', () async {
      final semantics = AgentSemantics()..focusedRef = 'counter';
      var calls = 0;
      semantics.register(
        _component(
          'counter',
          state: {'count': 0},
          handlers: {
            'increment': (_) {
              calls++;
              return const AgentChange(ref: 'counter', action: 'increment');
            },
          },
        ),
      );
      final runtime = _runtime(semantics);
      final result = await runtime.act(
        AgentActRequest(
          steps: [
            AgentStep(ref: 'counter', action: 'increment'),
          ],
        ),
      );
      expect(result.ok, isFalse);
      expect(result.error, contains('refused'));
      expect(result.changes, isEmpty);
      expect(calls, 0);
      expect(result.snapshot.revision, 1);
      expect(result.snapshot.components.single.state['count'], 0);
    });

    test(
      'allow callback runs pre-dispatch with redacted context and no secret leak',
      () async {
        final semantics = AgentSemantics()..focusedRef = 'vault';
        var handlerCalls = 0;
        final contexts = <AgentPolicyContext>[];
        var handlerSawAllowed = false;
        semantics.register(
          _component(
            'vault',
            kind: 'form',
            label: 'Vault Label',
            state: {'token': 's3cret-value', 'nested': {'pin': '1234'}},
            secret: true,
            handlers: {
              'submit': (args) {
                handlerCalls++;
                handlerSawAllowed = contexts.isNotEmpty;
                return const AgentChange(ref: 'vault', action: 'submit');
              },
            },
          ),
        );
        final runtime = _runtime(
          semantics,
          allow: (context) {
            expect(handlerCalls, 0, reason: 'policy must run before dispatch');
            contexts.add(context);
            return true;
          },
        );
        final result = await runtime.act(
          AgentActRequest(
            steps: [
              AgentStep(
                ref: 'vault',
                action: 'submit',
                args: {'field': 'code'},
              ),
            ],
          ),
        );
        expect(result.ok, isTrue);
        expect(result.changes.single.toJson(), {
          'ref': 'vault',
          'action': 'submit',
          'source': 'agent',
        });
        expect(handlerCalls, 1);
        expect(handlerSawAllowed, isTrue);
        final context = contexts.single;
        expect(context.kind, AgentRequestKind.semantic);
        expect(context.action, 'submit');
        expect(context.componentRef, 'vault');
        expect(context.componentKind, 'form');
        expect(context.focusedRef, 'vault');
        expect(context.args, {'field': 'code'});
        final rendered = '${context.toString()} ${jsonEncode(result.toJson())}';
        for (final secret in <String>[
          's3cret-value',
          '1234',
          'Vault Label',
        ]) {
          expect(rendered, isNot(contains(secret)), reason: secret);
        }
      },
    );

    test('refusal stops a batch, keeping completed changes and fresh snapshot', () async {
      final semantics = AgentSemantics()..focusedRef = 'counter';
      final invoked = <String>[];
      void syncCount(int count) {
        final registration = _component(
          'counter',
          state: {'count': count},
          handlers: {
            'increment': (_) {
              invoked.add('increment');
              syncCount(count + 1);
              return const AgentChange(ref: 'counter', action: 'increment');
            },
            'decrement': (_) {
              invoked.add('decrement');
              return const AgentChange(ref: 'counter', action: 'decrement');
            },
            'reset': (_) {
              invoked.add('reset');
              return const AgentChange(ref: 'counter', action: 'reset');
            },
          },
        );
        if (semantics.registry.lookup('counter') == null) {
          semantics.registry.register(registration);
        } else {
          semantics.registry.update(registration);
        }
      }

      syncCount(0);
      final runtime = _runtime(
        semantics,
        allow: (context) => context.action != 'decrement',
      );
      final result = await runtime.act(
        AgentActRequest(
          steps: [
            AgentStep(ref: 'counter', action: 'increment'),
            AgentStep(ref: 'counter', action: 'decrement'),
            AgentStep(ref: 'counter', action: 'reset'),
          ],
        ),
      );
      expect(result.ok, isFalse);
      expect(result.error, contains('refused'));
      expect(result.error, contains('decrement'));
      expect(result.changes, hasLength(1));
      expect(result.changes.single.action, 'increment');
      expect(result.changes.single.source, 'agent');
      expect(invoked, ['increment']);
      expect(result.snapshot.components.single.state['count'], 1);
      expect(result.snapshot.revision, greaterThan(1));
    });

    test('throwing allow callback is a denial without leaking its message', () async {
      final semantics = AgentSemantics()..focusedRef = 'counter';
      var called = 0;
      semantics.register(
        _component(
          'counter',
          handlers: {
            'go': (_) {
              called++;
              return const AgentChange(ref: 'counter', action: 'go');
            },
          },
        ),
      );
      final runtime = _runtime(
        semantics,
        allow: (_) => throw StateError('policy-secret-value'),
      );
      final result = await runtime.act(
        AgentActRequest(steps: [AgentStep(ref: 'counter', action: 'go')]),
      );
      expect(result.ok, isFalse);
      expect(result.error, contains('refused'));
      expect(result.error, isNot(contains('policy-secret-value')));
      expect(called, 0);
    });

    test('snapshot read does not call policy or mutate state', () async {
      final semantics = AgentSemantics()..focusedRef = 'counter';
      semantics.register(
        _component(
          'counter',
          state: {'count': 7},
          handlers: {'go': (_) => null},
        ),
      );
      var allowCalls = 0;
      final runtime = _runtime(
        semantics,
        allow: (_) {
          allowCalls++;
          return false;
        },
      );
      final before = semantics.registry.revision;
      final snapshot = await runtime.snapshot();
      expect(snapshot.revision, before);
      expect(snapshot.focusedRef, 'counter');
      expect(snapshot.components.single.state['count'], 7);
      expect(semantics.registry.revision, before);
      expect(allowCalls, 0);
    });

    test('handler exceptions fail safely without leaking exception text', () async {
      final semantics = AgentSemantics()..focusedRef = 'counter';
      semantics.register(
        _component(
          'counter',
          handlers: {
            'boom': (_) => throw StateError('handler-secret-value'),
          },
        ),
      );
      final runtime = _runtime(semantics, allow: (_) => true);
      final result = await runtime.act(
        AgentActRequest(steps: [AgentStep(ref: 'counter', action: 'boom')]),
      );
      expect(result.ok, isFalse);
      expect(result.error, contains('Agent action failed'));
      expect(result.error, isNot(contains('handler-secret-value')));
    });

    test('semantic handler takes precedence over a reserved builtin name', () async {
      final semantics = AgentSemantics()..focusedRef = 'counter';
      var handlerCalls = 0;
      var pressCalls = 0;
      semantics.onPress = (_) {
        pressCalls++;
        return true;
      };
      semantics.register(
        _component(
          'counter',
          handlers: {
            'press': (_) {
              handlerCalls++;
              return const AgentChange(ref: 'counter', action: 'press');
            },
          },
        ),
      );
      final runtime = _runtime(semantics, allow: (_) => true);
      final result = await runtime.act(
        AgentActRequest(steps: [AgentStep(ref: 'counter', action: 'press')]),
      );
      expect(result.ok, isTrue);
      expect(handlerCalls, 1);
      expect(pressCalls, 0);
    });

    test('builtins focus/press/type run only when adapter supports them', () async {
      final semantics = AgentSemantics()..focusedRef = 'counter';
      semantics.register(_component('counter'));
      final runtime = _runtime(semantics, allow: (_) => true);
      final unsupported = await runtime.act(
        AgentActRequest(steps: [AgentStep(ref: 'counter', action: 'focus')]),
      );
      expect(unsupported.ok, isFalse);
      expect(unsupported.error, contains('not supported'));

      final focused = <String>[];
      final pressed = <String>[];
      final typed = <(String, String)>[];
      semantics.onFocus = (ref) {
        focused.add(ref);
        return true;
      };
      semantics.onPress = (ref) {
        pressed.add(ref);
        return true;
      };
      semantics.onType = (ref, text) {
        typed.add((ref, text));
        return true;
      };
      final result = await runtime.act(
        AgentActRequest(
          steps: [
            AgentStep(ref: 'counter', action: 'focus'),
            AgentStep(ref: 'counter', action: 'press'),
            AgentStep(ref: 'counter', action: 'type', args: {'text': '42'}),
          ],
        ),
      );
      expect(result.ok, isTrue);
      expect(focused, ['counter']);
      expect(pressed, ['counter']);
      expect(typed, [('counter', '42')]);
      expect(result.changes.map((c) => c.action), ['focus', 'press', 'type']);
      expect(result.changes.every((c) => c.source == 'agent'), isTrue);
    });

    test('explicit key/text fallback is policy-checked and dispatches ordinary messages', () async {
      final semantics = AgentSemantics()..focusedRef = 'counter';
      semantics.register(_component('counter'));
      final dispatched = <Msg>[];
      final contexts = <AgentPolicyContext>[];
      final runtime = _runtime(
        semantics,
        allow: (context) {
          contexts.add(context);
          return context.kind == AgentRequestKind.keyFallback ||
              context.kind == AgentRequestKind.textFallback;
        },
        dispatch: dispatched.add,
      );
      final result = await runtime.act(
        AgentActRequest(
          steps: [
            AgentStep(
              ref: '',
              action: 'key',
              args: {'key': 'ctrl+c'},
            ),
            AgentStep(
              ref: '',
              action: 'text',
              args: {'text': 'hello'},
            ),
          ],
        ),
      );
      expect(result.ok, isTrue);
      expect(result.changes, hasLength(2));
      expect(result.changes.first.ref, 'counter');
      expect(result.changes.first.action, 'key');
      expect(result.changes.last.action, 'text');
      expect(contexts.first.kind, AgentRequestKind.keyFallback);
      expect(contexts.first.keySpec, 'ctrl+c');
      expect(contexts.first.focusedRef, 'counter');
      expect(contexts.first.componentRef, 'counter');
      expect(contexts.last.kind, AgentRequestKind.textFallback);
      expect(contexts.last.text, 'hello');
      expect(dispatched, hasLength(2));
      final keyMsg = dispatched.first as KeyMsg;
      expect(keyMsg.key.type, KeyType.runes);
      expect(keyMsg.key.runes, [0x63]);
      expect(keyMsg.key.ctrl, isTrue);
      final textMsg = dispatched.last as PasteTextMsg;
      expect(textMsg.content, 'hello');
    });

    test('key/text fallback is never automatic and denied fallback never dispatches', () async {
      final semantics = AgentSemantics()..focusedRef = 'counter';
      semantics.register(_component('counter'));
      final dispatched = <Msg>[];
      final runtime = _runtime(
        semantics,
        allow: (_) => false,
        dispatch: dispatched.add,
      );
      final denied = await runtime.act(
        AgentActRequest(steps: [AgentStep(ref: '', action: 'key', args: {'key': 'q'})]),
      );
      expect(denied.ok, isFalse);
      expect(dispatched, isEmpty);

      final unknown = await runtime.act(
        AgentActRequest(steps: [AgentStep(ref: 'counter', action: 'unknownAction')]),
      );
      expect(unknown.ok, isFalse);
      expect(unknown.error, contains('not supported'));
      expect(dispatched, isEmpty);
    });

    test('explicit type fallback injects text when no built-in is supported', () async {
      final semantics = AgentSemantics()..focusedRef = 'counter';
      semantics.register(_component('counter'));
      final dispatched = <Msg>[];
      final runtime = _runtime(
        semantics,
        allow: (context) => context.kind == AgentRequestKind.textFallback,
        dispatch: dispatched.add,
      );
      final result = await runtime.act(
        AgentActRequest(
          steps: [
            AgentStep(ref: '', action: 'type', args: {'text': 'abc'}),
          ],
        ),
      );
      expect(result.ok, isTrue);
      expect(result.changes.single.action, 'type');
      expect(dispatched.single, isA<PasteTextMsg>());
      expect((dispatched.single as PasteTextMsg).content, 'abc');
    });

    test('unresolvable refs and ambiguous labels return safe errors', () async {
      final semantics = AgentSemantics()..focusedRef = 'a';
      semantics.register(
        _component(
          'a',
          label: 'Save',
          handlers: {'go': (_) => null},
        ),
      );
      semantics.register(
        _component(
          'b',
          label: 'Save',
          handlers: {'go': (_) => null},
        ),
      );
      final runtime = _runtime(semantics, allow: (_) => true);
      final ambiguous = await runtime.act(
        AgentActRequest(steps: [AgentStep(ref: 'Save', action: 'go')]),
      );
      expect(ambiguous.ok, isFalse);
      expect(ambiguous.error, contains('Ambiguous'));
      expect(ambiguous.error, contains('a'));
      expect(ambiguous.error, contains('b'));
      final unknown = await runtime.act(
        AgentActRequest(steps: [AgentStep(ref: 'missing', action: 'go')]),
      );
      expect(unknown.ok, isFalse);
      expect(unknown.error, contains('Unknown or stale'));
    });

    test('lost act times out as unknown and is never replayed', () async {
      final semantics = AgentSemantics()..focusedRef = 'counter';
      var calls = 0;
      semantics.register(
        _component(
          'counter',
          handlers: {
            'go': (_) {
              calls++;
              return const AgentChange(ref: 'counter', action: 'go');
            },
          },
        ),
      );
      final runtime = AgentRuntime(
        adapter: semantics,
        allow: (_) => true,
        name: 'lost-test',
        actTimeout: const Duration(milliseconds: 50),
        // Simulate a Program queue that never processes the internal message.
        enqueueInternal: (_) {},
        dispatch: (_) {},
        isRunning: () => true,
      );
      await expectLater(
        runtime.act(
          AgentActRequest(steps: [AgentStep(ref: 'counter', action: 'go')]),
        ),
        throwsA(isA<AgentUnknownOutcomeException>()),
      );
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(calls, 0);
    });
  });
}
