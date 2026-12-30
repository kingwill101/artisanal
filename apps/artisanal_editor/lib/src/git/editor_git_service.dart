import 'dart:io';

/// One entry from `git status --porcelain=v1`.
///
/// [staged] is the index status (X), [unstaged] the worktree status
/// (Y); either may be a space. Untracked files report `??`.
final class EditorGitEntry {
  const EditorGitEntry({
    required this.staged,
    required this.unstaged,
    required this.path,
    this.originalPath,
  });

  final String staged;
  final String unstaged;

  /// Repo-relative path (forward slashes).
  final String path;

  /// For renames/copies, the source path.
  final String? originalPath;

  bool get isUntracked => staged == '?' && unstaged == '?';

  bool get isStaged => staged != ' ' && staged != '?';

  bool get isModified => unstaged != ' ' && unstaged != '?';

  /// Short display code: untracked `?`, otherwise the most
  /// significant of the staged/worktree codes.
  String get code =>
      isUntracked ? '?' : (isStaged ? staged : unstaged);

  @override
  bool operator ==(Object other) =>
      other is EditorGitEntry &&
      other.staged == staged &&
      other.unstaged == unstaged &&
      other.path == path &&
      other.originalPath == originalPath;

  @override
  int get hashCode => Object.hash(staged, unstaged, path, originalPath);

  @override
  String toString() => 'EditorGitEntry($code $path)';
}

/// Snapshot of repository status plus the current branch.
final class EditorGitStatus {
  const EditorGitStatus({this.branch, this.entries = const []});

  /// Current branch name, or null when detached/unknown.
  final String? branch;

  final List<EditorGitEntry> entries;

  int get stagedCount => entries.where((e) => e.isStaged).length;

  int get modifiedCount => entries.where((e) => e.isModified).length;

  int get untrackedCount => entries.where((e) => e.isUntracked).length;

  bool get isClean => entries.isEmpty;
}

/// Runs git commands against a workspace root and parses
/// `git status --porcelain=v1 --branch -z` output.
final class EditorGitService {
  const EditorGitService();

  /// Parses the NUL-separated fields of
  /// `git status --porcelain=v1 --branch -z`. The first field is
  /// the `## branch...upstream [ahead N, behind M]` header;
  /// rename/copy entries are followed by an extra NUL field holding
  /// the original path. Pure and unit-testable.
  static EditorGitStatus parsePorcelainZ(List<String> fields) {
    String? branch;
    final entries = <EditorGitEntry>[];
    var index = 0;
    if (fields.isNotEmpty && fields.first.startsWith('## ')) {
      final header = fields.first.substring(3);
      var end = header.length;
      final dots = header.indexOf('...');
      if (dots >= 0) end = dots;
      final space = header.indexOf(' ');
      if (space >= 0 && space < end) end = space;
      final name = header.substring(0, end);
      branch = name.startsWith('HEAD') ? null : name;
      index = 1;
    }
    while (index < fields.length) {
      final field = fields[index++];
      if (field.length < 4) continue;
      final staged = field[0];
      final unstaged = field[1];
      final path = field.substring(3);
      String? originalPath;
      if (staged == 'R' || staged == 'C') {
        // Rename/copy: with -z the next NUL field is the source path.
        if (index < fields.length) originalPath = fields[index++];
      }
      entries.add(
        EditorGitEntry(
          staged: staged,
          unstaged: unstaged,
          path: path,
          originalPath: originalPath,
        ),
      );
    }
    return EditorGitStatus(branch: branch, entries: entries);
  }

  Future<EditorGitStatus> status(String root) async {
    final fields = await _run(root, [
      'status',
      '--porcelain=v1',
      '--branch',
      '-z',
      '--untracked-files=all',
    ]);
    return parsePorcelainZ(fields);
  }

  /// Stages every change (`git add -A`) and returns the new status.
  Future<EditorGitStatus> stageAll(String root) async {
    await _run(root, ['add', '-A']);
    return status(root);
  }

  /// Commits the currently staged changes with [message] and
  /// returns the refreshed status. Throws StateError when git
  /// rejects the commit (e.g. nothing staged).
  Future<EditorGitStatus> commit(String root, String message) async {
    await _run(root, ['commit', '-m', message]);
    return status(root);
  }

  /// Unified diff for [path] against HEAD (or against /dev/null
  /// for untracked files).
  Future<String> diffFor(
    String root,
    String path, {
    required bool untracked,
  }) async {
    if (untracked) {
      final result = await Process.run('git', [
        '-C',
        root,
        'diff',
        '--no-index',
        '--',
        '/dev/null',
        path,
      ]);
      // --no-index exits 1 when differences exist; stdout is the diff.
      return result.stdout as String;
    }
    final out = await _runRaw(root, ['diff', 'HEAD', '--', path]);
    return out;
  }

  Future<List<String>> _run(String root, List<String> args) async {
    final out = await _runRaw(root, args);
    if (out.isEmpty) return const [];
    return out.split('\x00').where((f) => f.isNotEmpty).toList();
  }

  Future<String> _runRaw(String root, List<String> args) async {
    final result = await Process.run('git', [
      '-C',
      root,
      ...args,
    ]);
    if (result.exitCode != 0) {
      throw StateError(
        'git ${args.first} failed (${result.exitCode}): ${result.stderr}'.trim(),
      );
    }
    return result.stdout as String;
  }
}
