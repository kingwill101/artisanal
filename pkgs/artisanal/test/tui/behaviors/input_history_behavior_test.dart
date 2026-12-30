import 'package:artisanal/behaviors.dart';
import 'package:artisanal/runtime.dart' show Cmd, KeyMsg, Msg;
import 'package:artisanal/terminal.dart' show Key, KeyType;
import 'package:test/test.dart';

class _FakeContext implements BehaviorContext {
  _FakeContext({this.isFocused = true});

  @override
  String get ownerId => 'input-history-test';

  @override
  bool isFocused;

  @override
  BehaviorLayout? get layout => null;

  int rebuildCount = 0;
  final List<Msg> emitted = <Msg>[];

  @override
  void requestRebuild() {
    rebuildCount++;
  }

  @override
  void requestRepaint() {}

  @override
  void capturePointer() {}

  @override
  void releasePointer() {}

  @override
  void pushLayer(Object layer) {}

  @override
  void popLayer(Object layer) {}

  // Layer/focus capabilities (popup stack): not provided by this fake.
  @override
  LayerHost? get layerHost => null;

  @override
  String? get currentFocus => throw UnsupportedError('no focus registry');

  @override
  bool requestFocus(String focusId) =>
      throw UnsupportedError('no focus registry');

  @override
  bool restoreFocus(String? focusId) =>
      throw UnsupportedError('no focus registry');

  @override
  void emit(Msg message) {
    emitted.add(message);
  }

  @override
  void run(Cmd command) {}
}

InputHistoryChangedMsg? _changed(DispatchResult result) {
  if (result is Bubble) return null;
  final effects = (result as Handled).effects;
  if (effects.isEmpty) return null;
  expect(effects, hasLength(1));
  final effect = effects.single;
  expect(effect, isA<Emit>());
  final message = (effect as Emit).message;
  expect(message, isA<InputHistoryChangedMsg>());
  return message as InputHistoryChangedMsg;
}

