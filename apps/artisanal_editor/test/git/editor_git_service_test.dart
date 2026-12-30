import 'package:artisanal_editor/src/git/editor_git_service.dart';
import 'package:test/test.dart';

void main() {
  group('EditorGitService.parsePorcelainZ', () {
    test('parses branch header and mixed entries', () {
      final status = EditorGitService.parsePorcelainZ([
        '## main...origin/main [ahead 1]',
        ' M lib/unstaged.dart',
        'M  lib/staged.dart',
        'AM lib/both.dart',
        '?? notes.txt',
      ]);

      expect(status.branch, 'main');
      expect(status.entries, [
        const EditorGitEntry(
          staged: ' ',
          unstaged: 'M',
          path: 'lib/unstaged.dart',
        ),
        const EditorGitEntry(
          staged: 'M',
          unstaged: ' ',
          path: 'lib/staged.dart',
        ),
        const EditorGitEntry(
          staged: 'A',
          unstaged: 'M',
          path: 'lib/both.dart',
        ),
        const EditorGitEntry(
          staged: '?',
          unstaged: '?',
          path: 'notes.txt',
        ),
      ]);
      expect(status.stagedCount, 2);
      expect(status.modifiedCount, 2);
      expect(status.untrackedCount, 1);
      expect(status.isClean, isFalse);
    });

    test('detached HEAD has no branch', () {
      final status = EditorGitService.parsePorcelainZ([
        '## HEAD (no branch)',
        ' M a.dart',
      ]);
      expect(status.branch, isNull);
      expect(status.entries.single.path, 'a.dart');
    });

    test('clean tree has only the branch header', () {
      final status = EditorGitService.parsePorcelainZ(['## main']);
      expect(status.branch, 'main');
      expect(status.isClean, isTrue);
    });

    test('rename entries consume the following original-path field', () {
      final status = EditorGitService.parsePorcelainZ([
        '## main',
        'R  lib/new_name.dart',
        'lib/old_name.dart',
        ' M lib/after.dart',
      ]);
      expect(status.entries, [
        const EditorGitEntry(
          staged: 'R',
          unstaged: ' ',
          path: 'lib/new_name.dart',
          originalPath: 'lib/old_name.dart',
        ),
        const EditorGitEntry(
          staged: ' ',
          unstaged: 'M',
          path: 'lib/after.dart',
        ),
      ]);
      expect(status.entries.first.code, 'R');
    });
  });
}
