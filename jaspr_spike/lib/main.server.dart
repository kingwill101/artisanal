/// Server entrypoint for the Jaspr static docs spike.
library;

import 'package:jaspr/server.dart';
import 'package:jaspr_content/components/callout.dart';
import 'package:jaspr_content/components/sidebar.dart';
import 'package:jaspr_content/jaspr_content.dart';

import 'components/example_embed.dart';
import 'components/examples_index.dart';
import 'components/home_page.dart';
import 'components/link_rewrite_extension.dart';
import 'components/run_snippet.dart';
import 'components/site_header.dart';
import 'layouts/home_layout.dart';
import 'server/examples_registry.dart';
import 'server/llms_txt.dart';
import 'server/repo_docs.dart';
import 'theme/site_theme.dart';
import 'main.server.options.dart';

void main() {
  Jaspr.initializeApp(options: defaultServerOptions);

  final repoDocs = loadRepoDocs();
  final registry = ExamplesRegistry.load();

  final sidebarGroups = buildSidebarGroups(repoDocs);
  final docsLayout = DocsLayout(
    header: const SiteHeader(showSidebarToggle: true),
    sidebar: Sidebar(groups: sidebarGroups),
  );

  // Every page shares one config; pages select their layout with frontmatter.
  // Docs come from the real repository files (RepoDoc.toMemoryPage), examples
  // come from the real examples.json registry (examplePages).
  final configResolver = PageConfig.all(
    enableFrontmatter: true,
    dataLoaders: [FilesystemDataLoader('content/_data')],
    templateEngine: MustacheTemplateEngine(),
    parsers: [MarkdownParser()],
    rawOutputPattern: RegExp(r'.*\.txt$'),
    extensions: [
      HeadingAnchorsExtension(),
      TableOfContentsExtension(),
      LinkRewriteExtension(),
    ],
    components: [
      Callout(),
      CustomComponent(
        pattern: 'HomePage',
        builder: (_, _, _) => const HomePage(),
      ),
      CustomComponent(
        pattern: 'ExamplesIndex',
        builder: (_, _, _) => const ExamplesIndex(),
      ),
      CustomComponent(
        pattern: 'LiveDemo',
        builder: (_, attributes, _) => liveDemoFromAttributes(attributes),
      ),
      CustomComponent(
        pattern: 'RunSnippet',
        builder: (_, attributes, _) => snippetFromAttributes(attributes),
      ),
      CustomComponent(
        pattern: 'ExampleEmbed',
        builder: (_, attributes, _) => ExampleEmbed(
          slug: attr(attributes, 'slug') ?? '',
          category: attr(attributes, 'category'),
        ),
      ),
    ],
    layouts: [docsLayout, const HomeLayout()],
    theme: buildContentTheme(),
  );

  runApp(
    ContentApp.custom(
      loaders: [
        FilesystemLoader('content', filterExtensions: {'.md'}),
        MemoryLoader(
          pages: [
            ...buildExamplePages(registry),
            ...repoDocs.map((doc) => doc.toMemoryPage()),
            MemoryPage(
              path: 'llms.txt',
              keepSuffix: true,
              content: buildLlmsTxt(repoDocs, registry),
            ),
          ],
        ),
      ],
      configResolver: configResolver,
    ),
  );
}

/// Sidebar groups mirror our IA (`website/sidebars.ts`) but take their labels
/// from each real doc's leading H1. Only loaded docs get links, plus generated
/// example routes and the four spike proofs.
List<SidebarGroup> buildSidebarGroups(List<RepoDoc> docs) {
  final byGroup = <String, List<RepoDoc>>{};
  for (final doc in docs) {
    byGroup.putIfAbsent(categoryLabelForDoc(doc), () => []).add(doc);
  }
  const order = ['Getting Started', 'Concepts', 'Behaviors', 'Components', 'Guides', 'Reference'];
  return [
    for (final group in order)
      if (byGroup[group] case final items?)
        SidebarGroup(
          title: group,
          links: [for (final doc in items) SidebarLink(text: doc.title, href: doc.url)],
        ),
    const SidebarGroup(
      title: 'Examples',
      links: [
        SidebarLink(text: 'Example gallery', href: '/docs/examples'),
        SidebarLink(text: 'Log Explorer (logs entry)', href: '/docs/examples/tui/logs'),
      ],
    ),
    const SidebarGroup(
      title: 'Spike proofs',
      links: [
        SidebarLink(text: 'A — Architecture doc', href: '/docs/concepts/architecture'),
        SidebarLink(text: 'B — Counter live embed', href: '/proof/counter'),
        SidebarLink(text: 'C — Partial snippet + full run', href: '/proof/snippet'),
        SidebarLink(text: 'D — Registry example route', href: '/docs/examples/tui/logs'),
      ],
    ),
  ];
}

/// Generates one page per examples.json entry (plus the gallery index),
/// replacing the Docusaurus sync-examples.mjs markdown generation.
List<MemoryPage> buildExamplePages(ExamplesRegistry registry) {
  return [
    MemoryPage(
      path: 'docs/examples/index.md',
      content: '''
---
title: Examples
description: Every example entry from website/scripts/examples.json, generated as a route.
layout: docs
---

<ExamplesIndex />
''',
    ),
    for (final entry in registry.entries)
      MemoryPage(
        path: 'docs/examples/${entry.category}/${entry.slug}.md',
        content: '''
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

String _yaml(String value) =>
    '"${value.replaceAll(r'\\', r'\\\\').replaceAll('"', r'\"').replaceAll('\n', ' ')}"';

String _escapeAttribute(String value) =>
    value.replaceAll('&', '&amp;').replaceAll('"', '&quot;').replaceAll('<', '&lt;');
