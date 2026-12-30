import 'package:ack/ack.dart';

import 'agent_json.dart';
import 'agent_schema_error.dart';

/// One item belonging to an [AgentComponent].
///
/// Item state is recursively frozen and must be JSON-safe. [label] is
/// nullable because redaction of a `secret` component strips item labels
/// (and state) while retaining item refs for interaction.
///
/// JSON keys (stable): `ref`, `label`, `state`. Optional values are emitted
/// as `null` rather than omitted.
final class AgentItem {
  AgentItem({
    required this.ref,
    this.label,
    Map<String, Object?> state = const <String, Object?>{},
  }) : state = freezeAgentJsonMap(state, path: 'state') {
    if (ref.isEmpty) {
      throw ArgumentError.value(ref, 'ref', 'Agent item ref must not be empty');
    }
  }

  /// Stable item reference scoped to its component.
  final String ref;

  /// Human-readable item label, or `null` when redacted.
  final String? label;

  /// JSON-safe item state, or `{}` when redacted.
  final Map<String, Object?> state;

  /// Serializes this item to its stable JSON object shape.
  Map<String, Object?> toJson() => agentItemSchema.encode(this)!;

  /// Rebuilds an item from serialized JSON data.
  factory AgentItem.fromJson(Map<Object?, Object?> json) =>
      _decodeAgentJson(agentItemSchema, json, 'AgentItem');
}

/// One component in an [AgentSnapshot].
///
/// Snapshots are produced by the registry builder, which is the single
/// redaction enforcement point. [hidden] exists on the DTO for completeness;
/// hidden registrations are omitted from snapshot [components] entirely, so
/// built snapshots never contain a component with `hidden == true`.
///
/// JSON keys (stable): `ref`, `kind`, `label`, `state`, `actions`, `items`,
/// `focused`, `secret`, `hidden`. Optional values are emitted as `null`
/// rather than omitted.
final class AgentComponent {
  AgentComponent({
    required this.ref,
    required this.kind,
    this.label,
    Map<String, Object?> state = const <String, Object?>{},
    List<String> actions = const <String>[],
    List<AgentItem> items = const <AgentItem>[],
    this.focused = false,
    this.secret = false,
    this.hidden = false,
  }) : state = freezeAgentJsonMap(state, path: 'state'),
       actions = List<String>.unmodifiable(actions),
       items = List<AgentItem>.unmodifiable(items) {
    if (ref.isEmpty) {
      throw ArgumentError.value(
        ref,
        'ref',
        'Agent component ref must not be empty',
      );
    }
  }

  /// Stable component ref chosen by the application.
  final String ref;

  /// Application-defined semantic kind (for example `button` or `editor`).
  final String kind;

  /// Human-readable label, or `null` when redacted or not exposed.
  final String? label;

  /// JSON-safe component state; `{}` when redacted.
  final Map<String, Object?> state;

  /// Action names accepted by this component (interaction-safe metadata).
  final List<String> actions;

  /// Child items, with labels/state stripped when the component is secret.
  final List<AgentItem> items;

  /// Whether this component was the snapshot's focused component.
  final bool focused;

  /// Whether this component is secret and had value-bearing fields stripped.
  final bool secret;

  /// Whether this component was hidden at registration time.
  final bool hidden;

  /// Serializes this component to its stable JSON object shape.
  Map<String, Object?> toJson() => agentComponentSchema.encode(this)!;

  /// Rebuilds a component from serialized JSON data.
  factory AgentComponent.fromJson(Map<Object?, Object?> json) =>
      _decodeAgentJson(agentComponentSchema, json, 'AgentComponent');
}

/// Immutable view of the current semantic tree at one registry revision.
///
/// [screenText] is optional, best-effort app-supplied safe screen text (empty
/// when not supplied). Phase 1 never scrapes arbitrary `view()` output.
///
/// JSON keys (stable): `revision`, `components`, `screenText`, `focusedRef`.
/// Optional values are emitted as `null` rather than omitted. Built
/// snapshots omit hidden components and all of their metadata.
final class AgentSnapshot {
  AgentSnapshot({
    required this.revision,
    List<AgentComponent> components = const <AgentComponent>[],
    this.screenText = '',
    this.focusedRef,
  }) : components = List<AgentComponent>.unmodifiable(components);

