/// Regression tests for AppWidget tab-switching via click.
///
/// These tests verify that clicking tab labels in the real example AppWidget
/// switches the displayed body content. They cover:
/// - Full tap lifecycle on the real AppWidget
/// - GestureDetector + Container with vertical padding
/// - GestureDetector + Container without vertical padding
/// - GestureDetector + Container with background color
///
/// The root cause was that [WidgetElement.update] did not call
/// [markNeedsBuild], so plain [Widget] subclasses (like [Frame]) whose
/// children changed across rebuilds never reconciled their element children,
/// leaving stale render objects in the tree.
library;

import 'package:artisanal/artisanal.dart';
import 'package:artisanal/tui.dart' show Key, KeyMsg;
import 'package:artisanal_widgets/widgets.dart' as w;
import 'package:artisanal_widgets/testing.dart';
import 'package:test/test.dart';

// Import the actual example app widget.
import '../example/_app_widget.dart' show AppWidget;

w.Widget _exampleOverlayRoot() => w.Overlay(
  initialEntries: [
    w.OverlayEntry(builder: (_) => w.Navigator(home: AppWidget())),
  ],
);

void main() {
  group('AppWidget tab click regression', () {
    test('gallery keeps controls visible while paging and resizing', () async {
      final tester = WidgetTester(
        screenWidth: 80,
        screenHeight: 24,
        enableRenderer: true,
        enableNativeFrameCapture: true,
        altScreen: true,
      );
      addTearDown(tester.dispose);
      await tester.pumpWidget(_exampleOverlayRoot());

      String frame() => tester.latestNativeFrame!.plainText;
      expect(frame(), contains('1-4: tabs'));
      expect(frame(), contains('q: quit'));
      tester.sendSpecialKey(KeyType.pageDown);
      expect(frame(), contains('Spacing uses gap + padding'));
      expect(frame(), contains('q: quit'));

      for (final (width, height) in [(40, 12), (32, 10)]) {
        tester.resize(width, height);
        expect(frame(), contains('Counter: 0'));
        expect(frame(), contains('Components'));
        expect(frame(), contains('q: quit'));
        tester.tap(tester.find.textLocation('Components'));
        expect(frame(), contains('Overlays'));
        tester.sendKey('1');
        expect(frame(), contains('Row + Column'));
      }
    });

    test('clicking Theme tab shows theme content', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      await tester.pumpWidget(AppWidget(), width: 120, height: 40);

      // Initial state: tab 0 (Layout) is selected.
      expect(
        tester.find.text('Row + Column'),
        isTrue,
        reason: 'Layout demo should be visible initially',
      );

      // Click the "Theme" tab label.
      tester.tap(tester.find.textLocation('Theme'));

      // _themeDemo() produces "Theme Colors" as its title.
      expect(
        tester.find.text('Theme Colors'),
        isTrue,
        reason: 'After clicking "Theme" tab, "Theme Colors" should be visible',
      );
      expect(
        tester.find.text('Row + Column'),
        isFalse,
        reason: 'After clicking "Theme" tab, Layout content should be gone',
      );
    });

    test('clicking Stack tab shows stack content', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      await tester.pumpWidget(AppWidget(), width: 120, height: 40);

      tester.tap(tester.find.textLocation('Stack'));

      expect(
        tester.find.text('Stack + Positioned'),
        isTrue,
        reason: 'Stack demo should appear after clicking Stack tab',
      );
      expect(
        tester.find.text('Row + Column'),
        isFalse,
        reason: 'Layout content should be gone',
      );
    });

    test('clicking multiple tabs in sequence works', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      await tester.pumpWidget(AppWidget(), width: 120, height: 40);

      // Switch to Theme
      tester.tap(tester.find.textLocation('Theme'));
      expect(tester.find.text('Theme Colors'), isTrue);

      // Switch to Stack
      tester.tap(tester.find.textLocation('Stack'));
      expect(tester.find.text('Stack + Positioned'), isTrue);
      expect(tester.find.text('Theme Colors'), isFalse);

      // Switch back to Layout
      tester.tap(tester.find.textLocation('Layout'));
      expect(tester.find.text('Row + Column'), isTrue);
      expect(tester.find.text('Stack + Positioned'), isFalse);
    });

    test('tab state survives resize', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      await tester.pumpWidget(AppWidget(), width: 120, height: 40);

      tester.tap(tester.find.textLocation('Theme'));
      expect(tester.find.text('Theme Colors'), isTrue);

      tester.resize(100, 30);
      expect(
        tester.find.text('Theme Colors'),
        isTrue,
        reason: 'Tab selection should survive resize',
      );
    });

    test('root showcase theme controls switch the active preset', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      await tester.pumpWidget(AppWidget(), width: 120, height: 40);

      expect(tester.view, contains('Preset: Adaptive core'));

      tester.tap(tester.find.textLocation('Theme next'));

      expect(tester.view, contains('Preset: Dark core'));
    });

    test('ctrl+p opens the command palette and runs commands', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      await tester.pumpWidget(AppWidget(), width: 120, height: 40);

      expect(tester.find.text('Go to Components tab'), isFalse);

      tester.sendMsg(
        KeyMsg(const Key(KeyType.runes, runes: <int>[0x70], ctrl: true)),
      );
      expect(tester.find.text('Commands'), isTrue);
      expect(tester.find.text('Go to Components tab'), isTrue);
      expect(tester.find.text('Next theme palette'), isTrue);

      // Typing 'q' in the search must not quit the demo underneath.
      tester.typeText('components');
      tester.sendSpecialKey(KeyType.enter);

      expect(tester.find.text('Buttons + Badges'), isTrue);
      expect(tester.find.text('Commands'), isFalse);

      // Reopen, type a query containing q, then dismiss with escape.
      tester.sendMsg(
        KeyMsg(const Key(KeyType.runes, runes: <int>[0x70], ctrl: true)),
      );
      tester.typeText('q');
      expect(tester.find.text('Commands'), isTrue);

      tester.sendSpecialKey(KeyType.escape);
      expect(tester.find.text('Commands'), isFalse);
      expect(tester.find.text('Buttons + Badges'), isTrue);
    });

    test('gallery exercises slider, popup menu, and long nav labels', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      await tester.pumpWidget(_exampleOverlayRoot(), width: 120, height: 40);
      tester.tap(tester.find.textLocation('Components'));

      // Forms: sliders and chip render alongside the editors.
      tester.tap(tester.find.textLocation('Forms'));
      expect(tester.find.text('Volume'), isTrue);
      expect(tester.find.text('Range'), isTrue);
      expect(tester.find.text('dart'), isTrue);

      // Layout: long tab labels and status items ellipsize to the panel.
      // (Tap by frame coordinates: the top-level tab is also named
      // 'Layout', so textLocation would resolve to the wrong tab.)
      final sectionLines = tester.view
          .replaceAll(RegExp(r'\x1B\[[0-9;]*m'), '')
          .split('\n');
      final sectionY = sectionLines.indexWhere(
        (line) => line.contains('Core') && line.contains('Overlays'),
      );
      expect(sectionY, greaterThanOrEqualTo(0));
      tester.tapAt(sectionLines[sectionY].indexOf('Layout') + 1, sectionY);
      final navPlain = tester.view.replaceAll(RegExp(r'\x1B\[[0-9;]*m'), '');
      expect(navPlain, contains('Acti…'));
      expect(navPlain, contains('feature…'));
      expect(tester.find.text('Resizable A'), isTrue);
      expect(tester.find.text('alpha-service'), isTrue);
      // Overlays: the tall popup menu opens and reports the selection.
      tester.tap(tester.find.textLocation('Overlays'));
      expect(tester.find.text('Regions'), isTrue);
      tester.tap(tester.find.textLocation('Regions'));
      expect(tester.find.text('Region 0'), isTrue);
      for (var i = 0; i < 14; i++) {
        tester.sendSpecialKey(KeyType.down);
      }
      expect(tester.find.text('Region 14'), isTrue);
      tester.sendSpecialKey(KeyType.enter);
      expect(tester.view, contains('Region: Region 14'));

      // Back to Layout and scroll down to the disabled accordion.
      final backLines = tester.view
          .replaceAll(RegExp(r'\x1B\[[0-9;]*m'), '')
          .split('\n');
      final backY = backLines.indexWhere(
        (line) => line.contains('Core') && line.contains('Overlays'),
      );
      expect(backY, greaterThanOrEqualTo(0));
      tester.tapAt(backLines[backY].indexOf('Layout') + 1, backY);
      for (var i = 0; i < 4 && !tester.find.text('Disabled section'); i++) {
        tester.sendSpecialKey(KeyType.pageDown);
      }
      expect(tester.find.text('Disabled section'), isTrue);
      for (var i = 0; i < 4 && !tester.find.text('main.dart'); i++) {
        tester.sendSpecialKey(KeyType.pageDown);
      }
      expect(tester.find.text('main.dart'), isTrue);
    });

    test('components forms section shows text editors panel', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      await tester.pumpWidget(AppWidget(), width: 120, height: 40);

      tester.tap(tester.find.textLocation('Components'));
      expect(tester.find.text('Buttons + Badges'), isTrue);

      tester.tap(tester.find.textLocation('Forms'));

      expect(tester.find.text('Text Editors'), isTrue);
      // The editors span several pages of the gallery's scrollable body.
      tester.sendSpecialKey(KeyType.pageDown);
      expect(tester.find.text('Build the widget showcase'), isTrue);
      expect(tester.find.text('Refine hosted runners'), isTrue);
      expect(tester.view, contains('3~'));
      tester.sendSpecialKey(KeyType.pageDown);
      expect(tester.view, contains('host_runner.dart'));
      expect(tester.view, contains('bootHostedApp'));
      expect(tester.view, contains('5!'));
      tester.sendSpecialKey(KeyType.pageDown);
      expect(tester.view, contains('release_notes.md'));
      expect(tester.view, contains('Preview · markdown'));
      expect(tester.view, contains('7i'));
    });

    test('components forms section routes shared diagnostics through embedded editors', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      await tester.pumpWidget(AppWidget(), width: 120, height: 40);

      tester.tap(tester.find.textLocation('Components'));
      tester.tap(tester.find.textLocation('Forms'));

      final codeEditor = tester
          .elementsWhere((element) => element.widget is w.CodeEditor)
          .map((element) => element.widget as w.CodeEditor)
          .single;
      expect(codeEditor.controller, isNotNull);
      expect(codeEditor.controller!.diagnostics, isNotEmpty);

      codeEditor.controller!.selectDiagnosticAtLine(4);
      tester.pump();
      tester.sendSpecialKey(KeyType.pageDown);
      tester.sendSpecialKey(KeyType.pageDown);

      expect(tester.view, contains('error [showcase/FIX001]'));
      expect(tester.view, contains('Replace'));
      expect(tester.view, contains('real hosted'));
      expect(tester.view, contains('bootstrap flow.'));
    });

    test(
      'overlays panel modal does not shift panel content vertically',
      () async {
        final tester = WidgetTester();
        addTearDown(() => tester.dispose());

        await tester.pumpWidget(_exampleOverlayRoot(), width: 120, height: 40);

        tester.tap(tester.find.textLocation('Components'));
        tester.tap(tester.find.textLocation('Overlays'));

        final before = tester.locateText('Drawer preview');
        expect(before, isNotNull);

        tester.tap(tester.find.textLocation('Open'));

        expect(tester.find.text('Modal Dialog'), isTrue);

        final after = tester.locateText('Drawer preview');
        expect(after, isNotNull);
        expect(after!.y, equals(before!.y));
      },
    );

    test('overlays panel tooltip appears on hover', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      await tester.pumpWidget(_exampleOverlayRoot(), width: 120, height: 40);

      tester.tap(tester.find.textLocation('Components'));
      tester.tap(tester.find.textLocation('Overlays'));

      expect(tester.find.text('Hover to preview tooltips'), isFalse);
      final hoverTarget = tester.locateText('Hover me');
      final before = tester.locateText('Modal preview');
      expect(hoverTarget, isNotNull);
      expect(before, isNotNull);

      tester.mouseMove(hoverTarget!.x, hoverTarget.y);

      expect(tester.find.text('Hover to preview tooltips'), isTrue);
      final tooltip = tester.locateText('Hover to preview tooltips');
      final after = tester.locateText('Modal preview');
      expect(tooltip, isNotNull);
      expect(after, isNotNull);
      expect(tooltip!.y, lessThan(hoverTarget.y));
      expect(after!.y, equals(before!.y));
    });

    test('floating tooltip does not block later mouse interaction', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      await tester.pumpWidget(_exampleOverlayRoot(), width: 120, height: 40);

      tester.tap(tester.find.textLocation('Components'));
      tester.tap(tester.find.textLocation('Overlays'));

      final hoverTarget = tester.locateText('Hover me');
      expect(hoverTarget, isNotNull);

      tester.mouseMove(hoverTarget!.x, hoverTarget.y);
      expect(tester.find.text('Hover to preview tooltips'), isTrue);

      tester.tap(tester.find.textLocation('Open'));
      expect(tester.find.text('Modal Dialog'), isTrue);
    });
  });

  group('GestureDetector + Container tab switching variants', () {
    test('Container with vertical padding', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      await tester.pumpWidget(_PaddedTabWidget(), width: 80, height: 20);

      expect(tester.find.text('Content: Tab 0'), isTrue);

      tester.tap(tester.find.textLocation('Tab 1'));

      expect(
        tester.find.text('Content: Tab 1'),
        isTrue,
        reason: 'Tab 1 content should appear after clicking Tab 1',
      );
    });

    test('Container without vertical padding', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      await tester.pumpWidget(_NoPaddingTabWidget(), width: 80, height: 20);

      expect(tester.find.text('Content: Tab 0'), isTrue);

      tester.tap(tester.find.textLocation('Tab 1'));

      expect(
        tester.find.text('Content: Tab 1'),
        isTrue,
        reason: 'Tab 1 content should appear after clicking Tab 1',
      );
    });

    test('Container with color and horizontal padding', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      await tester.pumpWidget(_ColoredTabWidget(), width: 80, height: 20);

      expect(tester.find.text('Content: Tab 0'), isTrue);

      tester.tap(tester.find.textLocation('Tab 1'));

      expect(
        tester.find.text('Content: Tab 1'),
        isTrue,
        reason: 'Tab 1 content should appear after clicking Tab 1',
      );
    });
  });
}

