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
      MemoryLoader(
        pages: [
          MemoryPage(
            path: 'index.md',
            content:
                '---\nlayout: docs\ntitle: ${jsonEncode(title)}\n---\n\n${links.map((l) => "- [${l.title}](${l.href})").join("\n")}',
          ),
          for (final page in pages) page.toMemoryPage(),
          MemoryPage(path: 'search.md', content: '---\nlayout: docs\n---\n\n<SearchPage />'),
          MemoryPage(
            path: 'search-index.json',
            keepSuffix: true,
            content: jsonEncode({'version': 1, 'entries': indexPages(pages)}),
          ),
        ],
      ),
    ],
    configResolver: PageConfig.all(
      enableFrontmatter: true,
      parsers: [MarkdownParser()],
      extensions: [HeadingAnchorsExtension(), TableOfContentsExtension(), const LinkRewriteExtension()],
      components: [
        CustomComponent(
          pattern: 'SearchPage',
          builder: (_, _, _) => SearchPage(title: 'Search $title'),
        ),
      ],
      rawOutputPattern: RegExp(r'^search-index\.json$'),
      layouts: [layout],
      theme: theme ?? ContentTheme(),
    ),
  );
}
