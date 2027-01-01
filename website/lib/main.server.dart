/// Server entrypoint for the Jaspr static docs site.
library;

import 'package:jaspr/server.dart';
import 'package:jaspr_content/components/callout.dart';
import 'package:jaspr_content/components/sidebar.dart' show SidebarGroup, SidebarLink;

import 'package:jaspr_docs_shell/docs_sidebar.dart';
import 'package:jaspr_content/jaspr_content.dart';
import 'package:jaspr_router/jaspr_router.dart';
import 'package:markdown/markdown.dart' as md;

import 'package:jaspr_docs_shell/code_highlight.dart';
import 'components/example_embed.dart';
import 'components/examples_index.dart';
import 'components/home_page.dart';
import 'components/hero_demo_browser.dart';
import 'components/html_report.dart';
import 'package:jaspr_docs_shell/link_rewrite_extension.dart';
import 'components/not_found_page.dart';
import 'components/run_snippet.dart';
import 'package:jaspr_docs_shell/search_page.dart';
import 'components/site_header.dart';
import 'layouts/home_layout.dart';
import 'package:jaspr_docs_shell/site_docs_layout.dart';
import 'markdown/dart_fence_syntax.dart';
import 'server/examples_registry.dart';
import 'server/live_demos.dart';
import 'server/llms_txt.dart';
import 'server/redirects.dart';
import 'server/repo_docs.dart';
import 'server/search_index.dart';
import 'server/site_navigation.dart';
import 'theme/site_theme.dart';
import 'main.server.options.dart';

void main() {
  Jaspr.initializeApp(options: defaultServerOptions);

  final repoDocs = loadRepoDocs();
  final registry = ExamplesRegistry.load();

  final sidebarGroups = buildSidebarGroups(repoDocs, registry);
  final navigation = SiteNavigation(docs: repoDocs, registry: registry);
  final docsLayout = SiteDocsLayout(
    headerComponent: const SiteHeader(showSidebarToggle: true),
    sidebar: DocsSidebar(groups: sidebarGroups),
    navigation: navigation.forUrl,
  );

  // Every page shares one config; pages select their layout with frontmatter.
  // Docs come from the real repository files (RepoDoc.toMemoryPage), examples
  // come from the real examples.json registry (buildExamplePages), and raw
  // text endpoints (llms.txt, search-index.json) use rawOutputPattern.
  final configResolver = PageConfig.all(
    enableFrontmatter: true,
    dataLoaders: [FilesystemDataLoader('content/_data')],
    templateEngine: MustacheTemplateEngine(),
    parsers: [
      MarkdownParser(
        documentBuilder: (page) => md.Document(
          blockSyntaxes: [
            DartFenceSyntax(docSlug: snippetDocSlugForPagePath(page.path)),
            ...MarkdownParser.defaultBlockSyntaxes,
          ],
          extensionSet: md.ExtensionSet.gitHubWeb,
        ),
      ),
    ],
    rawOutputPattern: RegExp(r'^(?:llms\.txt|search-index\.json)$'),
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
        pattern: 'FeaturedApps',
        builder: (_, _, _) => const HeroDemoBrowser(height: 460),
      ),
      CustomComponent(
        pattern: 'HtmlReport',
        builder: (_, _, _) => htmlReport(),
      ),
      CustomComponent(
        pattern: 'RunSnippet',
        builder: (_, attributes, _) => snippetFromAttributes(attributes),
      ),
      CustomComponent(
        pattern: 'FullSnippet',
        builder: (_, attributes, _) => fullSnippetFromAttributes(attributes),
      ),
      CustomComponent(
        pattern: 'CodeBlock',
        builder: (_, attributes, _) => CodeBlock(
          source: decodeDartFenceSource(attr(attributes, 'data-source')),
        ),
      ),
      CustomComponent(
        pattern: 'ExampleEmbed',
        builder: (_, attributes, _) => ExampleEmbed(
          embedded: attr(attributes, 'embedded') == 'true',
          slug: attr(attributes, 'slug') ?? '',
          category: attr(attributes, 'category'),
        ),
      ),
      CustomComponent(
        pattern: 'SearchPage',
        builder: (_, _, _) => const SearchPage(title: 'Search Artisanal docs'),
      ),
      CustomComponent(
        pattern: 'NotFoundPage',
        builder: (_, _, _) => const NotFoundPage(),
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
            MemoryPage(
              path: 'search-index.json',
              keepSuffix: true,
              content: buildSearchIndexJson(repoDocs, registry),
            ),
          ],
        ),
      ],
      configResolver: configResolver,
      routerBuilder: (routes) => Router(
        routes: [
          for (final group in routes) ...group,
          // `_redirects` starts with `_`, which jaspr_content treats as a
          // private page path; add it as a raw route instead so both the dev
          // server and static generation can serve it. tool/build.dart moves
          // the generated file to the output root.
          Route(
            path: '/_redirects',
            builder: (context, state) => Builder(
              builder: (context) {
                context.setHeader('Content-Type', 'text/plain; charset=utf-8');
                context.setStatusCode(200, responseBody: buildRedirects());
                return Component.fragment([]);
              },
            ),
          ),
        ],
      ),
    ),
  );
}

