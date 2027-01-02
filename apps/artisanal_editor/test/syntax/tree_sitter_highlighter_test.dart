import 'package:artisanal/editor_core.dart' show TextDocument;
import 'package:artisanal_editor/artisanal_editor.dart'
    show TreeSitterSyntaxHighlighter, treeSitterStyleForNodeKind;
import 'package:test/test.dart';

void main() {
  group('TreeSitterSyntaxHighlighter.highlight', () {
    late TreeSitterSyntaxHighlighter highlighter;

    setUpAll(() async {
      highlighter = await TreeSitterSyntaxHighlighter.initialize();
    });

    test('produces keyword, number, and comment decorations', () async {
      const text = 'int f() { return 42; } // hi\n';
      final decorations = await highlighter.highlight(
        languageId: 'dart',
        document: TextDocument(text: text),
      );

      String slice(int start, int end) => text.substring(start, end);
      final bySlice = <String, String>{
        for (final d in decorations)
          slice(d.startOffset, d.endOffset): d.styleKey,
      };
      expect(bySlice['return'], 'syntax.keyword');
      expect(bySlice['42'], 'syntax.literal.number');
      expect(bySlice['// hi'], 'syntax.comment');

      // Batched sibling traversal must keep depth-first pre-order:
      // decoration starts never go backwards.
      for (var i = 1; i < decorations.length; i++) {
        expect(
          decorations[i].startOffset,
          greaterThanOrEqualTo(decorations[i - 1].startOffset),
        );
      }
    });

    test('empty document produces no decorations', () async {
      expect(
        await highlighter.highlight(
          languageId: 'dart',
          document: TextDocument(text: ''),
        ),
        isEmpty,
      );
    });
  });
  test('maps common Tree-sitter nodes to CodeEditor syntax slots', () {
    expect(treeSitterStyleForNodeKind('return'), 'syntax.keyword');
    expect(
      treeSitterStyleForNodeKind('string_literal'),
      'syntax.literal.string',
    );
    expect(
      treeSitterStyleForNodeKind('decimal_integer_literal'),
      contains('number'),
    );
    expect(treeSitterStyleForNodeKind('line_comment'), 'syntax.comment');
    expect(
      treeSitterStyleForNodeKind(
        'identifier',
        parentKind: 'function_signature',
      ),
      'syntax.name.function',
    );
  });
}
