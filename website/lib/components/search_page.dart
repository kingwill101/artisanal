import 'package:artisanal/style.dart' show EllipsisChars;
import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';

import '../search/search_core.dart';
import 'search_runtime.dart';

/// Full-page search results for `/search?q=...`, sharing the token scorer
/// used by the header dropdown.
@client
final class SearchPage extends StatefulComponent {
  const SearchPage({super.key});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  String _query = '';
  List<SearchEntry>? _entries;
  bool _loading = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    if (!kIsWeb) return;
    _query = readSearchQuery();
    if (_query.trim().isNotEmpty) _loadIndex();
  }

  Future<void> _loadIndex() async {
    if (_entries != null || _loading) return;
    setState(() => _loading = true);
    try {
      final entries = await fetchSearchIndex();
      if (!mounted) return;
      setState(() {
        _entries = entries;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  void _onQueryChanged(String value) {
    setState(() => _query = value);
    if (value.trim().isNotEmpty) _loadIndex();
  }

  @override
  Component build(BuildContext context) {
    final query = _query.trim();
    final entries = _entries;
    final results = entries == null || query.isEmpty
        ? const <SearchHit>[]
        : searchEntries(entries, query, limit: 50);
    return div(classes: 'search-page', [
      p(classes: 'not-found-code', [Component.text('SEARCH')]),
      h1([Component.text('Search Artisanal docs')]),
      form(
        classes: 'search-page-form',
        attributes: {'action': '/search', 'method': 'get', 'role': 'search'},
        [
          input<String>(
            id: 'search-page-input',
            type: InputType.text,
            name: 'q',
            value: _query,
            classes: 'search-page-input',
            attributes: {
              'placeholder':
                  'Search docs, guides, and examples${EllipsisChars.horizontal}',
              'aria-label': 'Search documentation',
              'autocomplete': 'off',
            },
            onInput: _onQueryChanged,
          ),
          button(
            classes: 'search-page-submit',
            attributes: {'type': 'submit'},
            [Component.text('Search')],
          ),
        ],
      ),
      if (_loading && entries == null)
        p(classes: 'search-page-count', [
          Component.text('Searching${EllipsisChars.horizontal}'),
        ])
      else if (_failed && entries == null)
        p(classes: 'search-page-count', [Component.text('Search index failed to load.')])
      else if (query.isEmpty)
        p(classes: 'search-page-count', [Component.text('Enter a query above to search the docs and examples.')])
      else if (entries != null) ...[
        p(classes: 'search-page-count', [
          Component.text('${results.length} result${results.length == 1 ? '' : 's'} for "$query"'),
        ]),
        div(classes: 'search-page-list', [
          for (final hit in results)
            a(classes: 'search-result', href: hit.entry.url, [
              span(classes: 'search-result-head', [
                span(classes: 'search-result-title', [Component.text(hit.entry.title)]),
                span(classes: 'search-result-kind', [Component.text(hit.entry.kind)]),
              ]),
              if (hit.entry.description.isNotEmpty)
                span(classes: 'search-result-desc', [Component.text(hit.entry.description)]),
              if (hit.snippet.isNotEmpty)
                span(classes: 'search-result-snippet', [Component.text(hit.snippet)]),
            ]),
        ]),
      ],
    ]);
  }
}
