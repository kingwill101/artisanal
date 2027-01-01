import 'examples_registry.dart';
import 'repo_docs.dart';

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

/// Resolves breadcrumb trails, prev/next links, and related examples from the
/// real docs and example registry data. All lookups are precomputed once per
/// build so every page template can ask by URL.
class SiteNavigation {
  SiteNavigation({required List<RepoDoc> docs, required ExamplesRegistry registry})
      : _registry = registry {
    for (final doc in docs) {
      _docsByUrl[doc.url] = doc;
      _docsByCategory.putIfAbsent(doc.categoryLabel, () => []).add(doc);
    }
    for (final entry in _docsByCategory.entries) {
      for (final doc in entry.value) {
        if (doc.relativePath == '${doc.category}/index.md' ||
            (doc.category.isNotEmpty && doc.url == '/docs/${doc.category}')) {
          _categoryLandings[entry.key] = doc.url;
          break;
        }
      }
    }
    for (final entry in registry.entries) {
      _exampleByRoute[registry.routeFor(entry)] = entry;
    }
    _knownRoutes
      ..addAll(_docsByUrl.keys)
      ..addAll(_exampleByRoute.keys)
      ..add('/docs/examples');
  }

  final ExamplesRegistry _registry;
  final Map<String, RepoDoc> _docsByUrl = {};
  final Map<String, List<RepoDoc>> _docsByCategory = {};
  final Map<String, String> _categoryLandings = {};
  final Map<String, ExampleEntry> _exampleByRoute = {};
  final Set<String> _knownRoutes = {};

  /// Resolves page chrome for [url]. Trailing slashes are normalized.
  SitePageChrome forUrl(String url) {
    final normalized = url.length > 1 && url.endsWith('/')
        ? url.substring(0, url.length - 1)
        : url;
    if (normalized == '/docs/examples') {
      return const SitePageChrome(breadcrumbs: [
        SiteBreadcrumb('Docs', href: '/docs/docs_index'),
        SiteBreadcrumb('Examples'),
      ]);
    }
    final example = _exampleByRoute[normalized];
    if (example != null) return _exampleChrome(example);
    final doc = _docsByUrl[normalized];
    if (doc != null) return _docChrome(doc);
    return const SitePageChrome();
  }

  SitePageChrome _exampleChrome(ExampleEntry entry) {
    final categoryLabel = _registry.categoryLabel(entry.category);
    final categoryRoute = '/docs/examples/${entry.category}';
    final categoryHref = _knownRoutes.contains(categoryRoute)
        ? categoryRoute
        : (entry.category.isEmpty
            ? '/docs/examples'
            : '/docs/examples#${entry.category}');
    final group = _registry.inCategory(entry.category);
    final index = group.indexWhere((candidate) => candidate.slug == entry.slug);
    final previous = index > 0 ? _exampleLink(group[index - 1]) : null;
    final next = index >= 0 && index + 1 < group.length ? _exampleLink(group[index + 1]) : null;
    return SitePageChrome(
      breadcrumbs: [
        const SiteBreadcrumb('Docs', href: '/docs/docs_index'),
        const SiteBreadcrumb('Examples', href: '/docs/examples'),
        SiteBreadcrumb(categoryLabel, href: categoryHref),
        SiteBreadcrumb(entry.title),
      ],
      previous: previous,
      next: next,
    );
  }

  SitePageChrome _docChrome(RepoDoc doc) {
    final category = doc.categoryLabel;
    final group = _docsByCategory[category] ?? [doc];
    final index = group.indexWhere((candidate) => candidate.url == doc.url);
    final previous = index > 0 ? _docLink(group[index - 1]) : null;
    final next = index >= 0 && index + 1 < group.length ? _docLink(group[index + 1]) : null;
    return SitePageChrome(
      breadcrumbs: [
        const SiteBreadcrumb('Home', href: '/'),
        const SiteBreadcrumb('Docs', href: '/docs/docs_index'),
        if (category.isNotEmpty)
          SiteBreadcrumb(category, href: _categoryLandings[category]),
        SiteBreadcrumb(doc.title),
      ],
      previous: previous,
      next: next,
      related: _relatedExamples(doc),
    );
  }

  SitePageLink _docLink(RepoDoc doc) => SitePageLink(doc.title, doc.url);

  SitePageLink _exampleLink(ExampleEntry entry) =>
      SitePageLink(entry.title, _registry.routeFor(entry));

  /// Heuristic related-example matcher: token overlap between the doc's slug
  /// and leading H1 (`title`) and each registry entry's slug/title/tagline.
  /// Slug/title matches weigh more than tagline matches; at most 6 entries are
  /// returned, sorted by score then registry order.
  List<SiteRelatedExample> _relatedExamples(RepoDoc doc) {
    final docTokens = _tokens('${doc.slug} ${doc.title}');
    if (docTokens.isEmpty) return const [];
    final scored = <({int index, int score, ExampleEntry entry})>[];
    for (var i = 0; i < _registry.entries.length; i++) {
      final entry = _registry.entries[i];
      final slugTokens = _tokens(entry.slug);
      final titleTokens = _tokens(entry.title);
      final taglineTokens = _tokens(entry.tagline);
      var score = 0;
      for (final token in docTokens) {
        if (slugTokens.contains(token)) score += 4;
        if (titleTokens.contains(token)) score += 3;
        if (taglineTokens.contains(token)) score += 1;
      }
      if (score >= 3) {
        scored.add((index: i, score: score, entry: entry));
      }
    }
    scored.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      return byScore != 0 ? byScore : a.index.compareTo(b.index);
    });
    return [
      for (final item in scored.take(6))
        SiteRelatedExample(
          title: item.entry.title,
          tagline: item.entry.tagline,
          href: _registry.routeFor(item.entry),
          categoryLabel: _registry.categoryLabel(item.entry.category),
          live: item.entry.browserSupported,
        ),
    ];
  }
}

const Set<String> _stopTokens = {
  'a',
  'an',
  'and',
  'any',
  'are',
  'artisanal',
  'as',
  'at',
  'be',
  'behavior',
  'behaviors',
  'built',
  'build',
  'but',
  'by',
  'can',
  'component',
  'components',
  'concept',
  'concepts',
  'demo',
  'demos',
  'doc',
  'docs',
  'else',
  'every',
  'example',
  'examples',
  'for',
  'from',
  'guide',
  'guides',
  'how',
  'if',
  'in',
  'index',
  'into',
  'is',
  'it',
  'its',
  'make',
  'makes',
  'not',
  'of',
  'on',
  'or',
  'our',
  'over',
  'reference',
  'references',
  'show',
  'showing',
  'shows',
  'simple',
  'small',
  'that',
  'the',
  'their',
  'then',
  'these',
  'they',
  'this',
  'those',
  'to',
  'use',
  'used',
  'using',
  'via',
  'we',
  'what',
  'when',
  'which',
  'who',
  'will',
  'with',
  'you',
  'your',
};

/// Splits a slug/title/tagline into lowercase search tokens, including
/// camelCase and punctuation boundaries (`lipgloss-console-tags` ->
/// `lipgloss`, `console`, `tags`).
Set<String> _tokens(String input) {
  final separated = input.replaceAllMapped(
    RegExp(r'([a-z0-9])([A-Z])'),
    (match) => '${match.group(1)} ${match.group(2)}',
  );
  final tokens = <String>{};
  for (final match in RegExp(r'[A-Za-z0-9]+').allMatches(separated)) {
    final token = match.group(0)!.toLowerCase();
    if (token.length < 2 || _stopTokens.contains(token)) continue;
    tokens.add(token);
  }
  return tokens;
}
