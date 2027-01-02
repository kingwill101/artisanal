import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:artisanal/editor_core.dart'
    show
        EditorCompletionItem,
        EditorCompletionRequest,
        EditorCompletionResult,
        parseSnippet;
import 'package:artisanal_editor/src/ui/editor_app.dart';
import 'package:artisanal_editor/src/lsp/editor_language_service.dart';
import 'package:artisanal_editor/src/workspace/editor_file_repository.dart';
import 'package:artisanal_editor/src/workspace/editor_workspace.dart';
import 'package:artisanal/runtime.dart' as runtime;
import 'package:artisanal/style.dart' show Layout;
import 'package:artisanal/terminal.dart' show Key, KeyType;
import 'package:artisanal_widgets/testing.dart';
import 'package:artisanal_widgets/widgets.dart'
    show Navigator, ThemeScope, ValueKey;
import 'package:path/path.dart' as p;
import 'package:pty2/pty2.dart' show PseudoTerminal;
import 'package:test/test.dart';
import 'package:artisanal_widgets/themes.dart' show PresetThemes;

bool _dartDebugAdapterAvailable() {
  try {
    return Process.runSync('dart', ['debug_adapter', '--help']).exitCode == 0;
  } catch (_) {
    return false;
  }
}

/// CodeLLDB adapter binary from `$ARTISANAL_CODELDB` or PATH.
String? _codelldbAdapterPath() {
  final env = Platform.environment['ARTISANAL_CODELDB'];
  if (env != null && File(env).existsSync()) return env;
  try {
    final found = Process.runSync('which', ['codelldb']);
    final path = '${found.stdout}'.trim();
    return found.exitCode == 0 && path.isNotEmpty ? path : null;
  } catch (_) {
    return null;
  }
}

bool _clangAvailable() {
  try {
    return Process.runSync('clang', ['--version']).exitCode == 0;
  } catch (_) {
    return false;
  }
}

bool _gitAvailable() {
  try {
    return Process.runSync('git', ['--version']).exitCode == 0;
  } catch (_) {
    return false;
  }
}

