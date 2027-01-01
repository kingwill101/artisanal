import 'package:artisanal/tui.dart';
import 'package:test/test.dart';

import '../../example/tui/dashboard_demo.dart' as example;

final _start = DateTime.utc(2026, 1, 1, 9, 0, 0);

example.DashboardCore _core({
  int seed = 7,
  int historyLength = 256,
  int maxEvents = 200,
}) => example.DashboardCore(
  seed: seed,
  startTime: _start,
  sampleInterval: const Duration(milliseconds: 250),
  historyLength: historyLength,
  maxEvents: maxEvents,
);

void main() {
  group('dashboard core', () {
    test('prefills a bounded 256-entry history deterministically', () {
      final first = _core();
      final second = _core();
      expect(first.cpuHistory, hasLength(256));
      expect(first.cpuHistory, second.cpuHistory);
      expect(first.cpu, second.cpu);
      expect(first.memory, second.memory);
      expect(first.network, second.network);
      expect(first.cpuHistory.last, closeTo(first.cpu, 1e-9));
      expect(first.events, hasLength(1));
      expect(first.events.first.clock, '09:00:00');
      expect(first.clock, _start);

      final otherSeed = _core(seed: 8);
      expect(otherSeed.cpuHistory, isNot(first.cpuHistory));
      expect(otherSeed.cpu, isNot(first.cpu));
    });

    test('tick is deterministic and rolls the 256-entry history', () {
      final first = _core();
      final second = _core();
      final before = List<double>.from(first.cpuHistory);
      for (var i = 0; i < 8; i++) {
        first.tick(const Duration(milliseconds: 250));
        second.tick(const Duration(milliseconds: 250));
      }
      expect(first.clock, _start.add(const Duration(seconds: 2)));
      expect(first.sampleCount, 8);
      expect(first.cpuHistory, second.cpuHistory);
      expect(
        first.events.map((event) => event.message),
        second.events.map((event) => event.message),
      );
      expect(first.events, hasLength(9));
      expect(first.events.last.clock, '09:00:02');

      final single = _core();
      final oldest = List<double>.from(single.cpuHistory);
      single.tick(const Duration(milliseconds: 250));
      expect(single.cpuHistory, hasLength(256));
      expect(single.cpuHistory.first, oldest[1]);
      expect(single.cpuHistory.last, closeTo(single.cpu, 1e-9));
      expect(single.cpuHistory.first, isNot(before.first));
    });

    test('accumulates partial ticks and caps heavy deltas', () {
      final core = _core();
      core.tick(const Duration(milliseconds: 100));
      expect(core.sampleCount, 0);
      expect(core.clock, _start.add(const Duration(milliseconds: 100)));

      core.tick(const Duration(milliseconds: 150));
      expect(core.sampleCount, 1);
      expect(core.clock, _start.add(const Duration(milliseconds: 250)));

      core.tick(const Duration(hours: 2));
      expect(core.sampleCount, 257);
      expect(core.cpuHistory, hasLength(256));
    });

    test('bounds the event log while keeping newest events', () {
      final core = _core(maxEvents: 4);
      for (var i = 0; i < 6; i++) {
        core.tick(const Duration(milliseconds: 250));
      }
      expect(core.events, hasLength(4));
      expect(core.events.last.time, core.clock);
      expect(core.events.last.message, isNotEmpty);
    });

    test('pause freezes clock, series, and pending accumulation', () {
      final core = _core();
      core.tick(const Duration(milliseconds: 250));
      final frozenClock = core.clock;
      final frozenHistory = List<double>.from(core.cpuHistory);
      final frozenEvents = core.events.length;
      core.togglePause();
      expect(core.paused, isTrue);

      core.tick(const Duration(seconds: 5));
      expect(core.clock, frozenClock);
      expect(core.cpuHistory, frozenHistory);
      expect(core.events, hasLength(frozenEvents));

      core.togglePause();
      expect(core.paused, isFalse);
      core.tick(const Duration(milliseconds: 250));
      expect(core.clock, frozenClock.add(const Duration(milliseconds: 250)));
      expect(core.sampleCount, 2);
    });
  });

  group('dashboard model', () {
    test('routes frame ticks and toggles pause with space', () {
      final model = example.DashboardModel(core: _core());
      expect(model.init(), isNull);
      expect(model.view(), isA<FrameView>());
      final before = model.core.clock;
      final (_, cmd) = model.update(
        FrameTickMsg(
          time: before,
          frameNumber: 1,
          delta: const Duration(milliseconds: 250),
        ),
      );
      expect(cmd, isNull);
      expect(model.core.sampleCount, 1);
      expect(model.core.clock, before.add(const Duration(milliseconds: 250)));

      final (_, spaceCmd) = model.update(const KeyMsg(Key(KeyType.space)));
      expect(spaceCmd, isNull);
      expect(model.core.paused, isTrue);
      final frozen = model.core.clock;
      model.update(
        FrameTickMsg(
          time: frozen,
          frameNumber: 2,
          delta: const Duration(seconds: 2),
        ),
      );
      expect(model.core.clock, frozen);

      model.update(const KeyMsg(Key(KeyType.runes, runes: [0x20])));
      expect(model.core.paused, isFalse);
    });

    test('q returns quit', () async {
      final model = example.DashboardModel(core: _core());
      final (_, cmd) = model.update(
        const KeyMsg(Key(KeyType.runes, runes: [0x71])),
      );
      expect(cmd, isNotNull);
      expect(await cmd!.execute(), isA<QuitMsg>());
    });
  });

  group('dashboard render smoke', () {
    test('renders sparkline, meters, log, and clock on a wide frame', () async {
      final core = _core();
      for (var i = 0; i < 12; i++) {
        core.tick(const Duration(milliseconds: 250));
      }
      final model = example.DashboardModel(core: core);
      final renderer = await _render(model.view(), width: 100, height: 30);
      final text = _screenText(renderer);
      expect(text, contains('ARTISANAL DASHBOARD'));
      expect(text, contains('clock 09:00:03'));
      expect(text, contains('[LIVE]'));
      expect(text, contains('SPARKLINE'));
      expect(text, contains('256 samples'));
      expect(text, contains('METERS'));
      expect(text, contains('EVENT LOG'));
      expect(text, contains('CPU'));
      expect(text, contains('MEM'));
      expect(text, contains('NET'));
      expect(text, contains('╭'));
      expect(
        RegExp(r'[▁▂▃▄▅▆▇█]').hasMatch(text),
        isTrue,
        reason: 'expected drawSparklineRow glyphs',
      );
      expect(
        RegExp(r'[█░]').hasMatch(text),
        isTrue,
        reason: 'expected drawMeter glyphs',
      );
      final lastEvent = core.events.last;
      final preview = lastEvent.message.substring(
        0,
        lastEvent.message.length < 12 ? lastEvent.message.length : 12,
      );
      expect(text, contains(preview));
      expect(text, contains('space: pause/resume'));
      renderer.dispose();
    });

    test('renders paused and narrow stacked layouts', () async {
      final core = _core();
      core.tick(const Duration(milliseconds: 500));
      final model = example.DashboardModel(core: core);
      model.update(const KeyMsg(Key(KeyType.space)));
      final renderer = await _render(model.view(), width: 60, height: 24);
      final text = _screenText(renderer);
      expect(text, contains('[PAUSED]'));
      expect(text, contains('SPARKLINE'));
      expect(text, contains('METERS'));
      expect(text, contains('EVENT LOG'));
      expect(text, contains('CPU'));
      expect(text, contains('MEM'));
      expect(text, contains('NET'));
      expect(RegExp(r'[▁▂▃▄▅▆▇█]').hasMatch(text), isTrue);
      renderer.dispose();
    });

    test('shows the stacked dashboard on a phone-sized grid', () async {
      final renderer = await _render(
        example.DashboardModel(core: _core()).view(),
        width: 32,
        height: 24,
      );
      final text = _screenText(renderer);
      expect(text, contains('SPARKLINE'));
      expect(text, contains('METERS'));
      expect(text, contains('EVENT LOG'));
      renderer.dispose();
    });

    test('shows a resize hint below the minimum size', () async {
      final renderer = await _render(
        example.DashboardModel(core: _core()).view(),
        width: 30,
        height: 8,
      );
      expect(_screenText(renderer), contains('resize terminal'));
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
