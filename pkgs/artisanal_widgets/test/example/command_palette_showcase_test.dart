/// Regression tests for the command palette showcase demo.
///
/// The demo starts with the palette closed; pressing `p` or Ctrl+P must
/// open it, and selecting an item must report it as the last action.
library;

import 'package:artisanal/artisanal.dart';
import 'package:artisanal/tui.dart' show Key, KeyMsg;
import 'package:artisanal_widgets/testing.dart';
import 'package:test/test.dart';

import '../../example/command_palette/main.dart' show CommandPaletteShowcase;

void main() {
  group('command palette showcase demo', () {
    test('starts closed and opens with p', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      await tester.pumpWidget(CommandPaletteShowcase(), width: 120, height: 40);

      expect(tester.find.text('Command Palette Showcase'), isTrue);
      expect(tester.find.text('Commands'), isFalse);

      tester.sendKey('p');
      expect(tester.find.text('Commands'), isTrue);
      expect(tester.find.text('Save File'), isTrue);

      tester.sendSpecialKey(KeyType.escape);
      expect(tester.find.text('Commands'), isFalse);
    });

    test('opens with ctrl+p and reports the selected action', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      // Tall screen so the Status section (last-action row) is mounted:
      // the showcase SingleChildScrollView only builds visible children.
      await tester.pumpWidget(CommandPaletteShowcase(), width: 120, height: 60);

      tester.sendMsg(
        KeyMsg(const Key(KeyType.runes, runes: <int>[0x70], ctrl: true)),
      );
      expect(tester.find.text('Commands'), isTrue);

      tester.sendSpecialKey(KeyType.down);
      tester.sendSpecialKey(KeyType.enter);

      expect(tester.find.text('Commands'), isFalse);
      expect(tester.find.text('Session List'), isTrue);
    });
  });
}
