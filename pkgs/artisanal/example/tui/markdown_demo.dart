import 'dart:math' as math;

import 'package:artisanal/bubbles.dart' show ViewportModel;
import 'package:artisanal/style.dart';
import 'package:artisanal/tui.dart';

/// Runtime settings shared by terminal and browser sessions.
List<ProgramOption> programOptions() => [
  .fullScreen(),
  .mouseCellMotion(),
  .fps(30),
];

/// A Markdown message streaming in a few characters at a time.
///
/// Run with:
///
/// ```sh
/// dart run pkgs/artisanal/example/tui/markdown_demo.dart
/// ```
///
/// The message below is revealed at 70 characters a second (whole words,
/// and whole table rows, at a time), rendered with [MarkdownRenderer]
/// into a stick-to-end [ViewportModel], rests five seconds, and starts
/// again. `space` pauses, `r` restarts, `↑`/`↓` scroll, `q` quits.
Future<void> main() async {
  await runProgram(MarkdownDemoModel(), options: programOptions());
}

/// The streamed message.
const String markdownMessage = r'''## Why deploys got slower

The **image step** runs on every deploy now. It used to run only when `assets/` changed.

1. Key the step's cache on a hash of `assets/`
2. Skip it when the hash is already cached

```ts
const key = hash(assets)
if (cache.has(key)) return
```

| Step   | Before | After |
| ------ | ------ | ----- |
| Images | 41 s   | 2 s   |
| Bundle | 18 s   | 18 s  |
| Total  | 59 s   | 20 s  |

- [x] Cache keyed on the hash
- [ ] Remove the old flag

> A deploy that changes no image is about *3× faster*.
''';

/// Characters per second while streaming.
const int markdownRate = 70;

/// Seconds a finished message rests before restarting.
const int markdownRestSeconds = 5;

/// How much of the message is in once [count] characters are: whole
/// words, and whole table rows (a table heading waits for its rule).
int markdownArrived(int count) {
  // Dart's lastIndexOf rejects a negative start (JS returned -1).
  final clamped = count.clamp(0, markdownMessage.length);
  var end = math.max(0, markdownMessage.lastIndexOf(' ', clamped));
  var line = markdownMessage.lastIndexOf('\n', math.max(0, end - 1)) + 1;
  if (line < markdownMessage.length && markdownMessage[line] == '|') {
    if (markdownMessage.startsWith('| -', line)) {
      line = markdownMessage.lastIndexOf('\n', math.max(0, line - 2)) + 1;
    }
    end = line;
  }
  return end.clamp(0, markdownMessage.length);
}

/// TEA model streaming [markdownMessage] through the Markdown renderer.
final class MarkdownDemoModel implements Model, FrameTickModel {
  /// Creates the demo.
  MarkdownDemoModel();

  /// Scrollable rendered message.
  ViewportModel viewport = ViewportModel(
    width: 70,
    height: 20,
    stickToEnd: true,
  );

  int _width = 80;
  int _height = 24;
  Duration _elapsed = Duration.zero;
  bool _paused = false;

  int _renderedEnd = -1;
  int _renderedWidth = -1;
  String _rendered = '';

  /// Whether streaming is paused.
  bool get paused => _paused;

  /// Whether the whole message has arrived.
  bool get streaming => shownChars < markdownMessage.length;

  /// Characters shown so far in this pass.
  int get shownChars =>
      (_elapsed.inMicroseconds * markdownRate ~/ Duration.microsecondsPerSecond)
          .clamp(
            0,
            markdownMessage.length + markdownRate * markdownRestSeconds,
          );

  @override
  bool get wantsFrameTicks => true;

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    switch (msg) {
      case InterruptMsg():
        return (this, Cmd.quit());
      case FrameTickMsg(:final delta):
        if (!_paused) {
          _elapsed += delta;
          final totalMicros =
              (markdownMessage.length + markdownRate * markdownRestSeconds) *
              Duration.microsecondsPerSecond ~/
              markdownRate;
          if (_elapsed.inMicroseconds > totalMicros) _elapsed = Duration.zero;
          _syncViewport();
        }
      case WindowSizeMsg(:final width, :final height):
        _width = width;
        _height = height;
        viewport = ViewportModel(
          width: _contentWidth,
          height: _bodyHeight,
          stickToEnd: true,
          yOffset: viewport.yOffset,
        );
        _syncViewport();
      case KeyMsg(key: final key) when !key.isRelease:
        if (_isCtrlC(key) || _isPlainRune(key, 0x71)) return (this, Cmd.quit());
        if (_isSpace(key)) {
          _paused = !_paused;
        } else if (_isPlainRune(key, 0x72)) {
          _paused = false;
          _elapsed = Duration.zero;
          _syncViewport();
        } else {
          final (next, cmd) = viewport.update(msg);
          viewport = next;
          return (this, cmd);
        }
      case _:
        break;
    }
    return (this, null);
  }

  int get _contentWidth {
    final room = math.min(72, _width - 3);
    return math.max(10, room - 2);
  }

  int get _bodyHeight => math.max(1, _height - 4);

  void _syncViewport() {
    final end = streaming
        ? markdownArrived(shownChars)
        : markdownMessage.length;
    final source = markdownMessage.substring(0, end) + (streaming ? '▍' : '');
    final width = _contentWidth;
    if (end != _renderedEnd || width != _renderedWidth) {
      _rendered = MarkdownRenderer(options: AnsiRendererOptions(width: width))
          .renderToAnsi(source);
      _renderedEnd = end;
      _renderedWidth = width;
    }
    viewport = viewport.setContent(_rendered);
  }

  @override
  String view() {
    final muted = Style().foreground(Colors.muted);
    final isStreaming = streaming;
    final status = _paused
        ? 'paused'
        : isStreaming
        ? '${markdownArrived(shownChars)} characters'
        : 'done';
    final headerLeft =
        '${Style().foreground(isStreaming ? const BasicColor('#3291ff') : const BasicColor('#3ecf8e')).bold().render('◆')}  '
        '${Style().bold().render('assistant')}';
    final headerVisible = 4 + 'assistant'.length;
    final gap = _width - headerVisible - status.length - 2;
    final header = gap >= 0
        ? '  $headerLeft${' ' * gap}${muted.render(status)}'
        : '  $headerLeft';

    return <String>[
      header,
      '',
      '  ${viewport.view()}',
      muted.render('  ↑↓ scroll · space pauses · r again · q quit'),
    ].join('\n');
  }
}

bool _isCtrlC(Key key) =>
    key.ctrl && key.runes.length == 1 && key.runes.first == 0x63;

bool _isPlainRune(Key key, int rune) =>
    !key.ctrl &&
    !key.alt &&
    !key.meta &&
    !key.hyper &&
    !key.superKey &&
    key.runes.length == 1 &&
    key.runes.first == rune;

bool _isSpace(Key key) =>
    !key.ctrl &&
    !key.alt &&
    (key.type == KeyType.space ||
        (key.type == KeyType.runes &&
            key.runes.length == 1 &&
            key.runes.first == 0x20));
