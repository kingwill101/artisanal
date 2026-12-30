import 'dart:convert';

import 'package:artisanal/agent.dart';
import 'package:artisanal/tui.dart' as tui;
import 'package:test/test.dart';

Matcher _throwsStateError(Object messageMatcher) {
  return throwsA(
    isA<StateError>().having(
      (error) => error.message,
      'message',
      messageMatcher,
    ),
  );
}

Map<Object?, Object?> _decode(Object? value) {
  return Map<Object?, Object?>.from(jsonDecode(jsonEncode(value)) as Map);
}

Map<String, Object?> _expectedStateJsonSchema() {
  return {
    'type': 'object',
    'additionalProperties': {
      'anyOf': [
        {
          'anyOf': [
            {'type': 'string'},
            {'type': 'number'},
            {'type': 'integer'},
            {'type': 'boolean'},
            {'type': 'object'},
            {'type': 'array'},
          ],
        },
        {'type': 'null'},
      ],
    },
    'default': <String, Object?>{},
  };
}

Map<String, Object?> _expectedItemJsonSchema() {
  return {
    'type': 'object',
    'properties': {
      'ref': {'type': 'string', 'minLength': 1},
      'label': {
        'anyOf': [
          {'type': 'string'},
          {'type': 'null'},
        ],
      },
      'state': _expectedStateJsonSchema(),
    },
    'required': ['ref'],
    'additionalProperties': false,
    'x-transformed': true,
  };
}

Map<String, Object?> _expectedComponentJsonSchema() {
  return {
    'type': 'object',
    'properties': {
      'ref': {'type': 'string', 'minLength': 1},
      'kind': {'type': 'string'},
      'label': {
        'anyOf': [
          {'type': 'string'},
          {'type': 'null'},
        ],
      },
      'state': _expectedStateJsonSchema(),
      'actions': {
        'type': 'array',
        'items': {'type': 'string'},
        'default': <String>[],
      },
      'items': {
        'type': 'array',
        'items': _expectedItemJsonSchema(),
        'default': <AgentItem>[],
      },
      'focused': {'type': 'boolean', 'default': false},
      'secret': {'type': 'boolean', 'default': false},
      'hidden': {'type': 'boolean', 'default': false},
    },
    'required': ['ref', 'kind'],
    'additionalProperties': false,
    'x-transformed': true,
  };
}

Map<String, Object?> _expectedChangeJsonSchema() {
  return {
    'type': 'object',
    'properties': {
      'ref': {'type': 'string'},
      'action': {'type': 'string'},
      'source': {'type': 'string', 'const': 'agent', 'default': 'agent'},
    },
    'required': ['ref', 'action'],
    'additionalProperties': false,
    'x-transformed': true,
  };
}

Map<String, Object?> _expectedSnapshotJsonSchema() {
  return {
    'type': 'object',
    'properties': {
      'revision': {'type': 'integer', 'minimum': 0},
      'components': {
        'type': 'array',
        'items': _expectedComponentJsonSchema(),
        'default': <AgentComponent>[],
      },
      'screenText': {'type': 'string', 'default': ''},
      'focusedRef': {
        'anyOf': [
          {'type': 'string'},
          {'type': 'null'},
        ],
      },
    },
    'required': ['revision'],
    'additionalProperties': false,
    'x-transformed': true,
  };
}

Map<String, Object?> _expectedStepJsonSchema() {
  return {
    'type': 'object',
    'properties': {
      'ref': {'type': 'string'},
      'action': {'type': 'string'},
      'args': _expectedStateJsonSchema(),
    },
    'required': ['ref', 'action'],
    'additionalProperties': false,
    'x-transformed': true,
  };
}

Map<String, Object?> _expectedResultJsonSchema() {
  return {
    'type': 'object',
    'properties': {
      'ok': {'type': 'boolean'},
      'error': {
        'anyOf': [
          {'type': 'string'},
          {'type': 'null'},
        ],
      },
      'changes': {
        'type': 'array',
        'items': _expectedChangeJsonSchema(),
        'default': <AgentChange>[],
      },
      'snapshot': _expectedSnapshotJsonSchema(),
    },
    'required': ['ok', 'snapshot'],
    'additionalProperties': false,
    'x-transformed': true,
  };
}

