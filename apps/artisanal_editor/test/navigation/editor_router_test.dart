import 'dart:io';

import 'package:artisanal/runtime.dart' as runtime;
import 'package:artisanal/terminal.dart' show Key, KeyType;
import 'package:artisanal_editor/artisanal_editor.dart';
import 'package:artisanal_editor/src/ui/editor_app.dart';
import 'package:artisanal_widgets/testing.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  group('EditorRouteConfig', () {
    test('round-trips through URI', () {
      const configs = [
        EditorRouteConfig(),
        EditorRouteConfig(paletteOpen: true),
        EditorRouteConfig(panel: EditorPanel.problems),
        EditorRouteConfig(panel: EditorPanel.output),
        EditorRouteConfig(panel: EditorPanel.search),
        EditorRouteConfig(
          panel: EditorPanel.terminal,
          terminalIndex: 2,
        ),
        EditorRouteConfig(
          panel: EditorPanel.hidden,
          hiddenFrom: EditorPanel.terminal,
          terminalIndex: 1,
        ),
        EditorRouteConfig(explorerVisible: false),
      ];

      for (final config in configs) {
        expect(EditorRouteConfig.fromUri(config.toUri()), config);
      }
    });

    test('parses /palette deep link', () {
      final config = EditorRouteConfig.fromUri(Uri.parse('/palette'));
      expect(config.paletteOpen, isTrue);
      expect(config.panel, EditorPanel.hidden);
    });

    test('panelIndex follows Problems/Output/Terminal tabs', () {
      expect(
        const EditorRouteConfig(panel: EditorPanel.problems).panelIndex,
        0,
      );
      expect(const EditorRouteConfig(panel: EditorPanel.output).panelIndex, 1);
      expect(const EditorRouteConfig(panel: EditorPanel.search).panelIndex, 2);
      expect(const EditorRouteConfig(panel: EditorPanel.git).panelIndex, 3);
      expect(const EditorRouteConfig(panel: EditorPanel.debug).panelIndex, 4);
      expect(
        const EditorRouteConfig(
          panel: EditorPanel.terminal,
          terminalIndex: 2,
        ).panelIndex,
        7,
      );
      // Hidden panels reopen on the tab they were hidden from.
      expect(
        const EditorRouteConfig(
          hiddenFrom: EditorPanel.terminal,
          terminalIndex: 1,
        ).panelIndex,
        6,
      );
      expect(
        const EditorRouteConfig(hiddenFrom: EditorPanel.git).panelIndex,
        3,
      );
      expect(
        const EditorRouteConfig(
          hiddenFrom: EditorPanel.search,
        ).panelIndex,
        2,
      );
    });

    test('hidePanel remembers the visible surface', () {
      final hidden = const EditorRouteConfig(
        panel: EditorPanel.output,
      ).hidePanel();
      expect(hidden.panel, EditorPanel.hidden);
      expect(hidden.hiddenFrom, EditorPanel.output);
      expect(hidden.panelVisible, isFalse);
    });

    test('parser restores what it parses', () {
      final parser = EditorRouteInformationParser();
      const config = EditorRouteConfig(
        paletteOpen: true,
        panel: EditorPanel.terminal,
        terminalIndex: 1,
      );
      final info = parser.restoreRouteInformation(config);
      expect(info.uri.path, '/palette');
      expect(parser.parseRouteInformation(info), config);
    });
  });

  group('editorActionForKey', () {
    test('resolves chrome chords from the shared bindings table', () {
      Key ctrl(int rune) => Key(KeyType.runes, runes: [rune], ctrl: true);
      expect(
        editorActionForKey(ctrl(0x70), editorAppBindings),
        EditorActionIds.paletteToggle,
      );
      expect(
        editorActionForKey(ctrl(0x60), editorAppBindings),
        EditorActionIds.terminalToggle,
      );
      expect(
        editorActionForKey(
          const Key(KeyType.f8, shift: true),
          editorAppBindings,
        ),
        EditorActionIds.problemPrevious,
      );
      expect(
        editorActionForKey(
          const Key(KeyType.runes, runes: [0x69]),
          editorAppBindings,
        ),
        isNull,
      );
    });
  });

  test('hub actions drive the palette in place of raw chords', () async {
    final sandbox = await Directory.systemTemp.createTemp('editor-nav-');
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
    await workspace.open(files.single);

    final hub = runtime.KeymapHub();
    final tester = WidgetTester(screenWidth: 110, screenHeight: 34);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EditorScreen(workspace: workspace, hub: hub));

    // Production path: the hub (program interceptor) claims ctrl+p
    // and the tree receives the resulting action message.
    final action = hub.onSend(
      const runtime.KeyMsg(Key(KeyType.runes, runes: [0x70], ctrl: true)),
    );
    expect(action, isA<runtime.KeymapActionMsg>());
    expect(
      (action! as runtime.KeymapActionMsg).id,
      EditorActionIds.paletteToggle,
    );
    tester.sendMsg(action);
    expect(tester.view, contains('COMMAND PALETTE'));
  });
}