  /// Monotonic semantic-tree revision owned by the registry builder.
  final int revision;

  /// Visible components in registration order, already redacted.
  final List<AgentComponent> components;

  /// App-supplied safe screen text, or the empty string.
  final String screenText;

  /// Stable ref of the focused visible component, when one is focused.
  final String? focusedRef;

  /// Serializes this snapshot to its stable JSON object shape.
  Map<String, Object?> toJson() => agentSnapshotSchema.encode(this)!;

  /// Rebuilds a snapshot from serialized JSON data.
  factory AgentSnapshot.fromJson(Map<Object?, Object?> json) =>
      _decodeAgentJson(agentSnapshotSchema, json, 'AgentSnapshot');

  /// Resolves [refOrLabel] against this snapshot's visible components.
  ///
  /// Resolution order:
  /// 1. Empty ref: returns the focused component, if [focusedRef] names one.
  /// 2. Exact component ref (precedence over labels).
  /// 3. Exact component label, only when exactly one visible component
  ///    exposes that label.
  ///
  /// Throws [StateError] when no component is focused, when a label is
  /// ambiguous (listing candidate refs), or when the ref/label is unknown or
  /// stale (including this snapshot's [revision]). Errors never include
  /// hidden component metadata or the unmatched query text.
  AgentComponent resolve(String refOrLabel) {
    if (refOrLabel.isEmpty) {
      final focused = focusedRef;
      if (focused != null) {
        for (final component in components) {
          if (!component.hidden && component.ref == focused) {
            return component;
          }
        }
      }
      throw StateError(
        'Cannot resolve empty agent ref: no focused component '
        'at snapshot revision $revision',
      );
    }

    for (final component in components) {
      if (!component.hidden && component.ref == refOrLabel) {
        return component;
      }
    }

    final matches = <AgentComponent>[
      for (final component in components)
        if (!component.hidden && component.label == refOrLabel) component,
    ];
    if (matches.length == 1) return matches.single;
    if (matches.length > 1) {
      final candidateRefs = matches.map((component) => component.ref).toList()
        ..sort();
      throw StateError(
        'Ambiguous agent label at snapshot revision $revision; '
        'candidates: ${candidateRefs.join(', ')}',
      );
    }

    throw StateError(
      'Unknown or stale agent ref at snapshot revision $revision',
    );
  }

  /// Returns the canonical ref resolved by [resolve].
  String resolveRef(String refOrLabel) => resolve(refOrLabel).ref;
}

/// One semantic action request against a component ref or label.
///
/// [ref] may be empty to target the focused component during resolution.
///
/// JSON keys (stable): `ref`, `action`, `args`.
final class AgentStep {
  AgentStep({
    required this.ref,
    required this.action,
    Map<String, Object?> args = const <String, Object?>{},
  }) : args = freezeAgentJsonMap(args, path: 'args');

  /// Component ref or label; empty targets the focused component.
  final String ref;

  /// Requested action name.
  final String action;

  /// JSON-safe action arguments.
  final Map<String, Object?> args;

  /// Serializes this step to its stable JSON object shape.
  Map<String, Object?> toJson() => agentStepSchema.encode(this)!;

  /// Parses an untrusted wire step payload with [agentStepSchema].
  ///
  /// Use this at the inbound boundary to inspect ack's [SchemaResult]; map a
  /// failure into a failed [AgentResult] with [AgentResult.fromSchemaError]
  /// (or `AgentRegistry.validateStepPayload`).
  static SchemaResult<AgentStep> safeParseJson(Object? payload) =>
      agentStepSchema.safeParse(payload);

  /// Rebuilds a step from serialized JSON data.
  factory AgentStep.fromJson(Map<Object?, Object?> json) =>
      _decodeAgentJson(agentStepSchema, json, 'AgentStep');
}

/// One semantic change reported by an agent action.
///
/// [source] defaults to [agentSource] (`'agent'`).
///
/// JSON keys (stable): `ref`, `action`, `source`.
final class AgentChange {
  const AgentChange({
    required this.ref,
    required this.action,
    this.source = agentSource,
  });

  /// Tag applied to changes originating from the agent surface.
  static const String agentSource = 'agent';

  /// Component ref that changed.
  final String ref;

  /// Action that produced the change.
  final String action;

  /// Change origin; `'agent'` for agent-originated steps.
  final String source;

