import 'dart:convert';

import 'package:markdown/markdown.dart' as md;

/// Intercepts fenced code blocks whose info string is `dart full` (any number
/// of extra whitespace-separated tokens allowed after `dart`).
///
/// The block is emitted as a `<FullSnippet data-source="...">` element, which
/// the site registers as a `CustomComponent` so it renders through the server
/// snippet component (first 15 lines + `<details>` with the full source).
/// Non-`full` fences fall through to the standard Markdown fence syntax and
/// render as plain `<pre><code>` blocks.
class FullDartFenceSyntax extends md.BlockSyntax {
  const FullDartFenceSyntax();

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
    return tokens.length >= 2 && tokens[0] == 'dart' && tokens.skip(1).contains('full');
  }

  @override
  md.Node? parse(md.BlockParser parser) {
    final opening = _opening.firstMatch(parser.current.content)!;
    final marker = opening.group(1)!;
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
    final element = md.Element('FullSnippet', const []);
    element.attributes['data-source'] = base64Url.encode(utf8.encode(source));
    return element;
  }
}
