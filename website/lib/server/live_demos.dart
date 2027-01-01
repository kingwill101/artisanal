import 'dart:convert';
import 'dart:io';

import 'repo_files.dart';

/// Metadata for one generated native demo (TEA registry entry, widgets
/// registry entry, or runnable guide snippet).
class LiveDemoMeta {
  const LiveDemoMeta({
    required this.id,
    required this.kind,
    required this.height,
  });

  final String id;

  /// `'tea'`, `'widgets'`, `'console'`, or `'terminal'`.
  final String kind;

  /// Per-demo stage height override in CSS pixels, or null for the default.
  final int? height;
}

Map<String, LiveDemoMeta>? _metaIndex;

/// Every native demo in `.native-demos/live_demo_meta.json`, keyed by demo
/// id. Empty when the metadata file has not been generated yet (e.g. under
/// `jaspr serve` before a build).
Map<String, LiveDemoMeta> liveDemoMetaIndex() => _metaIndex ??= _loadMetaIndex();

Map<String, LiveDemoMeta> _loadMetaIndex() {
  try {
    // tool/src/generate_native_demos.dart runs before `jaspr build` and writes
    // `.native-demos/live_demo_meta.json` for every native demo. It may be
    // absent under `jaspr serve`; then runnable snippets still render their
    // static source.
    final file = resolveRepoFile('website/.native-demos/live_demo_meta.json');
    final raw = jsonDecode(file.readAsStringSync());
    if (raw is! Map<String, Object?>) return const {};
    final demos = raw['demos'];
    if (demos is! Map<String, Object?>) return const {};
    final index = <String, LiveDemoMeta>{};
    for (final entry in demos.entries) {
      final id = entry.key;
      final meta = entry.value;
      if (meta is! Map<String, Object?>) continue;
      final height = meta['height'];
      index[id] = LiveDemoMeta(
        id: id,
        kind: meta['kind'] is String ? meta['kind']! as String : 'tea',
        height: height is int ? height : null,
      );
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

/// Deterministic snippet slug shared with the docs-fence classifier in
/// `website/tool/src/generate_native_demos.dart`: docs-relative path without
/// extension, lowercased, with `/` and `-` replaced by `_`.
String snippetDocSlugForPagePath(String pagePath) {
  var relative = pagePath.replaceAll('\\', '/');
  if (relative.startsWith('docs/')) relative = relative.substring(5);
  relative = relative.replaceFirst(RegExp(r'\.mdx?$'), '');
  return relative.toLowerCase().replaceAll(RegExp(r'[/\-]'), '_');
}
