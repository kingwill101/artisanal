// Hosted entirely in the browser with `runBrowserProgram` + a canvas
// renderer. Compile with `dart compile wasm` (see tool/build.sh).
//
// Uses the public `artisanal/tui.dart` + `artisanal/web.dart` entrypoints —
// no PTY, no server process, no streaming backend.
import 'package:artisanal/tui.dart';
import 'package:artisanal/web.dart';

/// A small counting demo: raw key input changes state, the TEA runtime
/// redraws the canvas, and resize events update the viewport dimensions.
///
/// Implements [FrameTickModel] with [wantsFrameTicks] false so an idle demo
/// does not keep a 60 Hz timer (and full canvas repaint) running. Interactive
/// demos can opt back in by leaving [wantsFrameTicks] true.
class CounterModel implements Model, FrameTickModel {
  const CounterModel({this.count = 0, this.cols = 80, this.rows = 24});

  final int count;
  final int cols;
  final int rows;

  @override
  bool get wantsFrameTicks => false;

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    return switch (msg) {
      KeyMsg(key: Key(type: KeyType.up)) ||
      KeyMsg(key: Key(type: KeyType.runes, runes: [0x2b])) ||
      KeyMsg(key: Key(type: KeyType.runes, runes: [0x6b])) => (
        CounterModel(count: count + 1, cols: cols, rows: rows),
        null,
      ),
      KeyMsg(key: Key(type: KeyType.down)) ||
      KeyMsg(key: Key(type: KeyType.runes, runes: [0x2d])) ||
      KeyMsg(key: Key(type: KeyType.runes, runes: [0x6a])) => (
        CounterModel(count: count - 1, cols: cols, rows: rows),
        null,
      ),
      KeyMsg(key: Key(type: KeyType.runes, runes: [0x72])) => (
        CounterModel(count: 0, cols: cols, rows: rows),
        null,
      ),
      KeyMsg(key: Key(type: KeyType.runes, runes: [0x71])) => (
        this,
        Cmd.quit(),
      ),
      WindowSizeMsg(:final width, :final height) => (
        CounterModel(count: count, cols: width, rows: height),
        null,
      ),
      _ => (this, null),
    };
  }

  @override
  String view() => '''
\x1b[1;36mArtisanal browser counter\x1b[0m
view: ${cols}x$rows

\x1b[1;32mCount: $count\x1b[0m

[↑ / k / +] increment   [↓ / j / -] decrement   [r] reset   [q] quit
''';
}

Future<void> main() async {
  await runBrowserProgram(const CounterModel());
}
