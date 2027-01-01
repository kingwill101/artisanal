import 'package:jaspr_docs_shell/index.dart';

import 'dart:convert';

import 'package:jaspr_docs_shell/search_core.dart';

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
  final entries = indexPages(docs);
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
