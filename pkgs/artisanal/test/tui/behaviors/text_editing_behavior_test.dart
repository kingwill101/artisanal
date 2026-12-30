import 'package:artisanal/behaviors.dart';
import 'package:artisanal/runtime.dart' show Cmd, KeyMsg, Msg;
import 'package:artisanal/terminal.dart' show Key, KeyType;
import 'package:test/test.dart';

class _RecordingBehaviorContext implements BehaviorContext {
  _RecordingBehaviorContext({this.isFocused = true});

  @override
  String get ownerId => 'text-editing-test';

  @override
  bool isFocused;

  @override
  BehaviorLayout? get layout => null;

  int rebuildCount = 0;
  int repaintCount = 0;
  final List<Msg> emitted = <Msg>[];
  final List<Cmd> commands = <Cmd>[];

  @override
  void requestRebuild() {
    rebuildCount++;
  }

  @override
  void requestRepaint() {
    repaintCount++;
  }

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
  void run(Cmd command) {
    commands.add(command);
  }
}

KeyMsg _key(
  KeyType type, {
  bool ctrl = false,
  bool alt = false,
  bool shift = false,
  bool meta = false,
  bool isRelease = false,
}) {
  return KeyMsg(
    Key(
      type,
      ctrl: ctrl,
      alt: alt,
      shift: shift,
      meta: meta,
      isRelease: isRelease,
    ),
  );
}

KeyMsg _char(
  String char, {
  bool ctrl = false,
  bool alt = false,
  bool shift = false,
}) {
  return KeyMsg(Key.char(char, ctrl: ctrl, alt: alt, shift: shift));
}

KeyMsg _text(String text) {
  return KeyMsg(Key(KeyType.runes, runes: text.runes.toList()));
}

List<BehaviorEffect> _effects(DispatchResult result) {
  expect(result, isA<Handled>());
  return (result as Handled).effects;
}

Msg? _emittedMessage(DispatchResult result) {
  final effects = _effects(result);
  if (effects.isEmpty) return null;
  expect(effects, hasLength(1));
  final effect = effects.single;
  expect(effect, isA<Emit>());
  return (effect as Emit).message;
}