// =============================================================================
// Minimal reproduction widgets
// =============================================================================

/// Tabs using GestureDetector > Container(horizontal+vertical padding) > Text.
/// Mirrors the real AppWidget's _tab() structure.
class _PaddedTabWidget extends w.StatefulWidget {
  @override
  w.State createState() => _PaddedTabWidgetState();
}

class _PaddedTabWidgetState extends w.State<_PaddedTabWidget> {
  int _selectedTab = 0;

  @override
  w.Widget build(w.BuildContext context) {
    return w.Column(
      children: [
        w.Row(
          gap: 2,
          children: [
            for (var i = 0; i < 3; i++)
              w.GestureDetector(
                key: w.ValueKey<int>(i),
                onTap: () {
                  setState(() => _selectedTab = i);
                  return null;
                },
                child: w.Container(
                  padding: const w.EdgeInsets.symmetric(
                    horizontal: 2,
                    vertical: 0.5,
                  ),
                  color: const BasicColor('#333333'),
                  child: w.Text('Tab $i'),
                ),
              ),
          ],
        ),
        w.Text('Content: Tab $_selectedTab'),
      ],
    );
  }
}

/// Same but WITHOUT vertical padding — control case.
class _NoPaddingTabWidget extends w.StatefulWidget {
  @override
  w.State createState() => _NoPaddingTabWidgetState();
}

