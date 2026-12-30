/// Synchronous action policy consulted before any agent action is dispatched.
///
/// The callback receives a redacted [AgentPolicyContext] and must return
/// `true` to allow the step. It runs on the Program message turn immediately
/// before dispatch, so a refusal prevents the action handler / fallback
/// message from being invoked at all. Policy is preflight only: earlier steps
/// in a batch that already dispatched are not rolled back, because TEA
/// `Cmd` effects are irreversible.
///
/// When no callback is configured, all `act` requests are denied; snapshot
/// reads remain available (already redacted by the registry).
///
/// {@category TUI}
typedef AgentAllow = bool Function(AgentPolicyContext context);

/// How a single agent step will be dispatched after resolution.
///
/// {@category TUI}
enum AgentRequestKind {
  /// A component-registered semantic action handler.
  semantic,

  /// A runtime built-in (`focus`, `press`, `type`) supported by the adapter.
  builtin,

  /// Explicit fallback injection of an ordinary [KeyMsg].
  keyFallback,

  /// Explicit fallback injection of an ordinary text (`PasteTextMsg`).
  textFallback,
}

/// Redacted context passed to [AgentAllow] before a step is dispatched.
///
/// Secret component state and labels are never included: only interaction-safe
/// metadata (canonical ref, kind, focused ref, action name) plus the
/// agent-supplied arguments / fallback payload. [toString] intentionally omits
/// argument values so accidental diagnostic logging cannot leak them.
///
/// {@category TUI}
final class AgentPolicyContext {
  /// Creates a policy context.
  const AgentPolicyContext({
    required this.kind,
    required this.action,
    this.componentRef,
    this.componentKind,
    this.focusedRef,
    this.args = const <String, Object?>{},
    this.keySpec,
    this.text,
  });

  /// Dispatch path this step will take if allowed.
  final AgentRequestKind kind;

  /// Action name from the agent step (for example `increment` or `key`).
  final String action;

  /// Canonical resolved component ref, when the step targets a component.
  final String? componentRef;

  /// Application-defined component kind, when resolved.
  final String? componentKind;

  /// Current focused component ref (also the fallback key/text recipient).
  final String? focusedRef;

  /// JSON-safe agent-supplied action arguments.
  final Map<String, Object?> args;

  /// Requested key specification for [AgentRequestKind.keyFallback].
  final String? keySpec;

  /// Requested text for [AgentRequestKind.textFallback].
  final String? text;

  @override
  String toString() =>
      'AgentPolicyContext(kind: ${kind.name}, action: $action, '
      'componentRef: $componentRef, componentKind: $componentKind, '
      'focusedRef: $focusedRef)';
}
