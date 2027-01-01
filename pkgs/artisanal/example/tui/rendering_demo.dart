import 'dart:convert';

import 'package:artisanal/tui.dart';
import 'package:artisanal/style.dart';
import 'package:ultraviolet/ultraviolet.dart' as uv;

/// Measure a real renderer diff without writing its escape codes to the host.
final class RenderingModel implements Model, FrameTickModel {
  final output = StringBuffer();
  late final renderer = uv.UvTerminalRenderer(
    output,
    env: const ['TERM=xterm-256color'],
  );
  final buffer = uv.Buffer.create(32, 6);
  final heat = List.filled(192, 0);
  final history = <int>[];
  var elapsed = Duration.zero;
  int tick = 0;
  bool paused = false;

  @override
  bool get wantsFrameTicks => !paused;

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg case KeyMsg(:final key) when !key.isRelease) paused = !paused;
    if (msg case FrameTickMsg(:final delta) when !paused) {
      elapsed += delta;
      if (elapsed.inMilliseconds < 100) return (this, null);
      elapsed = Duration.zero;
      tick++;
      for (var i = 0; i < heat.length; i++) {
        if (heat[i] > 0) heat[i]--;
        if ((tick + i ~/ 32 * 7) % 40 != i % 32) continue;
        buffer.setCell(
          i % 32,
          i ~/ 32,
          uv.Cell(content: tick ~/ 40 % 2 == 0 ? '█' : '·'),
        );
        heat[i] = 7;
      }
      renderer.render(buffer);
      renderer.flush();
      history.add(utf8.encode(output.toString()).length);
      output.clear();
      if (history.length > 32) history.removeAt(0);
    }
    return (this, null);
  }

  @override
  String view() => [
    'Terminal diff   ${history.lastOrNull ?? 0} bytes',
    '',
    for (var y = 0; y < 6; y++)
      heat
          .skip(y * 32)
          .take(32)
          .map(
            (level) => Style()
                .foreground(AnsiColor(level == 0 ? 238 : 32 + level * 6))
                .render(level == 0 ? '·' : '█'),
          )
          .join(),
    '',
    history.map((n) => '▁▂▃▄▅▆▇█'[(n ~/ 12).clamp(0, 7)]).join(),
    '',
    'Bright cells changed recently.',
    paused ? 'Press a key to resume' : 'Press a key to pause',
  ].join('\n');
}

Future<void> main() async {
  await runProgram(RenderingModel());
}
