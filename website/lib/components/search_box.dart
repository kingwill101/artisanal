import 'package:artisanal/style.dart' show Arrows, EllipsisChars;
import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';

import '../search/search_core.dart';
import 'search_runtime.dart';

/// Header search box with a lazy-loaded index and ranked results dropdown.
/// Submitting the form (Enter) navigates to the `/search?q=...` results page.
@client
final class SearchBox extends StatefulComponent {
  const SearchBox({super.key});

  @override
  State<SearchBox> createState() => _SearchBoxState();
}

class _SearchBoxState extends State<SearchBox> {
  String _query = '';
  List<SearchEntry>? _entries;
  bool _loading = false;
  bool _failed = false;

  Future<void> _ensureIndex() async {
    if (_entries != null || _loading) return;
    _loading = true;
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
    if (value.trim().isNotEmpty) _ensureIndex();
  }

  @override
  Component build(BuildContext context) {
    final query = _query.trim();
    final showDropdown = query.isNotEmpty;
    final entries = _entries;
    final results = entries == null
        ? const <SearchHit>[]
        : searchEntries(entries, query, limit: 8);
    final searchUrl = '/search?q=${Uri.encodeQueryComponent(query)}';
    return div(classes: 'site-search', [
      form(
        classes: 'site-search-form',
        attributes: {'action': '/search', 'method': 'get', 'role': 'search'},
        [
          input<String>(
            id: 'site-search-input',
            type: InputType.text,
            name: 'q',
            value: _query,
            classes: 'site-search-input',
            attributes: {
              'placeholder': 'Search docs${EllipsisChars.horizontal}',
              'aria-label': 'Search documentation',
              'autocomplete': 'off',
            },
            onInput: _onQueryChanged,
          ),
        ],
      ),
      if (showDropdown)
        div(
          classes: 'search-results',
          attributes: {'role': 'listbox', 'aria-label': 'Search results'},
          [
            if (_loading && entries == null)
              div(classes: 'search-empty', [
                Component.text('Searching${EllipsisChars.horizontal}'),
              ])
            else if (_failed && entries == null)
              div(classes: 'search-empty', [Component.text('Search index failed to load.')])
            else if (entries != null && results.isEmpty)
              div(classes: 'search-empty', [Component.text('No results for "$query".')])
            else
              for (final hit in results)
                a(
                  classes: 'search-result',
                  href: hit.entry.url,
                  attributes: {'role': 'option'},
                  [
                    span(classes: 'search-result-head', [
                      span(classes: 'search-result-title', [Component.text(hit.entry.title)]),
                      span(classes: 'search-result-kind', [Component.text(hit.entry.kind)]),
                    ]),
                    if (hit.entry.description.isNotEmpty)
                      span(classes: 'search-result-desc', [Component.text(hit.entry.description)]),
                  ],
                ),
            if (entries != null && results.isNotEmpty)
              a(classes: 'search-all-link', href: searchUrl, [
                Component.text(
                  'View all results for "$query" ${Arrows.right}',
                ),
              ]),
          ],
        ),
    ]);
  }
}
