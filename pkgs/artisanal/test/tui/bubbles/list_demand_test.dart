import 'dart:async';

import 'package:artisanal/bubbles.dart';
import 'package:artisanal/runtime.dart'
    show
        EmbeddedTerminalBackend,
        FrameTickModel,
        FrameTickMsg,
        Key,
        KeyMsg,
        KeyType,
        ProgramHost,
        runProgram;
import 'package:test/test.dart';

KeyMsg _textKey(String text) =>
    KeyMsg(Key(KeyType.runes, runes: text.codeUnits));

void main() {
  group('ListModel frame tick demand', () {
    test('demands ticks only while typeahead is active', () {
      final list = ListModel(items: [StringItem('alpha'), StringItem('beta')]);
      expect(list, isA<FrameTickModel>());
      expect(list.wantsFrameTicks, isFalse);

      list.update(_textKey('b'));
      expect(list.wantsFrameTicks, isTrue);

      list.update(
        FrameTickMsg(
          time: DateTime(2026),
          frameNumber: 1,
          delta: const Duration(milliseconds: 600),
        ),
      );
      expect(list.wantsFrameTicks, isFalse);
    });

    test('Program starts and stops ticks from ListModel demand', () async {
      final list = ListModel(items: [StringItem('alpha'), StringItem('beta')]);
      final input = StreamController<List<int>>();
      final firstTick = Completer<FrameTickMsg>();
      var ticks = 0;

      final run = runProgram<ListModel>(
        list,
        options: [
          .inline(height: 6),
          .startupProbes(false),
          .signalHandlers(false),
          .hotReload(false),
          .fps(120),
          .frameTicks(true),
          .input(input.stream),
          .filter((model, msg) {
            if (msg is FrameTickMsg) {
              ticks++;
              if (!firstTick.isCompleted) firstTick.complete(msg);
            }
            return msg;
          }),
        ],
        host: ProgramHost.backend(EmbeddedTerminalBackend(output: (_) {})),
      );

      // Idle ListModel refuses ticks even though legacy frameTick is true.
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(ticks, 0);

      // A typeahead prefix activates demand.
      input.add([0x62]); // 'b'
      final tick = await firstTick.future.timeout(const Duration(seconds: 2));
      expect(tick.frameNumber, greaterThanOrEqualTo(1));

      // Quit key ends the program.
      input.add([0x71]); // 'q'
      await run.timeout(const Duration(seconds: 2));
      await input.close();
    });
  });
}
