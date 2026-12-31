import 'package:artisanal/tui.dart';
import 'package:test/test.dart';

import '../../example/tui/layout_demo.dart' as example;

const _left = KeyMsg(Key(KeyType.left));
const _right = KeyMsg(Key(KeyType.right));
const _up = KeyMsg(Key(KeyType.up));
const _down = KeyMsg(Key(KeyType.down));
const _tab = KeyMsg(Key(KeyType.tab));
const _one = KeyMsg(Key(KeyType.runes, runes: [0x31]));
const _two = KeyMsg(Key(KeyType.runes, runes: [0x32]));
const _gap = KeyMsg(Key(KeyType.runes, runes: [0x67]));
const _insets = KeyMsg(Key(KeyType.runes, runes: [0x69]));
const _reset = KeyMsg(Key(KeyType.runes, runes: [0x72]));
const _quit = KeyMsg(Key(KeyType.runes, runes: [0x71]));
const _ctrlC = KeyMsg(Key(KeyType.runes, runes: [0x63], ctrl: true));

void main() {
  group('layout demo split math', () {
    test('snapshot reuses FrameLayout for every nested split', () {
      final model = example.LayoutSplitModel();
      const bounds = FrameArea(0, 0, 100, 30);
      final snapshot = model.computeLayoutFor(bounds);

      final outer = FrameLayout.horizontal(
        bounds,
        const [FramePercentage(30, min: 16, max: 48), FrameFill()],
        gap: 1,
        insets: const FrameInsets.all(1),
      );
      expect(snapshot.sidebar, outer[0]);
      expect(snapshot.main, outer[1]);

      final sidebarParts = FrameLayout.vertical(outer[0], const [
        FrameLength(5),
        FrameFill(),
      ], gap: 1);
      expect(snapshot.sidebarHeader, sidebarParts[0]);
      expect(snapshot.sidebarBody, sidebarParts[1]);

      final mainParts = FrameLayout.vertical(outer[1], const [
        FrameFill(),
        FramePercentage(40, min: 3),
      ], gap: 1);
      expect(snapshot.mainContent, mainParts[0]);
      expect(snapshot.mainDetail, mainParts[1]);

      final detailParts = FrameLayout.horizontal(mainParts[1], const [
        FrameFill(),
        FrameFill(),
      ], gap: 1);
      expect(snapshot.detailLeft, detailParts[0]);
      expect(snapshot.detailRight, detailParts[1]);

      expect(snapshot.bounds, bounds);
      expect(snapshot.sidebarPercent, 30);
      expect(snapshot.lowerPercent, 40);
      expect(snapshot.gap, 1);
      expect(snapshot.insets, isTrue);
    });

    test('arrow keys adjust the active split with clamping', () {
      final model = example.LayoutSplitModel();
      expect(model.target, example.LayoutSplitTarget.sidebarWidth);

      model.handleKey(_right);
      expect(model.sidebarPercent, 35);
      expect(model.lowerPercent, 40);

      model.handleKey(_left);
      expect(model.sidebarPercent, 30);

      for (var i = 0; i < 20; i++) {
        model.handleKey(_right);
      }
      expect(model.sidebarPercent, example.LayoutSplitModel.maxSidebarPercent);
      for (var i = 0; i < 20; i++) {
        model.handleKey(_left);
      }
      expect(model.sidebarPercent, example.LayoutSplitModel.minSidebarPercent);

      model.handleKey(_tab);
      expect(model.target, example.LayoutSplitTarget.detailHeight);
      expect(model.sidebarPercent, example.LayoutSplitModel.minSidebarPercent);
      model.handleKey(_down);
      expect(model.lowerPercent, 45);
      model.handleKey(_up);
      expect(model.lowerPercent, 40);

      for (var i = 0; i < 20; i++) {
        model.handleKey(_down);
      }
      expect(model.lowerPercent, example.LayoutSplitModel.maxLowerPercent);
      for (var i = 0; i < 20; i++) {
        model.handleKey(_up);
      }
      expect(model.lowerPercent, example.LayoutSplitModel.minLowerPercent);

      model.handleKey(_one);
      expect(model.target, example.LayoutSplitTarget.sidebarWidth);
      model.handleKey(_two);
      expect(model.target, example.LayoutSplitTarget.detailHeight);
      model.handleKey(_tab);
      expect(model.target, example.LayoutSplitTarget.sidebarWidth);
    });

    test('constructor and setters clamp ratios, gap, and insets', () {
      final model = example.LayoutSplitModel(
        sidebarPercent: 5,
        lowerPercent: 99,
        gap: 9,
        insets: false,
      );
      expect(model.sidebarPercent, 20);
      expect(model.lowerPercent, 75);
      expect(model.gap, 2);
      expect(model.insets, isFalse);

      model.setSidebarPercent(1000);
      expect(model.sidebarPercent, 60);
      model.setLowerPercent(-100);
      expect(model.lowerPercent, 25);
      model.setGap(-4);
      expect(model.gap, 0);
      model.setInsets(true);
      expect(model.insets, isTrue);
    });

    test('gap, insets, and reset alter the exact FrameLayout inputs', () {
      final model = example.LayoutSplitModel();
      const bounds = FrameArea(0, 0, 80, 24);

      model.handleKey(_gap);
      expect(model.gap, 0);
      var snapshot = model.computeLayoutFor(bounds);
      var expected = FrameLayout.horizontal(
        bounds,
        const [FramePercentage(30, min: 16, max: 48), FrameFill()],
        gap: 0,
        insets: const FrameInsets.all(1),
      );
      expect(snapshot.sidebar, expected[0]);
      expect(snapshot.main, expected[1]);

      model.handleKey(_insets);
      expect(model.insets, isFalse);
      snapshot = model.computeLayoutFor(bounds);
      expected = FrameLayout.horizontal(
        bounds,
        const [FramePercentage(30, min: 16, max: 48), FrameFill()],
        gap: 0,
        insets: const FrameInsets(),
      );
      expect(snapshot.sidebar, expected[0]);
      expect(snapshot.main, expected[1]);
      expect(snapshot.sidebar.x, 0);
      expect(snapshot.sidebar.y, 0);

      model.handleKey(_right);
      model.handleKey(_tab);
      model.handleKey(_down);
      model.handleKey(_reset);
      expect(model.sidebarPercent, 30);
      expect(model.lowerPercent, 40);
      expect(model.gap, 1);
      expect(model.insets, isTrue);
      expect(model.target, example.LayoutSplitTarget.sidebarWidth);
    });

    test('resizing recomputes every nested area within bounds', () {
      final model = example.LayoutSplitModel();
      for (final (width, height) in const [(120, 40), (80, 24), (60, 16)]) {
        final snapshot = model.computeLayout(width, height);
        expect(snapshot.bounds, FrameArea(0, 0, width, height));
        final outer = FrameLayout.horizontal(
          snapshot.bounds,
          const [FramePercentage(30, min: 16, max: 48), FrameFill()],
          gap: 1,
          insets: const FrameInsets.all(1),
        );
        expect(snapshot.sidebar, outer[0]);
        expect(snapshot.main, outer[1]);
        final mainParts = FrameLayout.vertical(outer[1], const [
          FrameFill(),
          FramePercentage(40, min: 3),
        ], gap: 1);
        expect(snapshot.mainContent, mainParts[0]);
        expect(snapshot.mainDetail, mainParts[1]);
        final detailParts = FrameLayout.horizontal(mainParts[1], const [
          FrameFill(),
          FrameFill(),
        ], gap: 1);
        expect(snapshot.detailLeft, detailParts[0]);
        expect(snapshot.detailRight, detailParts[1]);

        for (final area in [
          snapshot.sidebar,
          snapshot.main,
          snapshot.sidebarHeader,
          snapshot.sidebarBody,
          snapshot.mainContent,
          snapshot.mainDetail,
          snapshot.detailLeft,
          snapshot.detailRight,
        ]) {
          expect(area.x, greaterThanOrEqualTo(0));
          expect(area.y, greaterThanOrEqualTo(0));
          expect(area.right, lessThanOrEqualTo(width));
          expect(area.bottom, lessThanOrEqualTo(height));
          expect(area.width, greaterThanOrEqualTo(0));
          expect(area.height, greaterThanOrEqualTo(0));
        }
      }
    });
  });

  group('layout demo host', () {
    test('tracks window size and renders labelled panes', () async {
      final demo = example.LayoutDemoModel();
      expect(demo.init(), isNull);
      expect(demo.update(const WindowSizeMsg(100, 30)).$2, isNull);
      final view = demo.view();
      expect(view, isA<FrameView>());
      expect(
        (view as FrameView).content,
        allOf(
          contains('LAYOUT DEMO 100x30'),
          contains('SIDEBAR'),
          contains('MAIN'),
          contains('tab switch split'),
        ),
      );

      var renderer = await _render(demo.view(), width: 100, height: 30);
      var screen = _screenText(renderer);
      expect(screen, contains('FRAMELAYOUT'));
      expect(screen, contains('SIDEBAR'));
      expect(screen, contains('MAIN CONTENT'));
      expect(screen, contains('DETAIL A'));
      expect(screen, contains('DETAIL B'));
      expect(screen, contains('active: sidebar width'));
      expect(screen, contains('sidebar 30%  detail 40%'));
      renderer.dispose();

      demo.update(_right);
      demo.update(_tab);
      demo.update(_down);
      renderer = await _render(demo.view(), width: 100, height: 30);
      screen = _screenText(renderer);
      expect(screen, contains('active: detail height'));
      expect(screen, contains('sidebar 35%'));
      expect(screen, contains('detail 45%'));
      renderer.dispose();

      demo.update(const WindowSizeMsg(60, 16));
      expect((demo.view() as FrameView).content, contains('LAYOUT DEMO 60x16'));
      renderer = await _render(demo.view(), width: 60, height: 16);
      screen = _screenText(renderer);
      expect(screen, contains('FRAMELAYOUT'));
      expect(screen, contains('MAIN CONTENT'));
      renderer.dispose();

      final (_, quitCmd) = demo.update(_quit);
      expect(quitCmd, isNotNull);
      final (_, ctrlCmd) = demo.update(_ctrlC);
      expect(ctrlCmd, isNotNull);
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