  /// Serializes this change to its stable JSON object shape.
  Map<String, Object?> toJson() => agentChangeSchema.encode(this)!;

  /// Rebuilds a change from serialized JSON data.
  factory AgentChange.fromJson(Map<Object?, Object?> json) =>
      _decodeAgentJson(agentChangeSchema, json, 'AgentChange');
}

/// Outcome of one semantic agent step.
///
/// JSON keys (stable): `ok`, `error`, `changes`, `snapshot`. Optional values
/// are emitted as `null` rather than omitted.
final class AgentResult {
  AgentResult({
    required this.ok,
    this.error,
    List<AgentChange> changes = const <AgentChange>[],
    required this.snapshot,
  }) : changes = List<AgentChange>.unmodifiable(changes);

  /// Builds a failed result from an ack [SchemaError], mapping nested schema
  /// failures into a field-aware [error] message with the supplied snapshot.
  factory AgentResult.fromSchemaError(
    SchemaError error, {
    required AgentSnapshot snapshot,
    List<AgentChange> changes = const <AgentChange>[],
  }) {
    return AgentResult(
      ok: false,
      error: formatAgentSchemaError(error),
      changes: changes,
      snapshot: snapshot,
    );
  }

  /// Whether the step succeeded.
  final bool ok;

  /// Failure description when [ok] is false.
  final String? error;

  /// Semantic changes produced by the step.
  final List<AgentChange> changes;

  /// Snapshot to accompany the result (current or post-step).
  final AgentSnapshot snapshot;

  /// Serializes this result to its stable JSON object shape.
  Map<String, Object?> toJson() => agentResultSchema.encode(this)!;

  /// Rebuilds a result from serialized JSON data.
  factory AgentResult.fromJson(Map<Object?, Object?> json) =>
      _decodeAgentJson(agentResultSchema, json, 'AgentResult');
}

// ---------------------------------------------------------------------------
// Ack wire schemas
// ---------------------------------------------------------------------------

// Ack is used only at the Agent wire boundary: its schemas provide both a
// runtime codec (safeParse / encode) and Draft-7 JSON Schema export for a
// future MCP tools/list. Acanthis remains the validation library for CLI
// prompts/forms and is untouched here. No @Schemable codegen is involved.

/// Ack schema for the wire shape of [AgentItem].
final AckSchema<Map<String, Object?>, AgentItem> agentItemSchema =
    Ack.object(<String, AckSchema<Object, Object>>{
      'ref': Ack.string().notEmpty(),
      'label': Ack.string().nullable().optional(),
      'state': agentJsonMapSchema.withDefault(const <String, Object?>{}),
    }).codec<AgentItem>(
      decode: (json) => AgentItem(
        ref: json['ref']! as String,
        label: json['label'] as String?,
        state: _asMap(json['state']),
      ),
      encode: (item) => <String, Object?>{
        'ref': item.ref,
        'label': item.label,
        'state': item.state,
      },
    );

/// Ack schema for the wire shape of [AgentComponent].
final AckSchema<Map<String, Object?>, AgentComponent> agentComponentSchema =
    Ack.object(<String, AckSchema<Object, Object>>{
      'ref': Ack.string().notEmpty(),
      'kind': Ack.string(),
      'label': Ack.string().nullable().optional(),
      'state': agentJsonMapSchema.withDefault(const <String, Object?>{}),
      'actions': Ack.list(Ack.string()).withDefault(const <String>[]),
      'items': Ack.list(agentItemSchema).withDefault(const <AgentItem>[]),
      'focused': Ack.boolean().withDefault(false),
      'secret': Ack.boolean().withDefault(false),
      'hidden': Ack.boolean().withDefault(false),
    }).codec<AgentComponent>(
      decode: (json) => AgentComponent(
        ref: json['ref']! as String,
        kind: json['kind']! as String,
        label: json['label'] as String?,
        state: _asMap(json['state']),
        actions: _asList<String>(json['actions']),
        items: _asList<AgentItem>(json['items']),
        focused: json['focused'] == true,
        secret: json['secret'] == true,
        hidden: json['hidden'] == true,
      ),
      encode: (component) => <String, Object?>{
        'ref': component.ref,
        'kind': component.kind,
        'label': component.label,
        'state': component.state,
        'actions': component.actions,
        'items': component.items,
        'focused': component.focused,
        'secret': component.secret,
        'hidden': component.hidden,
      },
    );

