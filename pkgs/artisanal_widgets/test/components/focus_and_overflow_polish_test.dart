/// Cross-cutting polish regressions: keyboard focus must render
/// differently from mouse hover (without moving content), tap-only rows
/// (ListTile/Accordion headers) must activate from the keyboard, and
/// label-based bars must ellipsize instead of clipping at narrow widths.
library;

import 'package:artisanal/artisanal.dart';
import 'package:artisanal/bubbles.dart' show TextInputModel;
import 'package:artisanal/tui.dart' show Cmd, Key, KeyMsg;
import 'package:artisanal_widgets/artisanal_widgets.dart' hide Key;
import 'package:test/test.dart';

/// Hover, then keyboard-focus [id]; focus must differ from hover, keep
/// [label] in place, and clearing focus must restore the hover frame.
Future<void> expectFocusDistinctFromHover(
  WidgetTester tester,
  FocusController focus,
  String id,
  String label,
) async {
  final idle = tester.view;
  final at = tester.locateText(label);
  expect(at, isNotNull);

  tester.mouseMove(at!.x, at.y);
  final hover = tester.view;
  expect(hover, isNot(idle), reason: 'hover should change rendering');

  focus.requestFocus(id);
  tester.pump();
  expect(tester.view, isNot(hover), reason: 'focus must differ from hover');
  expect(tester.locateText(label), at, reason: 'focus must not move content');

  focus.clearFocus();
  tester.pump();
  expect(tester.view, hover, reason: 'clearing focus restores hover frame');
}

String plain(String view) => view.replaceAll(RegExp(r'\x1B\[[0-9;]*m'), '');

