import 'package:jaspr_content/jaspr_content.dart';
import 'package:jaspr_docs_shell/search_core.dart';

import '../site.dart';
import 'examples_registry.dart';

/// Gallery landing page and one route per example.
List<MemoryPage> buildExamplePages(ExamplesRegistry registry) {
  return [
    MemoryPage(
      path: '$galleryDirectory/index.md',
      content: '''
---
title: Examples
description: Try terminal apps here, inspect the Dart source and run them locally.
layout: docs
---

<ExamplesIndex />
''',
    ),
    for (final entry in registry.entries)
      MemoryPage(
        path: '${registry.routeFor(entry).substring(1)}.md',
        content:
            '''
---
title: ${_yaml(entry.title)}
description: ${_yaml(entry.tagline)}
layout: docs
---

<ExampleEmbed category="${_escapeAttribute(entry.category)}" slug="${_escapeAttribute(entry.slug)}" />
''',
      ),
  ];
}

String _yaml(String value) => '"${value.replaceAll(r'\\', r'\\\\').replaceAll('"', r'\"').replaceAll('\n', ' ')}"';

String _escapeAttribute(String value) =>
    value.replaceAll('&', '&amp;').replaceAll('"', '&quot;').replaceAll('<', '&lt;');

/// Index gallery metadata without including the full Dart sources.
Iterable<SearchEntry> exampleSearchEntries(ExamplesRegistry registry) sync* {
  for (final entry in registry.entries) {
    yield SearchEntry(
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
    );
  }
}
