import 'dart:async';

import 'package:artisanal/bubbles.dart';
import 'package:artisanal/src/tui/key.dart';
import 'package:artisanal/src/tui/msg.dart';
import 'package:test/test.dart';

String stripAnsi(String input) =>
    input.replaceAll(RegExp(r'\x1b\[[0-9;]*m'), '');

void main() {
  group('TextAreaModel virtual lines', () {
    TextAreaModel buildModel() {
      final model = TextAreaModel(width: 40, height: 10);
      model.setText('void main() {}\nsecond line\n');
      model.setCursor(0, 0);
      return model;
    }

    test('paints virtual lines below their logical line', () {
      final model = buildModel();
      model.setVirtualLines(0, ['└─ virtual detail']);

      final view = model.view().toString();
      expect(view, contains('└─ virtual detail'));
      // Detail sits between line 1 and line 2 content.
      expect(
        view.indexOf('virtual detail'),
        greaterThan(view.indexOf('void main')),
      );
      expect(
        view.indexOf('virtual detail'),
        lessThan(view.indexOf('second line')),
      );
    });

    test('virtual lines work with followCursor off (independent viewport)', () {
      final model = TextAreaModel(width: 40, height: 2);
      model.setText('void main() {}\nsecond line\n');
      model.setCursor(0, 0);
      model.followCursor = false;
      model.setVirtualLines(0, ['└─ virtual detail']);
      model.scrollToRow(1);

      final view = model.view().toString();
      expect(view, contains('└─ virtual detail'));
      // Cursor did not move with the scroll.
      expect(model.line, 0);
      expect(model.viewportStartRow, 1);
    });

    test('inline hints paint at their column without shifting text', () {
      final model = TextAreaModel(width: 40, height: 6);
      model.setText('void main() {}\n');
      expect(
        model.setInlineVirtualLayer('inlay', const [
          InlineHint(lineIndex: 0, column: 5, text: ': Int'),
        ]),
        isTrue,
      );
      // Unchanged layer reports no change.
      expect(
        model.setInlineVirtualLayer('inlay', const [
          InlineHint(lineIndex: 0, column: 5, text: ': Int'),
        ]),
        isFalse,
      );
      final stripped = stripAnsi(model.view().toString());
      expect(stripped, contains('void : Intmain() {}'));
      // Document text is untouched.
      expect(model.value, 'void main() {}\n');
    });

    test('hit testing skips inline hint widths', () {
      final model = TextAreaModel(width: 40, height: 6);
      model.setText('ab\ncd\n');
      model.setInlineVirtualLayer('inlay', const [
        InlineHint(lineIndex: 0, column: 1, text: 'XX'),
      ]);
      // Prompt 2 + line numbers 2: 'a' at x=4, hint at 5-6, 'b' at 7.
      model.update(
        const MouseMsg(
          action: MouseAction.press,
          button: MouseButton.left,
          x: 7,
          y: 0,
        ),
      );
      expect(model.line, 0);
      expect(model.column, 1);
    });

    test('hover callback reports document position', () {
      final model = TextAreaModel(width: 40, height: 6);
      model.setText('ab\ncd\n');
      model.setInlineVirtualLayer('inlay', const [
        InlineHint(lineIndex: 0, column: 1, text: 'XX'),
      ]);
      final seen = <(int, int)>[];
      model.onHoverPosition = (line, column) {
        seen.add((line, column));
        return null;
      };
      model.update(
        const MouseMsg(
          action: MouseAction.motion,
          button: MouseButton.none,
          x: 7,
          y: 0,
        ),
      );
      expect(seen, [(0, 1)]);
    });

    group('multi-selection line operations', () {
      TextAreaModel build(String text, List<int> cursors) {
        final model = TextAreaModel(width: 40, height: 8);
        model.setText(text);
        model.setSelections(
          TextSelectionSet([
            for (final offset in cursors)
              TextSelectionRange.directional(
                anchorOffset: offset,
                activeOffset: offset,
              ),
          ]),
        );
        return model;
      }

      void expectSingleUndo(TextAreaModel model, String original) {
        model.executeCommand(EditorCommandIds.undo);
        expect(model.value, original, reason: 'one undo restores all');
      }

      test('joinLines joins at every cursor', () {
        const text = 'aaa\nbbb\nccc\nddd\n';
        final model = build(text, [1, 9]);
        model.joinLines();
        expect(model.value, 'aaa bbb\nccc ddd\n');
        expectSingleUndo(model, text);
      });

      test('deleteLines deletes every selected line', () {
        const text = 'aaa\nbbb\nccc\nddd\n';
        final model = build(text, [1, 9]);
        model.deleteLines();
        expect(model.value, 'bbb\nddd\n');
        expectSingleUndo(model, text);
      });

      test('moveLinesDown swaps every selected line', () {
        const text = 'aaa\nbbb\nccc\nddd\n';
        final model = build(text, [1, 9]);
        model.moveLinesDown();
        expect(model.value, 'bbb\naaa\nddd\nccc\n');
        expectSingleUndo(model, text);
      });

      test('duplicateLinesBelow duplicates every selected line', () {
        const text = 'aaa\nbbb\nccc\nddd\n';
        final model = build(text, [1, 9]);
        model.duplicateLinesBelow();
        expect(model.value, 'aaa\naaa\nbbb\nccc\nccc\nddd\n');
        expectSingleUndo(model, text);
      });

      test('deleteWordRight deletes at every cursor', () {
        const text = 'aaa bbb\nccc ddd\n';
        final model = build(text, [1, 9]);
        model.executeCommand(EditorCommandIds.deleteWordRight);
        expect(model.value, 'a bbb\nc ddd\n');
        expectSingleUndo(model, text);
      });

      test('deleteWordLeft deletes at every cursor', () {
        const text = 'aaa bbb\nccc ddd\n';
        final model = build(text, [2, 10]);
        model.executeCommand(EditorCommandIds.deleteWordLeft);
        expect(model.value, 'a bbb\nc ddd\n');
        expectSingleUndo(model, text);
      });

      test('indentLines indents every selected line', () {
        const text = 'aaa\nbbb\nccc\nddd\n';
        final model = build(text, [1, 9]);
        model.indentLines();
        expect(model.value, '  aaa\nbbb\n  ccc\nddd\n');
        expectSingleUndo(model, text);
      });

      test('transposeCharacters transposes at every cursor', () {
        const text = 'abc def\nghi jkl\n';
        final model = build(text, [1, 9]);
        model.executeCommand(EditorCommandIds.transposeCharacters);
        expect(model.value, 'bac def\nhgi jkl\n');
        expectSingleUndo(model, text);
      });

      test('word case transforms apply at every cursor', () {
        const text = 'abc def\nghi jkl\n';

        var model = build(text, [1, 9]);
        model.executeCommand(EditorCommandIds.uppercaseWord);
        expect(model.value, 'aBC def\ngHI jkl\n');
        expectSingleUndo(model, text);

        model = build(text, [1, 9]);
        model.executeCommand(EditorCommandIds.capitalizeWord);
        expect(model.value, 'aBc def\ngHi jkl\n');
        expectSingleUndo(model, text);

        const upper = 'ABC DEF\nGHI JKL\n';
        model = build(upper, [1, 9]);
        model.executeCommand(EditorCommandIds.lowercaseWord);
        expect(model.value, 'Abc DEF\nGhi JKL\n');
        expectSingleUndo(model, upper);
      });

      test('selection case transforms apply to every range', () {
        const text = 'abc def\nghi jkl\n';
        final model = TextAreaModel(width: 40, height: 8);
        model.setText(text);
        model.setSelections(
          TextSelectionSet([
            TextSelectionRange(startOffset: 0, endOffset: 3),
            TextSelectionRange(startOffset: 8, endOffset: 11),
          ]),
        );
        model.executeCommand(EditorCommandIds.uppercaseSelectionOrLine);
        expect(model.value, 'ABC def\nGHI jkl\n');
        expectSingleUndo(model, text);
      });

      test('sortSelectedLines sorts within every range', () {
        const text = 'ccc\naaa\nddd\nbbb\n';
        final model = TextAreaModel(width: 40, height: 8);
        model.setText(text);
        model.setSelections(
          TextSelectionSet([
            TextSelectionRange(startOffset: 0, endOffset: 7),
            TextSelectionRange(startOffset: 8, endOffset: 15),
          ]),
        );
        model.executeCommand(EditorCommandIds.sortSelectedLines);
        expect(model.value, 'aaa\nccc\nbbb\nddd\n');
        expectSingleUndo(model, text);
      });

      test('toggleLinePrefix prefixes every cursor line', () {
        const text = 'aaa\nbbb\nccc\nddd\n';
        final model = build(text, [1, 9]);
        model.toggleLinePrefix('> ');
        expect(model.value, '>  aaa\nbbb\n>  ccc\nddd\n');
        expectSingleUndo(model, text);
      });

      test('toggleNumberedList numbers every cursor line', () {
        const text = 'aaa\nbbb\nccc\nddd\n';
        final model = build(text, [1, 9]);
        model.toggleNumberedList();
        expect(model.value, '1. aaa\nbbb\n1. ccc\nddd\n');
        expectSingleUndo(model, text);
      });

      test('renumberNumberedList renumbers within every range', () {
        const text = '5. aaa\n7. bbb\n9. ccc\n3. ddd\n';
        final model = TextAreaModel(width: 40, height: 8);
        model.setText(text);
        model.setSelections(
          TextSelectionSet([
            TextSelectionRange(startOffset: 0, endOffset: 7),
            TextSelectionRange(startOffset: 8, endOffset: 15),
          ]),
        );
        model.renumberNumberedList();
        expect(model.value, '1. aaa\n2. bbb\n2. ccc\n3. ddd\n');
        expectSingleUndo(model, text);
      });

      test('toggleHeadingPrefix heads every cursor line', () {
        const text = 'aaa\nbbb\nccc\nddd\n';
        final model = build(text, [1, 9]);
        model.toggleHeadingPrefix();
        expect(model.value, '# aaa\nbbb\n# ccc\nddd\n');
        expectSingleUndo(model, text);
      });

      test('toggleChecklistState checks every cursor line', () {
        const text = '- [ ] aaa\n- [ ] bbb\n';
        final model = build(text, [1, 11]);
        model.toggleChecklistState();
        expect(model.value, '- [x] aaa\n- [x] bbb\n');
        expectSingleUndo(model, text);
      });

      test('cleanupWhitespace trims every range', () {
        const text = 'aaa   \nbbb \nccc\n';
        final model = TextAreaModel(width: 40, height: 8);
        model.setText(text);
        model.setSelections(
          TextSelectionSet([
            TextSelectionRange(startOffset: 0, endOffset: 6),
            TextSelectionRange(startOffset: 7, endOffset: 11),
          ]),
        );
        model.cleanupWhitespace();
        expect(model.value, 'aaa\nbbb\nccc\n');
        expectSingleUndo(model, text);
      });

      test('splitLine splits at every cursor', () {
        const text = 'aaa bbb\nccc ddd\n';
        final model = build(text, [2, 10]);
        model.splitLine();
        expect(model.value, 'aa\na bbb\ncc\nc ddd\n');
        expectSingleUndo(model, text);
      });

      test('wrapSelection wraps every range', () {
        const text = 'aaa bbb\nccc ddd\n';
        final model = TextAreaModel(width: 40, height: 8);
        model.setText(text);
        model.setSelections(
          TextSelectionSet([
            TextSelectionRange(startOffset: 0, endOffset: 3),
            TextSelectionRange(startOffset: 8, endOffset: 11),
          ]),
        );
        model.wrapSelection('(', after: ')');
        expect(model.value, '(aaa) bbb\n(ccc) ddd\n');
        expectSingleUndo(model, text);
      });

      test('unwrapSelection unwraps every range', () {
        const text = '(aaa) bbb\n(ccc) ddd\n';
        final model = TextAreaModel(width: 40, height: 8);
        model.setText(text);
        model.setSelections(
          TextSelectionSet([
            TextSelectionRange(startOffset: 1, endOffset: 4),
            TextSelectionRange(startOffset: 11, endOffset: 14),
          ]),
        );
        model.unwrapSelection();
        expect(model.value, 'aaa bbb\nccc ddd\n');
        expectSingleUndo(model, text);
      });

      // (outdent covered by the same per-selection machinery via
      // indentAtSelections; join/delete/move/duplicate above prove
      // the generic applicator.)
    });

    group('snippet tabstops', () {
      Future<TextAreaModel> modelWithSnippet({
        String source = r'foo(${1:aa}, ${2:bb})$0',
        Map<String, String> variables = const {},
      }) async {
        final model = TextAreaModel(width: 40, height: 6);
        model.setText('');
        model.setCursor(0, 0);
        final parsed = parseSnippet(source, variables: variables);
        final cmd = model.requestCompletions(
          _SnippetCompletionProvider(
            EditorCompletionResult(
              items: [
                EditorCompletionItem(
                  label: 'foo',
                  insertText: parsed.text,
                  snippetTabstops: parsed.tabstops,
                ),
              ],
            ),
          ),
        );
        final msg = await cmd.execute();
        model.update(msg!);
        expect(model.completionVisible, isTrue);
        expect(model.acceptCompletion(), isTrue);
        return model;
      }

      void typeRune(TextAreaModel model, int rune) {
        model.update(_keyMsg(rune));
      }

      test('accept selects first stop, Tab walks stops to the end', () async {
        final model = await modelWithSnippet();
        expect(model.value, 'foo(aa, bb)');
        expect(model.hasActiveSnippet, isTrue);
        expect(model.getSelectedText(), 'aa');

        typeRune(model, 0x7a); // z replaces placeholder
        expect(model.value, 'foo(z, bb)');

        model.update(_tabKeyMsg());
        expect(model.getSelectedText(), 'bb');

        typeRune(model, 0x79); // y
        expect(model.value, 'foo(z, y)');

        model.update(_tabKeyMsg()); // final $0 stop
        expect(model.hasActiveSnippet, isTrue);
        expect(model.getSelectedText(), '');

        typeRune(model, 0x21); // !
        expect(model.value, 'foo(z, y)!');

        model.update(_tabKeyMsg()); // past end: session ends
        expect(model.hasActiveSnippet, isFalse);
      });

      test('shift-tab steps back and stops adjust after edits', () async {
        final model = await modelWithSnippet();
        model.update(_tabKeyMsg());
        expect(model.getSelectedText(), 'bb');

        model.update(_tabKeyMsg(shift: true));
        expect(model.getSelectedText(), 'aa');

        // Length-changing edit shifts later stops by the delta.
        typeRune(model, 0x7a);
        typeRune(model, 0x7a);
        typeRune(model, 0x7a);
        expect(model.value, 'foo(zzz, bb)');
        model.update(_tabKeyMsg());
        expect(model.getSelectedText(), 'bb');
      });

      test('mirrors live-sync while typing in the active stop', () async {
        final model = await modelWithSnippet(source: r'foo(${1:aa}, $1)');
        expect(model.value, 'foo(aa, aa)');
        expect(model.getSelectedText(), 'aa');

        typeRune(model, 0x7a); // z
        expect(model.value, 'foo(z, z)');
        typeRune(model, 0x79); // y
        expect(model.value, 'foo(zy, zy)');

        // No further stops: Tab ends the session.
        model.update(_tabKeyMsg());
        expect(model.hasActiveSnippet, isFalse);
      });

      test('edits shift later stops and their mirrors stay synced', () async {
        final model = await modelWithSnippet(
          source: r'${1:x} and ${2:middle} and $1 end',
        );
        expect(model.value, 'x and middle and x end');
        expect(model.getSelectedText(), 'x');

        typeRune(model, 0x7a);
        typeRune(model, 0x7a);
        expect(model.value, 'zz and middle and zz end');

        model.update(_tabKeyMsg());
        expect(model.getSelectedText(), 'middle');

        typeRune(model, 0x4d); // M replaces the middle stop
        expect(model.value, 'zz and M and zz end');
      });

      test('variables expand at parse time with correct offsets', () {
        final withVar = parseSnippet(
          r'$GREETING ${1:world}',
          variables: const {'GREETING': 'hello'},
        );
        expect(withVar.text, 'hello world');
        expect(withVar.tabstops.single.startOffset, 6);
        expect(withVar.tabstops.single.endOffset, 11);

        final unknown = parseSnippet(r'a $MISSING ${ALSO:fallback} b');
        expect(unknown.text, 'a  fallback b');
        expect(unknown.tabstops, isEmpty);

        final defaultUnused = parseSnippet(
          r'${GREETING:hi}!',
          variables: const {'GREETING': 'yo'},
        );
        expect(defaultUnused.text, 'yo!');

        final escaped = parseSnippet(r'\$NOTVAR');
        expect(escaped.text, r'$NOTVAR');
        expect(escaped.tabstops, isEmpty);
      });

      test('accepting a variable snippet selects its tabstop', () async {
        final model = await modelWithSnippet(
          source: r'$GREETING ${1:world}',
          variables: const {'GREETING': 'hello'},
        );
        expect(model.value, 'hello world');
        expect(model.getSelectedText(), 'world');
        typeRune(model, 0x21); // !
        expect(model.value, 'hello !');
      });

      test('deleting stop content clears its mirrors', () async {
        final model = await modelWithSnippet(source: r'foo(${1:aa}, $1)');
        // The accepted placeholder is selected; one delete clears it
        // and (via mirror sync) its mirror.
        model.executeCommand(EditorCommandIds.deleteLeft);
        expect(model.value, 'foo(, )');
      });

      test('choice tabstops parse and cycle with Tab/Shift-Tab', () async {
        final parsed = parseSnippet(r'${1|one,two} x $1');
        expect(parsed.text, 'one x one');
        expect(parsed.tabstops.first.choices, ['one', 'two']);
        expect(parsed.tabstops.last.isMirror, isTrue);

        final model = await modelWithSnippet(source: r'${1|one,two}');
        expect(model.value, 'one');
        expect(model.getSelectedText(), 'one');

        model.update(_tabKeyMsg());
        expect(model.value, 'two');
        expect(model.getSelectedText(), 'two');

        model.update(_tabKeyMsg(shift: true));
        expect(model.value, 'one');
        expect(model.getSelectedText(), 'one');

        // Tab at the last choice moves past the stop (session ends).
        model.update(_tabKeyMsg());
        expect(model.value, 'two');
        model.update(_tabKeyMsg());
        expect(model.hasActiveSnippet, isFalse);
      });

      test('choice cycling syncs mirrors', () async {
        final model = await modelWithSnippet(source: r'foo(${1|aa,bb}, $1)');
        expect(model.value, 'foo(aa, aa)');
        model.update(_tabKeyMsg());
        expect(model.value, 'foo(bb, bb)');
        expect(model.getSelectedText(), 'bb');

        model.update(_tabKeyMsg(shift: true));
        expect(model.value, 'foo(aa, aa)');
        expect(model.getSelectedText(), 'aa');
      });

      test('tab past the last choice advances to the next stop', () async {
        final model = await modelWithSnippet(
          source: r'${1|one,two} ${2:middle}',
        );
        expect(model.getSelectedText(), 'one');
        model.update(_tabKeyMsg());
        expect(model.getSelectedText(), 'two');
        model.update(_tabKeyMsg());
        expect(model.getSelectedText(), 'middle');
        expect(model.value, 'two middle');
      });

      test('variable transforms apply regex and format', () {
        expect(
          parseSnippet(r'${V/aa/b/g}', variables: const {'V': 'aaaa'}).text,
          'bb',
        );
        expect(
          parseSnippet(r'${V/aa/b/}', variables: const {'V': 'aaaa'}).text,
          'baa',
        );
        expect(
          parseSnippet(r'${V/AA/x/i}', variables: const {'V': 'aa'}).text,
          'x',
        );
        expect(
          parseSnippet(
            r'${V/(\w+)@(\w+)/${2:/upcase}@${1}/}',
            variables: const {'V': 'user@host'},
          ).text,
          'HOST@user',
        );
        expect(
          parseSnippet(r'${V/x/$$y/}', variables: const {'V': 'x'}).text,
          r'$y',
        );
        expect(parseSnippet(r'${NOPE/x/y/}').text, '');
        // Invalid regex leaves the source value unchanged.
        expect(
          parseSnippet(r'${V/[/x/}', variables: const {'V': 'abc'}).text,
          'abc',
        );
      });

      test('conditional format operators follow group presence', () {
        String apply(String format, String value) => parseSnippet(
          r'${V/(a)(b)?/' + format + r'/}',
          variables: {'V': value},
        ).text;

        // Group 2 absent (value 'a'): + suppresses, -, :, ? take else.
        expect(apply(r'${1:+yes}', 'a'), 'yes');
        expect(apply(r'${2:+yes}', 'a'), '');
        expect(apply(r'${2:-none}', 'a'), 'none');
        expect(apply(r'${2:none}', 'a'), 'none');
        expect(apply(r'${1:none}', 'a'), '');
        expect(apply(r'${1:?yes:no}', 'a'), 'yes');
        expect(apply(r'${2:?yes:no}', 'a'), 'no');
        // Combined format.
        expect(apply(r'${1:+A}${2:-B}${1:?C:D}${2:E}', 'a'), 'ABCE');

        // Group 2 present (value 'ab').
        expect(apply(r'${2:+yes}', 'ab'), 'yes');
        expect(apply(r'${2:-none}', 'ab'), '');
        expect(apply(r'${2:none}', 'ab'), '');
        expect(apply(r'${2:?yes:no}', 'ab'), 'yes');
        expect(apply(r'${1:+A}${2:-B}${1:?C:D}${2:E}', 'ab'), 'AC');

        // Colon-less operator forms.
        expect(apply(r'${2-else}', 'a'), 'else');
        expect(apply(r'${1?yes:no}', 'a'), 'yes');

        // If/else texts expand recursively (bare and braced refs).
        expect(apply(r'${1:+[$1]}', 'a'), '[a]');
        expect(apply(r'${1:+${2}}', 'ab'), 'b');
        expect(apply(r'${2:?y:$1}', 'a'), 'a');
      });

      test('tabstop transforms apply to the current stop text', () {
        final parsed = parseSnippet(r'${1:word} ${1/word/WORD/}');
        expect(parsed.text, 'word WORD');
        expect(parsed.tabstops, hasLength(2));
        expect(parsed.tabstops.last.isMirror, isTrue);
        expect(parsed.tabstops.last.placeholder, 'WORD');
      });

      test('transformed snippet accepts and selects its stop', () async {
        final model = await modelWithSnippet(
          source: r'${GREETING/hello/HI/} ${1:world}',
          variables: const {'GREETING': 'hello'},
        );
        expect(model.value, 'HI world');
        expect(model.getSelectedText(), 'world');
      });

      test('completion request carries all selection ranges', () async {
        final model = TextAreaModel(width: 40, height: 6);
        model.setText('aa bb cc\n');
        model.setSelections(
          TextSelectionSet([
            TextSelectionRange(startOffset: 0, endOffset: 2),
            TextSelectionRange(startOffset: 3, endOffset: 5),
          ]),
        );
        final provider = _SnippetCompletionProvider(
          const EditorCompletionResult(),
        );
        final msg = await model.requestCompletions(provider).execute();
        model.update(msg!);

        final request = provider.lastRequest!;
        expect(request.selectionRanges, hasLength(2));
        expect(request.selectionRanges.first.startOffset, 0);
        expect(request.selectionRanges.first.endOffset, 2);
        expect(request.selectionRanges.last.startOffset, 3);
        expect(request.selectionRanges.last.endOffset, 5);
        // Legacy pair still reflects the primary selection.
        expect(request.selectionStartOffset, isNotNull);
        expect(request.selectionEndOffset, isNotNull);
      });

      test('clipboard provider resolves into the completion request', () async {
        final model = TextAreaModel(width: 40, height: 6);
        model.setText('x\n');
        model.clipboardProvider = const FixedEditorClipboardProvider('clip!');
        final provider = _SnippetCompletionProvider(
          const EditorCompletionResult(),
        );
        final msg = await model.requestCompletions(provider).execute();
        model.update(msg!);
        expect(provider.lastRequest!.clipboardText, 'clip!');
      });

      test('throwing clipboard provider leaves clipboard unresolved', () async {
        final model = TextAreaModel(width: 40, height: 6);
        model.setText('x\n');
        model.clipboardProvider = _ThrowingClipboardProvider();
        final provider = _SnippetCompletionProvider(
          const EditorCompletionResult(),
        );
        final msg = await model.requestCompletions(provider).execute();
        model.update(msg!);
        expect(provider.lastRequest!.clipboardText, isNull);
      });

      test('OSC 52 reply resumes the held completion request', () async {
        final model = TextAreaModel(width: 40, height: 6);
        model.setText('x\n');
        final provider = _SnippetCompletionProvider(
          const EditorCompletionResult(),
        );

        // The provider is not consulted until the clipboard reply.
        model.requestCompletions(provider, osc52Clipboard: true);
        expect(provider.lastRequest, isNull);

        final (_, resume) = model.update(
          const ClipboardMsg(
            selection: ClipboardSelection.system,
            content: 'from-terminal',
          ),
        );
        expect(resume, isNotNull);
        final msg = await resume!.execute();
        model.update(msg!);
        expect(provider.lastRequest!.clipboardText, 'from-terminal');
      });

      test('OSC 52 timeout proceeds with unresolved clipboard', () async {
        final model = TextAreaModel(width: 40, height: 6);
        model.setText('x\n');
        final provider = _SnippetCompletionProvider(
          const EditorCompletionResult(),
        );

        model.requestCompletions(provider, osc52Clipboard: true);
        final (_, resume) = model.update(
          const TextAreaOsc52ClipboardTimeoutMsg(),
        );
        expect(resume, isNotNull);
        final msg = await resume!.execute();
        model.update(msg!);
        expect(provider.lastRequest!.clipboardText, isNull);
      });

      test('cancelCompletions drops a held OSC 52 request', () async {
        final model = TextAreaModel(width: 40, height: 6);
        model.setText('x\n');
        final provider = _SnippetCompletionProvider(
          const EditorCompletionResult(),
        );

        model.requestCompletions(provider, osc52Clipboard: true);
        model.cancelCompletions();
        final (_, resume) = model.update(
          const ClipboardMsg(
            selection: ClipboardSelection.system,
            content: 'late',
          ),
        );
        expect(resume, isNull);
        expect(provider.lastRequest, isNull);
      });
    });

    test('clearing virtual lines removes them and bumps version', () {
      final model = buildModel();
      model.setVirtualLines(0, ['└─ virtual detail']);
      final versionAfterSet = model.virtualLinesVersion;
      expect(model.view().toString(), contains('virtual detail'));

      model.clearVirtualLines(0);
      expect(model.virtualLinesVersion, greaterThan(versionAfterSet));
      expect(model.view().toString(), isNot(contains('virtual detail')));
      expect(model.virtualLinesAt(0), isEmpty);
    });
  });
}

KeyMsg _keyMsg(int rune) => KeyMsg(Key(KeyType.runes, runes: [rune]));

KeyMsg _tabKeyMsg({bool shift = false}) =>
    KeyMsg(Key(KeyType.tab, shift: shift));

final class _SnippetCompletionProvider implements EditorCompletionProvider {
  _SnippetCompletionProvider(this.result);

  final EditorCompletionResult result;

  EditorCompletionRequest? lastRequest;

  @override
  FutureOr<EditorCompletionResult> provide(EditorCompletionRequest request) {
    lastRequest = request;
    return result;
  }
}

final class _ThrowingClipboardProvider implements EditorClipboardProvider {
  @override
  String? readText() => throw StateError('no clipboard');
}