void main() {
  group('focus indicator distinct from hover', () {
    test('Checkbox underlines the box when focused', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      final focus = FocusController();
      await tester.pumpWidget(
        Checkbox(
          value: false,
          label: Text('Accept terms'),
          onChanged: (_) => null,
          focusController: focus,
          focusId: 'agree',
        ),
      );
      await expectFocusDistinctFromHover(
        tester,
        focus,
        'agree',
        'Accept terms',
      );
    });

    test('Radio underlines the mark when focused', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      final focus = FocusController();
      await tester.pumpWidget(
        Radio<int>(
          value: 1,
          groupValue: 2,
          label: Text('Option B'),
          onChanged: (_) => null,
          focusController: focus,
          focusId: 'opt-b',
        ),
      );
      await expectFocusDistinctFromHover(tester, focus, 'opt-b', 'Option B');
    });

    test('Switch underlines the toggle when focused', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      final focus = FocusController();
      await tester.pumpWidget(
        Switch(
          value: false,
          label: Text('Wi-Fi'),
          onChanged: (_) => null,
          focusController: focus,
          focusId: 'wifi',
        ),
      );
      await expectFocusDistinctFromHover(tester, focus, 'wifi', 'Wi-Fi');
    });

    test('InputChip underlines the label when focused', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      final focus = FocusController();
      await tester.pumpWidget(
        InputChip(
          label: Text('dart'),
          onPressed: () => null,
          focusController: focus,
          focusId: 'chip',
        ),
      );
      await expectFocusDistinctFromHover(tester, focus, 'chip', 'dart');
    });

    test('Slider underlines the thumb when focused', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      final focus = FocusController();
      await tester.pumpWidget(
        Slider(
          value: 0.5,
          label: 'Level',
          width: 10,
          onChanged: (_) => null,
          focusController: focus,
          focusId: 'level',
        ),
      );
      await expectFocusDistinctFromHover(tester, focus, 'level', 'Level');
    });
  });

  group('keyboard activation for tap-only rows', () {
    test('ListTile activates with Enter and Space when focused', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      final focus = FocusController();
      var taps = 0;
      await tester.pumpWidget(
        ListTile(
          title: 'Settings',
          onTap: () {
            taps++;
            return null;
          },
          focusController: focus,
          focusId: 'settings-tile',
        ),
      );
      final idle = tester.view;
      final at = tester.locateText('Settings');

      focus.requestFocus('settings-tile');
      tester.pump();
      expect(tester.view, isNot(idle), reason: 'focus should be visible');
      expect(tester.locateText('Settings'), at);

      tester.sendSpecialKey(KeyType.enter);
      expect(taps, 1);
      tester.sendSpecialKey(KeyType.space);
      expect(taps, 2);
    });

    test('Accordion header toggles with Enter when focused', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      final focus = FocusController();
      await tester.pumpWidget(
        _AccordionHost(focus: focus),
        width: 80,
        height: 20,
      );
      expect(tester.find.text('Body text'), isFalse);

      focus.requestFocus('accordion-header');
      tester.pump();
      tester.sendSpecialKey(KeyType.enter);
      expect(tester.find.text('Body text'), isTrue);

      tester.sendSpecialKey(KeyType.enter);
      expect(tester.find.text('Body text'), isFalse);
    });
  });

  group('Tab focus traversal', () {
    test('Tab advances focus and Shift+Tab goes back', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      final focus = FocusController();
      await tester.pumpWidget(
        FocusScope(
          controller: focus,
          child: Column(
            children: [
              Focusable(focusId: 'a', child: Text('Alpha')),
              Focusable(focusId: 'b', child: Text('Beta')),
              Focusable(focusId: 'c', child: Text('Gamma')),
            ],
          ),
        ),
      );
      focus.requestFocus('a');
      tester.pump();

      tester.sendSpecialKey(KeyType.tab);
      expect(focus.focusedId, 'b');
      tester.sendSpecialKey(KeyType.tab);
      expect(focus.focusedId, 'c');
      tester.sendMsg(KeyMsg(const Key(KeyType.tab, shift: true)));
      expect(focus.focusedId, 'b');
    });

    test('a focused widget that consumes Tab keeps it', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      final focus = FocusController();
      await tester.pumpWidget(
        FocusScope(
          controller: focus,
          child: Column(
            children: [
              Focusable(
                focusId: 'a',
                onKey: (msg) => msg.key.type == KeyType.tab ? Cmd.none() : null,
                child: Text('Alpha'),
              ),
              Focusable(focusId: 'b', child: Text('Beta')),
            ],
          ),
        ),
      );
      focus.requestFocus('a');
      tester.pump();

      tester.sendSpecialKey(KeyType.tab);
      expect(focus.focusedId, 'a');
    });
  });

  group('narrow width ellipsizing', () {
    test('Tabs ellipsize labels instead of clipping whole tabs', () async {
      final tester = WidgetTester(screenWidth: 32, screenHeight: 10);
      addTearDown(tester.dispose);
      await tester.pumpWidget(
        Tabs(
          tabs: const [
            TabItem('Layout'),
            TabItem('Theme'),
            TabItem('Stack'),
            TabItem('Components'),
            TabItem('Settings'),
          ],
          index: 3,
          onChanged: (_) => null,
        ),
      );
      final view = plain(tester.view);
      expect(view, contains('Co…'));
      expect(view, contains('Se…'));
      expect(view, isNot(contains('Settings')));
    });

    test('Breadcrumbs collapse middle items at narrow widths', () async {
      final tester = WidgetTester(screenWidth: 32, screenHeight: 10);
      addTearDown(tester.dispose);
      await tester.pumpWidget(
        Breadcrumbs(
          items: const [
            BreadcrumbItem('home'),
            BreadcrumbItem('projects'),
            BreadcrumbItem('artisanal'),
            BreadcrumbItem('lib'),
            BreadcrumbItem('src'),
            BreadcrumbItem('widgets'),
          ],
        ),
      );
      expect(tester.view, contains('home'));
      expect(tester.view, contains('widgets'));
      expect(tester.view, contains('…'));
      expect(tester.view, isNot(contains('projects')));
    });

    test('StatusBar ellipsizes text items to fit', () async {
      final tester = WidgetTester(screenWidth: 32, screenHeight: 10);
      addTearDown(tester.dispose);
      await tester.pumpWidget(
        StatusBar(
          items: [
            Text('main'),
            Text('Ln 12, Col 34'),
            Text('UTF-8'),
            Text('branch feature/long-name'),
          ],
        ),
      );
      final view = plain(tester.view);
      expect(view, contains('main'));
      expect(view, contains('branc…'));
      expect(view, isNot(contains('feature')));
      for (final line in view.split('\n')) {
        expect(line.length, lessThanOrEqualTo(32), reason: line);
      }
    });
  });

  group('disabled rendering', () {
    test('disabled Accordion header dims', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      await tester.pumpWidget(
        Accordion(
          title: 'Advanced',
          enabled: false,
          onChanged: (_) => null,
          child: Text('x'),
        ),
      );
      final disabled = tester.view;
      await tester.pumpWidget(
        Accordion(title: 'Advanced', onChanged: (_) => null, child: Text('x')),
      );
      expect(tester.view, isNot(disabled));
    });

    test('disabled breadcrumb item dims', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      await tester.pumpWidget(
        Breadcrumbs(
          items: const [
            BreadcrumbItem('home'),
            BreadcrumbItem('secret', enabled: false),
            BreadcrumbItem('end'),
          ],
        ),
      );
      final disabled = tester.view;
      await tester.pumpWidget(
        Breadcrumbs(
          items: const [
            BreadcrumbItem('home'),
            BreadcrumbItem('secret'),
            BreadcrumbItem('end'),
          ],
        ),
      );
      expect(tester.view, isNot(disabled));
    });
  });

  group('PopupMenuButton scrolling', () {
    List<PopupMenuItem<String>> items(int n) => [
      for (var i = 0; i < n; i++)
        PopupMenuItem(value: 'v$i', child: Text('Item $i')),
    ];

    test('highlighted item stays on screen in a tall menu', () async {
      final tester = WidgetTester(
        screenWidth: 40,
        screenHeight: 12,
        enableRenderer: true,
        enableNativeFrameCapture: true,
        altScreen: true,
      );
      addTearDown(tester.dispose);
      String? selected;
      await tester.pumpWidget(
        PopupMenuButton<String>(
          items: items(15),
          onSelected: (v) {
            selected = v;
            return null;
          },
        ),
      );
      String frame() => tester.latestNativeFrame!.plainText;

      tester.tap(tester.find.textLocation('Menu'));
      expect(frame(), contains('Item 0'));
      expect(frame(), isNot(contains('Item 14')));

      for (var i = 0; i < 14; i++) {
        tester.sendSpecialKey(KeyType.down);
      }
      expect(frame(), contains('Item 14'));
      expect(frame(), isNot(contains('Item 0')));

      tester.sendSpecialKey(KeyType.enter);
      expect(selected, 'v14');
    });

    test('wheel scrolls the open menu', () async {
      final tester = WidgetTester(
        screenWidth: 40,
        screenHeight: 12,
        enableRenderer: true,
        enableNativeFrameCapture: true,
        altScreen: true,
      );
      addTearDown(tester.dispose);
      await tester.pumpWidget(
        PopupMenuButton<String>(items: items(15), onSelected: (_) => null),
      );
      String frame() => tester.latestNativeFrame!.plainText;

      tester.tap(tester.find.textLocation('Menu'));
      expect(frame(), contains('Item 0'));

      tester.mouseWheel(3, 3, 4);
      expect(frame(), isNot(contains('Item 0')));

      tester.mouseWheel(3, 3, -10);
      expect(frame(), contains('Item 0'));
    });

    test('menuMaxHeight caps the visible menu', () async {
      final tester = WidgetTester(
        screenWidth: 40,
        screenHeight: 24,
        enableRenderer: true,
        enableNativeFrameCapture: true,
        altScreen: true,
      );
      addTearDown(tester.dispose);
      String? selected;
      await tester.pumpWidget(
        PopupMenuButton<String>(
          items: items(15),
          menuMaxHeight: 8,
          onSelected: (v) {
            selected = v;
            return null;
          },
        ),
      );
      String frame() => tester.latestNativeFrame!.plainText;

      tester.tap(tester.find.textLocation('Menu'));
      expect(frame(), contains('Item 0'));
      expect(frame(), isNot(contains('Item 9')));

      for (var i = 0; i < 5; i++) {
        tester.sendSpecialKey(KeyType.down);
      }
      tester.sendSpecialKey(KeyType.enter);
      expect(selected, 'v5');
    });
  });

  group('round-5 polish', () {
    test('ListTile with a widget title shows focus', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      final focus = FocusController();
      await tester.pumpWidget(
        ListTile(
          title: Text('Rich title'),
          onTap: () => null,
          focusController: focus,
          focusId: 'rich-tile',
        ),
      );
      final idle = tester.view;
      final at = tester.locateText('Rich title');
      focus.requestFocus('rich-tile');
      tester.pump();
      expect(tester.view, isNot(idle));
      expect(tester.locateText('Rich title'), at);
    });

    test('selected ListTile with widget title shows focus', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      final focus = FocusController();
      await tester.pumpWidget(
        ListTile(
          title: Text('Rich title'),
          selected: true,
          onTap: () => null,
          focusController: focus,
          focusId: 'sel-rich-tile',
        ),
      );
      final idle = tester.view;
      focus.requestFocus('sel-rich-tile');
      tester.pump();
      expect(tester.view, isNot(idle));
    });

    test('ListTile does not activate when nested button focused', () async {
      final tester = WidgetTester(screenWidth: 60, screenHeight: 10);
      addTearDown(tester.dispose);
      final focus = FocusController();
      var tileTaps = 0;
      var buttonPresses = 0;
      await tester.pumpWidget(
        FocusScope(
          controller: focus,
          child: ListTile(
            title: 'Row',
            focusController: focus,
            focusId: 'tile',
            onTap: () {
              tileTaps++;
              return null;
            },
            trailing: Button(
              label: 'Act',
              focusController: focus,
              focusId: 'act',
              onPressed: () {
                buttonPresses++;
                return null;
              },
            ),
          ),
        ),
      );
      focus.requestFocus('act');
      tester.pump();
      tester.sendSpecialKey(KeyType.enter);
      expect(buttonPresses, 1);
      expect(tileTaps, 0, reason: 'nested activation must not fire the row');
      focus.requestFocus('tile');
      tester.pump();
      tester.sendSpecialKey(KeyType.enter);
      expect(tileTaps, 1, reason: 'primary row focus still activates');
      expect(buttonPresses, 1);
    });

    test('Select cycles with arrow keys when focused', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      await tester.pumpWidget(_SelectHost());
      expect(tester.view, contains('Alpha'));

      tester.sendSpecialKey(KeyType.right);
      expect(tester.view, contains('Beta'));
      tester.sendSpecialKey(KeyType.down);
      expect(tester.view, contains('Gamma'));
      tester.sendSpecialKey(KeyType.left);
      expect(tester.view, contains('Beta'));
      tester.sendSpecialKey(KeyType.enter);
      expect(tester.view, contains('Gamma'));
    });

    test('Tooltip wraps long messages to the viewport', () async {
      final tester = WidgetTester(
        screenWidth: 40,
        screenHeight: 12,
        enableRenderer: true,
        enableNativeFrameCapture: true,
        altScreen: true,
      );
      addTearDown(tester.dispose);
      await tester.pumpWidget(
        Overlay(
          initialEntries: [
            OverlayEntry(
              builder: (_) => Column(
                children: [
                  Row(
                    children: [
                      Spacer(),
                      Tooltip(
                        message: 'This is a fairly long tooltip message that should wrap or clamp',
                        child: Text('hover'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      );
      final loc = tester.locateText('hover')!;
      tester.mouseMove(loc.x, loc.y);
      final frame = tester.latestNativeFrame!.plainText;
      expect(frame, contains('This is a fairly long tooltip'));
      expect(frame, contains('message that should wrap or clamp'));
    });

    test('DataTable shrinks columns to fit narrow widths', () async {
      final tester = WidgetTester(screenWidth: 32, screenHeight: 12);
      addTearDown(tester.dispose);
      await tester.pumpWidget(
        DataTable(
          columns: const ['Name', 'Description', 'Status'],
          rows: const [
            ['alpha-service', 'Primary backend deployment', 'healthy'],
            ['beta-worker', 'Background job processor', 'degraded'],
          ],
        ),
      );
      final plain = tester.view.replaceAll(RegExp(r'\x1B\[[0-9;]*m'), '');
      for (final line in plain.split('\n')) {
        expect(line.length, lessThanOrEqualTo(32), reason: line);
      }
      expect(plain, contains('…'));
      expect(plain, contains('alpha-'));
    });

    test('ResizableSplitView separator resizes with the keyboard', () async {
      final tester = WidgetTester(screenWidth: 60, screenHeight: 10);
      addTearDown(tester.dispose);
      final changes = <int>[];
      await tester.pumpWidget(
        ResizableSplitView(
          initialFirstExtent: 10,
          autofocus: true,
          onChanged: changes.add,
          first: Text('First pane'),
          second: Text('Second pane'),
        ),
      );
      expect(tester.locateText('│')!.x, 10);

      tester.sendSpecialKey(KeyType.right);
      tester.sendSpecialKey(KeyType.right);
      tester.sendSpecialKey(KeyType.right);
      expect(changes, [11, 12, 13]);
      expect(tester.locateText('│')!.x, 13);

      tester.sendMsg(KeyMsg(const Key(KeyType.right, shift: true)));
      expect(changes.last, 18);

      tester.sendSpecialKey(KeyType.left);
      expect(changes.last, 17);

      tester.sendSpecialKey(KeyType.home);
      expect(changes.last, 8);
    });

    test('StepIndicator wraps long labels at narrow widths', () async {
      final tester = WidgetTester(screenWidth: 32, screenHeight: 12);
      addTearDown(tester.dispose);
      await tester.pumpWidget(
        StepIndicator(
          steps: const [
            StepItem(
              label: 'Configure the production deployment pipeline',
              status: StepStatus.active,
            ),
            StepItem(label: 'Deploy', status: StepStatus.pending),
          ],
        ),
      );
      final plain = tester.view.replaceAll(RegExp(r'\x1B\[[0-9;]*m'), '');
      expect(plain, contains('pipeline'));
      for (final line in plain.split('\n')) {
        expect(line.length, lessThanOrEqualTo(32), reason: line);
      }
    });

    test('ChoiceChip focusId passthrough focuses the chip', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      final focus = FocusController();
      await tester.pumpWidget(
        ChoiceChip(
          label: Text('Dark'),
          selected: false,
          onSelected: (_) => null,
          focusController: focus,
          focusId: 'dark-chip',
        ),
      );
      final idle = tester.view;
      focus.requestFocus('dark-chip');
      tester.pump();
      expect(focus.focusedId, 'dark-chip');
      expect(tester.view, isNot(idle));
    });

    test('AccentPanel header toggles with Enter when focused', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      bool? toggledTo;
      await tester.pumpWidget(
        AccentPanel(
          title: 'Details',
          expanded: false,
          autofocus: true,
          onExpandChanged: (value) {
            toggledTo = value;
            return null;
          },
          child: Text('Body'),
        ),
      );
      tester.sendSpecialKey(KeyType.enter);
      expect(toggledTo, isTrue);
    });

    test('ActionButton activates from the keyboard when focused', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      var taps = 0;
      await tester.pumpWidget(
        ActionButton(
          label: 'Allow once',
          onTap: () {
            taps++;
            return null;
          },
        ),
      );
      final idle = tester.view;
      await tester.pumpWidget(
        ActionButton(
          label: 'Allow once',
          autofocus: true,
          onTap: () {
            taps++;
            return null;
          },
        ),
      );
      expect(tester.view, isNot(idle), reason: 'focus should be visible');
      tester.sendSpecialKey(KeyType.enter);
      expect(taps, 1);
      tester.sendSpecialKey(KeyType.space);
      expect(taps, 2);
    });

    test('MetricDisplay stacks label over value when narrow', () async {
      final tester = WidgetTester(screenWidth: 32, screenHeight: 12);
      addTearDown(tester.dispose);
      await tester.pumpWidget(
        MetricDisplay(
          label: 'Throughput (requests per second)',
          value: '1,284,203',
          unit: 'req/s',
        ),
      );
      final plain = tester.view.replaceAll(RegExp(r'\x1B\[[0-9;]*m'), '');
      expect(plain, contains('Throughput'));
      expect(plain, contains('1,284,203'));
      for (final line in plain.split('\n')) {
        expect(line.length, lessThanOrEqualTo(32), reason: line);
      }
    });

    test(
      'TextField shows suggestions when only suggestions are passed',
      () async {
        final tester = WidgetTester(screenWidth: 40, screenHeight: 10);
        addTearDown(tester.dispose);
        await tester.pumpWidget(
          TextField(
            placeholder: 'Search',
            autofocus: true,
            suggestions: const ['alpha-service', 'beta-worker'],
          ),
        );
        tester.typeText('a');
        expect(plain(tester.view), contains('alpha-service'));
      },
    );

    test('SubagentRow opens with the keyboard when focused', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      var opens = 0;
      await tester.pumpWidget(
        SubagentRow(title: 'Refactor auth middleware', onOpen: () => opens++),
      );
      final idle = tester.view;
      await tester.pumpWidget(
        SubagentRow(
          title: 'Refactor auth middleware',
          autofocus: true,
          onOpen: () => opens++,
        ),
      );
      expect(tester.view, isNot(idle), reason: 'focus should be visible');
      tester.sendSpecialKey(KeyType.enter);
      expect(opens, 1);
      tester.sendSpecialKey(KeyType.space);
      expect(opens, 2);
    });

    test(
      'TextField refreshes completion when suggestion selection moves',
      () async {
        final tester = WidgetTester(screenWidth: 40, screenHeight: 10);
        addTearDown(tester.dispose);
        await tester.pumpWidget(
          TextField(autofocus: true, suggestions: const ['alpha', 'alpine']),
        );
        tester.typeText('a');
        expect(plain(tester.view), contains('lpha'));

        tester.sendSpecialKey(KeyType.down);
        expect(plain(tester.view), contains('lpine'));
        expect(plain(tester.view), isNot(contains('lpha')));
      },
    );

    test('TextField completes for a prefilled value without typing', () async {
      final tester = WidgetTester(screenWidth: 40, screenHeight: 10);
      addTearDown(tester.dispose);
      await tester.pumpWidget(
        TextField(
          controller: TextFieldController()..text = 'a',
          autofocus: true,
          suggestions: const ['alpha', 'alpine'],
        ),
      );
      expect(plain(tester.view), contains('alpha'));
    });

    test(
      'Slider arrows change the value without scrolling ancestors',
      () async {
        final tester = WidgetTester(screenWidth: 60, screenHeight: 12);
        addTearDown(tester.dispose);
        final scroll = WidgetScrollController();
        var sliderValue = 0.5;
        await tester.pumpWidget(
          SingleChildScrollView(
            controller: scroll,
            handleKeys: true,
            child: Column(
              children: [
                for (var i = 0; i < 30; i++) Text('Filler line $i'),
                _SliderHost(onValueChanged: (value) => sliderValue = value),
              ],
            ),
          ),
        );
        // Content taller than the viewport: the ancestor really could
        // scroll on Down if the slider let the key propagate. The
        // slider is autofocused in the host; a tap would also set the
        // value by position, which is not what this test is about.
        expect(scroll.maxOffset, greaterThan(0));
        tester.sendSpecialKey(KeyType.down);
        expect(sliderValue, lessThan(0.5));
        expect(scroll.offset, 0);
      },
    );

    test('Select arrows propagate when the value cannot change', () async {
      final tester = WidgetTester(screenWidth: 60, screenHeight: 12);
      addTearDown(tester.dispose);
      final scroll = WidgetScrollController();
      var calls = 0;
      await tester.pumpWidget(
        SingleChildScrollView(
          controller: scroll,
          handleKeys: true,
          child: Column(
            children: [
              Select<String>(
                options: const [
                  SelectOption(label: 'Only', value: 'Only'),
                  SelectOption(label: 'Off', value: 'Off', enabled: false),
                ],
                value: 'Only',
                autofocus: true,
                onChanged: (_) {
                  calls++;
                  return null;
                },
              ),
              for (var i = 0; i < 30; i++) Text('Filler line $i'),
            ],
          ),
        ),
      );
      expect(scroll.maxOffset, greaterThan(0));
      tester.sendSpecialKey(KeyType.down);
      expect(calls, 0, reason: 'unchanged selection must not re-fire');
      expect(scroll.offset, greaterThan(0), reason: 'arrow propagates');
    });

    test('Tab skips disabled focusables', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      final focus = FocusController();
      await tester.pumpWidget(
        FocusScope(
          controller: focus,
          child: Column(
            children: [
              Focusable(focusId: 'a', child: Text('A')),
              Focusable(focusId: 'b', enabled: false, child: Text('B')),
              Focusable(focusId: 'c', child: Text('C')),
            ],
          ),
        ),
      );
      focus.requestFocus('a');
      tester.pump();
      tester.sendSpecialKey(KeyType.tab);
      expect(focus.focusedId, 'c');
      tester.sendMsg(KeyMsg(const Key(KeyType.tab, shift: true)));
      expect(focus.focusedId, 'a');
    });

    test('disabled parent keeps trap ancestry for enabled child', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      final focus = FocusController();
      final parentEnabled = ValueNotifier<bool>(false);
      addTearDown(parentEnabled.dispose);
      await tester.pumpWidget(
        FocusScope(
          controller: focus,
          isTrapped: true,
          child: Column(
            children: [
              ValueListenableBuilder<bool>(
                valueListenable: parentEnabled,
                builder: (context, enabled, _) => Focusable(
                  focusId: 'parent',
                  controller: focus,
                  enabled: enabled,
                  child: Column(
                    children: [
                      Text('parent'),
                      Focusable(
                        focusId: 'child',
                        controller: focus,
                        child: Text('child'),
                      ),
                    ],
                  ),
                ),
              ),
              Focusable(focusId: 'sib', controller: focus, child: Text('sib')),
            ],
          ),
        ),
      );
      // Parent disabled at mount: the enabled child stays reachable
      // inside the trap (ancestry kept, navigation membership removed).
      focus.requestFocus('child');
      expect(focus.focusedId, 'child');
      tester.sendSpecialKey(KeyType.tab);
      expect(focus.focusedId, 'sib');
      // Disable after mount, then re-enable: child stays reachable.
      parentEnabled.value = true;
      tester.pump();
      parentEnabled.value = false;
      tester.pump();
      focus.requestFocus('child');
      expect(focus.focusedId, 'child');
      parentEnabled.value = true;
      tester.pump();
      focus.requestFocus('child');
      expect(focus.focusedId, 'child');
    });

    test('Tab recovers after focused node disable and re-enable', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      final focus = FocusController();
      final aEnabled = ValueNotifier<bool>(true);
      addTearDown(aEnabled.dispose);
      await tester.pumpWidget(
        FocusScope(
          controller: focus,
          child: Column(
            children: [
              ValueListenableBuilder<bool>(
                valueListenable: aEnabled,
                builder: (context, enabled, _) => Focusable(
                  focusId: 'a',
                  controller: focus,
                  enabled: enabled,
                  child: Text('A'),
                ),
              ),
              Focusable(focusId: 'b', controller: focus, child: Text('B')),
            ],
          ),
        ),
      );
      focus.requestFocus('a');
      aEnabled.value = false;
      tester.pump();
      expect(focus.focusedId, isNull, reason: 'disabling focused clears');
      aEnabled.value = true;
      tester.pump();
      tester.sendSpecialKey(KeyType.tab);
      final first = focus.focusedId;
      expect(first, isNotNull, reason: 'Tab resumes traversal');
      tester.sendSpecialKey(KeyType.tab);
      expect(focus.focusedId, isNot(first));
    });

    test('Tab skips disabled TextFields', () async {
      final tester = WidgetTester(screenWidth: 40, screenHeight: 10);
      addTearDown(tester.dispose);
      final focus = FocusController();
      await tester.pumpWidget(
        FocusScope(
          controller: focus,
          child: Column(
            children: [
              TextField(
                focusController: focus,
                focusId: 'fa',
                autofocus: true,
                width: 12,
              ),
              TextField(
                focusController: focus,
                focusId: 'fb',
                enabled: false,
                width: 12,
              ),
              TextField(focusController: focus, focusId: 'fc', width: 12),
            ],
          ),
        ),
      );
      expect(focus.focusedId, 'fa');
      tester.sendSpecialKey(KeyType.tab);
      expect(focus.focusedId, 'fc');
    });

    test(
      'model-supplied TextField suggestions survive omitted props',
      () async {
        final tester = WidgetTester(screenWidth: 40, screenHeight: 10);
        addTearDown(tester.dispose);
        final model = TextInputModel();
        model.value = 'al';
        model.showSuggestions = true;
        model.suggestions = const ['alpha', 'alpine'];
        await tester.pumpWidget(
          TextField(model: model, autofocus: true, width: 24),
        );
        expect(model.showSuggestions, isTrue);
        expect(model.availableSuggestions, contains('alpha'));
        expect(plain(tester.view), contains('alpha'));
      },
    );

    test('removing a focused Focusable clears the owner flag', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      final focus = FocusController();
      final show = ValueNotifier<bool>(true);
      addTearDown(show.dispose);
      await tester.pumpWidget(_FocusFlagHost(focus: focus, show: show));
      focus.requestFocus('flag');
      tester.pump();
      expect(tester.find.text('FOCUSED'), isTrue);

      // Toggle within the already-mounted host: the same owner State
      // must observe focus loss when the wrapper leaves the tree.
      show.value = false;
      tester.pump();
      expect(tester.find.text('blurred'), isTrue);
    });

    test('CheckboxListTile registers a single Tab stop', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      final focus = FocusController();
      await tester.pumpWidget(
        FocusScope(
          controller: focus,
          child: CheckboxListTile(
            value: false,
            title: 'Email alerts',
            onChanged: (_) => null,
          ),
        ),
      );
      focus.next();
      final first = focus.focusedId;
      expect(first, isNotNull);
      focus.next();
      expect(focus.focusedId, first, reason: 'only one focus stop registered');
    });

    test('DataTable truncates by display width', () async {
      final tester = WidgetTester(screenWidth: 32, screenHeight: 12);
      addTearDown(tester.dispose);
      await tester.pumpWidget(
        DataTable(
          columns: const ['Name', 'Status'],
          rows: const [
            ['中文版本发布说明文档更新日志', '未发布状态更新中'],
          ],
        ),
      );
      final plainText = plain(tester.view);
      for (final line in plainText.split('\n')) {
        expect(Layout.visibleLength(line), lessThanOrEqualTo(32), reason: line);
      }
      expect(plainText, contains('…'));
    });

    test(
      'DataTable fits when one column dominates the natural width',
      () async {
        final tester = WidgetTester(screenWidth: 41, screenHeight: 12);
        addTearDown(tester.dispose);
        await tester.pumpWidget(
          DataTable(
            columns: ['x' * 100, 'a', 'b', 'c', 'd', 'e', 'f', 'g', 'h', 'i'],
            rows: const [
              ['v', '1', '2', '3', '4', '5', '6', '7', '8', '9'],
            ],
          ),
        );
        final lines = plain(tester.view).split('\n');
        for (final line in lines) {
          expect(line.length, lessThanOrEqualTo(41), reason: line);
        }
        expect(plain(tester.view), contains('xxxx'));
      },
    );

    test('GitDiffViewer jumps to top and bottom with Home/End', () async {
      final tester = WidgetTester(
        screenWidth: 60,
        screenHeight: 12,
        enableRenderer: true,
        enableNativeFrameCapture: true,
        altScreen: true,
      );
      addTearDown(tester.dispose);
      final diff = [
        'diff --git a/lib/main.dart b/lib/main.dart',
        '--- a/lib/main.dart',
        '+++ b/lib/main.dart',
        '@@ -1,30 +1,30 @@',
        for (var i = 0; i < 30; i++) '+added line $i',
      ].join('\n');
      await tester.pumpWidget(GitDiffViewer(diff: diff, height: 8));
      String frame() => tester.latestNativeFrame!.plainText;
      expect(frame(), contains('added line 0'));

      tester.sendSpecialKey(KeyType.end);
      expect(frame(), contains('added line 29'));

      tester.sendSpecialKey(KeyType.home);
      expect(frame(), contains('added line 0'));
    });

    test(
      'TextEditor find steps and wraps without editing the document',
      () async {
        final tester = WidgetTester(screenWidth: 96, screenHeight: 28);
        addTearDown(tester.dispose);
        final text = [for (var i = 0; i < 30; i++) 'item needle $i'].join('\n');
        final controller = TextAreaController(text: text);
        await tester.pumpWidget(
          TextEditor(
            controller: controller,
            height: 8,
            autofocus: true,
            showHelpBar: false,
          ),
        );
        tester.sendMsg(KeyMsg(Key.char('f', ctrl: true)));
        for (final ch in 'needle'.split('')) {
          tester.sendKey(ch);
        }
        expect(tester.view, contains('1/30 matches'));
        expect(
          controller.text,
          text,
          reason: 'typing in find must not edit the document',
        );
        tester.sendSpecialKey(KeyType.enter);
        expect(tester.view, contains('2/30 matches'));
        for (var i = 0; i < 28; i++) {
          tester.sendSpecialKey(KeyType.enter);
        }
        expect(tester.view, contains('30/30 matches'));
        tester.sendSpecialKey(KeyType.enter);
        expect(
          tester.view,
          contains('1/30 matches'),
          reason: 'next past the last match wraps to the first',
        );
        expect(controller.text, text);
        tester.sendSpecialKey(KeyType.escape);
        expect(tester.view, isNot(contains('matches')));
      },
    );

    test('TextEditor find bar stays on-screen at short heights', () async {
      final tester = WidgetTester(screenWidth: 96, screenHeight: 15);
      addTearDown(tester.dispose);
      final text = [for (var i = 0; i < 30; i++) 'item needle $i'].join('\n');
      final controller = TextAreaController(text: text);
      await tester.pumpWidget(
        TextEditor(
          controller: controller,
          height: 8,
          autofocus: true,
          showHelpBar: false,
        ),
      );
      tester.sendMsg(KeyMsg(Key.char('f', ctrl: true)));
      for (final ch in 'needle'.split('')) {
        tester.sendKey(ch);
      }
      expect(
        tester.view,
        contains('1/30 matches'),
        reason: 'find bar must not render below the fold',
      );
      expect(controller.text, text);
    });

    test('TextEditor search match stays visible with bar open', () async {
      final tester = WidgetTester(screenWidth: 96, screenHeight: 24);
      addTearDown(tester.dispose);
      final lines = [
        for (var i = 0; i < 29; i++) 'filler $i',
        'final needleunique line',
      ];
      final controller = TextAreaController(text: lines.join('\n'));
      await tester.pumpWidget(
        TextEditor(
          controller: controller,
          height: 8,
          autofocus: true,
          showChrome: false,
          showHelpBar: false,
        ),
      );
      tester.sendMsg(KeyMsg(Key.char('f', ctrl: true)));
      for (final ch in 'needleunique'.split('')) {
        tester.sendKey(ch);
      }
      final plainView = plain(tester.view);
      expect(plainView, contains('1/1 matches'));
      expect(
        plainView,
        contains('final needleunique line'),
        reason: 'match must remain visible above the find bar',
      );
    });

    test('TextEditor goto line clamps out-of-range input', () async {
      final tester = WidgetTester(screenWidth: 96, screenHeight: 28);
      addTearDown(tester.dispose);
      final text = [for (var i = 0; i < 30; i++) 'item $i'].join('\n');
      final controller = TextAreaController(text: text);
      await tester.pumpWidget(
        TextEditor(
          controller: controller,
          height: 8,
          autofocus: true,
          showHelpBar: false,
        ),
      );
      tester.sendMsg(KeyMsg(Key.char('g', ctrl: true)));
      tester.sendSpecialKey(KeyType.backspace);
      for (final ch in '999'.split('')) {
        tester.sendKey(ch);
      }
      expect(tester.view, contains('Clamped to 30'));
      expect(tester.view, contains('Ln 30, Col 1'));
      tester.sendSpecialKey(KeyType.enter);
      expect(tester.view, isNot(contains('Clamped to 30')));
      expect(tester.view, contains('Ln 30, Col 1'));
    });

    test('CommandPalette ellipsizes long labels at narrow widths', () async {
      final tester = WidgetTester(screenWidth: 32, screenHeight: 14);
      addTearDown(tester.dispose);
      await tester.pumpWidget(
        CommandPalette(
          open: true,
          child: Text('behind'),
          items: const [
            CommandPaletteItem(label: 'Open File', shortcut: 'ctrl+o'),
            CommandPaletteItem(label: 'Save Everything', shortcut: 'ctrl+s'),
            CommandPaletteItem(label: 'Find Next Match', shortcut: 'ctrl+f'),
          ],
        ),
      );
      final plainView = plain(tester.view);
      expect(plainView, contains('Open File'));
      expect(plainView, contains('Save Ever...'));
      expect(plainView, contains('ctrl+s'));
      expect(plainView, isNot(contains('Save Everyth')));
    });

    test('CommandPalette label wins over a long description', () async {
      final tester = WidgetTester(screenWidth: 80, screenHeight: 14);
      addTearDown(tester.dispose);
      await tester.pumpWidget(
        CommandPalette(
          open: true,
          width: 72,
          child: Text('behind'),
          items: const [
            CommandPaletteItem(
              label: 'Search PRs & Issues',
              description:
                  'Search across open PRs and issues with a free-text query.',
              shortcut: '/',
            ),
          ],
        ),
      );
      final plainView = plain(tester.view);
      // The label renders in full; the description ellipsizes into
      // the remaining space instead of starving the label to a stub.
      expect(plainView, contains('Search PRs & Issues'));
      expect(plainView, isNot(contains('with a free-text query.')));
      expect(plainView, contains('with...'));
    });

    test('DialogPrompt submits typed input at narrow widths', () async {
      final tester = WidgetTester(screenWidth: 28, screenHeight: 12);
      addTearDown(tester.dispose);
      String? submitted;
      await tester.pumpWidget(
        DialogPrompt(
          title: 'Rename file',
          placeholder: 'new name',
          onSubmit: (value) {
            submitted = value;
          },
        ),
      );
      tester.typeText('hello');
      tester.sendSpecialKey(KeyType.enter);
      expect(submitted, 'hello');
      expect(plain(tester.view), contains('Rename file'));
    });

    test('StatusSection header toggles from the keyboard', () async {
      final tester = WidgetTester(screenWidth: 28, screenHeight: 10);
      addTearDown(tester.dispose);
      final focus = FocusController();
      await tester.pumpWidget(_StatusSectionHost(focus: focus));
      expect(plain(tester.view), contains('row one'));
      focus.requestFocus('ss-header');
      tester.pump();
      tester.sendSpecialKey(KeyType.enter);
      expect(plain(tester.view), isNot(contains('row one')));
      tester.sendSpecialKey(KeyType.space);
      expect(plain(tester.view), contains('row one'));
      // Long titles ellipsize inside the row instead of painting past it.
      for (final line in plain(tester.view).split('\n')) {
        expect(line.length, lessThanOrEqualTo(28), reason: line);
      }
      expect(plain(tester.view), contains('Connected servers an...'));
    });

    test('PermissionDock fits narrow widths', () async {
      final tester = WidgetTester(screenWidth: 28, screenHeight: 18);
      addTearDown(tester.dispose);
      await tester.pumpWidget(
        PermissionDock(
          title: 'Run command in project directory',
          detail: 'Allows executing shell commands',
          selectedAction: PermissionAction.allow,
        ),
      );
      final plainView = plain(tester.view);
      expect(plainView, contains('Run comm...'));
      expect(
        plainView,
        contains('reject'),
        reason: 'chips must wrap, not clip',
      );
      for (final line in plainView.split('\n')) {
        expect(line.length, lessThanOrEqualTo(28), reason: line);
      }
    });

    test('ToolCard heading survives a long file path', () async {
      final tester = WidgetTester(screenWidth: 28, screenHeight: 12);
      addTearDown(tester.dispose);
      await tester.pumpWidget(
        ToolCard(
          toolName: 'bash',
          title: 'Running the long deployment script now',
          filePath: '/home/user/project/scripts/deploy-production.sh',
          body: Text('some output line here'),
        ),
      );
      final plainView = plain(tester.view);
      expect(plainView, contains('Running the'));
      expect(plainView, contains('/hom...'));
    });

    test('ToolCardInline ellipsizes at narrow widths', () async {
      final tester = WidgetTester(screenWidth: 24, screenHeight: 6);
      addTearDown(tester.dispose);
      await tester.pumpWidget(
        ToolCardInline(
          toolName: 'read-file',
          filePath: '/home/user/project/lib/some/deep/file.dart',
        ),
      );
      final plainView = plain(tester.view);
      expect(plainView, contains('read-file'));
      for (final line in plainView.split('\n')) {
        expect(line.length, lessThanOrEqualTo(24), reason: line);
      }
    });

    test('deletable Chip deletes from the keyboard', () async {
      final tester = WidgetTester(screenWidth: 40, screenHeight: 8);
      addTearDown(tester.dispose);
      final focus = FocusController();
      var deletes = 0;
      await tester.pumpWidget(
        FocusScope(
          controller: focus,
          child: Chip(
            label: Text('Tag'),
            focusController: focus,
            focusId: 'chip',
            onDeleted: () {
              deletes++;
              return null;
            },
          ),
        ),
      );
      focus.requestFocus('chip');
      tester.pump();
      tester.sendSpecialKey(KeyType.enter);
      expect(deletes, 1);
      tester.sendSpecialKey(KeyType.delete);
      expect(deletes, 2);
    });

    test('Pagination compacts at narrow widths', () async {
      final tester = WidgetTester(screenWidth: 24, screenHeight: 6);
      addTearDown(tester.dispose);
      await tester.pumpWidget(
        Pagination(
          page: 999,
          pageCount: 1000,
          showEdges: true,
          onChanged: (_) => null,
        ),
      );
      for (final line in plain(tester.view).split('\n')) {
        expect(line.length, lessThanOrEqualTo(24), reason: line);
      }
      expect(plain(tester.view), contains('Page 99'));
    });

    test('WhichKeyPanel ellipsizes descriptions at narrow widths', () async {
      final tester = WidgetTester(screenWidth: 28, screenHeight: 12);
      addTearDown(tester.dispose);
      await tester.pumpWidget(
        WhichKeyPanel(
          entries: const [
            WhichKeyEntry(
              keyLabel: 'ctrl+x',
              description: 'Open the command palette menu now',
            ),
          ],
        ),
      );
      expect(plain(tester.view), contains('Open the comma…'));
    });

    test('SubagentRow ellipsizes title and detail', () async {
      final tester = WidgetTester(screenWidth: 28, screenHeight: 8);
      addTearDown(tester.dispose);
      await tester.pumpWidget(
        SubagentRow(
          title: 'Refactoring the authentication middleware layer',
          detail: 'Working on token refresh handling',
          onOpen: () {},
        ),
      );
      final plainView = plain(tester.view);
      expect(plainView, contains('Refactoring the aut...'));
      expect(plainView, contains('Working on token re...'));
    });

    test('ConnectionBadge ellipsizes label and status', () async {
      final tester = WidgetTester(screenWidth: 20, screenHeight: 6);
      addTearDown(tester.dispose);
      await tester.pumpWidget(
        ConnectionBadge(
          label: 'Production cluster primary',
          status: ConnectionStatus.connected,
        ),
      );
      final plainView = plain(tester.view);
      expect(plainView, contains('Produ...'));
      expect(plainView, contains('Conne...'));
      for (final line in plainView.split('\n')) {
        expect(line.length, lessThanOrEqualTo(20), reason: line);
      }
    });

    test('PromptStashPanel ellipsizes entries at narrow widths', () async {
      final tester = WidgetTester(screenWidth: 24, screenHeight: 10);
      addTearDown(tester.dispose);
      await tester.pumpWidget(
        PromptStashPanel(
          entries: [
            PromptStashEntry(
              input: 'a very long stashed prompt that keeps going',
              timestamp: DateTime(2026, 1, 1),
            ),
          ],
          selectedIndex: 0,
        ),
      );
      final plainView = plain(tester.view);
      expect(plainView, contains('a very long sta...'));
      for (final line in plainView.split('\n')) {
        expect(line.length, lessThanOrEqualTo(24), reason: line);
      }
    });

    test('CommandPalette description ellipsizes, shortcut stays', () async {
      final tester = WidgetTester(screenWidth: 32, screenHeight: 12);
      addTearDown(tester.dispose);
      await tester.pumpWidget(
        CommandPalette(
          open: true,
          child: Text('behind'),
          items: const [
            CommandPaletteItem(
              label: 'Save',
              shortcut: 'ctrl+s',
              description: 'Save the current file to disk immediately',
            ),
          ],
        ),
      );
      final plainView = plain(tester.view);
      expect(plainView, contains('ctrl+s'));
      expect(plainView, contains('Save.'));
    });

    test('input-only scope recovers Tab after disable/re-enable', () async {
      final tester = WidgetTester(screenWidth: 40, screenHeight: 10);
      addTearDown(tester.dispose);
      final focus = FocusController();
      final aEnabled = ValueNotifier<bool>(true);
      addTearDown(aEnabled.dispose);
      await tester.pumpWidget(
        _ToggleTextFieldHost(focus: focus, aEnabled: aEnabled),
      );
      expect(focus.focusedId, 'fa');
      aEnabled.value = false;
      tester.pump();
      expect(focus.focusedId, isNull);
      aEnabled.value = true;
      tester.pump();
      tester.sendSpecialKey(KeyType.tab);
      final first = focus.focusedId;
      expect(first, isNotNull, reason: 'Tab resumes in input-only scope');
      tester.sendSpecialKey(KeyType.tab);
      expect(focus.focusedId, isNot(first));
    });

    test('Chip deletes only on primary focus', () async {
      final tester = WidgetTester(screenWidth: 40, screenHeight: 8);
      addTearDown(tester.dispose);
      final focus = FocusController();
      var deletes = 0;
      var presses = 0;
      await tester.pumpWidget(
        FocusScope(
          controller: focus,
          child: Chip(
            label: Button(
              label: 'Inner',
              focusController: focus,
              focusId: 'inner',
              onPressed: () {
                presses++;
                return null;
              },
            ),
            focusController: focus,
            focusId: 'chip',
            onDeleted: () {
              deletes++;
              return null;
            },
          ),
        ),
      );
      focus.requestFocus('inner');
      tester.pump();
      tester.sendSpecialKey(KeyType.enter);
      expect(presses, 1);
      expect(deletes, 0, reason: 'nested activation must not delete');
      focus.requestFocus('chip');
      tester.pump();
      tester.sendSpecialKey(KeyType.enter);
      expect(deletes, 1);
    });

    test('Focusable controller transfer releases old registration', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      final a = FocusController();
      final b = FocusController();
      final current = ValueNotifier<FocusController>(a);
      addTearDown(current.dispose);
      await tester.pumpWidget(
        Column(
          children: [
            Focusable(focusId: 'other', controller: a, child: Text('Other')),
            ValueListenableBuilder<FocusController>(
              valueListenable: current,
              builder: (context, ctrl, _) => Focusable(
                focusId: 'movable',
                controller: ctrl,
                child: Text('Movable'),
              ),
            ),
          ],
        ),
      );
      a.requestFocus('other');
      expect(a.focusedId, 'other');
      current.value = b;
      tester.pump();
      // A no longer navigates to the transferred node.
      a.next();
      expect(a.focusedId, 'other');
      b.requestFocus('movable');
      expect(b.focusedId, 'movable');
    });

    test('KeyHint ellipsizes its description', () async {
      final tester = WidgetTester(screenWidth: 24, screenHeight: 6);
      addTearDown(tester.dispose);
      await tester.pumpWidget(
        KeyHint(keyLabel: 'ctrl+shift+p', description: 'Open command palette'),
      );
      final plainView = plain(tester.view);
      expect(plainView, contains('Open c...'));
      for (final line in plainView.split('\n')) {
        expect(line.length, lessThanOrEqualTo(24), reason: line);
      }
    });

    test('ProgressIndicator shrinks to fit with its label', () async {
      final tester = WidgetTester(screenWidth: 16, screenHeight: 6);
      addTearDown(tester.dispose);
      await tester.pumpWidget(
        ProgressIndicator(value: 0.75, width: 20, showLabel: true),
      );
      final plainView = plain(tester.view);
      expect(plainView, contains('75%'));
      for (final line in plainView.split('\n')) {
        expect(line.length, lessThanOrEqualTo(16), reason: line);
      }
    });

    test('StatusLine regions fit narrow widths by priority', () async {
      final tester = WidgetTester(screenWidth: 24, screenHeight: 6);
      addTearDown(tester.dispose);
      await tester.pumpWidget(
        StatusLine(
          left: [StatusItem.text('feature/long-branch')],
          center: [StatusItem.text('Ln 12, Col 34')],
          right: [StatusItem.text('UTF-8  LF  main')],
        ),
      );
      final plainView = plain(tester.view);
      expect(plainView, contains('feature/long-branch'));
      for (final line in plainView.split('\n')) {
        expect(line.length, lessThanOrEqualTo(24), reason: line);
      }
    });

    test('DiffReviewPane paths ellipsize at narrow widths', () async {
      final tester = WidgetTester(screenWidth: 40, screenHeight: 14);
      addTearDown(tester.dispose);
      String diffFor(String name) =>
          'diff --git a/$name b/$name\n--- a/$name\n+++ b/$name\n@@ -1,1 +1,1 @@\n+added $name\n';
      await tester.pumpWidget(
        DiffReviewPane(
          files: [
            DiffReviewFile(
              path: 'lib/features/authentication/session/token_refresh_service.dart',
              diff: diffFor('token_refresh_service.dart'),
              additions: 120,
              deletions: 45,
            ),
          ],
        ),
      );
      final plainView = plain(tester.view);
      expect(plainView, contains('lib/features/...'));
      expect(plainView, contains('token_refresh_servic...'));
      expect(plainView, contains('+120'));
    });

    test('Drawer dismisses with Escape', () async {
      final tester = WidgetTester(screenWidth: 40, screenHeight: 10);
      addTearDown(tester.dispose);
      var dismissed = 0;
      await tester.pumpWidget(
        Drawer(
          open: true,
          onDismiss: () {
            dismissed++;
            return null;
          },
          drawer: Text('DrawerPick'),
          child: Text('Main'),
        ),
      );
      tester.sendSpecialKey(KeyType.escape);
      expect(dismissed, 1);
    });

    test('Drawer Escape yields to nested content first', () async {
      final tester = WidgetTester(screenWidth: 40, screenHeight: 10);
      addTearDown(tester.dispose);
      final focus = FocusController();
      var dismissed = 0;
      var nestedEscapes = 0;
      await tester.pumpWidget(
        FocusScope(
          controller: focus,
          child: Drawer(
            open: true,
            onDismiss: () {
              dismissed++;
              return null;
            },
            drawer: Focusable(
              focusId: 'drawer-inner',
              controller: focus,
              onKey: (msg) {
                if (msg.key.type == KeyType.escape) {
                  nestedEscapes++;
                  return Cmd.none();
                }
                return null;
              },
              child: Text('DrawerPick'),
            ),
            child: Text('Main'),
          ),
        ),
      );
      focus.requestFocus('drawer-inner');
      tester.pump();
      tester.sendSpecialKey(KeyType.escape);
      expect(nestedEscapes, 1);
      expect(dismissed, 0, reason: 'nested handler consumed Escape');
      focus.clearFocus();
      tester.pump();
      tester.sendSpecialKey(KeyType.escape);
      expect(dismissed, 1, reason: 'unconsumed Escape dismisses');
    });

    test('Sidebar clamps to the available width', () async {
      final tester = WidgetTester(screenWidth: 20, screenHeight: 8);
      addTearDown(tester.dispose);
      await tester.pumpWidget(
        Sidebar(width: 24, sidebar: Text('SideContent'), child: Text('Main')),
      );
      for (final line in plain(tester.view).split('\n')) {
        expect(line.length, lessThanOrEqualTo(20), reason: line);
      }
      expect(plain(tester.view), contains('SideContent'));
    });

    test('PromptFooterBar drops unfittable hints', () async {
      final tester = WidgetTester(screenWidth: 28, screenHeight: 8);
      addTearDown(tester.dispose);
      await tester.pumpWidget(
        PromptFooterBar(
          actions: [
            Button(label: 'Send', size: ButtonSize.small),
            Button(label: 'Attach', size: ButtonSize.small),
          ],
          hints: [
            (key: 'ctrl+s', description: 'save'),
            (key: 'ctrl+c', description: 'cancel'),
          ],
        ),
      );
      final plainView = plain(tester.view);
      expect(plainView, contains('Send'));
      expect(
        plainView,
        isNot(contains('ct ')),
        reason: 'no clipped key labels',
      );
      for (final line in plainView.split('\n')) {
        expect(line.length, lessThanOrEqualTo(28), reason: line);
      }
    });

    test('DebugConsole ellipsizes long log lines', () async {
      final tester = WidgetTester(screenWidth: 24, screenHeight: 10);
      addTearDown(tester.dispose);
      final controller = DebugConsoleController(initiallyVisible: true);
      controller.add('a very long log line that exceeds the pane width here');
      await tester.pumpWidget(DebugConsole(controller: controller));
      final plainView = plain(tester.view);
      expect(plainView, contains('...'));
      for (final line in plainView.split('\n')) {
        expect(line.length, lessThanOrEqualTo(24), reason: line);
      }
    });

    test('FadeModalBarrier dismisses with unconsumed Escape', () async {
      final tester = WidgetTester(screenWidth: 30, screenHeight: 10);
      addTearDown(tester.dispose);
      var dismissed = 0;
      await tester.pumpWidget(
        FadeModalBarrier(
          visible: true,
          onDismiss: () {
            dismissed++;
            return null;
          },
          child: Center(child: Text('DialogBody')),
        ),
      );
      tester.sendSpecialKey(KeyType.escape);
      expect(dismissed, 1);
    });

    test('DialogStack Escape reaches the dialog before popping', () async {
      final tester = WidgetTester(screenWidth: 60, screenHeight: 16);
      addTearDown(tester.dispose);
      var cancelled = 0;
      await tester.pumpWidget(
        DialogStack(
          child: Builder(
            builder: (context) => Focusable(
              focusId: 'pusher',
              autofocus: true,
              onKey: (msg) {
                if (msg.key.type == KeyType.enter) {
                  DialogStack.of(context).push(
                    DialogConfirm(
                      title: 'Delete item?',
                      onConfirm: () => null,
                      onCancel: () {
                        cancelled++;
                        return null;
                      },
                    ),
                  );
                  return Cmd.none();
                }
                return null;
              },
              child: Text('PressEnter'),
            ),
          ),
        ),
      );
      tester.sendSpecialKey(KeyType.enter);
      expect(plain(tester.view), contains('Delete item?'));
      tester.sendSpecialKey(KeyType.escape);
      expect(cancelled, 1, reason: 'dialog’s own Escape handler runs first');
      expect(plain(tester.view), isNot(contains('Delete item?')));
    });

    test('TreeView without node values fails with guidance', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      await tester.pumpWidget(
        TreeView<String>(nodes: [TreeViewNode(label: 'Root')]),
      );
      final plain = tester.view
          .replaceAll(RegExp(r'\x1B\[[0-9;]*m'), '')
          .replaceAll(RegExp(r'\s+'), ' ');
      expect(plain, contains('TreeViewNode.value must be provided'));
    });
  });
  test('PromptFooterBar renders a short hint that exactly fits', () async {
    final tester = WidgetTester(screenWidth: 5, screenHeight: 3);
    addTearDown(tester.dispose);
    await tester.pumpWidget(
      PromptFooterBar(
        padding: EdgeInsets.zero,
        hints: [(key: 'Q', description: 'yes')],
      ),
    );
    expect(plain(tester.view), contains('Q yes'));
  });

  test('Tab stays in the focused sibling controller', () async {
    final tester = WidgetTester(screenWidth: 30, screenHeight: 8);
    addTearDown(tester.dispose);
    final a = FocusController();
    final b = FocusController();
    await tester.pumpWidget(
      Column(
        children: [
          Focusable(
            focusId: 'a1',
            controller: a,
            autofocus: true,
            child: Text('A1'),
          ),
          Focusable(focusId: 'a2', controller: a, child: Text('A2')),
          Focusable(focusId: 'b1', controller: b, child: Text('B1')),
          Focusable(focusId: 'b2', controller: b, child: Text('B2')),
        ],
      ),
    );
    expect(a.focusedId, 'a1');
    tester.sendSpecialKey(KeyType.tab);
    expect(a.focusedId, 'a2', reason: 'focused sibling keeps Tab');
    expect(b.focusedId, isNull, reason: 'idle controller must not steal Tab');
  });

  test('removing a focused Button leaves no pending builds', () async {
    final tester = WidgetTester(screenWidth: 30, screenHeight: 8);
    addTearDown(tester.dispose);
    await tester.pumpWidget(
      FocusScope(
        child: Button(label: 'Go', autofocus: true, onPressed: () => null),
      ),
    );
    await tester.pumpWidget(FocusScope(child: Text('Gone')));
    expect(
      tester.hasPendingBuilds,
      isFalse,
      reason: 'teardown must not strand a dirty registration',
    );
  });

  test('DialogStack callback pop is not doubled by the fallback', () async {
    final tester = WidgetTester(screenWidth: 60, screenHeight: 16);
    addTearDown(tester.dispose);
    var cancelled = 0;
    await tester.pumpWidget(
      DialogStack(
        child: Builder(
          builder: (context) => Focusable(
            focusId: 'pusher',
            autofocus: true,
            onKey: (msg) {
              if (msg.key.type == KeyType.enter) {
                final stack = DialogStack.of(context);
                stack.push(Text('DialogA'));
                stack.push(
                  Builder(
                    builder: (ctx) => DialogConfirm(
                      title: 'DialogB',
                      onConfirm: () => null,
                      onCancel: () {
                        cancelled++;
                        DialogStack.of(ctx).pop();
                        return null;
                      },
                    ),
                  ),
                );
                return Cmd.none();
              }
              return null;
            },
            child: Text('PressEnter'),
          ),
        ),
      ),
    );
    tester.sendSpecialKey(KeyType.enter);
    expect(plain(tester.view), contains('DialogB'));
    tester.sendSpecialKey(KeyType.escape);
    expect(cancelled, 1);
    expect(plain(tester.view), isNot(contains('DialogB')));
    expect(
      plain(tester.view),
      contains('DialogA'),
      reason: 'one Escape removes only the top dialog',
    );
  });

  test('Modal Escape never reaches the frozen background', () async {
    final tester = WidgetTester(screenWidth: 40, screenHeight: 10);
    addTearDown(tester.dispose);
    var bgKeys = 0;
    await tester.pumpWidget(
      Modal(
        open: true,
        dialog: Text('DLG'),
        onDismiss: () => null,
        child: KeyboardListener(
          onKey: (msg) {
            bgKeys++;
            return Cmd.none();
          },
          child: Text('BG'),
        ),
      ),
    );
    tester.sendSpecialKey(KeyType.escape);
    expect(bgKeys, 0, reason: 'background is shielded while modal open');
    expect(plain(tester.view), contains('DLG'));
  });

  test('nested Drawers: Escape dismisses only the visible drawer', () async {
    final tester = WidgetTester(screenWidth: 60, screenHeight: 12);
    addTearDown(tester.dispose);
    _NestedDrawerHost.reset();
    await tester.pumpWidget(_NestedDrawerHost());
    expect(plain(tester.view), contains('OUTER-PANEL'));
    tester.sendSpecialKey(KeyType.escape);
    expect(_NestedDrawerHost.outerDismissed, 1);
    expect(
      _NestedDrawerHost.innerDismissed,
      0,
      reason: 'covered drawer must not be dismissed first',
    );
  });
  test('PanelBox title ellipsizes instead of clipping', () async {
    final tester = WidgetTester(screenWidth: 18, screenHeight: 8);
    addTearDown(tester.dispose);
    await tester.pumpWidget(
      PanelBox(
        title: 'A very long panel title here',
        actions: [Text('[X]'), Text('[Y]')],
        child: Text('body content here'),
      ),
    );
    final view = plain(tester.view);
    expect(view, contains('A...'));
    expect(view, contains('[X]'));
    expect(view, contains('[Y]'));
    expect(view, isNot(contains('A very long pan')));
  });
  test('PromptFooterBar keeps early hints whole at moderate widths', () async {
    final tester = WidgetTester(screenWidth: 60, screenHeight: 6);
    addTearDown(tester.dispose);
    await tester.pumpWidget(
      PromptFooterBar(
        hints: [
          (key: '↑↓/j/k', description: 'move'),
          (key: 'pg/ctrl+d/u', description: 'page'),
          (key: 'n', description: 'more'),
          (key: 'enter', description: 'focus/run'),
          (key: 'p', description: 'palette'),
          (key: 'q', description: 'quit'),
        ],
      ),
    );
    final view = plain(tester.view);
    expect(view, contains('enter focus/run'));
    expect(
      view,
      isNot(contains('palette')),
      reason: 'later hints drop whole instead of fragmenting',
    );
  });

  test('LayoutBuilder children render inside Row and Column', () async {
    final tester = WidgetTester(screenWidth: 40, screenHeight: 6);
    addTearDown(tester.dispose);
    Widget lb(String label) => LayoutBuilder(
      builder: (context, c) => Text('LB-$label', softWrap: false),
    );
    await tester.pumpWidget(
      Column(
        children: [
          lb('a'),
          Row(children: [lb('b'), lb('c')]),
        ],
      ),
    );
    final view = plain(tester.view);
    expect(view, contains('LB-a'));
    expect(view, contains('LB-b'));
    expect(view, contains('LB-c'));
  });
}