/// Ack schema for the wire shape of [AgentChange].
final AckSchema<Map<String, Object?>, AgentChange> agentChangeSchema =
    Ack.object(<String, AckSchema<Object, Object>>{
      'ref': Ack.string(),
      'action': Ack.string(),
      'source': Ack.literal(AgentChange.agentSource)
          .withDefault(AgentChange.agentSource),
    }).codec<AgentChange>(
      decode: (json) => AgentChange(
        ref: json['ref']! as String,
        action: json['action']! as String,
        source: json['source']! as String,
      ),
      encode: (change) => <String, Object?>{
        'ref': change.ref,
        'action': change.action,
        'source': change.source,
      },
    );

/// Ack schema for the wire shape of [AgentSnapshot].
final AckSchema<Map<String, Object?>, AgentSnapshot> agentSnapshotSchema =
    Ack.object(<String, AckSchema<Object, Object>>{
      'revision': Ack.integer().min(0),
      'components': Ack.list(agentComponentSchema)
          .withDefault(const <AgentComponent>[]),
      'screenText': Ack.string().withDefault(''),
      'focusedRef': Ack.string().nullable().optional(),
    }).codec<AgentSnapshot>(
      decode: (json) => AgentSnapshot(
        revision: json['revision']! as int,
        components: _asList<AgentComponent>(json['components']),
        screenText: json['screenText'] as String? ?? '',
        focusedRef: json['focusedRef'] as String?,
      ),
      encode: (snapshot) => <String, Object?>{
        'revision': snapshot.revision,
        'components': snapshot.components,
        'screenText': snapshot.screenText,
        'focusedRef': snapshot.focusedRef,
      },
    );

/// Ack schema for the wire shape of [AgentStep].
final AckSchema<Map<String, Object?>, AgentStep> agentStepSchema =
    Ack.object(<String, AckSchema<Object, Object>>{
      'ref': Ack.string(),
      'action': Ack.string(),
      'args': agentJsonMapSchema.withDefault(const <String, Object?>{}),
    }).codec<AgentStep>(
      decode: (json) => AgentStep(
        ref: json['ref']! as String,
        action: json['action']! as String,
        args: _asMap(json['args']),
      ),
      encode: (step) => <String, Object?>{
        'ref': step.ref,
        'action': step.action,
        'args': step.args,
      },
    );

/// Ack schema for the wire shape of [AgentResult].
final AckSchema<Map<String, Object?>, AgentResult> agentResultSchema =
    Ack.object(<String, AckSchema<Object, Object>>{
      'ok': Ack.boolean(),
      'error': Ack.string().nullable().optional(),
      'changes': Ack.list(agentChangeSchema).withDefault(const <AgentChange>[]),
      'snapshot': agentSnapshotSchema,
    }).codec<AgentResult>(
      decode: (json) => AgentResult(
        ok: json['ok'] == true,
        error: json['error'] as String?,
        changes: _asList<AgentChange>(json['changes']),
        snapshot: json['snapshot']! as AgentSnapshot,
      ),
      encode: (result) => <String, Object?>{
        'ok': result.ok,
        'error': result.error,
        'changes': result.changes,
        'snapshot': result.snapshot,
      },
    );

// ---------------------------------------------------------------------------
// Codec helpers
// ---------------------------------------------------------------------------

T _decodeAgentJson<T extends Object>(
  AckSchema<Map<String, Object?>, T> schema,
  Map<Object?, Object?> json,
  String label,
) {
  final result = schema.safeParse(json);
  if (result.isOk) {
    final value = result.getOrNull();
    if (value != null) return value;
  }
  final error = result.isFail ? result.getError() : null;
  throw FormatException(
    error == null
        ? 'Invalid $label JSON: expected a non-null value'
        : 'Invalid $label JSON: ${formatAgentSchemaError(error)}',
  );
}

Map<String, Object?> _asMap(Object? value) {
  if (value is Map<String, Object?>) return value;
  if (value is Map) return Map<String, Object?>.from(value);
  return const <String, Object?>{};
}

List<T> _asList<T extends Object>(Object? value) {
  if (value is List<T>) return value;
  if (value is List) return List<T>.from(value);
  return <T>[];
}
