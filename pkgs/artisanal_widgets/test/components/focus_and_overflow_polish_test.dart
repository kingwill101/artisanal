/// Cross-cutting polish regressions: keyboard focus must render
/// differently from mouse hover (without moving content), tap-only rows
/// (ListTile/Accordion headers) must activate from the keyboard, and
/// label-based bars must ellipsize instead of clipping at narrow widths.
library;

import 'package:artisanal/artisanal.dart';
import 'package:artisanal_widgets/artisanal_widgets.dart';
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