class _SelectHost extends StatefulWidget {
  @override
  State createState() => _SelectHostState();
}

class _SelectHostState extends State<_SelectHost> {
  String _value = 'Alpha';

  @override
  Widget build(BuildContext context) {
    return Select<String>(
      options: const [
        SelectOption(label: 'Alpha', value: 'Alpha'),
        SelectOption(label: 'Beta', value: 'Beta'),
        SelectOption(label: 'Gamma', value: 'Gamma'),
      ],
      value: _value,
      autofocus: true,
      onChanged: (value) {
        setState(() => _value = value);
        return null;
      },
    );
  }
}

class _SliderHost extends StatefulWidget {
  _SliderHost({this.onValueChanged});

  final void Function(double value)? onValueChanged;

  @override
  State createState() => _SliderHostState();
}

class _SliderHostState extends State<_SliderHost> {
  double _value = 0.5;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Slider(
          value: _value,
          label: 'Volume',
          autofocus: true,
          onChanged: (value) {
            setState(() => _value = value);
            widget.onValueChanged?.call(value);
            return null;
          },
        ),
        Text('Slider: ${(_value * 100).round()}%'),
      ],
    );
  }
}

class _FocusFlagHost extends StatefulWidget {
  _FocusFlagHost({required this.focus, required this.show});

