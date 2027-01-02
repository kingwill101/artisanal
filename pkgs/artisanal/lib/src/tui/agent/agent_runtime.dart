import 'dart:async';

import '../key.dart' show Key;
import '../key_binding.dart' show tryParseShortcutKey;
import '../msg.dart';
import 'agent_dto.dart';
import 'agent_policy.dart';
import 'agent_request.dart';
import 'agent_semantics.dart';

/// Raised when the agent runtime is stopped or not attached to a running
/// Program.
///
/// {@category TUI}
final class AgentRuntimeUnavailableException implements Exception {
  /// Creates an unavailable exception.
  const AgentRuntimeUnavailableException([
    this.message = 'Agent surface is not running',
  ]);

  /// Human-readable reason.
  final String message;

  @override
  String toString() => 'AgentRuntimeUnavailableException: $message';
}

/// Raised when a started agent request is lost (for example timed out).
///
/// Callers must report the outcome as unknown and must never replay the
/// request automatically; TEA `Cmd` effects may already have happened.
///
/// {@category TUI}
final class AgentUnknownOutcomeException implements Exception {
  /// Creates an unknown-outcome exception.
  const AgentUnknownOutcomeException([
    this.message =
        'Agent action outcome unknown (timed out); it was not replayed',
  ]);

  /// Human-readable reason.
  final String message;

  @override
  String toString() => 'AgentUnknownOutcomeException: $message';
}

/// Marker base for runtime-owned agent messages routed through the Program's
/// serialized message queue.
///
/// These are handled internally by [AgentRuntime.handleMessage] before filters
/// or `model.update`; they exist so snapshot/act requests share the same FIFO
/// ordering as terminal input without touching the model directly.
abstract class AgentRuntimeMessage extends Msg {
  const AgentRuntimeMessage();
}

final class _AgentSnapshotRequestMsg extends AgentRuntimeMessage {
  const _AgentSnapshotRequestMsg(this.completer);
  final Completer<AgentSnapshot> completer;
}

final class AgentActionMsg extends AgentRuntimeMessage {
  AgentActionMsg._(this._run);
  final _AgentBatchRun _run;
}

final class _AgentActContinueMsg extends AgentRuntimeMessage {
  const _AgentActContinueMsg(this.run);
  final _AgentBatchRun run;
}

final class _AgentBatchRun {
  _AgentBatchRun({
    required this.request,
    required this.completer,
    required this.gate,
  });

  final AgentActRequest request;
  final Completer<AgentResult> completer;
  final Completer<void> gate;
  final List<AgentChange> changes = <AgentChange>[];
  int index = 0;
  bool finished = false;

  /// Set when the caller's timeout fired; no further steps may execute.
  bool cancelled = false;
}

final class _StepOutcome {
  const _StepOutcome.success(this.change) : error = null;
  const _StepOutcome.failure(this.error) : change = null;

  final AgentChange? change;
  final String? error;
}

/// Program-attached agent request runtime.
///
/// Actions and snapshot reads are enqueued through the Program's message queue
/// as internal [AgentRuntimeMessage]s, so they serialize with terminal input
/// and with each other. Act batches are additionally serialized by a runtime
/// gate so steps from concurrent requests never interleave. Semantic handlers
/// drive state changes only by dispatching ordinary TEA messages through the
/// Program; `model.update` stays the sole transition boundary and returned
/// `Cmd`s execute normally.
///
/// Policy is checked synchronously before each step dispatches. A refusal
/// stops the remaining batch and returns completed changes plus a fresh
/// snapshot. There is no model rollback: TEA `Cmd` effects from already
/// dispatched steps are irreversible. Widget-focus restore is intentionally
/// omitted in this slice because mutating widget focus state from a policy
/// callback is not proven callback-safe; the adapter owns focus instead.
///
/// {@category TUI}
final class AgentRuntime {
  /// Creates a runtime attached to one Program.
  AgentRuntime({
    required this.adapter,
    required this.allow,
    required this.name,
    required this.actTimeout,
    required this.enqueueInternal,
    required this.dispatch,
    required this.isRunning,
  });

  /// Application semantic adapter used for snapshots and action dispatch.
  final AgentSemanticsAdapter adapter;

  /// Pre-dispatch policy; `null` denies all `act` steps.
  final AgentAllow? allow;

  /// Application name exposed to transport ping replies.
  final String name;

  /// Maximum wait for queued requests before reporting unknown outcome.
  final Duration actTimeout;

