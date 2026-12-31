import 'dart:io';

import 'package:path/path.dart' as p;

/// Walks up from the current directory until [relativePath] exists.
///
/// `jaspr build`, `jaspr serve`, and the Dart tools in `website/tool/` are
/// normally run with `website/` as the working directory, while some tooling
/// runs from the repo root. Both resolve through this helper.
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

/// The repository's `docs/` directory.
Directory repoDocsDir() => resolveRepoFile('docs/docs_index.md').parent;

/// The repository root (parent of `website/` and `docs/`).
Directory repoRootDir() => repoDocsDir().parent;

/// The `website/` project directory.
Directory websiteDir() => Directory(p.join(repoRootDir().path, 'website'));

/// Counts the hand-written markdown docs under the repo's `docs/` directory.
int countRepoDocs() {
  final root = repoDocsDir();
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
