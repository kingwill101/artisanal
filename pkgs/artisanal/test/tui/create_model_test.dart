import 'package:artisanal/tui.dart';
import 'package:test/test.dart';

class _TickMsg extends Msg {
  const _TickMsg();
}

class _MutableCounter {
  var count = 0;
}

Future<void> _waitUntil(bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      throw StateError('Timed out waiting for condition');
    }
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

void main() {
  group('createModel immutable style', () {
    Model counter() => createModel<int>(
      initialState: () => 0,
      update: (count, msg) => switch (msg) {
        KeyMsg(key: Key(type: KeyType.up)) => (count + 1, null),
        KeyMsg(key: Key(type: KeyType.down)) => (count - 1, null),
        KeyMsg(key: Key(type: KeyType.runes, runes: [0x71])) => (
          count,
          Cmd.quit(),
        ),
        _ => (count, null),
      },
      view: (count) => 'count=$count',
    );

    test('init defaults to null and view renders initial state', () {
      final model = counter();
      expect(model.init(), isNull);
      expect(model.view(), 'count=0');
    });

    test('update returns fresh state and the same adapter identity', () {
      final model = counter();
      final (returned, cmd) = model.update(
        const KeyMsg(Key(KeyType.up)),
      );
      expect(returned, same(model));
      expect(cmd, isNull);
      expect(model.view(), 'count=1');

      model.update(const KeyMsg(Key(KeyType.down)));
      model.update(const KeyMsg(Key(KeyType.down)));
      expect(model.view(), 'count=-1');
    });

    test('q produces a quit command', () {
      final model = counter();
      final (_, cmd) = model.update(
        const KeyMsg(Key(KeyType.runes, runes: [0x71])),
      );
      expect(cmd, isNotNull);
    });

    test('factory creates independent state per model', () {
      final a = counter();
      final b = counter();
      a.update(const KeyMsg(Key(KeyType.up)));
      expect(a.view(), 'count=1');
      expect(b.view(), 'count=0');
    });
  });

  group('createModel mutable style', () {
    test('mutate-and-return-same-state delegation works', () {
      final model = createModel<_MutableCounter>(
        initialState: _MutableCounter.new,
        update: (state, msg) {
          if (msg is _TickMsg) state.count++;
          return (state, null);
        },
        view: (state) => 'ticks=${state.count}',
      );
      model.update(const _TickMsg());
      model.update(const _TickMsg());
      expect(model.view(), 'ticks=2');
    });

    test('separate models do not share mutable state from the factory', () {
      Model make() => createModel<_MutableCounter>(
        initialState: _MutableCounter.new,
        update: (state, msg) {
          if (msg is _TickMsg) state.count++;
          return (state, null);
        },
        view: (state) => '${state.count}',
      );
      final a = make();
      final b = make();
      a.update(const _TickMsg());
      expect(a.view(), '1');
      expect(b.view(), '0');
    });
  });

  group('createModel lifecycle hooks', () {
    test('init receives the initial state and its cmd is returned', () {
      final seen = <int>[];
      final model = createModel<int>(
        initialState: () => 41,
        init: (state) {
          seen.add(state);
          return Cmd.tick(const Duration(seconds: 1), (_) => const _TickMsg());
        },
        update: (state, msg) => (state, null),
        view: (state) => '$state',
      );
      expect(model.init(), isNotNull);
      expect(seen, [41]);
    });

    test('frame tick and render metrics flags are exposed', () {
      final model = createModel<int>(
        initialState: () => 0,
        update: (state, msg) => (state, null),
        view: (state) => '$state',
        wantsFrameTicks: true,
        wantsRenderMetrics: true,
      );
      expect(model, isA<FrameTickModel>());
      expect((model as FrameTickModel).wantsFrameTicks, isTrue);
      expect(model, isA<RenderMetricsModel>());
      expect((model as RenderMetricsModel).wantsRenderMetrics, isTrue);

      final plain = createModel<int>(
        initialState: () => 0,
        update: (state, msg) => (state, null),
        view: (state) => '$state',
      );
      expect((plain as FrameTickModel).wantsFrameTicks, isFalse);
      expect((plain as RenderMetricsModel).wantsRenderMetrics, isFalse);
    });

    test('onReassemble receives the current state', () {
      final seen = <int>[];
      final model = createModel<int>(
        initialState: () => 1,
        update: (state, msg) => (state + 1, null),
        view: (state) => '$state',
        onReassemble: seen.add,
      );
      model.update(const _TickMsg());
      (model as ReassemblableModel).reassemble();
      expect(seen, [2]);
    });
  });

  group('createModel motions', () {
    test('MotionTickMsg routes to the matching ticker and advances it', () {
      final ticker = MotionTicker(SpringMotion(value: 0));
      final model = createModel<MotionTicker>(
        initialState: () => ticker,
        motions: (state) => [state],
        update: (state, msg) => (state, null),
        view: (state) => 'value=${state.motion.value.toStringAsFixed(2)}',
      );

      final startCmd = ticker.to(1);
      expect(startCmd, isNotNull);
      final t0 = DateTime(2026, 1, 1, 12);
      final (_, firstCmd) = model.update(MotionTickMsg(ticker.id, t0));
      expect(firstCmd, isNotNull);
      final (_, secondCmd) = model.update(
        MotionTickMsg(ticker.id, t0.add(const Duration(milliseconds: 100))),
      );
      expect(secondCmd, isNotNull);
      expect(ticker.motion.value, greaterThan(0));
      expect(model.view(), startsWith('value=0.'));
    });

    test('foreign MotionTickMsg falls through to update', () {
      final ticker = MotionTicker(SpringMotion(value: 0));
      var updateCalls = 0;
      final model = createModel<MotionTicker>(
        initialState: () => ticker,
        motions: (state) => [state],
        update: (state, msg) {
          updateCalls++;
          return (state, null);
        },
        view: (state) => 'idle',
      );
      model.update(MotionTickMsg(Object(), DateTime(2026, 1, 1, 12)));
      expect(updateCalls, 1);
    });

    test('settled ticker returns no further tick command', () {
      final ticker = MotionTicker(TransitionMotion(value: 0));
      final model = createModel<MotionTicker>(
        initialState: () => ticker,
        motions: (state) => [state],
        update: (state, msg) => (state, null),
        view: (state) => '${state.motion.value}',
      );
      // Already at target: handleTick reports settled (null command).
      final (_, cmd) = model.update(
        MotionTickMsg(ticker.id, DateTime(2026, 1, 1, 12)),
      );
      expect(cmd, isNull);
    });
  });

  group('createModel in runProgram', () {
    test('drives a full program from injected key bytes to quit', () async {
      // Rune keys ('a' increments, 'q' quits) drive deterministic decoding.
      // State transitions are recorded in update because the diff renderer
      // never emits whole view strings contiguously.
      final seen = <int>[];
      final backend = EmbeddedTerminalBackend(output: (_) {});
      final model = createModel<int>(
        initialState: () => 0,
        update: (count, msg) {
          final result = switch (msg) {
            KeyMsg(key: Key(type: KeyType.runes, runes: [0x71])) => (
              count,
              Cmd.quit(),
            ),
            KeyMsg(key: Key(type: KeyType.runes, runes: [0x61])) => (
              count + 1,
              null,
            ),
            _ => (count, null),
          };
          seen.add(result.$1);
          return result;
        },
        view: (count) => 'count=$count',
      );

      final runFuture = runProgram(
        model,
        legacyOptions: const ProgramOptions(altScreen: false, frameTick: false),
        host: ProgramHost.backend(backend),
      );

      await _waitUntil(() => backend.isRawMode);
      backend.addInput([0x61]); // 'a' increments
      await _waitUntil(() => seen.contains(1));
      backend.addInput([0x71]); // q
      await runFuture;
      expect(seen.first, 0);
      expect(seen.last, 1);
    });
  });
}
