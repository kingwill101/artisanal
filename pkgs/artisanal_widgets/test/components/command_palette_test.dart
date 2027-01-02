import 'package:artisanal/artisanal.dart';
import 'package:artisanal/tui.dart' show Cmd, CommandPaletteItem, MouseMsg, Msg;
import 'package:artisanal_widgets/widgets.dart';
import 'package:test/test.dart';
import 'package:artisanal_widgets/testing.dart';

void main() {
  group('CommandPaletteItem', () {
    test('stores required label', () {
      final item = CommandPaletteItem(label: 'Open File');
      expect(item.label, equals('Open File'));
    });

    test('stores all optional properties', () {
      final item = CommandPaletteItem(
        id: 'file.save',
        payload: 42,
        label: 'Save',
        description: 'Save the current file',
        shortcut: 'ctrl+s',
        group: 'File',
        enabled: false,
      );
      expect(item.id, equals('file.save'));
      expect(item.payload, equals(42));
      expect(item.description, equals('Save the current file'));
      expect(item.shortcut, equals('ctrl+s'));
      expect(item.group, equals('File'));
      expect(item.enabled, isFalse);
    });

    test('enabled defaults to true', () {
      final item = CommandPaletteItem(label: 'Test');
      expect(item.enabled, isTrue);
    });
  });

  group('CommandPalette', () {
    test('renders child when closed', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      await tester.pumpWidget(
        ThemeScope(
          theme: Theme.dark(),
          child: CommandPalette(
            items: [CommandPaletteItem(label: 'Action')],
            child: Text('Background Content'),
          ),
        ),
      );
      expect(tester.find.text('Background Content'), isTrue);
      // Palette items should not be visible when closed
      expect(tester.find.text('Action'), isFalse);
    });

    test('shows items when open', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      await tester.pumpWidget(
        ThemeScope(
          theme: Theme.dark(),
          child: CommandPalette(
            open: true,
            items: [
              CommandPaletteItem(label: 'Open File'),
              CommandPaletteItem(label: 'Close File'),
            ],
            child: Text('bg'),
          ),
        ),
      );
      expect(tester.find.text('Open File'), isTrue);
      expect(tester.find.text('Close File'), isTrue);
    });

    test('shows title when provided', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      await tester.pumpWidget(
        ThemeScope(
          theme: Theme.dark(),
          child: CommandPalette(
            open: true,
            title: 'Commands',
            items: [CommandPaletteItem(label: 'Test')],
            child: Text('bg'),
          ),
        ),
      );
      expect(tester.find.text('Commands'), isTrue);
    });

    test('shows group section headers', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      await tester.pumpWidget(
        ThemeScope(
          theme: Theme.dark(),
          child: CommandPalette(
            open: true,
            items: [
              CommandPaletteItem(label: 'Open', group: 'File'),
              CommandPaletteItem(label: 'Save', group: 'File'),
              CommandPaletteItem(label: 'Find', group: 'Edit'),
            ],
            child: Text('bg'),
          ),
        ),
      );
      expect(tester.find.text('File'), isTrue);
      expect(tester.find.text('Edit'), isTrue);
    });

    test('filters out disabled items', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      await tester.pumpWidget(
        ThemeScope(
          theme: Theme.dark(),
          child: CommandPalette(
            open: true,
            items: [
              CommandPaletteItem(label: 'Enabled Action'),
              CommandPaletteItem(label: 'Disabled Action', enabled: false),
            ],
            child: Text('bg'),
          ),
        ),
      );
      expect(tester.find.text('Enabled Action'), isTrue);
      expect(tester.find.text('Disabled Action'), isFalse);
    });

    test('escape dismisses the palette', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      var dismissed = false;

      await tester.pumpWidget(
        ThemeScope(
          theme: Theme.dark(),
          child: CommandPalette(
            open: true,
            items: [CommandPaletteItem(label: 'Item')],
            onDismiss: () {
              dismissed = true;
              return null;
            },
            child: Text('bg'),
          ),
        ),
      );
      expect(tester.find.text('Item'), isTrue);

      tester.sendSpecialKey(KeyType.escape);
      expect(dismissed, isTrue);
    });

    test('enter selects the current item via onSelect', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      CommandPaletteItem? selectedItem;

      await tester.pumpWidget(
        ThemeScope(
          theme: Theme.dark(),
          child: CommandPalette(
            open: true,
            items: [
              CommandPaletteItem(label: 'First'),
              CommandPaletteItem(label: 'Second'),
            ],
            onSelect: (item) {
              selectedItem = item;
              return null;
            },
            child: Text('bg'),
          ),
        ),
      );

      // First item is selected by default (index 0)
      tester.sendSpecialKey(KeyType.enter);
      expect(selectedItem, isNotNull);
      expect(selectedItem!.label, equals('First'));
    });

    test('down arrow moves selection to next item', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      CommandPaletteItem? selectedItem;

      await tester.pumpWidget(
        ThemeScope(
          theme: Theme.dark(),
          child: CommandPalette(
            open: true,
            items: [
              CommandPaletteItem(label: 'Alpha'),
              CommandPaletteItem(label: 'Beta'),
              CommandPaletteItem(label: 'Gamma'),
            ],
            onSelect: (item) {
              selectedItem = item;
              return null;
            },
            child: Text('bg'),
          ),
        ),
      );

      // Move down once to select "Beta"
      tester.sendSpecialKey(KeyType.down);
      tester.sendSpecialKey(KeyType.enter);
      expect(selectedItem, isNotNull);
      expect(selectedItem!.label, equals('Beta'));
    });

    test('up arrow moves selection to previous item', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      CommandPaletteItem? selectedItem;

      await tester.pumpWidget(
        ThemeScope(
          theme: Theme.dark(),
          child: CommandPalette(
            open: true,
            items: [
              CommandPaletteItem(label: 'Alpha'),
              CommandPaletteItem(label: 'Beta'),
              CommandPaletteItem(label: 'Gamma'),
            ],
            onSelect: (item) {
              selectedItem = item;
              return null;
            },
            child: Text('bg'),
          ),
        ),
      );

      // Move down twice to Gamma, then up once back to Beta
      tester.sendSpecialKey(KeyType.down);
      tester.sendSpecialKey(KeyType.down);
      tester.sendSpecialKey(KeyType.up);
      tester.sendSpecialKey(KeyType.enter);
      expect(selectedItem, isNotNull);
      expect(selectedItem!.label, equals('Beta'));
    });

    test('down arrow wraps around to first item', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      CommandPaletteItem? selectedItem;

      await tester.pumpWidget(
        ThemeScope(
          theme: Theme.dark(),
          child: CommandPalette(
            open: true,
            items: [
              CommandPaletteItem(label: 'First'),
              CommandPaletteItem(label: 'Last'),
            ],
            onSelect: (item) {
              selectedItem = item;
              return null;
            },
            child: Text('bg'),
          ),
        ),
      );

      // Move down twice past the last item — should wrap to First
      tester.sendSpecialKey(KeyType.down);
      tester.sendSpecialKey(KeyType.down);
      tester.sendSpecialKey(KeyType.enter);
      expect(selectedItem, isNotNull);
      expect(selectedItem!.label, equals('First'));
    });

    test('keyboard navigation scrolls selected item into view', () async {
      final tester = WidgetTester(screenWidth: 60, screenHeight: 18);
      addTearDown(() => tester.dispose());

      await tester.pumpWidget(
        ThemeScope(
          theme: Theme.dark(),
          child: CommandPalette(
            open: true,
            maxHeight: 8,
            items: [
              for (var i = 0; i < 4; i++)
                CommandPaletteItem(label: 'Repo $i', group: 'Repository'),
              for (var i = 0; i < 4; i++)
                CommandPaletteItem(label: 'Nav $i', group: 'Navigation'),
            ],
            child: Text('bg'),
          ),
        ),
      );

      expect(tester.view, contains('Repo 0'));
      expect(tester.view, isNot(contains('Nav 3')));

      for (var i = 0; i < 7; i++) {
        tester.sendSpecialKey(KeyType.down);
      }

      expect(tester.view, contains('Nav 3'));
      expect(tester.view, isNot(contains('Repo 0')));
    });

    test('up arrow wraps around to last item', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      CommandPaletteItem? selectedItem;

      await tester.pumpWidget(
        ThemeScope(
          theme: Theme.dark(),
          child: CommandPalette(
            open: true,
            items: [
              CommandPaletteItem(label: 'First'),
              CommandPaletteItem(label: 'Last'),
            ],
            onSelect: (item) {
              selectedItem = item;
              return null;
            },
            child: Text('bg'),
          ),
        ),
      );

      // Move up from index 0 — should wrap to Last
      tester.sendSpecialKey(KeyType.up);
      tester.sendSpecialKey(KeyType.enter);
      expect(selectedItem, isNotNull);
      expect(selectedItem!.label, equals('Last'));
    });

    test('page down moves selection by ten items', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      CommandPaletteItem? selectedItem;

      await tester.pumpWidget(
        ThemeScope(
          theme: Theme.dark(),
          child: CommandPalette(
            open: true,
            items: [
              for (var i = 0; i < 25; i++) CommandPaletteItem(label: 'Item $i'),
            ],
            onSelect: (item) {
              selectedItem = item;
              return null;
            },
            child: Text('bg'),
          ),
        ),
      );

      tester.sendSpecialKey(KeyType.pageDown);
      tester.sendSpecialKey(KeyType.enter);
      expect(selectedItem, isNotNull);
      expect(selectedItem!.label, equals('Item 10'));
    });

    test('page up moves selection back by ten items', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      CommandPaletteItem? selectedItem;

      await tester.pumpWidget(
        ThemeScope(
          theme: Theme.dark(),
          child: CommandPalette(
            open: true,
            items: [
              for (var i = 0; i < 25; i++) CommandPaletteItem(label: 'Item $i'),
            ],
            onSelect: (item) {
              selectedItem = item;
              return null;
            },
            child: Text('bg'),
          ),
        ),
      );

      tester.sendSpecialKey(KeyType.end);
      tester.sendSpecialKey(KeyType.pageUp);
      tester.sendSpecialKey(KeyType.enter);
      expect(selectedItem, isNotNull);
      expect(selectedItem!.label, equals('Item 14'));
    });

    test('home and end jump to first and last items', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      CommandPaletteItem? selectedItem;

      await tester.pumpWidget(
        ThemeScope(
          theme: Theme.dark(),
          child: CommandPalette(
            open: true,
            items: [
              for (var i = 0; i < 25; i++) CommandPaletteItem(label: 'Item $i'),
            ],
            onSelect: (item) {
              selectedItem = item;
              return null;
            },
            child: Text('bg'),
          ),
        ),
      );

      tester.sendSpecialKey(KeyType.end);
      tester.sendSpecialKey(KeyType.enter);
      expect(selectedItem, isNotNull);
      expect(selectedItem!.label, equals('Item 24'));

      selectedItem = null;
      tester.sendSpecialKey(KeyType.home);
      tester.sendSpecialKey(KeyType.enter);
      expect(selectedItem, isNotNull);
      expect(selectedItem!.label, equals('Item 0'));
    });

    test('search typing still filters while palette is open', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      CommandPaletteItem? selectedItem;

      await tester.pumpWidget(
        ThemeScope(
          theme: Theme.dark(),
          child: CommandPalette(
            open: true,
            items: [
              CommandPaletteItem(label: 'Alpha'),
              CommandPaletteItem(label: 'Beta'),
              CommandPaletteItem(label: 'Gamma'),
            ],
            onSelect: (item) {
              selectedItem = item;
              return null;
            },
            child: Text('bg'),
          ),
        ),
      );

      // Printable keys must bubble past the navigation behavior (typeahead
      // disabled) to the search field, which refilters and resets selection.
      tester.typeText('bet');
      expect(tester.find.text('Beta'), isTrue);
      expect(tester.find.text('Alpha'), isFalse);
      expect(tester.find.text('Gamma'), isFalse);

      tester.sendSpecialKey(KeyType.enter);
      expect(selectedItem, isNotNull);
      expect(selectedItem!.label, equals('Beta'));
    });

    test('hover updates highlighted item without selecting it', () async {
      final tester = WidgetTester(screenWidth: 60, screenHeight: 18);
      addTearDown(() => tester.dispose());
      CommandPaletteItem? selectedItem;

      await tester.pumpWidget(
        ThemeScope(
          theme: Theme.dark(),
          child: CommandPalette(
            open: true,
            items: [
              CommandPaletteItem(label: 'Alpha'),
              CommandPaletteItem(label: 'Beta'),
            ],
            onSelect: (item) {
              selectedItem = item;
              return null;
            },
            child: Text('bg'),
          ),
        ),
      );

      final lines = tester.view.split('\n');
      final betaY = lines.indexWhere((line) => line.contains('Beta'));
      expect(betaY, greaterThanOrEqualTo(0));
      final betaX = lines[betaY].indexOf('Beta');
      expect(betaX, greaterThanOrEqualTo(0));

      tester.mouseMove(betaX, betaY);
      tester.sendSpecialKey(KeyType.enter);

      expect(selectedItem, isNotNull);
      expect(selectedItem!.label, equals('Beta'));
    });

    test('outside tap does not activate the app behind the palette', () async {
      final tester = WidgetTester(screenWidth: 80, screenHeight: 24);
      addTearDown(() => tester.dispose());
      var behindTaps = 0;
      var behindMouseMsgs = 0;
      CommandPaletteItem? selectedItem;

      await tester.pumpWidget(
        ThemeScope(
          theme: Theme.dark(),
          child: CommandPalette(
            open: true,
            items: [
              CommandPaletteItem(label: 'Alpha'),
              CommandPaletteItem(label: 'Beta'),
            ],
            onSelect: (item) {
              selectedItem = item;
              return null;
            },
            child: _MouseCountingButton(
              label: 'Behind',
              onTap: () => behindTaps++,
              onMouseMsg: () => behindMouseMsgs++,
            ),
          ),
        ),
      );

      // Behind controls sit at the top-left, under IgnorePointer and the
      // backdrop: a tap in the corner must not reach them (neither as a
      // tap nor as a raw MouseMsg), while the palette itself stays open.
      final beforeMouseMsgs = behindMouseMsgs;
      tester.tapAt(0, 0);
      expect(behindTaps, 0);
      expect(
        behindMouseMsgs,
        beforeMouseMsgs,
        reason: 'raw MouseMsg leaked to the child behind the palette',
      );

      // Palette items still receive taps.
      final beta = tester.locateText('Beta');
      expect(beta, isNotNull, reason: tester.view);
      tester.tapAt(beta!.x, beta.y);
      expect(selectedItem?.label, 'Beta');
      expect(behindTaps, 0);
    });

    test('search field click focuses it for typing', () async {
      final tester = WidgetTester(screenWidth: 80, screenHeight: 24);
      addTearDown(() => tester.dispose());

      await tester.pumpWidget(
        ThemeScope(
          theme: Theme.dark(),
          child: CommandPalette(
            open: true,
            items: [
              CommandPaletteItem(label: 'Alpha'),
              CommandPaletteItem(label: 'Beta'),
            ],
            child: Text('bg'),
          ),
        ),
      );

      final search = tester.locateText('Search');
      expect(search, isNotNull, reason: tester.view);
      tester.tapAt(search!.x, search.y);
      tester.typeText('bet');
      expect(tester.find.text('Beta'), isTrue);
      expect(tester.find.text('Alpha'), isFalse);
    });

    test('stores widget properties', () {
      final palette = CommandPalette(
        open: true,
        title: 'Test',
        hint: 'Search...',
        width: 50,
        maxHeight: 20,
        items: [CommandPaletteItem(label: 'a')],
        child: Text('bg'),
      );
      expect(palette.open, isTrue);
      expect(palette.title, equals('Test'));
      expect(palette.hint, equals('Search...'));
      expect(palette.width, equals(50));
      expect(palette.maxHeight, equals(20));
      expect(palette.items, hasLength(1));
    });

    test('item onSelect callback fires when selected', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      var itemCallbackFired = false;

      await tester.pumpWidget(
        ThemeScope(
          theme: Theme.dark(),
          child: CommandPalette(
            open: true,
            items: [
              CommandPaletteItem(
                label: 'Action',
                onSelect: () {
                  itemCallbackFired = true;
                  return null;
                },
              ),
            ],
            child: Text('bg'),
          ),
        ),
      );

      tester.sendSpecialKey(KeyType.enter);
      expect(itemCallbackFired, isTrue);
    });

    test('shows search placeholder text', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      await tester.pumpWidget(
        ThemeScope(
          theme: Theme.dark(),
          child: CommandPalette(
            open: true,
            items: [CommandPaletteItem(label: 'Item')],
            child: Text('bg'),
          ),
        ),
      );
      // Focused TextField renders a cursor cell at the first character.
      expect(tester.find.text('Search') || tester.find.text('earch'), isTrue);
    });

    test('shortcut property is stored on item', () {
      final item = CommandPaletteItem(label: 'Save', shortcut: 'ctrl+s');
      expect(item.shortcut, equals('ctrl+s'));
    });

    test('open defaults to false', () {
      final palette = CommandPalette(
        items: [CommandPaletteItem(label: 'a')],
        child: Text('bg'),
      );
      expect(palette.open, isFalse);
    });

    test('ranks exact matches above prefix matches', () {
      final matches = CommandPalette.matchItems([
        CommandPaletteItem(label: 'Open Folder'),
        CommandPaletteItem(label: 'Open'),
        CommandPaletteItem(label: 'Close'),
      ], 'open');

      expect(matches, hasLength(2));
      expect(matches.first.item.label, equals('Open'));
      expect(matches[1].item.label, equals('Open Folder'));
      expect(matches.first.evidence, containsPair('label:exact', 10000));
    });

    test('sorting is deterministic for equal-score matches', () {
      final matches = CommandPalette.matchItems([
        CommandPaletteItem(label: 'Alpine'),
        CommandPaletteItem(label: 'Alpha'),
        CommandPaletteItem(label: 'Almanac'),
      ], 'al');

      expect(matches, hasLength(3));
      final labels = matches.map((match) => match.item.label).toList();
      expect(labels, equals(['Almanac', 'Alpha', 'Alpine']));
      expect(matches.first.score, equals(matches[1].score));
    });

    test(
      'populates evidence ledger on match and preserves deterministic ordering',
      () {
        final typoMatches = CommandPalette.matchItems([
          CommandPaletteItem(label: 'Save'),
          CommandPaletteItem(label: 'Close'),
        ], 'svae');

        expect(typoMatches, hasLength(1));
        expect(typoMatches.first.item.label, equals('Save'));
        expect(typoMatches.first.evidence.keys, contains('label:typo'));
      },
    );
  });
}

/// Stand-in for app content behind the palette: a tappable button that
/// also records every raw [MouseMsg] its state sees in the update phase.
class _MouseCountingButton extends StatefulWidget {
  _MouseCountingButton({
    required this.label,
    required this.onTap,
    required this.onMouseMsg,
  });

  final String label;
  final void Function() onTap;
  final void Function() onMouseMsg;

  @override
  State<_MouseCountingButton> createState() => _MouseCountingButtonState();
}

class _MouseCountingButtonState extends State<_MouseCountingButton> {
  @override
  Cmd? handleUpdate(Msg msg) {
    if (msg is MouseMsg) widget.onMouseMsg();
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {
        widget.onTap();
        return null;
      },
      child: Text(widget.label),
    );
  }
}
