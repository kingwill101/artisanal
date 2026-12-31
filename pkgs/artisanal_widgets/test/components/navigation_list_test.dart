import 'package:artisanal/runtime.dart' show Cmd, Key, KeyMsg, KeyType;
import 'package:artisanal_widgets/widgets.dart' hide Key;
import 'package:artisanal_widgets/testing.dart';
import 'package:test/test.dart';

class _ControlledHost extends StatefulWidget {
  _ControlledHost({
    required this.items,
    required this.initialValue,
    required this.proposals,
    this.applyProposals = false,
    this.enabledOf,
    this.keywordsOf,
    this.itemBuilder,
  });

  final List<String> items;
  final String initialValue;
  final List<String> proposals;
  final bool applyProposals;
  final bool Function(String item)? enabledOf;
  final List<String> Function(String item)? keywordsOf;
  final NavigationListItemBuilder<String>? itemBuilder;

  @override
  State<_ControlledHost> createState() => _ControlledHostState();
}

class _ControlledHostState extends State<_ControlledHost> {
  late String _value = widget.initialValue;

  Cmd? _onChanged(String value) {
    widget.proposals.add(value);
    if (widget.applyProposals) {
      setState(() {
        _value = value;
      });
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return NavigationList<String>(
      items: widget.items,
      value: _value,
      keyOf: (item) => item,
      enabledOf: widget.enabledOf,
      keywordsOf: widget.keywordsOf,
      itemBuilder: widget.itemBuilder,
      focusId: 'navigation-list',
      onChanged: _onChanged,
    );
  }
}

class _ControlledSelectionHost extends StatefulWidget {
  _ControlledSelectionHost({
    required this.items,
    required this.initialSelectedValues,
    required this.proposals,
    this.applyProposals = false,
  });

  final List<String> items;
  final List<String> initialSelectedValues;
  final List<List<String>> proposals;
  final bool applyProposals;

  @override
  State<_ControlledSelectionHost> createState() =>
      _ControlledSelectionHostState();
}

class _ControlledSelectionHostState extends State<_ControlledSelectionHost> {
  late List<String> _selected = List<String>.of(widget.initialSelectedValues);

  Cmd? _onSelectionChanged(List<String> values) {
    widget.proposals.add(values);
    if (widget.applyProposals) {
      setState(() {
        _selected = List<String>.of(values);
      });
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return NavigationList<String>(
      items: widget.items,
      selectionMode: NavigationSelectionMode.multiple,
      selectedValues: _selected,
      focusId: 'controlled-selection-list',
      onSelectionChanged: _onSelectionChanged,
    );
  }
}

class _RebindingHost extends StatefulWidget {
  _RebindingHost();

  @override
  State<_RebindingHost> createState() => _RebindingHostState();
}

class _RebindingHostState extends State<_RebindingHost> {
  var _items = <String>['Alpha', 'Beta', 'Gamma'];
  var _value = 'Alpha';
  var _wrap = false;

