import 'dart:async';
import 'dart:io';

import 'package:artisanal_editor/src/ui/editor_app.dart';
import 'package:artisanal_editor/src/workspace/editor_file_repository.dart';
import 'package:artisanal_editor/src/workspace/editor_workspace.dart';
import 'package:artisanal_widgets/testing.dart';
import 'package:artisanal_widgets/widgets.dart'
    show MotionScope, ScrollController, Scrollbar, ValueKey;
import 'package:path/path.dart' as p;
import 'package:pty2/pty2.dart' show PseudoTerminal;
import 'package:test/test.dart';

ScrollController _editorScrollbarController(WidgetTester tester) {
  for (final element in tester.elementsWhere((e) => e.widget is Scrollbar)) {
    final widget = element.widget as Scrollbar;
    final key = widget.key;
    if (key is ValueKey<String> && key.value.startsWith('editor-scrollbar:')) {
      return widget.controller;
    }
  }
  fail('editor scrollbar not found in tree');
}

Future<EditorWorkspace> _workspaceWithLongFile(Directory sandbox) async {
  await File(p.join(sandbox.path, 'main.dart'))
      .writeAsString(List.generate(100, (i) => 'line $i').join('\n'));
  const repository = EditorFileRepository();
  final files = await repository.discover(sandbox.path);
  final workspace = EditorWorkspace(
    root: sandbox.path,
    files: files,
    repository: repository,
  );
  await workspace.open(files.single);
  return workspace;
}

void main() {
  test('editor scroll animateTo lands on target via host ticks', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-scroll-');
    addTearDown(() async => sandbox.delete(recursive: true));
    final workspace = await _workspaceWithLongFile(sandbox);

    final tester = WidgetTester(screenWidth: 100, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(
      EditorScreen(
        workspace: workspace,
        terminalStarter: (_) => _FakePseudoTerminal(),
      ),
    );

    final controller = _editorScrollbarController(tester);
    expect(controller.maxOffset, greaterThan(12));
    final start = controller.offset;
    expect(start, greaterThan(12));

    final cmd = controller.animateTo(
      0,
      duration: const Duration(milliseconds: 96),
    );
    expect(cmd, isNotNull);
    expect(controller.offset, start, reason: 'animateTo schedules, not snaps');

    final tick = await cmd!.execute();
    expect(tick, isNotNull);
    tester.sendMsg(tick!);

    final deadline = DateTime.now().add(const Duration(seconds: 5));
    while (controller.offset != 0 && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      tester.pump();
    }

    expect(controller.offset, 0);
  });

  test('editor scroll animateTo snaps when motion is disabled', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-scroll-');
    addTearDown(() async => sandbox.delete(recursive: true));
    final workspace = await _workspaceWithLongFile(sandbox);

    final tester = WidgetTester(screenWidth: 100, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(
      MotionScope(
        enabled: false,
        child: EditorScreen(
          workspace: workspace,
          terminalStarter: (_) => _FakePseudoTerminal(),
        ),
      ),
    );

    final controller = _editorScrollbarController(tester);
    expect(controller.offset, greaterThan(0));

    final cmd = controller.animateTo(0);

    expect(cmd, isNull);
    expect(controller.offset, 0);
  });
}

final class _FakePseudoTerminal implements PseudoTerminal {
  final StreamController<String> _output = StreamController();
  final Completer<int> _exitCode = Completer();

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
    if (!_output.isClosed) unawaited(_output.close());
    if (!_exitCode.isCompleted) _exitCode.complete(0);
    return true;
  }

  @override
  void resize(int width, int height) {}

  @override
  void write(String value) {}
}
