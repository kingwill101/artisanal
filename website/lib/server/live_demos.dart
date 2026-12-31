import 'dart:convert';
import 'dart:io';

import 'repo_files.dart';

/// One documentation snippet demo published by
/// `website/scripts/build-live-demos.mjs`.
class LiveSnippetDemo {
  const LiveSnippetDemo({required this.id, required this.frameTick});

  final String id;
  final bool frameTick;
}

Map<String, LiveSnippetDemo>? _manifestIndex;

/// Returns the dispatcher manifest entry for [snippetId], or null when the
/// manifest is absent or has no compiled demo for that snippet.
LiveSnippetDemo? liveSnippetDemo(String snippetId) {
  final index = _manifestIndex ??= _loadManifestIndex();
  return index[snippetId];
}

Map<String, LiveSnippetDemo> _loadManifestIndex() {
  try {
    // tool/build.dart compiles live demos before `jaspr build`, so the published
    // manifest exists at static render time. It may be absent under `jaspr
    // serve`; then runnable snippets still render their static source.
    final file = resolveRepoFile('website/static/live-demos/manifest.json');
    final raw = jsonDecode(file.readAsStringSync());
    if (raw is! Map<String, Object?>) return const {};
    final demos = raw['demos'];
    if (demos is! List<Object?>) return const {};
    final index = <String, LiveSnippetDemo>{};
    for (final item in demos) {
      if (item is! Map<String, Object?>) continue;
      final id = item['id'];
      if (id is! String || !id.startsWith('snippet_')) continue;
      index[id] = LiveSnippetDemo(id: id, frameTick: item['frameTick'] == true);
    }
    return index;
  } on StateError {
    return const {};
  } on FormatException {
    return const {};
  } on FileSystemException {
    return const {};
  }
}

/// Deterministic snippet slug shared with
/// `website/scripts/build-live-demos.mjs`: docs-relative path without
/// extension, lowercased, with `/` and `-` replaced by `_`.
String snippetDocSlugForPagePath(String pagePath) {
  var relative = pagePath.replaceAll('\\', '/');
  if (relative.startsWith('docs/')) relative = relative.substring(5);
  relative = relative.replaceFirst(RegExp(r'\.mdx?$'), '');
  return relative.toLowerCase().replaceAll(RegExp(r'[/\-]'), '_');
}
