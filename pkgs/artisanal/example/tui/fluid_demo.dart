// Adapted from Vercel Labs TUI's Fluid example under Apache-2.0.
// Dart port with per-model state and Artisanal input, timing and rendering.
// https://github.com/vercel-labs/tui/blob/908ff8e08622523a56d7da4afe9beafde61723d7/examples/fluid.ts
import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:artisanal/tui.dart';
import 'package:ultraviolet/ultraviolet.dart'
    show Canvas, UvRgb, ditherRgb555, drawShader;

List<ProgramOption> programOptions() => [
  .fullScreen(),
  .mouseAllMotion(),
  .fps(60),
];

Future<void> main() async {
  await runProgram(FluidDemoModel(), options: programOptions());
}

/// Four jets of ink in water. Move the pointer to stir.
final class FluidDemoModel implements Model, FrameTickModel {
  final fluid = FluidGrid();
  final quit = KeyBinding(keys: ['q', 'ctrl+c']);
  final clear = KeyBinding(keys: ['space']);
  final _frames = Queue<double>();
  double _elapsed = 0;
  Canvas? _canvas;
  @override
  bool get wantsFrameTicks => true;
  @override
  Cmd? init() => null;
  @override
  (Model, Cmd?) update(Msg msg) {
    switch (msg) {
      case FrameTickMsg(:final delta):
        final ms = delta.inMicroseconds / 1000;
        _elapsed += ms;
        _frames.add(_elapsed);
        while (_frames.first <= _elapsed - 1000) {
          _frames.removeFirst();
        }
        if (fluid.width > 0 && fluid.height > 0) fluid.advance(ms);
      case MouseMsg(:final x, :final y):
        fluid.move(x, y);
      case KeyMsg() when !msg.key.isRelease:
        if (quit.matches(msg)) return (this, Cmd.quit());
        if (clear.matches(msg)) fluid.clear();
    }
    return (this, null);
  }

  @override
  Object view() => FrameView(content: '≋ fluid', paint: _paint);
  void _paint(Frame frame) {
    final w = frame.area.width, h = frame.area.height - 2;
    if (w < 1 || h < 1) return;
    if (fluid.width != w || fluid.height != h * 2) {
      fluid.resize(w, h * 2);
      _canvas = Canvas(w, h);
    }
    final canvas = _canvas!;
    drawShader(
      canvas,
      canvas.bounds(),
      (x, y, _) => ditherRgb555(fluid.shade(x, y), x, y),
    );
    frame.write(
      canvas.render(trimTrailing: false),
      target: FrameArea(0, 1, w, h),
      wrap: false,
    );
    void label(int x, int y, String value, {bool title = false}) {
      if (x < 0 || x >= w) return;
      final style = title ? '1;38;2;255;95;210' : '2';
      frame.write(
        '\x1b[${style}m$value\x1b[0m',
        target: FrameArea(x, y, w - x, 1),
        wrap: false,
      );
    }

    label(1, 0, '≋ fluid', title: true);
    label(10, 0, '$w×${h * 2} pixels, solved every frame');
    if (_elapsed > 1000) {
      final rate = '${math.min(60, _frames.length)} fps';
      label(w - rate.length - 1, 0, rate);
    }
    label(1, h + 1, 'move the pointer to stir · space clears · q quits');
  }
}

/// Velocity and RGB dye at two vertical samples per terminal cell.
final class FluidGrid {
  void advance(double milliseconds) {
    clock += math.min(50, milliseconds);
    simulate((milliseconds / 16.7).clamp(0.5, 2.0));
  }

  static const pressurePasses = 14;
  static const _swirl = 0.16;
  static const _fade = 0.9945;
  static const _drag = 0.9985;
  // Each jet's ink, as red, green and blue: magenta, blue, amber and aqua.
  static const _inks = <double>[
    1,
    0.08,
    0.5,
    0.1,
    0.4,
    1,
    1,
    0.5,
    0.04,
    0.04,
    0.9,
    0.75,
  ];

  var width = 0;
  var height = 0;
  Float32List u = Float32List(0);
  Float32List v = Float32List(0);
  Float32List u0 = Float32List(0);
  Float32List v0 = Float32List(0);
  Float32List red = Float32List(0);
  Float32List green = Float32List(0);
  Float32List blue = Float32List(0);
  Float32List red0 = Float32List(0);
  Float32List green0 = Float32List(0);
  Float32List blue0 = Float32List(0);
  Float32List pressure = Float32List(0);
  Float32List divergence = Float32List(0);
  Float32List curl = Float32List(0);
  // The dye blurred, added back as a glow around what's bright.
  Float32List glowR = Float32List(0);
  Float32List glowG = Float32List(0);
  Float32List glowB = Float32List(0);
  Float32List blur = Float32List(0);

