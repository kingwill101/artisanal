import 'package:artisanal_widgets/widgets.dart';
import 'package:test/test.dart';
import 'package:artisanal_widgets/testing.dart';

void main() {
  group('WhichKeyPanel', () {
    test('renders prefix and continuation keys', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      await tester.pumpWidget(
        ThemeScope(
          theme: Theme.dark(),
          child: WhichKeyPanel(
            prefixLabel: 'ctrl+x',
            entries: const [
              WhichKeyEntry(
                keyLabel: 'b',
                description: 'sidebar',
                group: 'nav',
              ),
              WhichKeyEntry(keyLabel: 'm', description: 'models', group: 'nav'),
            ],
          ),
        ),
      );

      expect(tester.find.text('which-key'), isTrue);
      expect(tester.find.text('ctrl+x'), isTrue);
      expect(tester.find.text('sidebar'), isTrue);
      expect(tester.find.text('models'), isTrue);
    });

    test('empty entries shows placeholder', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      await tester.pumpWidget(
        ThemeScope(
          theme: Theme.dark(),
          child: WhichKeyPanel(entries: const []),
        ),
      );
      expect(tester.find.text('No bindings'), isTrue);
    });
  });
}
