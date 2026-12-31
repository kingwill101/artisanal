import 'examples_registry.dart';
import 'repo_docs.dart';

/// Builds `/llms.txt` from the same in-memory catalog that renders the site:
/// real docs loaded from `docs/` and the real example registry.
///
/// This replaces `website/scripts/generate-llms-txt.mjs` for the spike; the
/// output follows the llmstxt.org layout (H1, blockquote, H2 sections).
String buildLlmsTxt(List<RepoDoc> docs, ExamplesRegistry registry) {
  final buffer = StringBuffer()
    ..writeln('# Artisanal')
    ..writeln('> Build polished command-line tools and terminal apps in Dart')
    ..writeln()
    ..writeln('## Docs')
    ..writeln();

  for (final doc in docs) {
    final url = 'https://artisanal.dev${doc.url}';
    final description = doc.description.replaceAll(RegExp(r'\s+'), ' ').trim();
    buffer.writeln(description.isEmpty ? '- [${doc.title}]($url)' : '- [${doc.title}]($url): $description');
  }

  buffer
    ..writeln()
    ..writeln('## Examples')
    ..writeln();

  final categories = [...registry.categories]..sort((a, b) => a.label.compareTo(b.label));
  for (final category in categories) {
    buffer
      ..writeln('### ${category.label}')
      ..writeln();
    for (final entry in registry.inCategory(category.id)) {
      final url = 'https://artisanal.dev${registry.routeFor(entry)}';
      final description = entry.tagline.replaceAll(RegExp(r'\s+'), ' ').trim();
      buffer.writeln(description.isEmpty ? '- [${entry.title}]($url)' : '- [${entry.title}]($url): $description');
    }
    buffer.writeln();
  }

  final text = buffer.toString().trimRight();
  return '$text\n';
}
