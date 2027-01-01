/// One breadcrumb item on a docs or example page.
class SiteBreadcrumb {
  const SiteBreadcrumb(this.label, {this.href});

  final String label;

  /// `null` for the current page (rendered as plain text).
  final String? href;
}

/// Previous/next sibling link within an ordered page group.
class SitePageLink {
  const SitePageLink(this.title, this.href);

  final String title;
  final String href;
}

/// A registry example related to a docs page, with the badge state already
/// resolved so the component stays presentation-only.
class SiteRelatedExample {
  const SiteRelatedExample({
    required this.title,
    required this.tagline,
    required this.href,
    required this.categoryLabel,
    required this.live,
  });

  final String title;
  final String tagline;
  final String href;
  final String categoryLabel;
  final bool live;
}

/// Server-computed page chrome: breadcrumbs, sibling navigation, and related
/// examples. Pages with no matching record receive an empty chrome.
class SitePageChrome {
  const SitePageChrome({
    this.breadcrumbs = const [],
    this.previous,
    this.next,
    this.related = const [],
  });

  final List<SiteBreadcrumb> breadcrumbs;
  final SitePageLink? previous;
  final SitePageLink? next;
  final List<SiteRelatedExample> related;

  bool get hasSiblingNavigation => previous != null || next != null;
}
