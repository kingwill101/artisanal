import 'package:artisanal/tui.dart';
import 'package:test/test.dart';

import '../../example/tui/frame_glide_demo.dart' as example;

void main() {
  group('frame glide motion demo', () {
    test('gliding highlight springs to selection then stops ticking', () {
      final model = example.GlideModel();
      expect(model.init(), isNull);
      expect(model.view(), isA<FrameView>());

      final (_, startCmd) = model.update(const KeyMsg(Key(KeyType.down)));
      expect(startCmd, isNotNull);
      expect(model.selected, 1);

      final ticker = model.highlightTicker;
      var time = DateTime(2026, 1, 1);
      final (_, firstCmd) = model.update(
        MotionTickMsg(ticker.id, time, generation: ticker.generation),
      );
      expect(firstCmd, isNotNull);
      expect(model.highlightValue, 0.0);

      var sawIntermediate = false;
      var steps = 0;
      while (ticker.motion.moving) {
        time = time.add(const Duration(milliseconds: 16));
        final (_, nextCmd) = model.update(
          MotionTickMsg(ticker.id, time, generation: ticker.generation),
        );
        final value = model.highlightValue;
        if (value > 0 && value < 1) sawIntermediate = true;
        steps++;
        if (steps > 200) fail('spring did not settle');
        if (ticker.motion.moving) {
          expect(nextCmd, isNotNull);
        } else {
          expect(nextCmd, isNull);
        }
      }

      expect(sawIntermediate, isTrue);
      expect(model.highlightValue, 1.0);

      // At rest the model schedules no further highlight frames.
      final (_, idleCmd) = model.update(
        MotionTickMsg(
          ticker.id,
          time.add(const Duration(milliseconds: 16)),
          generation: ticker.generation,
        ),
      );
      expect(idleCmd, isNull);
      expect(model.highlightValue, 1.0);
    });

    test('sliding panel transitions closed and reopens then idles', () {
      final model = example.GlideModel();
      final ticker = model.panelTicker;
      expect(ticker.to(1.0), isNull);
      expect(model.panelValue, 1.0);

      final (_, closeCmd) = model.update(const KeyMsg(Key(KeyType.enter)));
      expect(closeCmd, isNotNull);
      expect(model.panelOpen, isFalse);

      var time = DateTime(2026, 1, 1);
      final (_, firstCmd) = model.update(
        MotionTickMsg(ticker.id, time, generation: ticker.generation),
      );
      expect(firstCmd, isNotNull);
      expect(model.panelValue, 1.0);

      var sawIntermediate = false;
      var steps = 0;
      while (ticker.motion.moving) {
        time = time.add(const Duration(milliseconds: 16));
        final (_, nextCmd) = model.update(
          MotionTickMsg(ticker.id, time, generation: ticker.generation),
        );
        final value = model.panelValue;
        if (value > 0 && value < 1) sawIntermediate = true;
        steps++;
        if (steps > 100) fail('panel transition did not settle');
        if (ticker.motion.moving) {
          expect(nextCmd, isNotNull);
        } else {
          expect(nextCmd, isNull);
        }
      }

      expect(sawIntermediate, isTrue);
      expect(model.panelValue, 0.0);

      final (_, reopenCmd) = model.update(const KeyMsg(Key(KeyType.enter)));
      expect(reopenCmd, isNotNull);
      expect(model.panelOpen, isTrue);
      time = DateTime(2026, 1, 1);
      model.update(
        MotionTickMsg(ticker.id, time, generation: ticker.generation),
      );
      steps = 0;
      while (ticker.motion.moving) {
        time = time.add(const Duration(milliseconds: 16));
        final (_, nextCmd) = model.update(
          MotionTickMsg(ticker.id, time, generation: ticker.generation),
        );
        steps++;
        if (steps > 100) fail('panel reopen did not settle');
        if (!ticker.motion.moving) expect(nextCmd, isNull);
      }
      expect(model.panelValue, 1.0);
      final (_, idleCmd) = model.update(
        MotionTickMsg(
          ticker.id,
          time.add(const Duration(milliseconds: 16)),
          generation: ticker.generation,
        ),
      );
      expect(idleCmd, isNull);
    });

    test('paints the highlight, panel and status at rest', () async {
      final open = await _render(
        example.GlideModel(initialSelected: 1, initiallyOpen: true),
        width: 80,
        height: 20,
      );
      final openText = _screenText(open);
      expect(openText, contains('GLIDE'));
      expect(openText, contains('highlight 1.00'));
      expect(openText, contains('panel 1.00'));
      expect(openText, contains('DETAIL'));
      expect(openText, contains('runtime'));
      open.dispose();

      final closed = await _render(
        example.GlideModel(initialSelected: 1, initiallyOpen: false),
        width: 80,
        height: 20,
      );
      final closedText = _screenText(closed);
      expect(closedText, contains('highlight 1.00'));
      expect(closedText, contains('panel 0.00'));
      expect(closedText, isNot(contains('DETAIL')));
      closed.dispose();
    });
  });
}

Future<UltravioletTuiRenderer> _render(
  example.GlideModel model, {
  required int width,
  required int height,
}) async {
  final terminal = StringTerminal(terminalWidth: width, terminalHeight: height);
  final renderer = UltravioletTuiRenderer(
    terminal: terminal,
    options: const TuiRendererOptions(altScreen: false),
  );
  renderer.render(model.view());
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
