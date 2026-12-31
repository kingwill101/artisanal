import 'dart:io';

import 'package:artisanal_docs/markdown/dart_fence_syntax.dart';
import 'package:artisanal_docs/server/live_demos.dart';
import 'package:path/path.dart' as p;

List<String> _walkDocsMarkdown(String dir, String docsRoot, [List<String>? files]) {
  final out = files ?? <String>[];
  final entries = Directory(dir).listSync()..sort((a, b) => p.basename(a.path).compareTo(p.basename(b.path)));
  for (final entity in entries) {
    final absolute = entity.path;
    if (entity is Directory) {
      // docs/examples/ is generated from examples.json, not hand-written docs.
      if (p.equals(absolute, p.join(docsRoot, 'examples'))) continue;
      _walkDocsMarkdown(absolute, docsRoot, out);
    } else if (entity is File && entity.path.endsWith('.md')) {
      out.add(absolute);
    }
  }
  return out..sort();
}

class DocSnippet {
  DocSnippet({
    required this.id,
    required this.docPath,
    required this.docRelativePath,
    required this.fenceIndex,
    required this.fenceLine,
    required this.source,
  });

  final String id;
  final String docPath;
  final String docRelativePath;
  final int fenceIndex;
  final int fenceLine;
  final String source;
}

List<DocSnippet> _extractDartFullFences(String filePath, String docRelativePath) {
  final lines = File(filePath).readAsStringSync().split(RegExp(r'\r?\n'));
  final snippets = <DocSnippet>[];
  var fenceIndex = 0;
  var i = 0;
  while (i < lines.length) {
    final opening = DartFenceSyntax.openingFence.firstMatch(lines[i]);
    if (opening == null) {
      i += 1;
      continue;
    }
    final marker = opening.group(1)!;
    var close = i + 1;
    while (close < lines.length) {
      if (DartFenceSyntax.closes(lines[close], marker)) break;
      close += 1;
    }
    if (close >= lines.length) {
      throw FormatException('docs/$docRelativePath:${i + 1}: unterminated code fence');
    }
    final tokens = opening.group(2)!.trim().split(RegExp(r'\s+')).where((token) => token.isNotEmpty).toList();
    final isDart = tokens.isNotEmpty && tokens.first == 'dart';
    if (isDart && tokens.skip(1).contains('full')) {
      final docSlug = snippetDocSlugForPagePath(docRelativePath);
      final id = DartFenceSyntax.snippetId(docSlug, fenceIndex);
      snippets.add(
        DocSnippet(
          id: id,
          docPath: 'docs/$docRelativePath',
          docRelativePath: docRelativePath,
          fenceIndex: fenceIndex,
          fenceLine: i + 1,
          source: lines.sublist(i + 1, close).join('\n'),
        ),
      );
      fenceIndex += 1;
    }
    i = close + 1;
  }
  return snippets;
}

/// Shared by snippet validation and browser demo generation.
({List<DocSnippet> snippets, List<String> errors}) scanDocs(String docsDir) {
  final allSnippets = <DocSnippet>[];
  final errors = <String>[];
  if (Directory(docsDir).existsSync()) {
    for (final filePath in _walkDocsMarkdown(docsDir, docsDir)) {
      final docRelativePath = p.relative(filePath, from: docsDir).replaceAll('\\', '/');
      try {
        allSnippets.addAll(_extractDartFullFences(filePath, docRelativePath));
      } on FormatException catch (error) {
        errors.add(error.message);
      }
    }
  }
  return (snippets: allSnippets, errors: errors);
}