void main() {
  test('remaps suspend into Ctrl+Z for editor undo', () {
    final message = remapEditorInput(const runtime.SuspendMsg());

    expect(message, isA<runtime.KeyMsg>());
    final key = (message as runtime.KeyMsg).key;
    expect(key.type, KeyType.runes);
    expect(key.ctrl, isTrue);
    expect(key.char, 'z');
  });

  test('preserves interrupts for coordinated terminal shutdown', () {
    const interrupt = runtime.InterruptMsg();

    expect(remapEditorInput(interrupt), same(interrupt));
  });

  test(
    'renders a dense editor and reveals optional panels on demand',
    () async {
      final sandbox = await Directory.systemTemp.createTemp('editor-screen-');
      addTearDown(() async => sandbox.delete(recursive: true));
      await File(p.join(sandbox.path, 'main.dart'))
          .writeAsString('// TODO: implement\nvoid main() {}\n');
      const repository = EditorFileRepository();
      final files = await repository.discover(sandbox.path);
      final workspace = EditorWorkspace(
        root: sandbox.path,
        files: files,
        repository: repository,
      );
      await workspace.open(files.single);

      final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
      addTearDown(tester.dispose);
      final terminals = <_FakePseudoTerminal>[];
      String? terminalRoot;
      await tester.pumpWidget(
        EditorScreen(
          workspace: workspace,
          terminalStarter: (root) {
            terminalRoot = root;
            final terminal = _FakePseudoTerminal();
            terminals.add(terminal);
            return terminal;
          },
        ),
      );

      expect(tester.view, contains('main.dart'));
      expect(tester.view, contains('NORMAL'));
      expect(tester.view, isNot(contains('Tracked TODO item')));
      expect(tester.view, isNot(contains('Problems')));
      expect(tester.view, contains('UTF-8'));
      expect(
        tester.view,
        matches(RegExp('\x1B\\[(?:[0-9:]+;)*4(?:;[0-9:]+)*m')),
        reason: 'diagnostic ranges should render with an underline SGR style',
      );
      final diagnosticTarget = tester.locateText('TODO');
      expect(diagnosticTarget, isNotNull);
      tester.tapAt(diagnosticTarget!.x + 1, diagnosticTarget.y);
      // Virtual-line repaint lands on the next cycle (delayed msg).
      await Future<void>.delayed(Duration.zero);
      tester.pump();
      final diagnosticDetails = tester.locateText('Tracked TODO item.');
      expect(
        diagnosticDetails,
        isNotNull,
        reason: 'clicking an underlined issue should reveal its details',
      );
      expect(
        diagnosticDetails!.y,
        diagnosticTarget.y + 1,
        reason:
            'diagnostic details should render under the affected line, '
            'inside the editor pane',
      );
      expect(
        diagnosticDetails.x,
        greaterThanOrEqualTo(diagnosticTarget.x),
        reason: 'diagnostic details should anchor at the diagnostic column',
      );

      tester.sendMsg(
        const runtime.KeyMsg(Key(KeyType.runes, runes: [0x70], ctrl: true)),
      );
      expect(tester.view, contains('COMMAND PALETTE'));
      expect(tester.view, contains('Save File'));
      tester.typeText('Show Output');
      tester.sendSpecialKey(KeyType.enter);
      expect(tester.view, isNot(contains('COMMAND PALETTE')));
      expect(tester.view, contains('Output panel'));

      tester.sendMsg(
        const runtime.KeyMsg(Key(KeyType.runes, runes: [0x6a], ctrl: true)),
      );
      expect(tester.view, isNot(contains('Output')));

      tester.sendMsg(
        const runtime.KeyMsg(Key(KeyType.runes, runes: [0x60], ctrl: true)),
      );
      expect(tester.view, contains('Terminal'));
      expect(tester.view, contains('TERMINAL'));
      expect(terminalRoot, p.canonicalize(sandbox.path));
      final terminal = terminals.single;
      expect(terminal.lastSize, (width: 81, height: 9));
      expect(
        tester.find.byKeyLocation(const ValueKey('integrated-terminal:1')),
        isNotNull,
      );
      terminal.emit('terminal-ready');
      await Future<void>.delayed(Duration.zero);
      tester.pump();
      expect(tester.view, contains('terminal-ready'));
      final terminalBeforeResize = tester.locateText('terminal-ready')!;
      final bottomDivider = tester.locateText('━')!;
      tester.drag(
        bottomDivider.x,
        bottomDivider.y,
        bottomDivider.x,
        bottomDivider.y - 3,
      );
      final terminalAfterResize = tester.locateText('terminal-ready')!;
      expect(terminalAfterResize.y, lessThan(terminalBeforeResize.y));
      expect(terminal.lastSize, (width: 81, height: 12));
      tester.sendMsg(
        const runtime.KeyMsg(Key(KeyType.runes, runes: [0x63], ctrl: true)),
      );
      tester.sendMsg(remapEditorInput(const runtime.SuspendMsg()));
      tester.sendMsg(
        const runtime.KeyMsg(Key(KeyType.runes, runes: [0x77], ctrl: true)),
      );
      expect(terminal.input, containsAllInOrder(['\x03', '\x1a', '\x17']));
      expect(workspace.openBuffers, hasLength(1));
      terminal.emit('\x1b[?1049h\x1b[>13u\x1b[?1000h\x1b[?1006h');
      await Future<void>.delayed(Duration.zero);
      tester.pump();
      expect(tester.view, contains('TERMINAL'));
      tester.sendSpecialKey(KeyType.down);
      expect(terminal.input, contains('\x1b[B'));
      tester.tap(
        tester.find.byKeyLocation(const ValueKey('close-bottom-panel')),
      );
      expect(tester.view, isNot(contains('Terminal')));
      tester.sendMsg(
        const runtime.KeyMsg(Key(KeyType.runes, runes: [0x60], ctrl: true)),
      );
      terminal.emit('terminal-reopened');
      await Future<void>.delayed(Duration.zero);
      tester.pump();
      expect(tester.view, contains('terminal-reopened'));

      tester.tap(tester.find.byKeyLocation(const ValueKey('new-terminal')));
      expect(terminals, hasLength(2));
      expect(
        tester.find.byKeyLocation(const ValueKey('integrated-terminal:1')),
        isNotNull,
      );
      expect(
        tester.find.byKeyLocation(const ValueKey('integrated-terminal:2')),
        isNotNull,
      );
      final secondTerminal = terminals.last;
      secondTerminal.emit('second-terminal-ready');
      await Future<void>.delayed(Duration.zero);
      tester.pump();
      expect(tester.view, contains('second-terminal-ready'));
      tester.sendMsg(
        const runtime.KeyMsg(Key(KeyType.runes, runes: [0x64], ctrl: true)),
      );
      tester.pump();
      expect(secondTerminal.killed, isTrue);
      expect(
        tester.find.byKeyLocation(const ValueKey('integrated-terminal:1')),
        isNotNull,
      );

      tester.tap(tester.find.byKeyLocation(const ValueKey('new-terminal')));
      final thirdTerminal = terminals.last;
      expect(thirdTerminal, isNot(same(secondTerminal)));
      tester.sendMsg(const runtime.InterruptMsg());
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(terminal.killed, isTrue);
      expect(thirdTerminal.killed, isTrue);
    },
  );

  test('keeps editor navigation and typing active under the F12 diagnostics overlay', () async {
    final sandbox = await Directory.systemTemp.createTemp(
      'editor-f12-navigation-',
    );
    addTearDown(() async => sandbox.delete(recursive: true));
    final file = File(p.join(sandbox.path, 'main.dart'));
    await file.writeAsString('one\ntwo\n');
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    final buffer = await workspace.open(files.single);
    buffer.controller.setCursor(0, 0);

    // Use the production UV renderer here: the complaint is about the
    // overlay being visible while input is still delivered to the editor.
    final tester = WidgetTester(
      screenWidth: 110,
      screenHeight: 34,
      enableRenderer: true,
      enableNativeFrameCapture: true,
      altScreen: true,
    );
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    tester.sendKey('i');
    expect(tester.view, contains('INSERT'));
    tester.typeText('abc');
    expect(buffer.controller.text, 'abcone\ntwo\n');
    expect(buffer.controller.line, 0);
    expect(buffer.controller.column, 3);

    tester.sendSpecialKey(KeyType.left);
    expect(buffer.controller.column, 2);
    tester.sendSpecialKey(KeyType.right);
    expect(buffer.controller.column, 3);

    // Toggle the actual Program-owned overlay, rather than invoking its
    // controller directly, before exercising the rest of the editor input.
    tester.sendSpecialKey(KeyType.f12);
    expect(tester.rendererOutput, contains('Artisanal DevTools'));

    tester.sendSpecialKey(KeyType.home);
    expect(buffer.controller.column, 0);
    tester.sendSpecialKey(KeyType.end);
    expect(buffer.controller.column, 6);
    tester.sendSpecialKey(KeyType.backspace);
    expect(buffer.controller.text, 'abcon\ntwo\n');
    expect(buffer.controller.column, 5);

    tester.sendSpecialKey(KeyType.tab);
    expect(buffer.controller.text, 'abcon  \ntwo\n');
    expect(buffer.controller.column, 7);

    tester.typeText('xyz');
    expect(buffer.controller.text, 'abcon  xyz\ntwo\n');
    expect(buffer.controller.column, 10);
    tester.sendSpecialKey(KeyType.left);
    expect(buffer.controller.column, 9);
    tester.sendSpecialKey(KeyType.right);
    expect(buffer.controller.column, 10);

    ({int x, int y}) overlayPoint(String text) {
      final lines = tester.latestNativeFrame!.plainText.split('\n');
      for (var y = 0; y < lines.length; y++) {
        final index = lines[y].indexOf(text);
        if (index >= 0) {
          return (x: Layout.visibleLength(lines[y].substring(0, index)), y: y);
        }
      }
      fail('Missing overlay text: $text');
    }

    final messages = overlayPoint('messages');
    tester.tapAt(messages.x, messages.y);
    expect(tester.latestNativeFrame!.plainText, contains('[messages]'));
    final output = overlayPoint('output');
    tester.tapAt(output.x, output.y);
    expect(tester.latestNativeFrame!.plainText, contains('[output]'));

    final title = overlayPoint('Captured Output');
    tester.mouseDown(title.x, title.y);
    tester.mouseMove(20, 12);
    tester.mouseUp(20, 12);
    expect(overlayPoint('Captured Output'), (x: 20, y: 12));
    final metrics = overlayPoint('metrics');
    tester.tapAt(metrics.x, metrics.y);
    expect(overlayPoint('Artisanal DevTools'), (x: 20, y: 12));

    // Clicking tabs and dragging the HUD must not transfer keyboard focus.
    tester.typeText('!');
    expect(buffer.controller.text, 'abcon  xyz!\ntwo\n');

    // Rendering the changed frame must not make the diagnostics layer
    // disappear, and all editor keys above must have reached the buffer.
    expect(tester.latestNativeFrame!.plainText, contains('Artisanal DevTools'));
    expect(tester.view, contains('abcon'));
  });

  test('shows a resizable Markdown preview that can be toggled', () async {
    final sandbox = await Directory.systemTemp.createTemp(
      'editor-markdown-preview-',
    );
    addTearDown(() async => sandbox.delete(recursive: true));
    final readme = File(p.join(sandbox.path, 'README.md'));
    await readme.writeAsString(
      '# Preview heading\n\nA **rendered** paragraph.\n',
    );
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    await workspace.open(files.single);

    final tester = WidgetTester(screenWidth: 120, screenHeight: 30);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    expect(tester.view, contains('MARKDOWN PREVIEW'));
    expect(tester.view, contains('Preview heading'));

    tester.tap(
      tester.find.byKeyLocation(
        ValueKey('close-markdown-preview:${p.canonicalize(readme.path)}'),
      ),
    );
    expect(tester.view, isNot(contains('MARKDOWN PREVIEW')));

    tester.sendMsg(
      const runtime.KeyMsg(
        Key(KeyType.runes, runes: [0x76], ctrl: true, shift: true),
      ),
    );
    expect(tester.view, contains('MARKDOWN PREVIEW'));

    tester.sendMsg(
      const runtime.KeyMsg(Key(KeyType.runes, runes: [0x70], ctrl: true)),
    );
    tester.typeText('Markdown Preview');
    tester.sendSpecialKey(KeyType.enter);
    expect(tester.view, isNot(contains('MARKDOWN PREVIEW')));
  });

  test('markdown preview refreshes after edits, survives moves', () async {
    final sandbox = await Directory.systemTemp.createTemp(
      'editor-markdown-refresh-',
    );
    addTearDown(() async => sandbox.delete(recursive: true));
    final readme = File(p.join(sandbox.path, 'README.md'));
    await readme.writeAsString('# Preview heading\n\nA paragraph.\n');
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    await workspace.open(files.single);

    final tester = WidgetTester(screenWidth: 120, screenHeight: 30);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));
    expect(tester.view, contains('MARKDOWN PREVIEW'));

    // Edit the document: the memoized preview must rebuild.
    tester.sendKey('i');
    tester.typeText('prelude ');
    tester.sendSpecialKey(KeyType.escape);
    tester.pump();
    expect(Layout.stripAnsi(tester.view), contains('prelude'));

    // Cursor movement alone keeps the (cached) preview intact.
    tester.sendSpecialKey(KeyType.down);
    tester.sendSpecialKey(KeyType.down);
    tester.pump();
    expect(tester.view, contains('MARKDOWN PREVIEW'));
    expect(Layout.stripAnsi(tester.view), contains('prelude'));
  });

  test('file tree and editor respond to mouse wheel scrolling', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-scroll-');
    addTearDown(() async => sandbox.delete(recursive: true));
    for (var index = 0; index < 30; index++) {
      await File(
        p.join(
          sandbox.path,
          'lib',
          'src',
          'file_${index.toString().padLeft(2, '0')}.dart',
        ),
      ).create(recursive: true);
    }
    final activeFile = File(p.join(sandbox.path, 'main.dart'));
    await activeFile.writeAsString(
      List.generate(40, (index) => '// line $index').join('\n'),
    );
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    final buffer = await workspace.open(
      files.singleWhere((file) => file.path == p.canonicalize(activeFile.path)),
    );
    buffer.controller.setCursor(0, 0);

    final tester = WidgetTester(screenWidth: 100, screenHeight: 24);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    expect(tester.view, contains('lib'));
    expect(tester.view, isNot(contains('src')));
    expect(tester.view, isNot(contains('file_00')));
    tester.tap(tester.find.byKeyLocation(const ValueKey('explorer:lib')));
    expect(tester.view, contains('src'));
    expect(tester.view, isNot(contains('file_00')));
    tester.tap(tester.find.byKeyLocation(const ValueKey('explorer:lib/src')));
    expect(tester.view, contains('file_00'));
    expect(tester.view, contains('█'));
    final treeTarget = tester.locateText('file_00');
    expect(treeTarget, isNotNull);
    tester.sendMsg(
      runtime.MouseMsg(
        action: runtime.MouseAction.wheel,
        button: runtime.MouseButton.wheelDown,
        x: treeTarget!.x,
        y: treeTarget.y,
      ),
    );
    expect(tester.view, isNot(contains('file_00')));

    final editorTarget = tester.locateText('line 0');
    expect(editorTarget, isNotNull);
    tester.sendMsg(
      runtime.MouseMsg(
        action: runtime.MouseAction.wheel,
        button: runtime.MouseButton.wheelDown,
        x: editorTarget!.x,
        y: editorTarget.y,
      ),
    );
    // Wheel scrolls the viewport; the cursor document line is
    // unchanged (it may scroll off-screen, as in VS Code/Vim).
    expect(buffer.controller.line, 0);
    expect(buffer.controller.model.viewportStartRow, 3);
    expect(tester.view, isNot(contains('// line 0')));
  });

  test('wheel scrolling keeps an in-view cursor in place', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-wheel-');
    addTearDown(() async => sandbox.delete(recursive: true));
    await File(
      p.join(sandbox.path, 'main.dart'),
    ).writeAsString(List.generate(100, (i) => '// line $i').join('\n'));
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    final buffer = await workspace.open(files.single);

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));
    buffer.controller.setCursor(10, 0);
    buffer.controller.model.scrollToRow(0);
    tester.pump();

    final editorTarget = tester.locateText('// line 10');
    expect(editorTarget, isNotNull);
    tester.sendMsg(
      runtime.MouseMsg(
        action: runtime.MouseAction.wheel,
        button: runtime.MouseButton.wheelDown,
        x: editorTarget!.x,
        y: editorTarget.y,
      ),
    );

    // Viewport scrolled by the wheel delta (3) but the cursor's
    // document line did not move, and line 10 is still on screen.
    // (locateText, not view.contains: the cursor row's text is
    // ANSI-split by cursor styling in the raw view.)
    expect(buffer.controller.line, 10);
    expect(buffer.controller.model.viewportStartRow, 3);
    expect(tester.locateText('// line 10'), isNotNull);
    expect(tester.locateText('// line 0'), isNull);

    // Scrolling back up restores the viewport; cursor still put.
    tester.sendMsg(
      runtime.MouseMsg(
        action: runtime.MouseAction.wheel,
        button: runtime.MouseButton.wheelUp,
        x: editorTarget.x,
        y: editorTarget.y,
      ),
    );
    expect(buffer.controller.line, 10);
    expect(buffer.controller.model.viewportStartRow, 0);
    expect(tester.locateText('// line 0'), isNotNull);
  });

  test('closes clean tabs and offers save-and-close for dirty tabs', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-close-');
    addTearDown(() async => sandbox.delete(recursive: true));
    final firstFile = File(p.join(sandbox.path, 'first.dart'));
    final secondFile = File(p.join(sandbox.path, 'second.dart'));
    await firstFile.writeAsString('void first() {}\n');
    await secondFile.writeAsString('void second() {}\n');
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    final first = await workspace.open(files.first);
    await workspace.open(files.last);

    final tester = WidgetTester(screenWidth: 100, screenHeight: 24);
    addTearDown(tester.dispose);
    await tester.pumpWidget(
      ThemeScope(
        theme: PresetThemes.ayu(),
        child: Navigator(home: EditorScreen(workspace: workspace)),
      ),
    );

    tester.tap(
      tester.find.byKeyLocation(
        ValueKey('close-tab:${p.canonicalize(secondFile.path)}'),
      ),
    );
    expect(workspace.openBuffers, [same(first)]);
    first.controller.insertText('// changed\n');
    tester.sendMsg(
      const runtime.KeyMsg(Key(KeyType.runes, runes: [0x77], ctrl: true, shift: true)),
    );
    expect(workspace.openBuffers, [same(first)]);
    expect(tester.view, contains('UNSAVED CHANGES'));
    expect(tester.view, contains('Save and close'));
    expect(tester.view, contains('Discard changes'));
    expect(tester.view, contains('Keep editing'));
    expect(
      tester.locateText('UNSAVED CHANGES')?.y,
      inInclusiveRange(1, 20),
      reason: 'the dirty-buffer prompt should be a visible compact dialog',
    );
    expect(
      tester.locateText('void'),
      isNotNull,
      reason: 'the default modal barrier should not hide the editor',
    );

    tester.sendSpecialKey(KeyType.escape);
    await _waitFor(
      () => !tester.view.contains('UNSAVED CHANGES'),
      tester: tester,
      description: 'dirty close dialog to dismiss',
    );
    expect(workspace.openBuffers, [same(first)]);
    expect(tester.view, isNot(contains('UNSAVED CHANGES')));

    tester.sendMsg(
      const runtime.KeyMsg(Key(KeyType.runes, runes: [0x77], ctrl: true, shift: true)),
    );
    expect(tester.view, contains('UNSAVED CHANGES'));
    tester.sendSpecialKey(KeyType.enter);
    await _waitFor(
      () => workspace.openBuffers.isEmpty,
      tester: tester,
      description: 'saved buffer to close',
    );

    expect(workspace.openBuffers, isEmpty);
    expect(await firstFile.readAsString(), contains('// changed'));
  });

  test('dirty close can explicitly discard edits', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-discard-');
    addTearDown(() async => sandbox.delete(recursive: true));
    final file = File(p.join(sandbox.path, 'main.dart'));
    const original = 'void main() {}\n';
    await file.writeAsString(original);
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    final buffer = await workspace.open(files.single);
    buffer.controller.insertText('// discarded\n');

    final tester = WidgetTester(screenWidth: 100, screenHeight: 24);
    addTearDown(tester.dispose);
    await tester.pumpWidget(
      Navigator(home: EditorScreen(workspace: workspace)),
    );

    tester.sendMsg(
      const runtime.KeyMsg(Key(KeyType.runes, runes: [0x77], ctrl: true, shift: true)),
    );
    tester.sendSpecialKey(KeyType.down);
    tester.sendSpecialKey(KeyType.enter);
    await _waitFor(
      () => workspace.openBuffers.isEmpty,
      tester: tester,
      description: 'discarded buffer to close',
    );

    expect(workspace.openBuffers, isEmpty);
    expect(await file.readAsString(), original);
  });

  test('quit saves dirty buffers before terminating every PTY', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-quit-');
    addTearDown(() async => sandbox.delete(recursive: true));
    final file = File(p.join(sandbox.path, 'main.dart'));
    await file.writeAsString('void main() {}\n');
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    final buffer = await workspace.open(files.single);
    buffer.controller.insertText('// retained\n');
    final terminals = <_FakePseudoTerminal>[];

    final tester = WidgetTester(screenWidth: 100, screenHeight: 24);
    addTearDown(tester.dispose);
    await tester.pumpWidget(
      Navigator(
        home: EditorScreen(
          workspace: workspace,
          terminalStarter: (_) {
            final terminal = _FakePseudoTerminal();
            terminals.add(terminal);
            return terminal;
          },
        ),
      ),
    );
    tester.sendMsg(
      const runtime.KeyMsg(Key(KeyType.runes, runes: [0x60], ctrl: true)),
    );
    tester.tap(tester.find.byKeyLocation(const ValueKey('new-terminal')));
    expect(terminals, hasLength(2));
    tester.sendMsg(
      const runtime.KeyMsg(Key(KeyType.runes, runes: [0x60], ctrl: true)),
    );

    tester.sendMsg(
      const runtime.KeyMsg(Key(KeyType.runes, runes: [0x71], ctrl: true)),
    );
    expect(tester.view, contains('Save changes before quitting?'));
    expect(terminals.every((terminal) => !terminal.killed), isTrue);
    tester.sendSpecialKey(KeyType.escape);
    await _waitFor(
      () => !tester.view.contains('Save changes before quitting?'),
      tester: tester,
      description: 'quit confirmation to dismiss',
    );
    expect(terminals.every((terminal) => !terminal.killed), isTrue);

    tester.sendMsg(const runtime.InterruptMsg());
    expect(tester.view, contains('Save changes before quitting?'));
    tester.sendSpecialKey(KeyType.enter);
    await _waitFor(
      () => terminals.every((terminal) => terminal.killed),
      tester: tester,
      description: 'owned terminals to stop',
    );

    expect(await file.readAsString(), contains('// retained'));
  });

  test('Ctrl+Space uses the language service in Artisanal popup', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-complete-');
    addTearDown(() async => sandbox.delete(recursive: true));
    await File(p.join(sandbox.path, 'main.dart')).writeAsString('');
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final language = _CompletionLanguageService();
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
      languageService: language,
    );
    final buffer = await workspace.open(files.single);

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));
    tester.sendMsg(const runtime.KeyMsg(Key(KeyType.space, ctrl: true)));
    await _waitFor(
      () => buffer.controller.model.completionVisible,
      tester: tester,
      description: 'completion popup to become visible',
    );

    expect(buffer.controller.model.completionVisible, isTrue);
    expect(tester.view, contains('uniqueCompletion'));
    tester.sendSpecialKey(KeyType.enter);
    expect(buffer.controller.text, 'uniqueCompletion');
  });

  test('K shows language hover and Escape dismisses it', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-hover-');
    addTearDown(() async => sandbox.delete(recursive: true));
    await File(p.join(sandbox.path, 'main.dart'))
        .writeAsString('void main() {}');
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
      languageService: _CompletionLanguageService(),
    );
    await workspace.open(files.single);

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));
    tester.sendKey('K');
    await Future<void>.delayed(const Duration(milliseconds: 10));
    tester.pump();

    expect(tester.view, contains('HOVER'));
    expect(tester.view, contains('Fake'));
    expect(tester.view, contains('documentation'));
    tester.sendSpecialKey(KeyType.escape);
    expect(tester.view, isNot(contains('Fake')));
  });

  test('hover popup anchors below the cursor line', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-hoverpos-');
    addTearDown(() async => sandbox.delete(recursive: true));
    await File(p.join(sandbox.path, 'main.dart')).writeAsString(
      [for (var i = 0; i < 30; i++) 'void f$i() {}'].join('\n'),
    );
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
      languageService: _CompletionLanguageService(),
    );
    final buffer = await workspace.open(files.single);
    buffer.controller.setCursor(20, 5);

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    tester.sendKey('K');
    await _waitFor(
      () => tester.view.contains('Fake'),
      tester: tester,
      description: 'hover popup',
    );

    final lines = Layout.stripAnsi(tester.view).split('\n');
    final hoverRow = lines.indexWhere((l) => l.contains('HOVER'));
    final cursorRow = lines.indexWhere((l) => l.contains('f20()'));
    expect(hoverRow, greaterThan(cursorRow));
    expect(hoverRow - cursorRow, lessThanOrEqualTo(3));
  });

  test('clicking editor places cursor and updates status line', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-click-');
    addTearDown(() async => sandbox.delete(recursive: true));
    await File(
      p.join(sandbox.path, 'main.dart'),
    ).writeAsString('void helper() {}\nvoid main() { helper(); }\n');
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    final buffer = await workspace.open(files.single);

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    final helper = tester.locateText('helper();');
    expect(helper, isNotNull);
    tester.mouseDown(helper!.x + 1, helper.y);
    tester.mouseUp(helper.x + 1, helper.y);
    tester.pump();
    tester.pump();

    expect(buffer.controller.line, 1);
    expect(
      Layout.stripAnsi(tester.view).split('\n').last,
      contains('Ln 2, Col'),
    );
  });

  test('gd jumps to the symbol definition', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-def-');
    addTearDown(() async => sandbox.delete(recursive: true));
    final mainFile = File(p.join(sandbox.path, 'main.dart'));
    await mainFile.writeAsString(
      'void helper() {}\nvoid main() { helper(); }\n',
    );
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final language = _CompletionLanguageService()
      ..definitionLocation = EditorLanguageLocation(
        path: mainFile.path,
        line: 0,
        character: 5,
      );
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
      languageService: language,
    );
    final buffer = await workspace.open(files.single);
    buffer.controller.setCursor(1, 16);

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    tester.sendKey('g');
    tester.sendKey('d');
    await Future<void>.delayed(const Duration(milliseconds: 10));
    tester.pump();

    expect(buffer.controller.line, 0);
    expect(buffer.controller.column, 5);
    expect(tester.view, contains('main.dart:1:6'));
  });

  test('gD/gt/gi jump to declaration, type and implementation', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-goto-');
    addTearDown(() async => sandbox.delete(recursive: true));
    final mainFile = File(p.join(sandbox.path, 'main.dart'));
    await mainFile.writeAsString(
      'void helper() {}\nclass Foo {}\nvoid main() { helper(); }\n',
    );
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final language = _CompletionLanguageService()
      ..declarationLocation = EditorLanguageLocation(
        path: mainFile.path,
        line: 0,
        character: 5,
      )
      ..typeDefinitionLocation = EditorLanguageLocation(
        path: mainFile.path,
        line: 1,
        character: 6,
      )
      ..implementationLocation = EditorLanguageLocation(
        path: mainFile.path,
        line: 0,
        character: 0,
      );
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
      languageService: language,
    );
    final buffer = await workspace.open(files.single);

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    Future<void> gotoKey(String key, int line, int column) async {
      buffer.controller.setCursor(2, 16);
      tester.sendKey('g');
      tester.sendKey(key);
      await _waitFor(
        () => buffer.controller.line == line &&
            buffer.controller.column == column,
        tester: tester,
        description: 'jump via g$key',
      );
      expect(buffer.controller.line, line);
      expect(buffer.controller.column, column);
    }

    await gotoKey('D', 0, 5); // declaration: helper
    expect(tester.view, contains('main.dart:1:6'));
    await gotoKey('t', 1, 6); // type definition: Foo
    expect(tester.view, contains('main.dart:2:7'));
    await gotoKey('i', 0, 0); // implementation
    expect(tester.view, contains('main.dart:1:1'));
  });

  test('folding keys collapse and expand with gutter markers', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-fold-');
    addTearDown(() async => sandbox.delete(recursive: true));
    final mainFile = File(p.join(sandbox.path, 'main.dart'));
    await mainFile.writeAsString(
      'void main() {\n'
      '  helper();\n'
      '  helper();\n'
      '}\n'
      'void after() {}\n',
    );
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    final buffer = await workspace.open(files.single);
    buffer.controller.setCursor(0, 0);

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    // Expanded fold header shows the open marker and body lines.
    expect(tester.view, contains('▾'));
    expect(tester.view, contains('helper();'));

    Future<void> foldKeys(String second, bool Function() check) async {
      tester.sendKey('z');
      tester.sendKey(second);
      await _waitFor(check, tester: tester, description: 'fold $second');
      tester.pump();
    }

    // zc closes the fold: body hides, marker flips.
    await foldKeys('c', () => tester.view.contains('▸'));
    expect(tester.view, isNot(contains('helper();')));
    expect(buffer.controller.model.folds.isCollapsedAt(0), isTrue);

    // zo reopens it.
    await foldKeys('o', () => tester.view.contains('helper();'));
    expect(tester.view, contains('▾'));
    expect(buffer.controller.model.folds.isCollapsedAt(0), isFalse);

    // za toggles closed again.
    await foldKeys('a', () => tester.view.contains('▸'));
    expect(buffer.controller.model.folds.isCollapsedAt(0), isTrue);

    // zR unfolds everything, zM folds everything.
    await foldKeys('R', () => tester.view.contains('helper();'));
    expect(buffer.controller.model.folds.isCollapsedAt(0), isFalse);
    await foldKeys('M', () => tester.view.contains('▸'));
    expect(buffer.controller.model.folds.isCollapsedAt(0), isTrue);
  });

  test('tree-sitter syntax folds collapse unindented bodies', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-tsfold-');
    addTearDown(() async => sandbox.delete(recursive: true));
    final mainFile = File(p.join(sandbox.path, 'main.dart'));
    // No indentation: indent folds are empty, so only the syntax
    // fold over the function body can collapse `helper();`.
    await mainFile.writeAsString('void main() {\nhelper();\n}\n');
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    final buffer = await workspace.open(files.single);
    buffer.controller.setCursor(0, 0);

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    await _waitFor(
      () => buffer.controller.model.folds.ranges.any(
        (r) => r.startLine == 0 && r.endLine == 2,
      ),
      tester: tester,
      description: 'syntax fold over the function body',
    );
    tester.pump();
    expect(tester.view, contains('▾'));
    expect(tester.view, contains('helper();'));

    tester.sendKey('z');
    tester.sendKey('c');
    await _waitFor(
      () => tester.view.contains('▸'),
      tester: tester,
      description: 'syntax fold collapsed',
    );
    expect(tester.view, isNot(contains('helper();')));
  });

  test(']o and [o jump between tree-sitter blocks', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-block-');
    addTearDown(() async => sandbox.delete(recursive: true));
    final mainFile = File(p.join(sandbox.path, 'main.dart'));
    await mainFile.writeAsString(
      'void first() {\n'
      '  var a = 1;\n'
      '}\n'
      'void second() {\n'
      '  var b = 2;\n'
      '}\n',
    );
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    final buffer = await workspace.open(files.single);
    buffer.controller.setCursor(1, 2);

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    tester.sendKey(']');
    tester.sendKey('o');
    await _waitFor(
      () => buffer.controller.line == 3,
      tester: tester,
      description: 'jump to next block',
    );
    expect(buffer.controller.line, 3);

    tester.sendKey('[');
    tester.sendKey('o');
    await _waitFor(
      () => buffer.controller.line == 0,
      tester: tester,
      description: 'jump to previous block',
    );
    expect(buffer.controller.line, 0);
  });

  test('bundled python folds query spans the whole function', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-pyfold-');
    addTearDown(() async => sandbox.delete(recursive: true));
    final mainFile = File(p.join(sandbox.path, 'main.py'));
    // Indent folds stop at line 2 (the dedented `):` line); the
    // bundled folds.scm function_definition capture spans 0-4.
    await mainFile.writeAsString(
      'def f(\n'
      '    a,\n'
      '    b\n'
      '):\n'
      '    return a\n',
    );
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    final buffer = await workspace.open(files.single);
    buffer.controller.setCursor(0, 0);

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    await _waitFor(
      () => buffer.controller.model.folds.ranges.any(
        (r) => r.startLine == 0 && r.endLine == 4,
      ),
      tester: tester,
      description: 'python syntax fold over the whole function',
    );
    tester.pump();
    expect(Layout.stripAnsi(tester.view), contains('return a'));

    tester.sendKey('z');
    tester.sendKey('c');
    await _waitFor(
      () => tester.view.contains('▸'),
      tester: tester,
      description: 'function collapsed by syntax fold',
    );
    // The closing-paren and return lines are hidden too: proof
    // the wider syntax fold (not the indent fold) was toggled.
    expect(Layout.stripAnsi(tester.view), isNot(contains('return a')));
  });

  test('bundled java folds query collapses unindented class', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-javafold-');
    addTearDown(() async => sandbox.delete(recursive: true));
    final mainFile = File(p.join(sandbox.path, 'Main.java'));
    // Every line at column 0: indent folds are empty, so only the
    // bundled Java folds.scm class_body/block captures can fold.
    await mainFile.writeAsString(
      'class Foo {\n'
      'void m() {\n'
      'run();\n'
      '}\n'
      '}\n',
    );
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    final buffer = await workspace.open(files.single);
    buffer.controller.setCursor(0, 0);

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    await _waitFor(
      () => buffer.controller.model.folds.ranges.any(
        (r) => r.startLine == 0 && r.endLine == 4,
      ),
      tester: tester,
      description: 'java class_body syntax fold',
    );
    tester.pump();
    expect(Layout.stripAnsi(tester.view), contains('run();'));

    tester.sendKey('z');
    tester.sendKey('c');
    await _waitFor(
      () => tester.view.contains('▸'),
      tester: tester,
      description: 'java class collapsed by syntax fold',
    );
    expect(Layout.stripAnsi(tester.view), isNot(contains('run();')));
  });

  test('bundled ruby folds query collapses unindented class', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-rbfold-');
    addTearDown(() async => sandbox.delete(recursive: true));
    final mainFile = File(p.join(sandbox.path, 'main.rb'));
    // Every line at column 0: no indent folds exist, so only the
    // bundled Ruby folds.scm method/class captures can fold.
    await mainFile.writeAsString(
      'class Bar\n'
      'def m\n'
      'run\n'
      'end\n'
      'end\n',
    );
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    final buffer = await workspace.open(files.single);
    buffer.controller.setCursor(0, 0);

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    await _waitFor(
      () => buffer.controller.model.folds.ranges.any(
        (r) => r.startLine == 0 && r.endLine == 4,
      ),
      tester: tester,
      description: 'ruby class syntax fold',
    );
    tester.pump();
    expect(tester.view, contains('run'));

    tester.sendKey('z');
    tester.sendKey('c');
    await _waitFor(
      () => tester.view.contains('▸'),
      tester: tester,
      description: 'ruby class collapsed by syntax fold',
    );
    expect(
      Layout.stripAnsi(tester.view).split('\n').any(
        (line) => line.trim() == 'run',
      ),
      isFalse,
    );
  });

  test('bundled html folds query collapses unindented nesting', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-htmlfold-');
    addTearDown(() async => sandbox.delete(recursive: true));
    final mainFile = File(p.join(sandbox.path, 'main.html'));
    // Every tag at column 0: no indent folds exist, so only the
    // bundled HTML folds.scm element captures can fold.
    await mainFile.writeAsString(
      '<html>\n'
      '<body>\n'
      '<div>\n'
      '<p>hi</p>\n'
      '</div>\n'
      '</body>\n'
      '</html>\n',
    );
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    final buffer = await workspace.open(files.single);
    buffer.controller.setCursor(0, 0);

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    await _waitFor(
      () => buffer.controller.model.folds.ranges.any(
        (r) => r.startLine == 0 && r.endLine == 6,
      ),
      tester: tester,
      description: 'html element syntax fold',
    );
    tester.pump();
    expect(tester.view, contains('hi'));

    tester.sendKey('z');
    tester.sendKey('c');
    await _waitFor(
      () => tester.view.contains('▸'),
      tester: tester,
      description: 'html collapsed by syntax fold',
    );
    expect(
      Layout.stripAnsi(tester.view).split('\n').any(
        (line) => line.contains('hi'),
      ),
      isFalse,
    );
  });

  test('bundled markdown folds query collapses lists', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-mdfold-');
    addTearDown(() async => sandbox.delete(recursive: true));
    final mainFile = File(p.join(sandbox.path, 'main.md'));
    // Flush-left list items: no indent folds exist, so only the
    // bundled markdown folds.scm list capture can fold.
    await mainFile.writeAsString(
      '# Title\n'
      '\n'
      '- item one\n'
      '- item two\n'
      '\n'
      '```dart\n'
      'code\n'
      'more\n'
      '```\n',
    );
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    final buffer = await workspace.open(files.single);
    buffer.controller.setCursor(2, 0);

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    await _waitFor(
      () => buffer.controller.model.folds.ranges.any(
        (r) => r.startLine == 2 && r.endLine == 3,
      ),
      tester: tester,
      description: 'markdown list syntax fold',
    );
    tester.pump();
    expect(tester.view, contains('item two'));

    tester.sendKey('z');
    tester.sendKey('c');
    await _waitFor(
      () => tester.view.contains('▸'),
      tester: tester,
      description: 'markdown list collapsed by syntax fold',
    );
    // The editor copy is folded away; the markdown preview pane
    // (right side) still renders the item exactly once.
    final stripped = Layout.stripAnsi(tester.view);
    expect(stripped.split('item two').length - 1, 1);
  });

  test('call hierarchy palette lists callees and jumps', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-hier-');
    addTearDown(() async => sandbox.delete(recursive: true));
    final mainFile = File(p.join(sandbox.path, 'main.dart'));
    await mainFile.writeAsString(
      'void helper() {}\nclass Foo {}\nvoid main() { helper(); }\n',
    );
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final language = _CompletionLanguageService()
      ..scriptedCallHierarchy = [
        EditorCallHierarchyItem(
          name: 'main',
          location: EditorLanguageLocation(
            path: mainFile.path,
            line: 2,
            character: 5,
          ),
          children: [
            EditorCallHierarchyItem(
              name: 'helper',
              location: EditorLanguageLocation(
                path: mainFile.path,
                line: 0,
                character: 5,
              ),
            ),
          ],
        ),
      ];
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
      languageService: language,
    );
    final buffer = await workspace.open(files.single);
    buffer.controller.setCursor(2, 16);

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    tester.sendMsg(
      const runtime.KeyMsg(Key(KeyType.runes, runes: [0x70], ctrl: true)),
    );
    tester.typeText('Call Hierarchy: Outgoing');
    await Future<void>.delayed(const Duration(milliseconds: 10));
    tester.pump();
    tester.sendSpecialKey(KeyType.enter);
    await _waitFor(
      () => tester.view.contains('Callees'),
      tester: tester,
      description: 'call hierarchy results',
    );
    expect(language.lastCallHierarchyDirection, EditorCallHierarchyDirection.outgoing);
    expect(tester.view, contains('helper'));

    // Down selects the callee; Enter jumps to its declaration.
    await Future<void>.delayed(const Duration(milliseconds: 10));
    tester.pump();
    tester.sendSpecialKey(KeyType.down);
    tester.sendSpecialKey(KeyType.enter);
    await _waitFor(
      () => buffer.controller.line == 0 && buffer.controller.column == 5,
      tester: tester,
      description: 'jump to callee',
    );
    expect(buffer.controller.line, 0);
    expect(buffer.controller.column, 5);
  });

  test('Ctrl+. shows code actions and Enter applies the edit', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-actions-');
    addTearDown(() async => sandbox.delete(recursive: true));
    final mainFile = File(p.join(sandbox.path, 'main.dart'));
    await mainFile.writeAsString('void main() {}\n');
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final language = _CompletionLanguageService()
      ..scriptedCodeActions = [
        EditorLanguageCodeAction(
          title: 'Add helper',
          edit: EditorLanguageWorkspaceEdit(
            editsByPath: {
              mainFile.path: const [
                EditorLanguageTextEdit(
                  startLine: 0,
                  startCharacter: 0,
                  endLine: 0,
                  endCharacter: 0,
                  newText: '// fixed\n',
                ),
              ],
            },
          ),
        ),
      ];
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
      languageService: language,
    );
    final buffer = await workspace.open(files.single);

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    tester.sendMsg(
      const runtime.KeyMsg(Key(KeyType.runes, runes: [0x2e], ctrl: true)),
    );
    await Future<void>.delayed(const Duration(milliseconds: 10));
    tester.pump();

    expect(tester.view, contains('CODE ACTIONS'));
    expect(tester.view, contains('Add helper'));

    tester.sendSpecialKey(KeyType.enter);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    tester.pump();

    expect(buffer.controller.text, startsWith('// fixed\n'));
    expect(tester.view, contains('Applied code action'));
  });

  test('gr lists references and Enter jumps to the selection', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-refs-');
    addTearDown(() async => sandbox.delete(recursive: true));
    final mainFile = File(p.join(sandbox.path, 'main.dart'));
    await mainFile.writeAsString(
      'void helper() {}\nvoid main() { helper(); }\n',
    );
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final language = _CompletionLanguageService()
      ..scriptedReferences = [
        EditorLanguageLocation(path: mainFile.path, line: 0, character: 5),
        EditorLanguageLocation(path: mainFile.path, line: 1, character: 14),
      ];
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
      languageService: language,
    );
    final buffer = await workspace.open(files.single);
    buffer.controller.setCursor(1, 16);

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    tester.sendKey('g');
    tester.sendKey('r');
    await Future<void>.delayed(const Duration(milliseconds: 10));
    tester.pump();

    expect(tester.view, contains('REFERENCES'));
    expect(tester.view, contains('main.dart:1:6'));

    tester.sendSpecialKey(KeyType.down);
    tester.sendSpecialKey(KeyType.enter);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    tester.pump();

    expect(buffer.controller.line, 1);
    expect(buffer.controller.column, 14);
  });

  test('Shift+Alt+F formats the document through the service', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-fmt-');
    addTearDown(() async => sandbox.delete(recursive: true));
    final mainFile = File(p.join(sandbox.path, 'main.dart'));
    await mainFile.writeAsString('void main() {}\n');
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final language = _CompletionLanguageService()
      ..scriptedFormattingEdits = const [
        EditorLanguageTextEdit(
          startLine: 0,
          startCharacter: 0,
          endLine: 0,
          endCharacter: 0,
          newText: '// formatted\n',
        ),
      ];
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
      languageService: language,
    );
    final buffer = await workspace.open(files.single);

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    tester.sendMsg(
      const runtime.KeyMsg(
        Key(KeyType.runes, runes: [0x66], shift: true, alt: true),
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 10));
    tester.pump();

    expect(buffer.controller.text, startsWith('// formatted\n'));
    expect(tester.view, contains('Formatted document'));
  });

  test('F2 prompts for a rename and applies the returned edit', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-rename-');
    addTearDown(() async => sandbox.delete(recursive: true));
    final mainFile = File(p.join(sandbox.path, 'main.dart'));
    await mainFile.writeAsString('void helper() {}\n');
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final language = _CompletionLanguageService()
      ..scriptedRenameEdit = EditorLanguageWorkspaceEdit(
        editsByPath: {
          mainFile.path: const [
            EditorLanguageTextEdit(
              startLine: 0,
              startCharacter: 5,
              endLine: 0,
              endCharacter: 11,
              newText: 'assist',
            ),
          ],
        },
      );
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
      languageService: language,
    );
    final buffer = await workspace.open(files.single);
    buffer.controller.setCursor(0, 7);

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    tester.sendMsg(const runtime.KeyMsg(Key(KeyType.f2)));
    await Future<void>.delayed(const Duration(milliseconds: 10));
    tester.pump();
    expect(tester.view, contains('RENAME SYMBOL'));

    tester.sendSpecialKey(KeyType.enter);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    tester.pump();

    expect(language.lastRenameName, 'helper');
    expect(buffer.controller.text, 'void assist() {}\n');
    expect(tester.view, contains('Renamed symbol'));
  });

  test('Ctrl+Shift+O lists document symbols and jumps on Enter', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-symbols-');
    addTearDown(() async => sandbox.delete(recursive: true));
    final mainFile = File(p.join(sandbox.path, 'main.dart'));
    await mainFile.writeAsString('void helper() {}\nvoid main() {}\n');
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final language = _CompletionLanguageService()
      ..scriptedSymbols = [
        EditorDocumentSymbol(
          name: 'helper',
          kind: 'function',
          location: EditorLanguageLocation(
            path: mainFile.path,
            line: 0,
            character: 5,
          ),
        ),
        EditorDocumentSymbol(
          name: 'main',
          kind: 'function',
          location: EditorLanguageLocation(
            path: mainFile.path,
            line: 1,
            character: 5,
          ),
        ),
      ];
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
      languageService: language,
    );
    final buffer = await workspace.open(files.single);

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    tester.sendMsg(
      const runtime.KeyMsg(
        Key(KeyType.runes, runes: [0x6f], ctrl: true, shift: true),
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 10));
    tester.pump();

    expect(tester.view, contains('DOCUMENT SYMBOLS'));
    expect(tester.view, contains('main.dart:1:6'));

    tester.sendSpecialKey(KeyType.down);
    tester.sendSpecialKey(KeyType.enter);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    tester.pump();

    expect(buffer.controller.line, 1);
    expect(buffer.controller.column, 5);
  });

  test('typing ( in insert mode shows signature help, Esc dismisses', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-sig-');
    addTearDown(() async => sandbox.delete(recursive: true));
    final mainFile = File(p.join(sandbox.path, 'main.dart'));
    await mainFile.writeAsString(
      'int helper(int count) => count;\nvoid main() { helper }',
    );
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final language = _CompletionLanguageService()
      ..scriptedSignatureHelp = EditorLanguageSignatureHelp(
        signatures: [
          EditorLanguageSignature(
            label: 'helper(int count, String name)',
            documentation: List.generate(
              12,
              (i) => 'doc line $i with enough words to wrap the popup',
            ).join('\n'),
            parameters: [
              EditorLanguageParameter(label: 'int count'),
              EditorLanguageParameter(label: 'String name'),
            ],
            activeParameter: 1,
          ),
        ],
      );
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
      languageService: language,
    );
    final buffer = await workspace.open(files.single);
    // Cursor right after `helper` on line 2 (column 20).
    buffer.controller.setCursor(1, 20);

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    tester.sendKey('i');
    tester.typeText('(');
    await Future<void>.delayed(const Duration(milliseconds: 10));
    tester.pump();

    expect(language.signatureRequests, 1);
    expect(tester.view, contains('SIGNATURE'));
    expect(tester.view, contains('String name'));

    // Long documentation is windowed; Down scrolls it.
    for (var i = 0; i < 10; i++) {
      tester.sendSpecialKey(KeyType.down);
    }
    tester.pump();
    expect(tester.view, contains('doc line 11'));

    tester.sendSpecialKey(KeyType.escape);
    tester.pump();
    expect(tester.view, isNot(contains('SIGNATURE')));
    // Still in insert mode: typing inserts text.
    tester.typeText('x');
    expect(buffer.controller.text, contains('helper(x'));

    // Reopening and deleting the call character dismisses stale
    // help instead of showing the old call's documentation.
    tester.typeText('(');
    await Future<void>.delayed(const Duration(milliseconds: 10));
    tester.pump();
    expect(tester.view, contains('SIGNATURE'));
    tester.sendSpecialKey(KeyType.backspace);
    tester.pump();
    expect(tester.view, isNot(contains('SIGNATURE')));
  });

  test('typing an identifier character requests completions', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-ac-');
    addTearDown(() async => sandbox.delete(recursive: true));
    await File(
      p.join(sandbox.path, 'main.dart'),
    ).writeAsString('void main() {}\n');
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
      languageService: _CompletionLanguageService(),
    );
    final buffer = await workspace.open(files.single);
    buffer.controller.setCursor(0, 4);

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    tester.sendKey('i');
    tester.typeText('u');
    await Future<void>.delayed(const Duration(milliseconds: 10));
    tester.pump();

    expect(tester.view, contains('uniqueCompletion'));
  });

  test('/ search selects matches and n cycles them', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-find-');
    addTearDown(() async => sandbox.delete(recursive: true));
    await File(p.join(sandbox.path, 'main.dart')).writeAsString(
      'void helper() {}\nvoid main() { helper(); helper(); }\n',
    );
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    final buffer = await workspace.open(files.single);
    buffer.controller.setCursor(0, 0);

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    tester.sendKey('/');
    await Future<void>.delayed(const Duration(milliseconds: 10));
    tester.pump();
    tester.typeText('helper');
    tester.sendSpecialKey(KeyType.enter);
    tester.pump();

    expect(buffer.controller.selectedText, 'helper');
    expect(buffer.controller.line, 0);
    expect(tester.view, contains('3 matches'));

    tester.sendKey('n');
    tester.pump();
    expect(buffer.controller.selectedText, 'helper');
    expect(buffer.controller.line, 1);
  });

  test('yy then p duplicates the line, yw yanks a word', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-yank-');
    addTearDown(() async => sandbox.delete(recursive: true));
    await File(
      p.join(sandbox.path, 'main.dart'),
    ).writeAsString('one two\nthree\n');
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    final buffer = await workspace.open(files.single);
    buffer.controller.setCursor(0, 0);

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    tester.sendKey('y');
    tester.sendKey('y');
    expect(buffer.modal.registerText, 'one two');
    expect(buffer.modal.registerLinewise, isTrue);

    tester.sendKey('j');
    tester.sendKey('p');
    expect(buffer.controller.text, 'one two\nthree\none two\n');

    // Yank word: reset cursor to start, yw captures 'one'.
    buffer.controller.setCursor(0, 0);
    tester.pump();
    tester.sendKey('y');
    tester.sendKey('w');
    expect(buffer.modal.registerText, 'one');
    expect(buffer.modal.registerLinewise, isFalse);

    // Charwise put after cursor inserts the word inline.
    buffer.controller.setCursor(1, 0);
    tester.sendKey('p');
    expect(buffer.controller.text, contains('tonehree'));
  });

  test('completion popup window follows the selection', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-acwin-');
    addTearDown(() async => sandbox.delete(recursive: true));
    await File(
      p.join(sandbox.path, 'main.dart'),
    ).writeAsString('void main() {}\n');
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final language = _CompletionLanguageService()
      ..scriptedCompletions = [
        for (var i = 0; i < 20; i++)
          EditorCompletionItem(
            label: 'choice${i.toString().padLeft(2, '0')}',
            insertText: 'choice${i.toString().padLeft(2, '0')}',
          ),
      ];
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
      languageService: language,
    );
    final buffer = await workspace.open(files.single);
    buffer.controller.setCursor(0, 4);

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    tester.sendKey('i');
    tester.typeText('c');
    await Future<void>.delayed(const Duration(milliseconds: 10));
    tester.pump();
    expect(tester.view, contains('choice00'));

    for (var i = 0; i < 12; i++) {
      tester.sendSpecialKey(KeyType.down);
    }
    tester.pump();

    // Selection (index 12) is inside the window; the first items
    // scrolled out, and the list is rendered exactly once (no
    // duplicate internal popup at the bottom of the editor).
    expect(tester.view, contains('choice12'));
    expect(tester.view, isNot(contains('choice00')));
    expect('choice12'.allMatches(tester.view), hasLength(1));
  });

  test('quit dialog can discard all changes without saving', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-quit-');
    addTearDown(() async => sandbox.delete(recursive: true));
    final file = File(p.join(sandbox.path, 'main.dart'));
    await file.writeAsString('void main() {}\n');
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    final buffer = await workspace.open(files.single);
    buffer.controller.insertText('// unsaved\n');
    final terminals = <_FakePseudoTerminal>[];

    final tester = WidgetTester(screenWidth: 100, screenHeight: 24);
    addTearDown(tester.dispose);
    await tester.pumpWidget(
      Navigator(
        home: EditorScreen(
          workspace: workspace,
          terminalStarter: (_) {
            final terminal = _FakePseudoTerminal();
            terminals.add(terminal);
            return terminal;
          },
        ),
      ),
    );
    tester.sendMsg(
      const runtime.KeyMsg(Key(KeyType.runes, runes: [0x60], ctrl: true)),
    );
    tester.sendMsg(
      const runtime.KeyMsg(Key(KeyType.runes, runes: [0x60], ctrl: true)),
    );

    tester.sendMsg(
      const runtime.KeyMsg(Key(KeyType.runes, runes: [0x71], ctrl: true)),
    );
    expect(tester.view, contains('Save changes before quitting?'));
    expect(tester.view, contains('Discard all and quit'));

    // Down selects Discard, Enter confirms.
    tester.sendSpecialKey(KeyType.down);
    tester.sendSpecialKey(KeyType.enter);
    await _waitFor(
      () => terminals.isNotEmpty && terminals.every((t) => t.killed),
      tester: tester,
      description: 'terminals to be terminated after discard-quit',
    );

    // The unsaved insertion never reached disk.
    expect(await file.readAsString(), 'void main() {}\n');
  });

  test(
    'palette opened after editing an inactive buffer lists current items',
    () async {
      final sandbox = await Directory.systemTemp.createTemp('editor-palette-');
      addTearDown(() async => sandbox.delete(recursive: true));
      await File(
        p.join(sandbox.path, 'a.dart'),
      ).writeAsString('void a() {}\n');
      await File(
        p.join(sandbox.path, 'b.dart'),
      ).writeAsString('void b() {}\n');
      const repository = EditorFileRepository();
      final files = await repository.discover(sandbox.path);
      final workspace = EditorWorkspace(
        root: sandbox.path,
        files: files,
        repository: repository,
      );
      addTearDown(workspace.dispose);
      final a = await workspace.open(
        files.firstWhere((f) => f.name == 'a.dart'),
      );
      await workspace.open(files.firstWhere((f) => f.name == 'b.dart'));

      // Edit the inactive buffer while the palette stays closed:
      // its marker must not appear anywhere yet.
      a.controller.text = '// gamma-marker\nvoid a() {}\n';

      final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
      addTearDown(tester.dispose);
      await tester.pumpWidget(EditorScreen(workspace: workspace));
      expect(tester.view, isNot(contains('gamma-marker')));

      // Items are built when the palette opens, so the dirty-buffer
      // entry for a.dart is filtered by its current description.
      tester.sendMsg(
        const runtime.KeyMsg(Key(KeyType.runes, runes: [0x70], ctrl: true)),
      );
      expect(tester.view, contains('COMMAND PALETTE'));
      tester.typeText('modified');
      tester.sendSpecialKey(KeyType.enter);
      await Future<void>.delayed(Duration.zero);
      tester.pump();
      expect(tester.view, isNot(contains('COMMAND PALETTE')));
      expect(tester.view, contains('gamma-marker'));
    },
  );

  test('palette New File creates and opens the file', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-new-');
    addTearDown(() async => sandbox.delete(recursive: true));
    await File(
      p.join(sandbox.path, 'main.dart'),
    ).writeAsString('void main() {}\n');
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    tester.sendMsg(
      const runtime.KeyMsg(Key(KeyType.runes, runes: [0x70], ctrl: true)),
    );
    tester.typeText('New File');
    tester.sendSpecialKey(KeyType.enter);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    tester.pump();
    expect(tester.view, contains('NEW FILE'));

    // Focus lands after the palette trap teardown retry; type
    // until the prompt field shows the name (bounded poll).
    for (var attempt = 0; attempt < 30; attempt++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      tester.pump();
      if (attempt == 0) tester.typeText('created.dart');
      if (tester.view.contains('created.dart')) break;
      if (attempt == 10) tester.typeText('created.dart');
    }
    expect(tester.view, contains('created.dart'));
    tester.sendSpecialKey(KeyType.enter);
    // File creation is async: poll until the buffer is activated
    // instead of asserting after a fixed 10ms (which raced FS latency).
    for (var attempt = 0; attempt < 30; attempt++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      tester.pump();
      if (workspace.activeBuffer?.file.name == 'created.dart') break;
    }

    expect(workspace.activeBuffer?.file.name, 'created.dart');
    expect(
      await File(p.join(sandbox.path, 'created.dart')).exists(),
      isTrue,
    );
    expect(tester.view, contains('created.dart'));
  });

  test('palette Rename File renames on disk and keeps the buffer', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-ren-');
    addTearDown(() async => sandbox.delete(recursive: true));
    final mainFile = File(p.join(sandbox.path, 'main.dart'));
    await mainFile.writeAsString('void main() {}\n');
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    final buffer = await workspace.open(files.single);

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    tester.sendMsg(
      const runtime.KeyMsg(Key(KeyType.runes, runes: [0x70], ctrl: true)),
    );
    tester.typeText('Rename File');
    tester.sendSpecialKey(KeyType.enter);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    tester.pump();
    expect(tester.view, contains('RENAME FILE'));

    for (var i = 0; i < 'main.dart'.length; i++) {
      tester.sendSpecialKey(KeyType.backspace);
    }
    tester.typeText('renamed.dart');
    tester.sendSpecialKey(KeyType.enter);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    tester.pump();

    expect(buffer.file.name, 'renamed.dart');
    expect(await mainFile.exists(), isFalse);
    expect(
      await File(p.join(sandbox.path, 'renamed.dart')).exists(),
      isTrue,
    );
    expect(tester.view, contains('Renamed to renamed.dart'));
  });

  test('palette Delete File removes the file after confirmation', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-del-');
    addTearDown(() async => sandbox.delete(recursive: true));
    final mainFile = File(p.join(sandbox.path, 'main.dart'));
    await mainFile.writeAsString('void main() {}\n');
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    await workspace.open(files.single);

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(
      Navigator(home: EditorScreen(workspace: workspace)),
    );

    tester.sendMsg(
      const runtime.KeyMsg(Key(KeyType.runes, runes: [0x70], ctrl: true)),
    );
    tester.typeText('Delete File');
    tester.sendSpecialKey(KeyType.enter);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    tester.pump();
    expect(tester.view, contains('DELETE FILE'));

    tester.sendSpecialKey(KeyType.enter);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    tester.pump();

    expect(await mainFile.exists(), isFalse);
    expect(workspace.openBuffers, isEmpty);
    expect(tester.view, contains('No open buffer'));
  });

  test('inline diagnostic detail scrolls with its line', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-diag-');
    addTearDown(() async => sandbox.delete(recursive: true));
    await File(
      p.join(sandbox.path, 'main.dart'),
    ).writeAsString(
      '// TODO: implement\n${List.generate(40, (i) => '// filler $i').join('\n')}\n',
    );
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    final buffer = await workspace.open(files.single);
    buffer.controller.setCursor(0, 0);

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    final todo = tester.locateText('TODO');
    expect(todo, isNotNull);
    tester.tapAt(todo!.x + 1, todo.y);
    await Future<void>.delayed(Duration.zero);
    tester.pump();
    expect(tester.locateText('Tracked TODO item.'), isNotNull);

    final filler = tester.locateText('filler 1');
    expect(filler, isNotNull);
    tester.sendMsg(
      runtime.MouseMsg(
        action: runtime.MouseAction.wheel,
        button: runtime.MouseButton.wheelDown,
        x: filler!.x,
        y: filler.y,
      ),
    );
    tester.pump();

    // The detail is a virtual line under its diagnostic: scrolling
    // down 3 lines moves it off the top with its line instead of
    // leaving it floating over the new content.
    expect(tester.view, isNot(contains('Tracked TODO item.')));

    tester.sendMsg(
      runtime.MouseMsg(
        action: runtime.MouseAction.wheel,
        button: runtime.MouseButton.wheelUp,
        x: filler.x,
        y: filler.y,
      ),
    );
    tester.pump();

    // Scrolling back up brings the detail back with its line.
    expect(tester.locateText('Tracked TODO item.'), isNotNull);
  });

  test('ex commands write, edit and quit-close buffers', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-ex-');
    addTearDown(() async => sandbox.delete(recursive: true));
    final mainFile = File(p.join(sandbox.path, 'main.dart'));
    await mainFile.writeAsString('void main() {}\n');
    await File(
      p.join(sandbox.path, 'other.dart'),
    ).writeAsString('void other() {}\n');
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    final buffer = await workspace.open(
      files.firstWhere((f) => f.name == 'main.dart'),
    );

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    Future<void> runEx(String command) async {
      tester.sendKey(':');
      // Ex focus is requested on the next cycle (like other prompts).
      await Future<void>.delayed(const Duration(milliseconds: 50));
      tester.pump();
      tester.typeText(command);
      tester.sendSpecialKey(KeyType.enter);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      tester.pump();
    }

    // Dirty the buffer, then `:w` writes it to disk.
    tester.sendKey('i');
    tester.typeText('x');
    tester.sendSpecialKey(KeyType.escape);
    expect(buffer.isDirty, isTrue);
    await runEx('w');
    expect(await mainFile.readAsString(), buffer.controller.text);
    expect(buffer.controller.text, contains('x'));
    expect(buffer.isDirty, isFalse);
    expect(tester.view, contains('Saved main.dart'));

    // `:e other.dart` opens the second file.
    await runEx('e other.dart');
    expect(workspace.activeBuffer?.file.name, 'other.dart');
    expect(workspace.openBuffers.length, 2);

    // `:q` with buffers remaining closes the active one only.
    await runEx('q');
    for (var attempt = 0; attempt < 30; attempt++) {
      if (workspace.openBuffers.length == 1) break;
      await Future<void>.delayed(const Duration(milliseconds: 100));
      tester.pump();
    }
    expect(workspace.openBuffers.length, 1);
    expect(workspace.activeBuffer?.file.name, 'main.dart');

    // Unknown commands surface in the activity line, not a crash.
    await runEx('frobnicate');
    expect(tester.view, contains('Unknown command: frobnicate'));
  });

  test('vim text objects operate on words quotes and brackets', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-tobj-');
    addTearDown(() async => sandbox.delete(recursive: true));
    const original =
        'hello brave world\nsay "hi there" now\nfn(x(1) + 2)\n';
    await File(p.join(sandbox.path, 'main.dart')).writeAsString(original);
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    final buffer = await workspace.open(files.single);

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    void reset(int line, int column) {
      tester.sendSpecialKey(KeyType.escape);
      buffer.controller.text = original;
      buffer.controller.setCursor(line, column);
      tester.pump();
    }

    void keys(String sequence) {
      for (final key in sequence.split('')) {
        tester.sendKey(key);
      }
      tester.pump();
    }

    // diw deletes the word under the cursor only.
    reset(0, 7);
    keys('diw');
    expect(buffer.controller.text, contains('hello  world'));
    expect(buffer.controller.text, isNot(contains('brave')));

    // daw also takes the trailing space.
    reset(0, 7);
    keys('daw');
    expect(buffer.controller.text, contains('hello world\n'));

    // yiw yanks the word into the register.
    reset(0, 7);
    keys('yiw');
    expect(buffer.modal.registerText, 'brave');
    expect(buffer.controller.text, original);

    // Visual viw + d deletes the selected word.
    reset(0, 7);
    keys('viwd');
    expect(buffer.controller.text, contains('hello  world'));

    // ci" changes inside the quotes and lands in insert mode.
    reset(1, 5);
    keys('ci"');
    expect(buffer.controller.text, contains('say "" now'));
    tester.typeText('bye');
    expect(buffer.controller.text, contains('say "bye" now'));

    // 2di( deletes inside the outer parentheses.
    reset(2, 5);
    keys('2di(');
    expect(buffer.controller.text, contains('fn()\n'));
  });

  test('split panes focus independently and collapse with only/close', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-split-');
    addTearDown(() async => sandbox.delete(recursive: true));
    await File(
      p.join(sandbox.path, 'main.dart'),
    ).writeAsString('void main() {}\n');
    await File(
      p.join(sandbox.path, 'other.dart'),
    ).writeAsString('void other() {}\n');
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    await workspace.open(files.firstWhere((f) => f.name == 'main.dart'));

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    Future<void> runEx(String command) async {
      tester.sendSpecialKey(KeyType.escape);
      tester.sendKey(':');
      // Ex focus is requested on the next cycle (with retries
      // after pane switches); give it time to land.
      await Future<void>.delayed(const Duration(milliseconds: 150));
      tester.pump();
      tester.typeText(command);
      tester.sendSpecialKey(KeyType.enter);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      tester.pump();
    }

    // :vsplit shows both buffers side by side.
    await runEx('vsplit other.dart');
    expect(tester.locateText('void main() {}'), isNotNull);
    expect(tester.locateText('void other() {}'), isNotNull);
    expect(workspace.activeBuffer?.file.name, 'other.dart');

    // Typing lands in the focused (new) pane's buffer.
    tester.sendKey('i');
    tester.typeText('x');
    tester.sendSpecialKey(KeyType.escape);
    final mainBuffer = workspace.openBuffers.firstWhere(
      (b) => b.file.name == 'main.dart',
    );
    final otherBuffer = workspace.openBuffers.firstWhere(
      (b) => b.file.name == 'other.dart',
    );
    expect(otherBuffer.controller.text, endsWith('x'));
    expect(mainBuffer.controller.text, 'void main() {}\n');

    // :only collapses to the focused pane.
    await runEx('only');
    expect(tester.locateText('void other'), isNotNull);
    expect(tester.locateText('void main() {}'), isNull);

    // :split duplicates the pane; :close removes it again.
    await runEx('split');
    expect(tester.view, contains('Split down'));
    await runEx('close');
    expect(tester.view, contains('Closed pane'));

    // Keyboard input still reaches the surviving pane.
    tester.sendKey('i');
    tester.typeText('y');
    expect(otherBuffer.controller.text, contains('y'));
  });

  test(
    'git panel lists working-tree status and stages all changes',
    () async {
      final sandbox = await Directory.systemTemp.createTemp('editor-git-');
      Future<void> git(List<String> args) async {
        final result = await Process.run('git', ['-C', sandbox.path, ...args]);
        expect(result.exitCode, 0, reason: 'git $args: ${result.stderr}');
      }

      addTearDown(() async => sandbox.delete(recursive: true));
      final mainFile = File(p.join(sandbox.path, 'main.dart'));
      await mainFile.writeAsString('void main() {}\n');
      await git(['init', '-b', 'main']);
      await git(['config', 'user.email', 'test@example.com']);
      await git(['config', 'user.name', 'Test']);
      await git(['add', 'main.dart']);
      await git(['commit', '-m', 'init']);
      // Unstaged modification + untracked file.
      await mainFile.writeAsString('void main() { changed(); }\n');
      await File(
        p.join(sandbox.path, 'untracked.txt'),
      ).writeAsString('notes\n');

      const repository = EditorFileRepository();
      final files = await repository.discover(sandbox.path);
      final workspace = EditorWorkspace(
        root: sandbox.path,
        files: files,
        repository: repository,
      );
      await workspace.open(files.firstWhere((f) => f.name == 'main.dart'));

      final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
      addTearDown(tester.dispose);
      await tester.pumpWidget(EditorScreen(workspace: workspace));

      // Show the Git panel from the palette.
      tester.sendMsg(
        const runtime.KeyMsg(Key(KeyType.runes, runes: [0x70], ctrl: true)),
      );
      tester.typeText('Show Git Panel');
      tester.sendSpecialKey(KeyType.enter);
      // The git subprocess is async; poll until its status lands.
      for (var attempt = 0; attempt < 30; attempt++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        tester.pump();
        if (tester.locateText('untracked.txt') != null) break;
      }
      expect(tester.locateText('⎇'), isNotNull);
      expect(tester.locateText('untracked.txt'), isNotNull);
      expect(tester.locateText('1 modified'), isNotNull);
      expect(tester.locateText('1 untracked'), isNotNull);
      // Explorer rows carry the git status icon while dirty.
      expect(tester.locateText('M main.dart'), isNotNull);

      // Tapping an entry row opens its file.
      final untracked = tester.locateText('untracked.txt');
      tester.tapAt(untracked!.x + 1, untracked.y);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      tester.pump();
      expect(workspace.activeBuffer?.file.name, 'untracked.txt');

      // Stage All flips both entries to staged.
      expect(tester.locateText('Stage All'), isNotNull);
      final stageAll = tester.locateText('Stage All');
      expect(stageAll, isNotNull);
      tester.tapAt(stageAll!.x + 1, stageAll.y);
      for (var attempt = 0; attempt < 30; attempt++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        tester.pump();
        if (tester.view.contains('Staged all changes')) break;
      }
      expect(tester.view, contains('Staged all changes'));

      final staged = await Process.run('git', [
        '-C',
        sandbox.path,
        'status',
        '--porcelain',
      ]);
      expect(staged.stdout as String, contains('M  main.dart'));
      expect(staged.stdout as String, contains('A  untracked.txt'));

      // Commit the staged changes through the palette prompt.
      tester.sendMsg(
        const runtime.KeyMsg(Key(KeyType.runes, runes: [0x70], ctrl: true)),
      );
      tester.typeText('Git: Commit Staged');
      tester.sendSpecialKey(KeyType.enter);
      await Future<void>.delayed(const Duration(milliseconds: 250));
      tester.pump();
      tester.typeText('initial work');
      tester.sendSpecialKey(KeyType.enter);
      for (var attempt = 0; attempt < 30; attempt++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        tester.pump();
        if (tester.view.contains('Committed: initial work')) break;
      }
      expect(tester.view, contains('Committed: initial work'));

      final log = await Process.run('git', [
        '-C',
        sandbox.path,
        'log',
        '-1',
        '--pretty=%s',
      ]);
      expect(log.stdout as String, contains('initial work'));
      final clean = await Process.run('git', [
        '-C',
        sandbox.path,
        'status',
        '--porcelain',
      ]);
      expect(clean.stdout as String, isEmpty);
    },
    skip: _gitAvailable() ? false : 'git not available',
  );

  test('settings dialog toggles persist to workspace settings file', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-settings-');
    addTearDown(() async => sandbox.delete(recursive: true));
    await File(
      p.join(sandbox.path, 'main.dart'),
    ).writeAsString('void main() {}\n');
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    await workspace.open(files.single);

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    tester.sendMsg(
      const runtime.KeyMsg(Key(KeyType.runes, runes: [0x70], ctrl: true)),
    );
    tester.typeText('Open Settings');
    tester.sendSpecialKey(KeyType.enter);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    tester.pump();
    expect(tester.view, contains('SETTINGS'));
    expect(tester.view, contains('Line numbers: on'));
    expect(tester.view, contains('Soft wrap: off'));

    // Down to Soft wrap, Enter toggles it on and persists.
    tester.sendSpecialKey(KeyType.down);
    tester.sendSpecialKey(KeyType.enter);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    tester.pump();
    expect(tester.view, contains('Soft wrap: on'));
    expect(tester.view, contains('Soft wrap on'));

    // Down to Theme, Enter cycles to the next theme.
    tester.sendSpecialKey(KeyType.down);
    tester.sendSpecialKey(KeyType.enter);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    tester.pump();
    expect(tester.view, isNot(contains('Theme: ayu')));

    tester.sendSpecialKey(KeyType.escape);
    tester.pump();

    final settingsFile = File(
      p.join(sandbox.path, '.artisanal', 'settings.json'),
    );
    expect(await settingsFile.exists(), isTrue);
    final persisted = await settingsFile.readAsString();
    expect(persisted, contains('"softWrap": true'));
    expect(persisted, contains('"theme":'));

    // `:set nonumber` persists too.
    tester.sendKey(':');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    tester.pump();
    tester.typeText('set nonumber');
    tester.sendSpecialKey(KeyType.enter);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    tester.pump();
    expect(await settingsFile.readAsString(), contains('"showLineNumbers": false'));
  });

  test('ex ranges delete lines and substitute', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-ranges-');
    addTearDown(() async => sandbox.delete(recursive: true));
    await File(p.join(sandbox.path, 'main.dart')).writeAsString(
      'alpha\nbeta foo\ngamma foo foo\nfoo\n',
    );
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    final buffer = await workspace.open(files.single);

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    Future<void> runEx(String command) async {
      tester.sendKey(':');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      tester.pump();
      tester.typeText(command);
      tester.sendSpecialKey(KeyType.enter);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      tester.pump();
    }

    // %s without /g replaces the first match per line.
    await runEx('%s/foo/bar/');
    expect(
      buffer.controller.text,
      'alpha\nbeta bar\ngamma bar foo\nbar\n',
    );
    expect(tester.view, contains('3 substitution(s) on 3 line(s)'));

    // :2,3d deletes the inclusive line range.
    await runEx('2,3d');
    expect(buffer.controller.text, 'alpha\nbar\n');

    // :s with /g replaces every match on the current line.
    buffer.controller.text = 'foo mid foo\n';
    buffer.controller.setCursor(0, 0);
    await runEx('s/foo/bar/g');
    expect(buffer.controller.text, 'bar mid bar\n');
  });

  test('palette Run Current File writes dart run to the terminal', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-run-');
    addTearDown(() async => sandbox.delete(recursive: true));
    await File(
      p.join(sandbox.path, 'main.dart'),
    ).writeAsString('void main() {}\n');
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    await workspace.open(files.single);

    final terminals = <_FakePseudoTerminal>[];
    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(
      EditorScreen(
        workspace: workspace,
        terminalStarter: (root) {
          final terminal = _FakePseudoTerminal();
          terminals.add(terminal);
          return terminal;
        },
      ),
    );

    tester.sendMsg(
      const runtime.KeyMsg(Key(KeyType.runes, runes: [0x70], ctrl: true)),
    );
    tester.typeText('Run Current File');
    tester.sendSpecialKey(KeyType.enter);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    tester.pump();

    expect(terminals, hasLength(1));
    expect(terminals.single.input.join(), contains("dart run 'main.dart'\n"));
    expect(tester.view, contains('Running main.dart'));
  });

  test('inactive terminal does not paint over other panel tabs', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-termclip-');
    addTearDown(() async => sandbox.delete(recursive: true));
    await File(
      p.join(sandbox.path, 'main.dart'),
    ).writeAsString('void main() {}\n');
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    await workspace.open(files.single);

    final terminals = <_FakePseudoTerminal>[];
    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(
      EditorScreen(
        workspace: workspace,
        terminalStarter: (root) {
          final terminal = _FakePseudoTerminal();
          terminals.add(terminal);
          return terminal;
        },
      ),
    );

    tester.sendMsg(
      const runtime.KeyMsg(Key(KeyType.runes, runes: [0x70], ctrl: true)),
    );
    tester.typeText('Run Current File');
    tester.sendSpecialKey(KeyType.enter);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    tester.pump();
    expect(terminals, hasLength(1));

    terminals.single.emit('TERMINALMARKER output\n');
    await _waitFor(
      () => tester.view.contains('TERMINALMARKER'),
      tester: tester,
      description: 'terminal output visible',
    );

    // Switching to Problems must hide the terminal's paint even
    // though it stays mounted underneath.
    tester.tap(tester.find.textLocation('Problems'));
    tester.pump();
    expect(tester.view, isNot(contains('TERMINALMARKER')));

    // Switching back reveals the same mounted terminal.
    tester.tap(tester.find.textLocation('Terminal'));
    tester.pump();
    expect(tester.view, contains('TERMINALMARKER'));
  });

  test('ctrl+w window chords split close and focus panes', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-ctrlw-');
    addTearDown(() async => sandbox.delete(recursive: true));
    await File(
      p.join(sandbox.path, 'main.dart'),
    ).writeAsString('void main() {}\n');
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    await workspace.open(files.single);

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    void ctrlW(String command) {
      tester.sendMsg(
        const runtime.KeyMsg(Key(KeyType.runes, runes: [0x77], ctrl: true)),
      );
      tester.sendKey(command);
      tester.pump();
    }

    ctrlW('v');
    expect(tester.view, contains('Split right'));
    ctrlW('c');
    expect(tester.view, contains('Closed pane'));
    ctrlW('s');
    expect(tester.view, contains('Split down'));
    ctrlW('o');
    expect(tester.view, contains('Only pane'));

    // Unknown window commands are consumed without side effects.
    ctrlW('z');
    expect(tester.view, contains('Unknown window command'));

    // Resize chords move the split separator.
    int separatorRow() {
      final lines = Layout.stripAnsi(tester.view).split('\n');
      for (var i = 0; i < lines.length; i++) {
        if (lines[i].trim() == '━') return i;
      }
      return -1;
    }

    ctrlW('s');
    final before = separatorRow();
    expect(before, greaterThan(0));
    // Focus is in the new (second, lower) pane, so '+' grows it
    // upward: the separator moves up one row.
    ctrlW('+');
    expect(separatorRow(), before - 1);
    ctrlW('-');
    expect(separatorRow(), before);
    ctrlW('=');
    expect(tester.view, contains('Panes equalized'));
  });

  test(
    'debugger stops at a breakpoint and shows variables',
    () async {
      final sandbox = await Directory.systemTemp.createTemp('editor-debug-');
      addTearDown(() async => sandbox.delete(recursive: true));
      await File(p.join(sandbox.path, 'main.dart')).writeAsString(
        'void main() {\n  var x = 41;\n  var y = x + 1;\n  print(y);\n}\n',
      );
      const repository = EditorFileRepository();
      final files = await repository.discover(sandbox.path);
      final workspace = EditorWorkspace(
        root: sandbox.path,
        files: files,
        repository: repository,
      );
      final buffer = await workspace.open(files.single);
      // Breakpoint on the print line (1-based line 4).
      buffer.controller.setCursor(3, 0);

      final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
      addTearDown(tester.dispose);
      await tester.pumpWidget(EditorScreen(workspace: workspace));

      Future<void> palette(String label) async {
        tester.sendMsg(
          const runtime.KeyMsg(Key(KeyType.runes, runes: [0x70], ctrl: true)),
        );
        tester.typeText(label);
        tester.sendSpecialKey(KeyType.enter);
        await Future<void>.delayed(const Duration(milliseconds: 10));
        tester.pump();
      }

      Future<bool> waitForText(String text, {int attempts = 120}) async {
        for (var i = 0; i < attempts; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 250));
          tester.pump();
          if (tester.view.contains(text)) return true;
        }
        return false;
      }

      await palette('Toggle Breakpoint');
      expect(tester.view, contains('Breakpoint at main.dart:4'));

      await palette('Start Debugging');
      expect(
        await waitForText('x = 41'),
        isTrue,
        reason: 'debugger should stop at the breakpoint with x in scope',
      );
      expect(buffer.controller.line, 3);
      expect(tester.view, contains('CALL STACK'));

      // Add a watch expression; it evaluates at the stop.
      await palette('Add Watch Expression');
      await Future<void>.delayed(const Duration(milliseconds: 250));
      tester.pump();
      tester.typeText('x + 1');
      tester.sendSpecialKey(KeyType.enter);
      expect(
        await waitForText('x + 1 = 42', attempts: 40),
        isTrue,
        reason: 'watch should evaluate in the stopped frame',
      );

      // F5 (palette Start Debugging again) continues to completion.
      await palette('Start Debugging');
      expect(
        await waitForText('Exited with code 0', attempts: 60),
        isTrue,
        reason: 'debuggee output/exit should appear after continue',
      );
    },
    skip: _dartDebugAdapterAvailable() ? false : 'dart debug_adapter unavailable',
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test('sentence and paragraph text objects', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-blocks-');
    addTearDown(() async => sandbox.delete(recursive: true));
    const original =
        'First sentence here. Second one follows!\n'
        '\n'
        'New paragraph line.\n'
        'More of para.\n';
    await File(p.join(sandbox.path, 'main.dart')).writeAsString(original);
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    final buffer = await workspace.open(files.single);

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    void reset(int line, int column) {
      tester.sendSpecialKey(KeyType.escape);
      buffer.controller.text = original;
      buffer.controller.setCursor(line, column);
      tester.pump();
    }

    void keys(String sequence) {
      for (final key in sequence.split('')) {
        tester.sendKey(key);
      }
      tester.pump();
    }

    // dis deletes just the sentence under the cursor.
    reset(0, 25);
    keys('dis');
    expect(buffer.controller.text, contains('First sentence here. '));
    expect(buffer.controller.text, isNot(contains('Second one')));

    // das also takes the following space.
    reset(0, 3);
    keys('das');
    expect(
      buffer.controller.text,
      startsWith('Second one follows!'),
    );

    // dip deletes the whole paragraph (first block).
    reset(0, 3);
    keys('dip');
    expect(buffer.controller.text, isNot(contains('First sentence')));
    expect(buffer.controller.text, contains('New paragraph line.'));

    // dap on the second paragraph also takes its preceding blank
    // separator (no following blank exists).
    reset(2, 3);
    keys('dap');
    expect(buffer.controller.text, isNot(contains('New paragraph')));
    expect(buffer.controller.text, contains('Second one follows!'));
  });

  test('gutter tap toggles a breakpoint', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-gutter-');
    addTearDown(() async => sandbox.delete(recursive: true));
    await File(p.join(sandbox.path, 'main.dart')).writeAsString(
      'void main() {\nvar x = aaa;\nvar y = x;\nprint(y);\n}\n',
    );
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    await workspace.open(files.single);

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    // The gutter digit for line 4, located within the editor rows
    // (the random temp-dir suffix in the title bar may also
    // contain a '4'). Poll-tap until the toggle lands.
    ({int x, int y})? gutterFour() {
      final lines = Layout.stripAnsi(tester.view).split('\n');
      for (var y = 2; y < lines.length; y++) {
        if (lines[y].contains('print(y);')) {
          return (x: lines[y].indexOf('4'), y: y);
        }
      }
      return null;
    }

    for (var attempt = 0; attempt < 30; attempt++) {
      final four = gutterFour();
      if (four != null) tester.tapAt(four.x, four.y);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      tester.pump();
      if (tester.view.contains('Breakpoint at main.dart:4')) break;
    }
    expect(tester.view, contains('Breakpoint at main.dart:4'));
    expect(tester.view, contains('●'));

    // Tapping again removes it (poll-tap, layout-sensitive).
    for (var attempt = 0; attempt < 30; attempt++) {
      final four = gutterFour();
      if (four != null) tester.tapAt(four.x, four.y);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      tester.pump();
      if (tester.view.contains('Removed breakpoint at main.dart:4')) break;
    }
    expect(tester.view, contains('Removed breakpoint at main.dart:4'));
  });

  test(
    'git panel shows a diff for a modified file',
    () async {
      final sandbox = await Directory.systemTemp.createTemp('editor-gdview-');
      addTearDown(() async => sandbox.delete(recursive: true));
      final mainFile = File(p.join(sandbox.path, 'main.dart'));
      await mainFile.writeAsString('void main() {}\nline two\n');
      Future<void> git(List<String> args) async {
        final result = await Process.run('git', ['-C', sandbox.path, ...args]);
        expect(result.exitCode, 0, reason: 'git $args: ${result.stderr}');
      }

      await git(['init', '-b', 'main']);
      await git(['config', 'user.email', 'test@example.com']);
      await git(['config', 'user.name', 'Test']);
      await git(['add', 'main.dart']);
      await git(['commit', '-m', 'init']);
      await mainFile.writeAsString('void main() {}\nline changed\n');

      const repository = EditorFileRepository();
      final files = await repository.discover(sandbox.path);
      final workspace = EditorWorkspace(
        root: sandbox.path,
        files: files,
        repository: repository,
      );
      await workspace.open(files.single);

      final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
      addTearDown(tester.dispose);
      await tester.pumpWidget(EditorScreen(workspace: workspace));

      tester.sendMsg(
        const runtime.KeyMsg(Key(KeyType.runes, runes: [0x70], ctrl: true)),
      );
      tester.typeText('Show Git Panel');
      tester.sendSpecialKey(KeyType.enter);
      for (var attempt = 0; attempt < 30; attempt++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        tester.pump();
        if (tester.locateText('main.dart') != null &&
            tester.locateText('diff') != null) {
          break;
        }
      }

      // Grow the bottom panel so the whole diff fits.
      final divider = tester.locateText('━')!;
      tester.drag(divider.x, divider.y, divider.x, divider.y - 8);
      tester.pump();
      final diffButton = tester.locateText('diff');
      expect(diffButton, isNotNull);
      tester.tapAt(diffButton!.x + 1, diffButton.y);
      for (var attempt = 0; attempt < 30; attempt++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        tester.pump();
        if (tester.locateText('line changed') != null) break;
      }
      expect(tester.locateText('line changed'), isNotNull);
      expect(tester.locateText('line two'), isNotNull);
      expect(tester.view, contains('back to status'));

      final back = tester.locateText('back to status');
      tester.tapAt(back!.x + 1, back.y);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      tester.pump();
      expect(tester.view, isNot(contains('back to status')));
      expect(tester.locateText('diff'), isNotNull);
    },
    skip: _gitAvailable() ? false : 'git not available',
  );

  test('tag text objects delete inner and outer content', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-tags-');
    addTearDown(() async => sandbox.delete(recursive: true));
    const original = '<div><span>hello</span> tail</div>\n';
    await File(p.join(sandbox.path, 'main.html')).writeAsString(original);
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    final buffer = await workspace.open(files.single);

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    void keys(String sequence) {
      for (final key in sequence.split('')) {
        tester.sendKey(key);
      }
      tester.pump();
    }

    // Cursor inside <span>hello</span>: dit removes only 'hello'.
    buffer.controller.setCursor(0, 13);
    keys('dit');
    expect(buffer.controller.text, '<div><span></span> tail</div>\n');

    // dat removes the whole span element.
    buffer.controller.text = original;
    buffer.controller.setCursor(0, 13);
    keys('dat');
    expect(buffer.controller.text, '<div> tail</div>\n');

    // 2dit from inside span removes the div's inner content.
    buffer.controller.text = original;
    buffer.controller.setCursor(0, 13);
    keys('2dit');
    expect(buffer.controller.text, '<div></div>\n');
  });

  test(
    'debugger expands nested variables',
    () async {
      final sandbox = await Directory.systemTemp.createTemp('editor-dbgvar-');
      addTearDown(() async => sandbox.delete(recursive: true));
      await File(p.join(sandbox.path, 'main.dart')).writeAsString(
        'void main() {\n  var xs = [41, 42];\n  var y = xs.length;\n  print(y);\n}\n',
      );
      const repository = EditorFileRepository();
      final files = await repository.discover(sandbox.path);
      final workspace = EditorWorkspace(
        root: sandbox.path,
        files: files,
        repository: repository,
      );
      final buffer = await workspace.open(files.single);
      buffer.controller.setCursor(3, 0);

      final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
      addTearDown(tester.dispose);
      await tester.pumpWidget(EditorScreen(workspace: workspace));

      Future<void> palette(String label) async {
        tester.sendMsg(
          const runtime.KeyMsg(Key(KeyType.runes, runes: [0x70], ctrl: true)),
        );
        tester.typeText(label);
        tester.sendSpecialKey(KeyType.enter);
        await Future<void>.delayed(const Duration(milliseconds: 10));
        tester.pump();
      }

      Future<bool> waitForText(String text, {int attempts = 120}) async {
        for (var i = 0; i < attempts; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 250));
          tester.pump();
          if (tester.view.contains(text)) return true;
        }
        return false;
      }

      await palette('Toggle Breakpoint');
      await palette('Start Debugging');
      expect(await waitForText('▸ xs'), isTrue);

      // Find the xs row within the debug panel (bottom rows).
      final panelLines = Layout.stripAnsi(tester.view).split('\n');
      var xsY = -1;
      var xsX = -1;
      for (var y = 20; y < panelLines.length; y++) {
        final index = panelLines[y].indexOf('xs =');
        if (index >= 0) {
          xsY = y;
          xsX = index;
          break;
        }
      }
      expect(xsY, greaterThanOrEqualTo(0));
      tester.tapAt(xsX + 1, xsY);
      expect(
        await waitForText('▾ xs', attempts: 40),
        isTrue,
        reason: 'tapping the list variable should expand it',
      );
      expect(tester.view, contains('[0]'));

      await palette('Stop Debugging');
      expect(
        await waitForText('Debug session stopped', attempts: 40),
        isTrue,
      );
    },
    skip: _dartDebugAdapterAvailable() ? false : 'dart debug_adapter unavailable',
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test(
    'conditional breakpoint converts a plain breakpoint and gates stopping',
    () async {
      final sandbox = await Directory.systemTemp.createTemp('editor-dbgcond-');
      addTearDown(() async => sandbox.delete(recursive: true));
      await File(p.join(sandbox.path, 'main.dart')).writeAsString(
        'void main() {\n  var x = 41;\n  var y = x + 1;\n  print(y);\n}\n',
      );
      const repository = EditorFileRepository();
      final files = await repository.discover(sandbox.path);
      final workspace = EditorWorkspace(
        root: sandbox.path,
        files: files,
        repository: repository,
      );
      final buffer = await workspace.open(files.single);
      buffer.controller.setCursor(3, 0);

      final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
      addTearDown(tester.dispose);
      await tester.pumpWidget(EditorScreen(workspace: workspace));

      Future<void> palette(String label) async {
        tester.sendMsg(
          const runtime.KeyMsg(Key(KeyType.runes, runes: [0x70], ctrl: true)),
        );
        tester.typeText(label);
        tester.sendSpecialKey(KeyType.enter);
        await Future<void>.delayed(const Duration(milliseconds: 10));
        tester.pump();
      }

      Future<bool> waitForText(String text, {int attempts = 120}) async {
        for (var i = 0; i < attempts; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 250));
          tester.pump();
          if (tester.view.contains(text)) return true;
        }
        return false;
      }

      // Plain breakpoint first, then convert it to conditional.
      await palette('Toggle Breakpoint');
      expect(tester.view, contains('Breakpoint at main.dart:4'));
      await palette('Toggle Conditional Breakpoint');
      await Future<void>.delayed(const Duration(milliseconds: 250));
      tester.pump();
      tester.typeText('x > 100');
      tester.sendSpecialKey(KeyType.enter);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      tester.pump();
      expect(tester.view, contains('Conditional breakpoint at main.dart:4'));

      // Condition is false (x == 41): the program runs to completion
      // without stopping (no VARIABLES section ever appears).
      await palette('Start Debugging');
      expect(
        await waitForText('Exited with code 0', attempts: 80),
        isTrue,
      );
      expect(tester.view, isNot(contains('VARIABLES')));
    },
    skip: _dartDebugAdapterAvailable() ? false : 'dart debug_adapter unavailable',
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test('ex wa saves all buffers and saveas repoints the buffer', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-wa-');
    addTearDown(() async => sandbox.delete(recursive: true));
    final aFile = File(p.join(sandbox.path, 'a.dart'));
    final bFile = File(p.join(sandbox.path, 'b.dart'));
    await aFile.writeAsString('a\n');
    await bFile.writeAsString('b\n');
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    final a = await workspace.open(files.firstWhere((f) => f.name == 'a.dart'));
    final b = await workspace.open(files.firstWhere((f) => f.name == 'b.dart'));

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    Future<void> runEx(String command) async {
      tester.sendKey(':');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      tester.pump();
      tester.typeText(command);
      tester.sendSpecialKey(KeyType.enter);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      tester.pump();
    }

    a.controller.text = 'a changed\n';
    b.controller.text = 'b changed\n';
    expect(a.isDirty, isTrue);
    expect(b.isDirty, isTrue);

    await runEx('wa');
    expect(tester.view, contains('Saved all buffers'));
    expect(await aFile.readAsString(), 'a changed\n');
    expect(await bFile.readAsString(), 'b changed\n');
    expect(a.isDirty, isFalse);
    expect(b.isDirty, isFalse);

    // saveas: active buffer (b) is written to a new path; the
    // original b.dart keeps its last-saved contents.
    b.controller.text = 'b version two\n';
    await runEx('saveas copy.dart');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    tester.pump();
    expect(b.file.name, 'copy.dart');
    expect(
      await File(p.join(sandbox.path, 'copy.dart')).readAsString(),
      'b version two\n',
    );
    expect(await bFile.readAsString(), 'b changed\n');
    expect(tester.view, contains('Saved as copy.dart'));
  });

  test(
    'hover evaluates the identifier at the cursor while stopped',
    () async {
      final sandbox = await Directory.systemTemp.createTemp('editor-hovdbg-');
      addTearDown(() async => sandbox.delete(recursive: true));
      await File(p.join(sandbox.path, 'main.dart')).writeAsString(
        'void main() {\n  var x = 41;\n  var y = x + 1;\n  print(y);\n}\n',
      );
      const repository = EditorFileRepository();
      final files = await repository.discover(sandbox.path);
      final workspace = EditorWorkspace(
        root: sandbox.path,
        files: files,
        repository: repository,
      );
      final buffer = await workspace.open(files.single);
      buffer.controller.setCursor(3, 0);

      final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
      addTearDown(tester.dispose);
      await tester.pumpWidget(EditorScreen(workspace: workspace));

      Future<void> palette(String label) async {
        tester.sendMsg(
          const runtime.KeyMsg(Key(KeyType.runes, runes: [0x70], ctrl: true)),
        );
        tester.typeText(label);
        tester.sendSpecialKey(KeyType.enter);
        await Future<void>.delayed(const Duration(milliseconds: 10));
        tester.pump();
      }

      Future<bool> waitForText(String text, {int attempts = 120}) async {
        for (var i = 0; i < attempts; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 250));
          tester.pump();
          if (tester.view.contains(text)) return true;
        }
        return false;
      }

      await palette('Toggle Breakpoint');
      await palette('Start Debugging');
      expect(await waitForText('x = 41'), isTrue);

      // Cursor onto `y` in print(y); K evaluates it in the frame.
      buffer.controller.setCursor(3, 8);
      tester.pump();
      tester.sendKey('K');
      expect(
        await waitForText('y = 42', attempts: 40),
        isTrue,
        reason: 'hover while stopped should evaluate the identifier',
      );

      await palette('Stop Debugging');
      expect(
        await waitForText('Debug session stopped', attempts: 40),
        isTrue,
      );
    },
    skip: _dartDebugAdapterAvailable() ? false : 'dart debug_adapter unavailable',
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test('inlay hints render inline and clear when disabled', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-inlay-');
    addTearDown(() async => sandbox.delete(recursive: true));
    await File(
      p.join(sandbox.path, 'main.dart'),
    ).writeAsString('void main() {}\n');
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final language = _CompletionLanguageService()
      ..scriptedInlayHints = const [
        EditorInlayHint(line: 0, character: 5, text: ': Int'),
      ];
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
      languageService: language,
    );
    await workspace.open(files.single);

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    for (var i = 0; i < 40; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      tester.pump();
      if (tester.view.contains(': Int')) break;
    }
    expect(Layout.stripAnsi(tester.view), contains('void : Intmain() {}'));

    // :set noinlayhints clears the layer.
    tester.sendKey(':');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    tester.pump();
    tester.typeText('set noinlayhints');
    tester.sendSpecialKey(KeyType.enter);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    tester.pump();
    expect(tester.view, contains('Inlay hints off'));
    expect(tester.view, isNot(contains(': Int')));
  });

  test('document highlight appears after cursor idle', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-hlight-');
    addTearDown(() async => sandbox.delete(recursive: true));
    final mainFile = File(p.join(sandbox.path, 'main.dart'));
    await mainFile.writeAsString(
      'void helper() {}\nvoid main() { helper(); }\n',
    );
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final language = _CompletionLanguageService()
      ..scriptedReferences = [
        EditorLanguageLocation(path: mainFile.path, line: 0, character: 5),
        EditorLanguageLocation(path: mainFile.path, line: 1, character: 15),
      ];
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
      languageService: language,
    );
    final buffer = await workspace.open(files.single);
    buffer.controller.setCursor(0, 6);

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    // A cursor motion schedules the idle highlight.
    tester.sendKey('l');
    for (var i = 0; i < 40; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      tester.pump();
      if (buffer.controller.decorationsForLayer('references').isNotEmpty) {
        break;
      }
    }
    final ranges = buffer.controller.decorationsForLayer('references');
    expect(ranges, hasLength(2));
    expect(ranges.first.startOffset, 5);
    expect(ranges.first.endOffset, 11);
  });

  test('code actions use the current selection range', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-selact-');
    addTearDown(() async => sandbox.delete(recursive: true));
    await File(
      p.join(sandbox.path, 'main.dart'),
    ).writeAsString('void main() { helper(); }\n');
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final language = _CompletionLanguageService()
      ..scriptedCodeActions = const [
        EditorLanguageCodeAction(title: 'Extract method'),
      ];
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
      languageService: language,
    );
    final buffer = await workspace.open(files.single);
    buffer.controller.setSelection(
      baseLine: 0,
      baseColumn: 14,
      extentLine: 0,
      extentColumn: 20,
    );

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    tester.sendMsg(
      const runtime.KeyMsg(Key(KeyType.runes, runes: [0x2e], ctrl: true)),
    );
    await Future<void>.delayed(const Duration(milliseconds: 10));
    tester.pump();

    final request = language.lastCodeActionRequest;
    expect(request, isNotNull);
    expect(request!.start.line, 0);
    expect(request.start.character, 14);
    expect(request.end.character, 20);
    expect(tester.view, contains('Extract method'));
  });

  test('mouse hover requests LSP hover at the pointer position', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-mhover-');
    addTearDown(() async => sandbox.delete(recursive: true));
    await File(p.join(sandbox.path, 'main.dart')).writeAsString(
      'void main() { helper(); }\n',
    );
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final language = _CompletionLanguageService();
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
      languageService: language,
    );
    await workspace.open(files.single);

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    final helper = tester.locateText('helper');
    expect(helper, isNotNull);
    tester.mouseMove(helper!.x + 2, helper.y);
    for (var i = 0; i < 40; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      tester.pump();
      if (tester.view.contains('documentation')) break;
    }
    expect(tester.view, contains('documentation'));
    // 'helper' starts at grapheme column 14; +2 cells => offset 16.
    expect(language.lastHoverOffset, 16);
  });

  test('surround adds deletes and replaces pairs', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-surr-');
    addTearDown(() async => sandbox.delete(recursive: true));
    await File(
      p.join(sandbox.path, 'main.dart'),
    ).writeAsString("call(helper) 'quoted'\n");
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    final buffer = await workspace.open(files.single);

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    void keys(String sequence) {
      for (final key in sequence.split('')) {
        tester.sendKey(key);
      }
      tester.pump();
    }

    // ys" surrounds the word at the cursor.
    buffer.controller.setCursor(0, 6);
    keys('ys"');
    expect(buffer.controller.text, contains('call("helper")'));

    // ds( removes the surrounding parens.
    keys('ds(');
    expect(buffer.controller.text, contains('call(helper)'));
    expect(buffer.controller.text, isNot(contains('"helper"')));

    // cs"' changes the single quotes to double quotes.
    buffer.controller.setCursor(0, 17);
    keys('cs\'"');
    expect(buffer.controller.text, contains('"quoted"'));

    // Visual ms) surrounds the selection.
    buffer.controller.text = 'alpha beta\n';
    buffer.controller.setCursor(0, 0);
    keys('vw');
    keys('ms)');
    expect(buffer.controller.text, '(alpha) beta\n');
  });

  test('marks and jumplist navigate back to previous locations', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-marks-');
    addTearDown(() async => sandbox.delete(recursive: true));
    await File(p.join(sandbox.path, 'main.dart')).writeAsString(
      'one\ntwo\nthree\nfour\nfive\n',
    );
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    final buffer = await workspace.open(files.single);

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    void keys(String sequence) {
      for (final key in sequence.split('')) {
        tester.sendKey(key);
      }
      tester.pump();
    }

    Future<void> waitForLine(int line) async {
      for (var i = 0; i < 30; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        tester.pump();
        if (buffer.controller.line == line) return;
      }
    }

    // Set mark a on line 1, move away, jump back with 'a.
    buffer.controller.setCursor(0, 1);
    keys('ma');
    buffer.controller.setCursor(3, 2);
    keys("'a");
    await waitForLine(0);
    expect(buffer.controller.line, 0);
    expect(buffer.controller.column, 1);

    // Set mark b on line 5, jump back to line 1, then 'b to line 5
    // (pushing line 1 into the jumplist).
    buffer.controller.setCursor(4, 0);
    keys('mb');
    buffer.controller.setCursor(0, 0);
    keys("'b");
    await waitForLine(4);
    expect(buffer.controller.line, 4);

    // Ctrl+O returns to the location before the 'b jump (line 4);
    // Alt+I goes forward again (line 1).
    tester.sendMsg(
      const runtime.KeyMsg(Key(KeyType.runes, runes: [0x6f], ctrl: true)),
    );
    await waitForLine(3);
    expect(buffer.controller.line, 3);
    tester.sendMsg(
      const runtime.KeyMsg(Key(KeyType.runes, runes: [0x69], alt: true)),
    );
    await waitForLine(0);
    expect(buffer.controller.line, 0);
  });

  test('ex sort and shell filter transform lines', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-sort-');
    addTearDown(() async => sandbox.delete(recursive: true));
    await File(
      p.join(sandbox.path, 'main.dart'),
    ).writeAsString('banana\napple\ncherry\n');
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    final buffer = await workspace.open(files.single);

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    Future<void> runEx(String command) async {
      tester.sendKey(':');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      tester.pump();
      tester.typeText(command);
      tester.sendSpecialKey(KeyType.enter);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      tester.pump();
    }

    await runEx('%sort');
    expect(buffer.controller.text, 'apple\nbanana\ncherry\n');

    await runEx('%!sort -r');
    for (var i = 0; i < 40; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      tester.pump();
      if (buffer.controller.text == 'cherry\nbanana\napple\n') break;
    }
    expect(buffer.controller.text, 'cherry\nbanana\napple\n');
    expect(tester.view, contains('Shell filter applied'));
  });

  test('right click requests code actions at the position', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-rclk-');
    addTearDown(() async => sandbox.delete(recursive: true));
    await File(
      p.join(sandbox.path, 'main.dart'),
    ).writeAsString('void main() { helper(); }\n');
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final language = _CompletionLanguageService()
      ..scriptedCodeActions = const [
        EditorLanguageCodeAction(title: 'Extract method'),
      ];
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
      languageService: language,
    );
    await workspace.open(files.single);

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    final helper = tester.locateText('helper');
    expect(helper, isNotNull);
    tester.mouseDown(
      helper!.x + 2,
      helper.y,
      button: runtime.MouseButton.right,
    );
    await Future<void>.delayed(const Duration(milliseconds: 50));
    tester.pump();

    expect(tester.view, contains('Extract method'));
    expect(language.lastCodeActionRequest?.start.character, 16);
  });

  test('mouse hover works in an inactive split pane', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-inhov-');
    addTearDown(() async => sandbox.delete(recursive: true));
    await File(
      p.join(sandbox.path, 'main.dart'),
    ).writeAsString('void main() { helper(); }\n');
    await File(
      p.join(sandbox.path, 'other.dart'),
    ).writeAsString('void other() {}\n');
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final language = _CompletionLanguageService();
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
      languageService: language,
    );
    await workspace.open(files.firstWhere((f) => f.name == 'main.dart'));

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    // Split right to other.dart; focus moves to the new pane.
    tester.sendKey(':');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    tester.pump();
    tester.typeText('vsplit other.dart');
    tester.sendSpecialKey(KeyType.enter);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    tester.pump();
    expect(workspace.activeBuffer?.file.name, 'other.dart');

    // Hover 'helper' in the (now inactive) main pane.
    final helper = tester.locateText('helper');
    expect(helper, isNotNull);
    tester.mouseMove(helper!.x + 2, helper.y);
    for (var i = 0; i < 40; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      tester.pump();
      if (tester.view.contains('documentation')) break;
    }
    expect(tester.view, contains('documentation'));
    expect(language.lastHoverOffset, 16);
  });

  test('multiple selections edit together and manipulate', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-multi-');
    addTearDown(() async => sandbox.delete(recursive: true));
    await File(p.join(sandbox.path, 'main.dart')).writeAsString(
      'foo bar foo\nbaz foo qux\n',
    );
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    final buffer = await workspace.open(files.single);

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    void keys(String sequence) {
      for (final key in sequence.split('')) {
        tester.sendKey(key);
      }
      tester.pump();
    }

    // Ctrl+D selects the word at the cursor plus the next
    // occurrence; a second Ctrl+D adds the last one.
    buffer.controller.setCursor(0, 1);
    tester.sendMsg(
      const runtime.KeyMsg(Key(KeyType.runes, runes: [0x64], ctrl: true)),
    );
    tester.pump();
    expect(buffer.controller.model.selections.ranges, hasLength(2));
    tester.sendMsg(
      const runtime.KeyMsg(Key(KeyType.runes, runes: [0x64], ctrl: true)),
    );
    tester.pump();
    expect(buffer.controller.model.selections.ranges, hasLength(3));

    // Typing replaces every selected occurrence at once.
    keys('i');
    tester.typeText('XX');
    tester.sendSpecialKey(KeyType.escape);
    expect(
      buffer.controller.text,
      'XX bar XX\nbaz XX qux\n',
    );

    // Visual C adds a cursor below; typing edits both lines.
    buffer.controller.text = 'foo bar\nfoo baz\n';
    buffer.controller.setCursor(0, 1);
    keys('viw');
    keys('C');
    expect(buffer.controller.model.selections.ranges, hasLength(2));
    keys('c');
    tester.typeText('ZZ');
    tester.sendSpecialKey(KeyType.escape);
    expect(buffer.controller.text, 'ZZ bar\nZZ baz\n');

    // Visual s selects regex matches in the whole-line selection,
    // then d deletes them all.
    buffer.controller.text = 'one two one\nthree one\n';
    buffer.controller.setCursor(0, 0);
    keys('V');
    keys('j');
    keys('s');
    await Future<void>.delayed(const Duration(milliseconds: 250));
    tester.pump();
    tester.typeText('one');
    tester.sendSpecialKey(KeyType.enter);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    tester.pump();
    expect(buffer.controller.model.selections.ranges, hasLength(3));
    keys('d');
    expect(buffer.controller.text, ' two \nthree \n');
  });

  test('alt+h/l structural navigation selects syntax nodes', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-tsnav-');
    addTearDown(() async => sandbox.delete(recursive: true));
    await File(p.join(sandbox.path, 'main.dart')).writeAsString(
      'void main() {\n  var x = 1 + 2;\n}\n',
    );
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    final buffer = await workspace.open(files.single);
    buffer.controller.setCursor(1, 10);

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    Future<void> altKey(int rune) async {
      tester.sendMsg(
        runtime.KeyMsg(Key(KeyType.runes, runes: [rune], alt: true)),
      );
      for (var i = 0; i < 40; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        tester.pump();
        if (buffer.controller.selectedText.isNotEmpty) return;
      }
    }

    await altKey(0x68); // alt+h expand -> literal 1
    expect(buffer.controller.selectedText, '1');

    buffer.controller.setSelection(
      baseLine: 1,
      baseColumn: 10,
      extentLine: 1,
      extentColumn: 11,
    );
    await altKey(0x68); // expand again -> 1 + 2
    for (var i = 0; i < 40; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      tester.pump();
      if (buffer.controller.selectedText == '1 + 2') break;
    }
    expect(buffer.controller.selectedText, '1 + 2');

    await altKey(0x6c); // alt+l shrink -> back to 1
    for (var i = 0; i < 40; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      tester.pump();
      if (buffer.controller.selectedText == '1') break;
    }
    expect(buffer.controller.selectedText, '1');
  });

  test('palette pickers list buffers jumps and marks with preview', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-pick-');
    addTearDown(() async => sandbox.delete(recursive: true));
    await File(
      p.join(sandbox.path, 'main.dart'),
    ).writeAsString('one\ntwo\nthree\nfour\nfive\n');
    await File(
      p.join(sandbox.path, 'other.dart'),
    ).writeAsString('void other() {}\n');
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    final buffer = await workspace.open(
      files.firstWhere((f) => f.name == 'main.dart'),
    );
    final other = await workspace.open(
      files.firstWhere((f) => f.name == 'other.dart'),
    );
    workspace.activate(buffer);

    final tester = WidgetTester(screenWidth: 130, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    void keys(String sequence) {
      for (final key in sequence.split('')) {
        tester.sendKey(key);
      }
      tester.pump();
    }

    Future<void> palette(String query) async {
      tester.sendMsg(
        const runtime.KeyMsg(Key(KeyType.runes, runes: [0x70], ctrl: true)),
      );
      tester.typeText(query);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      tester.pump();
    }

    // Create jumplist entries + a mark via mark jumps.
    buffer.controller.setCursor(0, 0);
    keys('ma');
    buffer.controller.setCursor(4, 0);
    keys('mb');
    buffer.controller.setCursor(0, 0);
    keys("'b");
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      tester.pump();
      if (buffer.controller.line == 4) break;
    }
    expect(buffer.controller.line, 4);

    // Jump back to line 1 by mark: pushes the line-5 origin into
    // the jumplist (entries are jump origins).
    keys("'a");
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      tester.pump();
      if (buffer.controller.line == 0) break;
    }
    expect(buffer.controller.line, 0);

    // Buffers group lists both open buffers.
    await palette('buffer');
    expect(tester.view, contains('Buffers'));
    expect(tester.view, contains('other.dart'));
    tester.sendSpecialKey(KeyType.escape);
    tester.pump();

    // Jump List group: filter to the line-5 entry and jump to it.
    await palette('main.dart:5');
    expect(tester.view, contains('Jump List'));
    tester.sendSpecialKey(KeyType.enter);
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      tester.pump();
      if (buffer.controller.line == 4) break;
    }
    expect(buffer.controller.line, 4);

    // Marks group: filter by mark name, go to mark a (line 1).
    await palette("'a");
    expect(tester.view, contains('Marks'));
    tester.sendSpecialKey(KeyType.enter);
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      tester.pump();
      if (buffer.controller.line == 0) break;
    }
    expect(buffer.controller.line, 0);
    expect(other.file.name, 'other.dart');
  });

  test('macros record and replay keystrokes', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-macro-');
    addTearDown(() async => sandbox.delete(recursive: true));
    await File(
      p.join(sandbox.path, 'main.dart'),
    ).writeAsString('one\ntwo\nthree\n');
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    final buffer = await workspace.open(files.single);

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    void keys(String sequence) {
      for (final key in sequence.split('')) {
        tester.sendKey(key);
      }
      tester.pump();
    }

    // Record @a: move down, insert X at line start, escape.
    buffer.controller.setCursor(0, 0);
    keys('qa');
    keys('j');
    keys('i');
    tester.typeText('X');
    tester.sendSpecialKey(KeyType.escape);
    keys('q');
    expect(buffer.controller.text, 'one\nXtwo\nthree\n');

    // Replay @a from line 1: down to line 3, insert X there.
    keys('Qa');
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      tester.pump();
      if (buffer.controller.text == 'one\nXtwo\ntXhree\n') break;
    }
    expect(buffer.controller.text, 'one\nXtwo\ntXhree\n');
  });

  test('bracket motions jump between functions and paragraphs', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-motions-');
    addTearDown(() async => sandbox.delete(recursive: true));
    await File(p.join(sandbox.path, 'main.dart')).writeAsString(
      'void first() {}\n\nvoid second() {\n  var x = 1;\n}\n\nvoid third() {}\n',
    );
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    final buffer = await workspace.open(files.single);

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    void keys(String sequence) {
      for (final key in sequence.split('')) {
        tester.sendKey(key);
      }
      tester.pump();
    }

    Future<void> waitForLine(int line) async {
      for (var i = 0; i < 40; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        tester.pump();
        if (buffer.controller.line == line) return;
      }
    }

    buffer.controller.setCursor(0, 0);
    keys(']m');
    await waitForLine(2);
    expect(buffer.controller.line, 2);

    keys(']m');
    await waitForLine(6);
    expect(buffer.controller.line, 6);

    keys('[m');
    await waitForLine(2);
    expect(buffer.controller.line, 2);

    // Paragraph motions land on blank lines.
    buffer.controller.setCursor(0, 0);
    keys(']p');
    await waitForLine(1);
    expect(buffer.controller.line, 1);
    keys(']p');
    await waitForLine(5);
    expect(buffer.controller.line, 5);
  });

  test(
    'debugger switches stack frames and toggles exception breakpoints',
    () async {
      final sandbox = await Directory.systemTemp.createTemp('editor-dbgfrm-');
      addTearDown(() async => sandbox.delete(recursive: true));
      await File(p.join(sandbox.path, 'main.dart')).writeAsString(
        'void helper(int n) {\n  var b = 2;\n  print(n + b);\n}\n'
        'void main() {\n  var a = 1;\n  helper(a);\n}\n',
      );
      const repository = EditorFileRepository();
      final files = await repository.discover(sandbox.path);
      final workspace = EditorWorkspace(
        root: sandbox.path,
        files: files,
        repository: repository,
      );
      final buffer = await workspace.open(files.single);
      buffer.controller.setCursor(2, 0);

      final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
      addTearDown(tester.dispose);
      await tester.pumpWidget(EditorScreen(workspace: workspace));

      Future<void> palette(String label) async {
        tester.sendMsg(
          const runtime.KeyMsg(Key(KeyType.runes, runes: [0x70], ctrl: true)),
        );
        tester.typeText(label);
        tester.sendSpecialKey(KeyType.enter);
        await Future<void>.delayed(const Duration(milliseconds: 10));
        tester.pump();
      }

      Future<bool> waitForText(String text, {int attempts = 120}) async {
        for (var i = 0; i < attempts; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 250));
          tester.pump();
          if (tester.view.contains(text)) return true;
        }
        return false;
      }

      await palette('Toggle Breakpoint');
      await palette('Start Debugging');
      expect(await waitForText('b = 2'), isTrue);
      expect(await waitForText('n = 1'), isTrue);

      // Switch to the caller frame: variables become main's locals.
      final mainFrame = tester.locateText('main  main.dart');
      expect(mainFrame, isNotNull);
      tester.tapAt(mainFrame!.x + 1, mainFrame.y);
      await Future<void>.delayed(const Duration(milliseconds: 600));
      tester.pump();
      expect(
        await waitForText('a = 1', attempts: 40),
        isTrue,
        reason: 'switching frames should show the caller locals',
      );

      // Exception breakpoints toggle reaches the adapter.
      await palette('Toggle Exception Breakpoints');
      expect(
        await waitForText('Exception breakpoints on', attempts: 40),
        isTrue,
      );

      await palette('Stop Debugging');
      expect(
        await waitForText('Debug session stopped', attempts: 40),
        isTrue,
      );
    },
    skip: _dartDebugAdapterAvailable() ? false : 'dart debug_adapter unavailable',
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test('snippet completion expands and navigates tabstops', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-snip-');
    addTearDown(() async => sandbox.delete(recursive: true));
    await File(
      p.join(sandbox.path, 'main.dart'),
    ).writeAsString('void main() {\n  \n}\n');
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final parsed = parseSnippet(r'foo(${1:aa}, ${2:bb}, $1)$0');
    final language = _CompletionLanguageService()
      ..scriptedCompletions = [
        EditorCompletionItem(
          label: 'foo',
          insertText: parsed.text,
          snippetTabstops: parsed.tabstops,
        ),
      ];
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
      languageService: language,
    );
    final buffer = await workspace.open(files.single);
    buffer.controller.setCursor(1, 2);

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    tester.sendKey('i');
    tester.typeText('f');
    for (var i = 0; i < 30; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      tester.pump();
      if (tester.view.contains('foo')) break;
    }
    expect(tester.view, contains('foo'));

    tester.sendSpecialKey(KeyType.enter);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    tester.pump();
    expect(buffer.controller.text, contains('foo(aa, bb, aa)'));
    expect(buffer.controller.selectedText, 'aa');

    // Typing in the first stop live-syncs its mirror.
    tester.typeText('zz');
    expect(buffer.controller.text, contains('foo(zz, bb, zz)'));

    tester.sendSpecialKey(KeyType.tab);
    tester.pump();
    expect(buffer.controller.selectedText, 'bb');

    tester.typeText('y');
    expect(buffer.controller.text, contains('foo(zz, y, zz)'));

    tester.sendSpecialKey(KeyType.tab);
    tester.pump();
    tester.typeText('!');
    expect(buffer.controller.text, contains('foo(zz, y, zz)!'));
  });

  test('syntax subtree inspector shows node kinds', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-subtree-');
    addTearDown(() async => sandbox.delete(recursive: true));
    await File(p.join(sandbox.path, 'main.dart')).writeAsString(
      'void main() {\n  var x = 1 + 2;\n}\n',
    );
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    final buffer = await workspace.open(files.single);
    buffer.controller.setCursor(1, 10);

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    tester.sendMsg(
      const runtime.KeyMsg(Key(KeyType.runes, runes: [0x70], ctrl: true)),
    );
    tester.typeText('Show Syntax Subtree');
    tester.sendSpecialKey(KeyType.enter);
    for (var i = 0; i < 40; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      tester.pump();
      if (tester.view.contains('SYNTAX TREE')) break;
    }
    expect(tester.view, contains('SYNTAX TREE'));
    expect(tester.view, contains('decimal_integer_literal'));

    tester.sendSpecialKey(KeyType.escape);
    tester.pump();
    expect(tester.view, isNot(contains('SYNTAX TREE')));
  });

  test('tssub replaces every node of a kind', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-tssub-');
    addTearDown(() async => sandbox.delete(recursive: true));
    await File(p.join(sandbox.path, 'main.dart')).writeAsString(
      'void main() { var x = helper(); }\n',
    );
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    final buffer = await workspace.open(files.single);

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    tester.sendKey(':');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    tester.pump();
    tester.typeText('tssub identifier renamed');
    tester.sendSpecialKey(KeyType.enter);
    for (var i = 0; i < 40; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      tester.pump();
      if (tester.view.contains('Substituted')) break;
    }
    expect(buffer.controller.text, 'void renamed() { var renamed = renamed(); }\n');
    expect(tester.view, contains('Substituted 3 identifier node(s)'));
  });

  test(
    'debugger restart reruns the program',
    () async {
      final sandbox = await Directory.systemTemp.createTemp('editor-dbgre-');
      addTearDown(() async => sandbox.delete(recursive: true));
      await File(p.join(sandbox.path, 'main.dart')).writeAsString(
        "import 'dart:io';\n"
        'void main() {\n'
        "  File('counter.txt').writeAsStringSync('run\\n', mode: FileMode.append);\n"
        '  var x = 41;\n'
        '  print(x);\n'
        '}\n',
      );
      const repository = EditorFileRepository();
      final files = await repository.discover(sandbox.path);
      final workspace = EditorWorkspace(
        root: sandbox.path,
        files: files,
        repository: repository,
      );
      final buffer = await workspace.open(files.single);
      buffer.controller.setCursor(4, 0);

      final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
      addTearDown(tester.dispose);
      await tester.pumpWidget(EditorScreen(workspace: workspace));

      Future<void> palette(String label) async {
        tester.sendMsg(
          const runtime.KeyMsg(Key(KeyType.runes, runes: [0x70], ctrl: true)),
        );
        tester.typeText(label);
        tester.sendSpecialKey(KeyType.enter);
        await Future<void>.delayed(const Duration(milliseconds: 10));
        tester.pump();
      }

      Future<bool> waitFor(bool Function() check, {int attempts = 120}) async {
        for (var i = 0; i < attempts; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 250));
          tester.pump();
          if (check()) return true;
        }
        return false;
      }

      final counter = File(p.join(sandbox.path, 'counter.txt'));
      Future<int> runCount() async => counter.existsSync()
          ? (await counter.readAsString()).split('\n').where((l) => l == 'run').length
          : 0;

      await palette('Toggle Breakpoint');
      await palette('Start Debugging');
      expect(
        await waitFor(() => tester.view.contains('x = 41')),
        isTrue,
      );
      expect(await runCount(), 1);

      await palette('Restart Debugging');
      var restarted = false;
      for (var i = 0; i < 120 && !restarted; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
        tester.pump();
        restarted = await runCount() >= 2;
      }
      expect(restarted, isTrue, reason: 'restart should rerun main()');
      expect(await waitFor(() => tester.view.contains('x = 41')), isTrue);

      await palette('Start Debugging'); // continue
      expect(
        await waitFor(() => tester.view.contains('Exited with code 0')),
        isTrue,
      );
      expect(await runCount(), 2);
    },
    skip: _dartDebugAdapterAvailable() ? false : 'dart debug_adapter unavailable',
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test(
    'debugger protocol restart reruns via CodeLLDB',
    () async {
      final codelldb = _codelldbAdapterPath()!;
      final sandbox = await Directory.systemTemp.createTemp('editor-dbgproto-');
      addTearDown(() async => sandbox.delete(recursive: true));
      final sourcePath = p.join(sandbox.path, 'main.c');
      await File(sourcePath).writeAsString(
        '#include <stdio.h>\n'
        'int main(void) {\n'
        '  FILE *f = fopen("counter.txt", "a");\n'
        '  fputs("run\\n", f);\n'
        '  fclose(f);\n'
        '  int x = 41;\n'
        '  printf("%d\\n", x);\n'
        '  return 0;\n'
        '}\n',
      );
      final programPath = p.join(sandbox.path, 'prog');
      final compile = Process.runSync('clang', [
        '-g',
        '-O0',
        sourcePath,
        '-o',
        programPath,
      ]);
      expect(compile.exitCode, 0, reason: '${compile.stderr}');

      final liblldb = p.join(
        p.dirname(p.dirname(codelldb)),
        'lldb',
        'lib',
        'liblldb.dylib',
      );
      final adapterCommand = File(liblldb).existsSync()
          ? '$codelldb --liblldb $liblldb'
          : codelldb;
      final settingsDir = Directory(p.join(sandbox.path, '.artisanal'));
      await settingsDir.create();
      await File(p.join(settingsDir.path, 'settings.json')).writeAsString(
        jsonEncode({
          'languages': {
            'c': {
              'debugAdapter': adapterCommand,
              'debugLaunchArguments': {
                'type': 'codelldb',
                'console': 'internalConsole',
                'program': programPath,
              },
            },
          },
        }),
      );

      const repository = EditorFileRepository();
      final files = await repository.discover(sandbox.path);
      final workspace = EditorWorkspace(
        root: sandbox.path,
        files: files,
        repository: repository,
      );
      final buffer = await workspace.open(
        files.singleWhere((f) => f.path.endsWith('main.c')),
      );
      buffer.controller.setCursor(5, 2);

      final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
      addTearDown(tester.dispose);
      await tester.pumpWidget(EditorScreen(workspace: workspace));

      Future<void> palette(String label) async {
        tester.sendMsg(
          const runtime.KeyMsg(Key(KeyType.runes, runes: [0x70], ctrl: true)),
        );
        tester.typeText(label);
        tester.sendSpecialKey(KeyType.enter);
        await Future<void>.delayed(const Duration(milliseconds: 10));
        tester.pump();
      }

      final counter = File(p.join(sandbox.path, 'counter.txt'));
      Future<int> runCount() async => counter.existsSync()
          ? (await counter.readAsString()).split('\n').where((l) => l == 'run').length
          : 0;
      Future<bool> waitFor(bool Function() check) async {
        for (var i = 0; i < 120; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 250));
          tester.pump();
          if (check()) return true;
        }
        return false;
      }

      await palette('Toggle Breakpoint');
      await palette('Start Debugging');
      expect(
        await waitFor(() => tester.view.contains('VARIABLES')),
        isTrue,
        reason: 'first stop should populate the variables panel',
      );
      expect(await runCount(), 1);

      // Restart Debugging must take the protocol path here:
      // CodeLLDB advertises supportsRestartRequest.
      await palette('Restart Debugging');
      var rerun = false;
      for (var i = 0; i < 120 && !rerun; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
        tester.pump();
        rerun = await runCount() >= 2;
      }
      expect(rerun, isTrue, reason: 'protocol restart should rerun main()');
      expect(
        await waitFor(() => tester.view.contains('VARIABLES')),
        isTrue,
        reason: 'second stop should populate variables again',
      );

      await palette('Start Debugging'); // continue
      expect(
        await waitFor(() => tester.view.contains('Exited with code 0')),
        isTrue,
      );
      expect(await runCount(), 2);
    },
    skip: _codelldbAdapterPath() == null || !_clangAvailable()
        ? 'codelldb/clang unavailable'
        : false,
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test('workspace search panel jumps to the selected match', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-search-');
    addTearDown(() async => sandbox.delete(recursive: true));
    await File(
      p.join(sandbox.path, 'main.dart'),
    ).writeAsString('void helper() {}\nvoid main() { helper(); }\n');
    const repository = EditorFileRepository();
    final files = await repository.discover(sandbox.path);
    final workspace = EditorWorkspace(
      root: sandbox.path,
      files: files,
      repository: repository,
    );
    final buffer = await workspace.open(files.single);

    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace));

    // Ctrl+Shift+F (runes 'f' with ctrl+shift) opens Search.
    tester.sendMsg(
      const runtime.KeyMsg(
        Key(KeyType.runes, runes: [0x66], ctrl: true, shift: true),
      ),
    );
    // The focus request is deferred one cycle so the field is
    // registered (and inside the navigator trap) when it fires.
    await Future<void>.delayed(const Duration(milliseconds: 10));
    tester.pump();
    tester.typeText('helper');
    await Future<void>.delayed(const Duration(milliseconds: 10));
    tester.pump();

    expect(tester.view, contains('Search'));
    expect(tester.view, contains('main.dart:1:6'));
    expect(tester.view, contains('main.dart:2:15'));

    tester.sendSpecialKey(KeyType.down);
    tester.sendSpecialKey(KeyType.enter);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    tester.pump();

    expect(buffer.controller.line, 1);
    expect(buffer.controller.column, 14);
  });
}

