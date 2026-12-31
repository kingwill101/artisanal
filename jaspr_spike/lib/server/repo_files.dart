import 'dart:io';

import 'package:path/path.dart' as p;

/// Walks up from the current directory until [relativePath] exists.
///
/// `jaspr build` and `jaspr serve` run with the spike directory as the
/// working directory, while tests and some tooling may run from the repo root.
File resolveRepoFile(String relativePath) {
  var dir = Directory.current.absolute;
  for (var depth = 0; depth < 8; depth++) {
    final candidate = File(p.join(dir.path, relativePath));
    if (candidate.existsSync()) return candidate;
    final parent = dir.parent;
    if (parent.path == dir.path) break;
    dir = parent;
  }
  throw StateError(
    'Could not find repo file "$relativePath" from ${Directory.current.path}',
  );
}

String readRepoText(String relativePath) =>
    resolveRepoFile(relativePath).readAsStringSync();

/// Counts the hand-written markdown docs under the repo's `docs/` directory.
int countRepoDocs() {
  final root = resolveRepoFile('docs/docs_index.md').parent;
  var count = 0;
  for (final entity in root.listSync(recursive: true)) {
    if (entity is File &&
        entity.path.endsWith('.md') &&
        !entity.path.endsWith('workspace_architecture.md')) {
      count++;
    }
  }
  return count;
}
