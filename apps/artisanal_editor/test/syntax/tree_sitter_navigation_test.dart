import 'package:artisanal/editor_core.dart' show FoldKind, TextDocument;
import 'package:artisanal_editor/src/syntax/tree_sitter_navigation.dart';
import 'package:test/test.dart';

void main() {
  group('TreeSitterNavigator', () {
    late TreeSitterNavigator navigator;
    const text = 'void main() {\n  var x = 1 + 2;\n}\n';
    final document = TextDocument(text: text);
    final oneOffset = text.indexOf('1');

    setUpAll(() async {
      navigator = await TreeSitterNavigator.initialize();
    });

    Future<TreeSitterNodeRange?> nav(
      TreeSitterNav op,
      int start,
      int end,
    ) => navigator.navigate(
      languageId: 'dart',
      document: document,
      selectionStart: start,
      selectionEnd: end,
      operation: op,
    );

    String slice(TreeSitterNodeRange range) =>
        text.substring(range.startOffset, range.endOffset);

    test('expand from cursor selects the smallest node', () async {
      final range = await nav(TreeSitterNav.expand, oneOffset, oneOffset);
      expect(range, isNotNull);
      expect(slice(range!), '1');
    });

    test('parent selects the enclosing expression', () async {
      final expanded = await nav(TreeSitterNav.expand, oneOffset, oneOffset);
      final parent = await nav(
        TreeSitterNav.parent,
        expanded!.startOffset,
        expanded.endOffset,
      );
      expect(parent, isNotNull);
      expect(slice(parent!), '1 + 2');
    });

    test('child of an exact node selects its first child', () async {
      final expr = await nav(TreeSitterNav.expand, oneOffset, oneOffset);
      final parent = await nav(
        TreeSitterNav.parent,
        expr!.startOffset,
        expr.endOffset,
      );
      final child = await nav(
        TreeSitterNav.child,
        parent!.startOffset,
        parent.endOffset,
      );
      expect(child, isNotNull);
      expect(slice(child!), '1');
    });

    test('shrink from the expression returns to the literal', () async {
      final expr = await nav(TreeSitterNav.expand, oneOffset, oneOffset);
      final parent = await nav(
        TreeSitterNav.parent,
        expr!.startOffset,
        expr.endOffset,
      );
      final shrunk = await nav(
        TreeSitterNav.shrink,
        parent!.startOffset,
        parent.endOffset,
      );
      expect(shrunk, isNotNull);
      expect(slice(shrunk!), '1');
    });

    test('next sibling moves within the same parent', () async {
      final expanded = await nav(TreeSitterNav.expand, oneOffset, oneOffset);
      final sibling = await nav(
        TreeSitterNav.nextSibling,
        expanded!.startOffset,
        expanded.endOffset,
      );
      expect(sibling, isNotNull);
      // The operator token is the next sibling of `1` in `1 + 2`.
      expect(slice(sibling!), '+');
    });

    test('findNamed locates function declarations', () async {
      final doc = TextDocument(
        text: 'void first() {}\n\nvoid second() {\n  var x = 1;\n}\n',
      );
      final found = await navigator.findNamed(
        languageId: 'dart',
        document: doc,
        fromOffset: 0,
        forward: true,
        matches: TreeSitterNavigator.isCallableDeclarationKind,
      );
      expect(found, isNotNull);
    });

    test('describeSubtree renders the spanning subtree', () async {
      final start = text.indexOf('var x');
      final end = text.indexOf(';', start);
      final description = await navigator.describeSubtree(
        languageId: 'dart',
        document: document,
        selectionStart: start,
        selectionEnd: end,
      );
      expect(description, isNotNull);
      expect(description, contains('initialized_variable_definition'));
      expect(description, contains('decimal_integer_literal'));
    });

    test('describeSubtree at a cursor shows the smallest node', () async {
      final description = await navigator.describeSubtree(
        languageId: 'dart',
        document: document,
        selectionStart: oneOffset,
        selectionEnd: oneOffset,
      );
      expect(description, contains('decimal_integer_literal'));
    });

    test('nodesOfKind collects every matching node', () async {
      final doc = TextDocument(
        text: 'void main() { var x = helper(); }\n',
      );
      final nodes = await navigator.nodesOfKind(
        languageId: 'dart',
        document: doc,
        matches: (kind) => kind == 'identifier',
      );
      final texts = [
        for (final node in nodes)
          doc.text.substring(node.startOffset, node.endOffset),
      ];
      expect(texts, ['main', 'x', 'helper']);
    });

    test('findNamed locates blocks for ]o/[o motions', () async {
      expect(TreeSitterNavigator.isBlockNodeKind('block'), isTrue);
      expect(TreeSitterNavigator.isBlockNodeKind('switch_block'), isTrue);
      expect(TreeSitterNavigator.isBlockNodeKind('compound_statement'), isTrue);
      expect(TreeSitterNavigator.isBlockNodeKind('identifier'), isFalse);

      final doc = TextDocument(
        text: 'void first() {\n  var a = 1;\n}\nvoid second() {\n  var b = 2;\n}\n',
      );
      final insideFirst = doc.text.indexOf('var a');
      final next = await navigator.findNamed(
        languageId: 'dart',
        document: doc,
        fromOffset: insideFirst,
        forward: true,
        matches: TreeSitterNavigator.isBlockNodeKind,
      );
      expect(next, isNotNull);
      expect(doc.positionForOffset(next!.startOffset).line, 3);

      final prev = await navigator.findNamed(
        languageId: 'dart',
        document: doc,
        fromOffset: next.startOffset,
        forward: false,
        matches: TreeSitterNavigator.isBlockNodeKind,
      );
      expect(prev, isNotNull);
      expect(doc.positionForOffset(prev!.startOffset).line, 0);
    });

    test('foldKindsFromQuery extracts @fold captures', () {
      // Bracket alternation applying @fold to every alternative.
      final bracketed = TreeSitterNavigator.foldKindsFromQuery('''
        [
          (protocol_body)
          (class_body)
          (switch_entry)
        ] @fold
      ''');
      expect(bracketed, {'protocol_body', 'class_body', 'switch_entry'});

      // Individual captures, comments, and a predicate.
      final individual = TreeSitterNavigator.foldKindsFromQuery('''
        ; comment with (fake_kind) @fold inside
        (function_definition) @fold
        (block) @fold
        (call_expression
          arguments: (argument_list) @fold)
        (#match? @fold "x")
      ''');
      expect(
        individual,
        containsAll(['function_definition', 'block', 'argument_list']),
      );
      expect(individual, isNot(contains('fake_kind')));
    });

    test('evaluateFoldQuery honors child patterns and predicates', () async {
      final doc = TextDocument(
        text:
            'def a():\n'
            '    skipme()\n'
            '    more()\n'
            'def b():\n'
            '    run()\n'
            '    more()\n'
            'def main():\n'
            '    if True:\n'
            '        x = 1\n'
            '        deep()\n',
      );
      final folds = await navigator.evaluateFoldQuery(
        languageId: 'python',
        document: doc,
        query: '''
(function_definition
  (block) @fold (#not-match? @fold "skipme"))
''',
      );
      final spans = folds.map((f) => (f.startLine, f.endLine)).toList();
      // b's and main's body blocks pass (child pattern requires
      // the block to sit under a function_definition).
      expect(spans, containsAll([(4, 5), (7, 9)]));
      // a's block is excluded by the predicate.
      expect(folds.any((f) => f.startLine == 1), isFalse);
      // The if-body block is not under a function_definition.
      expect(folds.any((f) => f.startLine == 8), isFalse);
    });

    test('plus quantifier requires at least one match', () async {
      final doc = TextDocument(
        text:
            'void a() {\n  run();\n}\n'
            'void b() {\n  var x = 1;\n}\n',
      );
      final folds = await navigator.evaluateFoldQuery(
        languageId: 'dart',
        document: doc,
        query: '((block (expression_statement)+) @fold)',
      );
      // Only a's block contains an expression_statement.
      expect(folds.map((f) => (f.startLine, f.endLine)).toList(), [(0, 2)]);
    });

    test('kind predicates #is?/#has?/#has-child? filter matches', () async {
      final doc = TextDocument(
        text:
            'def a():\n'
            '    if True:\n'
            '        x = 1\n'
            '    return a\n',
      );
      Future<List<(int, int)>> spans(String query) async {
        final folds = await navigator.evaluateFoldQuery(
          languageId: 'python',
          document: doc,
          query: query,
        );
        return folds.map((f) => (f.startLine, f.endLine)).toList();
      }

      expect(
        await spans('(if_statement) @fold (#is? if_statement @fold)'),
        [(1, 2)],
      );
      expect(
        await spans('(if_statement) @fold (#is-not? block @fold)'),
        [(1, 2)],
      );
      expect(
        await spans('(function_definition) @fold (#has? if_statement @fold)'),
        [(0, 3)],
      );
      expect(
        await spans(
          '(function_definition) @fold (#has-child? block @fold)',
        ),
        [(0, 3)],
      );
      // if_statement is a descendant, not a direct child.
      expect(
        await spans(
          '(function_definition) @fold (#has-child? if_statement @fold)',
        ),
        isEmpty,
      );
    });

    test('#strip! trims captures for #eq? and #set! is inert', () async {
      final doc = TextDocument(
        text:
            'def a():\n'
            '    if True:\n'
            '        x = 1\n'
            '    return a\n',
      );
      final stripped = await navigator.evaluateFoldQuery(
        languageId: 'python',
        document: doc,
        query:
            '(function_definition (block) @fold (#strip! @fold) '
            '(#eq? @fold "if True:\\n        x = 1\\n    return a"))',
      );
      expect(stripped.map((f) => (f.startLine, f.endLine)).toList(), [
        (1, 3),
      ]);

      final withSet = await navigator.evaluateFoldQuery(
        languageId: 'python',
        document: doc,
        query: '(if_statement) @fold (#set! fold.kind "if")',
      );
      expect(withSet.map((f) => (f.startLine, f.endLine)).toList(), [(1, 2)]);
    });

    test('bundled java/javascript/cpp queries fold bodies', () async {
      final java = await navigator.computeFolds(
        languageId: 'java',
        document: TextDocument(
          text: 'class Foo {\nvoid m() {\nrun();\n}\n}\n',
        ),
      );
      final javaSpans = java.map((f) => (f.startLine, f.endLine)).toList();
      expect(javaSpans, containsAll([(0, 4), (1, 3)]));

      final js = await navigator.computeFolds(
        languageId: 'javascript',
        document: TextDocument(
          text: 'function f() {\nrun();\n}\nconst xs = [\n  1,\n  2,\n];\n',
        ),
      );
      final jsSpans = js.map((f) => (f.startLine, f.endLine)).toList();
      expect(jsSpans, containsAll([(0, 2), (3, 6)]));

      final cpp = await navigator.computeFolds(
        languageId: 'cpp',
        document: TextDocument(
          text: 'namespace N {\nint f() {\nreturn 1;\n}\n}\n',
        ),
      );
      final cppSpans = cpp.map((f) => (f.startLine, f.endLine)).toList();
      expect(cppSpans, containsAll([(0, 4), (1, 3)]));
    });

    test('trailing anchors require the last named child', () async {
      final doc = TextDocument(
        text:
            'void a() {\n  run();\n}\n'
            'void b() {\n  var x = 1;\n}\n',
      );
      final folds = await navigator.evaluateFoldQuery(
        languageId: 'dart',
        document: doc,
        query: '((block . (expression_statement) .) @fold)',
      );
      // Only a's block has a lone expression_statement as both
      // its first and last named child.
      expect(folds.map((f) => (f.startLine, f.endLine)).toList(), [(0, 2)]);
    });

    test('token kinds work in #has? predicates', () async {
      final doc = TextDocument(
        text:
            'def a():\n'
            '    if True:\n'
            '        x = 1\n'
            '    return a\n',
      );
      final positive = await navigator.evaluateFoldQuery(
        languageId: 'python',
        document: doc,
        query: '(if_statement) @fold (#has? "if" @fold)',
      );
      expect(positive.map((f) => (f.startLine, f.endLine)).toList(), [
        (1, 2),
      ]);

      final negative = await navigator.evaluateFoldQuery(
        languageId: 'python',
        document: doc,
        query: '(if_statement) @fold (#has? "while" @fold)',
      );
      expect(negative, isEmpty);
    });

    test('bundled ruby/lua/kotlin/php/scala queries fold bodies', () async {
      Future<List<(int, int)>> spans(String lang, String text) async {
        final folds = await navigator.computeFolds(
          languageId: lang,
          document: TextDocument(text: text),
        );
        return folds.map((f) => (f.startLine, f.endLine)).toList();
      }

      expect(
        await spans(
          'ruby',
          'def foo\nrun\nend\n\nclass Bar\ndef m\nx\nend\nend\n',
        ),
        containsAll([(0, 2), (4, 8)]),
      );
      expect(
        await spans('lua', 'function f()\nrun()\nend\n\nlocal t = {\n1,\n}\n'),
        containsAll([(0, 2), (4, 6)]),
      );
      expect(
        await spans(
          'kotlin',
          'fun f() {\nrun()\n}\n\nclass C {\nfun m() {\nx()\n}\n}\n',
        ),
        containsAll([(0, 2), (4, 8)]),
      );
      expect(
        await spans(
          'php',
          '<?php\nfunction f() {\nrun();\n}\nclass C {\nfunction m() {\nx();\n}\n}\n',
        ),
        containsAll([(1, 3), (4, 8)]),
      );
      expect(
        await spans(
          'scala',
          'class C {\ndef f(): Unit = {\nrun()\n}\n}\nobject O {\nval x = List(\n1,\n2)\n}\n',
        ),
        containsAll([(0, 4), (5, 9)]),
      );
    });

    test('anchors enforce adjacency including anonymous tokens', () async {
      final doc = TextDocument(text: 'f(\n  1,\n  2)\n');
      final folds = await navigator.evaluateFoldQuery(
        languageId: 'python',
        document: doc,
        query: '((argument_list (integer) . "," . (integer)) @fold)',
      );
      expect(folds.map((f) => (f.startLine, f.endLine)).toList(), [(0, 2)]);
    });

    test('bundled typescript/bash/html/css/json/yaml queries fold', () async {
      Future<List<(int, int)>> spans(String lang, String text) async {
        final folds = await navigator.computeFolds(
          languageId: lang,
          document: TextDocument(text: text),
        );
        return folds.map((f) => (f.startLine, f.endLine)).toList();
      }

      expect(
        await spans(
          'typescript',
          'function f() {\nrun()\n}\nconst xs = [\n1,\n2,\n];\n',
        ),
        containsAll([(0, 2), (3, 6)]),
      );
      expect(
        await spans(
          'bash',
          'f() {\nrun\n}\n\nif true; then\necho hi\nfi\n',
        ),
        containsAll([(0, 2), (4, 6)]),
      );
      expect(
        await spans(
          'html',
          '<html>\n<body>\n<div>\n<p>hi</p>\n</div>\n</body>\n</html>\n',
        ),
        containsAll([(0, 6), (2, 4)]),
      );
      expect(
        await spans(
          'css',
          'a {\ncolor: red;\n}\n@media screen {\nb {\nmargin: 0;\n}\n}\n',
        ),
        containsAll([(0, 2), (3, 7)]),
      );
      expect(
        await spans('json', '{\n"a": [\n1,\n2\n],\n"b": {\n"c": 1\n}\n}\n'),
        containsAll([(0, 8), (1, 4)]),
      );
      expect(
        await spans(
          'yaml',
          'root:\n- name: x\n  tags:\n  - a\n  - b\n- name: y\nother: 1\n',
        ),
        // Upstream folds capture block_mapping_pair (0,5) and
        // block_sequence_item ranges, not the whole sequence.
        containsAll([(0, 5), (1, 4)]),
      );
    });

    test('wildcard anchors match exact siblings', () async {
      final doc = TextDocument(text: 'f(\n  1,\n  2)\n');
      // `_` matches the opening paren at the exact first position,
      // "," the exact second position.
      final folds = await navigator.evaluateFoldQuery(
        languageId: 'python',
        document: doc,
        query: '((argument_list . "(" . (integer) . "," . (integer)) @fold)',
      );
      expect(folds.map((f) => (f.startLine, f.endLine)).toList(), [(0, 2)]);

      // The comma is not immediately after "(" (an integer is),
      // so the anchored match must fail.
      final noMatch = await navigator.evaluateFoldQuery(
        languageId: 'python',
        document: doc,
        query: '((argument_list . "(" . ",") @fold)',
      );
      expect(noMatch, isEmpty);

      // A wildcard can also bind the first named child: `_` =
      // first integer, then the comma is its exact next sibling.
      final wildcard = await navigator.evaluateFoldQuery(
        languageId: 'python',
        document: doc,
        query: '((argument_list . _ . ",") @fold)',
      );
      expect(wildcard.map((f) => (f.startLine, f.endLine)).toList(), [
        (0, 2),
      ]);
    });

    test('bundled markdown/toml queries fold sections', () async {
      Future<List<(int, int)>> spans(String lang, String text) async {
        final folds = await navigator.computeFolds(
          languageId: lang,
          document: TextDocument(text: text),
        );
        return folds.map((f) => (f.startLine, f.endLine)).toList();
      }

      expect(
        await spans(
          'markdown',
          '# Title\n\n- item one\n- item two\n\n```dart\ncode\nmore\n```\n\n> quote line\n> more quote\n',
        ),
        // Upstream: section (trimmed), the list under it (trimmed
        // to line 3 by #trim!), and the fenced code block. No
        // block_quote capture upstream.
        containsAll([(0, 11), (2, 3), (5, 8)]),
      );
      expect(
        await spans(
          'toml',
          '[package]\nname = "x"\n\n[dependencies]\nserde = "1"\ntokio = { version = "1", features = [\n"full",\n] }\n',
        ),
        containsAll([(3, 7), (5, 7)]),
      );
    });

    test('bundled python query folds the whole function', () async {
      final doc = TextDocument(
        text: 'def f(\n    a,\n    b\n):\n    return a\n',
      );
      final folds = await navigator.computeFolds(
        languageId: 'python',
        document: doc,
      );
      // Indent folds would stop at line 2; the function_definition
      // capture spans the whole definition.
      expect(
        folds.any((f) => f.startLine == 0 && f.endLine == 4),
        isTrue,
        reason: 'expected fold 0-4, got $folds',
      );
    });

    test('computeFolds finds multiline function bodies', () async {
      final doc = TextDocument(
        text: 'void main() {\nhelper();\n}\nvoid after() {}\n',
      );
      final folds = await navigator.computeFolds(
        languageId: 'dart',
        document: doc,
      );
      expect(
        folds.any(
          (f) =>
              f.startLine == 0 && f.endLine == 2 && f.kind == FoldKind.syntax,
        ),
        isTrue,
        reason: 'expected a syntax fold over lines 0-2, got $folds',
      );
      // The single-line function contributes no fold.
      expect(folds.any((f) => f.startLine == 3), isFalse);
    });

    test('computeFolds memoizes on identical or equal text', () async {
      final memoText = 'void main() {\nhelper();\n}\nvoid after() {}\n';
      final first = await navigator.computeFolds(
        languageId: 'dart',
        document: TextDocument(text: memoText),
      );
      expect(first, isNotEmpty);
      // Fresh TextDocument, same text instance: cached, not reparsed.
      final second = await navigator.computeFolds(
        languageId: 'dart',
        document: TextDocument(text: memoText),
      );
      expect(identical(second, first), isTrue);
      expect(second.map((f) => (f.startLine, f.endLine)).toList(), [
        for (final f in first) (f.startLine, f.endLine),
      ]);

      // Equal content in a different string instance hits the memo
      // too (the parse cache's equality fallback, shared key): a
      // fresh TextDocument wrapper materializes a new joined
      // string per call in the workspace flow.
      final copy = String.fromCharCodes(memoText.codeUnits);
      final copied = await navigator.computeFolds(
        languageId: 'dart',
        document: TextDocument(text: copy),
      );
      expect(identical(copied, first), isTrue);
      expect(copied.map((f) => (f.startLine, f.endLine)).toList(), [
        for (final f in first) (f.startLine, f.endLine),
      ]);

      // Changed text recomputes.
      final changed = await navigator.computeFolds(
        languageId: 'dart',
        document: TextDocument(
          text: '$memoText\nvoid extra() {\nmore();\n}\n',
        ),
      );
      expect(identical(changed, first), isFalse);
      expect(changed.any((f) => f.startLine == 5 && f.endLine == 7), isTrue);
      expect(changed.any((f) => f.startLine == 0 && f.endLine == 2), isTrue);
    });

    test('evictCaches clears parse and folds caches; results unchanged',
        () async {
      final evictText = 'void main() {\n  var x = 1 + 2;\n}\n';
      final offset = evictText.indexOf('1');
      final folds = await navigator.computeFolds(
        languageId: 'dart',
        document: TextDocument(text: evictText),
      );
      expect(folds.map((f) => (f.startLine, f.endLine)).toList(), [(0, 2)]);
      // Memo warm: same text instance returns the cached list.
      final warm = await navigator.computeFolds(
        languageId: 'dart',
        document: TextDocument(text: evictText),
      );
      expect(identical(warm, folds), isTrue);

      navigator.evictCaches();

      // Folds memo cleared: a fresh list, same spans.
      final after = await navigator.computeFolds(
        languageId: 'dart',
        document: TextDocument(text: evictText),
      );
      expect(identical(after, folds), isFalse);
      expect(after.map((f) => (f.startLine, f.endLine)).toList(), [(0, 2)]);
      // Parse cache cleared: navigation still parses correctly.
      final nav = await navigator.navigate(
        languageId: 'dart',
        document: TextDocument(text: evictText),
        selectionStart: offset,
        selectionEnd: offset,
        operation: TreeSitterNav.expand,
      );
      expect(nav, isNotNull);
      expect(evictText.substring(nav!.startOffset, nav.endOffset), '1');
      // Evicting empty caches is a no-op.
      navigator.evictCaches();
      TreeSitterNavigator.evictSharedCaches();
    });

    test('parsed tree is reused across calls for the same text '
        'instance and recomputed on change', () async {
      final sharedText = 'void main() {\n  var x = 1 + 2;\n}\n';
      final offset = sharedText.indexOf('1');

      // First call parses and populates the single-entry cache.
      final first = await navigator.navigate(
        languageId: 'dart',
        document: TextDocument(text: sharedText),
        selectionStart: offset,
        selectionEnd: offset,
        operation: TreeSitterNav.expand,
      );
      expect(first, isNotNull);
      expect(
        sharedText.substring(first!.startOffset, first.endOffset),
        '1',
      );

      // Fresh TextDocument wrappers around the same text instance
      // reuse the cached parse: navigate results are unchanged,
      // and computeFolds (its own memo still cold for this text)
      // derives identical folds from the cached tree.
      final second = await navigator.navigate(
        languageId: 'dart',
        document: TextDocument(text: sharedText),
        selectionStart: offset,
        selectionEnd: offset,
        operation: TreeSitterNav.expand,
      );
      expect(second, isNotNull);
      expect(
        (second!.startOffset, second.endOffset, second.kind),
        (first.startOffset, first.endOffset, first.kind),
      );
      final folds = await navigator.computeFolds(
        languageId: 'dart',
        document: TextDocument(text: sharedText),
      );
      expect(folds.map((f) => (f.startLine, f.endLine)).toList(), [(0, 2)]);

      // Same length, different content and instance: no stale
      // folds from the cached tree (single-line body folds none).
      final singleLine = 'void main() { helper(); }\n';
      final padded =
          singleLine + ' ' * (sharedText.length - singleLine.length);
      expect(padded.length, sharedText.length);
      final stale = await navigator.computeFolds(
        languageId: 'dart',
        document: TextDocument(text: padded),
      );
      expect(stale, isEmpty);

      // Changed text recomputes instead of serving the old tree.
      final changedText = '$sharedText\nvoid extra() {\nmore();\n}\n';
      final changed = await navigator.computeFolds(
        languageId: 'dart',
        document: TextDocument(text: changedText),
      );
      expect(changed.map((f) => (f.startLine, f.endLine)).toList(), [
        (0, 2),
        (4, 6),
      ]);
      final changedNav = await navigator.navigate(
        languageId: 'dart',
        document: TextDocument(text: changedText),
        selectionStart: offset,
        selectionEnd: offset,
        operation: TreeSitterNav.expand,
      );
      expect(changedNav, isNotNull);
      expect(
        changedText.substring(changedNav!.startOffset, changedNav.endOffset),
        '1',
      );
    });

    test('expand twice reaches the variable declaration', () async {
      var range = await nav(TreeSitterNav.expand, oneOffset, oneOffset);
      range = await nav(
        TreeSitterNav.expand,
        range!.startOffset,
        range.endOffset,
      );
      range = await nav(
        TreeSitterNav.expand,
        range!.startOffset,
        range.endOffset,
      );
      expect(range, isNotNull);
      expect(slice(range!), contains('var x = 1 + 2'));
    });
  });
}
