import 'dart:io';

import 'package:artisanal/terminal.dart' show KeyType;
import 'package:artisanal_editor/src/ui/editor_app.dart';
import 'package:artisanal_editor/src/workspace/editor_file_repository.dart';
import 'package:artisanal_editor/src/workspace/editor_workspace.dart';
import 'package:artisanal_widgets/testing.dart';
import 'package:test/test.dart';

import '../../fixtures/document.dart';

void main() {
  test('idle after navigation and typing leaves plain text unjoined', () async {
    final dir = Directory.systemTemp.createTempSync('editor-idle-');
    addTearDown(() => dir.deleteSync(recursive: true));
    const lines = 250000;
    writeDocumentFixture(File('${dir.path}/sample.txt'), lines);
    const repository = EditorFileRepository();
    final files = [
      repository.entryForPath('${dir.path}/sample.txt', root: dir.path),
    ];
    final workspace = EditorWorkspace(
      root: dir.path,
      files: files,
      repository: repository,
    );
    addTearDown(workspace.dispose);
    final buffer = await workspace.open(files.single);
    final tester = WidgetTester(screenWidth: 207, screenHeight: 59);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));
    tester.sendKey('G');
    tester.sendKey('i');
    tester.sendKey('X');
    tester.sendSpecialKey(KeyType.escape);
    tester.sendKey('G');
    final document = buffer.controller.document;
    expect(document.lineAt(lines - 1), contains('X'));
    expect(document.debugHasTextCache, isFalse);
    await Future<void>.delayed(const Duration(milliseconds: 550));
    tester.pump();
    await Future<void>.delayed(Duration.zero);
    tester.pump();
    expect(document.debugHasTextCache, isFalse);
    tester.sendKey('k');
    expect(
      document.positionForOffset(buffer.controller.model.cursorOffset).line,
      lines - 2,
    );
    buffer.controller.setCursor(lines - 2, 0);
    tester.sendKey('y');
    tester.sendKey('w');
    expect(buffer.modal.registerText, fixtureRow);
    expect(document.debugHasTextCache, isFalse);
  });
}
