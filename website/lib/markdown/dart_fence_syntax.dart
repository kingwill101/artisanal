import 'dart:convert';

import 'package:markdown/markdown.dart' as md;

/// Intercepts fenced Dart code blocks.
///
/// A fence whose info string starts with `dart` is emitted as a server
/// component:
/// * `dart full` (any number of extra whitespace-separated tokens) becomes a
///   `<FullSnippet data-source="...">` element: first 15 lines plus a
///   `<details>` disclosure with the complete highlighted source.
/// * Any other `dart` fence becomes a `<CodeBlock data-source="...">`
///   element: highlighted and scroll-capped in a `.code-block` container.
///
/// When constructed with a document slug, each `full` fence also carries the
/// deterministic `data-snippet-id` (`snippet_<docslug>_<fenceIndex>`) that
/// matches `website/tool/generate_native_demos.dart`, so runnable snippets
/// can embed their native live demo.
///
/// Fences for other languages fall through to the standard Markdown fence
/// syntax and remain plain `<pre><code>` blocks.
class DartFenceSyntax extends md.BlockSyntax {
  DartFenceSyntax({this.docSlug = ''});

  /// Docs-relative path slug (e.g. `guides_tui`) for the current page.
  final String docSlug;

  /// Zero-based ordinal among `dart full` fences in the current document.
  int _fenceIndex = 0;

  static final RegExp _opening = RegExp(r'^ {0,3}(`{3,}|~{3,})\s*(.*)$');
  static final RegExp _closing = RegExp(r'^ {0,3}(`{3,}|~{3,})\s*$');

  @override
  RegExp get pattern => _opening;

  @override
  bool canParse(md.BlockParser parser) {
    if (parser.isDone) return false;
    final match = _opening.firstMatch(parser.current.content);
    if (match == null) return false;
    final tokens = match.group(2)!.trim().split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
    return tokens.isNotEmpty && tokens.first == 'dart';
  }

  @override
  md.Node? parse(md.BlockParser parser) {
    final opening = _opening.firstMatch(parser.current.content)!;
    final marker = opening.group(1)!;
    final tokens = opening.group(2)!.trim().split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
    final isFull = tokens.length >= 2 && tokens.skip(1).contains('full');
    final markerChar = marker[0];
    final markerLength = marker.length;
    parser.advance();

    final codeLines = <String>[];
    while (!parser.isDone) {
      final close = _closing.firstMatch(parser.current.content);
      if (close != null &&
          close.group(1)![0] == markerChar &&
          close.group(1)!.length >= markerLength) {
        parser.advance();
        break;
      }
      codeLines.add(parser.current.content);
      parser.advance();
    }

    final source = codeLines.join('\n');
    final element = md.Element(isFull ? 'FullSnippet' : 'CodeBlock', const []);
    element.attributes['data-source'] = base64Url.encode(utf8.encode(source));
    if (isFull) {
      final fenceIndex = _fenceIndex++;
      if (docSlug.isNotEmpty) {
        element.attributes['data-snippet-id'] = 'snippet_${docSlug}_$fenceIndex';
      }
    }
    return element;
  }
}
