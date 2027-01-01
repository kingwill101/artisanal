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
    required this.id,
    required this.slug,
    required this.pagePath,
    required this.url,
    required this.title,
    required this.description,
    required this.body,
    required this.rawContent,
  });

  /// Path relative to the repo's `docs/` directory, e.g. `concepts/architecture.md`.
  final String relativePath;

  /// Doc id without extension, e.g. `concepts/architecture` or `docs_index`.
  final String id;

  /// Normalized route slug, e.g. `concepts/architecture` or `docs_index`.
  final String slug;

  /// Path used for the jaspr_content page, e.g. `docs/concepts/architecture.md`.
  final String pagePath;

  /// Route URL, e.g. `/docs/concepts/architecture`.
  final String url;

  final String title;
  final String description;

  /// Markdown content without the leading H1.
  final String body;

  /// Full original markdown (used by search index build).
  final String rawContent;

  String get category => relativePath.split('/').first;

  /// Absolute URL used by `/llms.txt`.
  String get absoluteUrl => 'https://artisanal.dev$url';

  String get categoryLabel => categoryLabelForDoc(this);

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

String pagePathFor(String relativePath) => 'docs/$relativePath';

/// Loads every published doc in `docs/` (excluding `workspace_architecture.md`
/// and the generated `examples/` subtree from the old Docusaurus pipeline,
/// whose pages are now produced from the registry by examples_registry.dart)
/// in the frozen sidebar order used by the old Docusaurus site, `/llms.txt`,
/// and the MCP docs server.
List<RepoDoc> loadRepoDocs() {
  final docsRoot = repoDocsDir();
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
    // Generated example pages from the retired Docusaurus sync pipeline may
    // still exist on disk in a migrated working tree; they are not
    // hand-written docs and must never be ingested as such.
    if (rel.startsWith('examples/')) continue;
    final raw = file.readAsStringSync();
    final parsed = _parseMarkdown(raw, rel);
    docs.add(
      RepoDoc(
        relativePath: rel,
        id: rel.substring(0, rel.length - 3),
        slug: normalizeDocSlug(rel.substring(0, rel.length - 3)),
        pagePath: pagePathFor(rel),
        url: _routeForSlug(normalizeDocSlug(rel.substring(0, rel.length - 3))),
        title: parsed.title,
        description: parsed.description,
        body: parsed.body,
        rawContent: raw,
      ),
    );
  }
  docs.sort(compareDocsBySidebarOrder);
  return docs;
}

String _routeForSlug(String slug) => slug.isEmpty ? '/docs' : '/docs/$slug';

/// Normalizes a doc id into its route slug (drops trailing `index`/`readme` or
/// category-repeated leaf names).
String normalizeDocSlug(String id) {
  final parts = id.split('/');
  if (parts.isNotEmpty) {
    final last = parts.last.toLowerCase();
    final parent = parts.length > 1 ? parts[parts.length - 2].toLowerCase() : '';
    if (last == 'index' || last == 'readme' || (parent.isNotEmpty && last == parent)) {
      parts.removeLast();
    }
  }
  return parts.join('/');
}

/// Sidebar doc order for the published docs (single source of truth for the
/// sidebar, `/llms.txt`, prev/next links, and the MCP docs server). This list
/// was previously a frozen JSON snapshot (`sidebars-data.json`) carried over
/// from the Docusaurus `sidebars.ts`; the Dart loaders now own it directly.
/// Published docs missing from this list are appended alphabetically by id.
const List<String> sidebarDocOrder = [
  // Ungrouped landing (mirrors the tui docs' top-level Introduction page;
  // there is intentionally no separate getting-started/install file).
  'docs_index',
  // Core Concepts
  'concepts/architecture',
  'workspace_architecture',
  'concepts/renderer',
  'concepts/widget_layout',
  // Behaviors
  'behaviors/input',
  'behaviors/animation',
  'behaviors/colorprofile',
  'behaviors/inline_tui',
  'behaviors/replay',
  // Prompts & CLI
  'components/console',
  'components/args',
  'components/io_components',
  // Widgets & layout
  'components/bubbles',
  'components/layout',
  // Text & styling
  'components/style',
  'components/markdown',
  'components/charting',
  // Terminal & rendering
  'components/terminal',
  'components/terminal_graphics',
  'components/uv',
  // Editors
  'components/editors/index',
  'components/editors/fundamentals',
  'components/editors/editing',
  'components/editors/presentation',
  'components/editors/language-tooling',
  'components/editors/integration',
  // Guides
  'guides/tui',
  'guides/widgets',
  'guides/testing',
  'guides/capture',
  // API Reference
  'reference/unicode',
  'reference/program_status',
];

/// Sorts docs with explicit sidebar entries first (in sidebar order), then any
/// remaining docs alphabetically by id, matching the old Docusaurus catalog.
int compareDocsBySidebarOrder(RepoDoc a, RepoDoc b) {
  final aIndex = sidebarDocOrder.indexOf(a.id);
  final bIndex = sidebarDocOrder.indexOf(b.id);
  if (aIndex >= 0 && bIndex >= 0) return aIndex.compareTo(bIndex);
  if (aIndex >= 0) return -1;
  if (bIndex >= 0) return 1;
  return a.id.compareTo(b.id);
}