  // The pointer, in pixels, and where it was a frame ago; -1 until it has moved over the fluid.
  double px = -1, py = -1, lastX = -1, lastY = -1;
  bool moved = false;
  void move(int x, int y) {
    px = x + 0.5;
    py = (y - 1) * 2.0 + 1;
    moved = true;
  }

  double clock = 0;

  void resize(int columns, int rows) {
    if (columns == width && rows == height) {
      return;
    }
    width = columns;
    height = rows;
    final size = math.max(1, width * height);
    u = Float32List(size);
    v = Float32List(size);
    u0 = Float32List(size);
    v0 = Float32List(size);
    red = Float32List(size);
    green = Float32List(size);
    blue = Float32List(size);
    red0 = Float32List(size);
    green0 = Float32List(size);
    blue0 = Float32List(size);
    pressure = Float32List(size);
    divergence = Float32List(size);
    curl = Float32List(size);
    glowR = Float32List(size);
    glowG = Float32List(size);
    glowB = Float32List(size);
    blur = Float32List(size);
  }

  void clear() {
    u.fillRange(0, u.length, 0);
    v.fillRange(0, v.length, 0);
    red.fillRange(0, red.length, 0);
    green.fillRange(0, green.length, 0);
    blue.fillRange(0, blue.length, 0);
  }

  /// Carries a field along the velocity: each pixel takes the value from where it came from.
  void advect(Float32List to, Float32List from, double step, double keep) {
    final maxX = width - 1.001;
    final maxY = height - 1.001;
    for (var y = 1; y < height - 1; y++) {
      for (var x = 1; x < width - 1; x++) {
        final at = x + y * width;
        final fromX = math.max(0, math.min(maxX, x - step * u0[at]));
        final fromY = math.max(0, math.min(maxY, y - step * v0[at]));
        final left = fromX.toInt();
        final top = fromY.toInt();
        final fx = fromX - left;
        final fy = fromY - top;
        final corner = left + top * width;
        final above = from[corner] * (1 - fx) + from[corner + 1] * fx;
        final below =
            from[corner + width] * (1 - fx) + from[corner + width + 1] * fx;
        to[at] = (above * (1 - fy) + below * fy) * keep;
      }
    }
  }

  /// Spins up the eddies the grid smooths away, so the ink keeps curling.
  void swirl(double step) {
    for (var y = 1; y < height - 1; y++) {
      for (var x = 1; x < width - 1; x++) {
        final at = x + y * width;
        curl[at] =
            0.5 * ((v[at + 1]) - v[at - 1] - u[at + width] + u[at - width]);
      }
    }
    for (var y = 2; y < height - 2; y++) {
      for (var x = 2; x < width - 2; x++) {
        final at = x + y * width;
        final across = curl[at + 1].abs() - curl[at - 1].abs();
        final down = curl[at + width].abs() - curl[at - width].abs();
        final length = math.sqrt(across * across + down * down) + 0.00001;
        final spin = curl[at] * _swirl * step;
        u[at] = u[at] + (down / length) * spin;
        v[at] = v[at] - (across / length) * spin;
      }
    }
  }

  /// Takes the divergence out of the velocity, so the fluid neither piles up nor thins.
  void project() {
    for (var y = 1; y < height - 1; y++) {
      for (var x = 1; x < width - 1; x++) {
        final at = x + y * width;
        divergence[at] =
            -0.5 * ((u[at + 1]) - u[at - 1] + v[at + width] - v[at - width]);
      }
    }
    pressure.fillRange(0, pressure.length, 0);
    for (var pass = 0; pass < pressurePasses; pass++) {
      for (var y = 1; y < height - 1; y++) {
        for (var x = 1; x < width - 1; x++) {
          final at = x + y * width;
          pressure[at] =
              ((divergence[at]) +
                  pressure[at - 1] +
                  pressure[at + 1] +
                  pressure[at - width] +
                  pressure[at + width]) *
              0.25;
        }
      }
    }
    for (var y = 1; y < height - 1; y++) {
      for (var x = 1; x < width - 1; x++) {
        final at = x + y * width;
        u[at] =
            ((u[at]) - 0.5 * ((pressure[at + 1]) - pressure[at - 1])) * _drag;
        v[at] =
            ((v[at]) - 0.5 * ((pressure[at + width]) - pressure[at - width])) *
            _drag;
      }
    }
  }

