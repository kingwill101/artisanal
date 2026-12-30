import 'package:artisanal/editor_core.dart' show EditorCommandIds;
import 'package:artisanal_editor/src/modal/modal_editing.dart';
import 'package:test/test.dart';

void main() {
  group('ModalEditingController', () {
    test('passes insert-mode text through and escapes to normal mode', () {
      final modal = ModalEditingController();

      expect(modal.handle('i').mode, ModalEditingMode.insert);
      expect(modal.handle('hello').handled, isFalse);
      expect(modal.handle('escape').mode, ModalEditingMode.normal);
    });

    test('resolves counted motions through Artisanal command IDs', () {
      final modal = ModalEditingController();

      modal.handle('3');
      final result = modal.handle('j');

      expect(result.commands, [
        for (var index = 0; index < 3; index++)
          const ModalCommandInvocation(EditorCommandIds.cursorDown),
      ]);
    });

    test('composes operator and motion counts', () {
      final modal = ModalEditingController();

      modal.handle('2');
      modal.handle('d');
      expect(modal.mode, ModalEditingMode.operatorPending);
      expect(modal.pendingKeys, '2d');

      modal.handle('3');
      final result = modal.handle('w');
      expect(result.commands, [
        for (var index = 0; index < 6; index++)
          const ModalCommandInvocation(EditorCommandIds.deleteWordRight),
      ]);
      expect(modal.mode, ModalEditingMode.normal);
    });

    test('supports visual deletion and change-to-insert', () {
      final modal = ModalEditingController();

      modal.handle('v');
      expect(
        modal.handle('l').commands.single.commandId,
        EditorCommandIds.selectRight,
      );
      expect(
        modal.handle('d').commands.single.commandId,
        EditorCommandIds.deleteRight,
      );
      expect(modal.mode, ModalEditingMode.normal);

      modal.handle('c');
      final change = modal.handle(r'$');
      expect(
        change.commands.single.commandId,
        EditorCommandIds.deleteLineRight,
      );
      expect(modal.mode, ModalEditingMode.insert);
    });

    test('yank operator emits register commands', () {
      final modal = ModalEditingController();

      modal.handle('y');
      expect(modal.mode, ModalEditingMode.operatorPending);
      final line = modal.handle('y');
      expect(line.commands.single.commandId, ModalCommandIds.yankLine);
      expect(modal.mode, ModalEditingMode.normal);

      modal.handle('y');
      final word = modal.handle('w');
      expect(word.commands.single.commandId, ModalCommandIds.yankWordRight);

      modal.handle('v');
      final selection = modal.handle('y');
      expect(selection.commands.single.commandId, ModalCommandIds.yankSelection);
      expect(modal.mode, ModalEditingMode.normal);
    });

    test('put and search navigation emit commands', () {
      final modal = ModalEditingController();

      expect(
        modal.handle('p').commands.single.commandId,
        ModalCommandIds.putAfter,
      );
      expect(
        modal.handle('P').commands.single.commandId,
        ModalCommandIds.putBefore,
      );
      expect(
        modal.handle('n').commands.single.commandId,
        EditorCommandIds.nextSearchMatch,
      );
      expect(
        modal.handle('N').commands.single.commandId,
        EditorCommandIds.previousSearchMatch,
      );
    });

    test('leaves global shortcuts to the workbench', () {
      final modal = ModalEditingController();

      expect(modal.handle('ctrl+s').handled, isFalse);
      expect(
        modal.handle('ctrl+z').commands.single.commandId,
        EditorCommandIds.undo,
      );
      expect(
        modal.handle('ctrl+r').commands.single.commandId,
        EditorCommandIds.redo,
      );
    });

    test('owns undo in insert mode instead of leaking it to job control', () {
      final modal = ModalEditingController()..handle('i');

      final undo = modal.handle('ctrl+z');

      expect(undo.handled, isTrue);
      expect(undo.commands.single.commandId, EditorCommandIds.undo);
      expect(modal.mode, ModalEditingMode.insert);
    });

    test('undo clears an operator-pending sequence', () {
      final modal = ModalEditingController()..handle('d');

      final undo = modal.handle('ctrl+z');
      final motion = modal.handle('w');

      expect(undo.commands.single.commandId, EditorCommandIds.undo);
      expect(modal.mode, ModalEditingMode.normal);
      expect(
        motion.commands.single.commandId,
        EditorCommandIds.cursorWordRight,
      );
    });

    test('undo clears a visual selection even without history', () {
      final modal = ModalEditingController()..handle('v');

      final undo = modal.handle('ctrl+z');

      expect(undo.commands.map((command) => command.commandId), [
        EditorCommandIds.undo,
        EditorCommandIds.clearSelection,
      ]);
      expect(modal.mode, ModalEditingMode.normal);
    });

    test('operator text objects emit encoded commands with counts', () {
      final modal = ModalEditingController();

      modal.handle('d');
      expect(modal.handle('i').mode, ModalEditingMode.operatorPending);
      expect(modal.pendingKeys, 'di');
      final deleteWord = modal.handle('w');
      expect(
        ModalCommandIds.parseTextObject(deleteWord.commands.single.commandId),
        (operator: 'd', kind: 'iw', count: 1),
      );
      expect(modal.mode, ModalEditingMode.normal);

      modal.handle('2');
      modal.handle('c');
      modal.handle('a');
      final changeQuote = modal.handle('"');
      expect(
        ModalCommandIds.parseTextObject(changeQuote.commands.single.commandId),
        (operator: 'c', kind: 'a"', count: 2),
      );
      expect(modal.mode, ModalEditingMode.insert);
      modal.handle('escape');

      // Bracket aliases normalize: b → (, B → {, ) → (.
      modal.handle('y');
      modal.handle('i');
      final yankParen = modal.handle('b');
      expect(
        ModalCommandIds.parseTextObject(yankParen.commands.single.commandId),
        (operator: 'y', kind: 'i(', count: 1),
      );
      modal.handle('d');
      modal.handle('a');
      final deleteBrace = modal.handle('B');
      expect(
        ModalCommandIds.parseTextObject(deleteBrace.commands.single.commandId),
        (operator: 'd', kind: 'a{', count: 1),
      );

      // Sentence and paragraph objects.
      modal.handle('d');
      modal.handle('i');
      final deleteSentence = modal.handle('s');
      expect(
        ModalCommandIds.parseTextObject(
          deleteSentence.commands.single.commandId,
        ),
        (operator: 'd', kind: 'is', count: 1),
      );
      modal.handle('y');
      modal.handle('a');
      final yankParagraph = modal.handle('p');
      expect(
        ModalCommandIds.parseTextObject(
          yankParagraph.commands.single.commandId,
        ),
        (operator: 'y', kind: 'ap', count: 1),
      );

      // Tag objects.
      modal.handle('d');
      modal.handle('i');
      final deleteTag = modal.handle('t');
      expect(
        ModalCommandIds.parseTextObject(deleteTag.commands.single.commandId),
        (operator: 'd', kind: 'it', count: 1),
      );

      // Unknown object keys cancel the operator.
      modal.handle('d');
      modal.handle('i');
      expect(modal.handle('z').mode, ModalEditingMode.normal);
    });

    test('visual text objects select without leaving visual mode', () {
      final modal = ModalEditingController();

      modal.handle('v');
      modal.handle('i');
      final result = modal.handle('w');
      expect(
        ModalCommandIds.parseTextObject(result.commands.single.commandId),
        (operator: 'v', kind: 'iw', count: 1),
      );
      expect(modal.mode, ModalEditingMode.visual);
    });

    test('surround commands encode add/delete/replace', () {
      final modal = ModalEditingController();

      // ys" adds around the word.
      modal.handle('y');
      expect(modal.handle('s').handled, isTrue);
      expect(modal.pendingKeys, 'ys');
      final add = modal.handle('"');
      expect(
        ModalCommandIds.parseSurround(add.commands.single.commandId),
        (op: 'add', chars: '"'),
      );
      expect(modal.mode, ModalEditingMode.normal);

      // ds( deletes the surrounding parens.
      modal.handle('d');
      modal.handle('s');
      final delete = modal.handle('(');
      expect(
        ModalCommandIds.parseSurround(delete.commands.single.commandId),
        (op: 'delete', chars: '('),
      );

      // cs"' changes quotes to double quotes (two chars).
      modal.handle('c');
      modal.handle('s');
      expect(modal.pendingKeys, 'cs');
      modal.handle("'");
      expect(modal.pendingKeys, "cs'");
      final replace = modal.handle('"');
      expect(
        ModalCommandIds.parseSurround(replace.commands.single.commandId),
        (op: 'replace', chars: '\'"'),
      );
      expect(modal.mode, ModalEditingMode.normal);
    });

    test('visual surround exits visual and clears selection', () {
      final modal = ModalEditingController();
      modal.handle('v');
      modal.handle('m');
      modal.handle('s');
      final result = modal.handle(')');
      expect(result.commands, hasLength(2));
      expect(
        ModalCommandIds.parseSurround(result.commands.first.commandId),
        (op: 'add', chars: ')'),
      );
      expect(
        result.commands.last.commandId,
        EditorCommandIds.clearSelection,
      );
      expect(modal.mode, ModalEditingMode.normal);

      modal.handle('v');
      modal.handle('m');
      final delete = modal.handle('d');
      expect(
        ModalCommandIds.parseSurround(delete.commands.first.commandId),
        (op: 'delete', chars: ''),
      );
      expect(modal.mode, ModalEditingMode.normal);
    });

    test('marks set and goto emit mark commands', () {
      final modal = ModalEditingController();

      modal.handle('m');
      final set = modal.handle('a');
      expect(
        ModalCommandIds.parseMarkCommand(set.commands.single.commandId),
        (kind: 'set', mark: 'a'),
      );

      modal.handle("'");
      final jump = modal.handle('b');
      expect(
        ModalCommandIds.parseMarkCommand(jump.commands.single.commandId),
        (kind: 'goto', mark: 'b'),
      );
    });

    test('visual selection manipulation commands', () {
      final modal = ModalEditingController();
      modal.handle('v');

      final addBelow = modal.handle('C');
      expect(
        addBelow.commands.single.commandId,
        EditorCommandIds.addCursorBelow,
      );
      expect(modal.mode, ModalEditingMode.visual);

      final align = modal.handle('&');
      expect(
        align.commands.single.commandId,
        ModalCommandIds.alignSelections,
      );
      final trim = modal.handle('_');
      expect(trim.commands.single.commandId, ModalCommandIds.trimSelections);
      final collapse = modal.handle(';');
      expect(
        collapse.commands.single.commandId,
        ModalCommandIds.collapseSelections,
      );
      final keep = modal.handle(',');
      expect(
        keep.commands.single.commandId,
        ModalCommandIds.keepPrimarySelection,
      );
      expect(modal.mode, ModalEditingMode.visual);

      final append = modal.handle('A');
      expect(
        append.commands.single.commandId,
        ModalCommandIds.collapseSelectionEnds,
      );
      expect(modal.mode, ModalEditingMode.insert);
    });

    test('bracket motions emit motion commands', () {
      final modal = ModalEditingController();

      modal.handle(']');
      final next = modal.handle('m');
      expect(
        ModalCommandIds.parseMotion(next.commands.single.commandId),
        'nextFunction',
      );

      modal.handle('[');
      final prevPara = modal.handle('p');
      expect(
        ModalCommandIds.parseMotion(prevPara.commands.single.commandId),
        'prevParagraph',
      );

      modal.handle('v');
      modal.handle(']');
      final visualNext = modal.handle('d');
      expect(
        ModalCommandIds.parseMotion(visualNext.commands.single.commandId),
        'nextDiagnostic',
      );
      expect(modal.mode, ModalEditingMode.visual);
    });

    test('bounds command expansion for arbitrarily large counts', () {
      final modal = ModalEditingController();
      for (final digit in '99999999999999999999'.split('')) {
        modal.handle(digit);
      }

      final result = modal.handle('j');

      expect(result.commands, hasLength(9999));
      expect(
        result.commands.every(
          (command) => command.commandId == EditorCommandIds.cursorDown,
        ),
        isTrue,
      );
    });
  });
}