/// Sidebar groups mirror the old IA categories, take item labels from each
/// real doc's leading H1, and add the generated example gallery/categories.
const _sidebarLabels = {
  'guides/widgets': 'Build a widget app',
  'concepts/widget_layout': 'Layout and constraints',
  'behaviors/animation': 'Animation',
  'behaviors/colorprofile': 'Color support',
  'behaviors/inline_tui': 'Inline output',
  'behaviors/replay': 'Record and replay',
  'components/args': 'Commands and flags',
  'components/console': 'Console',
  'components/io_components': 'Console components',
  'components/bubbles': 'Prompts and controls',
  'components/style': 'Styling',
  'components/layout': 'Text layout',
  'components/markdown': 'Markdown',
  'components/charting': 'Charts',
  'components/terminal': 'Terminal I/O',
  'components/terminal_graphics': 'Images',
  'components/uv': 'Ultraviolet',
};

List<SidebarGroup> buildSidebarGroups(List<RepoDoc> docs, ExamplesRegistry registry) {
  final byGroup = <String, List<RepoDoc>>{};
  for (final doc in docs) {
    byGroup.putIfAbsent(categoryLabelForDoc(doc), () => []).add(doc);
  }
  // '' is the ungrouped landing group (no heading), mirroring the tui
  // docs' top-level Introduction link.
  const order = [
    '',
    'Core Concepts',
    'Behaviors',
    'Prompts & CLI',
    'Widgets',
    'Text & styling',
    'Terminal & rendering',
    'Editors',
    'Guides',
    'API Reference',
  ];
  return [
    for (final group in order)
      if (byGroup[group] case final items?)
        SidebarGroup(
          title: group.isEmpty ? null : group,
          links: [
            for (final doc in items) SidebarLink(text: _sidebarLabels[doc.id] ?? doc.title, href: doc.url),
            if (group == 'Widgets')
              for (final section in const {
                'input-widgets': 'Inputs',
                'scroll-widgets': 'Scrolling',
                'navigation-widgets': 'Navigation',
                'keyboard-shortcuts-and-chords': 'Keyboard shortcuts',
                'widget-testing': 'Testing widgets',
              }.entries)
                SidebarLink(text: section.value, href: '/docs/guides/widgets#${section.key}'),
          ],
        ),
    SidebarGroup(
      title: 'Examples',
      links: [
        const SidebarLink(text: 'Example gallery', href: '/docs/examples'),
        for (final category in registry.categories)
          SidebarLink(text: category.label, href: '/docs/examples#${category.id}'),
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
description: Try terminal apps here, inspect the Dart source and run them locally.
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
