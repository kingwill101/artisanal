import 'package:artisanal/style.dart' show Arrows;
import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';
import 'package:jaspr_content/jaspr_content.dart';

import '../components/page_chrome.dart';
import '../server/site_navigation.dart';

/// Docs layout for the site: inherits jaspr_content's [DocsLayout] head
/// styles and shell structure, and adds server-rendered breadcrumbs,
/// related-example links (docs pages), and previous/next navigation.
///
/// The body markup mirrors `DocsLayout.buildBody` from jaspr_content 0.5.4
/// so its flex/sidebar/TOC rules continue to apply unchanged.
class SiteDocsLayout extends DocsLayout {
  SiteDocsLayout({
    super.sidebar,
    Component? headerComponent,
    Component? footerComponent,
    required this.navigation,
  }) : super(header: headerComponent, footer: footerComponent);

  final SiteNavigation navigation;

  @override
  Component buildBody(Page page, Component child) {
    final pageData = page.data.page;
    final chrome = navigation.forUrl(page.url);
    final Component? sidebarComponent = sidebar;
    final Component? headerComponent = this.header;
    final Component? footerComponent = this.footer;
    return div(classes: 'docs', [
      if (headerComponent != null)
        div(
          classes: 'header-container',
          attributes: {if (sidebarComponent != null) 'data-has-sidebar': ''},
          [headerComponent],
        ),
      div(classes: 'main-container', [
        div(classes: 'sidebar-barrier', attributes: {'role': 'button'}, []),
        if (sidebarComponent != null)
          div(classes: 'sidebar-container', [sidebarComponent]),
        main_([
          div([
            div(classes: 'content-container', [
              if (chrome.breadcrumbs.isNotEmpty && pageData['entryPage'] != true)
                SiteBreadcrumbs(items: chrome.breadcrumbs),
              div(classes: 'content-header', [
                if (pageData['title'] case final String title) h1([Component.text(title)]),
                if (pageData['description'] case final String description when pageData['showDescription'] != false)
                  p([Component.text(description)]),
                if (pageData['image'] case final String image)
                  img(src: image, alt: pageData['imageAlt'] as String?),
              ]),
              child,
              if (chrome.related.isNotEmpty && pageData['entryPage'] != true)
                RelatedExamples(examples: chrome.related),
              if (chrome.hasSiblingNavigation)
                PageNavigation(previous: chrome.previous, next: chrome.next),
              if (footerComponent != null)
                div(classes: 'content-footer', [footerComponent]),
            ]),
            aside(classes: 'toc', [
              if (page.data['toc'] case final TableOfContents toc)
                div([
                  h3([Component.text('On this page')]),
                  toc.build(),
                  a(classes: 'back-to-top', href: '#', [
                    Component.text('${Arrows.up}  Scroll to top'),
                  ]),
                ]),
            ]),
          ]),
        ]),
      ]),
    ]);
  }
}
