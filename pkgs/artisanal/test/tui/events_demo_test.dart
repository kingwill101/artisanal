import 'package:artisanal/tui.dart';
import 'package:test/test.dart';

import '../../example/tui/events_demo.dart' as example;

void main() {
  group('events model', () {
    test('records key events with type, code, and modifiers', () {
      final model = example.EventsModel();
      model.update(
        const KeyMsg(
          Key(KeyType.runes, runes: [0x61], ctrl: true, alt: true, shift: true),
        ),
      );
      expect(model.entries, hasLength(1));
      final entry = model.entries.single;
      expect(entry.kind, example.EventKind.key);
      expect(entry.seq, 1);
      expect(entry.detail, contains('type=runes'));
      expect(entry.detail, contains('code=U+0061'));
      expect(entry.detail, contains("'a'"));
      expect(entry.detail, contains('mods=[Ctrl+Alt+Shift]'));
      expect(model.countOf(example.EventKind.key), 1);

      model.update(const KeyMsg(Key(KeyType.enter, shift: true)));
      expect(model.entries.last.detail, contains('type=enter'));
      expect(model.entries.last.detail, contains('code=-'));
      expect(model.entries.last.detail, contains('mods=[Shift]'));

      model.update(
        const KeyMsg(Key(KeyType.runes, runes: [0x78], isRelease: true)),
      );
      expect(model.entries.last.detail, contains('flags=[release]'));
    });

    test('records mouse press, release, wheel, and motion', () {
      final model = example.EventsModel();
      const msgs = <MouseMsg>[
        MouseMsg(
          action: MouseAction.press,
          button: MouseButton.left,
          x: 12,
          y: 4,
          ctrl: true,
        ),
        MouseMsg(
          action: MouseAction.release,
          button: MouseButton.left,
          x: 12,
          y: 4,
        ),
        MouseMsg(
          action: MouseAction.wheel,
          button: MouseButton.wheelDown,
          x: 20,
          y: 7,
          shift: true,
        ),
        MouseMsg(
          action: MouseAction.motion,
          button: MouseButton.none,
          x: 30,
          y: 9,
          alt: true,
        ),
      ];
      for (final msg in msgs) {
        model.update(msg);
      }
      expect(model.entries, hasLength(4));
      expect(
        model.entries.every((entry) => entry.kind == example.EventKind.mouse),
        isTrue,
      );
      expect(model.entries[0].detail, 'press left coords=12,4 mods=[Ctrl]');
      expect(model.entries[1].detail, 'release left coords=12,4 mods=[none]');
      expect(
        model.entries[2].detail,
        'wheel wheelDown coords=20,7 mods=[Shift]',
      );
      expect(model.entries[3].detail, 'motion none coords=30,9 mods=[Alt]');
      expect(model.countOf(example.EventKind.mouse), 4);
    });

    test('records paste, resize, focus, and unknown messages', () {
      final model = example.EventsModel();
      model.update(const PasteMsg('hello\nworld'));
      expect(model.entries.last.kind, example.EventKind.paste);
      expect(model.entries.last.detail, '11 chars "hello\\nworld"');

      model.update(const WindowSizeMsg(120, 40));
      expect(model.width, 120);
      expect(model.height, 40);
      expect(model.entries.last.kind, example.EventKind.resize);
      expect(model.entries.last.detail, 'cols=120 rows=40');

      model.update(const FocusMsg(true));
      model.update(const FocusMsg(false));
      expect(model.entries[model.entries.length - 2].detail, 'gained');
      expect(model.entries.last.detail, 'lost');
      expect(model.countOf(example.EventKind.focus), 2);

      model.update(const _CustomMsg('custom payload'));
      expect(model.entries.last.kind, example.EventKind.other);
      expect(model.entries.last.detail, contains('custom payload'));

      model.update(
        FrameTickMsg(
          time: DateTime.utc(2026),
          frameNumber: 1,
          delta: Duration.zero,
        ),
      );
      expect(model.entries, hasLength(5));
    });

    test('bounds the log and keeps per-kind counts in sync', () {
      final model = example.EventsModel(maxEntries: 3);
      for (var i = 0; i < 5; i++) {
        model.update(KeyMsg(Key(KeyType.runes, runes: [0x61 + i])));
      }
      expect(model.entries, hasLength(3));
      expect(model.totalSeen, 5);
      expect(model.entries.map((entry) => entry.seq), <int>[3, 4, 5]);
      expect(model.countOf(example.EventKind.key), 3);
    });

    test('q and ctrl+c log the key then return quit', () async {
      final model = example.EventsModel();
      final (_, qCmd) = model.update(
        const KeyMsg(Key(KeyType.runes, runes: [0x71])),
      );
      expect(await qCmd!.execute(), isA<QuitMsg>());
      expect(model.entries, hasLength(1));

      final (_, ctrlCCmd) = model.update(
        const KeyMsg(Key(KeyType.runes, runes: [0x63], ctrl: true)),
      );
      expect(await ctrlCCmd!.execute(), isA<QuitMsg>());
      expect(model.entries, hasLength(2));
    });

    test('view enables bracketed paste, mouse, and focus modes', () {
      final model = example.EventsModel();
      expect(model.init(), isNull);
      final view = model.view() as FrameView;
      expect(view.bracketedPaste, isTrue);
      expect(view.mouseMode, MouseMode.allMotion);
      expect(view.reportFocus, isTrue);
    });
  });

  group('events render smoke', () {
    test('shows type badges and decoded details', () async {
      final model = example.EventsModel();
      model.update(const KeyMsg(Key(KeyType.runes, runes: [0x61], ctrl: true)));
      model.update(
        const MouseMsg(
          action: MouseAction.press,
          button: MouseButton.left,
          x: 12,
          y: 4,
        ),
      );
      model.update(
        const MouseMsg(
          action: MouseAction.wheel,
          button: MouseButton.wheelUp,
          x: 20,
          y: 7,
        ),
      );
      model.update(const PasteMsg('pasted\ntext'));
      model.update(const WindowSizeMsg(90, 26));
      model.update(const FocusMsg(true));

      final renderer = await _render(model.view(), width: 100, height: 24);
      final text = _screenText(renderer);
      expect(text, contains('EVENT INSPECTOR'));
      expect(text, contains('mouse=allMotion'));
      expect(text, contains('paste=bracketed'));
      expect(text, contains('focus=on'));
      expect(text, contains('[KEY   ]'));
      expect(text, contains('[MOUSE ]'));
      expect(text, contains('[PASTE ]'));
      expect(text, contains('[RESIZE]'));
      expect(text, contains('[FOCUS ]'));
      expect(text, contains('type=runes code=U+0061'));
      expect(text, contains('mods=[Ctrl]'));
      expect(text, contains('press left coords=12,4'));
      expect(text, contains('wheel wheelUp coords=20,7'));
      expect(text, contains('pasted\\ntext'));
      expect(text, contains('cols=90 rows=26'));
      expect(text, contains('gained'));
      expect(text, contains('KEY 1'));
      expect(text, contains('MOUSE 2'));
      renderer.dispose();
    });

    test('shows waiting hint before any events', () async {
      final model = example.EventsModel();
      final renderer = await _render(model.view(), width: 80, height: 20);
      final text = _screenText(renderer);
      expect(text, contains('EVENT INSPECTOR'));
      expect(text, contains('waiting for events'));
      renderer.dispose();
    });
  });
}

final class _CustomMsg extends Msg {
  const _CustomMsg(this.payload);

  final String payload;

  @override
  String toString() => '_CustomMsg($payload)';
}

Future<UltravioletTuiRenderer> _render(
  Object view, {
  required int width,
  required int height,
}) async {
  final terminal = StringTerminal(terminalWidth: width, terminalHeight: height);
  final renderer = UltravioletTuiRenderer(
    terminal: terminal,
    options: const TuiRendererOptions(altScreen: false),
  );
  renderer.render(view);
  await renderer.flush();
  return renderer;
}

String _screenText(UltravioletTuiRenderer renderer) {
  final screen = renderer.screenBuffer!;
  final lines = <String>[];
  for (var y = 0; y < screen.height(); y++) {
    final line = StringBuffer();
    for (var x = 0; x < screen.width(); x++) {
      line.write(screen.cellAt(x, y)?.content ?? ' ');
    }
    lines.add(line.toString());
  }
  return lines.join('\n');
}
