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

  group('NavigationList grouped mode', () {
    test('renders headers and separators in projection order', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);

      await tester.pumpWidget(
        NavigationList<String>(
          items: const ['Apple', 'Banana', 'Carrot', 'Celery'],
          value: 'Apple',
          groupOf: (index, item) => index < 2 ? 'Fruits' : 'Vegetables',
          separatorBetweenGroups: true,
          keyOf: (item) => item,
          onChanged: (_) => null,
        ),
      );

      expect(tester.find.text('Fruits'), isTrue);
      expect(tester.find.text('Vegetables'), isTrue);
      expect(tester.find.text('>* Apple'), isTrue);
      expect(tester.find.text('   Banana'), isTrue);
      expect(tester.find.text('   Carrot'), isTrue);
      expect(tester.find.text('   Celery'), isTrue);

      // Order: Fruits header, items, separator, Vegetables header, items.
      final fruitsY = tester.locateText('Fruits')!.y;
      final appleY = tester.locateText('>* Apple')!.y;
      final bananaY = tester.locateText('   Banana')!.y;
      final separatorY = tester.locateText('─' * 40)!.y;
      final vegetablesY = tester.locateText('Vegetables')!.y;
      final carrotY = tester.locateText('   Carrot')!.y;
      final celeryY = tester.locateText('   Celery')!.y;
      expect(fruitsY, lessThan(appleY));
      expect(appleY, lessThan(bananaY));
      expect(bananaY, lessThan(separatorY));
      expect(separatorY, lessThan(vegetablesY));
      expect(vegetablesY, lessThan(carrotY));
      expect(carrotY, lessThan(celeryY));

      // Exactly one default themed divider sits between the two groups.
      expect(tester.find.byType<Divider>().length, 1);
    });

    test('collapses consecutive group and predicate separators', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);

      await tester.pumpWidget(
        NavigationList<String>(
          items: const ['Alpha', 'Beta', 'Gamma'],
          value: 'Alpha',
          groupOf: (index, item) => index < 2 ? 'one' : 'two',
          headerOf: (group) => group == 'one' ? 'One' : 'Two',
          separatorBetweenGroups: true,
          separatorAfter: (index, item) => index == 1,
          separatorText: '---',
          onChanged: (_) => null,
        ),
      );

      expect(tester.find.text('One'), isTrue);
      expect(tester.find.text('Two'), isTrue);
      expect(tester.find.text('---'), isTrue);
      expect(tester.find.byType<Divider>().length, 0);

      int separatorCount() => tester.find
          .byType<Text>()
          .where((element) => (element.widget as Text).data == '---')
          .length;
      expect(
        separatorCount(),
        1,
        reason: 'group boundary and separatorAfter collapse to one row',
      );

      final betaY = tester.locateText('   Beta')!.y;
      final separatorY = tester.locateText('---')!.y;
      final twoY = tester.locateText('Two')!.y;
      expect(betaY, lessThan(separatorY));
      expect(separatorY, lessThan(twoY));
    });

    test('navigation and typeahead use item indices across groups', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      final proposals = <String>[];
      final specs = <String, NavigationListItemSpec<String>>{};

      await tester.pumpWidget(
        NavigationList<String>(
          items: const ['Apple', 'Banana', 'Carrot', 'Celery'],
          value: 'Apple',
          groupOf: (index, item) => index < 2 ? 'Fruits' : 'Vegetables',
          separatorBetweenGroups: true,
          keyOf: (item) => item,
          autofocus: true,
          itemBuilder: (context, spec) {
            specs[spec.label] = spec;
            return NavigationList.defaultItemBuilder(context, spec);
          },
          onChanged: (value) {
            proposals.add(value);
            return null;
          },
        ),
      );

      expect(tester.find.text('>* Apple'), isTrue);
      expect(specs['Apple']!.index, 0);
      expect(specs['Apple']!.group, 'Fruits');
      expect(specs['Apple']!.groupLabel, 'Fruits');

      // Arrows move between item rows; headers and separators are skipped.
      tester.sendSpecialKey(KeyType.down);
      expect(tester.find.text('>  Banana'), isTrue);
      expect(specs['Banana']!.index, 1);
      expect(specs['Banana']!.highlighted, isTrue);
      expect(specs['Banana']!.isItem, isTrue);
      expect(specs['Banana']!.isHeader, isFalse);
      expect(specs['Banana']!.isSeparator, isFalse);
      expect(tester.find.text('>Fruits'), isFalse);

      tester.sendSpecialKey(KeyType.down);
      expect(tester.find.text('>  Carrot'), isTrue);
      expect(specs['Carrot']!.index, 2);
      expect(specs['Carrot']!.group, 'Vegetables');
      expect(specs['Carrot']!.groupLabel, 'Vegetables');

      // Up crosses the header and separator boundary back to Banana.
      tester.sendSpecialKey(KeyType.up);
      expect(tester.find.text('>  Banana'), isTrue);

      // Typeahead matches item labels only; header text is not in the item
      // projection, so "v" does not move or highlight a header.
      tester.sendKey('v');
      expect(tester.find.text('>  Banana'), isTrue);
      tester.sendKey('c');
      expect(tester.find.text('>  Carrot'), isTrue);

      // Activation proposes the item, not a structural row.
      tester.sendSpecialKey(KeyType.enter);
      expect(proposals, <String>['Carrot']);
      expect(
        specs.keys,
        containsAll(<String>['Apple', 'Banana', 'Carrot', 'Celery']),
      );
      expect(specs.containsKey('Fruits'), isFalse);
      expect(specs.containsKey('Vegetables'), isFalse);
    });

    test('selection toggles item indices across structural rows', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      final proposals = <List<String>>[];
      final specs = <String, NavigationListItemSpec<String>>{};

      await tester.pumpWidget(
        NavigationList<String>(
          items: const ['Apple', 'Banana', 'Carrot', 'Celery'],
          selectionMode: NavigationSelectionMode.multiple,
          initialSelectedValues: const ['Banana'],
          groupOf: (index, item) => index < 2 ? 'Fruits' : 'Vegetables',
          separatorBetweenGroups: true,
          keyOf: (item) => item,
          autofocus: true,
          itemBuilder: (context, spec) {
            specs[spec.label] = spec;
            return NavigationList.defaultItemBuilder(context, spec);
          },
          onSelectionChanged: (values) {
            proposals.add(values);
            return null;
          },
        ),
      );

      // Seeded selection lands on Banana (item index 1) even though headers
      // and separators shift its drawable row.
      expect(tester.find.text('>  Apple'), isTrue);
      expect(tester.find.text(' * Banana'), isTrue);
      expect(specs['Banana']!.index, 1);
      expect(specs['Banana']!.selected, isTrue);

      tester.sendSpecialKey(KeyType.down);
      expect(tester.find.text('>* Banana'), isTrue);
      expect(specs['Banana']!.highlighted, isTrue);

      // Space toggles the highlighted item off and back on.
      tester.sendSpecialKey(KeyType.space);
      expect(proposals, [<String>[]]);
      expect(specs['Banana']!.selected, isFalse);

      tester.sendSpecialKey(KeyType.space);
      expect(proposals.last, <String>['Banana']);
      expect(specs['Banana']!.selected, isTrue);

      // Moving across the group boundary highlights Carrot (item index 2),
      // and Space adds it without selecting headers or separators.
      tester.sendSpecialKey(KeyType.down);
      expect(tester.find.text('>  Carrot'), isTrue);
      expect(specs['Carrot']!.index, 2);
      expect(specs['Carrot']!.selected, isFalse);

      tester.sendSpecialKey(KeyType.space);
      expect(proposals.last, <String>['Banana', 'Carrot']);
      expect(specs['Carrot']!.selected, isTrue);
      expect(
        specs.keys,
        containsAll(<String>['Apple', 'Banana', 'Carrot', 'Celery']),
      );
      expect(specs.containsKey('Fruits'), isFalse);
      expect(specs.containsKey('Vegetables'), isFalse);
    });

    test(
      'custom header and separator builders receive structural facts',
      () async {
        final tester = WidgetTester();
        addTearDown(tester.dispose);
        final itemSpecs = <String, NavigationListItemSpec<String>>{};
        final headerSpecs = <String, NavigationListRowSpec>{};
        final separatorSpecs = <String, NavigationListRowSpec>{};

        await tester.pumpWidget(
          NavigationList<String>(
            items: const ['Apple', 'Banana', 'Carrot'],
            value: 'Apple',
            groupOf: (index, item) => index < 2 ? 'fruit' : 'veg',
            headerOf: (group) => switch (group) {
              'fruit' => 'Fruits',
              'veg' => 'Vegetables',
              _ => null,
            },
            separatorBetweenGroups: true,
            separatorText: '--',
            itemBuilder: (context, spec) {
              itemSpecs[spec.label] = spec;
              return NavigationList.defaultItemBuilder(context, spec);
            },
            headerBuilder: (context, spec) {
              headerSpecs[spec.label] = spec;
              return Text('== ${spec.label} ==');
            },
            separatorBuilder: (context, spec) {
              separatorSpecs[spec.label] = spec;
              return Text('[${spec.label}]');
            },
            onChanged: (_) => null,
          ),
        );

        expect(tester.find.text('== Fruits =='), isTrue);
        expect(tester.find.text('== Vegetables =='), isTrue);
        expect(tester.find.text('[--]'), isTrue);
        expect(tester.find.text('>* Apple'), isTrue);

        // itemBuilder only ran for item rows.
        expect(itemSpecs.keys, <String>['Apple', 'Banana', 'Carrot']);
        expect(headerSpecs.keys, <String>['Fruits', 'Vegetables']);
        expect(separatorSpecs.keys, <String>['--']);

        final fruits = headerSpecs['Fruits']!;
        expect(fruits.kind, NavigationListRowKind.header);
        expect(fruits.isHeader, isTrue);
        expect(fruits.isItem, isFalse);
        expect(fruits.isSeparator, isFalse);
        expect(fruits.label, 'Fruits');
        expect(fruits.group, 'fruit');
        expect(fruits.groupLabel, 'Fruits');

        final separator = separatorSpecs['--']!;
        expect(separator.kind, NavigationListRowKind.separator);
        expect(separator.isSeparator, isTrue);
        expect(separator.isItem, isFalse);
        expect(separator.isHeader, isFalse);
        expect(separator.group, isNull);
        expect(separator.groupLabel, isNull);

        // Item specs carry their section facts.
        expect(itemSpecs['Apple']!.group, 'fruit');
        expect(itemSpecs['Apple']!.groupLabel, 'Fruits');
        expect(itemSpecs['Carrot']!.group, 'veg');
        expect(itemSpecs['Carrot']!.groupLabel, 'Vegetables');
      },
    );

    test('default structural builders work when passed directly', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);

      await tester.pumpWidget(
        NavigationList<String>(
          items: const ['Apple', 'Carrot'],
          value: 'Apple',
          groupOf: (index, item) => index == 0 ? 'Fruits' : 'Vegetables',
          separatorBetweenGroups: true,
          headerBuilder: NavigationList.defaultHeaderBuilder,
          separatorBuilder: NavigationList.defaultSeparatorBuilder,
          onChanged: (_) => null,
        ),
      );

      expect(tester.find.text('Fruits'), isTrue);
      expect(tester.find.text('Vegetables'), isTrue);
      expect(tester.find.text('>* Apple'), isTrue);
      expect(tester.find.text('   Carrot'), isTrue);
      expect(tester.find.byType<Divider>().length, 1);
    });
  });
}
