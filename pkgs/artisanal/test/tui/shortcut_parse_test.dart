import 'package:artisanal/tui.dart' as tui;
import 'package:test/test.dart';

void main() {
  group('Shortcut parsing (key_binding)', () {
    test('parses simple and modified shortcuts into canonical Keys', () {
      final ctrlK = tui.parseShortcutKey('ctrl+k');
      expect(ctrlK.type, tui.KeyType.runes);
      expect(ctrlK.runes, [0x6b]);
      expect(ctrlK.ctrl, isTrue);
      expect(ctrlK.shift, isFalse);

      final shiftTab = tui.parseShortcutKey('shift+tab');
      expect(shiftTab.type, tui.KeyType.tab);
      expect(shiftTab.shift, isTrue);

      expect(tui.parseShortcutKey('enter').type, tui.KeyType.enter);
      expect(tui.parseShortcutKey('f5').type, tui.KeyType.f5);

      final ctrlShiftP = tui.parseShortcutKey('ctrl+shift+p');
      expect(ctrlShiftP.ctrl, isTrue);
      expect(ctrlShiftP.shift, isTrue);
      expect(ctrlShiftP.runes, [0x70]);
    });

    test('modifier order and name case are normalized', () {
      expect(
        tui.parseShortcutKey('shift+ctrl+p'),
        tui.parseShortcutKey('ctrl+shift+p'),
      );
      expect(
        tui.parseShortcutKey('CTRL+SHIFT+P'),
        tui.parseShortcutKey('ctrl+shift+p'),
      );
      expect(
        tui.parseShortcutKey('control+option+cmd+p'),
        tui.parseShortcutKey('ctrl+alt+meta+p'),
      );
      expect(tui.parseShortcutKey('super+k'), tui.parseShortcutKey('win+k'));
      expect(tui.parseShortcutKey('hyper+k').hyper, isTrue);
      expect(tui.parseShortcutKey('Ctrl+Esc'), tui.parseShortcutKey('ctrl+esc'));
      expect(tui.parseShortcutKey('Enter'), tui.parseShortcutKey('enter'));
      expect(tui.parseShortcutKey('PGUP'), tui.parseShortcutKey('pgup'));
    });

    test('uppercase ASCII letter implies Shift (base key + modifiers)', () {
      final upperG = tui.parseShortcutKey('G');
      expect(upperG.runes, [0x67]);
      expect(upperG.shift, isTrue);
      expect(tui.parseShortcutKey('G'), tui.parseShortcutKey('shift+g'));
      expect(
        tui.parseShortcutKey('ctrl+K'),
        tui.parseShortcutKey('ctrl+shift+k'),
      );
      expect(
        tui.parseShortcutKey('ctrl+shift+K'),
        tui.parseShortcutKey('ctrl+shift+k'),
      );
    });

    test('key aliases collapse to canonical keys', () {
      expect(tui.parseShortcutKey('esc'), tui.parseShortcutKey('escape'));
      expect(tui.parseShortcutKey('esc'), tui.parseShortcutKey('\x1b'));
      expect(tui.parseShortcutKey('enter'), tui.parseShortcutKey('return'));
      expect(tui.parseShortcutKey('enter'), tui.parseShortcutKey('\n'));
      expect(tui.parseShortcutKey('enter'), tui.parseShortcutKey('\r'));
      expect(tui.parseShortcutKey('tab'), tui.parseShortcutKey('\t'));
      expect(tui.parseShortcutKey('space'), tui.parseShortcutKey(' '));
      expect(tui.parseShortcutKey('pgup'), tui.parseShortcutKey('pageup'));
      expect(tui.parseShortcutKey('pgdown'), tui.parseShortcutKey('pgdn'));
      expect(tui.parseShortcutKey('bs'), tui.parseShortcutKey('backspace'));
      expect(tui.parseShortcutKey('del'), tui.parseShortcutKey('delete'));
      expect(tui.parseShortcutKey('arrowup'), tui.parseShortcutKey('up'));
      expect(
        tui.parseShortcutKey('backtab'),
        tui.parseShortcutKey('shift+tab'),
      );
    });

    test('literal plus key forms', () {
      final plus = tui.parseShortcutKey('+');
      expect(plus.runes, [0x2b]);
      expect(plus.ctrl, isFalse);

      final ctrlPlus = tui.parseShortcutKey('ctrl++');
      expect(ctrlPlus.ctrl, isTrue);
      expect(ctrlPlus.runes, [0x2b]);

      final shiftCtrlPlus = tui.parseShortcutKey('shift+ctrl++');
      expect(shiftCtrlPlus.ctrl, isTrue);
      expect(shiftCtrlPlus.shift, isTrue);
      expect(shiftCtrlPlus.runes, [0x2b]);
    });

    test('invalid shortcuts return null or throw', () {
      expect(tui.tryParseShortcutKey(''), isNull);
      expect(tui.tryParseShortcutKey('ctrl+'), isNull);
      expect(tui.tryParseShortcutKey('bogus+k'), isNull);
      expect(tui.tryParseShortcutKey('ctrl+notakey'), isNull);
      expect(() => tui.parseShortcutKey('nope'), throwsFormatException);
    });
  });

  group('Normalized key matching via keyMatches / KeyBinding', () {
    bool matchesKey(tui.Key key, String spec) =>
        tui.keyMatches(key, [tui.KeyBinding(keys: [spec])]);

    test('matches modifiers independent of order', () {
      const ctrlShiftP = tui.Key(
        tui.KeyType.runes,
        runes: [0x70],
        ctrl: true,
        shift: true,
      );
      expect(matchesKey(ctrlShiftP, 'shift+ctrl+p'), isTrue);
      expect(matchesKey(ctrlShiftP, 'ctrl+shift+p'), isTrue);
      expect(matchesKey(ctrlShiftP, 'ctrl+p'), isFalse);
      expect(matchesKey(tui.Keys.ctrl('p'), 'ctrl+p'), isTrue);
      expect(matchesKey(tui.Keys.ctrl('p'), 'ctrl+shift+p'), isFalse);
    });

    test('uppercase runes encode Shift when flag is omitted', () {
      const ctrlUpperP = tui.Key(
        tui.KeyType.runes,
        runes: [0x50],
        ctrl: true,
      );
      expect(matchesKey(ctrlUpperP, 'ctrl+shift+p'), isTrue);
      expect(matchesKey(ctrlUpperP, 'ctrl+p'), isFalse);

      // Legacy case-sensitive rune behavior is preserved: G and g are distinct.
      expect(
        matchesKey(const tui.Key(tui.KeyType.runes, runes: [0x47]), 'G'),
        isTrue,
      );
      expect(
        matchesKey(const tui.Key(tui.KeyType.runes, runes: [0x47]), 'g'),
        isFalse,
      );
      expect(
        matchesKey(const tui.Key(tui.KeyType.runes, runes: [0x67]), 'g'),
        isTrue,
      );
      expect(
        matchesKey(const tui.Key(tui.KeyType.runes, runes: [0x47]), 'shift+g'),
        isTrue,
      );
    });

    test('named keys, aliases, and raw control runes match', () {
      expect(matchesKey(tui.Keys.enter, 'enter'), isTrue);
      expect(
        matchesKey(const tui.Key(tui.KeyType.runes, runes: [0x0D]), 'enter'),
        isTrue,
      );
      expect(matchesKey(tui.Keys.escape, 'esc'), isTrue);
      expect(matchesKey(tui.Keys.tab, '\t'), isTrue);
      expect(matchesKey(tui.Keys.tab, 'tab'), isTrue);
      expect(
        matchesKey(const tui.Key(tui.KeyType.tab, shift: true), 'shift+tab'),
        isTrue,
      );
      expect(
        matchesKey(const tui.Key(tui.KeyType.tab, shift: true), 'tab'),
        isFalse,
      );
      expect(
        matchesKey(const tui.Key(tui.KeyType.pageUp, ctrl: true), 'ctrl+pgup'),
        isTrue,
      );
      expect(
        matchesKey(const tui.Key(tui.KeyType.pageUp, ctrl: true), 'pgup'),
        isFalse,
      );
      expect(matchesKey(tui.Keys.space, 'space'), isTrue);
      expect(matchesKey(tui.Keys.space, ' '), isTrue);
      expect(
        matchesKey(
          const tui.Key(tui.KeyType.runes, runes: [0x20], ctrl: true),
          'ctrl+space',
        ),
        isTrue,
      );
      expect(matchesKey(tui.Keys.f5, 'f5'), isTrue);
      expect(
        matchesKey(
          const tui.Key(tui.KeyType.runes, runes: [0x2e], ctrl: true),
          'ctrl+.',
        ),
        isTrue,
      );
    });

    test('KeyBinding.matches and extensions use the same normalization', () {
      final binding = tui.KeyBinding(keys: ['ctrl+shift+p']);
      final msg = tui.KeyMsg(
        const tui.Key(tui.KeyType.runes, runes: [0x50], ctrl: true),
      );
      expect(binding.matches(msg), isTrue);
      expect(msg.matchesSingle(binding), isTrue);
      expect(msg.key.matches([binding]), isTrue);

      final disabled = tui.KeyBinding(keys: ['ctrl+shift+p'], disabled: true);
      expect(disabled.matches(msg), isFalse);
    });

    test('legacy opaque Key(...) specs keep working', () {
      expect(matchesKey(tui.Keys.up, 'Key(Up)'), isTrue);
      expect(matchesKey(tui.Keys.enter, 'Key(Enter)'), isTrue);
    });
  });
}
