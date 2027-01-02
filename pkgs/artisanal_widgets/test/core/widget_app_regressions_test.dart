import 'package:artisanal/style.dart' show AdaptiveColor, BasicColor;
import 'package:artisanal/tui.dart'
    show
        Cmd,
        InterruptMsg,
        Key,
        KeyMsg,
        KeyType,
        Msg,
        QuitMsg,
        RenderMetrics,
        RenderMetricsMsg,
        View,
        WindowSizeMsg;
import 'package:artisanal_widgets/widgets.dart' as w;
import 'package:artisanal_widgets/testing.dart';
import 'package:test/test.dart';

void main() {
  group('WidgetApp regressions', () {
    test('backgroundColorBuilder updates terminal View background', () {
      var active = const BasicColor('#111111');
      final app = w.WidgetApp(
        w.Text('hello'),
        backgroundColorBuilder: (_) => active,
      );

      final first = app.view();
      expect(first, isA<View>());
      expect(
        (first as View).backgroundColor,
        equals(const BasicColor('#111111')),
      );

      active = const BasicColor('#eeeeee');
      final second = app.view();
      expect(second, isA<View>());
      expect(
        (second as View).backgroundColor,
        equals(const BasicColor('#eeeeee')),
      );
    });

    test('backgroundColorBuilder uses post-build route background', () {
      var active = const BasicColor('#111111');
      final app = w.WidgetApp(
        _SetBackgroundInBuild(() {
          active = const BasicColor('#eeeeee');
        }),
        backgroundColorBuilder: (_) => active,
      );

      final first = app.view();
      expect(first, isA<View>());
      expect(
        (first as View).backgroundColor,
        equals(const BasicColor('#eeeeee')),
      );
    });

    test('AdaptiveColor background resolves with terminal dark-mode state', () {
      final app = w.WidgetApp(
        w.Text('hello'),
        initialHasDarkBackground: false,
        backgroundColorBuilder: (_) => const AdaptiveColor(
          light: BasicColor('#f6f8fa'),
          dark: BasicColor('#0d1117'),
        ),
      );

      final lightView = app.view() as View;
      expect(lightView.backgroundColor, equals(const BasicColor('#f6f8fa')));

      app.hasDarkBackground = true;
      final darkView = app.view() as View;
      expect(darkView.backgroundColor, equals(const BasicColor('#0d1117')));
    });

    test('update after dispose is a no-op (no crash, no dispatch)', () async {
      var keysSeen = 0;
      final app = w.WidgetApp(_KeyCountingText(onKey: () => keysSeen++));
      app.view();
      app.dispose();

      // Ordinary keys, Ctrl+C, and resize must all be inert after dispose:
      // the tree is unmounted, so dispatching could resurrect it or crash.
      final messages = <Msg>[
        const KeyMsg(Key(KeyType.enter)),
        const KeyMsg(Key(KeyType.runes, runes: [0x63], ctrl: true)),
        const WindowSizeMsg(80, 24),
      ];
      for (final msg in messages) {
        final (_, cmd) = app.update(msg);
        expect(cmd, isNull, reason: '$msg');
      }
      expect(keysSeen, 0);
      expect(app.view(), '');
    });

    test('unconsumed Ctrl+C and InterruptMsg quit by default', () async {
      final app = w.WidgetApp(w.Text('hi'));
      app.view();
      const messages = [
        // Parsed form: ctrl modifier + 'c' rune.
        KeyMsg(Key(KeyType.runes, runes: [0x63], ctrl: true)),
        // Raw form: single 0x03 rune, as delivered in raw terminal mode.
        KeyMsg(Key(KeyType.runes, runes: [0x03])),
        InterruptMsg(),
      ];
      for (final msg in messages) {
        final (_, cmd) = app.update(msg);
        expect(await cmd!.execute(), isA<QuitMsg>(), reason: '$msg');
      }
    });

    test('consumed Ctrl+C does not quit', () async {
      final app = w.WidgetApp(_CtrlCConsumer());
      app.view();
      final (_, cmd) = app.update(
        const KeyMsg(Key(KeyType.runes, runes: [0x63], ctrl: true)),
      );
      expect(cmd, isNotNull);
      // Cmd.none(): the consumer handled the key without quitting.
      expect(await cmd!.execute(), isNull);
    });

    test('needsRenderAfterMetrics tracks manual overlay dirtiness', () async {
      final app = w.WidgetApp(w.DebugOverlay(child: w.Text('x')));
      app.view();
      expect(app.needsRenderAfterMetrics, isFalse);

      app.update(RenderMetricsMsg(RenderMetrics()));
      expect(app.needsRenderAfterMetrics, isTrue);
    });

    test('quitOnCtrlC false opts out of the default', () async {
      final app = w.WidgetApp(w.Text('hi'), quitOnCtrlC: false);
      app.view();
      final (_, cmd) = app.update(
        const KeyMsg(Key(KeyType.runes, runes: [0x63], ctrl: true)),
      );
      expect(cmd, isNull);
    });

    test('build exceptions render TUIErrorWidget fallback', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      await tester.pumpWidget(_ThrowInBuild());

      expect(tester.find.text('Build failed in _ThrowInBuild:'), isTrue);
      expect(tester.find.text('boom from build'), isTrue);
    });
  });
}

class _KeyCountingText extends w.StatefulWidget {
  _KeyCountingText({required this.onKey});

  final void Function() onKey;

  @override
  w.State<_KeyCountingText> createState() => _KeyCountingTextState();
}

class _KeyCountingTextState extends w.State<_KeyCountingText> {
  @override
  w.Widget build(w.BuildContext context) => w.Text('counter');

  @override
  Cmd? handleUpdate(Msg msg) {
    if (msg is KeyMsg) widget.onKey();
    return null;
  }
}

class _CtrlCConsumer extends w.StatefulWidget {
  @override
  w.State<_CtrlCConsumer> createState() => _CtrlCConsumerState();
}

class _CtrlCConsumerState extends w.State<_CtrlCConsumer> {
  @override
  w.Widget build(w.BuildContext context) => w.Text('consumer');

  @override
  Cmd? handleUpdate(Msg msg) {
    if (msg is KeyMsg && msg.key.ctrl && msg.key.char == 'c') {
      return Cmd.none();
    }
    return null;
  }
}

class _ThrowInBuild extends w.StatelessWidget {
  @override
  w.Widget build(w.BuildContext context) {
    throw StateError('boom from build');
  }
}

class _SetBackgroundInBuild extends w.StatelessWidget {
  _SetBackgroundInBuild(this.onBuild);

  final void Function() onBuild;

  @override
  w.Widget build(w.BuildContext context) {
    onBuild();
    return w.Text('ok');
  }
}
