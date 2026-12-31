import 'dart:convert';

import 'package:test/test.dart';
import 'package:ultraviolet/input.dart';

const EventEncoder _encoder = EventEncoder();

List<int> _utf8(String value) => utf8.encode(value);

Key _decodeKey(List<int> bytes) {
  final (consumed, event) = EventDecoder().decode(
    bytes,
    allowIncompleteEsc: true,
  );
  expect(consumed, bytes.length, reason: 'decoder did not consume full key');
  expect(event, isA<KeyPressEvent>());
  return (event! as KeyPressEvent).key();
}

KeyEvent _decodeKeyEvent(List<int> bytes) {
  final (consumed, event) = EventDecoder().decode(
    bytes,
    allowIncompleteEsc: true,
  );
  expect(consumed, bytes.length, reason: 'decoder did not consume full key');
  expect(event, isA<KeyEvent>());
  return event! as KeyEvent;
}

MouseEvent _decodeMouse(List<int> bytes) {
  final (consumed, event) = EventDecoder().decode(
    bytes,
    allowIncompleteEsc: true,
  );
  expect(consumed, bytes.length, reason: 'decoder did not consume full mouse');
  expect(event, isA<MouseEvent>());
  return event! as MouseEvent;
}

void main() {
  group('EventEncoder key byte shapes', () {
    test('control shortcuts use canonical C0 or CSI-u bytes', () {
      expect(
        _encoder.encodeKey(const Key(code: 0x63, mod: KeyMod.ctrl)),
        orderedEquals(<int>[0x03]),
      );
      expect(
        _encoder.encodeKey(
          const Key(code: 0x63, mod: KeyMod.ctrl | KeyMod.alt),
        ),
        orderedEquals(<int>[0x1b, 0x03]),
      );
      expect(
        _encoder.encodeKey(const Key(code: keySpace, mod: KeyMod.ctrl)),
        orderedEquals(<int>[0x00]),
      );
      expect(
        _encoder.encodeKey(
          const Key(code: keySpace, mod: KeyMod.ctrl | KeyMod.alt),
        ),
        orderedEquals(<int>[0x1b, 0x00]),
      );
      expect(
        _encoder.encodeKey(const Key(code: 0x5c, mod: KeyMod.ctrl)),
        orderedEquals(<int>[0x1c]),
      );
      // Ambiguous under default LegacyKeyEncoding: ctrl+i/j/m use CSI-u.
      expect(
        _encoder.encodeKey(const Key(code: 0x69, mod: KeyMod.ctrl)),
        orderedEquals(_utf8('\x1b[105;5u')),
      );
      expect(
        _encoder.encodeKey(const Key(code: 0x6a, mod: KeyMod.ctrl)),
        orderedEquals(_utf8('\x1b[106;5u')),
      );
      expect(
        _encoder.encodeKey(const Key(code: 0x6d, mod: KeyMod.ctrl)),
        orderedEquals(_utf8('\x1b[109;5u')),
      );
    });

    test('named keys use legacy xterm/SG3 sequences', () {
      expect(
        _encoder.encodeKey(const Key(code: keyEnter)),
        orderedEquals(<int>[0x0d]),
      );
      expect(
        _encoder.encodeKey(const Key(code: keyTab)),
        orderedEquals(<int>[0x09]),
      );
      expect(
        _encoder.encodeKey(const Key(code: keyTab, mod: KeyMod.shift)),
        orderedEquals(_utf8('\x1b[Z')),
      );
      expect(
        _encoder.encodeKey(const Key(code: keyBackspace)),
        orderedEquals(<int>[0x7f]),
      );
      expect(
        _encoder.encodeKey(const Key(code: keyEscape)),
        orderedEquals(<int>[0x1b]),
      );
      expect(
        _encoder.encodeKey(const Key(code: keyUp)),
        orderedEquals(_utf8('\x1b[A')),
      );
      expect(
        _encoder.encodeKey(const Key(code: keyDown, mod: KeyMod.shift)),
        orderedEquals(_utf8('\x1b[1;2B')),
      );
      expect(
        _encoder.encodeKey(const Key(code: keyRight, mod: KeyMod.ctrl)),
        orderedEquals(_utf8('\x1b[1;5C')),
      );
      expect(
        _encoder.encodeKey(const Key(code: keyLeft, mod: KeyMod.alt)),
        orderedEquals(_utf8('\x1b[1;3D')),
      );
      expect(
        _encoder.encodeKey(const Key(code: keyHome)),
        orderedEquals(_utf8('\x1b[H')),
      );
      expect(
        _encoder.encodeKey(const Key(code: keyEnd)),
        orderedEquals(_utf8('\x1b[F')),
      );
      expect(
        _encoder.encodeKey(const Key(code: keyInsert)),
        orderedEquals(_utf8('\x1b[2~')),
      );
      expect(
        _encoder.encodeKey(const Key(code: keyDelete)),
        orderedEquals(_utf8('\x1b[3~')),
      );
      expect(
        _encoder.encodeKey(const Key(code: keyPgUp)),
        orderedEquals(_utf8('\x1b[5~')),
      );
      expect(
        _encoder.encodeKey(const Key(code: keyPgDown)),
        orderedEquals(_utf8('\x1b[6~')),
      );
      expect(
        _encoder.encodeKey(const Key(code: keyF1)),
        orderedEquals(_utf8('\x1bOP')),
      );
      expect(
        _encoder.encodeKey(const Key(code: keyF2)),
        orderedEquals(_utf8('\x1bOQ')),
      );
      expect(
        _encoder.encodeKey(const Key(code: keyF3)),
        orderedEquals(_utf8('\x1bOR')),
      );
      expect(
        _encoder.encodeKey(const Key(code: keyF4)),
        orderedEquals(_utf8('\x1bOS')),
      );
      expect(
        _encoder.encodeKey(const Key(code: keyF5)),
        orderedEquals(_utf8('\x1b[15~')),
      );
      expect(
        _encoder.encodeKey(const Key(code: keyF12)),
        orderedEquals(_utf8('\x1b[24~')),
      );
      expect(
        _encoder.encodeKey(const Key(code: keyF1, mod: KeyMod.ctrl)),
        orderedEquals(_utf8('\x1b[11;5~')),
      );
      expect(
        _encoder.encodeKey(const Key(code: keyF3, mod: KeyMod.shift)),
        orderedEquals(_utf8('\x1b[13;2~')),
      );
      expect(
        _encoder.encodeKey(const Key(code: keyF12, mod: KeyMod.alt)),
        orderedEquals(_utf8('\x1b[24;3~')),
      );
    });

    test('printable, alt, unicode, and CSI-u fallback shapes', () {
      expect(
        _encoder.encodeKey(const Key(code: 0x61, text: 'a')),
        orderedEquals(_utf8('a')),
      );
      expect(
        _encoder.encodeKey(
          const Key(
            code: 0x61,
            mod: KeyMod.shift,
            shiftedCode: 0x41,
            text: 'A',
          ),
        ),
        orderedEquals(_utf8('A')),
      );
      expect(
        _encoder.encodeKey(const Key(code: 0x61, mod: KeyMod.alt, text: 'a')),
        orderedEquals(<int>[0x1b, 0x61]),
      );
      expect(
        _encoder.encodeKey(const Key(code: 0x65e5, text: '日')),
        orderedEquals(_utf8('日')),
      );
      expect(
        _encoder.encodeKey(const Key(code: 0x61, mod: KeyMod.meta)),
        orderedEquals(_utf8('\x1b[97;33u')),
      );
      expect(
        _encoder.encodeKey(
          const Key(code: 0x61, mod: KeyMod.ctrl | KeyMod.shift),
        ),
        orderedEquals(_utf8('\x1b[97;6u')),
      );
      expect(
        _encoder.encodeKey(const Key(code: 0x2f, mod: KeyMod.shift, text: '?')),
        orderedEquals(_utf8('\x1b[47;2;63u')),
      );
      expect(
        _encoder.encodeKey(
          const Key(
            code: 0x31,
            mod: KeyMod.shift,
            shiftedCode: 0x21,
            text: '!',
          ),
        ),
        orderedEquals(_utf8('\x1b[49:33;2;33u')),
      );
    });

    test('repeat and release use Kitty event types', () {
      final repeat = const Key(code: 0x61, text: 'a', isRepeat: true);
      final repeatBytes = _encoder.encodeKey(repeat);
      expect(repeatBytes, orderedEquals(_utf8('\x1b[97;1:2;97u')));
      final repeatEvent = _decodeKeyEvent(repeatBytes);
      expect(repeatEvent, isA<KeyPressEvent>());
      expect(repeatEvent.key().isRepeat, isTrue);
      expect(repeatEvent.key().code, 0x61);

      final releaseKey = const Key(code: keyUp);
      final releaseBytes = _encoder.encodeKeyEvent(KeyReleaseEvent(releaseKey));
      expect(releaseBytes, orderedEquals(_utf8('\x1b[57352;1:3u')));
      final releaseEvent = _decodeKeyEvent(releaseBytes);
      expect(releaseEvent, isA<KeyReleaseEvent>());
      expect(releaseEvent.key().code, keyUp);
    });
  });

  group('EventEncoder round-trips through EventDecoder', () {
    test('key presses preserve code, mod, and text', () {
      const canonicalKeys = <Key>[
        Key(code: 0x61, text: 'a'),
        Key(code: 0x61, mod: KeyMod.shift, shiftedCode: 0x41, text: 'A'),
        Key(code: 0x65e5, text: '日'),
        // ASCII base + combining mark is split by EventDecoder's ASCII
        // fast path, so use a non-ASCII base cluster for keyExtended.
        Key(code: keyExtended, text: '界\u0301'),
        Key(code: 0x61, mod: KeyMod.alt, text: 'a'),
        Key(code: 0x61, mod: KeyMod.alt | KeyMod.shift, text: 'A'),
        Key(code: 0x63, mod: KeyMod.ctrl),
        Key(code: 0x63, mod: KeyMod.ctrl | KeyMod.alt),
        Key(code: keySpace, mod: KeyMod.ctrl),
        Key(code: keySpace, mod: KeyMod.ctrl | KeyMod.alt),
        Key(code: 0x68, mod: KeyMod.ctrl),
        Key(code: 0x69, mod: KeyMod.ctrl),
        Key(code: 0x6a, mod: KeyMod.ctrl),
        Key(code: 0x6d, mod: KeyMod.ctrl),
        Key(code: 0x5c, mod: KeyMod.ctrl),
        Key(code: 0x5d, mod: KeyMod.ctrl),
        Key(code: 0x5e, mod: KeyMod.ctrl),
        Key(code: 0x5f, mod: KeyMod.ctrl),
        Key(code: 0x40, mod: KeyMod.ctrl),
        Key(code: 0x61, mod: KeyMod.ctrl | KeyMod.shift),
        Key(code: 0x61, mod: KeyMod.meta),
        Key(code: 0x61, mod: KeyMod.ctrl | KeyMod.meta),
        Key(code: 0x61, mod: KeyMod.superKey),
        Key(code: 0x61, mod: KeyMod.hyper),
        Key(code: 0x2f, mod: KeyMod.shift, text: '?'),
        Key(code: 0x31, mod: KeyMod.shift, shiftedCode: 0x21, text: '!'),
        Key(code: keyEnter),
        Key(code: keyEnter, mod: KeyMod.alt),
        Key(code: keyEnter, mod: KeyMod.ctrl),
        Key(code: keyTab),
        Key(code: keyTab, mod: KeyMod.shift),
        Key(code: keyTab, mod: KeyMod.alt),
        Key(code: keyTab, mod: KeyMod.ctrl | KeyMod.shift),
        Key(code: keyBackspace),
        Key(code: keyBackspace, mod: KeyMod.alt),
        Key(code: keyBackspace, mod: KeyMod.ctrl),
        Key(code: keyEscape),
        Key(code: keyEscape, mod: KeyMod.ctrl),
        Key(code: keyUp),
        Key(code: keyUp, mod: KeyMod.ctrl),
        Key(code: keyUp, mod: KeyMod.meta),
        Key(code: keyUp, mod: KeyMod.superKey),
        Key(code: keyDown, mod: KeyMod.shift),
        Key(code: keyLeft, mod: KeyMod.alt),
        Key(code: keyRight, mod: KeyMod.ctrl | KeyMod.alt),
        Key(code: keyHome),
        Key(code: keyHome, mod: KeyMod.ctrl),
        Key(code: keyEnd, mod: KeyMod.shift | KeyMod.alt),
        Key(code: keyBegin),
        Key(code: keyBegin, mod: KeyMod.shift),
        Key(code: keyInsert, mod: KeyMod.shift),
        Key(code: keyDelete, mod: KeyMod.ctrl),
        Key(code: keyPgUp, mod: KeyMod.meta),
        Key(code: keyPgDown, mod: KeyMod.ctrl),
        Key(code: keyF1),
        Key(code: keyF1, mod: KeyMod.ctrl),
        Key(code: keyF3, mod: KeyMod.shift),
        Key(code: keyF4, mod: KeyMod.alt),
        Key(code: keyF5),
        Key(code: keyF5, mod: KeyMod.ctrl),
        Key(code: keyF12),
        Key(code: keyF12, mod: KeyMod.ctrl | KeyMod.alt),
        Key(code: keyF13),
        Key(code: keyF20),
        Key(code: keyF20, mod: KeyMod.shift),
        Key(code: keyF21),
        Key(code: keyF35, mod: KeyMod.ctrl),
      ];
      for (final key in canonicalKeys) {
        final decoded = _decodeKey(_encoder.encodeKey(key));
        final label = key.keystroke();
        expect(decoded.code, key.code, reason: 'code for $label');
        expect(decoded.mod, key.mod, reason: 'mod for $label');
        expect(decoded.text, key.text, reason: 'text for $label');
      }
    });

    test('shiftedCode and baseCode survive CSI-u encoding', () {
      const shifted = Key(
        code: 0x61,
        mod: KeyMod.shift,
        shiftedCode: 0x41,
        text: 'A',
      );
      final decodedShifted = _decodeKey(_encoder.encodeKey(shifted));
      expect(decodedShifted.code, shifted.code);
      expect(decodedShifted.mod, shifted.mod);
      expect(decodedShifted.text, shifted.text);
      expect(decodedShifted.shiftedCode, shifted.shiftedCode);

      const base = Key(
        code: 0x61,
        mod: KeyMod.ctrl | KeyMod.shift,
        baseCode: 0x61,
      );
      final decodedBase = _decodeKey(_encoder.encodeKey(base));
      expect(decodedBase.code, base.code);
      expect(decodedBase.mod, base.mod);
      expect(decodedBase.text, base.text);
      expect(decodedBase.baseCode, base.baseCode);
    });

    test(
      'mouse events preserve action, button, coordinates, and modifiers',
      () {
        final events = <MouseEvent>[
          MouseClickEvent(const Mouse(x: 0, y: 0, button: MouseButton.left)),
          MouseClickEvent(const Mouse(x: 3, y: 4, button: MouseButton.middle)),
          MouseClickEvent(
            const Mouse(
              x: 9,
              y: 2,
              button: MouseButton.right,
              mod: KeyMod.ctrl | KeyMod.alt | KeyMod.shift,
            ),
          ),
          MouseClickEvent(
            const Mouse(x: 1, y: 1, button: MouseButton.backward),
          ),
          MouseClickEvent(const Mouse(x: 1, y: 1, button: MouseButton.forward)),
          MouseClickEvent(
            const Mouse(x: 1, y: 1, button: MouseButton.button10),
          ),
          MouseClickEvent(
            const Mouse(x: 1, y: 1, button: MouseButton.button11),
          ),
          MouseReleaseEvent(const Mouse(x: 3, y: 4, button: MouseButton.left)),
          MouseReleaseEvent(
            const Mouse(
              x: 3,
              y: 4,
              button: MouseButton.right,
              mod: KeyMod.shift,
            ),
          ),
          MouseReleaseEvent(const Mouse(x: 0, y: 0, button: MouseButton.none)),
          MouseMotionEvent(const Mouse(x: 5, y: 6, button: MouseButton.none)),
          MouseMotionEvent(
            const Mouse(x: 2, y: 7, button: MouseButton.left, mod: KeyMod.alt),
          ),
          MouseMotionEvent(
            const Mouse(x: 4, y: 1, button: MouseButton.backward),
          ),
          MouseWheelEvent(const Mouse(x: 5, y: 6, button: MouseButton.wheelUp)),
          MouseWheelEvent(
            const Mouse(
              x: 0,
              y: 0,
              button: MouseButton.wheelDown,
              mod: KeyMod.ctrl,
            ),
          ),
          MouseWheelEvent(
            const Mouse(x: 2, y: 3, button: MouseButton.wheelLeft),
          ),
          MouseWheelEvent(
            const Mouse(
              x: 2,
              y: 3,
              button: MouseButton.wheelRight,
              mod: KeyMod.alt,
            ),
          ),
        ];
        for (final event in events) {
          final bytes = _encoder.encodeMouse(event);
          final decoded = _decodeMouse(bytes);
          expect(
            decoded.runtimeType,
            event.runtimeType,
            reason: 'action for ${event.mouse()}',
          );
          expect(
            decoded.mouse(),
            event.mouse(),
            reason: 'mouse fields for ${event.mouse()}',
          );
        }
      },
    );
  });

  group('EventEncoder byte shapes for mouse', () {
    test('press, release, wheel, and modifier bytes', () {
      expect(
        _encoder.encodeMouse(
          MouseClickEvent(const Mouse(x: 0, y: 0, button: MouseButton.left)),
        ),
        orderedEquals(_utf8('\x1b[<0;1;1M')),
      );
      expect(
        _encoder.encodeMouse(
          MouseClickEvent(
            const Mouse(
              x: 3,
              y: 4,
              button: MouseButton.right,
              mod: KeyMod.shift | KeyMod.alt | KeyMod.ctrl,
            ),
          ),
        ),
        orderedEquals(_utf8('\x1b[<30;4;5M')),
      );
      expect(
        _encoder.encodeMouse(
          MouseReleaseEvent(
            const Mouse(x: 3, y: 4, button: MouseButton.middle),
          ),
        ),
        orderedEquals(_utf8('\x1b[<1;4;5m')),
      );
      expect(
        _encoder.encodeMouse(
          MouseWheelEvent(const Mouse(x: 5, y: 6, button: MouseButton.wheelUp)),
        ),
        orderedEquals(_utf8('\x1b[<64;6;7M')),
      );
      expect(
        _encoder.encodeMouse(
          MouseWheelEvent(
            const Mouse(x: 0, y: 0, button: MouseButton.wheelDown),
          ),
        ),
        orderedEquals(_utf8('\x1b[<65;1;1M')),
      );
      expect(
        _encoder.encodeMouse(
          MouseMotionEvent(const Mouse(x: 1, y: 2, button: MouseButton.none)),
        ),
        orderedEquals(_utf8('\x1b[<35;2;3M')),
      );
    });
  });

  group('tryParseKey', () {
    test('parses aliases and modifiers using the shared table', () {
      expect(tryParseKey(''), isNull);
      expect(tryParseKey('unknownkey'), isNull);
      expect(tryParseKey('ctrl+'), isNull);
      expect(tryParseKey('ctrl+c'), const Key(code: 0x63, mod: KeyMod.ctrl));
      expect(
        tryParseKey('shift+tab'),
        const Key(code: keyTab, mod: KeyMod.shift),
      );
      expect(tryParseKey('esc'), const Key(code: keyEscape));
      expect(tryParseKey('escape'), const Key(code: keyEscape));
      expect(tryParseKey('f5'), const Key(code: keyF5));
      expect(tryParseKey('pgup'), const Key(code: keyPgUp));
      expect(
        tryParseKey('alt+a'),
        const Key(code: 0x61, mod: KeyMod.alt, text: 'a'),
      );
      expect(
        tryParseKey('A'),
        const Key(code: 0x61, mod: KeyMod.shift, shiftedCode: 0x41, text: 'A'),
      );
    });

    test('parsed keystrokes encode to expected canonical bytes', () {
      List<int> encode(String spec) => _encoder.encodeKey(tryParseKey(spec)!);
      expect(encode('ctrl+c'), orderedEquals(<int>[0x03]));
      expect(encode('enter'), orderedEquals(<int>[0x0d]));
      expect(encode('tab'), orderedEquals(<int>[0x09]));
      expect(encode('shift+tab'), orderedEquals(_utf8('\x1b[Z')));
      expect(encode('backspace'), orderedEquals(<int>[0x7f]));
      expect(encode('up'), orderedEquals(_utf8('\x1b[A')));
      expect(encode('ctrl+up'), orderedEquals(_utf8('\x1b[1;5A')));
      expect(encode('f1'), orderedEquals(_utf8('\x1bOP')));
      expect(encode('delete'), orderedEquals(_utf8('\x1b[3~')));
      expect(encode('alt+a'), orderedEquals(<int>[0x1b, 0x61]));
      expect(encode('A'), orderedEquals(_utf8('A')));
      expect(encode('日'), orderedEquals(_utf8('日')));
      expect(encode('meta+a'), orderedEquals(_utf8('\x1b[97;33u')));
    });
  });

  group('EventEncoder rejects unsupported shapes', () {
    test('key shapes without supported encodings', () {
      expect(
        () => _encoder.encodeKey(const Key(code: 0x61, mod: KeyMod.capsLock)),
        throwsArgumentError,
      );
      expect(
        () => _encoder.encodeKey(const Key(code: 0x61, mod: KeyMod.numLock)),
        throwsArgumentError,
      );
      expect(
        () => _encoder.encodeKey(const Key(code: keyF36)),
        throwsArgumentError,
      );
      expect(
        () => _encoder.encodeKey(const Key(code: keyKp0)),
        throwsArgumentError,
      );
      expect(
        () => _encoder.encodeKey(const Key(code: keyLeftShift)),
        throwsArgumentError,
      );
      expect(
        () => _encoder.encodeKey(const Key(code: keyFind)),
        throwsArgumentError,
      );
      expect(
        () => _encoder.encodeKey(const Key(code: 0x03)),
        throwsArgumentError,
      );
      expect(
        () => _encoder.encodeKey(const Key(code: keyEnter, text: '\r')),
        throwsArgumentError,
      );
      expect(
        () => _encoder.encodeKey(const Key(code: keyExtended, text: 'hello')),
        throwsArgumentError,
      );
      expect(
        () => _encoder.encodeKey(const Key(code: keyExtended, text: 'a')),
        throwsArgumentError,
      );
      expect(
        () => _encoder.encodeKey(const Key(code: 0x61, text: 'ab')),
        throwsArgumentError,
      );
    });

    test('mouse shapes without supported SGR encodings', () {
      expect(
        () => _encoder.encodeMouse(
          MouseClickEvent(const Mouse(x: -1, y: 0, button: MouseButton.left)),
        ),
        throwsRangeError,
      );
      expect(
        () => _encoder.encodeMouse(
          MouseClickEvent(const Mouse(x: 0, y: -1, button: MouseButton.left)),
        ),
        throwsRangeError,
      );
      expect(
        () => _encoder.encodeMouse(
          MouseClickEvent(
            const Mouse(x: 0, y: 0, button: MouseButton.left, mod: KeyMod.meta),
          ),
        ),
        throwsArgumentError,
      );
      expect(
        () => _encoder.encodeMouse(
          MouseClickEvent(const Mouse(x: 0, y: 0, button: MouseButton.none)),
        ),
        throwsArgumentError,
      );
      expect(
        () => _encoder.encodeMouse(
          MouseClickEvent(const Mouse(x: 0, y: 0, button: MouseButton.wheelUp)),
        ),
        throwsArgumentError,
      );
      expect(
        () => _encoder.encodeMouse(
          MouseWheelEvent(const Mouse(x: 0, y: 0, button: MouseButton.left)),
        ),
        throwsArgumentError,
      );
      expect(
        () => _encoder.encodeMouse(
          MouseClickEvent(const Mouse(x: 0, y: 0, button: 99)),
        ),
        throwsArgumentError,
      );
    });
  });
}
