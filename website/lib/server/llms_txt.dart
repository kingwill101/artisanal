import '../site.dart';
import 'examples_registry.dart';
import 'repo_docs.dart';

/// Builds `/llms.txt` from the same in-memory catalog that renders the site:
/// real docs loaded from `docs/` and the real example registry.
///
/// This replaces `website/scripts/generate-llms-txt.mjs`. Output matches the
/// old file semantically and in order: docs in frozen sidebar order, examples
/// grouped by category id (alphabetical) with entries ordered by `order` then
/// slug, using the llmstxt.org layout (H1, blockquote, H2 sections).
String buildLlmsTxt(List<RepoDoc> docs, ExamplesRegistry registry) {
  final buffer = StringBuffer()
    ..writeln('# $siteName')
    ..writeln()
    ..writeln('> Build polished command-line tools and terminal apps in Dart')
    ..writeln()
    ..writeln('## Docs')
    ..writeln();

  for (final doc in docs) {
    buffer.writeln(_describeLine(doc.title, doc.absoluteUrl, doc.description));
  }

  buffer
    ..writeln()
    ..writeln('## Examples')
    ..writeln();

  final categoryIds = registry.categories.map((c) => c.id).toList()..sort();
  final categoryLabels = {for (final c in registry.categories) c.id: c.label};
  for (final categoryId in categoryIds) {
    buffer
      ..writeln('### ${categoryLabels[categoryId] ?? categoryId}')
      ..writeln();
    final entries = registry.inCategory(categoryId).toList()
      ..sort((a, b) {
        final orderA = a.order == 0 ? 1 << 30 : a.order;
        final orderB = b.order == 0 ? 1 << 30 : b.order;
        final byOrder = orderA.compareTo(orderB);
        return byOrder != 0 ? byOrder : a.slug.compareTo(b.slug);
      });
    for (final entry in entries) {
      buffer.writeln(
        _describeLine(entry.title, '$siteOrigin${registry.routeFor(entry)}', entry.tagline),
      );
    }
    buffer.writeln();
  }

  final lines = buffer.toString().split('\n');
  while (lines.isNotEmpty && lines.last.isEmpty) {
    lines.removeLast();
  }
  return '${lines.join('\n')}\n';
}

String _describeLine(String title, String url, String description) {
  final cleanDescription = cleanInline(description);
  final escapedTitle = title.replaceAll(RegExp(r'\s+'), ' ').trim().replaceAll('[', r'\[').replaceAll(']', r'\]');
  return cleanDescription.isEmpty
      ? '- [$escapedTitle]($url)'
      : '- [$escapedTitle]($url): $cleanDescription';
}
