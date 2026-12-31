import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';

import '../server/site_navigation.dart';

/// Server-rendered breadcrumb trail (`Home / Docs / Category / Title`).
class SiteBreadcrumbs extends StatelessComponent {
  const SiteBreadcrumbs({required this.items, super.key});

  final List<SiteBreadcrumb> items;

  @override
  Component build(BuildContext context) {
    return nav(classes: 'breadcrumbs', attributes: {'aria-label': 'Breadcrumb'}, [
      for (var i = 0; i < items.length; i++) ...[
        if (i > 0)
          span(classes: 'breadcrumb-sep', attributes: {'aria-hidden': 'true'}, [
            Component.text('/'),
          ]),
        if (items[i].href case final href?)
          a(classes: 'breadcrumb-link', href: href, [Component.text(items[i].label)])
        else
          span(
            classes: i == items.length - 1 ? 'breadcrumb-current' : 'breadcrumb-label',
            [Component.text(items[i].label)],
          ),
      ],
    ]);
  }
}

/// Previous/next links within the current docs sidebar group or example
/// category, rendered at the bottom of the page.
class PageNavigation extends StatelessComponent {
  const PageNavigation({this.previous, this.next, super.key});

  final SitePageLink? previous;
  final SitePageLink? next;

  @override
  Component build(BuildContext context) {
    return nav(classes: 'page-nav', attributes: {'aria-label': 'Previous and next pages'}, [
      if (previous case final previous?)
        a(
          classes: 'page-nav-link page-nav-prev',
          href: previous.href,
          attributes: {'rel': 'prev'},
          [
            span(classes: 'page-nav-eyebrow', [Component.text('Previous')]),
            span(classes: 'page-nav-title', [Component.text(previous.title)]),
          ],
        ),
      if (next case final next?)
        a(
          classes: 'page-nav-link page-nav-next',
          href: next.href,
          attributes: {'rel': 'next'},
          [
            span(classes: 'page-nav-eyebrow', [Component.text('Next')]),
            span(classes: 'page-nav-title', [Component.text(next.title)]),
          ],
        ),
    ]);
  }
}

/// Related examples strip shown at the bottom of docs pages. Omitted by the
/// layout when [examples] is empty.
class RelatedExamples extends StatelessComponent {
  const RelatedExamples({required this.examples, super.key});

  final List<SiteRelatedExample> examples;

  @override
  Component build(BuildContext context) {
    return section(classes: 'related-examples', [
      h2(classes: 'related-examples-title', [Component.text('Related examples')]),
      div(classes: 'related-examples-grid', [
        for (final example in examples)
          a(classes: 'related-example', href: example.href, [
            span(classes: 'related-example-head', [
              span(classes: 'related-example-title', [Component.text(example.title)]),
              span(
                classes: example.live ? 'pill pill-live' : 'pill',
                [Component.text(example.live ? 'live' : 'static')],
              ),
            ]),
            if (example.tagline.isNotEmpty)
              span(classes: 'related-example-tagline', [Component.text(example.tagline)]),
          ]),
      ]),
    ]);
  }
}
