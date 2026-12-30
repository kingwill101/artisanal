import 'dart:convert' show utf8;

import 'package:artisanal/src/tui/msg.dart' show KeyMsg, Msg, PasteMsg;
import 'package:artisanal/src/uv/tui_adapter.dart' show UvTuiInputParser;
import 'package:artisanal/src/web/input_encoder.dart';
import 'package:artisanal/terminal.dart' show Key, KeyType;
import 'package:test/test.dart';

List<Msg> _parse(List<int> bytes) {
  final parser = UvTuiInputParser();
  return <Msg>[
    ...parser.parseAll(bytes),
    ...parser.parseAll(const <int>[], expired: true),
  ];
}

Key _keyFor(BrowserKeyInput input) {
  final bytes = encodeBrowserKey(input);
  expect(bytes, isNotNull, reason: 'expected $input to be encoded');
  final messages = _parse(bytes!);
  expect(messages, hasLength(1), reason: 'bytes: $bytes');
  final message = messages.single;
  expect(message, isA<KeyMsg>(), reason: 'bytes: $bytes');
  return (message as KeyMsg).key;
}

void main() {
  group('encodeBrowserKey printable keys', () {
    test('plain ASCII and shifted characters', () {
      final a = _keyFor(const BrowserKeyInput(key: 'a'));
      expect(a.type, KeyType.runes);
      expect(a.runes, [0x61]);
      expect(a.hasModifier, isFalse);

      final upper = _keyFor(const BrowserKeyInput(key: 'A', shift: true));
      expect(upper.type, KeyType.runes);
      expect(upper.runes, [0x41]);
    });

    test('astral-plane characters survive UTF-8 encoding', () {
      final key = _keyFor(const BrowserKeyInput(key: '😀'));
      expect(key.type, KeyType.runes);
      expect(key.runes, [0x1F600]);
    });

    test('modified printable keys use CSI u with modifiers', () {
      final ctrlC = _keyFor(
        const BrowserKeyInput(key: 'c', code: 'KeyC', ctrl: true),
      );
      expect(ctrlC.type, KeyType.runes);
      expect(ctrlC.runes, [0x63]);
      expect(ctrlC.ctrl, isTrue);

      // CSI u keeps Ctrl+I / Ctrl+J / Ctrl+M distinct from Tab/Enter.
      final ctrlI = _keyFor(
        const BrowserKeyInput(key: 'i', code: 'KeyI', ctrl: true),
      );
      expect(ctrlI.type, KeyType.runes);
      expect(ctrlI.runes, [0x69]);
      expect(ctrlI.ctrl, isTrue);

      final ctrlM = _keyFor(
        const BrowserKeyInput(key: 'm', code: 'KeyM', ctrl: true),
      );
      expect(ctrlM.type, KeyType.runes);
      expect(ctrlM.runes, [0x6d]);
      expect(ctrlM.ctrl, isTrue);

      // Meta+V is excluded here: it passes through for DOM paste (see the
      // Ctrl/Cmd+V test below), so use Meta+X as the generic Meta example.
      final metaX = _keyFor(
        const BrowserKeyInput(key: 'x', code: 'KeyX', meta: true),
      );
      expect(metaX.runes, [0x78]);
      expect(metaX.meta, isTrue);
      expect(metaX.ctrl, isFalse);

      final altG = _keyFor(
        const BrowserKeyInput(key: 'g', code: 'KeyG', alt: true),
      );
      expect(altG.runes, [0x67]);
      expect(altG.alt, isTrue);
    });

    test('physical key code wins over layout-rewritten characters', () {
      // macOS Option+a produces key "å"; it still maps to Alt+a.
      final key = _keyFor(
        const BrowserKeyInput(key: 'å', code: 'KeyA', alt: true),
      );
      expect(key.runes, [0x61]);
      expect(key.alt, isTrue);
    });

    test('modified astral characters encode their code point', () {
      final key = _keyFor(
        const BrowserKeyInput(key: '😀', ctrl: true),
      );
      expect(key.type, KeyType.runes);
      expect(key.runes, [0x1F600]);
      expect(key.ctrl, isTrue);
    });
  });

  group('encodeBrowserKey special keys', () {
    test('Tab and Shift+Tab', () {
      final tab = _keyFor(const BrowserKeyInput(key: 'Tab', code: 'Tab'));
      expect(tab.type, KeyType.tab);
      expect(tab.shift, isFalse);

      final backTab = _keyFor(
        const BrowserKeyInput(key: 'Tab', code: 'Tab', shift: true),
      );
      expect(backTab.type, KeyType.tab);
      expect(backTab.shift, isTrue);
    });

    test('Enter, Backspace, Escape preserve modifiers', () {
      expect(_keyFor(const BrowserKeyInput(key: 'Enter')).type, KeyType.enter);
      expect(_keyFor(const BrowserKeyInput(key: 'Backspace')).type, KeyType.backspace);
      expect(_keyFor(const BrowserKeyInput(key: 'Escape')).type, KeyType.escape);

      final ctrlEnter = _keyFor(
        const BrowserKeyInput(key: 'Enter', ctrl: true),
      );
      expect(ctrlEnter.type, KeyType.enter);
      expect(ctrlEnter.ctrl, isTrue);

      final altBackspace = _keyFor(
        const BrowserKeyInput(key: 'Backspace', alt: true),
      );
      expect(altBackspace.type, KeyType.backspace);
      expect(altBackspace.alt, isTrue);

      final shiftEscape = _keyFor(
        const BrowserKeyInput(key: 'Escape', shift: true),
      );
      expect(shiftEscape.type, KeyType.escape);
      expect(shiftEscape.shift, isTrue);
    });

    test('arrows carry shift/ctrl/alt/meta modifiers', () {
      final up = _keyFor(const BrowserKeyInput(key: 'ArrowUp'));
      expect(up.type, KeyType.up);
      expect(up.hasModifier, isFalse);

      final shiftUp = _keyFor(
        const BrowserKeyInput(key: 'ArrowUp', shift: true),
      );
      expect(shiftUp.type, KeyType.up);
      expect(shiftUp.shift, isTrue);

      final ctrlAltDown = _keyFor(
        const BrowserKeyInput(key: 'ArrowDown', ctrl: true, alt: true),
      );
      expect(ctrlAltDown.type, KeyType.down);
      expect(ctrlAltDown.ctrl, isTrue);
      expect(ctrlAltDown.alt, isTrue);

      final metaLeft = _keyFor(
        const BrowserKeyInput(key: 'ArrowLeft', meta: true),
      );
      expect(metaLeft.type, KeyType.left);
      expect(metaLeft.meta, isTrue);

      final ctrlShiftRight = _keyFor(
        const BrowserKeyInput(key: 'ArrowRight', ctrl: true, shift: true),
      );
      expect(ctrlShiftRight.type, KeyType.right);
      expect(ctrlShiftRight.ctrl, isTrue);
      expect(ctrlShiftRight.shift, isTrue);
    });

    test('navigation keys', () {
      expect(_keyFor(const BrowserKeyInput(key: 'Home')).type, KeyType.home);
      expect(_keyFor(const BrowserKeyInput(key: 'End')).type, KeyType.end);
      expect(_keyFor(const BrowserKeyInput(key: 'Insert')).type, KeyType.insert);
      expect(_keyFor(const BrowserKeyInput(key: 'Delete')).type, KeyType.delete);
      expect(
        _keyFor(const BrowserKeyInput(key: 'PageUp')).type,
        KeyType.pageUp,
      );
      expect(
        _keyFor(const BrowserKeyInput(key: 'PageDown')).type,
        KeyType.pageDown,
      );

      final ctrlEnd = _keyFor(
        const BrowserKeyInput(key: 'End', ctrl: true),
      );
      expect(ctrlEnd.type, KeyType.end);
      expect(ctrlEnd.ctrl, isTrue);

      final shiftPageUp = _keyFor(
        const BrowserKeyInput(key: 'PageUp', shift: true),
      );
      expect(shiftPageUp.type, KeyType.pageUp);
      expect(shiftPageUp.shift, isTrue);
    });

    test('function keys', () {
      expect(_keyFor(const BrowserKeyInput(key: 'F1')).type, KeyType.f1);
      expect(_keyFor(const BrowserKeyInput(key: 'F5')).type, KeyType.f5);
      expect(_keyFor(const BrowserKeyInput(key: 'F12')).type, KeyType.f12);

      final ctrlF12 = _keyFor(
        const BrowserKeyInput(key: 'F12', ctrl: true),
      );
      expect(ctrlF12.type, KeyType.f12);
      expect(ctrlF12.ctrl, isTrue);

      final altF4 = _keyFor(const BrowserKeyInput(key: 'F4', alt: true));
      expect(altF4.type, KeyType.f4);
      expect(altF4.alt, isTrue);
    });
  });

  group('encodeBrowserKey ignores non-terminal events', () {
    test('Ctrl/Cmd+V passes through for DOM paste', () {
      expect(
        encodeBrowserKey(const BrowserKeyInput(key: 'v', ctrl: true)),
        isNull,
      );
      expect(
        encodeBrowserKey(const BrowserKeyInput(key: 'V', meta: true)),
        isNull,
      );
      expect(
        encodeBrowserKey(
          const BrowserKeyInput(key: 'V', ctrl: true, shift: true),
        ),
        isNull,
      );
      // Plain v and other Ctrl combos still encode normally.
      expect(encodeBrowserKey(const BrowserKeyInput(key: 'v')), isNotNull);
      expect(
        encodeBrowserKey(const BrowserKeyInput(key: 'c', ctrl: true)),
        isNotNull,
      );
    });

    test('modifier-only, dead, composing, and unknown named keys', () {
      for (final key in const [
        'Shift',
        'Control',
        'Alt',
        'Meta',
        'CapsLock',
        'Dead',
        'Unidentified',
        'Process',
        'MediaPlayPause',
        '',
      ]) {
        expect(
          encodeBrowserKey(BrowserKeyInput(key: key)),
          isNull,
          reason: key,
        );
      }
      expect(
        encodeBrowserKey(const BrowserKeyInput(key: 'a', isComposing: true)),
        isNull,
      );
    });
  });

  group('encodeBrowserPaste', () {
    test('bracketed paste decodes to a single PasteMsg', () {
      final bytes = encodeBrowserPaste('hello 😀\nworld');
      expect(bytes.sublist(0, 6), [0x1b, 0x5b, 0x32, 0x30, 0x30, 0x7e]);
      expect(bytes.sublist(bytes.length - 6), [
        0x1b,
        0x5b,
        0x32,
        0x30,
        0x31,
        0x7e,
      ]);
      final messages = _parse(bytes);
      expect(messages, hasLength(1));
      expect(messages.single, isA<PasteMsg>());
      expect((messages.single as PasteMsg).content, 'hello 😀\nworld');
    });

    test('non-bracketed paste is raw UTF-8 text', () {
      const text = 'plain 😀';
      final bytes = encodeBrowserPaste(text, bracketedPaste: false);
      expect(bytes, utf8.encode(text));
      final messages = _parse(bytes);
      expect(messages, isNotEmpty);
      expect(messages.first, isA<KeyMsg>());
    });
  });
}
