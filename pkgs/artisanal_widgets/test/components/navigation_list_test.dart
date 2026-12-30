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
  });

  final List<String> items;
  final String initialValue;
  final List<String> proposals;
  final bool applyProposals;
  final bool Function(String item)? enabledOf;
  final List<String> Function(String item)? keywordsOf;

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
