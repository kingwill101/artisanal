# Shaders and images


`drawShader(screen, area, shade, time:)` from
`package:ultraviolet/ultraviolet.dart` calls `shade(x, y, time)` for every
pixel in `area`, two to a cell, and draws the `UvRgb` color it returns at
that pixel. `x` and `y` are local to the rect (`0..width-1` and
`0..height*2-1`), and `time` is in seconds, supplied by the caller — the
painter never reads a clock.

In a TEA model the painter works on an Ultraviolet `Screen` such as a
`Canvas`; paint the shader into a reused canvas and write the rendered
string into the `FrameView`:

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

Run the fuller version with
`dart run example/tui/shader_demo.dart`, which adds switchable fields and
palettes and the keyboard controls.

A shader's colors don't become new styles for the renderer to manage per
cell: `drawShader` emits half-block cells (`▀` with foreground and
background colors), quantizes to an optional palette with 4×4 Bayer ordered
dithering when you pass `palette:` and `dither:`, and reuses cell templates
for repeated color pairs, so a full screen of new colors every frame stays
cheap and unchanged cells are not rewritten by the diffing renderer.

## What a shader can draw

Each of these is a single file under `pkgs/artisanal/example/tui/`, drawn at
60 fps: a fluid simulation
([fluid_demo.dart](../../pkgs/artisanal/example/tui/fluid_demo.dart)), a lit
Earth ([earth_demo.dart](../../pkgs/artisanal/example/tui/earth_demo.dart)),
a raycast hall ([maze_demo.dart](../../pkgs/artisanal/example/tui/maze_demo.dart)),
and the shader showcase above.

## Images

Ultraviolet draws images through its image protocols — kitty graphics,
iTerm2, and Sixel where the terminal supports them — with half-block cells
as the portable fallback (`HalfBlockImageDrawable`). In kitty and Ghostty
the image itself is sent; in other terminals, and inside tmux, it is drawn
in half blocks. Ultraviolet reads pixels rather than files, so it needs no
image decoder: decode a PNG or JPEG with the library of your choice. In a
widget app, the `Image` widget picks a render mode from the session's
capabilities for you:

```dart
Image(
  image: MemoryImage(imageBytes),
  width: 40,
  height: 10,
  renderMode: ImageRenderMode.auto,
)
```

Honest limit: there is no per-frame cell/pixel-size report on the model's
frame the way upstream exposes one, so building an image at one device
pixel per terminal pixel is not a supported pattern here. The terminal
still scales an image to the cells it fills; choose a render mode and an
image size that look right at cell resolution.

## Drawing at 60 fps

A shader or game that animates every frame asks for ticks with `.fps(60)`
or by implementing `FrameTickModel` (see [Motion](motion.md)). The model
supplies the time; `drawShader` itself never reads a clock, which keeps
tests deterministic.
