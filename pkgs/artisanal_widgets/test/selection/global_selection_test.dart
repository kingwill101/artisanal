import 'dart:convert';

import 'package:artisanal/style.dart' show AnsiColor;
import 'package:artisanal/tui.dart' as tui;
import 'package:artisanal_widgets/selection.dart';
import 'package:artisanal_widgets/testing.dart';
import 'package:test/test.dart';

RegExp _highlightedTextPattern({
  required int foreground,
  required int background,
  required String text,
}) {
  final esc = RegExp.escape('\x1b[');
  final reset = RegExp.escape('\x1b[m');
  final literalText = RegExp.escape(text);
  return RegExp(
    '(?:'
    '$esc[^m]*38;5;$foreground[^m]*48;5;$background[^m]*m$literalText$reset'
    '|$esc[^m]*48;5;$background[^m]*38;5;$foreground[^m]*m$literalText$reset'
    '|$esc[^m]*38;5;$foreground[^m]*m$esc[^m]*48;5;$background[^m]*m$literalText$reset'
    '|$esc[^m]*48;5;$background[^m]*m$esc[^m]*38;5;$foreground[^m]*m$literalText$reset'
    ')',
  );
}

void main() {
  group('Global text selection', () {
    test('drag across two plain Texts selects combined text', () async {
      final tester = WidgetTester(screenWidth: 40, screenHeight: 8);
      addTearDown(tester.dispose);
      await tester.pumpWidget(
        Column(children: [Text('alpha'), Text('beta')]),
        textSelectionMode: TextSelectionMode.global,
      );

      tester.mouseDown(0, 0);
      tester.mouseMove(3, 1);
      tester.mouseUp(3, 1);

      expect(tester.app!.globalSelectedText, 'alpha\nbet');
      expect(
        tester.app!.globalSelectionController!.getSelectedRegisteredText(),
        'alpha\nbet',
      );
    });

    test(
      'drag highlights selected cells with theme highlight colors',
      () async {
        final tester = WidgetTester(screenWidth: 40, screenHeight: 8);
        addTearDown(tester.dispose);
        final theme = Theme.light().copyWith(
          highlight: const AnsiColor(160),
          onHighlight: const AnsiColor(231),
        );
        await tester.pumpWidget(
          ThemeScope(
            theme: theme,
            child: Column(children: [Text('alpha'), Text('beta')]),
          ),
          textSelectionMode: TextSelectionMode.global,
        );
        final before = tester.view;
        expect(before.contains('\x1b['), isFalse);

        tester.mouseDown(0, 0);
        tester.mouseMove(4, 1);
        tester.mouseUp(4, 1);

        final selected = tester.view;
        final alphaHighlight = _highlightedTextPattern(
          foreground: 231,
          background: 160,
          text: 'alpha',
        );
        final betaHighlight = _highlightedTextPattern(
          foreground: 231,
          background: 160,
          text: 'beta',
        );
        expect(alphaHighlight.hasMatch(selected), isTrue);
        expect(betaHighlight.hasMatch(selected), isTrue);
      },
    );

    test('Ctrl+press extends from the existing anchor', () async {
      final tester = WidgetTester(screenWidth: 40, screenHeight: 8);
      addTearDown(tester.dispose);
      await tester.pumpWidget(
        Column(children: [Text('alpha'), Text('beta')]),
        textSelectionMode: TextSelectionMode.global,
      );

      tester.mouseDown(0, 0);
      tester.mouseMove(5, 0);
      tester.mouseUp(5, 0);
      expect(tester.app!.globalSelectedText, 'alpha');

      tester.sendMsg(
        const tui.MouseMsg(
          action: tui.MouseAction.press,
          button: tui.MouseButton.left,
          x: 2,
          y: 1,
          ctrl: true,
        ),
      );
      expect(tester.app!.globalSelectedText, 'alpha\nbe');
      tester.mouseUp(2, 1);
      expect(tester.app!.globalSelectedText, 'alpha\nbe');
    });

    test('press on Button overlapping text activates button only', () async {
      final tester = WidgetTester(screenWidth: 40, screenHeight: 8);
      addTearDown(tester.dispose);
      var pressed = 0;
      await tester.pumpWidget(
        Stack(
          children: [
            Text('background text'),
            Button(
              label: 'Click',
              onPressed: () {
                pressed++;
                return null;
              },
            ),
          ],
        ),
        textSelectionMode: TextSelectionMode.global,
      );

      final loc = tester.locateText('Click');
      expect(loc, isNotNull);
      tester.tapAt(loc!.x + 1, loc.y);

      expect(pressed, 1);
      expect(tester.app!.globalSelectionController!.hasSelection, isFalse);
      expect(tester.app!.globalSelectedText, '');
    });

    test('copy on release emits clipboard command', () async {
      final tester = WidgetTester(screenWidth: 40, screenHeight: 8);
      addTearDown(tester.dispose);
      await tester.pumpWidget(
        Column(children: [Text('alpha'), Text('beta')]),
        textSelectionMode: TextSelectionMode.global,
        copySelectionOnRelease: true,
      );
      tester.clearRendererOutput();

      tester.mouseDown(0, 0);
      tester.mouseMove(4, 1);
      tester.mouseUp(4, 1);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final expected = base64.encode(utf8.encode('alpha\nbeta'));
      expect(tester.terminalOutput.contains(expected), isTrue);
    });

    test('default scopedOnly mode leaves plain Text unselectable', () async {
      final tester = WidgetTester(screenWidth: 40, screenHeight: 8);
      addTearDown(tester.dispose);
      await tester.pumpWidget(Column(children: [Text('alpha'), Text('beta')]));
      final before = tester.view;

      tester.mouseDown(0, 0);
      tester.mouseMove(3, 1);
      tester.mouseUp(3, 1);

      expect(tester.app!.globalSelectionController, isNull);
      expect(tester.view, before);
    });

    test('press elsewhere clears global selection', () async {
      final tester = WidgetTester(screenWidth: 40, screenHeight: 8);
      addTearDown(tester.dispose);
      await tester.pumpWidget(
        Column(children: [Text('alpha'), Text('beta')]),
        textSelectionMode: TextSelectionMode.global,
      );
      tester.mouseDown(0, 0);
      tester.mouseMove(5, 0);
      tester.mouseUp(5, 0);
      expect(tester.app!.globalSelectedText, 'alpha');

      tester.mouseDown(30, 6);
      tester.mouseUp(30, 6);
      expect(tester.app!.globalSelectionController!.hasSelection, isFalse);
    });

    test('SelectionArea shadows global selection inside its subtree', () async {
      final tester = WidgetTester(screenWidth: 40, screenHeight: 8);
      addTearDown(tester.dispose);
      final area = SelectionController();
      await tester.pumpWidget(
        Column(
          children: [
            Text('top'),
            SelectionArea(controller: area, child: SelectableText('inside')),
            Text('bottom'),
          ],
        ),
        textSelectionMode: TextSelectionMode.global,
      );

      tester.mouseDown(0, 1);
      tester.mouseMove(6, 1);
      tester.mouseUp(6, 1);
      expect(area.getSelectedRegisteredText(), 'inside');
      expect(tester.app!.globalSelectionController!.hasSelection, isFalse);
    });

    test('drag across plain Text and RichText selects combined text', () async {
      final tester = WidgetTester(screenWidth: 40, screenHeight: 8);
      addTearDown(tester.dispose);
      await tester.pumpWidget(
        Column(
          children: [
            Text('alpha'),
            RichText(text: const TextSpan(text: 'beta')),
          ],
        ),
        textSelectionMode: TextSelectionMode.global,
      );

      tester.mouseDown(0, 0);
      tester.mouseMove(4, 1);
      tester.mouseUp(4, 1);
      expect(tester.app!.globalSelectedText, 'alpha\nbeta');
    });

    test('global drag tracks text after scrolling', () async {
      final tester = WidgetTester(screenWidth: 40, screenHeight: 3);
      addTearDown(tester.dispose);
      final scroll = WidgetScrollController();
      await tester.pumpWidget(
        SingleChildScrollView(
          controller: scroll,
          child: Column(
            children: [for (var i = 0; i < 10; i++) Text('line$i')],
          ),
        ),
        textSelectionMode: TextSelectionMode.global,
      );
      scroll.jumpTo(5);
      tester.pump();

      tester.mouseDown(0, 0);
      tester.mouseMove(5, 1);
      tester.mouseUp(5, 1);
      expect(tester.app!.globalSelectedText, 'line5\nline6');
    });

    test('scrollbar press claims the drag instead of selecting text', () async {
      final tester = WidgetTester(screenWidth: 20, screenHeight: 5);
      addTearDown(tester.dispose);
      final scroll = WidgetScrollController();
      await tester.pumpWidget(
        Scrollbar(
          controller: scroll,
          child: SingleChildScrollView(
            controller: scroll,
            child: Column(
              children: [for (var i = 0; i < 20; i++) Text('line$i')],
            ),
          ),
        ),
        textSelectionMode: TextSelectionMode.global,
      );
      expect(scroll.offset, 0);
      tester.mouseDown(19, 2);
      tester.mouseMove(19, 4);
      tester.mouseUp(19, 4);
      expect(tester.app!.globalSelectionController!.hasSelection, isFalse);
      expect(scroll.offset, greaterThan(0));
    });

    test(
      'press on TextField focuses it without starting global selection',
      () async {
        final tester = WidgetTester(screenWidth: 40, screenHeight: 6);
        addTearDown(tester.dispose);
        final focus = FocusController();
        await tester.pumpWidget(
          Column(
            children: [
              Text('outside'),
              TextField(focusController: focus, focusId: 'field'),
            ],
          ),
          textSelectionMode: TextSelectionMode.global,
        );

        tester.mouseDown(2, 1);
        tester.mouseMove(4, 1);
        tester.mouseUp(4, 1);

        expect(focus.focusedId, 'field');
        expect(tester.app!.globalSelectionController!.hasSelection, isFalse);
      },
    );

    test('wide character selection snaps to cell boundaries', () async {
      final tester = WidgetTester(screenWidth: 20, screenHeight: 4);
      addTearDown(tester.dispose);
      await tester.pumpWidget(
        Text('你好'),
        textSelectionMode: TextSelectionMode.global,
      );

      tester.mouseDown(0, 0);
      tester.mouseMove(2, 0);
      tester.mouseUp(2, 0);
      expect(tester.app!.globalSelectedText, '你');
      expect(tester.view.contains('\x1b['), isTrue);
    });

    test(
      'direct WidgetApp update returns clipboard command on release',
      () async {
        final app = WidgetApp(
          Column(children: [Text('alpha'), Text('beta')]),
          textSelectionMode: TextSelectionMode.global,
          copySelectionOnRelease: true,
        );
        addTearDown(app.dispose);
        app.view();

        app.update(
          const tui.MouseMsg(
            action: tui.MouseAction.press,
            button: tui.MouseButton.left,
            x: 0,
            y: 0,
          ),
        );
        app.update(
          const tui.MouseMsg(
            action: tui.MouseAction.motion,
            button: tui.MouseButton.left,
            x: 4,
            y: 1,
          ),
        );
        final (_, cmd) = app.update(
          const tui.MouseMsg(
            action: tui.MouseAction.release,
            button: tui.MouseButton.left,
            x: 4,
            y: 1,
          ),
        );
        expect(cmd, isNotNull);
        expect(app.globalSelectedText, 'alpha\nbeta');

        app.clearGlobalSelection();
        expect(app.globalSelectedText, '');
      },
    );

    test(
      'SelectableText joins global selection outside SelectionArea',
      () async {
        final tester = WidgetTester(screenWidth: 40, screenHeight: 8);
        addTearDown(tester.dispose);
        await tester.pumpWidget(
          Column(children: [SelectableText('alpha'), Text('beta')]),
          textSelectionMode: TextSelectionMode.global,
        );

        tester.mouseDown(0, 0);
        tester.mouseMove(4, 1);
        tester.mouseUp(4, 1);
        expect(tester.app!.globalSelectedText, 'alpha\nbeta');
      },
    );

    test(
      'SelectableText with explicit controller keeps scoped selection',
      () async {
        final tester = WidgetTester(screenWidth: 40, screenHeight: 8);
        addTearDown(tester.dispose);
        final controller = SelectionController();
        await tester.pumpWidget(
          Column(
            children: [
              SelectableText('alpha', controller: controller),
              Text('beta'),
            ],
          ),
          textSelectionMode: TextSelectionMode.global,
        );

        tester.mouseDown(0, 0);
        tester.mouseMove(5, 0);
        tester.mouseUp(5, 0);
        expect(controller.hasSelection, isTrue);
        expect(tester.app!.globalSelectionController!.hasSelection, isFalse);
      },
    );

    test('disabled mode suppresses existing selection surfaces', () async {
      final tester = WidgetTester(screenWidth: 40, screenHeight: 8);
      addTearDown(tester.dispose);
      final controller = SelectionController();
      await tester.pumpWidget(
        SelectableText('alpha', controller: controller),
        textSelectionMode: TextSelectionMode.disabled,
      );

      tester.mouseDown(0, 0);
      tester.mouseMove(4, 0);
      tester.mouseUp(4, 0);
      expect(controller.hasSelection, isFalse);
    });

    test('clipped viewport rows are not part of global selection', () async {
      final tester = WidgetTester(screenWidth: 20, screenHeight: 4);
      addTearDown(tester.dispose);
      await tester.pumpWidget(
        Column(
          children: [
            SizedBox(
              height: 1,
              child: SingleChildScrollView(child: Text('A\nHIDDEN')),
            ),
            Text('footer'),
          ],
        ),
        textSelectionMode: TextSelectionMode.global,
      );

      tester.mouseDown(0, 1);
      tester.mouseMove(6, 1);
      tester.mouseUp(6, 1);
      expect(tester.app!.globalSelectedText, 'footer');

      tester.mouseDown(0, 0);
      tester.mouseMove(6, 1);
      tester.mouseUp(6, 1);
      expect(tester.app!.globalSelectedText, 'A\nfooter');
    });

    test('overlapping Stack text only selects the top text', () async {
      final tester = WidgetTester(screenWidth: 20, screenHeight: 4);
      addTearDown(tester.dispose);
      await tester.pumpWidget(
        Stack(children: [Text('hidden'), Text('shown!')]),
        textSelectionMode: TextSelectionMode.global,
      );

      tester.mouseDown(0, 0);
      tester.mouseMove(6, 0);
      tester.mouseUp(6, 0);
      expect(tester.app!.globalSelectedText, 'shown!');
    });

    test('auto-hidden scrollbar does not claim text presses', () async {
      final tester = WidgetTester(screenWidth: 20, screenHeight: 4);
      addTearDown(tester.dispose);
      final scroll = WidgetScrollController();
      await tester.pumpWidget(
        SizedBox(
          width: 5,
          child: Scrollbar(
            controller: scroll,
            child: SingleChildScrollView(
              controller: scroll,
              child: Text('hello'),
            ),
          ),
        ),
        textSelectionMode: TextSelectionMode.global,
      );

      tester.mouseDown(4, 0);
      tester.mouseMove(5, 0);
      tester.mouseUp(5, 0);
      expect(tester.app!.globalSelectedText, 'o');
    });

    test('disabled mode suppresses scroll selection handlers', () async {
      final tester = WidgetTester(screenWidth: 20, screenHeight: 8);
      addTearDown(tester.dispose);
      final viewScroll = WidgetScrollController();
      final singleScroll = WidgetScrollController();
      final listScroll = WidgetScrollController();
      final viewport = ViewportController();
      await tester.pumpWidget(
        Column(
          children: [
            SizedBox(
              height: 1,
              child: ScrollView(
                controller: viewScroll,
                enableSelection: true,
                child: Text('alpha'),
              ),
            ),
            SizedBox(
              height: 1,
              child: SingleChildScrollView(
                controller: singleScroll,
                enableSelection: true,
                child: Text('beta'),
              ),
            ),
            SizedBox(
              height: 1,
              child: VirtualListView(
                controller: listScroll,
                enableSelection: true,
                children: [Text('gamma')],
              ),
            ),
            Viewport(
              controller: viewport,
              content: 'delta',
              height: 1,
              enableSelection: true,
            ),
          ],
        ),
        textSelectionMode: TextSelectionMode.disabled,
      );

      for (var y = 0; y < 4; y++) {
        tester.mouseDown(0, y);
        tester.mouseMove(5, y);
        tester.mouseUp(5, y);
      }
      expect(viewScroll.hasSelection, isFalse);
      expect(singleScroll.hasSelection, isFalse);
      expect(listScroll.hasSelection, isFalse);
      expect(viewport.model.selectionStart, isNull);
      expect(viewport.model.selectionEnd, isNull);
    });

    test(
      'enabled selection scroll views keep their selection ownership',
      () async {
        final tester = WidgetTester(screenWidth: 40, screenHeight: 6);
        addTearDown(tester.dispose);
        final singleScroll = WidgetScrollController();
        final listScroll = WidgetScrollController();
        await tester.pumpWidget(
          Column(
            children: [
              SizedBox(
                height: 1,
                child: SingleChildScrollView(
                  controller: singleScroll,
                  enableSelection: true,
                  child: Text('alpha'),
                ),
              ),
              SizedBox(
                height: 1,
                child: VirtualListView(
                  controller: listScroll,
                  enableSelection: true,
                  children: [Text('beta')],
                ),
              ),
            ],
          ),
          textSelectionMode: TextSelectionMode.global,
        );

        tester.mouseDown(0, 0);
        tester.mouseMove(5, 0);
        tester.mouseUp(5, 0);
        expect(singleScroll.hasSelection, isTrue);
        expect(tester.app!.globalSelectionController!.hasSelection, isFalse);

        tester.mouseDown(0, 1);
        tester.mouseMove(4, 1);
        tester.mouseUp(4, 1);
        expect(listScroll.hasSelection, isTrue);
        expect(tester.app!.globalSelectionController!.hasSelection, isFalse);
      },
    );

    test('SelectableText callbacks fire for global selection', () async {
      final tester = WidgetTester(screenWidth: 40, screenHeight: 4);
      addTearDown(tester.dispose);
      final changes = <String>[];
      final ends = <String>[];
      await tester.pumpWidget(
        Column(
          children: [
            SelectableText(
              'alpha',
              onSelectionChanged: changes.add,
              onSelectionEnd: ends.add,
            ),
            Text('beta'),
          ],
        ),
        textSelectionMode: TextSelectionMode.global,
      );

      tester.mouseDown(0, 0);
      tester.mouseMove(4, 1);
      tester.mouseUp(4, 1);
      expect(changes, isNotEmpty);
      expect(changes.last, 'alpha');
      expect(ends, ['alpha']);
    });

    test('Ctrl+C copies the global selection', () async {
      final tester = WidgetTester(screenWidth: 40, screenHeight: 4);
      addTearDown(tester.dispose);
      await tester.pumpWidget(
        Column(children: [Text('alpha'), Text('beta')]),
        textSelectionMode: TextSelectionMode.global,
      );
      tester.mouseDown(0, 0);
      tester.mouseMove(5, 0);
      tester.mouseUp(5, 0);
      tester.clearRendererOutput();

      tester.sendMsg(tui.KeyMsg(tui.Key.char('c', ctrl: true)));
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final expected = base64.encode(utf8.encode('alpha'));
      expect(tester.terminalOutput.contains(expected), isTrue);
    });

    test('Ctrl+C does not steal from a focused TextField', () async {
      final tester = WidgetTester(screenWidth: 40, screenHeight: 4);
      addTearDown(tester.dispose);
      final focus = FocusController();
      await tester.pumpWidget(
        Column(
          children: [
            Text('alpha'),
            TextField(focusController: focus, focusId: 'field'),
          ],
        ),
        textSelectionMode: TextSelectionMode.global,
      );
      focus.requestFocus('field');
      tester.pump();
      final ctrl = tester.app!.globalSelectionController!;
      ctrl.beginGlobalDragSelection((x: 0, y: 0));
      ctrl.updateGlobalDragSelection((x: 5, y: 0));
      ctrl.finishGlobalDragSelection();
      tester.pump();
      tester.clearRendererOutput();

      tester.sendMsg(tui.KeyMsg(tui.Key.char('c', ctrl: true)));
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final expected = base64.encode(utf8.encode('alpha'));
      expect(tester.terminalOutput.contains(expected), isFalse);
    });

    test('double-click selects a word after a wide character', () async {
      final tester = WidgetTester(screenWidth: 20, screenHeight: 4);
      addTearDown(tester.dispose);
      await tester.pumpWidget(
        Text('你 a'),
        textSelectionMode: TextSelectionMode.global,
      );

      tester.mouseDown(3, 0);
      tester.mouseUp(3, 0);
      tester.mouseDown(3, 0);
      tester.mouseUp(3, 0);
      expect(tester.app!.globalSelectedText, 'a');
    });

    test('textSelectionMode can switch at runtime', () async {
      final tester = WidgetTester(screenWidth: 40, screenHeight: 6);
      addTearDown(tester.dispose);
      await tester.pumpWidget(Column(children: [Text('alpha'), Text('beta')]));
      expect(tester.app!.textSelectionMode, TextSelectionMode.scopedOnly);
      expect(tester.app!.globalSelectionController, isNull);

      tester.app!.textSelectionMode = TextSelectionMode.global;
      tester.pump();
      expect(tester.app!.textSelectionMode, TextSelectionMode.global);
      expect(tester.app!.globalSelectionController, isNotNull);

      tester.mouseDown(0, 0);
      tester.mouseMove(5, 0);
      tester.mouseUp(5, 0);
      expect(tester.app!.globalSelectedText, 'alpha');

      tester.app!.textSelectionMode = TextSelectionMode.disabled;
      tester.pump();
      expect(tester.app!.textSelectionMode, TextSelectionMode.disabled);
      expect(tester.app!.globalSelectionController, isNull);
      expect(tester.app!.globalSelectedText, '');

      tester.mouseDown(0, 0);
      tester.mouseMove(5, 0);
      tester.mouseUp(5, 0);
      expect(tester.app!.globalSelectedText, '');

      tester.app!.textSelectionMode = TextSelectionMode.global;
      tester.pump();
      expect(tester.app!.globalSelectedText, '');
    });
  });
}
