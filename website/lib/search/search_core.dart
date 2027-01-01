import 'package:artisanal/style.dart' show EllipsisChars;

/// Shared search index model + token scoring used by the client search box,
/// the search results page, and the build-time index generator.
class SearchEntry {
  SearchEntry({
    required this.id,
    required this.kind,
    required this.title,
    required this.description,
    required this.url,
    required this.keywords,
    required this.text,
    this.category,
    this.categoryLabel,
    this.slug,
  });

  factory SearchEntry.fromJson(Map<String, Object?> json) => SearchEntry(
    id: json['id'] as String? ?? '',
    kind: json['kind'] as String? ?? 'doc',
    title: json['title'] as String? ?? '',
    description: json['description'] as String? ?? '',
    url: json['url'] as String? ?? '/',
    keywords: [
      for (final value in (json['keywords'] as List<Object?>? ?? const []))
        if (value is String) value,
    ],
    text: json['text'] as String? ?? '',
    category: json['category'] as String?,
    categoryLabel: json['categoryLabel'] as String?,
    slug: json['slug'] as String?,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'kind': kind,
    'title': title,
    'description': description,
    'url': url,
    'keywords': keywords,
    'text': text,
    if (category != null) 'category': category,
    if (categoryLabel != null) 'categoryLabel': categoryLabel,
    if (slug != null) 'slug': slug,
  };

  final String id;
  final String kind;
  final String title;
  final String description;
  final String url;
  final List<String> keywords;
  final String text;
  final String? category;
  final String? categoryLabel;
  final String? slug;
}

class SearchHit {
  SearchHit({required this.entry, required this.score, required this.snippet});
  final SearchEntry entry;
  final int score;
  final String snippet;
}

List<String> tokenizeQuery(String query) {
  final lower = query.toLowerCase();
  final seen = <String>{};
  final tokens = <String>[];
  for (final match in RegExp(r'[\p{L}\p{N}_]+', unicode: true).allMatches(lower)) {
    final token = match.group(0)!;
    if (seen.add(token)) tokens.add(token);
  }
  return tokens;
}

List<SearchHit> searchEntries(List<SearchEntry> entries, String query, {int limit = 10}) {
  final normalized = query.trim().toLowerCase();
  final tokens = tokenizeQuery(normalized);
  if (tokens.isEmpty) return const [];

  final scored = <({SearchEntry entry, int score})>[];
  for (final entry in entries) {
    final lowerTitle = entry.title.toLowerCase();
    final lowerDescription = entry.description.toLowerCase();
    final lowerKeywords = entry.keywords.join(' ').toLowerCase();
    final lowerText = entry.text.toLowerCase();
    var score = 0;
    var matchedTokens = 0;
    if (lowerTitle.contains(normalized)) score += 40;
    if (lowerDescription.contains(normalized)) score += 12;
    for (final token in tokens) {
      final inTitle = lowerTitle.contains(token);
      final inDescription = lowerDescription.contains(token);
      final inKeywords = lowerKeywords.contains(token);
      final inText = lowerText.contains(token);
      if (!inTitle && !inDescription && !inKeywords && !inText) continue;
      matchedTokens++;
      if (inTitle) score += 14;
      if (inDescription) score += 5;
      if (inKeywords) score += 6;
      if (inText) {
        var cursor = 0;
        var count = 0;
        while (count < 3) {
          final pos = lowerText.indexOf(token, cursor);
          if (pos == -1) break;
          count++;
          cursor = pos + token.length;
        }
        score += count;
      }
    }
    if (matchedTokens == 0) continue;
    if (matchedTokens == tokens.length) score += 20;
    scored.add((entry: entry, score: score));
  }

  scored.sort((a, b) {
    final byScore = b.score.compareTo(a.score);
    if (byScore != 0) return byScore;
    final byTitle = a.entry.title.toLowerCase().compareTo(b.entry.title.toLowerCase());
    if (byTitle != 0) return byTitle;
    return a.entry.id.compareTo(b.entry.id);
  });

  return [
    for (final item in scored.take(limit))
      SearchHit(entry: item.entry, score: item.score, snippet: makeSnippet(item.entry, tokens)),
  ];
}

String makeSnippet(SearchEntry entry, List<String> tokens) {
  final source = entry.text.isNotEmpty ? entry.text : entry.description;
  if (source.isEmpty) return entry.description;
  final lower = source.toLowerCase();
  var firstPos = -1;
  for (final token in tokens) {
    final pos = lower.indexOf(token);
    if (pos >= 0 && (firstPos == -1 || pos < firstPos)) firstPos = pos;
  }
  const maxLength = 200;
  if (firstPos == -1) {
    return source.length > maxLength
        ? '${source.substring(0, maxLength).trimRight()}${EllipsisChars.horizontal}'
        : source;
  }
  final start = firstPos - 70 < 0 ? 0 : firstPos - 70;
  final end = start + maxLength > source.length ? source.length : start + maxLength;
  var snippet = source.substring(start, end).trim();
  if (start > 0) snippet = '${EllipsisChars.horizontal}$snippet';
  if (end < source.length) snippet = '$snippet${EllipsisChars.horizontal}';
  return snippet;
}