  /// Enqueues runtime-internal messages on the Program FIFO queue.
  final void Function(Msg msg) enqueueInternal;

  /// Enqueues ordinary TEA messages (semantic handler dispatch / fallbacks).
  final void Function(Msg msg) dispatch;

  /// Whether the owning Program is running.
  final bool Function() isRunning;

  Future<void> _actTail = Future<void>.value();
  final Set<_AgentBatchRun> _runs = <_AgentBatchRun>{};
  final Set<Completer<AgentSnapshot>> _pendingSnapshots =
      <Completer<AgentSnapshot>>{};
  bool _closed = false;

  /// Whether this runtime has been closed by Program cleanup.
  bool get isClosed => _closed;

  /// Reads the current snapshot through the Program queue.
  ///
  /// Snapshot handling only calls the semantic adapter's side-effect-free
  /// snapshot builder; it never invokes `model.update` or mutates the model.
  Future<AgentSnapshot> snapshot() {
    if (_closed) {
      return Future<AgentSnapshot>.error(
        const AgentRuntimeUnavailableException('Agent surface is stopped'),
      );
    }
    if (!isRunning()) {
      return Future<AgentSnapshot>.error(
        const AgentRuntimeUnavailableException(),
      );
    }
    final completer = Completer<AgentSnapshot>();
    _pendingSnapshots.add(completer);
    enqueueInternal(_AgentSnapshotRequestMsg(completer));
    return completer.future.timeout(
      actTimeout,
      onTimeout: () {
        _pendingSnapshots.remove(completer);
        throw const AgentUnknownOutcomeException(
          'Agent snapshot request timed out',
        );
      },
    );
  }

  /// Dispatches [request] through the Program queue.
  ///
  /// Batches are serialized against other act requests. A refusal or failure
  /// mid-batch stops execution and returns completed changes, the error, and a
  /// fresh snapshot. A timeout throws [AgentUnknownOutcomeException] and never
  /// replays the request.
  Future<AgentResult> act(AgentActRequest request) {
    if (_closed) {
      return Future<AgentResult>.error(
        const AgentRuntimeUnavailableException('Agent surface is stopped'),
      );
    }
    final completer = Completer<AgentResult>();
    final gate = Completer<void>();
    final previous = _actTail;
    _actTail = gate.future;
    _AgentBatchRun? pendingRun;
    var timedOutBeforeStart = false;
    unawaited(
      previous.then<void>(
        (_) {
          if (_closed || !isRunning()) {
            if (!completer.isCompleted) {
              completer.completeError(const AgentRuntimeUnavailableException());
            }
            if (!gate.isCompleted) gate.complete();
            return;
          }
          final run = _AgentBatchRun(
            request: request,
            completer: completer,
            gate: gate,
          );
          // The timeout may have fired while this batch waited for the gate.
          if (timedOutBeforeStart) run.cancelled = true;
          pendingRun = run;
          _runs.add(run);
          enqueueInternal(AgentActionMsg._(run));
        },
        onError: (Object _, StackTrace _) {
          if (!completer.isCompleted) {
            completer.completeError(const AgentRuntimeUnavailableException());
          }
          if (!gate.isCompleted) gate.complete();
        },
      ),
    );
    return completer.future.timeout(
      actTimeout,
      onTimeout: () {
        // Mark the batch cancelled so steps queued behind the timeout
        // never execute when the Program queue later drains them.
        timedOutBeforeStart = true;
        pendingRun?.cancelled = true;
        throw const AgentUnknownOutcomeException();
      },
    );
  }

  /// Handles runtime-owned messages from the Program message loop.
  ///
  /// Returns `true` when [msg] was an internal agent message and must not reach
  /// `model.update`.
  bool handleMessage(Msg msg) {
    if (msg is _AgentSnapshotRequestMsg) {
      _handleSnapshotRequest(msg);
      return true;
    }
    if (msg is AgentActionMsg) {
      _handleActStep(msg._run);
      return true;
    }
    if (msg is _AgentActContinueMsg) {
      _handleActStep(msg.run);
      return true;
    }
    return false;
  }