void main() {
  group('InputHistoryBehavior navigation and draft', () {
    test('navigates oldest/newest and restores the captured draft', () {
      var currentText = 'draft';
      final behavior = InputHistoryBehavior(
        entries: const <String>['first', 'second'],
        currentText: () => currentText,
      );
      final context = _FakeContext();

      final newest = behavior.onKey(const KeyMsg(Key(KeyType.up)), context);
      var message = _changed(newest)!;
      expect(message.text, 'second');
      expect(message.index, 1);
      currentText = message.text;
      expect(behavior.activeIndex, 1);
      expect(behavior.draft, 'draft');

      final older = behavior.onKey(const KeyMsg(Key(KeyType.up)), context);
      message = _changed(older)!;
      expect(message.text, 'first');
      expect(message.index, 0);
      currentText = message.text;
      expect(behavior.activeIndex, 0);

      final oldestAgain = behavior.onKey(
        const KeyMsg(Key(KeyType.up)),
        context,
      );
      expect(oldestAgain, isA<Handled>());
      expect(_changed(oldestAgain), isNull);
      expect(behavior.activeIndex, 0);

      final newer = behavior.onKey(const KeyMsg(Key(KeyType.down)), context);
      message = _changed(newer)!;
      expect(message.text, 'second');
      expect(message.index, 1);
      currentText = message.text;

      final restored = behavior.onKey(const KeyMsg(Key(KeyType.down)), context);
      message = _changed(restored)!;
      expect(message.text, 'draft');
      expect(message.index, isNull);
      expect(behavior.activeIndex, isNull);
      expect(behavior.draft, 'draft');

      expect(
        behavior.onKey(const KeyMsg(Key(KeyType.down)), context),
        isA<Bubble>(),
      );
    });

    test('down bubbles at draft and up bubbles with empty history', () {
      final behavior = InputHistoryBehavior(
        entries: const <String>['first'],
        currentText: () => 'draft',
      );
      final context = _FakeContext();

      expect(
        behavior.onKey(const KeyMsg(Key(KeyType.down)), context),
        isA<Bubble>(),
      );
      expect(
        behavior.onKey(const KeyMsg(Key(KeyType.up, shift: true)), context),
        isA<Bubble>(),
      );
      expect(
        behavior.onKey(const KeyMsg(Key(KeyType.left)), context),
        isA<Bubble>(),
      );

      final empty = InputHistoryBehavior();
      expect(
        empty.onKey(const KeyMsg(Key(KeyType.up)), context),
        isA<Bubble>(),
      );
      expect(empty.previous(context), isA<Bubble>());
    });

    test(
      'draft capture uses empty default when no text reader is supplied',
      () {
        final behavior = InputHistoryBehavior(entries: const <String>['only']);
        final context = _FakeContext();

        expect(_changed(behavior.previous(context))!.text, 'only');
        final restored = behavior.next(context);
        expect(_changed(restored)!.text, '');
        expect(behavior.activeIndex, isNull);
      },
    );

    test('host text drift resets browsing and becomes the new draft', () {
      var currentText = 'draft';
      final behavior = InputHistoryBehavior(
        entries: const <String>['first', 'second'],
        currentText: () => currentText,
      );
      final context = _FakeContext();

      behavior.previous(context);
      expect(behavior.activeIndex, 1);
      expect(behavior.draft, 'draft');

      currentText = 'second edited';
      final up = behavior.previous(context);
      expect(_changed(up)!.text, 'second');
      expect(behavior.activeIndex, 1);
      expect(behavior.draft, 'second edited');

      currentText = 'typed';
      expect(
        behavior.onKey(const KeyMsg(Key(KeyType.down)), context),
        isA<Bubble>(),
      );
      expect(behavior.activeIndex, isNull);
      expect(behavior.draft, 'typed');
    });

    test('unfocused bubbles and programmatic previous/next respect focus', () {
      final behavior = InputHistoryBehavior(entries: const <String>['a']);
      final context = _FakeContext(isFocused: false);

      expect(
        behavior.onKey(const KeyMsg(Key(KeyType.up)), context),
        isA<Bubble>(),
      );
      expect(behavior.previous(context), isA<Bubble>());
    });
  });

  group('InputHistoryBehavior entries and lifecycle', () {
    test('record clears browsing and resets the draft', () {
      final behavior = InputHistoryBehavior(
        entries: const <String>['one'],
        currentText: () => 'draft',
      );
      final context = _FakeContext();

      behavior.previous(context);
      expect(behavior.activeIndex, 0);
      behavior.record('two');
      expect(behavior.entries, <String>['one', 'two']);
      expect(behavior.activeIndex, isNull);
      expect(behavior.draft, '');
    });

    test('maxEntries drops oldest entries', () {
      final behavior = InputHistoryBehavior(
        entries: const <String>['a', 'b'],
        maxEntries: 2,
      );
      behavior.record('c');
      expect(behavior.entries, <String>['b', 'c']);
      expect(behavior.maxEntries, 2);
      expect(
        () => InputHistoryBehavior(maxEntries: 0),
        throwsA(isA<AssertionError>()),
      );
    });

    test('replaceEntries and clear reset browsing state', () {
      final behavior = InputHistoryBehavior(
        entries: const <String>['a'],
        currentText: () => 'draft',
      );
      final context = _FakeContext();
      behavior.previous(context);

      behavior.replaceEntries(const <String>['x', 'y']);
      expect(behavior.entries, <String>['x', 'y']);
      expect(behavior.activeIndex, isNull);
      expect(behavior.draft, '');

      behavior.previous(context);
      expect(behavior.activeIndex, 1);
      behavior.clear();
      expect(behavior.entries, isEmpty);
      expect(behavior.activeIndex, isNull);
      expect(behavior.draft, '');
    });

    test('dispose is idempotent and disables navigation', () {
      final behavior = InputHistoryBehavior(entries: const <String>['a']);
      final context = _FakeContext();
      behavior.previous(context);
      behavior.dispose();
      behavior.dispose();
      expect(behavior.isDisposed, isTrue);
      expect(behavior.activeIndex, isNull);
      expect(
        behavior.onKey(const KeyMsg(Key(KeyType.up)), context),
        isA<Bubble>(),
      );
      behavior.record('ignored');
      expect(behavior.entries, <String>['a']);
    });

    test('InputHistoryChangedMsg is a value type', () {
      const message = InputHistoryChangedMsg(text: 'x', index: 1);
      expect(message, const InputHistoryChangedMsg(text: 'x', index: 1));
      expect(message.hashCode, isNot(0));
      expect(message.toString(), contains('InputHistoryChangedMsg'));
    });
  });
}
