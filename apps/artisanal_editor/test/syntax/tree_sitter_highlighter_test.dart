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

    test('evictCache drops the cached entry; re-highlight matches', () async {
      const text = 'int f() { return 42; } // hi\n';
      Future<List<String>> highlightSig() async {
        final decorations = await highlighter.highlight(
          languageId: 'dart',
          document: TextDocument(text: text),
        );
        return [
          for (final d in decorations)
            '${d.startOffset}:${d.endOffset}:${d.styleKey}',
        ];
      }

      final before = await highlightSig();
      expect(before, isNotEmpty);
      highlighter.evictCache();
      // Eviction only loses the hit: results are unchanged.
      expect(await highlightSig(), before);
      // Evicting an already-empty cache is a no-op.
      highlighter.evictCache();
      expect(await highlightSig(), before);
    });

    // Decorations from the prefix cache (text before the first
    // differing byte) must be identical to a cache-free walk, for
    // benign and nasty edits alike.
    group('prefix cache reuse', () {
      const base =
          'int add(int a, int b) {\n'
          '  return a + b; // sum\n'
          '}\n'
          'void main() {\n'
          '  print(add(1, 2));\n'
          '}\n';

      List<String> sig(List<dynamic> decorations) => [
        for (final d in decorations) '${d.startOffset}:${d.endOffset}:${d.styleKey}',
      ];

      Future<List<String>> fresh(String source) async {
        final freshHighlighter =
            await TreeSitterSyntaxHighlighter.initialize();
        return sig(
          await freshHighlighter.highlight(
            languageId: 'dart',
            document: TextDocument(text: source),
          ),
        );
      }

      final edits = <String, String>{
        'insert inside identifier': base.replaceFirst('return', 'retxurn'),
        'insert block comment opener': base.replaceFirst(
          'print',
          '/* print',
        ),
        'delete closing brace': base.substring(0, base.length - 2),
        'append at end': '${base}int extra = 3;\n',
        'edit first line': base.replaceFirst('int add', 'int sub'),
        'unchanged': base,
      };

      for (final entry in edits.entries) {
        test(entry.key, () async {
          // Prime the cache, then highlight the edited text with the
          // same instance; compare against a cache-free instance.
          await highlighter.highlight(
            languageId: 'dart',
            document: TextDocument(text: base),
          );
          final reused = sig(
            await highlighter.highlight(
              languageId: 'dart',
              document: TextDocument(text: entry.value),
            ),
          );
          expect(reused, await fresh(entry.value));
        });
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