  /// Stops the runtime, resolving pending requests without replaying them.
  void close() {
    if (_closed) return;
    _closed = true;
    for (final pending in _pendingSnapshots.toList()) {
      if (!pending.isCompleted) {
        pending.completeError(
          const AgentRuntimeUnavailableException('Agent surface stopped'),
        );
      }
    }
    _pendingSnapshots.clear();
    for (final run in _runs.toList()) {
      if (!run.completer.isCompleted) {
        run.completer.complete(
          AgentResult(
            ok: false,
            error: 'Agent surface stopped; outcome unknown',
            changes: run.changes,
            snapshot: _safeSnapshot(),
          ),
        );
      }
      if (!run.gate.isCompleted) run.gate.complete();
    }
    _runs.clear();
  }

  void _handleSnapshotRequest(_AgentSnapshotRequestMsg msg) {
    if (msg.completer.isCompleted) return;
    _pendingSnapshots.remove(msg.completer);
    try {
      msg.completer.complete(adapter.snapshot());
    } catch (error, stackTrace) {
      msg.completer.completeError(error, stackTrace);
    }
  }

  void _handleActStep(_AgentBatchRun run) {
    if (run.finished) return;
    if (run.cancelled) {
      // Caller already timed out (outcome unknown): release the gate so
      // later batches proceed, but execute no further steps.
      _finishRun(
        run,
        AgentResult(
          ok: false,
          error: 'Agent act cancelled after timeout; outcome unknown',
          changes: run.changes,
          snapshot: _safeSnapshot(),
        ),
      );
      return;
    }
    try {
      final snapshot = adapter.snapshot();
      if (run.index >= run.request.steps.length) {
        _finishRun(
          run,
          AgentResult(ok: true, changes: run.changes, snapshot: snapshot),
        );
        return;
      }
      final step = run.request.steps[run.index];
      final outcome = _processStep(snapshot, step);
      final error = outcome.error;
      if (error != null) {
        // Stop at the first refusal/failure: report completed changes and a
        // fresh snapshot; never roll back already-dispatched TEA effects.
        _finishRun(
          run,
          AgentResult(
            ok: false,
            error: error,
            changes: run.changes,
            snapshot: adapter.snapshot(),
          ),
        );
        return;
      }
      final change = outcome.change;
      if (change != null) run.changes.add(change);
      run.index++;
      // Always take another queue turn before finishing: any messages the
      // handler dispatched (or fallback KeyMsg/text) were enqueued before this
      // continuation, so they update the model/registry first and the final
      // snapshot is fresh.
      enqueueInternal(_AgentActContinueMsg(run));
    } catch (error, stackTrace) {
      _failRun(run, error, stackTrace);
    }
  }