/// Sidebar grouping follows the vercel-labs/tui docs IA: an ungrouped
/// landing page, then Core Concepts / Behaviors / finer component groups /
/// Guides / API Reference. The empty label marks the ungrouped landing
/// (rendered without a group heading); there is deliberately no separate
/// getting-started or installation page.
String categoryLabelForDoc(RepoDoc doc) {
  if (doc.relativePath == 'docs_index.md') return '';
  if (doc.id == 'workspace_architecture') return 'Core Concepts';
  return switch (doc.category) {
    'concepts' => 'Core Concepts',
    'behaviors' => 'Behaviors',
    'guides' => 'Guides',
    'reference' => 'API Reference',
    'components' => switch (doc.id) {
      _ when doc.id.startsWith('components/editors/') => 'Editors',
      'components/console' ||
      'components/args' ||
      'components/io_components' => 'Prompts & CLI',
      'components/bubbles' || 'components/layout' => 'Widgets & layout',
      'components/style' ||
      'components/markdown' ||
      'components/charting' => 'Text & styling',
      _ => 'Terminal & rendering',
    },
    _ => 'API Reference',
  };
}

class _ParsedDoc {
  _ParsedDoc(this.title, this.description, this.body);
  final String title;
  final String description;
  final String body;
}

_ParsedDoc _parseMarkdown(String raw, String rel) {
  final stripped = _stripFrontmatter(raw);
  final contentLines = stripped.lines;
  final frontmatter = stripped.frontmatter;
  final heading = _findHeading(contentLines);
  final title = (frontmatter['title'] ?? heading.title ?? rel.split('/').last.replaceAll('.md', '')).toString();
  final description = (frontmatter['description'] ?? _firstParagraph(contentLines, heading.index >= 0 ? heading.index + 1 : 0)).toString();
  final bodyStart = heading.index >= 0 ? heading.index + 1 : 0;
  final body = contentLines.sublist(bodyStart).join('\n').trimLeft();
  return _ParsedDoc(title, description, body);
}

({List<String> lines, Map<String, String> frontmatter}) _stripFrontmatter(String raw) {
  final lines = raw.replaceAll('\r\n', '\n').split('\n');
  if (lines.isEmpty || lines.first != '---') return (lines: lines, frontmatter: const {});
  final end = lines.indexOf('---', 1);
  if (end == -1) return (lines: lines, frontmatter: const {});
  final frontmatter = <String, String>{};
  for (var i = 1; i < end; i++) {
    final match = RegExp(r'^([A-Za-z0-9_-]+):\s*(.*)$').firstMatch(lines[i]);
    if (match == null) continue;
    var value = match.group(2)!.trim();
    if (value.length >= 2 &&
        ((value.startsWith('"') && value.endsWith('"')) ||
            (value.startsWith("'") && value.endsWith("'")))) {
      value = value.substring(1, value.length - 1);
    }
    frontmatter[match.group(1)!] = value;
  }
  return (lines: lines.sublist(end + 1), frontmatter: frontmatter);
}

({String? title, int index}) _findHeading(List<String> lines) {
  for (var i = 0; i < lines.length; i++) {
    final match = RegExp(r'^#\s+(.+?)\s*#*\s*$').firstMatch(lines[i]);
    if (match != null) return (title: match.group(1), index: i);
  }
  return (title: null, index: -1);
}

String cleanInline(String text) {
  return text
      .replaceAllMapped(RegExp(r'!\[([^\]]*)\]\([^)]*\)'), (m) => m[1] ?? '')
      .replaceAllMapped(RegExp(r'\[([^\]]+)\]\([^)]*\)'), (m) => m[1] ?? '')
      .replaceAllMapped(RegExp(r'`([^`]+)`'), (m) => m[1] ?? '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

String _firstParagraph(List<String> body, int startIndex) {
  final paragraph = <String>[];
  String? fence;
  for (var i = startIndex; i < body.length; i++) {
    final line = body[i];
    final trimmed = line.trim();
    if (fence != null) {
      if (RegExp('^ {0,3}${RegExp.escape(fence)}{3,}\\s*\$').hasMatch(line)) fence = null;
      continue;
    }
    final fenceMatch = RegExp(r'^ {0,3}(`{3,}|~{3,})').firstMatch(line);
    if (fenceMatch != null) {
      if (paragraph.isNotEmpty) break;
      fence = fenceMatch.group(1)![0];
      continue;
    }
    if (trimmed.isEmpty) {
      if (paragraph.isNotEmpty) break;
      continue;
    }
    if (RegExp(r'^#{1,6}\s').hasMatch(trimmed)) {
      if (paragraph.isNotEmpty) break;
      continue;
    }
    if (trimmed.startsWith('<!--')) continue;
    if (RegExp(r'^---+$').hasMatch(trimmed)) {
      if (paragraph.isNotEmpty) break;
      continue;
    }
    if (paragraph.isEmpty && RegExp(r'^([-*+]\s|>|\|)').hasMatch(trimmed)) continue;
    paragraph.add(trimmed);
  }
  return cleanInline(paragraph.join(' '));
}
