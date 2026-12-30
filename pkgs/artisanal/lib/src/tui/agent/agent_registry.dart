import 'agent_dto.dart';
import 'agent_json.dart';

/// Handles one named semantic action for a registered component.
///
/// [args] is the JSON-safe map supplied by the agent step. Returning `null`
/// means the action completed without reporting a semantic change. Handlers
/// run synchronously inside the Program's serialized agent message turn; to
/// drive a TEA transition they enqueue an ordinary app message through the
/// bound [AgentSemantics.dispatch] callback rather than mutating the model.
typedef AgentActionHandler =
    AgentChange? Function(Map<String, Object?> args);

/// App-side description of one semantic component registered with
/// [AgentRegistry].
///
/// [ref] must be an explicit, stable application identifier; the registry
/// never derives refs from position, index, label, or object identity.
///
/// [labelSafe] defaults to `false`: when [secret] is true, [label] is withheld
/// from snapshots and label resolution unless the application explicitly marks
/// it safe. This conservative default avoids leaking user-visible text that
/// might contain sensitive values.
final class AgentComponentRegistration {
  AgentComponentRegistration({
    required this.ref,
    required this.kind,
    required this.label,
    Map<String, Object?> state = const <String, Object?>{},
    List<String> actions = const <String>[],
    Map<String, AgentActionHandler> actionHandlers =
        const <String, AgentActionHandler>{},
    List<AgentItem> items = const <AgentItem>[],
    this.secret = false,
    this.labelSafe = false,
    this.hidden = false,
  }) : state = freezeAgentJsonMap(state, path: 'state'),
       actionHandlers = Map<String, AgentActionHandler>.unmodifiable(
         actionHandlers,
       ),
       // Handler names are always exposed as actions so semantic handlers and
       // advertised snapshot metadata can never drift apart. Preserve the
       // caller's action order and append handler-only names in map order.
       actions = List<String>.unmodifiable(<String>{
         ...actions,
         ...actionHandlers.keys,
       }),
       items = List<AgentItem>.unmodifiable(items) {
    if (ref.isEmpty) {
      throw ArgumentError.value(
        ref,
        'ref',
        'Agent component ref must be an explicit non-empty stable ref',
      );
    }
  }

  /// Explicit stable component ref.
  final String ref;

  /// Application-defined semantic kind.
  final String kind;

  /// Human-readable label used as a resolution fallback.
  final String label;

  /// JSON-safe state values; stripped from snapshots when [secret] is true.
  final Map<String, Object?> state;

  /// Action names exposed to agents (interaction-safe even when [secret]).
  final List<String> actions;

  /// Dart-side semantic action handlers keyed by action name.
  ///
  /// Handlers are never serialized into snapshots; only action names are
  /// exposed. Keeping them on the registration means an app updates snapshot
  /// state and handlers in one place.
  final Map<String, AgentActionHandler> actionHandlers;

  /// Child items; labels/state are stripped when [secret] is true.
  final List<AgentItem> items;

  /// Whether value-bearing fields should be redacted in snapshots.
  final bool secret;

  /// Whether [label] may be exposed when [secret] is true.
  final bool labelSafe;

  /// Whether the component and its items are omitted from snapshots.
  final bool hidden;

  /// Returns a copy with the supplied fields replaced.
  AgentComponentRegistration copyWith({
    String? ref,
    String? kind,
    String? label,
    Map<String, Object?>? state,
    List<String>? actions,
    Map<String, AgentActionHandler>? actionHandlers,
    List<AgentItem>? items,
    bool? secret,
    bool? labelSafe,
    bool? hidden,
  }) {
    return AgentComponentRegistration(
      ref: ref ?? this.ref,
      kind: kind ?? this.kind,
      label: label ?? this.label,
      state: state ?? this.state,
      actions: actions ?? this.actions,
      actionHandlers: actionHandlers ?? this.actionHandlers,
      items: items ?? this.items,
      secret: secret ?? this.secret,
      labelSafe: labelSafe ?? this.labelSafe,
      hidden: hidden ?? this.hidden,
    );
  }
}

/// Semantic component registry and snapshot builder for the Agent subsystem.
///
/// Phase 1 scope is registration, revisioned snapshots, ref/label
/// resolution, and redaction. Transport, MCP bridging, action execution, and
/// policy belong to later phases.
///
/// [revision] increments on every successful semantic-tree mutation
/// ([register], [update], or [unregister] that removes a component). Snapshot
/// construction never changes the revision; the builder owns the counter.
final class AgentRegistry {
  final Map<String, AgentComponentRegistration> _registrations =
      <String, AgentComponentRegistration>{};
  int _revision = 0;

  /// Monotonic semantic-tree revision owned by this builder.
  int get revision => _revision;

