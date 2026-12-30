import 'package:artisanal/tui.dart';
import 'package:test/test.dart';

import '../../example/tui/frame_view_demo.dart' as example;

void main() {
  group('frame view motion demo', () {
    test('spring retargets until settled then stops ticking', () async {
      final model = example.CounterModel();
      expect(model.init(), isNull);
      expect(model.view(), isA<FrameView>());

      final (_, startCmd) = model.update(const KeyMsg(Key(KeyType.up)));
      expect(startCmd, isNotNull);
      expect(model.count, 1);

      final ticker = model.ticker;
      var time = DateTime(2026, 1, 1);
      final (_, firstCmd) = model.update(
        MotionTickMsg(ticker.id, time, generation: ticker.generation),
      );
      expect(firstCmd, isNotNull);
      expect(model.animatedValue, 0.0);

      final samples = <double>[];
      var steps = 0;
      while (ticker.motion.moving) {
        time = time.add(const Duration(milliseconds: 16));
        final (_, nextCmd) = model.update(
          MotionTickMsg(ticker.id, time, generation: ticker.generation),
        );
        samples.add(model.animatedValue);
        steps++;
        if (steps > 200) fail('spring did not settle');
        if (ticker.motion.moving) {
          expect(nextCmd, isNotNull);
        } else {
          expect(nextCmd, isNull);
        }
      }

      expect(steps, greaterThan(0));
      expect(samples.any((value) => value > 0 && value < 1), isTrue);
      expect(model.animatedValue, 1.0);
      expect(ticker.motion.moving, isFalse);

      final renderer = await _render(model.view(), width: 80, height: 20);
      final screen = [for (var y = 0; y < 20; y++) _line(renderer, y)]
          .join('\n');
      expect(screen, contains('target 1'));
      expect(screen, contains('spring 1.00'));
      renderer.dispose();
    });
  });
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

String _line(UltravioletTuiRenderer renderer, int y) {
  final screen = renderer.screenBuffer!;
  final line = StringBuffer();
  for (var x = 0; x < screen.width(); x++) {
    line.write(screen.cellAt(x, y)?.content ?? ' ');
  }
  return line.toString();
}