  final FocusController focus;
  final ValueNotifier<bool> show;

  @override
  State createState() => _FocusFlagHostState();
}

class _FocusFlagHostState extends State<_FocusFlagHost> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: widget.show,
      builder: (context, showFocusable, _) {
        return Column(
          children: [
            Text(_focused ? 'FOCUSED' : 'blurred'),
            if (showFocusable)
              Focusable(
                focusId: 'flag',
                controller: widget.focus,
                onFocusChange: (value) => setState(() => _focused = value),
                child: Text('target'),
              ),
          ],
        );
      },
    );
  }
}

class _ToggleTextFieldHost extends StatelessWidget {
  _ToggleTextFieldHost({required this.focus, required this.aEnabled});

  final FocusController focus;
  final ValueNotifier<bool> aEnabled;

  @override
  Widget build(BuildContext context) {
    return FocusScope(
      controller: focus,
      child: ValueListenableBuilder<bool>(
        valueListenable: aEnabled,
        builder: (context, enabled, _) => Column(
          children: [
            TextField(
              focusController: focus,
              focusId: 'fa',
              enabled: enabled,
              autofocus: true,
              width: 12,
            ),
            TextField(focusController: focus, focusId: 'fc', width: 12),
          ],
        ),
      ),
    );
  }
}

