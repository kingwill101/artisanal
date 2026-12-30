import 'package:artisanal/behaviors.dart';
import 'package:artisanal/runtime.dart' show Cmd, KeyMsg, Msg, MouseMsg;
import 'package:artisanal/terminal.dart' show Key, KeyType;
import 'package:test/test.dart';

class _RecordingBehavior implements KeyHandling {
  _RecordingBehavior(this.name, this.log, {this.result = const Bubble()});

  final String name;
  final List<String> log;
  final DispatchResult result;

  @override
  DispatchResult onKey(KeyMsg msg, BehaviorContext context) {
    log.add(name);
    return result;
  }
}

class _ExplicitOrderHost {
  _ExplicitOrderHost(this.behaviors, this.log);

  /// Host-owned explicit list, ordered innermost first.
  final List<Object> behaviors;
  final List<String> log;

  DispatchResult dispatchKey(KeyMsg msg, BehaviorContext context) {
    for (final behavior in behaviors) {
      if (behavior is KeyHandling) {
        final result = behavior.onKey(msg, context);
        if (result is Handled) return result;
      }
    }
    return const Bubble();
  }
}

class _RecordingContext implements BehaviorContext {
  @override
  String get ownerId => 'contract-host';

  @override
  bool get isFocused => true;

  @override
  BehaviorLayout? get layout => const BehaviorLayout(width: 80, height: 24);

  bool rebuilt = false;
  bool repainted = false;
  int captured = 0;
  int released = 0;
  final List<Object> pushed = <Object>[];
  final List<Object> popped = <Object>[];
  final List<BehaviorEffect> effects = <BehaviorEffect>[];
  String? focusedId;
  final List<String?> focusRequests = <String?>[];

  @override
  LayerHost? get layerHost => null;

  @override
  String? get currentFocus => focusedId;

  @override
  bool requestFocus(String focusId) {
    focusRequests.add(focusId);
    final changed = focusedId != focusId;
    focusedId = focusId;
    return changed;
  }

  @override
  bool restoreFocus(String? focusId) {
    focusRequests.add(focusId);
    final changed = focusedId != focusId;
    focusedId = focusId;
    return changed;
  }

  @override
  void requestRebuild() {
    rebuilt = true;
  }

  @override
  void requestRepaint() {
    repainted = true;
  }

  @override
  void capturePointer() {
    captured++;
  }

  @override
  void releasePointer() {
    released++;
  }

  @override
  void pushLayer(Object layer) {
    pushed.add(layer);
  }

  @override
  void popLayer(Object layer) {
    popped.add(layer);
  }

  @override
  void emit(Msg message) {
    effects.add(Emit(message));
  }

  @override
  void run(Cmd command) {
    effects.add(Run(command));
  }
}

void main() {
  group('Behavior contract', () {
    test('DispatchResult separates Handled effects from Bubble', () {
      const bubble = Bubble();
      const handled = Handled();
      const effect = Emit(_TestMsg());
      final run = Run(Cmd.none());
      final withEffects = Handled(effects: <BehaviorEffect>[effect, run]);

      expect(bubble, isA<DispatchResult>());
      expect(bubble.isHandled, isFalse);
      expect(handled.isHandled, isTrue);
      expect(handled.effects, isEmpty);
      expect(withEffects.effects, <BehaviorEffect>[effect, run]);
    });

    test('BehaviorLayout is a value type with optional page size', () {
      const a = BehaviorLayout(width: 80, height: 24, pageSize: 10);
      const b = BehaviorLayout(width: 80, height: 24, pageSize: 10);
      const c = BehaviorLayout(width: 80, height: 24);

      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(c));
      expect(c.pageSize, isNull);
    });

    test('context services are per-dispatch and capability-explicit', () {
      final context = _RecordingContext();
      final message = _TestMsg();
      final command = Cmd.none();

      context
        ..requestRebuild()
        ..requestRepaint()
        ..capturePointer()
        ..releasePointer()
        ..pushLayer('layer')
        ..popLayer('layer')
        ..requestFocus('field')
        ..restoreFocus('app')
        ..emit(message)
        ..run(command);

      expect(context.rebuilt, isTrue);
      expect(context.repainted, isTrue);
      expect(context.captured, 1);
      expect(context.released, 1);
      expect(context.pushed, <Object>['layer']);
      expect(context.popped, <Object>['layer']);
      expect(context.currentFocus, 'app');
      expect(context.focusRequests, <String?>['field', 'app']);
      expect(context.layerHost, isNull);
      expect(context.effects, hasLength(2));
      expect((context.effects[0] as Emit).message, same(message));
      expect((context.effects[1] as Run).command, same(command));
    });

    test('explicit host ordering dispatches innermost first and stops', () {
      final log = <String>[];
      final context = _RecordingContext();
      final message = const KeyMsg(Key(KeyType.down));

      final host = _ExplicitOrderHost(<Object>[
        _RecordingBehavior('inner', log),
        _RecordingBehavior('middle', log, result: const Handled()),
        _RecordingBehavior('outer', log, result: const Handled()),
      ], log);

      final result = host.dispatchKey(message, context);
      expect(result, isA<Handled>());
      expect(log, <String>['inner', 'middle']);

      log.clear();
      final outerFirst = _ExplicitOrderHost(<Object>[
        _RecordingBehavior('outer', log, result: const Handled()),
        _RecordingBehavior('inner', log),
      ], log);
      expect(outerFirst.dispatchKey(message, context), isA<Handled>());
      expect(log, <String>['outer']);
    });

    test('all behaviors bubble when no capability handles the event', () {
      final log = <String>[];
      final context = _RecordingContext();
      final host = _ExplicitOrderHost(<Object>[
        _RecordingBehavior('inner', log),
        Object(),
        _RecordingBehavior('outer', log),
      ], log);

      expect(
        host.dispatchKey(const KeyMsg(Key(KeyType.down)), context),
        isA<Bubble>(),
      );
      expect(log, <String>['inner', 'outer']);
    });

    test('holds all capability interfaces without a universal base', () {
      final behavior = _AllCapabilities();
      final context = _RecordingContext();

      expect(behavior, isA<KeyHandling>());
      expect(behavior, isA<PointerHandling>());
      expect(behavior, isA<MessageHandling>());
      expect(behavior, isA<LayoutAware>());
      expect(behavior, isA<FrameAware>());
      expect(behavior, isA<DisposableBehavior>());
      expect(behavior.disposed, isFalse);
      behavior.dispose();
      expect(behavior.disposed, isTrue);
      expect(context.ownerId, 'contract-host');
    });
  });
}

class _TestMsg extends Msg {
  const _TestMsg();
}

class _AllCapabilities
    implements
        KeyHandling,
        PointerHandling,
        MessageHandling,
        LayoutAware,
        FrameAware,
        DisposableBehavior {
  bool disposed = false;

  @override
  DispatchResult onKey(KeyMsg msg, BehaviorContext context) => const Bubble();

  @override
  DispatchResult onPointer(MouseMsg msg, BehaviorContext context) =>
      const Bubble();

  @override
  DispatchResult onMessage(Msg msg, BehaviorContext context) => const Bubble();

  @override
  void onLayout(BehaviorLayout layout, BehaviorContext context) {}

  @override
  void onFrame(Duration delta, BehaviorContext context) {}

  @override
  void dispose() {
    disposed = true;
  }
}
