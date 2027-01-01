import 'dart:convert';

import 'package:markdown/markdown.dart' as md;

/// Intercepts fenced Dart code blocks.
///
/// A fence whose info string starts with `dart` is emitted as a server
/// component:
/// * `dart full` and `dart runner` fences (any number of extra
///   whitespace-separated tokens) become `<FullSnippet data-source="...">`
///   elements: first 15 lines plus a `<details>` disclosure with the complete
///   highlighted source, and a hosted live demo when one was generated.
/// * Any other `dart` fence becomes a `<CodeBlock data-source="...">`
///   element: highlighted and scroll-capped in a `.code-block` container.
///
/// When constructed with a document slug, each `full` or `runner` fence also
/// carries the deterministic `data-snippet-id` (`snippet_<docslug>_<fenceIndex>`)
/// that matches `website/tool/generate_native_demos.dart`, so runnable snippets
/// and wrapped fragments can embed their native live demo.
///
/// Fences for other languages fall through to the standard Markdown fence
/// syntax and remain plain `<pre><code>` blocks.
class DartFenceSyntax extends md.BlockSyntax {
  DartFenceSyntax({this.docSlug = ''});

  /// Docs-relative path slug (e.g. `guides_tui`) for the current page.
  final String docSlug;

  /// Zero-based ordinal among `dart full` and `dart runner` fences in the
  /// current document.
  int _fenceIndex = 0;

  static final RegExp openingFence = RegExp(r'^ {0,3}(`{3,}|~{3,})\s*(.*)$');
  static final RegExp closingFence = RegExp(r'^ {0,3}(`{3,}|~{3,})\s*$');

  static bool closes(String line, String marker) {
    final close = closingFence.firstMatch(line)?.group(1);
    return close != null && close[0] == marker[0] && close.length >= marker.length;
  }

  static String snippetId(String slug, int index) => 'snippet_${slug}_$index';

  @override
  RegExp get pattern => openingFence;

  @override
  bool canParse(md.BlockParser parser) {
    if (parser.isDone) return false;
    final match = openingFence.firstMatch(parser.current.content);
    if (match == null) return false;
    final tokens = match.group(2)!.trim().split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
    return tokens.isNotEmpty && tokens.first == 'dart';
  }

  @override
  md.Node? parse(md.BlockParser parser) {
    final opening = openingFence.firstMatch(parser.current.content)!;
    final marker = opening.group(1)!;
    final tokens = opening.group(2)!.trim().split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
    final isFull = tokens.length >= 2 && tokens.skip(1).contains('full');
    final isRunner = tokens.length >= 2 && !isFull && tokens.skip(1).contains('runner');
    final isMarked = isFull || isRunner;
    parser.advance();

    final codeLines = <String>[];
    while (!parser.isDone) {
      if (closes(parser.current.content, marker)) {
        parser.advance();
        break;
      }
      codeLines.add(parser.current.content);
      parser.advance();
    }

    final source = codeLines.join('\n');
    final element = md.Element(isMarked ? 'FullSnippet' : 'CodeBlock', const []);
    element.attributes['data-source'] = base64Url.encode(utf8.encode(source));
    if (isMarked) {
      final fenceIndex = _fenceIndex++;
      if (docSlug.isNotEmpty) {
        element.attributes['data-snippet-id'] = snippetId(docSlug, fenceIndex);
      }
    }
    return element;
  }
}