  /// A drop of dye and a push, soft at its edge.
  void splat(
    double x,
    double y,
    double pushX,
    double pushY,
    int ink,
    double amount,
    double radius,
  ) {
    final dyeR = _inks[ink * 3];
    final dyeG = _inks[ink * 3 + 1];
    final dyeB = _inks[ink * 3 + 2];
    final reach = (radius * 2.5).ceil();
    final fromX = math.max(1, (x - reach).floor());
    final toX = math.min(width - 2, (x + reach).ceil());
    final fromY = math.max(1, (y - reach).floor());
    final toY = math.min(height - 2, (y + reach).ceil());
    for (var row = fromY; row <= toY; row++) {
      for (var column = fromX; column <= toX; column++) {
        final fall = math.exp(
          -((column - x) * (column - x) + (row - y) * (row - y)) /
              (radius * radius),
        );
        final at = column + row * width;
        u[at] = u[at] + pushX * fall;
        v[at] = v[at] + pushY * fall;
        red[at] = red[at] + dyeR * amount * fall;
        green[at] = green[at] + dyeG * amount * fall;
        blue[at] = blue[at] + dyeB * amount * fall;
      }
    }
  }

  /// A field blurred across and then down, a few pixels wide.
  void soften(Float32List to, Float32List from) {
    for (var y = 0; y < height; y++) {
      for (var x = 2; x < width - 2; x++) {
        final at = x + y * width;
        blur[at] =
            ((from[at - 2]) +
                from[at + 2] +
                2 * ((from[at - 1]) + from[at + 1]) +
                3 * from[at]) /
            9;
      }
    }
    final down = width * 2;
    for (var y = 2; y < height - 2; y++) {
      for (var x = 0; x < width; x++) {
        final at = x + y * width;
        to[at] =
            ((blur[at - down]) +
                blur[at + down] +
                2 * ((blur[at - width]) + blur[at + width]) +
                3 * blur[at]) /
            9;
      }
    }
  }

  void simulate(double step) {
    final time = clock / 1000;
    final scale = math.min(width, height);
    // Jets that wander around the middle and aim past it, each a hue that drifts.
    for (var jet = 0; jet < 4; jet++) {
      final around = time * (0.21 + jet * 0.045) + jet * 1.571;
      final x = width / 2 + math.cos(around) * width * 0.34;
      final y = height / 2 + math.sin(around * 1.37 + jet) * height * 0.3;
      final aim =
          math.atan2(height / 2 - y, width / 2 - x) +
          math.sin(time * 0.53 + jet * 2.1) * 1.1;
      final force =
          scale * 0.026 * (0.7 + 0.3 * math.sin(time * 1.7 + jet * 1.3));
      splat(
        x,
        y,
        math.cos(aim) * force * step,
        math.sin(aim) * force * step,
        jet,
        0.26 * step,
        scale * 0.022,
      );
    }
    if (moved && lastX >= 0) {
      final pushX = math.max(-12.0, math.min(12.0, px - lastX));
      final pushY = math.max(-12.0, math.min(12.0, py - lastY));
      splat(
        px,
        py,
        pushX * 0.55,
        pushY * 0.55,
        (time / 2).floor() % 4,
        1.2,
        scale * 0.04,
      );
    }
    lastX = px;
    lastY = py;
    moved = false;

    swirl(step);
    u0.setAll(0, u);
    v0.setAll(0, v);
    advect(u, u0, step, 1);
    advect(v, v0, step, 1);
    project();
    u0.setAll(0, u);
    v0.setAll(0, v);
    red0.setAll(0, red);
    green0.setAll(0, green);
    blue0.setAll(0, blue);
    advect(red, red0, step, _fade);
    advect(green, green0, step, _fade);
    advect(blue, blue0, step, _fade);
    soften(glowR, red);
    soften(glowG, green);
    soften(glowB, blue);
  }

  UvRgb shade(int x, int y) {
    final at = x + y * width;
    final r = red[at] + glowR[at] * 0.5;
    final g = green[at] + glowG[at] * 0.5;
    final b = blue[at] + glowB[at] * 0.5;
    // Brightness is curved on its own, so thin ink falls to black and thick ink keeps its hue;
    // only the thickest burns toward white.
    final most = math.max(math.max(r, g), math.max(b, 0.0001));
    final lit = 1 - math.exp(-most * 2.6);
    final scale = math.pow(lit, 1.35).toDouble() / most;
    final hot = math.max(0.0, most - 1.5) * 0.25;
    int channel(double value) =>
        ((value * scale + hot).clamp(0, 1) * 255).round();
    return UvRgb(channel(r), channel(g), channel(b));
  }
}
