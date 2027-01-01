import 'package:artisanal_docs/server/repo_files.dart';

import 'dart:io';

import 'package:artisanal_docs/markdown/dart_fence_syntax.dart';
import 'package:artisanal_docs/server/live_demos.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:path/path.dart' as p;

class DocSnippet {
  DocSnippet(this.fence, this.docPath, this.fenceLine);
  final Fence fence;
  final String docPath;
  final int fenceLine;
  String get id => fence.id;
  String get source => fence.source;
  bool get isRunner => fence.mode == 'body';
}

/// Collect the same blocks the server renders, including Markdown nesting rules.
({List<DocSnippet> snippets, List<String> errors}) scanDocs(String docsDir) {
  final snippets = <DocSnippet>[];
  final errors = <String>[];
  final locations = <String, String>{};
  final files = Directory(docsDir).listSync(recursive: true, followLinks: false).whereType<File>().toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  for (final file in files) {
    final rel = p.relative(file.path, from: docsDir).replaceAll('\\', '/');
    if (!publishedDoc(rel)) continue;
    final path = 'docs/$rel';
    final syntax = DartFenceSyntax(
      docSlug: snippetDocSlugForPagePath(rel),
      collect: (fence, line) {
        final previous = locations[fence.id];
        if (previous != null) errors.add('$path:$line: duplicate ${fence.id}, first at $previous');
        locations[fence.id] = '$path:$line';
        snippets.add(DocSnippet(fence, path, line));
      },
    );
    try {
      md.Document(blockSyntaxes: [syntax], extensionSet: md.ExtensionSet.gitHubWeb).parseLines(file.readAsLinesSync());
    } on FormatException catch (e) {
      errors.add('$path: ${e.message}');
    }
  }
  return (snippets: snippets, errors: errors);
}

typedef WrappedRunnerSnippet = ({String source, int lineOffset});

/// A nested scope lets examples supply their own console without inspecting Dart.
WrappedRunnerSnippet wrapRunnerSnippet(DocSnippet snippet) {
  final prefix = [
    "import 'package:artisanal/artisanal.dart';",
    if (snippet.fence.setup case final String setup) "import 'package:artisanal_docs/snippets/$setup.dart';",
    'Future<void> main() async {',
    'final console = Console();',
    '{',
  ];
  return (source: [...prefix, snippet.source, '}', '}'].join('\n'), lineOffset: prefix.length);
}