AgentComponentRegistration _reg(
  String ref, {
  String kind = 'component',
  String? label,
  Map<String, Object?> state = const <String, Object?>{},
  List<String> actions = const <String>[],
  List<AgentItem> items = const <AgentItem>[],
  bool secret = false,
  bool labelSafe = false,
  bool hidden = false,
}) {
  return AgentComponentRegistration(
    ref: ref,
    kind: kind,
    label: label ?? ref,
    state: state,
    actions: actions,
    items: items,
    secret: secret,
    labelSafe: labelSafe,
    hidden: hidden,
  );
}

void main() {
  group('entrypoints', () {
    test('agent surface is exported from agent.dart and tui.dart', () {
      final registry = tui.AgentRegistry();
      registry.register(_reg('counter'));
      final snapshot = registry.snapshot();
      expect(snapshot, isA<AgentSnapshot>());
      expect(snapshot.resolveRef('counter'), 'counter');
    });
  });

  group('registration and revision', () {
    test(
      'duplicate ref throws deterministically without changing revision',
      () {
        final registry = AgentRegistry()..register(_reg('counter'));
        expect(registry.revision, 1);

        expect(
          () => registry.register(_reg('counter')),
          _throwsStateError(contains('already registered')),
        );
        expect(registry.revision, 1);
        expect(registry.snapshot().components, hasLength(1));
      },
    );

    test('update requires an existing ref and increments revision', () {
      final registry = AgentRegistry();
      expect(
        () => registry.update(_reg('missing')),
        _throwsStateError(contains('not registered')),
      );
      expect(registry.revision, 0);

      registry.register(_reg('counter', state: {'count': 0}));
      expect(registry.revision, 1);
      registry.update(_reg('counter', state: {'count': 1}));
      expect(registry.revision, 2);
      expect(registry.snapshot().components.single.state['count'], 1);
    });

    test('unregister increments revision only when something is removed', () {
      final registry = AgentRegistry()..register(_reg('a'));
      expect(registry.unregister('a'), isTrue);
      expect(registry.revision, 2);
      expect(registry.unregister('a'), isFalse);
      expect(registry.revision, 2);
      expect(registry.snapshot().components, isEmpty);
    });

    test('snapshot reads do not mutate revision', () {
      final registry = AgentRegistry();
      expect(registry.revision, 0);
      expect(registry.snapshot().revision, 0);

      registry.register(_reg('a'));
      expect(registry.snapshot().revision, 1);
      expect(registry.snapshot(focusedRef: 'a').revision, 1);
      expect(registry.revision, 1);
    });

    test('registration requires an explicit non-empty ref', () {
      expect(
        () => AgentComponentRegistration(ref: '', kind: 'x', label: 'X'),
        throwsArgumentError,
      );
      expect(() => AgentItem(ref: ''), throwsArgumentError);
    });

    test('copyWith replaces selected fields and preserves the rest', () {
      final original = _reg(
        'a',
        label: 'Alpha',
        state: {'n': 1},
        actions: ['open'],
      );
      final copy = original.copyWith(label: 'Beta', state: {'n': 2});
      expect(copy.ref, 'a');
      expect(copy.kind, original.kind);
      expect(copy.label, 'Beta');
      expect(copy.state, {'n': 2});
      expect(copy.actions, ['open']);
      expect(original.label, 'Alpha');
    });
  });

  group('resolution', () {
    test('exact ref takes precedence over another component label', () {
      final registry = AgentRegistry()
        ..register(_reg('target', label: 'Friendly'))
        ..register(_reg('other', label: 'target'));

      final resolved = registry.resolve('target');
      expect(resolved.ref, 'target');
      expect(resolved.label, 'Friendly');
      expect(registry.resolveRef('Friendly'), 'target');
      expect(registry.resolveRef('other'), 'other');
    });

    test('ambiguous label reports visible candidate refs and revision', () {
      final registry = AgentRegistry()
        ..register(_reg('save-doc', label: 'Save'))
        ..register(_reg('save-as', label: 'Save'));

      expect(
        () => registry.resolveRef('Save'),
        _throwsStateError(
          allOf(
            contains('Ambiguous'),
            contains('save-doc'),
            contains('save-as'),
            contains('revision 2'),
          ),
        ),
      );
      expect(
        () => registry.resolve('Save'),
        _throwsStateError(contains('candidates: save-as, save-doc')),
      );
    });

    test('label matching ignores hidden and unexposed secret labels', () {
      final registry = AgentRegistry()
        ..register(_reg('visible', label: 'Shared'))
        ..register(_reg('hidden', label: 'Shared', hidden: true))
        ..register(_reg('secret', label: 'Hidden Secret Label', secret: true));

      expect(registry.resolveRef('Shared'), 'visible');
      expect(
        () => registry.resolveRef('Hidden Secret Label'),
        _throwsStateError(contains('Unknown or stale')),
      );
    });

    test('empty ref falls back to the focused component', () {
      final registry = AgentRegistry()
        ..register(_reg('first'))
        ..register(_reg('second'));

      final snapshot = registry.snapshot(focusedRef: 'second');
      expect(snapshot.focusedRef, 'second');
      final first = snapshot.components.firstWhere((c) => c.ref == 'first');
      final second = snapshot.components.firstWhere((c) => c.ref == 'second');
      expect(first.focused, isFalse);
      expect(second.focused, isTrue);
      expect(snapshot.resolveRef(''), 'second');
      expect(registry.resolveRef('', focusedRef: 'second'), 'second');
      expect(registry.resolve('', focusedRef: 'first').ref, 'first');
    });

    test('empty ref without focus fails clearly', () {
      final registry = AgentRegistry()..register(_reg('only'));

      expect(
        () => registry.resolveRef(''),
        _throwsStateError(
          allOf(contains('no focused component'), contains('revision 1')),
        ),
      );
      expect(
        () => registry.snapshot().resolveRef(''),
        _throwsStateError(
          allOf(contains('no focused component'), contains('revision 1')),
        ),
      );

      final unknownFocus = registry.snapshot(focusedRef: 'missing');
      expect(unknownFocus.focusedRef, isNull);
      expect(unknownFocus.components.single.focused, isFalse);
      expect(() => unknownFocus.resolveRef(''), throwsStateError);
    });

    test('stale ref error carries the current revision', () {
      final registry = AgentRegistry()..register(_reg('ephemeral'));
      final staleSnapshot = registry.snapshot();
      expect(staleSnapshot.revision, 1);
      expect(staleSnapshot.resolveRef('ephemeral'), 'ephemeral');

      registry.unregister('ephemeral');
      expect(registry.revision, 2);
      expect(
        () => registry.resolveRef('ephemeral'),
        _throwsStateError(
          allOf(contains('Unknown or stale'), contains('revision 2')),
        ),
      );
      expect(
        () => registry.resolveRef('never-registered'),
        _throwsStateError(
          allOf(contains('Unknown or stale'), contains('revision 2')),
        ),
      );
      expect(
        () => staleSnapshot.resolveRef('never-registered'),
        _throwsStateError(contains('revision 1')),
      );
    });
  });

  group('redaction', () {
    test('hidden components and items are omitted with no metadata leak', () {
      final registry = AgentRegistry()
        ..register(
          _reg(
            'visible',
            label: 'Visible',
            state: {'shown': true},
            actions: ['open'],
          ),
        )
        ..register(
          _reg(
            'hidden-secret',
            kind: 'secret-kind',
            label: 'Delete Everything',
            state: {'token': 's3cret-value'},
            actions: ['destroy'],
            items: [
              AgentItem(
                ref: 'hidden-item',
                label: 'Secret Item',
                state: {'value': 'item-secret'},
              ),
            ],
            hidden: true,
          ),
        );

      final snapshot = registry.snapshot(focusedRef: 'hidden-secret');
      expect(snapshot.components.map((c) => c.ref), ['visible']);
      expect(snapshot.focusedRef, isNull);
      expect(snapshot.components.single.focused, isFalse);

      final encoded = jsonEncode(snapshot.toJson());
      for (final leaked in <String>[
        'hidden-secret',
        'secret-kind',
        'Delete Everything',
        's3cret-value',
        'destroy',
        'hidden-item',
        'Secret Item',
        'item-secret',
      ]) {
        expect(encoded, isNot(contains(leaked)), reason: leaked);
      }

      for (final query in <String>[
        'hidden-secret',
        'Delete Everything',
        'destroy',
        'hidden-item',
      ]) {
        expect(
          () => registry.resolveRef(query),
          _throwsStateError(
            allOf(
              contains('Unknown or stale'),
              contains('revision 2'),
              allOf(
                isNot(contains('hidden-secret')),
                isNot(contains('Delete Everything')),
                isNot(contains('destroy')),
                isNot(contains('hidden-item')),
                isNot(contains('s3cret')),
                isNot(contains('Secret Item')),
              ),
            ),
          ),
          reason: query,
        );
      }

      expect(
        () => registry.resolveRef('', focusedRef: 'hidden-secret'),
        _throwsStateError(contains('no focused component')),
      );
    });

    test('secret components keep interaction metadata and strip values', () {
      final registry = AgentRegistry()
        ..register(
          _reg(
            'vault',
            kind: 'form',
            label: 'Vault Code',
            state: {
              'token': 'top-secret',
              'nested': {'pin': '1234'},
            },
            actions: ['submit', 'clear'],
            items: [
              AgentItem(
                ref: 'field-code',
                label: 'Code value',
                state: {'value': 'top-secret', 'visible': true},
              ),
            ],
            secret: true,
          ),
        )
        ..register(
          _reg(
            'safe-form',
            kind: 'form',
            label: 'Safe Label',
            state: {'token': 'other-secret'},
            actions: ['submit'],
            secret: true,
            labelSafe: true,
          ),
        );

      final snapshot = registry.snapshot(focusedRef: 'vault');
      final vault = snapshot.components.firstWhere((c) => c.ref == 'vault');
      expect(vault.secret, isTrue);
      expect(vault.ref, 'vault');
      expect(vault.kind, 'form');
      expect(vault.label, isNull);
      expect(vault.state, isEmpty);
      expect(vault.actions, ['submit', 'clear']);
      expect(vault.focused, isTrue);
      expect(vault.hidden, isFalse);
      expect(vault.items, hasLength(1));
      expect(vault.items.single.ref, 'field-code');
      expect(vault.items.single.label, isNull);
      expect(vault.items.single.state, isEmpty);

      final safeForm = snapshot.components.firstWhere(
        (c) => c.ref == 'safe-form',
      );
      expect(safeForm.secret, isTrue);
      expect(safeForm.label, 'Safe Label');
      expect(safeForm.state, isEmpty);

      final encoded = jsonEncode(snapshot.toJson());
      for (final leaked in <String>[
        'top-secret',
        'other-secret',
        '1234',
        'Code value',
        'Vault Code',
      ]) {
        expect(encoded, isNot(contains(leaked)), reason: leaked);
      }

      expect(registry.resolveRef('vault'), 'vault');
      expect(snapshot.resolveRef(''), 'vault');
      expect(registry.resolveRef('Safe Label'), 'safe-form');
      expect(
        () => registry.resolveRef('Vault Code'),
        _throwsStateError(contains('Unknown or stale')),
      );
    });
  });

  group('JSON encoding', () {
    test('snapshot round-trips with stable documented keys', () {
      final registry = AgentRegistry()
        ..register(
          _reg(
            'editor',
            kind: 'editor',
            label: 'Editor',
            state: {
              'lines': 3,
              'dirty': false,
              'tags': ['a', 'b'],
              'meta': {'zoom': 1.5},
            },
            actions: ['save'],
            items: [
              AgentItem(
                ref: 'doc',
                label: 'Document',
                state: {'path': '/tmp/a'},
              ),
            ],
          ),
        )
        ..register(_reg('locked', label: 'Locked', secret: true));

      final snapshot = registry.snapshot(
        focusedRef: 'editor',
        screenText: 'safe text',
      );
      final json = snapshot.toJson();
      expect(json.keys.toList(), [
        'revision',
        'components',
        'screenText',
        'focusedRef',
      ]);
      expect(json['revision'], 2);
      expect(json['screenText'], 'safe text');
      expect(json['focusedRef'], 'editor');

      final components = json['components']! as List<Object?>;
      final first = components.first! as Map<String, Object?>;
      expect(first.keys.toList(), [
        'ref',
        'kind',
        'label',
        'state',
        'actions',
        'items',
        'focused',
        'secret',
        'hidden',
      ]);
      final firstItem =
          (first['items']! as List<Object?>).single! as Map<String, Object?>;
      expect(firstItem.keys.toList(), ['ref', 'label', 'state']);

      final roundTripped = AgentSnapshot.fromJson(_decode(json));
      expect(roundTripped.toJson(), equals(json));
      expect(roundTripped.components.first.focused, isTrue);
    });

    test('result, step, and change round-trip with stable keys', () {
      final snapshot = AgentSnapshot(revision: 3, focusedRef: null);
      final change = AgentChange(ref: 'editor', action: 'save');
      expect(change.source, 'agent');

      final result = AgentResult(
        ok: false,
        error: 'denied',
        changes: [change],
        snapshot: snapshot,
      );
      final json = result.toJson();
      expect(json.keys.toList(), ['ok', 'error', 'changes', 'snapshot']);
      expect(json['ok'], isFalse);
      expect(json['error'], 'denied');
      expect(json['changes'], [
        {'ref': 'editor', 'action': 'save', 'source': 'agent'},
      ]);

      final roundTripped = AgentResult.fromJson(_decode(json));
      expect(roundTripped.toJson(), equals(json));

      final ok = AgentResult(ok: true, snapshot: snapshot);
      final okJson = ok.toJson();
      expect(okJson.containsKey('error'), isTrue);
      expect(okJson['error'], isNull);
      expect(AgentResult.fromJson(_decode(okJson)).toJson(), equals(okJson));

      final step = AgentStep(
        ref: '',
        action: 'increment',
        args: {
          'by': 2,
          'tags': ['x'],
        },
      );
      final stepJson = step.toJson();
      expect(stepJson.keys.toList(), ['ref', 'action', 'args']);
      final stepRoundTrip = AgentStep.fromJson(_decode(stepJson));
      expect(stepRoundTrip.toJson(), equals(stepJson));
      expect(stepRoundTrip.args['by'], 2);

      final changeRoundTrip = AgentChange.fromJson(_decode(change.toJson()));
      expect(changeRoundTrip.source, 'agent');
      expect(changeRoundTrip.ref, 'editor');
      expect(changeRoundTrip.action, 'save');
      expect(change.toJson().keys.toList(), ['ref', 'action', 'source']);
    });
  });

  group('ack schemas', () {
    test('schema round-trip parses steps and encodes/re-parses snapshots', () {
      final registry = AgentRegistry()
        ..register(
          _reg(
            'counter',
            kind: 'counter',
            label: 'Counter',
            state: {
              'count': 2,
              'nested': {'ok': true},
            },
            actions: ['increment'],
            items: [
              AgentItem(ref: 'row-1', label: 'Row', state: {'id': 1}),
            ],
          ),
        )
        ..register(
          _reg('secret', label: 'Secret', secret: true, state: {'token': 'x'}),
        );
      final snapshot = registry.snapshot(
        focusedRef: 'counter',
        screenText: 'safe',
      );

      final encodedSnapshot = agentSnapshotSchema.encode(snapshot)!;
      expect(encodedSnapshot, isA<Map<String, Object?>>());
      final decodedSnapshot = agentSnapshotSchema
          .safeParse(_decode(encodedSnapshot))
          .getOrNull()!;
      expect(decodedSnapshot.toJson(), equals(snapshot.toJson()));
      expect(agentSnapshotSchema.encode(decodedSnapshot), encodedSnapshot);
      expect(jsonEncode(decodedSnapshot.toJson()), jsonEncode(encodedSnapshot));

      final stepPayload = <String, Object?>{
        'ref': 'counter',
        'action': 'increment',
        'args': {
          'by': 2,
          'nested': {
            'flags': ['a'],
          },
        },
      };
      final stepResult = AgentStep.safeParseJson(stepPayload);
      expect(stepResult.isOk, isTrue);
      final step = stepResult.getOrNull()!;
      expect(step.ref, 'counter');
      expect(step.action, 'increment');
      expect(step.args['by'], 2);
      expect(step.toJson(), stepPayload);
      final reencodedStep = agentStepSchema.encode(step)!;
      expect(
        agentStepSchema.safeParse(_decode(reencodedStep)).getOrNull()?.toJson(),
        stepPayload,
      );

      final result = AgentResult(
        ok: true,
        changes: [AgentChange(ref: 'counter', action: 'increment')],
        snapshot: snapshot,
      );
      final encodedResult = agentResultSchema.encode(result)!;
      expect(jsonEncode(encodedResult), contains('"source":"agent"'));
      final decodedResult = agentResultSchema
          .safeParse(_decode(encodedResult))
          .getOrNull()!;
      expect(decodedResult.toJson(), equals(result.toJson()));
      expect(decodedResult.snapshot.toJson(), equals(snapshot.toJson()));

      final resultRoundTrip = AgentResult.fromJson(_decode(encodedResult));
      expect(resultRoundTrip.toJson(), equals(result.toJson()));
    });

    test('invalid payloads map to field-aware errors and failed results', () {
      final extra = agentStepSchema.safeParse({
        'ref': 'x',
        'action': 'a',
        'extra': 1,
      });
      expect(extra.isFail, isTrue);
      expect(
        formatAgentSchemaError(extra.getError()),
        '#/extra: Property "extra" is not allowed.',
      );

      final wrongType = agentStepSchema.safeParse({
        'ref': 999999,
        'action': 'a',
      });
      expect(wrongType.isFail, isTrue);
      final typeMessage = formatAgentSchemaError(wrongType.getError());
      expect(typeMessage, '#/ref: expected string, got integer');
      expect(typeMessage, isNot(contains('999999')));

      final missing = agentStepSchema.safeParse({'ref': 'x'});
      expect(missing.isFail, isTrue);
      expect(
        formatAgentSchemaError(missing.getError()),
        '#/action: Required property "action" is missing.',
      );

      final badArgs = agentStepSchema.safeParse({
        'ref': 'x',
        'action': 'a',
        'args': {
          'nested': {'bad': DateTime(2025)},
        },
      });
      expect(badArgs.isFail, isTrue);
      expect(
        formatAgentSchemaError(badArgs.getError()),
        allOf(
          contains('#/args/nested'),
          contains('Expected a JSON-safe value'),
        ),
      );

      final nonMap = AgentStep.safeParseJson('not-an-object');
      expect(nonMap.isFail, isTrue);
      expect(
        formatAgentSchemaError(nonMap.getError()),
        'expected object, got string',
      );

      expect(
        () => AgentStep.fromJson({'ref': 'x'}),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            allOf(
              contains('Invalid AgentStep JSON'),
              contains('#/action'),
              contains('Required property "action" is missing.'),
            ),
          ),
        ),
      );
      expect(
        () => AgentSnapshot.fromJson({'revision': -1}),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            allOf(
              contains('Invalid AgentSnapshot JSON'),
              contains('#/revision'),
            ),
          ),
        ),
      );

      final registry = AgentRegistry()..register(_reg('counter'));
      final failure = registry.validateStepPayload({
        'ref': 42,
        'action': 'increment',
        'extra': true,
      }, focusedRef: 'counter');
      expect(failure, isNotNull);
      expect(failure!.ok, isFalse);
      expect(
        failure.error,
        allOf(
          contains('#/ref'),
          contains('expected string, got integer'),
          contains('#/extra'),
          contains('not allowed'),
        ),
      );
      expect(failure.changes, isEmpty);
      expect(failure.snapshot.revision, 1);
      expect(failure.snapshot.focusedRef, 'counter');
      expect(
        AgentResult.fromSchemaError(
          extra.getError(),
          snapshot: failure.snapshot,
        ).ok,
        isFalse,
      );
      expect(
        registry.validateStepPayload({'ref': 'counter', 'action': 'increment'}),
        isNull,
      );
    });

    test('schemas apply defaults and optionals', () {
      final item = agentItemSchema.safeParse({'ref': 'i'}).getOrNull()!;
      expect(item.label, isNull);
      expect(item.state, isEmpty);
      expect(item.toJson(), {'ref': 'i', 'label': null, 'state': {}});

      final component = agentComponentSchema.safeParse({
        'ref': 'c',
        'kind': 'k',
      }).getOrNull()!;
      expect(component.label, isNull);
      expect(component.state, isEmpty);
      expect(component.actions, isEmpty);
      expect(component.items, isEmpty);
      expect(component.focused, isFalse);
      expect(component.secret, isFalse);
      expect(component.hidden, isFalse);

      final snapshot = agentSnapshotSchema.safeParse({
        'revision': 1,
      }).getOrNull()!;
      expect(snapshot.components, isEmpty);
      expect(snapshot.screenText, '');
      expect(snapshot.focusedRef, isNull);

      final step = agentStepSchema.safeParse({
        'ref': '',
        'action': 'go',
      }).getOrNull()!;
      expect(step.args, isEmpty);

      final result = agentResultSchema.safeParse({
        'ok': true,
        'snapshot': {'revision': 0},
      }).getOrNull()!;
      expect(result.error, isNull);
      expect(result.changes, isEmpty);
      expect(result.snapshot.revision, 0);

      final change = agentChangeSchema.safeParse({
        'ref': 'r',
        'action': 'a',
      }).getOrNull()!;
      expect(change.source, 'agent');

      final itemNulls = agentItemSchema.safeParse({
        'ref': 'i',
        'label': null,
        'state': null,
      }).getOrNull()!;
      expect(itemNulls.label, isNull);
      expect(itemNulls.state, isEmpty);
      final snapshotNulls = agentSnapshotSchema.safeParse({
        'revision': 0,
        'components': <Object?>[],
        'screenText': '',
        'focusedRef': null,
      }).getOrNull()!;
      expect(snapshotNulls.focusedRef, isNull);
    });

    test('strict additionalProperties rejects unknown fields', () {
      final extraResult = agentResultSchema.safeParse({
        'ok': true,
        'snapshot': {'revision': 0},
        'extra': 1,
      });
      expect(extraResult.isFail, isTrue);
      expect(
        formatAgentSchemaError(extraResult.getError()),
        '#/extra: Property "extra" is not allowed.',
      );

      final extraNested = agentSnapshotSchema.safeParse({
        'revision': 0,
        'components': [
          {'ref': 'c', 'kind': 'k', 'extra': 1},
        ],
      });
      expect(extraNested.isFail, isTrue);
      expect(
        formatAgentSchemaError(extraNested.getError()),
        allOf(
          contains('#/components/0/extra'),
          contains('Property "extra" is not allowed.'),
        ),
      );

      final openArgs = agentStepSchema.safeParse({
        'ref': 'x',
        'action': 'a',
        'args': {
          'custom': {'nested': true},
        },
      });
      expect(openArgs.isOk, isTrue);
      expect(openArgs.getOrNull()?.args['custom'], {'nested': true});
    });

    test('toJsonSchema pins the exported wire shapes', () {
      expect(agentItemSchema.toJsonSchema(), _expectedItemJsonSchema());
      expect(agentChangeSchema.toJsonSchema(), _expectedChangeJsonSchema());
      expect(agentStepSchema.toJsonSchema(), _expectedStepJsonSchema());
      expect(
        agentComponentSchema.toJsonSchema(),
        _expectedComponentJsonSchema(),
      );
      expect(agentSnapshotSchema.toJsonSchema(), _expectedSnapshotJsonSchema());
      expect(agentResultSchema.toJsonSchema(), _expectedResultJsonSchema());
    });
  });

  group('immutability and JSON safety', () {
    test('registrations defensively copy mutable inputs', () {
      final state = <String, Object?>{
        'count': 0,
        'nested': <String, Object?>{'x': 1},
      };
      final actions = <String>['inc'];
      final items = <AgentItem>[
        AgentItem(ref: 'i', label: 'I', state: {'n': 1}),
      ];
      final registry = AgentRegistry()
        ..register(_reg('a', state: state, actions: actions, items: items));

      state['count'] = 99;
      (state['nested']! as Map<String, Object?>)['x'] = 99;
      actions.add('dec');
      items.clear();

      final component = registry.snapshot().components.single;
      expect(component.state, {
        'count': 0,
        'nested': {'x': 1},
      });
      expect(component.actions, ['inc']);
      expect(component.items, hasLength(1));
      expect(() => component.actions.add('nope'), throwsUnsupportedError);
      expect(() => component.state['new'] = 1, throwsUnsupportedError);
      expect(() => component.items.clear(), throwsUnsupportedError);
      expect(
        () => registry.snapshot().components.clear(),
        throwsUnsupportedError,
      );
    });

    test('non JSON-safe state and args are rejected', () {
      expect(
        () => _reg('a', state: {'bad': DateTime(2025)}),
        throwsArgumentError,
      );
      expect(
        () => AgentItem(ref: 'a', state: {'bad': double.nan}),
        throwsArgumentError,
      );
      expect(
        () => AgentStep(
          ref: 'a',
          action: 'x',
          args: {
            'nested': <Object?, Object?>{1: 'bad'},
          },
        ),
        throwsArgumentError,
      );
    });
  });
}
