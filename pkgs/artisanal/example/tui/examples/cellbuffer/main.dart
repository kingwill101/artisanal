/// Cellbuffer ellipse animation (mouse spring) ported from Bubble Tea.
library;

import 'dart:math' as math;

import 'package:artisanal/tui.dart' as tui;

const _fps = 60;
const _frequency = 7.5;
const _damping = 0.15;
const _char = '*';

// Core SpringMotion takes stiffness and damping coefficients for unit mass.
// Convert the demo's frequency (Hz) and damping ratio: ω = 2π·f, k = ω²,
// c = 2ζω.
const _omega = _frequency * 2 * math.pi;
const _springStiffness = _omega * _omega;
const _springDamping = 2 * _damping * _omega;
const _springStep = Duration(microseconds: 16667);

class FrameMsg extends tui.Msg {
  const FrameMsg();
}

tui.Cmd _animate() => tui.Cmd.tick(
  const Duration(milliseconds: 1000 ~/ _fps),
  (_) => const FrameMsg(),
);

tui.SpringMotion _newAxisSpring({
  required double value,
  required double velocity,
  required double target,
}) => tui.SpringMotion(
  value: value,
  target: target,
  velocity: velocity,
  stiffness: _springStiffness,
  damping: _springDamping,
);

class CellBuffer {
  List<String> cells = [];
  int stride = 0;

  void init(int w, int h) {
    if (w <= 0 || h <= 0) return;
    stride = w;
    cells = List.filled(w * h, ' ');
  }

  bool get ready => cells.isNotEmpty;
  int get width => stride;
  int get height => stride == 0 ? 0 : (cells.length / stride).ceil();

  void set(int x, int y) {
    if (x < 0 || y < 0 || x >= width || y >= height) return;
    final i = y * stride + x;
    if (i < 0 || i >= cells.length) return;
    cells[i] = _char;
  }

  void wipe() {
    for (var i = 0; i < cells.length; i++) {
      cells[i] = ' ';
    }
  }

  @override
  String toString() {
    final b = StringBuffer();
    for (var i = 0; i < cells.length; i++) {
      if (i > 0 && i % stride == 0 && i < cells.length) b.writeln();
      b.write(cells[i]);
    }
    return b.toString();
  }
}

void _drawEllipse(CellBuffer cb, double xc, double yc, double rx, double ry) {
  var dx = 0.0, dy = 0.0;
  var x = 0.0;
  var y = ry;
  var d1 = ry * ry - rx * rx * ry + 0.25 * rx * rx;
  dx = 2 * ry * ry * x;
  dy = 2 * rx * rx * y;

  while (dx < dy) {
    cb.set((x + xc).toInt(), (y + yc).toInt());
    cb.set((-x + xc).toInt(), (y + yc).toInt());
    cb.set((x + xc).toInt(), (-y + yc).toInt());
    cb.set((-x + xc).toInt(), (-y + yc).toInt());
    if (d1 < 0) {
      x++;
      dx = dx + (2 * ry * ry);
      d1 = d1 + dx + (ry * ry);
    } else {
      x++;
      y--;
      dx = dx + (2 * ry * ry);
      dy = dy - (2 * rx * rx);
      d1 = d1 + dx - dy + (ry * ry);
    }
  }

  var d2 =
      (ry * ry) * ((x + 0.5) * (x + 0.5)) +
      (rx * rx) * ((y - 1) * (y - 1)) -
      (rx * rx * ry * ry);

  while (y >= 0) {
    cb.set((x + xc).toInt(), (y + yc).toInt());
    cb.set((-x + xc).toInt(), (y + yc).toInt());
    cb.set((x + xc).toInt(), (-y + yc).toInt());
    cb.set((-x + xc).toInt(), (-y + yc).toInt());
    if (d2 > 0) {
      y--;
      dy = dy - (2 * rx * rx);
      d2 = d2 + (rx * rx) - dy;
    } else {
      y--;
      x++;
      dx = dx + (2 * ry * ry);
      dy = dy - (2 * rx * rx);
      d2 = d2 + dx - dy + (rx * rx);
    }
  }
}

class CellbufferModel implements tui.Model {
  CellbufferModel({
    CellBuffer? cells,
    double? targetX,
    double? targetY,
    double? x,
    double? y,
    this.xVelocity = 0,
    this.yVelocity = 0,
  }) : cells = cells ?? CellBuffer(),
       targetX = targetX ?? 0,
       targetY = targetY ?? 0,
       x = x ?? 0,
       y = y ?? 0;

  final CellBuffer cells;
  final double targetX;
  final double targetY;
  final double x;
  final double y;
  final double xVelocity;
  final double yVelocity;

  CellbufferModel copyWith({
    CellBuffer? cells,
    double? targetX,
    double? targetY,
    double? x,
    double? y,
    double? xVelocity,
    double? yVelocity,
  }) {
    return CellbufferModel(
      cells: cells ?? this.cells,
      targetX: targetX ?? this.targetX,
      targetY: targetY ?? this.targetY,
      x: x ?? this.x,
      y: y ?? this.y,
      xVelocity: xVelocity ?? this.xVelocity,
      yVelocity: yVelocity ?? this.yVelocity,
    );
  }

  @override
  tui.Cmd? init() => _animate();

  @override
  (tui.Model, tui.Cmd?) update(tui.Msg msg) {
    switch (msg) {
      case tui.KeyMsg():
        return (this, tui.Cmd.quit());

      case tui.WindowSizeMsg(:final width, :final height):
        final ready = cells.ready;
        cells.init(width, height);
        if (!ready) {
          return (
            copyWith(
              targetX: width / 2,
              targetY: height / 2,
              x: width / 2,
              y: height / 2,
            ),
            null,
          );
        }
        return (this, null);

      case tui.MouseMsg(:final x, :final y):
        if (!cells.ready) return (this, null);
        return (copyWith(targetX: x.toDouble(), targetY: y.toDouble()), null);

      case FrameMsg():
        if (!cells.ready) return (this, null);

        cells.wipe();
        final xSpring = _newAxisSpring(
          value: x,
          velocity: xVelocity,
          target: targetX,
        )..update(_springStep);
        final ySpring = _newAxisSpring(
          value: y,
          velocity: yVelocity,
          target: targetY,
        )..update(_springStep);
        _drawEllipse(cells, xSpring.value, ySpring.value, 16, 8);
        return (
          copyWith(
            x: xSpring.value,
            y: ySpring.value,
            xVelocity: xSpring.velocity,
            yVelocity: ySpring.velocity,
          ),
          _animate(),
        );
    }
    return (this, null);
  }

  @override
  String view() => cells.toString();
}

/// Runtime settings shared by terminal and browser sessions.
List<tui.ProgramOption> programOptions() => [
  .fullScreen(),
  .hideCursor(),
  .mouseAllMotion(),
];

Future<void> main() async {
  await tui.runProgram(CellbufferModel(), options: programOptions());
}
