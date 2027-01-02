import 'dart:convert';

import 'package:jaspr_content/jaspr_content.dart' show MarkdownParser;
import 'package:markdown/markdown.dart' as md;

/// Execution is an explicit Markdown choice. Ordinary Dart stays static.
typedef Fence = ({String id, String mode, String source, List<String> answers, String? setup, String? file});

/// Use identical Markdown rules for build-time discovery and page rendering.
/// A fresh syntax instance per page keeps repeated fence ids deterministic.
md.Document docsMarkdown(String pagePath, {void Function(Fence, int)? collect}) => md.Document(
  blockSyntaxes: [
    _DartFenceSyntax(docSlug: _snippetSlug(pagePath), collect: collect),
    ...MarkdownParser.defaultBlockSyntaxes,
  ],
  extensionSet: md.ExtensionSet.gitHubWeb,
);

String _snippetSlug(String pagePath) {
  var relative = pagePath.replaceAll('\\', '/');
  if (relative.startsWith('docs/')) relative = relative.substring(5);
  relative = relative.replaceFirst(RegExp(r'\.mdx?$'), '');
  return relative.toLowerCase().replaceAll(RegExp(r'[/\-]'), '_');
}

class _DartFenceSyntax extends md.BlockSyntax {
  _DartFenceSyntax({required this.docSlug, this.collect});
  final String docSlug;
  final void Function(Fence, int)? collect;
  final _occurrences = <String, int>{};

  static final _example = RegExp(
    r'^ {0,3}<Example\s+(?:id="([^"]+)"|src="([^"]+)"\s+(model|widget)="([A-Za-z]\w*(?:\.[A-Za-z]\w*)?)")\s*/>\s*$',
  );

  static final RegExp openingFence = RegExp(r'^ {0,3}(`{3,}|~{3,})\s*(.*)$');
  static final RegExp closingFence = RegExp(r'^ {0,3}(`{3,}|~{3,})\s*$');

  static bool closes(String line, String marker) {
    final close = closingFence.firstMatch(line)?.group(1);
    return close != null && close[0] == marker[0] && close.length >= marker.length;
  }

  @override
  RegExp get pattern => openingFence;

  @override
  bool canParse(md.BlockParser parser) {
    if (parser.isDone) return false;
    if (parser.current.content.trimLeft().startsWith('<Example ')) return true;
    final match = openingFence.firstMatch(parser.current.content);
    if (match == null) return false;
    final tokens = match.group(2)!.trim().split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
    return tokens.isNotEmpty && tokens.first == 'dart';
  }

  @override
  md.Node? parse(md.BlockParser parser) {
    final line = parser.lines.indexOf(parser.current) + 1;
    if (parser.current.content.trimLeft().startsWith('<Example ')) {
      final match = _example.firstMatch(parser.current.content);
      if (match == null) {
        throw FormatException('$docSlug:$line: expected Example id or src with a model or widget factory');
      }
      parser.advance();
      if (match[1] case final String slug) {
        return md.Element('ExampleEmbed', const [])..attributes.addAll({'slug': slug, 'embedded': 'true'});
      }
      final file = match[2]!;
      final mode = '${match[3]}=${match[4]}';
      final id = _id(file, mode, null);
      collect?.call((id: id, mode: mode, source: '', answers: const <String>[], setup: null, file: file), line);
      return md.Element('DartSnippet', const [])..attributes.addAll({'src': file, 'data-snippet-id': id});
    }
    final opening = openingFence.firstMatch(parser.current.content)!;
    final marker = opening.group(1)!;

    final info = opening.group(2)!.trim();
    parser.advance();
    final lines = <String>[];
    while (!parser.isDone && !closes(parser.current.content, marker)) {
      lines.add(parser.current.content);
      parser.advance();
    }
    if (parser.isDone) throw FormatException('$docSlug:$line: unclosed Dart fence');
    parser.advance();
    final source = lines.join('\n');
    final element = md.Element(info == 'dart' ? 'CodeBlock' : 'DartSnippet', const []);
    element.attributes['data-source'] = base64Url.encode(utf8.encode(source));
    if (info == 'dart') return element;
    final match = RegExp(
      r'^dart\s+(run|static)(?:\s+(main|terminal|(?:model|widget)=[A-Za-z]\w*(?:\.[A-Za-z]\w*)?))?'
      r'(?:\s+setup=([a-z]\w*))?(?:\s+id=([a-z]\w*))?(?:\s+answers=(.*))?$',
    ).firstMatch(info);
    Never invalid(String message) => throw FormatException('$docSlug:$line: $message in "$info"');
    if (match == null) invalid('invalid Dart fence');
    final mode = match[1] == 'static' ? 'static' : match[2] ?? 'body';
    if (mode == 'static' && match[2] != null) invalid('unexpected static entrypoint');
    if (mode != 'body' && match[3] != null) invalid('setup requires statements');
    final answers = <String>[];
    if (match[5] case final String raw) {
      if (mode != 'body' && mode != 'main') invalid('answers require console playback');
      Object? decoded;
      try {
        decoded = jsonDecode(raw);
      } on FormatException {
        invalid('invalid answers JSON');
      }
      if (decoded is! List || decoded.any((item) => item is! String)) invalid('expected a list of strings');
      answers.addAll(decoded.cast<String>());
    }
    final id = _id(info, source, match[4]);
    collect?.call((id: id, mode: mode, source: source, answers: answers, setup: match[3], file: null), line);
    if (mode != 'static') element.attributes['data-snippet-id'] = id;
    return element;
  }

  String _id(String info, String source, String? explicit) {
    // Stable across reorderings. Repeated anonymous blocks get distinct mounts.
    final hash = utf8.encode('$info\n$source').fold<int>(0, (h, b) => (31 * h + b) & 0x7fffffff);
    final key = hash.toRadixString(16);
    final n = _occurrences.update(key, (v) => v + 1, ifAbsent: () => 1);
    final name = explicit ?? 'auto_${key}_$n';
    return 'snippet_${docSlug}_$name';
  }
}
