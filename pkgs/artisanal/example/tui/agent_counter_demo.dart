import 'package:artisanal/tui.dart';

/// Requests a counter increment from a TEA message (used by agent handlers,
/// built-ins, and key fallback paths alike).
class IncrementCountMsg extends Msg {
  /// Creates an increment message.
  const IncrementCountMsg([this.by = 1]);

  /// Amount to add.
  final int by;
}

/// Requests a counter decrement.
class DecrementCountMsg extends Msg {
  /// Creates a decrement message.
  const DecrementCountMsg([this.by = 1]);

  /// Amount to subtract.
  final int by;
}

/// Follow-up message produced by the Cmd returned from count transitions.
class CountCommittedMsg extends Msg {
  /// Creates a commit notification.
  const CountCommittedMsg(this.count);

  /// Count that was committed.
  final int count;
}

/// Minimal end-to-end counter app that registers itself as an agent component.
///
/// Snapshot state is projected into [AgentSemantics.registry] at the TEA update
/// boundary. Semantic handlers dispatch ordinary messages through
/// [AgentSemantics.dispatch] (bound to `Program.send`), so `update` remains the
/// sole state transition and returned `Cmd`s execute normally.
class AgentCounterModel extends Model {
  AgentCounterModel._(this.semantics, this.count, this.commits);

  /// Builds the counter and registers its semantic component.
  factory AgentCounterModel({AgentSemantics? semantics}) {
    final resolved = semantics ?? AgentSemantics();
    resolved.focusedRef = 'counter';
    final model = AgentCounterModel._(resolved, 0, 0);
    model._installSemantics();
    return model;
  }

  /// Shared semantic adapter for this app.
  final AgentSemantics semantics;

  /// Current counter value.
  final int count;

  /// Number of `Cmd` completions observed (proves returned Cmds execute).
  final int commits;

  void _installSemantics() {
    // Built-in `press` maps to the same TEA increment message; `focus` is
    // acknowledged for the single component. `type` is intentionally not
    // implemented so unsupported built-ins report unsupported.
    semantics.onFocus = (ref) => ref == 'counter';
    semantics.onPress = (ref) {
      if (ref != 'counter') return false;
      semantics.dispatch(const IncrementCountMsg());
      return true;
    };
    _syncRegistration();
  }

  void _syncRegistration() {
    final registration = AgentComponentRegistration(
      ref: 'counter',
      kind: 'counter',
      label: 'Counter',
      state: <String, Object?>{'count': count},
      actions: const <String>['increment', 'decrement'],
      actionHandlers: <String, AgentActionHandler>{
        'increment': (args) {
          semantics.dispatch(IncrementCountMsg(_intArg(args, 'by', 1)));
          return const AgentChange(ref: 'counter', action: 'increment');
        },
        'decrement': (args) {
          semantics.dispatch(DecrementCountMsg(_intArg(args, 'by', 1)));
          return const AgentChange(ref: 'counter', action: 'decrement');
        },
      },
    );
    if (semantics.registry.lookup('counter') == null) {
      semantics.registry.register(registration);
    } else {
      semantics.registry.update(registration);
    }
    semantics.screenText = 'Counter: $count';
  }

  int _intArg(Map<String, Object?> args, String name, int fallback) {
    final value = args[name];
    if (value == null) return fallback;
    if (value is int) return value;
    if (value is num) return value.toInt();
    throw ArgumentError('Expected integer argument $name');
  }

  AgentCounterModel _withCount(int next) {
    final nextModel = AgentCounterModel._(semantics, next, commits);
    nextModel._syncRegistration();
    return nextModel;
  }

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    return switch (msg) {
      IncrementCountMsg(:final by) => (
        _withCount(count + by),
        Cmd.message(CountCommittedMsg(count + by)),
      ),
      DecrementCountMsg(:final by) => (
        _withCount(count - by),
        Cmd.message(CountCommittedMsg(count - by)),
      ),
      CountCommittedMsg() => (
        AgentCounterModel._(semantics, count, commits + 1),
        null,
      ),
      KeyMsg(key: Key(type: KeyType.runes, runes: [0x2B])) => (
        _withCount(count + 1),
        Cmd.message(CountCommittedMsg(count + 1)),
      ),
      KeyMsg(key: Key(type: KeyType.runes, runes: [0x2D])) => (
        _withCount(count - 1),
        Cmd.message(CountCommittedMsg(count - 1)),
      ),
      KeyMsg(key: Key(type: KeyType.runes, runes: [0x71])) => (
        this,
        Cmd.quit(),
      ),
      PasteTextMsg(:final content) => switch (int.tryParse(content.trim())) {
        final parsed? => (
          _withCount(parsed),
          Cmd.message(CountCommittedMsg(parsed)),
        ),
        null => (this, null),
      },
      _ => (this, null),
    };
  }

  @override
  String view() => 'Counter: $count\nCommits: $commits\n';
}

Future<void> main() async {
  final model = AgentCounterModel();
  await runProgram(
    model,
    options: [
      .agent(
        AgentOptions(
          name: 'artisanal-agent-counter',
          semantics: model.semantics,
          // Snapshot reads are always allowed (redacted). Acts are opt-in:
          // only semantic/built-in actions targeting the counter component pass.
          allow: (context) =>
              context.componentRef == 'counter' &&
              (context.kind == AgentRequestKind.semantic ||
                  context.kind == AgentRequestKind.builtin),
        ),
      ),
    ],
  );
}
