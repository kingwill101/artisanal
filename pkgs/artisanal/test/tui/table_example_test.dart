import 'dart:convert';

import 'package:artisanal/bubbles.dart' as bubbles;
import 'package:artisanal/src/tui/cmd_impl.dart' show WriteRawMsg;
import 'package:artisanal/tui.dart' as tui;
import 'package:test/test.dart';

import '../../example/tui/examples/table/main.dart' as example;

void main() {
  group('table example clipboard copy', () {
    test('c copies the selected row as TSV through OSC 52', () async {
      final table = bubbles.TableModel(
        columns: [
          bubbles.Column(title: 'Rank', width: 4),
          bubbles.Column(title: 'City', width: 10),
        ],
        rows: [
          ['1', 'Tokyo'],
          ['2', 'Paris'],
        ],
        focused: true,
      );
      final model = example.TableDemoModel(table);

      final (_, cmd) = model.update(
        const tui.KeyMsg(tui.Key(tui.KeyType.runes, runes: [0x63])),
      );
      expect(cmd, isA<tui.ParallelCmd>());
      final parallel = cmd! as tui.ParallelCmd;
      expect(parallel.commands, hasLength(2));

      final raw = await parallel.commands.first.execute();
      expect(raw, isA<WriteRawMsg>());
      final data = (raw! as WriteRawMsg).data;
      expect(data, startsWith('\x1b]52;c;'));
      expect(
        utf8.decode(base64.decode(data.substring(7, data.length - 1))),
        '1\tTokyo',
      );

      final printed = await parallel.commands.last.execute();
      expect(printed, isA<tui.PrintLineMsg>());
      expect((printed! as tui.PrintLineMsg).text, contains('1\tTokyo'));

      // Ctrl+C still quits instead of copying.
      final (_, quitCmd) = model.update(
        const tui.KeyMsg(tui.Key(tui.KeyType.runes, runes: [0x63], ctrl: true)),
      );
      expect(quitCmd, isNotNull);
    });
  });
}