class _NoPaddingTabWidgetState extends w.State<_NoPaddingTabWidget> {
  int _selectedTab = 0;

  @override
  w.Widget build(w.BuildContext context) {
    return w.Column(
      children: [
        w.Row(
          gap: 2,
          children: [
            for (var i = 0; i < 3; i++)
              w.GestureDetector(
                key: w.ValueKey<int>(i),
                onTap: () {
                  setState(() => _selectedTab = i);
                  return null;
                },
                child: w.Container(
                  padding: const w.EdgeInsets.symmetric(horizontal: 2),
                  child: w.Text('Tab $i'),
                ),
              ),
          ],
        ),
        w.Text('Content: Tab $_selectedTab'),
      ],
    );
  }
}

/// Container with color but no vertical padding.
class _ColoredTabWidget extends w.StatefulWidget {
  @override
  w.State createState() => _ColoredTabWidgetState();
}

class _ColoredTabWidgetState extends w.State<_ColoredTabWidget> {
  int _selectedTab = 0;

  @override
  w.Widget build(w.BuildContext context) {
    return w.Column(
      children: [
        w.Row(
          gap: 2,
          children: [
            for (var i = 0; i < 3; i++)
              w.GestureDetector(
                key: w.ValueKey<int>(i),
                onTap: () {
                  setState(() => _selectedTab = i);
                  return null;
                },
                child: w.Container(
                  padding: const w.EdgeInsets.symmetric(horizontal: 2),
                  color: const BasicColor('#333333'),
                  child: w.Text('Tab $i'),
                ),
              ),
          ],
        ),
        w.Text('Content: Tab $_selectedTab'),
      ],
    );
  }
}
