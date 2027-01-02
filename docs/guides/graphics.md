# Shaders and images

Give every pixel a color with a shader callback, and draw images through
the terminal's graphics protocols with a half-block fallback. Both paint
into Ultraviolet screens (`Canvas`, `PixelCanvas`), so they compose with
ordinary `FrameView` text and widgets in the same frame.

On the shader showcase below:

1. `1`–`4` switch the field pattern; `c` cycles the palette.
   The whole screen repaints as a per-pixel field each frame.
2. `+`/`=` and `-` zoom the field scale.
3. `Space` freezes time — the field holds still; `Space` again resumes.
   `q`, `Esc`, or `Ctrl+C` quits.

<ExampleEmbed category="tui" slug="shader" />

Then resize the Mandelbrot below narrower and wider. It starts as a small
preview and sharpens row by row as frame ticks pump more rows; a new size
starts a fresh render behind the preview, and returning to a rendered size
shows the cache instantly (the demo keeps the last four). Only `q`/`Ctrl+C`
quit here.

<ExampleEmbed category="tui" slug="tui-image" />

## Painting a shader

`drawShader(screen, area, shade, time:)` from
`package:ultraviolet/ultraviolet.dart` calls `shade(x, y, time)` twice per
cell (top and bottom pixel, `0..height*2-1`) and draws the returned `UvRgb`
as `▀` cells. The painter never reads a clock; your model supplies seconds.
In a TEA model, paint into a reused `Canvas` and write the result into the
`FrameView`:

```dart run model=ShaderFieldModel id=shader_field
import 'dart:math' as math;

import 'package:artisanal/tui.dart';
import 'package:ultraviolet/ultraviolet.dart' hide Key;

class ShaderFieldModel implements Model, FrameTickModel {
  Duration _elapsed = Duration.zero;
  Canvas? _canvas;

  @override
  bool get wantsFrameTicks => true;

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg case FrameTickMsg(:final delta)) {
      _elapsed += delta;
      return (this, null);
    }
    return switch (msg) {
      KeyMsg(key: Key(type: KeyType.runes, runes: [0x71])) => (this, Cmd.quit()),
      _ => (this, null),
    };
  }

  @override
  Object view() => FrameView(
    content: '',
    paint: (frame) {
      final area = frame.area;
      if (area.width <= 0 || area.height <= 0) return;
      final canvas = _canvas ??= Canvas(area.width, area.height);
      if (canvas.width() != area.width || canvas.height() != area.height) {
        canvas.resize(area.width, area.height);
      }
      canvas.clear();
      final seconds = _elapsed.inMicroseconds / Duration.microsecondsPerSecond;
      drawShader(canvas, rect(0, 0, area.width, area.height), (x, y, time) {
        return UvRgb(
          (128 + 127 * math.sin(x / 9 + time)).round(),
          (128 + 127 * math.sin(y / 7 - time)).round(),
          204,
        );
      }, time: seconds);
      frame.write(canvas.render(trimTrailing: false), wrap: false);
    },
  );
}

Future<void> main() async {
  await runProgram(ShaderFieldModel(), options: [.fullScreen(), .fps(60)]);
}
```

Shader colors don't allocate a fresh style per cell: half-block cells share
templates for repeated color pairs, and passing `palette:` quantizes to
your colors with 4×4 Bayer ordered dithering (`dither:`), so a full screen
of new colors each frame stays cheap and unchanged cells are not rewritten.

More fields to study, each a single file under
`pkgs/artisanal/example/tui/`, run from the repo root with
`dart run pkgs/artisanal/example/tui/<name>_demo.dart`:
`earth_demo.dart` (lit rotating globe) and `maze_demo.dart` (raycast hall)
run on frame ticks. For `fluid_demo.dart`, move the pointer to stir the
ink jets and press `Space` to clear the grid:

<ExampleEmbed category="tui" slug="fluid" />

## Images

Ultraviolet speaks the terminal graphics protocols — kitty graphics, iTerm2,
Sixel — where the terminal supports them, and falls back to half-block
cells (`HalfBlockImageDrawable`) everywhere else, including inside tmux. It
works from pixels, not files: decode PNG/JPEG with your image library, then
draw. In a widget app, the `Image` widget chooses a render mode from the
session's capabilities:

```dart
Image(
  image: MemoryImage(imageBytes),
  width: 40,
  height: 10,
  renderMode: ImageRenderMode.auto,
)
```

There is no per-frame cell pixel-size report to build against, so size
images for cell resolution and let the terminal scale. For progressive
rendering with caching per size, the Mandelbrot embed above is the pattern:
render a few rows per tick into a `PixelCanvas`, keep finished sizes in a
small cache, and show a preview while a new size renders.

## Frame pacing

Automatic ticks need both halves: the model implements `FrameTickModel`
with `wantsFrameTicks` true, and `.fps(n)` sets the tick rate. `.fps`
alone starts nothing. Ticks stop when the model stops asking, so a settled
shader draws nothing — see [Motion](motion.md).