void main() {
  group('TextEditingBehavior editing', () {
    test('inserts printable grapheme clusters and proposes state', () {
      final behavior = TextEditingBehavior();
      final context = _RecordingBehaviorContext();

      final result = behavior.onKey(_text('a'), context);
      final message = _emittedMessage(result) as TextChangedMsg;
      expect(message.text, 'a');
      expect(message.cursor, 1);
      expect(message.selectionBase, isNull);
      expect(message.selectionExtent, isNull);
      expect(behavior.text, 'a');
      expect(behavior.cursor, 1);
      expect(context.rebuildCount, 1);
      expect(context.emitted, isEmpty);

      final emoji = behavior.onKey(_text('👨‍👩‍👧‍👦'), context);
      expect((_emittedMessage(emoji) as TextChangedMsg).text, 'a👨‍👩‍👧‍👦');
      expect(behavior.length, 2);
      expect(behavior.graphemes, <String>['a', '👨‍👩‍👧‍👦']);

      final combining = behavior.onKey(_text('e\u0301'), context);
      expect(
        (_emittedMessage(combining) as TextChangedMsg).text,
        'a👨‍👩‍👧‍👦e\u0301',
      );
      expect(behavior.length, 3);
      expect(behavior.graphemes.last, 'e\u0301');

      final space = behavior.onKey(_key(KeyType.space), context);
      expect(
        (_emittedMessage(space) as TextChangedMsg).text,
        'a👨‍👩‍👧‍👦e\u0301 ',
      );
      expect(behavior.cursor, 4);
    });

    test('backspace and delete remove whole grapheme clusters', () {
      final behavior = TextEditingBehavior(
        text: 'x👨‍👩‍👧‍👦🇺🇸👍🏽e\u0301z',
      );
      final context = _RecordingBehaviorContext();
      behavior.setSelection(cursor: 3);

      behavior.onKey(_key(KeyType.backspace), context);
      expect(behavior.text, 'x👨‍👩‍👧‍👦👍🏽e\u0301z');
      expect(behavior.cursor, 2);

      behavior.setSelection(cursor: 1);
      behavior.onKey(_key(KeyType.delete), context);
      expect(behavior.text, 'x👍🏽e\u0301z');
      expect(behavior.cursor, 1);

      behavior.setSelection(cursor: 0);
      behavior.onKey(_char('d', ctrl: true), context);
      expect(behavior.text, '👍🏽e\u0301z');

      behavior.onKey(_char('h', ctrl: true), context);
      expect(behavior.text, '👍🏽e\u0301z');
      expect(behavior.cursor, 0);
    });

    test('selection replacement on insert, backspace, and delete', () {
      final behavior = TextEditingBehavior(text: 'hello');
      final context = _RecordingBehaviorContext();
      behavior.setSelection(cursor: 5, selectionBase: 0, selectionExtent: 5);
      expect(behavior.selectedText, 'hello');
      expect(behavior.hasSelection, isTrue);

      final inserted = behavior.onKey(_text('hi'), context);
      expect((_emittedMessage(inserted) as TextChangedMsg).text, 'hi');
      expect(behavior.text, 'hi');
      expect(behavior.cursor, 2);
      expect(behavior.hasSelection, isFalse);

      behavior.setSelection(cursor: 2, selectionBase: 0, selectionExtent: 2);
      behavior.onKey(_key(KeyType.backspace), context);
      expect(behavior.text, '');
      expect(behavior.cursor, 0);

      behavior.setSelection(cursor: 0);
      behavior.onKey(_text('abc'), context);
      behavior.setSelection(cursor: 3, selectionBase: 0, selectionExtent: 3);
      behavior.onKey(_key(KeyType.delete), context);
      expect(behavior.text, '');
    });

    test('handles programmatic insert/delete without key events', () {
      final behavior = TextEditingBehavior(text: 'ac');
      final context = _RecordingBehaviorContext();
      behavior.setSelection(cursor: 1);

      final result = behavior.insertText('b', context);
      final message = _emittedMessage(result) as TextChangedMsg;
      expect(message.text, 'abc');
      expect(message.cursor, 2);
      expect(behavior.text, 'abc');

      behavior.deleteBackward(context);
      expect(behavior.text, 'ac');
      expect(behavior.cursor, 1);

      behavior.deleteForward(context);
      expect(behavior.text, 'a');
      expect(behavior.cursor, 1);
    });
  });

  group('TextEditingBehavior movement', () {
    test('moves by grapheme cluster over emoji and combining marks', () {
      final clusters = <String>[
        'a',
        '👨‍👩‍👧‍👦',
        '🇺🇸',
        '👍🏽',
        'e\u0301',
        'z',
      ];
      final behavior = TextEditingBehavior(text: clusters.join());
      final context = _RecordingBehaviorContext();

      for (var expected = clusters.length - 1; expected >= 0; expected--) {
        expect(behavior.onKey(_key(KeyType.left), context), isA<Handled>());
        expect(behavior.cursor, expected);
      }
      expect(context.rebuildCount, clusters.length);

      for (var expected = 1; expected <= clusters.length; expected++) {
        expect(behavior.onKey(_key(KeyType.right), context), isA<Handled>());
        expect(behavior.cursor, expected);
      }

      final boundary = _RecordingBehaviorContext();
      behavior.onKey(_key(KeyType.right), boundary);
      expect(behavior.cursor, clusters.length);
      expect(boundary.rebuildCount, 0);

      expect(behavior.onKey(_char('f', ctrl: true), boundary), isA<Handled>());
      expect(behavior.onKey(_char('b', ctrl: true), boundary), isA<Handled>());
      expect(behavior.onKey(_char('e', ctrl: true), boundary), isA<Handled>());
      expect(behavior.cursor, clusters.length);
    });

    test('home/end and ctrl+home/end move by logical line and document', () {
      final behavior = TextEditingBehavior(
        text: 'alpha\nbeta\ngamma',
        multiline: true,
      );
      final context = _RecordingBehaviorContext();
      expect(behavior.cursor, 16);

      behavior.onKey(_key(KeyType.home), context);
      expect(behavior.cursor, 11);
      behavior.onKey(_key(KeyType.left), context);
      expect(behavior.cursor, 10);
      behavior.onKey(_key(KeyType.left), context);
      expect(behavior.cursor, 9);
      behavior.onKey(_char('e', ctrl: true), context);
      expect(behavior.cursor, 10);
      behavior.onKey(_key(KeyType.home), context);
      expect(behavior.cursor, 6);
      behavior.onKey(_key(KeyType.end), context);
      expect(behavior.cursor, 10);

      behavior.onKey(_key(KeyType.home, ctrl: true), context);
      expect(behavior.cursor, 0);
      behavior.onKey(_key(KeyType.end, ctrl: true), context);
      expect(behavior.cursor, 16);
    });

    test(
      'multiline up/down moves logical lines with sticky preferred column',
      () {
        final behavior = TextEditingBehavior(
          text: 'abcd\nx\nabcd',
          multiline: true,
        );
        final context = _RecordingBehaviorContext();
        behavior.setSelection(cursor: 10);

        behavior.onKey(_key(KeyType.up), context);
        expect(behavior.cursor, 6);
        behavior.onKey(_key(KeyType.up), context);
        expect(behavior.cursor, 3);
        behavior.onKey(_key(KeyType.down), context);
        expect(behavior.cursor, 6);
        behavior.onKey(_key(KeyType.down), context);
        expect(behavior.cursor, 10);

        behavior.onKey(_key(KeyType.down), context);
        expect(behavior.cursor, 10);
        behavior.onKey(_key(KeyType.home), context);
        expect(behavior.cursor, 7);
        behavior.onKey(_key(KeyType.up), context);
        expect(behavior.cursor, 5);
      },
    );

    test('single-line up/down bubble for suggestion/history hosts', () {
      final behavior = TextEditingBehavior();
      final context = _RecordingBehaviorContext();
      expect(behavior.onKey(_key(KeyType.up), context), isA<Bubble>());
      expect(behavior.onKey(_key(KeyType.down), context), isA<Bubble>());
    });

    test('word movement uses whitespace-delimited boundaries by default', () {
      final behavior = TextEditingBehavior(text: 'foo.bar baz');
      final context = _RecordingBehaviorContext();
      behavior.setSelection(cursor: 0);

      expect(
        behavior.onKey(_key(KeyType.right, alt: true), context),
        isA<Handled>(),
      );
      expect(behavior.cursor, 7);
      behavior.onKey(_key(KeyType.right, ctrl: true), context);
      expect(behavior.cursor, 11);
      behavior.onKey(_key(KeyType.left, alt: true), context);
      expect(behavior.cursor, 8);
      behavior.onKey(_key(KeyType.left, ctrl: true), context);
      expect(behavior.cursor, 0);

      behavior.onKey(_char('f', alt: true), context);
      expect(behavior.cursor, 7);
      behavior.onKey(_char('b', alt: true), context);
      expect(behavior.cursor, 0);
    });

    test('word deletion handles whitespace boundaries and modifiers', () {
      final behavior = TextEditingBehavior(text: 'foo.bar baz');
      final context = _RecordingBehaviorContext();
      behavior.setSelection(cursor: 7);

      behavior.onKey(_char('w', ctrl: true), context);
      expect(behavior.text, ' baz');
      expect(behavior.cursor, 0);

      behavior.setText('foo.bar baz');
      behavior.setSelection(cursor: 7);
      behavior.onKey(_key(KeyType.backspace, alt: true), context);
      expect(behavior.text, ' baz');

      behavior.setText('foo.bar baz');
      behavior.setSelection(cursor: 7);
      behavior.onKey(_char('d', alt: true), context);
      expect(behavior.text, 'foo.bar');
      expect(behavior.cursor, 7);

      behavior.setText('foo.bar baz');
      behavior.setSelection(cursor: 0);
      behavior.onKey(_key(KeyType.delete, alt: true), context);
      expect(behavior.text, ' baz');
    });

    test('supports custom word predicates', () {
      final behavior = TextEditingBehavior(
        text: 'foo.bar baz',
        isWord: (grapheme) => grapheme != '.' && grapheme.trim().isNotEmpty,
      );
      final context = _RecordingBehaviorContext();
      behavior.setSelection(cursor: 0);

      behavior.onKey(_char('f', alt: true), context);
      expect(behavior.cursor, 3);
    });
  });

  group('TextEditingBehavior selection', () {
    test('shift extends selection and collapses at the anchor', () {
      final behavior = TextEditingBehavior(text: 'abc');
      final context = _RecordingBehaviorContext();
      behavior.setSelection(cursor: 0);

      final extend = behavior.onKey(_key(KeyType.right, shift: true), context);
      expect(_effects(extend), isEmpty);
      expect(behavior.selectionBase, 0);
      expect(behavior.selectionExtent, 1);
      expect(behavior.selectedText, 'a');
      expect(behavior.cursor, 1);

      behavior.onKey(_key(KeyType.right, shift: true), context);
      expect(behavior.selectedText, 'ab');
      expect(behavior.cursor, 2);

      behavior.onKey(_key(KeyType.left, shift: true), context);
      expect(behavior.selectedText, 'a');
      behavior.onKey(_key(KeyType.left, shift: true), context);
      expect(behavior.hasSelection, isFalse);
      expect(behavior.cursor, 0);
      expect(behavior.selectionBase, isNull);
    });

    test('shift extends by word, line, and document', () {
      final behavior = TextEditingBehavior(
        text: 'ab\ncd ef\ngh',
        multiline: true,
      );
      final context = _RecordingBehaviorContext();
      behavior.setSelection(cursor: 0);

      behavior.onKey(_key(KeyType.right, ctrl: true, shift: true), context);
      expect(behavior.selectedText, 'ab');
      behavior.onKey(_key(KeyType.right, alt: true, shift: true), context);
      expect(behavior.selectedText, 'ab\ncd');
      expect(behavior.cursor, 5);

      behavior.setSelection(cursor: 0);
      behavior.onKey(_key(KeyType.end, shift: true), context);
      expect(behavior.selectedText, 'ab');
      behavior.onKey(_key(KeyType.home, shift: true), context);
      expect(behavior.hasSelection, isFalse);

      behavior.setSelection(cursor: 0);
      behavior.onKey(_key(KeyType.end, ctrl: true, shift: true), context);
      expect(behavior.selectedText, 'ab\ncd ef\ngh');
      behavior.onKey(_key(KeyType.home, ctrl: true, shift: true), context);
      expect(behavior.hasSelection, isFalse);
      expect(behavior.cursor, 0);
    });

    test('shift+up/down extends logical-line selection in multiline mode', () {
      final behavior = TextEditingBehavior(text: 'ab\ncd', multiline: true);
      final context = _RecordingBehaviorContext();
      behavior.setSelection(cursor: 5);
      behavior.onKey(_key(KeyType.up, shift: true), context);
      expect(behavior.selectedText, '\ncd');
      expect(behavior.hasSelection, isTrue);
    });

    test('ctrl+a selects all and non-shift movement clears selection', () {
      final behavior = TextEditingBehavior(text: 'hello');
      final context = _RecordingBehaviorContext();
      behavior.setSelection(cursor: 1);

      behavior.onKey(_char('a', ctrl: true), context);
      expect(behavior.selectedText, 'hello');
      expect(behavior.cursor, 5);
      expect(behavior.selectionBase, 0);
      expect(behavior.selectionExtent, 5);

      behavior.onKey(_key(KeyType.left), context);
      expect(behavior.hasSelection, isFalse);
      expect(behavior.cursor, 4);
    });

    test('deleteSelection and line kills clear selection', () {
      final behavior = TextEditingBehavior(text: 'hello world');
      final context = _RecordingBehaviorContext();
      behavior.setSelection(cursor: 5, selectionBase: 0, selectionExtent: 5);
      final result = behavior.deleteSelection(context);
      expect(_emittedMessage(result), isA<TextChangedMsg>());
      expect(behavior.text, ' world');
      expect(behavior.cursor, 0);

      behavior.setText('hello world');
      behavior.setSelection(cursor: 2, selectionBase: 0, selectionExtent: 5);
      behavior.onKey(_char('k', ctrl: true), context);
      expect(behavior.text, 'he');
      expect(behavior.hasSelection, isFalse);
      expect(behavior.cursor, 2);

      behavior.setText('hello world');
      behavior.setSelection(cursor: 2, selectionBase: 0, selectionExtent: 5);
      behavior.onKey(_char('u', ctrl: true), context);
      expect(behavior.text, 'llo world');
      expect(behavior.hasSelection, isFalse);
      expect(behavior.cursor, 0);
    });
  });

  group('TextEditingBehavior enter and kill-line policy', () {
    test('single-line Enter proposes submission without mutating text', () {
      final behavior = TextEditingBehavior(text: 'hello');
      final context = _RecordingBehaviorContext();

      final result = behavior.onKey(_key(KeyType.enter), context);
      final message = _emittedMessage(result) as TextSubmittedMsg;
      expect(message.text, 'hello');
      expect(behavior.text, 'hello');
      expect(context.rebuildCount, 0);

      final shiftEnter = behavior.onKey(
        _key(KeyType.enter, shift: true),
        context,
      );
      expect(_emittedMessage(shiftEnter), isA<TextSubmittedMsg>());
      expect(behavior.text, 'hello');
    });

    test('multiline Enter and shift+Enter insert newline', () {
      final behavior = TextEditingBehavior(text: 'ab', multiline: true);
      final context = _RecordingBehaviorContext();

      final enter = behavior.onKey(_key(KeyType.enter), context);
      expect((_emittedMessage(enter) as TextChangedMsg).text, 'ab\n');
      expect(behavior.cursor, 3);

      final shiftEnter = behavior.onKey(
        _key(KeyType.enter, shift: true),
        context,
      );
      expect((_emittedMessage(shiftEnter) as TextChangedMsg).text, 'ab\n\n');

      expect(
        behavior.onKey(_key(KeyType.enter, ctrl: true), context),
        isA<Bubble>(),
      );
    });

    test('ctrl+k and ctrl+u kill to logical line boundaries', () {
      final behavior = TextEditingBehavior(text: 'hello world');
      final context = _RecordingBehaviorContext();
      behavior.setSelection(cursor: 5);

      behavior.onKey(_char('k', ctrl: true), context);
      expect(behavior.text, 'hello');
      expect(behavior.cursor, 5);

      behavior.onKey(_char('u', ctrl: true), context);
      expect(behavior.text, '');
      expect(behavior.cursor, 0);

      behavior.updateOptions(multiline: true);
      behavior.setText('ab\ncd');
      behavior.setSelection(cursor: 1);
      behavior.onKey(_char('k', ctrl: true), context);
      expect(behavior.text, 'a\ncd');
      expect(behavior.cursor, 1);
    });
  });

  group('TextEditingBehavior state sync and boundaries', () {
    test('setText/setGraphemes/setSelection clamp and normalize selection', () {
      final behavior = TextEditingBehavior(text: 'hello');
      expect(behavior.cursor, 5);
      expect(behavior.selectionBase, isNull);

      behavior.setSelection(cursor: 2, selectionBase: 4, selectionExtent: 1);
      expect(behavior.selectionRange, (start: 1, end: 4));
      expect(behavior.cursor, 2);

      behavior.setSelection(cursor: 99, selectionBase: 1, selectionExtent: 1);
      expect(behavior.cursor, 5);
      expect(behavior.hasSelection, isFalse);

      behavior.setGraphemes(
        <String>['a', 'b'],
        cursor: 99,
        selectionBase: 0,
        selectionExtent: 2,
      );
      expect(behavior.text, 'ab');
      expect(behavior.cursor, 2);
      expect(behavior.selectedText, 'ab');

      expect(
        () => behavior.setSelection(cursor: 0, selectionBase: 0),
        throwsArgumentError,
      );
      expect(
        () =>
            behavior.setGraphemes(<String>['a'], cursor: 0, selectionExtent: 1),
        throwsArgumentError,
      );

      behavior.clearSelection();
      expect(behavior.hasSelection, isFalse);
    });

    test('updateOptions toggles multiline and word predicate', () {
      final behavior = TextEditingBehavior(text: 'foo.bar');
      final context = _RecordingBehaviorContext();

      final submitted = behavior.onKey(_key(KeyType.enter), context);
      expect(_emittedMessage(submitted), isA<TextSubmittedMsg>());

      behavior.updateOptions(multiline: true);
      expect(behavior.multiline, isTrue);
      final newline = behavior.onKey(_key(KeyType.enter), context);
      expect(_emittedMessage(newline), isA<TextChangedMsg>());
      expect(behavior.text, 'foo.bar\n');

      behavior.updateOptions(
        isWord: (grapheme) => grapheme != '.' && grapheme.trim().isNotEmpty,
      );
      behavior.setText('foo.bar');
      behavior.setSelection(cursor: 0);
      behavior.onKey(_char('f', alt: true), context);
      expect(behavior.cursor, 3);
    });

    test('bubbles when unfocused, disposed, on release, or unhandled keys', () {
      final behavior = TextEditingBehavior(text: 'abc');
      final unfocused = _RecordingBehaviorContext(isFocused: false);
      expect(behavior.onKey(_key(KeyType.left), unfocused), isA<Bubble>());
      expect(behavior.onKey(_key(KeyType.enter), unfocused), isA<Bubble>());
      expect(unfocused.rebuildCount, 0);

      final context = _RecordingBehaviorContext();
      expect(behavior.onKey(_key(KeyType.escape), context), isA<Bubble>());
      expect(behavior.onKey(_key(KeyType.tab), context), isA<Bubble>());
      expect(behavior.onKey(_key(KeyType.pageUp), context), isA<Bubble>());
      expect(
        behavior.onKey(_key(KeyType.left, isRelease: true), context),
        isA<Bubble>(),
      );
      expect(behavior.onKey(_key(KeyType.up), context), isA<Bubble>());
      expect(behavior.onKey(_char('p', ctrl: true), context), isA<Bubble>());
      expect(
        behavior.onKey(_key(KeyType.right, meta: true), context),
        isA<Bubble>(),
      );

      behavior.dispose();
      behavior.dispose();
      expect(behavior.isDisposed, isTrue);
      expect(behavior.onKey(_key(KeyType.left), context), isA<Bubble>());
      behavior.setText('ignored');
      expect(behavior.text, 'abc');
    });

    test('TextChangedMsg and TextSubmittedMsg are value types', () {
      const changed = TextChangedMsg(
        text: 'a',
        cursor: 1,
        selectionBase: 0,
        selectionExtent: 1,
      );
      expect(
        changed,
        const TextChangedMsg(
          text: 'a',
          cursor: 1,
          selectionBase: 0,
          selectionExtent: 1,
        ),
      );
      expect(changed.hashCode, isNot(0));
      expect(changed.toString(), contains('TextChangedMsg'));

      const submitted = TextSubmittedMsg(text: 'a');
      expect(submitted, const TextSubmittedMsg(text: 'a'));
      expect(submitted.hashCode, isNot(0));
      expect(submitted.toString(), contains('TextSubmittedMsg'));
    });
  });
}
