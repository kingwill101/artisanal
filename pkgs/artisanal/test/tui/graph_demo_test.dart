import 'package:artisanal/tui.dart';
import 'package:test/test.dart';

import '../../example/tui/graph_demo.dart' as example;

void main() {
  group('graph demo model', () {
    test('node set and seeded layout are deterministic', () {
      final first = example.GraphModel();
      final second = example.GraphModel();
      expect(first.nodes, hasLength(11));
      expect(first.edges, hasLength(22));
      expect(first.nodes.map((node) => node.id), contains('artisanal'));
      expect(first.nodes.map((node) => node.id), contains('ultraviolet'));
      expect(first.nodes.map((node) => node.id), contains('github_cli'));
      expect(first.selectedNode.id, 'artisanal');

      for (var i = 0; i < first.nodes.length; i++) {
        final a = first.nodes[i];
        final b = second.nodes[i];
        expect(a.id, b.id);
        expect(a.x, b.x);
        expect(a.y, b.y);
        expect(a.vx, 0);
        expect(a.vy, 0);
        expect(a.x.abs(), lessThanOrEqualTo(example.GraphModel.worldExtent));
        expect(a.y.abs(), lessThanOrEqualTo(example.GraphModel.worldExtent));
      }

      final other = example.GraphModel(seed: 7);
      var differs = false;
      for (var i = 0; i < first.nodes.length; i++) {
        if (first.nodes[i].x != other.nodes[i].x ||
            first.nodes[i].y != other.nodes[i].y) {
          differs = true;
          break;
        }
      }
      expect(differs, isTrue);
    });

    test('dependency direction distinguishes depends-on from used-by', () {
      final model = example.GraphModel();
      final uv = model.nodes.indexWhere((node) => node.id == 'ultraviolet');
      final core = model.nodes.indexWhere((node) => node.id == 'artisanal');
      final widgets = model.nodes.indexWhere(
        (node) => node.id == 'artisanal_widgets',
      );
      final editor = model.nodes.indexWhere(
        (node) => node.id == 'artisanal_editor',
      );
      expect(model.dependenciesOf(core), contains(uv));
      expect(model.dependentsOf(uv), contains(core));
      expect(model.dependenciesOf(widgets), contains(core));
      expect(model.dependenciesOf(editor), contains(core));
      expect(model.degreeOf(core), greaterThan(5));
      final neighbors = model.neighborsOf(core).toSet();
      expect(neighbors, containsAll(model.dependenciesOf(core)));
      expect(neighbors, containsAll(model.dependentsOf(core)));
      expect(model.fallbackText(), contains('selected artisanal'));
      expect(model.fallbackText(), contains('depends on:'));
      expect(model.fallbackText(), contains('used by:'));
    });

    test('fixed-step physics advances deterministically and stays bounded', () {
      final first = example.GraphModel();
      final second = example.GraphModel();
      final initialX = first.nodes.map((node) => node.x).toList();
      final initialY = first.nodes.map((node) => node.y).toList();

      for (var i = 0; i < 20; i++) {
        first.advance(const Duration(milliseconds: 16));
        second.advance(const Duration(milliseconds: 16));
      }
      expect(first.stepCount, greaterThan(0));
      expect(first.stepCount, second.stepCount);
      var moved = false;
      for (var i = 0; i < first.nodes.length; i++) {
        final a = first.nodes[i];
        final b = second.nodes[i];
        expect(a.x, b.x);
        expect(a.y, b.y);
        expect(a.vx, b.vx);
        expect(a.vy, b.vy);
        expect(a.x.isFinite, isTrue);
        expect(a.y.isFinite, isTrue);
        expect(a.x.abs(), lessThanOrEqualTo(example.GraphModel.worldExtent));
        expect(a.y.abs(), lessThanOrEqualTo(example.GraphModel.worldExtent));
        if ((a.x - initialX[i]).abs() > 1e-6 ||
            (a.y - initialY[i]).abs() > 1e-6) {
          moved = true;
        }
      }
      expect(moved, isTrue);

      // Paused models ignore ticks and freeze node positions.
      first.togglePause();
      expect(first.paused, isTrue);
      final frozen = first.nodes
          .map((node) => (node.x, node.y, node.vx, node.vy))
          .toList();
      first.advance(const Duration(seconds: 2));
      for (var i = 0; i < first.nodes.length; i++) {
        final node = first.nodes[i];
        expect(node.x, frozen[i].$1);
        expect(node.y, frozen[i].$2);
        expect(node.vx, frozen[i].$3);
        expect(node.vy, frozen[i].$4);
      }
      first.togglePause();
      first.advance(const Duration(milliseconds: 16));
      expect(first.stepCount, greaterThan(20));

      // Long runs settle without escaping the world box or producing NaN.
      for (var i = 0; i < 300; i++) {
        first.advance(const Duration(milliseconds: 16));
      }
      for (final node in first.nodes) {
        expect(node.x.isFinite, isTrue);
        expect(node.y.isFinite, isTrue);
        expect(node.x.abs(), lessThanOrEqualTo(example.GraphModel.worldExtent));
        expect(node.y.abs(), lessThanOrEqualTo(example.GraphModel.worldExtent));
        expect(node.vx.isFinite, isTrue);
        expect(node.vy.isFinite, isTrue);
      }
    });

    test('keys select, nudge, pause, reset, and quit', () {
      final model = example.GraphModel()..updateViewport(80, 24);
      expect(model.selectedIndex, 1);
      model.handleKey(const KeyMsg(Key(KeyType.tab)));
      expect(model.selectedIndex, 2);
      model.handleKey(const KeyMsg(Key(KeyType.tab, shift: true)));
      expect(model.selectedIndex, 1);
      model.select(0);
      model.handleKey(const KeyMsg(Key(KeyType.tab, shift: true)));
      expect(model.selectedIndex, model.nodes.length - 1);
      model.select(1);

      final node = model.selectedNode;
      final beforeX = node.x;
      final beforeY = node.y;
      model.handleKey(const KeyMsg(Key(KeyType.right)));
      expect(node.x, closeTo(beforeX + example.GraphModel.keyMoveStep, 1e-9));
      expect(node.y, beforeY);
      model.handleKey(const KeyMsg(Key(KeyType.up)));
      expect(node.y, closeTo(beforeY + example.GraphModel.keyMoveStep, 1e-9));
      model.handleKey(const KeyMsg(Key(KeyType.left)));
      model.handleKey(const KeyMsg(Key(KeyType.down)));
      expect(node.x, closeTo(beforeX, 1e-9));
      expect(node.y, closeTo(beforeY, 1e-9));

      for (var i = 0; i < 50; i++) {
        model.handleKey(const KeyMsg(Key(KeyType.right)));
      }
      expect(node.x, lessThanOrEqualTo(example.GraphModel.worldExtent + 1e-9));

      model.handleKey(const KeyMsg(Key(KeyType.space)));
      expect(model.paused, isTrue);
      model.handleKey(const KeyMsg(Key(KeyType.space)));
      expect(model.paused, isFalse);

      // r restores the exact seeded positions.
      final fresh = example.GraphModel();
      model.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x72])));
      for (var i = 0; i < model.nodes.length; i++) {
        expect(model.nodes[i].x, fresh.nodes[i].x);
        expect(model.nodes[i].y, fresh.nodes[i].y);
        expect(model.nodes[i].vx, 0);
        expect(model.nodes[i].vy, 0);
      }

      // Release events are ignored.
      expect(
        model.handleKey(
          const KeyMsg(Key(KeyType.runes, runes: [0x71], isRelease: true)),
        ),
        isFalse,
      );
      expect(
        model.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x71]))),
        isTrue,
      );
      expect(model.handleKey(const KeyMsg(Key(KeyType.escape))), isTrue);
      expect(
        model.handleKey(
          const KeyMsg(Key(KeyType.runes, runes: [0x63], ctrl: true)),
        ),
        isTrue,
      );
    });

    test('pointer drag selects, pins, moves, and releases a node', () {
      final model = example.GraphModel()..updateViewport(80, 24);
      const target = 2;
      final cell = model.nodeCell(target);
      final pressed = model.handleMouse(
        MouseMsg(
          action: MouseAction.press,
          button: MouseButton.left,
          x: cell.x,
          y: cell.y,
        ),
      );
      expect(pressed, isTrue);
      expect(model.selectedIndex, target);
      expect(model.draggedIndex, target);
      expect(model.hoveredIndex, target);

      final beforeX = model.nodes[target].x;
      final beforeY = model.nodes[target].y;
      model.handleMouse(
        MouseMsg(
          action: MouseAction.motion,
          button: MouseButton.left,
          x: cell.x + 8,
          y: cell.y + 3,
        ),
      );
      final movedX = model.nodes[target].x;
      final movedY = model.nodes[target].y;
      expect(movedX, greaterThan(beforeX));
      expect(movedY, isNot(equals(beforeY)));

      // Physics ticks leave the dragged node pinned under the pointer.
      for (var i = 0; i < 30; i++) {
        model.advance(const Duration(milliseconds: 16));
      }
      expect(model.nodes[target].x, closeTo(movedX, 1e-9));
      expect(model.nodes[target].y, closeTo(movedY, 1e-9));
      expect(model.nodes[target].vx, 0);
      expect(model.nodes[target].vy, 0);

      final released = model.handleMouse(
        MouseMsg(
          action: MouseAction.release,
          button: MouseButton.left,
          x: cell.x + 8,
          y: cell.y + 3,
        ),
      );
      expect(released, isTrue);
      expect(model.draggedIndex, isNull);

      // Clicking the detail panel does not grab a node.
      expect(
        model.handleMouse(
          const MouseMsg(
            action: MouseAction.press,
            button: MouseButton.left,
            x: 78,
            y: 10,
          ),
        ),
        isFalse,
      );
      expect(model.draggedIndex, isNull);

      // Motion away from nodes clears hover.
      model.handleMouse(
        const MouseMsg(
          action: MouseAction.motion,
          button: MouseButton.left,
          x: 78,
          y: 10,
        ),
      );
      expect(model.hoveredIndex, isNull);
    });

    test('TEA wrapper forwards ticks, keys, pointer, and viewport sizes', () {
      final demo = example.GraphDemoModel();
      expect(demo.init(), isNull);
      expect(demo.view(), isA<FrameView>());
      expect((demo.view() as FrameView).content, contains('GRAPH'));

      demo.update(const WindowSizeMsg(80, 24));
      expect(demo.graph.viewportWidth, 80);
      expect(demo.graph.viewportHeight, 24);
      demo.update(
        FrameTickMsg(
          time: DateTime(2026),
          frameNumber: 1,
          delta: const Duration(milliseconds: 16),
        ),
      );
      expect(demo.graph.stepCount, greaterThan(0));

      demo.update(const KeyMsg(Key(KeyType.tab)));
      expect(demo.graph.selectedIndex, 2);

      final cell = demo.graph.nodeCell(0);
      demo.update(
        MouseMsg(
          action: MouseAction.press,
          button: MouseButton.left,
          x: cell.x,
          y: cell.y,
        ),
      );
      expect(demo.graph.selectedIndex, 0);
      expect(demo.graph.draggedIndex, 0);
      demo.update(
        MouseMsg(
          action: MouseAction.release,
          button: MouseButton.left,
          x: cell.x,
          y: cell.y,
        ),
      );
      expect(demo.graph.draggedIndex, isNull);

      final (_, cmd) = demo.update(
        const KeyMsg(Key(KeyType.runes, runes: [0x71])),
      );
      expect(cmd, isNotNull);
    });
  });

  group('graph demo render', () {
    test('renders braille edges, labels, detail panel, and HUD', () async {
      final model = example.GraphModel()..updateViewport(80, 24);
      final renderer = await _render(
        example.GraphDemoModel(graph: model).view(),
        width: 80,
        height: 24,
      );
      final text = _screenText(renderer);
      expect(text, contains('GRAPH'));
      expect(text, contains('nodes:11'));
      expect(text, contains('edges:22'));
      expect(text, contains('selected:core'));
      expect(text, contains('RUNNING'));
      expect(_line(renderer, 1), contains('SELECTED'));
      expect(_line(renderer, 2), contains('artisanal'));
      expect(text, contains('depends on (1):'));
      expect(text, contains('used by (8):'));
      expect(text, contains('ultraviolet'));
      expect(text, contains('tab select'));
      expect(text, contains('q quit'));
      expect(_countBraille(text), greaterThan(80));
      renderer.dispose();
    });

    test('selection and detail update with keys', () async {
      final model = example.GraphModel()..updateViewport(80, 24);
      final demo = example.GraphDemoModel(graph: model);
      final first = await _render(demo.view(), width: 80, height: 24);
      final firstText = _screenText(first);
      first.dispose();

      model.select(6);
      final second = await _render(demo.view(), width: 80, height: 24);
      final secondText = _screenText(second);
      expect(secondText, contains('selected:gh_cli'));
      expect(secondText, contains('github_cli'));
      expect(secondText, contains('depends on (4):'));
      expect(secondText, isNot(firstText));
      second.dispose();
    });

    test('narrow layouts stack the detail panel and still paint', () async {
      final model = example.GraphModel()..updateViewport(48, 14);
      final renderer = await _render(
        example.GraphDemoModel(graph: model).view(),
        width: 48,
        height: 14,
      );
      final text = _screenText(renderer);
      final layout = model.layoutFor(48, 14);
      expect(layout.sideDetail, isFalse);
      expect(layout.detailArea.height, greaterThan(0));
      expect(text, contains('GRAPH'));
      expect(text, contains('SELECTED'));
      expect(text, contains('artisanal'));
      expect(_countBraille(text), greaterThan(20));
      renderer.dispose();

      final tiny = await _render(
        example.GraphDemoModel(graph: example.GraphModel()).view(),
        width: 20,
        height: 5,
      );
      expect(_screenText(tiny).trim(), isNotEmpty);
      tiny.dispose();
    });
  });
}

