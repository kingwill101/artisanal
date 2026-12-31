import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:artisanal_test/artisanal_test.dart';
import 'package:test/test.dart';
import 'package:ultraviolet/input.dart' as uv;

List<int> _utf8(String text) => utf8.encode(text);

bool _sameBytes(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

void main() {
  group('PtySession input wrappers', () {
    late _ReactivePtyBackend backend;
    late PtySession session;

    setUp(() async {
      late final List<int> pressA;
      late final List<int> ctrlC;
      late final List<int> shiftTab;
      late final List<int> clickPress;
      late final List<int> clickRelease;
      late final List<int> wheel;
      const encoder = uv.EventEncoder();
      pressA = encoder.encodeKey(const uv.Key(code: 0x61, text: 'a'));
      ctrlC = encoder.encodeKey(const uv.Key(code: 0x63, mod: uv.KeyMod.ctrl));
      shiftTab = encoder.encodeKey(
        const uv.Key(code: uv.keyTab, mod: uv.KeyMod.shift),
      );
      clickPress = encoder.encodeMouse(
        uv.MouseClickEvent(
          const uv.Mouse(x: 2, y: 1, button: uv.MouseButton.left),
        ),
      );
      clickRelease = encoder.encodeMouse(
        uv.MouseReleaseEvent(
          const uv.Mouse(x: 2, y: 1, button: uv.MouseButton.right),
        ),
      );
      wheel = <int>[
        ...encoder.encodeMouse(
          uv.MouseWheelEvent(
            const uv.Mouse(x: 1, y: 0, button: uv.MouseButton.wheelDown),
          ),
        ),
        ...encoder.encodeMouse(
          uv.MouseWheelEvent(
            const uv.Mouse(x: 1, y: 0, button: uv.MouseButton.wheelDown),
          ),
        ),
      ];
      backend = _ReactivePtyBackend((bytes) {
        if (_sameBytes(bytes, pressA)) {
          backend.emitText('\x1b[2;4H\x1b[1;31mA\x1b[0m');
        } else if (_sameBytes(bytes, ctrlC)) {
          backend.emitText('\x1b[3;1Hbye');
        } else if (_sameBytes(bytes, clickPress)) {
          backend.emitText('\x1b[2;3H\x1b[44mO\x1b[0m');
        } else if (_sameBytes(bytes, clickRelease)) {
          backend.emitText('\x1b[5;1Hrelease');
        } else if (_sameBytes(bytes, wheel)) {
          backend.emitText('\x1b[6;1Hscroll');
        }
      });
      final harness = PtyHarness(backendFactory: (_) => backend);
      session = await harness.spawn(
        PtySpawnRequest(executable: 'fixture', columns: 20, rows: 8),
      );
      expect(shiftTab, orderedEquals(_utf8('\x1b[Z')));
    });

    tearDown(() async {
      if (!session.isClosed) {
        await session.close(terminate: false);
      }
    });

    test('helpers are recorded in traces and update the screen', () async {
      await session.press(const uv.Key(code: 0x61, text: 'a'));
      final pressedCell = await session.waitForCell(
        3,
        1,
        hasCell(char: 'A', foreground: const PtyBasicColor(1), bold: true),
        timeout: const Duration(seconds: 2),
      );
      expect(pressedCell.x, 3);
      expect(pressedCell.y, 1);
      expect(pressedCell.screen.hasText('A'), isTrue);

      await session.pressKeystroke('ctrl+c');
      final ctrlCCell = await session.waitForCell(
        0,
        2,
        hasCell(char: 'b'),
        timeout: const Duration(seconds: 2),
      );
      expect(ctrlCCell.screen.hasText('bye'), isTrue);

      await session.pressKeystroke('shift+tab');

      await session.clickAt(2, 1);
      await session.waitForCell(
        2,
        1,
        hasCell(char: 'O', background: const PtyBasicColor(4)),
        timeout: const Duration(seconds: 2),
      );

      await session.clickAt(2, 1, button: uv.MouseButton.right, release: true);
      await session.waitForScreenText(
        'release',
        timeout: const Duration(seconds: 2),
      );

      await session.wheelAt(1, 0, delta: -2);
      await session.waitForScreenText(
        'scroll',
        timeout: const Duration(seconds: 2),
      );

      final trace = await session.close(terminate: false);
      final inputs = trace.events.whereType<PtyInputEvent>().toList();
      expect(inputs, hasLength(6));
      expect(inputs[0].bytes, orderedEquals(_utf8('a')));
      expect(inputs[1].bytes, orderedEquals(<int>[0x03]));
      expect(inputs[2].bytes, orderedEquals(_utf8('\x1b[Z')));
      expect(inputs[3].bytes, orderedEquals(_utf8('\x1b[<0;3;2M')));
      expect(inputs[4].bytes, orderedEquals(_utf8('\x1b[<2;3;2m')));
      expect(
        inputs[5].bytes,
        orderedEquals(_utf8('\x1b[<65;2;1M\x1b[<65;2;1M')),
      );
      expect(backend.writes, hasLength(6));
      expect(backend.writes[3], orderedEquals(_utf8('\x1b[<0;3;2M')));

      final roundTripped = PtyTrace.fromJsonLines(trace.toJsonLines());
      expect(roundTripped.inputBytes, orderedEquals(trace.inputBytes));
      expect(roundTripped.screenSnapshot(), equals(session.screen));
      expect(session.screen.hasText('scroll'), isTrue);
    });

    test('invalid wrappers throw before writing or recording', () async {
      expect(() => session.pressKeystroke(''), throwsArgumentError);
      expect(() => session.pressKeystroke('not-a-key'), throwsArgumentError);
      expect(
        () => session.press(const uv.Key(code: 0x61, mod: uv.KeyMod.capsLock)),
        throwsArgumentError,
      );
      expect(() => session.clickAt(-1, 0), throwsRangeError);
      expect(() => session.wheelAt(0, 0, delta: 0), throwsArgumentError);
      expect(() => session.wheelAt(0, -1), throwsRangeError);
      expect(backend.writes, isEmpty);
      expect(session.trace.events.whereType<PtyInputEvent>(), isEmpty);
    });

    test('pressKeystroke forwards canonical keystroke bytes', () async {
      await session.pressKeystroke('enter');
      await session.pressKeystroke('alt+a');
      await session.pressKeystroke('A');
      await session.pressKeystroke('日');
      final inputs = session.trace.events.whereType<PtyInputEvent>().toList();
      expect(inputs, hasLength(4));
      expect(inputs[0].bytes, orderedEquals(<int>[0x0d]));
      expect(inputs[1].bytes, orderedEquals(<int>[0x1b, 0x61]));
      expect(inputs[2].bytes, orderedEquals(_utf8('A')));
      expect(inputs[3].bytes, orderedEquals(_utf8('日')));
    });

    test('clickAt and wheelAt forward UV encoder bytes and buttons', () async {
      await session.clickAt(1, 2, button: uv.MouseButton.middle);
      await session.clickAt(1, 2, button: uv.MouseButton.middle, release: true);
      await session.wheelAt(3, 4, delta: 2);
      final inputs = session.trace.events.whereType<PtyInputEvent>().toList();
      expect(inputs, hasLength(3));
      expect(inputs[0].bytes, orderedEquals(_utf8('\x1b[<1;2;3M')));
      expect(inputs[1].bytes, orderedEquals(_utf8('\x1b[<1;2;3m')));
      expect(
        inputs[2].bytes,
        orderedEquals(_utf8('\x1b[<64;4;5M\x1b[<64;4;5M')),
      );
    });
  });
}

final class _ReactivePtyBackend implements PtyBackend {
  _ReactivePtyBackend(this.onWrite);

  final void Function(Uint8List bytes) onWrite;
  final StreamController<Uint8List> _outputController =
      StreamController<Uint8List>(sync: true);
  final Completer<int> _exitCompleter = Completer<int>();
  final List<List<int>> writes = <List<int>>[];
  bool _closed = false;
  bool _outputClosed = false;

  @override
  Stream<Uint8List> get output => _outputController.stream;

  @override
  Future<int> get exitCode => _exitCompleter.future;

  void emitText(String text) {
    if (!_outputClosed) {
      _outputController.add(Uint8List.fromList(utf8.encode(text)));
    }
  }

  @override
  Future<void> write(Uint8List bytes) async {
    if (_closed) {
      throw StateError('Fake PTY backend is closed.');
    }
    writes.add(List<int>.unmodifiable(bytes));
    onWrite(Uint8List.fromList(bytes));
  }

  @override
  Future<void> resize({required int columns, required int rows}) async {}

  @override
  Future<void> kill() async {
    await finish(143);
  }

  Future<void> finish(int exitCode) async {
    if (!_exitCompleter.isCompleted) {
      _exitCompleter.complete(exitCode);
    }
    await _closeOutput();
  }

  @override
  Future<void> close() async {
    if (_closed) {
      return;
    }
    _closed = true;
    if (!_exitCompleter.isCompleted) {
      _exitCompleter.complete(0);
    }
    await _closeOutput();
  }

  Future<void> _closeOutput() async {
    if (_outputClosed) {
      return;
    }
    _outputClosed = true;
    await _outputController.close();
  }
}