  _StepOutcome _processStep(AgentSnapshot snapshot, AgentStep step) {
    final action = step.action;
    final isKeyFallback = action == agentKeyFallbackAction;
    final isTextFallback = action == agentTextFallbackAction;
    final isTypeAction = action == 'type';
    final isFallbackName = isKeyFallback || isTextFallback || isTypeAction;

    AgentComponent? component;
    if (!(isFallbackName && step.ref.isEmpty)) {
      try {
        component = snapshot.resolve(step.ref);
      } on StateError catch (error) {
        // Explicit fallback steps may target the focused component, but still
        // work without one (key/text are global input injections).
        if (step.ref.isEmpty && isFallbackName) {
          component = null;
        } else {
          return _StepOutcome.failure(error.message);
        }
      }
    } else {
      final focusedRef = snapshot.focusedRef;
      if (focusedRef != null) {
        for (final candidate in snapshot.components) {
          if (!candidate.hidden && candidate.ref == focusedRef) {
            component = candidate;
            break;
          }
        }
      }
    }

    final AgentRequestKind kind;
    String? keySpec;
    String? text;
    Key? fallbackKey;

    if (component != null && adapter.supportsAction(component.ref, action)) {
      // Semantic handlers always win over reserved built-in / fallback names.
      kind = AgentRequestKind.semantic;
    } else if ((action == 'focus' || action == 'press' || action == 'type') &&
        component != null &&
        switch (action) {
          'focus' => adapter.supportsFocus,
          'press' => adapter.supportsPress,
          _ => adapter.supportsType,
        }) {
      if (action == 'type') {
        final rawText = step.args['text'];
        if (rawText is! String) {
          return const _StepOutcome.failure(
            'Agent action type requires args.text string',
          );
        }
        text = rawText;
      }
      kind = AgentRequestKind.builtin;
    } else if (action == 'focus' || action == 'press') {
      if (component == null) {
        return const _StepOutcome.failure(
          'Agent action requires a resolved component',
        );
      }
      return _StepOutcome.failure('Agent action not supported: $action');
    } else if (isKeyFallback) {
      final rawKey = step.args['key'];
      if (rawKey is! String || rawKey.isEmpty) {
        return const _StepOutcome.failure(
          'Agent key fallback requires args.key string',
        );
      }
      keySpec = rawKey;
      fallbackKey = tryParseShortcutKey(rawKey);
      if (fallbackKey == null) {
        return const _StepOutcome.failure(
          'Agent key fallback specification is not recognized',
        );
      }
      kind = AgentRequestKind.keyFallback;
    } else if (isTextFallback || isTypeAction) {
      // Explicit `text` fallback (and `type` when no built-in handler exists)
      // injects an ordinary text message only because the step asked for it.
      final rawText = step.args['text'];
      if (rawText is! String) {
        if (isTypeAction) {
          return const _StepOutcome.failure('Agent action not supported: type');
        }
        return const _StepOutcome.failure(
          'Agent text fallback requires args.text string',
        );
      }
      if (rawText.length > agentMaxFallbackTextLength) {
        return const _StepOutcome.failure(
          'Agent text fallback exceeds maximum length',
        );
      }
      text = rawText;
      kind = AgentRequestKind.textFallback;
    } else {
      return _StepOutcome.failure('Agent action not supported: $action');
    }

    final context = AgentPolicyContext(
      kind: kind,
      action: action,
      componentRef: component?.ref,
      componentKind: component?.kind,
      focusedRef: snapshot.focusedRef,
      args: step.args,
      keySpec: keySpec,
      text: text,
    );
    final allowCallback = allow;
    var allowed = false;
    if (allowCallback != null) {
      try {
        allowed = allowCallback(context);
      } catch (_) {
        // A throwing policy callback is a denial; never leak its message.
        allowed = false;
      }
    }
    if (!allowed) {
      return _StepOutcome.failure('Agent action refused by policy: $action');
    }

    switch (kind) {
      case AgentRequestKind.semantic:
        final ref = component!.ref;
        try {
          final change = adapter.performAction(ref, action, step.args);
          if (change == null) return const _StepOutcome.success(null);
          // Keep wire output valid (schema requires source == 'agent') while
          // preserving a handler-supplied change target/action when present.
          return _StepOutcome.success(
            AgentChange(
              ref: change.ref.isEmpty ? ref : change.ref,
              action: change.action.isEmpty ? action : change.action,
              source: AgentChange.agentSource,
            ),
          );
        } catch (error) {
          // Do not include error.toString(): app exceptions may embed secrets.
          return _StepOutcome.failure(
            'Agent action failed: ${error.runtimeType}',
          );
        }
      case AgentRequestKind.builtin:
        final ref = component!.ref;
        final bool handled;
        try {
          handled = switch (action) {
            'focus' => adapter.focus(ref),
            'press' => adapter.press(ref),
            _ => adapter.type(ref, text ?? ''),
          };
        } catch (error) {
          return _StepOutcome.failure(
            'Agent action failed: ${error.runtimeType}',
          );
        }
        if (!handled) {
          return _StepOutcome.failure('Agent action not supported: $action');
        }
        return _StepOutcome.success(AgentChange(ref: ref, action: action));
      case AgentRequestKind.keyFallback:
        dispatch(KeyMsg(fallbackKey!));
        return _StepOutcome.success(
          AgentChange(
            ref: component?.ref ?? snapshot.focusedRef ?? '',
            action: action,
          ),
        );
      case AgentRequestKind.textFallback:
        dispatch(PasteTextMsg(text ?? ''));
        return _StepOutcome.success(
          AgentChange(
            ref: component?.ref ?? snapshot.focusedRef ?? '',
            action: action,
          ),
        );
    }
  }

  void _finishRun(_AgentBatchRun run, AgentResult result) {
    if (run.finished) return;
    run.finished = true;
    _runs.remove(run);
    if (!run.completer.isCompleted) run.completer.complete(result);
    if (!run.gate.isCompleted) run.gate.complete();
  }

  void _failRun(_AgentBatchRun run, Object error, StackTrace stackTrace) {
    if (run.finished) return;
    run.finished = true;
    _runs.remove(run);
    if (!run.completer.isCompleted) {
      run.completer.completeError(error, stackTrace);
    }
    if (!run.gate.isCompleted) run.gate.complete();
  }

  AgentSnapshot _safeSnapshot() {
    try {
      return adapter.snapshot();
    } catch (_) {
      return AgentSnapshot(revision: 0);
    }
  }
}
