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

String readRepoText(String relativePath) => resolveRepoFile(relativePath).readAsStringSync();

bool publishedDoc(String rel) =>
    rel.endsWith('.md') && rel != 'workspace_architecture.md' && !rel.startsWith('examples/');

Directory websiteDir() => resolveRepoFile('website/pubspec.yaml').parent;
Directory repoRootDir() => websiteDir().parent;
Directory repoDocsDir() => Directory(p.join(repoRootDir().path, 'docs'));
int countRepoDocs() => repoDocsDir()
    .listSync(recursive: true)
    .whereType<File>()
    .where((f) => publishedDoc(p.relative(f.path, from: repoDocsDir().path).replaceAll('\\', '/')))
    .length;