  Cmd? _onChanged(String value) {
    setState(() {
      _value = value;
      _items = <String>[value, ..._items.where((item) => item != value)];
      _wrap = true;
    });
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return NavigationList<String>(
      items: _items,
      value: _value,
      keyOf: (item) => item,
      wrap: _wrap,
      focusId: 'rebinding-list',
      onChanged: _onChanged,
    );
  }
}

void main() {
  group('NavigationList', () {
    test(
      'uses shared behavior for navigation, skipping, and typeahead',
      () async {
        final tester = WidgetTester();
        addTearDown(tester.dispose);
        final proposals = <String>[];

        await tester.pumpWidget(
          _ControlledHost(
            items: const ['Alpha', 'Beta', 'Gamma', 'Delta'],
            initialValue: 'Alpha',
            proposals: proposals,
            enabledOf: (item) => item != 'Gamma',
            keywordsOf: (item) =>
                item == 'Delta' ? const ['fourth', 'omega'] : const [],
          ),
        );

        expect(tester.find.text('>* Alpha'), isTrue);
        expect(tester.find.text('   Beta'), isTrue);

        // Focus the list by tapping a row, then navigate with the shared
        // behavior. Disabled Gamma is skipped.
        tester.tapAt(0, 0);
        tester.sendSpecialKey(KeyType.down);
        expect(tester.find.text(' * Alpha'), isTrue);
        expect(tester.find.text('>  Beta'), isTrue);

        tester.sendSpecialKey(KeyType.down);
        expect(tester.find.text('>  Delta'), isTrue);
        expect(tester.find.text(' * Alpha'), isTrue);

        // Typeahead uses the item label/keywords; timeout is injected.
        tester.sendSpecialKey(KeyType.home);
        expect(tester.find.text('>* Alpha'), isTrue);
        tester.sendKey('o');
        expect(tester.find.text('>  Delta'), isTrue);

        // Activation is a proposal: the controlled value does not change.
        tester.sendSpecialKey(KeyType.enter);
        expect(proposals, <String>['Delta']);
        expect(tester.find.text(' * Alpha'), isTrue);
      },
    );

    test('host commit updates the controlled selection marker', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      final proposals = <String>[];

      await tester.pumpWidget(
        _ControlledHost(
          items: const ['Alpha', 'Beta'],
          initialValue: 'Alpha',
          proposals: proposals,
          applyProposals: true,
        ),
      );

      tester.tapAt(0, 0);
      tester.sendSpecialKey(KeyType.down);
      tester.sendSpecialKey(KeyType.enter);

      expect(proposals, <String>['Beta']);
      expect(tester.find.text('>* Beta'), isTrue);
      expect(tester.find.text('   Alpha'), isTrue);
    });

    test('rebinds source and wrap options when the host rebuilds', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);

      await tester.pumpWidget(_RebindingHost());
      tester.tapAt(0, 0);
      tester.sendSpecialKey(KeyType.down);
      expect(tester.find.text(' * Alpha'), isTrue);
      expect(tester.find.text('>  Beta'), isTrue);

      tester.sendSpecialKey(KeyType.enter);
      expect(tester.find.text('>* Beta'), isTrue);
      expect(tester.find.text('   Alpha'), isTrue);

      tester.sendSpecialKey(KeyType.up);
      expect(tester.find.text(' * Beta'), isTrue);
      expect(tester.find.text('>  Gamma'), isTrue);
    });

