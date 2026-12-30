import '../client/json.dart';

/// One entry in a repository directory listing (contents API).
final class GithubRepoEntry {
  const GithubRepoEntry({
    required this.name,
    required this.path,
    required this.type,
    this.size = 0,
  });

  final String name;
  final String path;

  /// REST contents type: `file`, `dir`, `symlink`, `submodule`.
  final String type;
  final int size;

  bool get isDirectory => type == 'dir';

  static GithubRepoEntry fromJson(Map<String, Object?> json) {
    return GithubRepoEntry(
      name: ghString(json['name']),
      path: ghString(json['path']),
      type: ghString(json['type'], fallback: 'file'),
      size: ghInt(json['size']),
    );
  }
}

/// One code-search result (REST search `code` item).
final class GithubCodeSearchItem {
  const GithubCodeSearchItem({
    required this.repository,
    required this.path,
    this.sha = '',
    this.snippet = '',
  });

  final String repository;
  final String path;
  final String sha;
  final String snippet;

  static GithubCodeSearchItem fromJson(Map<String, Object?> json) {
    final fragments = <String>[];
    for (final match in ghList(json['text_matches'])) {
      final fragment = ghString(ghMap(match)['fragment']);
      if (fragment.isNotEmpty) fragments.add(fragment.trim());
    }
    return GithubCodeSearchItem(
      repository: ghString(ghMap(json['repository'])['full_name']),
      path: ghString(json['path']),
      sha: ghString(json['sha']),
      snippet: fragments.join('\n…\n'),
    );
  }
}