Future<UltravioletTuiRenderer> _render(
  Object view, {
  required int width,
  required int height,
}) async {
  final terminal = StringTerminal(terminalWidth: width, terminalHeight: height);
  final renderer = UltravioletTuiRenderer(
    terminal: terminal,
    options: const TuiRendererOptions(altScreen: false),
  );
  renderer.render(view);
  await renderer.flush();
  return renderer;
}

String _screenText(UltravioletTuiRenderer renderer) {
  final screen = renderer.screenBuffer!;
  final lines = <String>[];
  for (var y = 0; y < screen.height(); y++) {
    final line = StringBuffer();
    for (var x = 0; x < screen.width(); x++) {
      line.write(screen.cellAt(x, y)?.content ?? ' ');
    }
    lines.add(line.toString());
  }
  return lines.join('\n');
}

String _line(UltravioletTuiRenderer renderer, int y) {
  final screen = renderer.screenBuffer!;
  final line = StringBuffer();
  for (var x = 0; x < screen.width(); x++) {
    line.write(screen.cellAt(x, y)?.content ?? ' ');
  }
  return line.toString();
}

int _countBraille(String text) {
  var count = 0;
  for (final rune in text.runes) {
    if (rune >= 0x2800 && rune <= 0x28FF) count++;
  }
  return count;
}
