import 'package:artisanal/runtime.dart' show Cmd, KeyType;
import 'package:artisanal_widgets/widgets.dart';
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
}
