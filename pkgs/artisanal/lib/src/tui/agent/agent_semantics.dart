import '../msg.dart';
import 'agent_dto.dart';
import 'agent_registry.dart';

/// Optional callback for the `focus` built-in semantic action.
///
/// Returns `true` when the adapter handled the focus request. Returning
/// `false` reports the built-in as unsupported for that component.
typedef AgentFocusHandler = bool Function(String ref);

/// Optional callback for the `press` built-in semantic action.
typedef AgentPressHandler = bool Function(String ref);

/// Optional callback for the `type` built-in semantic action.
typedef AgentTypeHandler = bool Function(String ref, String text);

/// Application-supplied seam between the agent runtime and an app's semantic
/// tree.
///
/// `artisanal` deliberately ships no widget-framework dependency: apps (or a
/// future `artisanal_widgets` bridge) implement this adapter or use the
/// built-in [AgentSemantics] registry wrapper. Snapshot reads must be
/// side-effect free; the runtime calls [snapshot] for `snapshot` requests and
/// to build fresh results after actions without touching the TEA model.
///
/// `focus`, `press`, and `type` are optional built-ins. When an adapter does
/// not support one, it is reported as unsupported instead of falling back to
/// key injection silently; agents must explicitly request `key` / `text`
/// fallback steps.
///
/// {@category TUI}
abstract class AgentSemanticsAdapter {
  /// Builds a redacted snapshot of the current semantic tree.
  AgentSnapshot snapshot();

  /// Whether a semantic action handler is registered for [ref]/[action].
  bool supportsAction(String ref, String action);

  /// Invokes the registered semantic action handler.
  ///
  /// Called only after policy approval. Implementations may throw on invalid
  /// arguments; the runtime turns that into a failed result without echoing
  /// the exception message (which could contain secret values).
  AgentChange? performAction(
    String ref,
    String action,
    Map<String, Object?> args,
  );

  /// Whether the `focus` built-in is supported.
  bool get supportsFocus => false;

  /// Handles the `focus` built-in; returns whether it was handled.
  bool focus(String ref) => false;

  /// Whether the `press` built-in is supported.
  bool get supportsPress => false;

  /// Handles the `press` built-in; returns whether it was handled.
  bool press(String ref) => false;

  /// Whether the `type` built-in is supported.
  bool get supportsType => false;

  /// Handles the `type` built-in; returns whether it was handled.
  bool type(String ref, String text) => false;

  /// Binds the Program's ordinary message dispatcher for semantic handlers.
  ///
  /// Default is a no-op for custom adapters that do not need TEA dispatch.
  void bindDispatch(void Function(Msg msg) dispatch) {}
}

/// Default [AgentSemanticsAdapter] backed by an [AgentRegistry].
///
/// Apps register component snapshot data and named action handlers together on
/// [AgentComponentRegistration]. Handlers that need to change TEA state call
/// [dispatch], which Program binds to `Program.send`; the model's `update`
/// remains the sole transition boundary and returned `Cmd`s execute normally.
///
/// Applications register components explicitly in this slice; universal
/// bubble/widget auto-registration is deferred to a widget-framework bridge so
/// `artisanal` keeps no `artisanal_widgets` dependency.
///
/// ```dart
/// final semantics = AgentSemantics()..focusedRef = 'counter';
/// semantics.register(
///   AgentComponentRegistration(
///     ref: 'counter',
///     kind: 'counter',
///     label: 'Counter',
///     state: {'count': 0},
///     actions: ['increment'],
///     actionHandlers: {
///       'increment': (args) {
///         semantics.dispatch(const IncrementMsg());
///         return const AgentChange(ref: 'counter', action: 'increment');
///       },
///     },
///   ),
/// );
/// ```
///
/// {@category TUI}
final class AgentSemantics extends AgentSemanticsAdapter {
  /// Creates semantics backed by [registry] (or a fresh registry).
  AgentSemantics({AgentRegistry? registry})
    : registry = registry ?? AgentRegistry();

  /// Registry holding component snapshot data and action handlers.
  final AgentRegistry registry;

  /// Stable ref of the focused component, or `null` when none is focused.
  String? focusedRef;

  /// App-supplied safe screen text included in snapshots.
  String screenText = '';

  /// Optional provider for safe screen text (takes precedence over
  /// [screenText] when set).
  String Function()? screenTextProvider;

  /// Optional `focus` built-in implementation.
  AgentFocusHandler? onFocus;

  /// Optional `press` built-in implementation.
  AgentPressHandler? onPress;

  /// Optional `type` built-in implementation.
  AgentTypeHandler? onType;

  void Function(Msg msg)? _dispatch;

  /// Binds the Program message dispatcher used by semantic handlers.
  @override
  void bindDispatch(void Function(Msg msg) dispatch) {
    _dispatch = dispatch;
  }

  /// Enqueues an ordinary TEA message from a semantic action handler.
  ///
  /// Throws [StateError] when no Program is bound (for example a handler
  /// invoked in a unit test without a runtime).
  void dispatch(Msg msg) {
    final dispatch = _dispatch;
    if (dispatch == null) {
      throw StateError(
        'AgentSemantics.dispatch called before binding to a running Program',
      );
    }
    dispatch(msg);
  }

  /// Registers a component with the backing registry.
  void register(AgentComponentRegistration registration) =>
      registry.register(registration);

  /// Replaces an existing component registration.
  void update(AgentComponentRegistration registration) =>
      registry.update(registration);

  /// Removes a component registration.
  bool unregister(String ref) => registry.unregister(ref);

  @override
  AgentSnapshot snapshot() => registry.snapshot(
    focusedRef: focusedRef,
    screenText: screenTextProvider?.call() ?? screenText,
  );

  @override
  bool supportsAction(String ref, String action) =>
      registry.lookup(ref)?.actionHandlers.containsKey(action) ?? false;

  @override
  AgentChange? performAction(
    String ref,
    String action,
    Map<String, Object?> args,
  ) {
    final handler = registry.lookup(ref)?.actionHandlers[action];
    if (handler == null) {
      throw StateError('No semantic action handler registered');
    }
    return handler(args);
  }

  @override
  bool get supportsFocus => onFocus != null;

  @override
  bool focus(String ref) => onFocus?.call(ref) ?? false;

  @override
  bool get supportsPress => onPress != null;

  @override
  bool press(String ref) => onPress?.call(ref) ?? false;

  @override
  bool get supportsType => onType != null;

  @override
  bool type(String ref, String text) => onType?.call(ref, text) ?? false;
}