Future<void> _waitFor(
  bool Function() condition, {
  required WidgetTester tester,
  required String description,
}) async {
  final deadline = DateTime.now().add(const Duration(seconds: 2));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('Timed out waiting for $description.');
    }
    await Future<void>.delayed(const Duration(milliseconds: 5));
    tester.pump();
  }
}

final class _FakePseudoTerminal implements PseudoTerminal {
  final StreamController<String> _output = StreamController();
  final Completer<int> _exitCode = Completer();
  final List<String> input = [];
  bool killed = false;
  ({int width, int height})? lastSize;

  void emit(String data) => _output.add(data);

  @override
  Stream<String> get out => _output.stream;

  @override
  Future<int> get exitCode => _exitCode.future;

  @override
  void ackProcessed() {}

  @override
  void init() {}

  @override
  bool kill([ProcessSignal signal = ProcessSignal.sigterm]) {
    killed = true;
    if (!_output.isClosed) unawaited(_output.close());
    if (!_exitCode.isCompleted) _exitCode.complete(0);
    return true;
  }

  @override
  void resize(int width, int height) {
    lastSize = (width: width, height: height);
  }

  @override
  void write(String value) => input.add(value);
}

final class _CompletionLanguageService
    implements EditorLanguageService, EditorInlayHintProvider {
  final StreamController<EditorLanguageEvent> _events =
      StreamController.broadcast();

  /// Scripted definition target for `provideDefinition`.
  EditorLanguageLocation? definitionLocation;

  /// Scripted targets for the other goto requests.
  EditorLanguageLocation? declarationLocation;
  EditorLanguageLocation? typeDefinitionLocation;
  EditorLanguageLocation? implementationLocation;

  /// Scripted call-hierarchy tree for `provideCallHierarchy`.
  List<EditorCallHierarchyItem> scriptedCallHierarchy = const [];

  /// Last direction requested via `provideCallHierarchy`.
  EditorCallHierarchyDirection? lastCallHierarchyDirection;

  /// Scripted code actions for `provideCodeActions`.
  List<EditorLanguageCodeAction> scriptedCodeActions = const [];

  /// Last range requested via `provideCodeActions`.
  EditorCodeActionRequest? lastCodeActionRequest;

  /// Scripted hints for `provideInlayHints`.
  List<EditorInlayHint> scriptedInlayHints = const [];

  /// Last offset passed to `provideHover`.
  int? lastHoverOffset;

  /// Commands passed to `executeCommand`, in order.
  final List<String> executedCommands = [];

  /// Scripted reference locations for `provideReferences`.
  List<EditorLanguageLocation> scriptedReferences = const [];

  /// Scripted formatting edits for `provideFormatting`.
  List<EditorLanguageTextEdit> scriptedFormattingEdits = const [];

  /// Scripted workspace edit for `renameSymbol`.
  EditorLanguageWorkspaceEdit? scriptedRenameEdit;

  /// Last new name passed to `renameSymbol`.
  String? lastRenameName;

  /// Scripted document symbols for `documentSymbols`.
  List<EditorDocumentSymbol> scriptedSymbols = const [];

  /// Scripted signature help for `provideSignatureHelp`.
  EditorLanguageSignatureHelp? scriptedSignatureHelp;

  /// Number of `provideSignatureHelp` calls received.
  int signatureRequests = 0;

  @override
  Stream<EditorLanguageEvent> get events => _events.stream;

  @override
  bool supports(String languageId) => languageId == 'dart';

  @override
  void openDocument({
    required String path,
    required String languageId,
    required String text,
  }) {}

  @override
  void changeDocument({required String path, required String text}) {}

  @override
  void closeDocument(String path) {}

  @override
  void saveDocument({required String path, required String text}) {}

  /// Scripted completion items; defaults to the single item above.
  List<EditorCompletionItem> scriptedCompletions = const [];

  @override
  Future<EditorCompletionResult> provideCompletions({
    required String path,
    required EditorCompletionRequest request,
  }) async {
    if (scriptedCompletions.isNotEmpty) {
      return EditorCompletionResult(items: scriptedCompletions);
    }
    return const EditorCompletionResult(
      items: [
        EditorCompletionItem(
          label: 'uniqueCompletion',
          insertText: 'uniqueCompletion',
        ),
      ],
    );
  }

  @override
  Future<EditorLanguageHover?> provideHover({
    required String path,
    required String documentText,
    required int cursorOffset,
  }) async {
    lastHoverOffset = cursorOffset;
    return const EditorLanguageHover(contents: '**Fake hover documentation**');
  }

  @override
  Future<EditorLanguageLocation?> provideDefinition({
    required String path,
    required String documentText,
    required int cursorOffset,
  }) async {
    return definitionLocation;
  }

  @override
  Future<EditorLanguageLocation?> provideDeclaration({
    required String path,
    required String documentText,
    required int cursorOffset,
  }) async {
    return declarationLocation;
  }

  @override
  Future<EditorLanguageLocation?> provideTypeDefinition({
    required String path,
    required String documentText,
    required int cursorOffset,
  }) async {
    return typeDefinitionLocation;
  }

  @override
  Future<EditorLanguageLocation?> provideImplementation({
    required String path,
    required String documentText,
    required int cursorOffset,
  }) async {
    return implementationLocation;
  }

  @override
  Future<List<EditorCallHierarchyItem>> provideCallHierarchy({
    required String path,
    required String documentText,
    required int cursorOffset,
    required EditorCallHierarchyDirection direction,
    int maxDepth = 3,
  }) async {
    lastCallHierarchyDirection = direction;
    return scriptedCallHierarchy;
  }

  @override
  Future<List<EditorLanguageCodeAction>> provideCodeActions({
    required String path,
    required String documentText,
    required EditorCodeActionRequest request,
  }) async {
    lastCodeActionRequest = request;
    return scriptedCodeActions;
  }

  @override
  Future<List<EditorInlayHint>> provideInlayHints({
    required String path,
    required String documentText,
    required EditorLanguagePosition start,
    required EditorLanguagePosition end,
  }) async {
    return scriptedInlayHints;
  }

  @override
  Future<void> executeCommand({
    required String name,
    List<Object?> arguments = const [],
  }) async {
    executedCommands.add(name);
  }

  @override
  Future<List<EditorLanguageLocation>> provideReferences({
    required String path,
    required String documentText,
    required int cursorOffset,
    bool includeDeclaration = true,
  }) async {
    return scriptedReferences;
  }

  @override
  Future<List<EditorLanguageTextEdit>> provideFormatting({
    required String path,
    required String documentText,
    int tabSize = 2,
    bool insertSpaces = true,
  }) async {
    return scriptedFormattingEdits;
  }

  @override
  Future<EditorLanguageWorkspaceEdit?> renameSymbol({
    required String path,
    required String documentText,
    required int cursorOffset,
    required String newName,
  }) async {
    lastRenameName = newName;
    return scriptedRenameEdit;
  }

  @override
  Future<List<EditorDocumentSymbol>> documentSymbols({
    required String path,
    required String documentText,
  }) async {
    return scriptedSymbols;
  }

  @override
  Future<EditorLanguageSignatureHelp?> provideSignatureHelp({
    required String path,
    required String documentText,
    required int cursorOffset,
  }) async {
    signatureRequests++;
    return scriptedSignatureHelp;
  }

  @override
  Future<void> dispose() => _events.close();
}
