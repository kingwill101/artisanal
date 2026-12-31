import 'dart:io';

import 'package:jaspr_content/jaspr_content.dart';

import 'repo_files.dart';

/// A real hand-written doc read from `docs/`, with frontmatter derived from
/// its leading heading and first paragraph. The file is not copied or edited;
/// only the leading H1 is lifted into frontmatter so jaspr_content's
/// DocsLayout can render the title once.
class RepoDoc {
  RepoDoc({
    required this.relativePath,
    required this.pagePath,
    required this.url,
    required this.title,
    required this.description,
    required this.body,
  });

  /// Path relative to the repo's `docs/` directory, e.g. `concepts/architecture.md`.
  final String relativePath;

  /// Path used for the jaspr_content page, e.g. `docs/concepts/architecture.md`.
  final String pagePath;

  /// Route URL, e.g. `/docs/concepts/architecture`.
  final String url;

  final String title;
  final String description;

  /// Markdown content without the leading H1.
  final String body;

  String get category => relativePath.split('/').first;

  MemoryPage toMemoryPage() {
    final content = StringBuffer()
      ..writeln('---')
      ..writeln('title: ${_yaml(title)}')
      ..writeln('description: ${_yaml(description)}')
      ..writeln('layout: docs')
      ..writeln('---')
      ..writeln()
      ..write(body);
    return MemoryPage(path: pagePath, content: content.toString());
  }

  static String _yaml(String value) => '"${value.replaceAll(r'\', r'\\').replaceAll('"', r'\"').replaceAll('\n', ' ')}"';
}

String _routeFor(String relativePath) {
  if (relativePath == 'docs_index.md') return '/docs/docs_index';
  if (relativePath == 'index.md') return '/docs';
  var route = relativePath;
  if (route.endsWith('/index.md')) {
    route = route.substring(0, route.length - '/index.md'.length);
  } else if (route.endsWith('.md')) {
    route = route.substring(0, route.length - 3);
  }
  return '/docs/$route';
}

String pagePathFor(String relativePath) => 'docs/$relativePath';

List<RepoDoc> loadRepoDocs() {
  final docsRoot = resolveRepoFile('docs/docs_index.md').parent;
  final files = <File>[];
  for (final entity in docsRoot.listSync(recursive: true)) {
    if (entity is File && entity.path.endsWith('.md')) files.add(entity);
  }
  files.sort((a, b) => a.path.compareTo(b.path));

  final docs = <RepoDoc>[];
  for (final file in files) {
    final rel = file.path
        .substring(docsRoot.path.length + 1)
        .replaceAll(Platform.pathSeparator, '/');
    // Matches the Docusaurus `exclude: ['workspace_architecture.md']` config:
    // the workspace guide is internal and not part of the published IA.
    if (rel == 'workspace_architecture.md') continue;
    final raw = file.readAsStringSync();
    final parsed = _parseMarkdown(raw, rel);
    docs.add(
      RepoDoc(
        relativePath: rel,
        pagePath: pagePathFor(rel),
        url: _routeFor(rel),
        title: parsed.$1,
        description: parsed.$2,
        body: parsed.$3,
      ),
    );
  }
  docs.sort((a, b) => _docsOrder(a).compareTo(_docsOrder(b)));
  return docs;
}

/// Sidebar grouping mirrors `website/sidebars.ts`.
String categoryLabelForDoc(RepoDoc doc) {
  if (doc.relativePath == 'docs_index.md') return 'Getting Started';
  return switch (doc.category) {
    'concepts' => 'Concepts',
    'behaviors' => 'Behaviors',
    'components' => 'Components',
    'guides' => 'Guides',
    'reference' => 'Reference',
    _ => 'Reference',
  };
}

int _docsOrder(RepoDoc doc) {
  if (doc.relativePath == 'docs_index.md') return 0;
  final categoryOrder = switch (doc.category) {
    'concepts' => 100,
    'behaviors' => 200,
    'components' => 300,
    'guides' => 400,
    'reference' => 500,
    _ => 450,
  };
  // Keep `index.md` first inside each category, then alphabetical.
  final isIndex = doc.relativePath.endsWith('/index.md');
  return categoryOrder + (isIndex ? 0 : 1);
}

(String, String, String) _parseMarkdown(String raw, String rel) {
  final lines = raw.split('\n');
  var title = rel.split('/').last.replaceAll('.md', '');
  var bodyStart = 0;
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i].trim();
    if (line.isEmpty) {
      bodyStart = i + 1;
      continue;
    }
    if (line.startsWith('# ')) {
      title = line.substring(2).trim();
      bodyStart = i + 1;
    }
    break;
  }
  final body = lines.sublist(bodyStart).join('\n').trimLeft();
  final description = _summarize(body);
  return (title, description, body);
}

String _summarize(String markdown) {
  final blocks = markdown.split(RegExp(r'\n\s*\n'));
  for (final block in blocks) {
    final trimmed = block.trim();
    if (trimmed.isEmpty) continue;
    if (trimmed.startsWith('#') ||
        trimmed.startsWith('|') ||
        trimmed.startsWith('```') ||
        trimmed.startsWith('>') ||
        trimmed.startsWith('-') ||
        trimmed.startsWith('<')) {
      continue;
    }
    var text = trimmed
        .replaceAllMapped(RegExp(r'!\[([^\]]*)\]\([^)]*\)'), (m) => m[1] ?? '')
        .replaceAllMapped(RegExp(r'\[([^\]]+)\]\([^)]*\)'), (m) => m[1] ?? '')
        .replaceAllMapped(RegExp(r'`([^`]+)`'), (m) => m[1] ?? '')
        .replaceAllMapped(RegExp(r'[*_]{1,2}([^*_]+)[*_]{1,2}'), (m) => m[1] ?? '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (text.length > 180) {
      text = '${text.substring(0, 177).trimRight()}...';
    }
    if (text.isNotEmpty) return text;
  }
  return '';
}
