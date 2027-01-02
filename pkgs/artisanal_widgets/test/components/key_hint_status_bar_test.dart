import 'package:artisanal/artisanal.dart';
import 'package:artisanal_widgets/widgets.dart';
import 'package:test/test.dart';
import 'package:artisanal_widgets/testing.dart';

void main() {
  group('KeyHint', () {
    test('renders key label and description', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      await tester.pumpWidget(
        ThemeScope(
          theme: Theme.dark(),
          child: KeyHint(keyLabel: 'esc', description: 'quit'),
        ),
      );
      expect(tester.find.text('esc'), isTrue);
      expect(tester.find.text('quit'), isTrue);
    });

    test('onTap fires when the hint is clicked', () async {
      final tester = WidgetTester(screenWidth: 40, screenHeight: 6);
      addTearDown(() => tester.dispose());
      var taps = 0;

      await tester.pumpWidget(
        ThemeScope(
          theme: Theme.dark(),
          child: KeyHint(
            keyLabel: 'esc',
            description: 'quit',
            onTap: () {
              taps++;
              return null;
            },
          ),
        ),
      );
      final at = tester.locateText('quit');
      expect(at, isNotNull);
      tester.mouseDown(at!.x, at.y);
      tester.mouseUp(at.x, at.y);
      expect(taps, 1);
    });

    test('renders multi-key labels', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      await tester.pumpWidget(
        ThemeScope(
          theme: Theme.dark(),
          child: KeyHint(keyLabel: 'ctrl+p', description: 'commands'),
        ),
      );
      expect(tester.find.text('ctrl+p'), isTrue);
      expect(tester.find.text('commands'), isTrue);
    });

    test('has correct default gap', () {
      final hint = KeyHint(keyLabel: 'a', description: 'b');
      expect(hint.gap, equals(1));
    });

    test('stores custom gap', () {
      final hint = KeyHint(keyLabel: 'a', description: 'b', gap: 3);
      expect(hint.gap, equals(3));
    });

    test('stores key property', () {
      final k = ValueKey<String>('my-hint');
      final hint = KeyHint(keyLabel: 'x', description: 'y', key: k);
      expect(hint.key, equals(k));
    });

    test('stores all color overrides', () {
      final hint = KeyHint(
        keyLabel: 'a',
        description: 'b',
        keyBackground: const BasicColor('#ff0000'),
        keyForeground: const BasicColor('#00ff00'),
        descriptionForeground: const BasicColor('#0000ff'),
      );
      expect(hint.keyBackground, isNotNull);
      expect(hint.keyForeground, isNotNull);
      expect(hint.descriptionForeground, isNotNull);
    });
  });

  group('StatusBar', () {
    test('renders items', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      await tester.pumpWidget(
        ThemeScope(
          theme: Theme.dark(),
          child: StatusBar(
            items: [
              KeyHint(keyLabel: 'esc', description: 'quit'),
              KeyHint(keyLabel: 'ctrl+p', description: 'palette'),
            ],
          ),
        ),
      );
      expect(tester.find.text('esc'), isTrue);
      expect(tester.find.text('quit'), isTrue);
      expect(tester.find.text('ctrl+p'), isTrue);
      expect(tester.find.text('palette'), isTrue);
    });

    test('drops KeyHints that overflow instead of clipping them', () async {
      final tester = WidgetTester(screenWidth: 40, screenHeight: 4);
      addTearDown(() => tester.dispose());

      await tester.pumpWidget(
        ThemeScope(
          theme: Theme.dark(),
          child: StatusBar(
            gap: 1,
            items: [
              KeyHint(keyLabel: '↑↓/j/k', description: 'move'),
              KeyHint(keyLabel: 'enter', description: 'focus/run'),
              KeyHint(keyLabel: 'q', description: 'quit'),
            ],
            trailing: Text('notice text here'),
          ),
        ),
      );
      final view = tester.view.replaceAll(RegExp(r'\x1B\[[0-9;]*[A-Za-z]'), '');
      expect(view, contains('move'));
      expect(view, contains('notice text here'));
      expect(
        view,
        isNot(contains('focus/run')),
        reason: 'overflowing hints drop whole instead of clipping',
      );
      expect(view, isNot(contains('qui')));
    });

    test('renders leading widget', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      await tester.pumpWidget(
        ThemeScope(
          theme: Theme.dark(),
          child: StatusBar(
            leading: Text('OpenCode'),
            items: [KeyHint(keyLabel: 'q', description: 'quit')],
          ),
        ),
      );
      expect(tester.find.text('OpenCode'), isTrue);
      expect(tester.find.text('quit'), isTrue);
    });

    test('renders trailing widget', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      await tester.pumpWidget(
        ThemeScope(
          theme: Theme.dark(),
          child: StatusBar(
            items: [KeyHint(keyLabel: 'q', description: 'quit')],
            trailing: Text('v1.0'),
          ),
        ),
      );
      expect(tester.find.text('quit'), isTrue);
      expect(tester.find.text('v1.0'), isTrue);
    });

    test('renders separator between items', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      await tester.pumpWidget(
        ThemeScope(
          theme: Theme.dark(),
          child: StatusBar(
            separator: '|',
            items: [
              KeyHint(keyLabel: 'a', description: 'alpha'),
              KeyHint(keyLabel: 'b', description: 'beta'),
            ],
          ),
        ),
      );
      expect(tester.find.text('|'), isTrue);
    });

    test('default gap is 2', () {
      final bar = StatusBar();
      expect(bar.gap, equals(2));
    });

    test('default items is empty', () {
      final bar = StatusBar();
      expect(bar.items, isEmpty);
    });

    test('stores custom properties', () {
      final bar = StatusBar(
        gap: 4,
        separator: ' | ',
        background: const BasicColor('#112233'),
        foreground: const BasicColor('#aabbcc'),
        padding: const EdgeInsets.all(2),
      );
      expect(bar.gap, equals(4));
      expect(bar.separator, equals(' | '));
      expect(bar.background, isNotNull);
      expect(bar.foreground, isNotNull);
      expect(bar.padding, isNotNull);
    });
  });
}
