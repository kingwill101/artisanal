import 'pages.dart';
import 'search_core.dart';

List<Map<String, Object?>> indexPages(List<RepoDoc> docs) {
  final entries = <Map<String, Object?>>[];
  for (final doc in docs) {
    entries.add(
      SearchEntry(
        id: doc.id,
        kind: 'doc',
        title: doc.title,
        description: doc.description,
        url: doc.url,
        keywords: [
          doc.categoryLabel,
          doc.category,
          ...doc.id.split('/'),
          ..._headings(doc.body),
        ],
        text: _excerpt(_plainText(doc.body), 4000),
      ).toJson(),
    );
  }

  return entries;
}

List<String> _headings(String markdown) {
  final headings = <String>[];
  for (final line in markdown.split('\n')) {
    final match = RegExp(r'^#{2,6}\s+(.+?)\s*#*\s*$').firstMatch(line);
    if (match != null) {
      final text = cleanInline(match.group(1)!);
      if (text.isNotEmpty) headings.add(text);
    }
  }
  return headings;
}

String _plainText(String markdown) {
  return markdown
      .replaceAllMapped(RegExp(r'^ {0,3}(```+|~~~+)[^\n]*$', multiLine: true), (_) => ' ')
      .replaceAllMapped(RegExp(r'!\[([^\]]*)\]\([^)]*\)'), (m) => m[1] ?? '')
      .replaceAllMapped(RegExp(r'\[([^\]]+)\]\([^)]*\)'), (m) => m[1] ?? '')
      .replaceAllMapped(RegExp(r'`([^`]+)`'), (m) => m[1] ?? '')
      .replaceAllMapped(RegExp(r'^ {0,3}#{1,6}\s+', multiLine: true), (_) => '')
      .replaceAllMapped(RegExp(r'^ {0,3}>\s?', multiLine: true), (_) => '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

String _excerpt(String text, int maxLength) {
  if (text.length <= maxLength) return text;
  return '${text.substring(0, maxLength).trimRight()}…';
}