class _StatusSectionHost extends StatefulWidget {
  _StatusSectionHost({required this.focus});

  final FocusController focus;

  @override
  State createState() => _StatusSectionHostState();
}

class _StatusSectionHostState extends State<_StatusSectionHost> {
  bool _expanded = true;

  @override
  Widget build(BuildContext context) {
    return FocusScope(
      controller: widget.focus,
      child: StatusSection(
        title: 'Connected servers and tools',
        count: 12,
        expanded: _expanded,
        focusController: widget.focus,
        focusId: 'ss-header',
        onToggle: () => setState(() => _expanded = !_expanded),
        items: [Text('row one')],
      ),
    );
  }
}

class _AccordionHost extends StatefulWidget {
  _AccordionHost({required this.focus});

  final FocusController focus;

  @override
  State createState() => _AccordionHostState();
}

class _AccordionHostState extends State<_AccordionHost> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    return Accordion(
      title: 'Advanced',
      expanded: _open,
      focusController: widget.focus,
      focusId: 'accordion-header',
      onChanged: (v) {
        setState(() => _open = v);
        return null;
      },
      child: Text('Body text'),
    );
  }
}

/// Two nested open drawers for Escape-dispatch regression tests.
class _NestedDrawerHost extends StatefulWidget {
  static int outerDismissed = 0;
  static int innerDismissed = 0;

  static void reset() {
    outerDismissed = 0;
    innerDismissed = 0;
  }

  @override
  State<_NestedDrawerHost> createState() => _NestedDrawerHostState();
}

class _NestedDrawerHostState extends State<_NestedDrawerHost> {
  bool _outerOpen = true;
  bool _innerOpen = true;

  @override
  Widget build(BuildContext context) {
    return Drawer(
      open: _outerOpen,
      drawer: Text('OUTER-PANEL'),
      onDismiss: () {
        _NestedDrawerHost.outerDismissed++;
        setState(() => _outerOpen = false);
        return null;
      },
      child: Drawer(
        open: _innerOpen,
        drawer: Text('INNER-PANEL'),
        onDismiss: () {
          _NestedDrawerHost.innerDismissed++;
          setState(() => _innerOpen = false);
          return null;
        },
        child: Text('content'),
      ),
    );
  }
}
