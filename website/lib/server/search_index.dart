import 'dart:convert';

import 'package:artisanal/style.dart' show EllipsisChars;

import '../search/search_core.dart';
import 'examples_registry.dart';
import 'repo_docs.dart';

/// Builds the static `/search-index.json` payload at build time from the same
/// loaders that render the docs and example routes.
///
/// Docs contribute title/description/keywords plus a plain-text excerpt.
/// Generated example pages contribute metadata only (title, tagline,
/// category/slug keywords) — never their full Dart source bodies, mirroring
/// the old Docusaurus search plugin's `ignoreFiles: docs/examples/**`.
String buildSearchIndexJson(List<RepoDoc> docs, ExamplesRegistry registry) {
  final entries = <Map<String, Object?>>[];

  for (final doc in docs) {
    entries.add(
      SearchEntry(
        id: doc.id,
        kind: 'doc',
        title: doc.title,
        description: doc.description,
        url: doc.url,
        keywords: [
          doc.categoryLabel,
          doc.category,
          ...doc.id.split('/'),
          ..._headings(doc.body),
        ],
        text: _excerpt(_plainText(doc.body), 4000),
      ).toJson(),
    );
  }

  for (final entry in registry.entries) {
    entries.add(
      SearchEntry(
        id: 'examples/${entry.category}/${entry.slug}',
        kind: 'example',
        title: entry.title,
        description: entry.tagline,
        url: registry.routeFor(entry),
        category: entry.category,
        categoryLabel: registry.categoryLabel(entry.category),
        slug: entry.slug,
        keywords: [
          entry.category,
          registry.categoryLabel(entry.category),
          entry.slug,
          if (entry.browserSupported) 'browser-live',
          if (entry.browserKind != null) entry.browserKind!,
        ],
        text: '',
      ).toJson(),
    );
  }

  return jsonEncode({'version': 1, 'entries': entries});
}

List<String> _headings(String markdown) {
  final headings = <String>[];
  for (final line in markdown.split('\n')) {
    final match = RegExp(r'^#{2,6}\s+(.+?)\s*#*\s*$').firstMatch(line);
    if (match != null) {
      final text = cleanInline(match.group(1)!);
      if (text.isNotEmpty) headings.add(text);
    }
  }
  return headings;
}

String _plainText(String markdown) {
  return markdown
      .replaceAllMapped(RegExp(r'^ {0,3}(```+|~~~+)[^\n]*$', multiLine: true), (_) => ' ')
      .replaceAllMapped(RegExp(r'!\[([^\]]*)\]\([^)]*\)'), (m) => m[1] ?? '')
      .replaceAllMapped(RegExp(r'\[([^\]]+)\]\([^)]*\)'), (m) => m[1] ?? '')
      .replaceAllMapped(RegExp(r'`([^`]+)`'), (m) => m[1] ?? '')
      .replaceAllMapped(RegExp(r'^ {0,3}#{1,6}\s+', multiLine: true), (_) => '')
      .replaceAllMapped(RegExp(r'^ {0,3}>\s?', multiLine: true), (_) => '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

String _excerpt(String text, int maxLength) {
  if (text.length <= maxLength) return text;
  return '${text.substring(0, maxLength).trimRight()}${EllipsisChars.horizontal}';
}