  /// Registers [registration].
  ///
  /// Throws [StateError] if [registration.ref] is already registered. A
  /// duplicate ref is never silently replaced; call [update] or [unregister]
  /// explicitly instead.
  void register(AgentComponentRegistration registration) {
    if (_registrations.containsKey(registration.ref)) {
      throw StateError(
        'Agent component already registered: ${registration.ref}',
      );
    }
    _registrations[registration.ref] = registration;
    _revision++;
  }

  /// Replaces the existing registration with the same ref.
  ///
  /// Throws [StateError] when [registration.ref] is not registered.
  void update(AgentComponentRegistration registration) {
    if (!_registrations.containsKey(registration.ref)) {
      throw StateError('Agent component not registered: ${registration.ref}');
    }
    _registrations[registration.ref] = registration;
    _revision++;
  }

  /// Removes [ref], returning whether a registration existed.
  ///
  /// Increments [revision] only when a component was removed.
  bool unregister(String ref) {
    final removed = _registrations.remove(ref);
    if (removed == null) return false;
    _revision++;
    return true;
  }

  /// Returns the live registration for [ref], or `null` when unregistered.
  ///
  /// Runtime semantic dispatch uses this to reach Dart-side action handlers;
  /// snapshot builders never expose the registration object itself.
  AgentComponentRegistration? lookup(String ref) => _registrations[ref];

  /// Builds a redacted, immutable snapshot of the current semantic tree.
  ///
  /// [focusedRef] is an optional stable ref to mark focused. It is honored
  /// only when it names a registered, non-hidden component; otherwise the
  /// snapshot reports no focus so hidden refs cannot leak. [screenText] is
  /// optional app-supplied safe screen text (empty by default); phase 1 never
  /// scrapes arbitrary `view()` output.
  ///
  /// Redaction is enforced only here, at the snapshot boundary:
  /// - `hidden` registrations are omitted completely (component and items)
  ///   and never contribute to resolution or error text.
  /// - `secret` registrations keep only interaction-safe metadata (`ref`,
  ///   `kind`, `actions`, `focused`, `secret`), never state values. The label
  ///   is kept only when [AgentComponentRegistration.labelSafe] is true; item
  ///   labels and states are always stripped while item refs remain so
  ///   actions can still target them.
  AgentSnapshot snapshot({String? focusedRef, String screenText = ''}) {
    final requestedFocus = (focusedRef == null || focusedRef.isEmpty)
        ? null
        : focusedRef;
    final focusedRegistration = requestedFocus == null
        ? null
        : _registrations[requestedFocus];
    final effectiveFocus =
        (focusedRegistration == null || focusedRegistration.hidden)
        ? null
        : requestedFocus;

    final components = <AgentComponent>[];
    for (final registration in _registrations.values) {
      if (registration.hidden) continue;
      final exposeLabel = !registration.secret || registration.labelSafe;
      final state = registration.secret
          ? const <String, Object?>{}
          : registration.state;
      final items = registration.secret
          ? <AgentItem>[
              for (final item in registration.items) AgentItem(ref: item.ref),
            ]
          : registration.items;
      components.add(
        AgentComponent(
          ref: registration.ref,
          kind: registration.kind,
          label: exposeLabel ? registration.label : null,
          state: state,
          actions: registration.actions,
          items: items,
          focused: registration.ref == effectiveFocus,
          secret: registration.secret,
          hidden: false,
        ),
      );
    }

    return AgentSnapshot(
      revision: _revision,
      components: components,
      screenText: screenText,
      focusedRef: effectiveFocus,
    );
  }

  /// Resolves [refOrLabel] against the current snapshot.
  ///
  /// Pass [focusedRef] so an empty [refOrLabel] can fall back to the focused
  /// component. Resolution errors carry the current snapshot revision and
  /// never include hidden component metadata.
  AgentComponent resolve(String refOrLabel, {String? focusedRef}) {
    return snapshot(focusedRef: focusedRef).resolve(refOrLabel);
  }

  /// Returns the canonical ref for [refOrLabel] under [resolve]'s rules.
  String resolveRef(String refOrLabel, {String? focusedRef}) {
    return snapshot(focusedRef: focusedRef).resolveRef(refOrLabel);
  }

  /// Validates an untrusted wire step payload against [agentStepSchema].
  ///
  /// Returns `null` when [payload] is a valid [AgentStep] payload; otherwise
  /// returns a failed [AgentResult] carrying the current snapshot and a
  /// field-aware schema error. Phase 1 does not execute actions.
  AgentResult? validateStepPayload(
    Object? payload, {
    String? focusedRef,
    String screenText = '',
  }) {
    final parsed = agentStepSchema.safeParse(payload);
    if (parsed.isOk) return null;
    return AgentResult.fromSchemaError(
      parsed.getError(),
      snapshot: snapshot(focusedRef: focusedRef, screenText: screenText),
    );
  }
}
