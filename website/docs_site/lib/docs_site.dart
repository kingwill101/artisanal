import 'dart:convert';
import 'dart:io';

import 'package:jaspr/dom.dart';
import 'package:jaspr/server.dart';
import 'package:jaspr_content/components/sidebar.dart' show SidebarGroup, SidebarLink;
import 'package:jaspr_content/jaspr_content.dart';
import 'package:jaspr_content/theme.dart';

import 'docs_sidebar.dart';
import 'index.dart';
import 'link_rewrite_extension.dart';
import 'navigation.dart';
import 'pages.dart';
import 'search_box.dart';
import 'search_core.dart';
import 'search_page.dart';
import 'site_docs_layout.dart';

/// Render a Markdown directory with a home page, sidebar and search.
Component docsSite({
  required String title,
  required Directory content,
  Uri? origin,
  ContentTheme? theme,
  Component? header,
  Component? footer,
}) {
  final pages = readPages(content, origin: origin?.origin ?? '');
  if (pages.isEmpty) throw StateError('No Markdown pages in $content');
  final links = [for (final page in pages) SitePageLink(page.title, page.url)];
  final layout = SiteDocsLayout(
    sidebar: DocsSidebar(
      groups: [
        SidebarGroup(
          links: [for (final link in links) SidebarLink(text: link.title, href: link.href)],
        ),
      ],
    ),
    headerComponent:
        header ??
        div([
          a(href: '/', [Component.text(title)]),
          const SearchBox(),
        ]),
    footerComponent: footer,
    navigation: (url) {
      final i = links.indexWhere((l) => l.href == url);
      if (i < 0) return const SitePageChrome();
      return SitePageChrome(previous: i > 0 ? links[i - 1] : null, next: i + 1 < links.length ? links[i + 1] : null);
    },
  );
  return ContentApp.custom(
    loaders: [
      docsLoader(
        pages,
        extraPages: [
          MemoryPage(
            path: 'index.md',
            content:
                '---\nlayout: docs\ntitle: ${jsonEncode(title)}\n---\n\n${links.map((l) => "- [${l.title}](${l.href})").join("\n")}',
          ),
          MemoryPage(path: 'search.md', content: '---\nlayout: docs\n---\n\n<SearchPage />'),
        ],
      ),
    ],
    configResolver: docsConfig(searchTitle: 'Search $title', layouts: [layout], theme: theme),
  );
}

/// Serve the manual and a versioned search index alongside optional generated pages.
/// Extra pages are searchable only when their metadata is supplied explicitly.
MemoryLoader docsLoader(
  List<RepoDoc> pages, {
  Iterable<MemoryPage> extraPages = const [],
  Iterable<SearchEntry> extraEntries = const [],
}) => MemoryLoader(
  pages: [
    ...extraPages,
    for (final page in pages) page.toMemoryPage(),
    MemoryPage(
      path: 'search-index.json',
      keepSuffix: true,
      content: jsonEncode({
        'version': 1,
        'entries': [...indexPages(pages), for (final entry in extraEntries) entry.toJson()],
      }),
    ),
  ],
);

/// Common Markdown, search and link handling for sites with custom layouts.
ConfigResolver docsConfig({
  required String searchTitle,
  required List<PageLayout> layouts,
  ContentTheme? theme,
  MarkdownParser? parser,
  List<DataLoader> dataLoaders = const [],
  List<CustomComponent> components = const [],
  List<String> rawPaths = const [],
}) => PageConfig.all(
  dataLoaders: dataLoaders,
  parsers: [parser ?? MarkdownParser()],
  extensions: [HeadingAnchorsExtension(), TableOfContentsExtension(), const LinkRewriteExtension()],
  components: [
    ...components,
    CustomComponent(
      pattern: 'SearchPage',
      builder: (_, _, _) => SearchPage(title: searchTitle),
    ),
  ],
  rawOutputPattern: RegExp('^(?:' + ['search-index.json', ...rawPaths].map(RegExp.escape).join('|') + r')$'),
  layouts: layouts,
  theme: theme ?? ContentTheme(),
);