    test(
      'custom item builder draws rich rows without changing interaction',
      () async {
        final tester = WidgetTester();
        addTearDown(tester.dispose);
        final proposals = <String>[];
        final specs = <String, NavigationListItemSpec<String>>{};
        const icons = <String, String>{
          'Deploy': '◆',
          'Build': '▣',
          'Legacy': '◇',
          'Docs': '●',
        };

        Widget richBuilder(
          BuildContext context,
          NavigationListItemSpec<String> spec,
        ) {
          specs[spec.item] = spec;
          final theme = ThemeScope.of(context);
          final cursor = spec.highlighted ? (spec.focused ? '»' : '>') : ' ';
          final selection = spec.selected ? '*' : ' ';
          final icon = spec.enabled ? icons[spec.item]! : '⊘';
          final titleStyle = theme.bodyMedium.copy()
            ..foreground(
              spec.enabled
                  ? (spec.selected ? theme.primary : theme.onSurface)
                  : theme.muted,
            );
          if (spec.highlighted) titleStyle.bold();
          final subtitleStyle = theme.bodySmall.copy()..foreground(theme.muted);
          return Row(
            gap: 1,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('$cursor$selection$icon', style: titleStyle),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(spec.label, style: titleStyle),
                    Text('line 2 for ${spec.label}', style: subtitleStyle),
                  ],
                ),
              ),
              Badge(
                spec.selected
                    ? 'ACTIVE'
                    : spec.disabled
                    ? 'OFFLINE'
                    : 'READY',
              ),
            ],
          );
        }

        await tester.pumpWidget(
          _ControlledHost(
            items: const ['Deploy', 'Build', 'Legacy', 'Docs'],
            initialValue: 'Deploy',
            proposals: proposals,
            applyProposals: true,
            enabledOf: (item) => item != 'Legacy',
            keywordsOf: (item) =>
                item == 'Docs' ? const ['guidebook'] : const [],
            itemBuilder: richBuilder,
          ),
        );

        // The custom rows draw icon, two-line text, and trailing badge from
        // the spec facts.
        expect(tester.find.text('>*◆ Deploy'), isTrue);
        expect(tester.find.text('line 2 for Deploy'), isTrue);
        expect(tester.find.text('ACTIVE'), isTrue);
        expect(tester.find.text('  ⊘ Legacy'), isTrue);
        expect(tester.find.text('OFFLINE'), isTrue);
        expect(specs['Deploy']!.label, 'Deploy');
        expect(specs['Deploy']!.index, 0);
        expect(specs['Deploy']!.enabled, isTrue);
        expect(specs['Deploy']!.disabled, isFalse);
        expect(specs['Deploy']!.highlighted, isTrue);
        expect(specs['Deploy']!.selected, isTrue);
        expect(specs['Deploy']!.focused, isFalse);
        expect(specs['Legacy']!.enabled, isFalse);
        expect(specs['Legacy']!.disabled, isTrue);

        // Tapping focuses the list; the focused fact reaches the builder.
        tester.tapAt(0, 0);
        expect(tester.find.text('»*◆ Deploy'), isTrue);
        expect(specs['Deploy']!.focused, isTrue);

        // Arrows move the highlight and skip the disabled custom row.
        tester.sendSpecialKey(KeyType.down);
        expect(tester.find.text('» ▣ Build'), isTrue);
        expect(specs['Build']!.highlighted, isTrue);
        expect(specs['Deploy']!.highlighted, isFalse);

        tester.sendSpecialKey(KeyType.down);
        expect(tester.find.text('» ● Docs'), isTrue);
        expect(tester.find.text('» ⊘ Legacy'), isFalse);
        expect(specs['Legacy']!.highlighted, isFalse);
        expect(specs['Docs']!.highlighted, isTrue);

        // Typeahead matches labels and keywords, not the custom drawing.
        tester.sendSpecialKey(KeyType.home);
        expect(tester.find.text('»*◆ Deploy'), isTrue);
        tester.sendKey('b');
        expect(tester.find.text('» ▣ Build'), isTrue);
        tester.sendSpecialKey(KeyType.home);
        tester.sendKey('g');
        expect(tester.find.text('» ● Docs'), isTrue);

        // Activation still proposes through onChanged and the host commit
        // updates the selected fact used by the custom row.
        tester.sendSpecialKey(KeyType.enter);
        expect(proposals, <String>['Docs']);
        expect(specs['Docs']!.selected, isTrue);
        expect(specs['Deploy']!.selected, isFalse);
        expect(tester.find.text('»*● Docs'), isTrue);
      },
    );

    test(
      'custom item builder can delegate plain rows to defaultItemBuilder',
      () async {
        final tester = WidgetTester();
        addTearDown(tester.dispose);
        final proposals = <String>[];

        Widget mixedBuilder(
          BuildContext context,
          NavigationListItemSpec<String> spec,
        ) {
          if (spec.item != 'Featured') {
            return NavigationList.defaultItemBuilder(context, spec);
          }
          final cursor = spec.highlighted ? '>' : ' ';
          final selection = spec.selected ? '*' : ' ';
          return Text('$cursor$selection★ ${spec.label}');
        }

        await tester.pumpWidget(
          _ControlledHost(
            items: const ['Alpha', 'Featured', 'Gamma'],
            initialValue: 'Alpha',
            proposals: proposals,
            applyProposals: true,
            itemBuilder: mixedBuilder,
          ),
        );

        expect(tester.find.text('>* Alpha'), isTrue);
        expect(tester.find.text('  ★ Featured'), isTrue);
        expect(tester.find.text('   Gamma'), isTrue);

        tester.tapAt(0, 0);
        tester.sendSpecialKey(KeyType.down);
        expect(tester.find.text(' * Alpha'), isTrue);
        expect(tester.find.text('> ★ Featured'), isTrue);

        tester.sendSpecialKey(KeyType.enter);
        expect(proposals, <String>['Featured']);
        expect(tester.find.text('>*★ Featured'), isTrue);
        expect(tester.find.text('   Alpha'), isTrue);
        expect(tester.find.text('   Gamma'), isTrue);
      },
    );

    test(
      'defaultItemBuilder keeps default rendering when passed directly',
      () async {
        final tester = WidgetTester();
        addTearDown(tester.dispose);

        await tester.pumpWidget(
          NavigationList<String>(
            items: const ['Alpha', 'Beta'],
            value: 'Alpha',
            itemBuilder: NavigationList.defaultItemBuilder,
            onChanged: (_) => null,
          ),
        );

        expect(tester.find.text('>* Alpha'), isTrue);
        expect(tester.find.text('   Beta'), isTrue);
      },
    );

    test('item builder errors reach the build error boundary', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);

      await tester.pumpWidget(
        NavigationList<String>(
          items: const ['Alpha'],
          itemBuilder: (context, spec) => throw StateError('row blew up'),
        ),
      );

      expect(tester.find.byType<TUIErrorWidget>(), isNotEmpty);
      expect(tester.find.text('Build failed in '), isTrue);
      expect(tester.find.text('row blew up'), isTrue);
    });

    test(
      'uncontrolled defaultValue seeds selection and updates internally',
      () async {
        final tester = WidgetTester();
        addTearDown(tester.dispose);
        final proposals = <String>[];

        await tester.pumpWidget(
          NavigationList<String>(
            items: const ['Alpha', 'Beta', 'Gamma'],
            defaultValue: 'Beta',
            focusId: 'uncontrolled-list',
            onChanged: (value) {
              proposals.add(value);
              return null;
            },
          ),
        );

        // default is a seed only: highlighted and selected at mount.
        expect(tester.find.text('>* Beta'), isTrue);
        expect(tester.find.text('   Alpha'), isTrue);

        tester.tapAt(0, 0);
        tester.sendSpecialKey(KeyType.down);
        expect(tester.find.text('>  Gamma'), isTrue);

        tester.sendSpecialKey(KeyType.enter);
        expect(proposals, <String>['Gamma']);
        expect(tester.find.text('>* Gamma'), isTrue);
        expect(tester.find.text('   Beta'), isTrue);

        // defaultValue does not lock the widget to its initial selection.
        tester.sendSpecialKey(KeyType.up);
        tester.sendSpecialKey(KeyType.enter);
        expect(proposals, <String>['Gamma', 'Beta']);
        expect(tester.find.text('>* Beta'), isTrue);
      },
    );

    test(
      'controlled value wins over defaultValue and rejects proposals',
      () async {
        final tester = WidgetTester();
        addTearDown(tester.dispose);
        final proposals = <String>[];

        await tester.pumpWidget(
          NavigationList<String>(
            items: const ['Alpha', 'Beta', 'Gamma'],
            value: 'Alpha',
            defaultValue: 'Gamma',
            focusId: 'controlled-list',
            onChanged: (value) {
              proposals.add(value);
              return null;
            },
          ),
        );

        expect(tester.find.text('>* Alpha'), isTrue);
        expect(tester.find.text('   Gamma'), isTrue);

        tester.tapAt(0, 0);
        tester.sendSpecialKey(KeyType.down);
        tester.sendSpecialKey(KeyType.enter);
        expect(proposals, <String>['Beta']);
        expect(
          tester.find.text(' * Alpha'),
          isTrue,
          reason: 'host rejection leaves controlled selection unchanged',
        );
        expect(tester.find.text('   Gamma'), isTrue);
      },
    );

    test('disposes its behavior when unmounted', () async {
      final tester = WidgetTester();
      await tester.pumpWidget(
        NavigationList<String>(
          items: const ['Alpha', 'Beta'],
          value: 'Alpha',
          onChanged: (_) => null,
        ),
      );

      await tester.dispose();
    });
  });

  group('NavigationList selection', () {
    test('uncontrolled selection seeds once and Space toggles it', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      final proposals = <List<String>>[];

      await tester.pumpWidget(
        NavigationList<String>(
          items: const ['Alpha', 'Beta', 'Gamma'],
          selectionMode: NavigationSelectionMode.multiple,
          initialSelectedValues: const ['Beta'],
          focusId: 'uncontrolled-selection-list',
          onSelectionChanged: (values) {
            proposals.add(values);
            return null;
          },
        ),
      );

      // The seed marks Beta without moving the highlight off the first row.
      expect(tester.find.text('>  Alpha'), isTrue);
      expect(tester.find.text(' * Beta'), isTrue);
      expect(tester.find.text('   Gamma'), isTrue);

      tester.tapAt(0, 0);
      tester.sendSpecialKey(KeyType.down);
      expect(tester.find.text('>* Beta'), isTrue);

      // Space toggles the highlighted row off, then back on.
      tester.sendSpecialKey(KeyType.space);
      expect(proposals, [<String>[]]);
      expect(tester.find.text('>  Beta'), isTrue);
      expect(tester.find.text('   Alpha'), isTrue);

      tester.sendSpecialKey(KeyType.space);
      expect(proposals.last, <String>['Beta']);
      expect(tester.find.text('>* Beta'), isTrue);

      tester.sendSpecialKey(KeyType.down);
      expect(tester.find.text('>  Gamma'), isTrue);
      tester.sendSpecialKey(KeyType.space);
      expect(proposals.last, <String>['Beta', 'Gamma']);
      expect(tester.find.text('>* Gamma'), isTrue);
      expect(tester.find.text(' * Beta'), isTrue);
    });

    test(
      'single selection mode replaces the selection and toggles off',
      () async {
        final tester = WidgetTester();
        addTearDown(tester.dispose);
        final proposals = <List<String>>[];

        await tester.pumpWidget(
          NavigationList<String>(
            items: const ['Alpha', 'Beta', 'Gamma'],
            selectionMode: NavigationSelectionMode.single,
            initialSelectedValues: const ['Alpha'],
            focusId: 'single-selection-list',
            onSelectionChanged: (values) {
              proposals.add(values);
              return null;
            },
          ),
        );

        expect(tester.find.text('>* Alpha'), isTrue);
        expect(tester.find.text('   Beta'), isTrue);

        tester.tapAt(0, 0);
        tester.sendSpecialKey(KeyType.down);
        expect(tester.find.text(' * Alpha'), isTrue);
        expect(tester.find.text('>  Beta'), isTrue);

        tester.sendSpecialKey(KeyType.space);
        expect(proposals.last, <String>['Beta']);
        expect(tester.find.text('>* Beta'), isTrue);
        expect(tester.find.text('   Alpha'), isTrue);

        tester.sendSpecialKey(KeyType.down);
        tester.sendSpecialKey(KeyType.space);
        expect(proposals.last, <String>['Gamma']);
        expect(tester.find.text('>* Gamma'), isTrue);
        expect(tester.find.text('   Beta'), isTrue);

        tester.sendSpecialKey(KeyType.space);
        expect(proposals.last, <String>[]);
        expect(tester.find.text('>  Gamma'), isTrue);
      },
    );

    test(
      'controlled selection rejects proposals until the host accepts',
      () async {
        final tester = WidgetTester();
        addTearDown(tester.dispose);
        final proposals = <List<String>>[];

        await tester.pumpWidget(
          _ControlledSelectionHost(
            items: const ['Alpha', 'Beta', 'Gamma'],
            initialSelectedValues: const ['Alpha'],
            proposals: proposals,
          ),
        );

        expect(tester.find.text('>* Alpha'), isTrue);
        expect(tester.find.text('   Beta'), isTrue);

        tester.tapAt(0, 0);
        tester.sendSpecialKey(KeyType.space);
        expect(proposals, [<String>[]]);
        expect(
          tester.find.text('>* Alpha'),
          isTrue,
          reason: 'host rejection leaves controlled selection unchanged',
        );

        tester.sendSpecialKey(KeyType.down);
        tester.sendSpecialKey(KeyType.space);
        expect(proposals.last, <String>['Alpha', 'Beta']);
        expect(tester.find.text(' * Alpha'), isTrue);
        expect(tester.find.text('>  Beta'), isTrue);
      },
    );

    test('controlled selection commits when the host accepts', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      final proposals = <List<String>>[];

      await tester.pumpWidget(
        _ControlledSelectionHost(
          items: const ['Alpha', 'Beta', 'Gamma'],
          initialSelectedValues: const ['Alpha'],
          proposals: proposals,
          applyProposals: true,
        ),
      );

      expect(tester.find.text('>* Alpha'), isTrue);
      tester.tapAt(0, 0);
      tester.sendSpecialKey(KeyType.down);
      expect(tester.find.text(' * Alpha'), isTrue);
      expect(tester.find.text('>  Beta'), isTrue);

      tester.sendSpecialKey(KeyType.space);
      expect(proposals.last, <String>['Alpha', 'Beta']);
      expect(tester.find.text('>* Beta'), isTrue);
      expect(tester.find.text(' * Alpha'), isTrue);

      tester.sendSpecialKey(KeyType.space);
      expect(proposals.last, <String>['Alpha']);
      expect(tester.find.text('>  Beta'), isTrue);
      expect(tester.find.text(' * Alpha'), isTrue);
    });

    test('disabled items are not selectable', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      final proposals = <List<String>>[];

      await tester.pumpWidget(
        NavigationList<String>(
          items: const ['Blocked'],
          selectionMode: NavigationSelectionMode.multiple,
          enabledOf: (_) => false,
          autofocus: true,
          onSelectionChanged: (values) {
            proposals.add(values);
            return null;
          },
        ),
      );

      tester.sendSpecialKey(KeyType.space);
      expect(proposals, isEmpty);
      expect(tester.find.text('   Blocked'), isTrue);
    });

    test('Shift+Space range extension skips disabled rows', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      final proposals = <List<String>>[];

      await tester.pumpWidget(
        NavigationList<String>(
          items: const ['Alpha', 'Beta', 'Gamma', 'Delta'],
          selectionMode: NavigationSelectionMode.multiple,
          initialSelectedValues: const ['Alpha'],
          enabledOf: (item) => item != 'Beta',
          keyOf: (item) => item,
          focusId: 'range-selection-list',
          onSelectionChanged: (values) {
            proposals.add(values);
            return null;
          },
        ),
      );

      expect(tester.find.text('>* Alpha'), isTrue);
      expect(tester.find.text('   Beta'), isTrue);

      tester.tapAt(0, 0);
      tester.sendSpecialKey(KeyType.down);
      expect(tester.find.text('>  Gamma'), isTrue);

      tester.sendMsg(const KeyMsg(Key(KeyType.space, shift: true)));
      expect(proposals, [
        <String>['Alpha', 'Gamma'],
      ]);
      expect(tester.find.text(' * Alpha'), isTrue);
      expect(tester.find.text('   Beta'), isTrue);
      expect(tester.find.text('>* Gamma'), isTrue);

      tester.sendSpecialKey(KeyType.down);
      expect(tester.find.text('>  Delta'), isTrue);
      tester.sendSpecialKey(KeyType.space);
      expect(proposals.last, <String>['Alpha', 'Gamma', 'Delta']);
      expect(tester.find.text('   Beta'), isTrue);
    });

    test('selection survives item list updates when keys are stable', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      final proposals = <List<String>>[];

      Widget buildList(List<String> items) => NavigationList<String>(
        items: items,
        selectionMode: NavigationSelectionMode.multiple,
        initialSelectedValues: const ['Beta'],
        keyOf: (item) => item,
        focusId: 'stable-key-selection-list',
        onSelectionChanged: (values) {
          proposals.add(values);
          return null;
        },
      );

      await tester.pumpWidget(buildList(const ['Alpha', 'Beta', 'Gamma']));
      expect(tester.find.text('>  Alpha'), isTrue);
      expect(tester.find.text(' * Beta'), isTrue);

      // Removal and reordering keep Beta selected by its stable key.
      await tester.pumpWidget(buildList(const ['Gamma', 'Delta', 'Beta']));
      expect(tester.find.text(' * Beta'), isTrue);
      expect(tester.find.text('>* Beta'), isFalse);

      // A temporarily absent selection is retained by key.
      await tester.pumpWidget(buildList(const ['Gamma', 'Delta']));
      expect(tester.find.text(' * Beta'), isFalse);
      await tester.pumpWidget(buildList(const ['Beta', 'Gamma', 'Delta']));
      expect(tester.find.text(' * Beta'), isTrue);
      expect(proposals, isEmpty);
    });

    test('selection follows values across updates without keyOf', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      final proposals = <List<String>>[];

      Widget buildList(List<String> items) => NavigationList<String>(
        items: items,
        selectionMode: NavigationSelectionMode.multiple,
        initialSelectedValues: const ['Beta'],
        focusId: 'index-key-selection-list',
        onSelectionChanged: (values) {
          proposals.add(values);
          return null;
        },
      );

      await tester.pumpWidget(buildList(const ['Alpha', 'Beta', 'Gamma']));
      expect(tester.find.text(' * Beta'), isTrue);

      // Reordering moves Beta to index 0; selection follows the value.
      await tester.pumpWidget(buildList(const ['Beta', 'Gamma', 'Alpha']));
      expect(tester.find.text('>* Beta'), isTrue);
      expect(tester.find.text('   Alpha'), isTrue);
      expect(proposals, isEmpty);
    });

    test('Enter activation and Space selection stay independent', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      final activated = <String>[];
      final selections = <List<String>>[];

      await tester.pumpWidget(
        NavigationList<String>(
          items: const ['Alpha', 'Beta', 'Gamma'],
          defaultValue: 'Alpha',
          selectionMode: NavigationSelectionMode.multiple,
          focusId: 'interplay-list',
          onChanged: (value) {
            activated.add(value);
            return null;
          },
          onSelectionChanged: (values) {
            selections.add(values);
            return null;
          },
        ),
      );

      expect(tester.find.text('>  Alpha'), isTrue);
      expect(tester.find.text('   Beta'), isTrue);

      tester.tapAt(0, 0);
      tester.sendSpecialKey(KeyType.down);
      expect(tester.find.text('>  Beta'), isTrue);

      // Enter proposes activation and does not change selection.
      tester.sendSpecialKey(KeyType.enter);
      expect(activated, <String>['Beta']);
      expect(selections, isEmpty);
      expect(tester.find.text('>  Beta'), isTrue);

      // Space toggles selection and does not invoke activation.
      tester.sendSpecialKey(KeyType.space);
      expect(selections, [
        <String>['Beta'],
      ]);
      expect(activated, <String>['Beta']);
      expect(tester.find.text('>* Beta'), isTrue);
    });

    test('spec.selected reflects selection state instead of value', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      final specs = <String, NavigationListItemSpec<String>>{};

      await tester.pumpWidget(
        NavigationList<String>(
          items: const ['Alpha', 'Beta', 'Gamma'],
          value: 'Alpha',
          selectionMode: NavigationSelectionMode.multiple,
          initialSelectedValues: const ['Beta'],
          itemBuilder: (context, spec) {
            specs[spec.item] = spec;
            return NavigationList.defaultItemBuilder(context, spec);
          },
        ),
      );

      expect(specs['Alpha']!.highlighted, isTrue);
      expect(specs['Alpha']!.selected, isFalse);
      expect(specs['Beta']!.highlighted, isFalse);
      expect(specs['Beta']!.selected, isTrue);
      expect(specs['Gamma']!.selected, isFalse);
    });

    test('custom itemBuilder receives behavior-owned selected facts', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      final proposals = <List<String>>[];
      final specs = <String, NavigationListItemSpec<String>>{};
      const icons = <String, String>{
        'Deploy': '◆',
        'Build': '▣',
        'Legacy': '◇',
        'Docs': '●',
      };

      Widget richBuilder(
        BuildContext context,
        NavigationListItemSpec<String> spec,
      ) {
        specs[spec.item] = spec;
        final cursor = spec.highlighted ? (spec.focused ? '»' : '>') : ' ';
        final selection = spec.selected ? '*' : ' ';
        final icon = spec.enabled ? icons[spec.item]! : '⊘';
        return Row(
          gap: 1,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('$cursor$selection$icon'),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(spec.label),
                  Text(spec.selected ? 'chosen' : 'plain'),
                ],
              ),
            ),
            Badge(
              spec.selected
                  ? 'ACTIVE'
                  : spec.disabled
                  ? 'OFFLINE'
                  : 'READY',
            ),
          ],
        );
      }

      await tester.pumpWidget(
        NavigationList<String>(
          items: const ['Deploy', 'Build', 'Legacy', 'Docs'],
          selectionMode: NavigationSelectionMode.multiple,
          initialSelectedValues: const ['Deploy'],
          enabledOf: (item) => item != 'Legacy',
          keyOf: (item) => item,
          focusId: 'rich-selection-list',
          onSelectionChanged: (values) {
            proposals.add(values);
            return null;
          },
          itemBuilder: richBuilder,
        ),
      );

      expect(tester.find.text('>*◆ Deploy'), isTrue);
      expect(specs['Deploy']!.selected, isTrue);
      expect(specs['Build']!.selected, isFalse);
      expect(specs['Legacy']!.disabled, isTrue);
      expect(specs['Legacy']!.selected, isFalse);

      tester.tapAt(0, 0);
      expect(tester.find.text('»*◆ Deploy'), isTrue);
      tester.sendSpecialKey(KeyType.down);
      expect(tester.find.text('» ▣ Build'), isTrue);
      expect(specs['Deploy']!.selected, isTrue);
      expect(specs['Build']!.highlighted, isTrue);
      expect(specs['Build']!.selected, isFalse);

      tester.sendSpecialKey(KeyType.space);
      expect(proposals, [
        <String>['Deploy', 'Build'],
      ]);
      expect(tester.find.text('»*▣ Build'), isTrue);
      expect(specs['Deploy']!.selected, isTrue);
      expect(specs['Build']!.selected, isTrue);

      // Navigation still skips the disabled custom row; Space selects Docs.
      tester.sendSpecialKey(KeyType.down);
      expect(tester.find.text('» ● Docs'), isTrue);
      expect(specs['Legacy']!.highlighted, isFalse);
      expect(specs['Legacy']!.selected, isFalse);
      tester.sendSpecialKey(KeyType.space);
      expect(proposals.last, <String>['Deploy', 'Build', 'Docs']);
      expect(specs['Docs']!.selected, isTrue);
      expect(tester.find.text('»*● Docs'), isTrue);

      tester.sendSpecialKey(KeyType.space);
      expect(proposals.last, <String>['Deploy', 'Build']);
      expect(specs['Docs']!.selected, isFalse);
      expect(tester.find.text('» ● Docs'), isTrue);
    });

    test(
      'none mode ignores selection props and preserves F1 behavior',
      () async {
        final tester = WidgetTester();
        addTearDown(tester.dispose);
        final activated = <String>[];
        final selections = <List<String>>[];

        await tester.pumpWidget(
          NavigationList<String>(
            items: const ['Alpha', 'Beta'],
            value: 'Alpha',
            initialSelectedValues: const ['Beta'],
            focusId: 'none-selection-list',
            onChanged: (value) {
              activated.add(value);
              return null;
            },
            onSelectionChanged: (values) {
              selections.add(values);
              return null;
            },
          ),
        );

        expect(tester.find.text('>* Alpha'), isTrue);
        expect(tester.find.text('   Beta'), isTrue);

        tester.tapAt(0, 0);
        tester.sendSpecialKey(KeyType.space);
        expect(selections, isEmpty);
        expect(tester.find.text('>* Alpha'), isTrue);

        tester.sendSpecialKey(KeyType.enter);
        expect(activated, <String>['Alpha']);
        expect(selections, isEmpty);
      },
    );
  });
}
