// Divergence: upstream paints pixels through its own pixel canvas
// (font-sized glyphs, soft alpha shadows) and hit-tests in pixel
// space. Here everything is a UV [PixelCanvas] in half-block pixels
// (1px per column, 2px per row): windows live in cell coordinates,
// shadows are one solid offset rect (no alpha blending), and the
// window/menu labels are written as cells after the pixel blit.
import 'dart:math' as math;

import 'package:artisanal/tui.dart';
import 'package:ultraviolet/ultraviolet.dart' hide Key, MouseMode, MouseButton;

/// Title bar height in cells.
const int desktopTitleRows = 3;

/// Menu bar height in cells.
const int desktopMenuRows = 2;

const UvRgb _desk = UvRgb(0xd8, 0xd2, 0xc6);
const UvRgb _deskDot = UvRgb(0xcb, 0xc4, 0xb6);
const UvRgb _bar = UvRgb(0xf1, 0xed, 0xe5);
const UvRgb _ink = UvRgb(0x23, 0x26, 0x2e);
const UvRgb _soft = UvRgb(0x7c, 0x7a, 0x75);
const UvRgb _paper = UvRgb(0xf8, 0xf5, 0xef);
const UvRgb _cobalt = UvRgb(0x1d, 0x4f, 0xc4);
const UvRgb _cobaltDeep = UvRgb(0x14, 0x3a, 0x94);
const UvRgb _idle = UvRgb(0x9a, 0xa0, 0xad);
const UvRgb _yellow = UvRgb(0xff, 0xcc, 0x1a);
const UvRgb _shadow = UvRgb(0x8f, 0x8a, 0x7d);

/// A small desktop in the terminal: a menu bar and four overlapping
/// windows, each with something running in it, dragged by their title
/// bars with the mouse; the last touched window is in front.
///
/// Run with:
///
/// ```sh
/// dart run example/tui/desktop_demo.dart
/// ```
Future<void> main() async {
  await runProgram(
    DesktopDemoModel(),
    options: [.fullScreen(), .mouseCellMotion(), .fps(30)],
  );
}

/// One desktop window, in cell coordinates.
final class DesktopPane {
  /// Creates a pane named [name] at ([x], [y]), sized in cells.
  DesktopPane(this.name, this.x, this.y, this.width, this.height);

  /// Window name shown in its title bar.
  final String name;

  /// Left column.
  int x;

  /// Top row.
  int y;

  /// Width in cells.
  final int width;

  /// Height in cells.
  final int height;
}

/// TEA model for the tiny desktop.
final class DesktopDemoModel implements Model, FrameTickModel {
  /// Creates the desktop with upstream's window heap.
  DesktopDemoModel() : panes = _initialPanes();

  /// Windows back-to-front; the last is on top.
  final List<DesktopPane> panes;

  int _width = 120;
  int _height = 40;
  bool _laidOut = false;
  Duration _elapsed = Duration.zero;
  DesktopPane? _dragged;
  int _holdX = 0;
  int _holdY = 0;

  Canvas? _canvas;

  /// Pane being dragged, if any.
  DesktopPane? get dragged => _dragged;

  /// Frontmost pane, or `null` when there are none.
  DesktopPane? get frontPane => panes.isEmpty ? null : panes.last;

  @override
  bool get wantsFrameTicks => true;

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    switch (msg) {
      case InterruptMsg():
        return (this, Cmd.quit());
      case WindowSizeMsg(:final width, :final height):
        _width = width;
        _height = height;
        if (!_laidOut) {
          _laidOut = true;
          _layoutHeap();
        }
        _clampPanes();
      case FrameTickMsg(:final delta):
        _elapsed += delta;
      case MouseMsg(:final action, :final button, :final x, :final y)
          when button == MouseButton.left:
        _handleMouse(action, x, y);
      case KeyMsg(key: final key) when !key.isRelease:
        if (_isCtrlC(key) || _isPlainRune(key, 0x71)) return (this, Cmd.quit());
      case _:
        break;
    }
    return (this, null);
  }

  void _handleMouse(MouseAction action, int x, int y) {
    switch (action) {
      case MouseAction.press:
        for (var i = panes.length - 1; i >= 0; i--) {
          final pane = panes[i];
          if (x >= pane.x &&
              x < pane.x + pane.width &&
              y >= pane.y &&
              y < pane.y + pane.height) {
            // To the front, whatever part was pressed; the title drags.
            panes.removeAt(i);
            panes.add(pane);
            if (y < pane.y + desktopTitleRows) {
              _dragged = pane;
              _holdX = x - pane.x;
              _holdY = y - pane.y;
            }
            break;
          }
        }
      case MouseAction.motion:
        final pane = _dragged;
        if (pane != null) {
          pane.x = (x - _holdX).clamp(-pane.width + 10, _width - 10);
          pane.y = (y - _holdY).clamp(
            desktopMenuRows,
            math.max(desktopMenuRows, _height - desktopTitleRows),
          );
        }
      case MouseAction.release:
        _dragged = null;
      case MouseAction.wheel:
        break;
    }
  }

  void _layoutHeap() {
    // Upstream heap, as fractions of the terminal, clamped to fit.
    final specs = <(double, double)>[
      (0.06, 0.62),
      (0.03, 0.14),
      (0.22, 0.48),
      (0.41, 0.29),
    ];
    for (var i = 0; i < panes.length && i < specs.length; i++) {
      panes[i].x = (specs[i].$1 * _width).round();
      panes[i].y = (specs[i].$2 * _height).round();
    }
  }

  void _clampPanes() {
    if (_dragged != null) return;
    for (final pane in panes) {
      pane.x = pane.x.clamp(-pane.width + 10, math.max(0, _width - 10));
      pane.y = pane.y.clamp(
        desktopMenuRows,
        math.max(desktopMenuRows, _height - desktopTitleRows),
      );
    }
  }

  @override
  Object view() => FrameView(
    content: 'pane · file · view        drag a title bar · q quits',
    windowTitle: 'Artisanal desktop demo',
    paint: _paint,
  );

  double get _seconds =>
      _elapsed.inMicroseconds / Duration.microsecondsPerSecond;

  void _paint(Frame frame) {
    final area = frame.area;
    final w = area.width;
    final h = area.height;
    if (w <= 0 || h <= 0) return;

    final pixels = PixelCanvas(w, h * 2, background: _desk);
    // Desktop dots, spaced like upstream's.
    for (var y = desktopMenuRows * 2 + 6; y < h * 2; y += 12) {
      for (var x = 3; x < w; x += 6) {
        pixels.setPixel(x, y, _deskDot);
      }
    }
    for (var i = 0; i < panes.length; i++) {
      _paintPane(pixels, panes[i], front: i == panes.length - 1);
    }
    // Menu bar over everything.
    pixels.drawRect(0, 0, w, desktopMenuRows * 2, _bar, filled: true);
    pixels.drawRect(0, desktopMenuRows * 2, w, 1, _ink, filled: true);
    pixels.drawRect(4, 2, 9, 9, _cobalt, filled: true);
    pixels.drawRect(8, 6, 5, 5, _yellow, filled: true);

    final canvas = _canvas ??= Canvas(w, h);
    if (canvas.width() != w || canvas.height() != h) canvas.resize(w, h);
    canvas.clear();
    pixels.draw(canvas, rect(0, 0, w, h));

    // Labels are cells, written over the pixel blit.
    _writeText(canvas, 18, 0, 'pane', _ink);
    _writeText(canvas, 25, 0, 'file', _soft);
    _writeText(canvas, 32, 0, 'view', _soft);
    _writeText(canvas, w - 10, 0, _menuClock(), _ink);
    for (final pane in panes) {
      _writeText(
        canvas,
        pane.x + 6,
        pane.y,
        pane.name,
        const UvRgb(255, 255, 255),
      );
    }
    frame.write(canvas.render(trimTrailing: false), target: area, wrap: false);
  }

  String _menuClock() {
    final totalMinutes = 12 + _seconds * 1.2;
    final minute = totalMinutes.floor() % 60;
    final hour = ((3 + (totalMinutes / 60).floor()) % 12) + 1;
    return '$hour:${minute.toString().padLeft(2, '0')}';
  }

  void _paintPane(PixelCanvas canvas, DesktopPane pane, {required bool front}) {
    final x = pane.x;
    final y = pane.y * 2;
    final w = pane.width;
    final h = pane.height * 2;
    final titleH = desktopTitleRows * 2;

    // Solid shadow, offset down-right (no alpha in a PixelCanvas).
    canvas.drawRect(x + 2, y + 2, w, h, _shadow, filled: true);
    canvas.drawRect(x - 1, y - 1, w + 2, h + 2, _ink, filled: true);
    canvas.drawRect(x, y, w, h, _paper, filled: true);
    canvas.drawRect(x, y, w, titleH - 1, front ? _cobalt : _idle, filled: true);
    if (front) {
      canvas.drawRect(x, y, w, 1, const UvRgb(0x4d, 0x7a, 0xe6), filled: true);
    }
    canvas.drawRect(x, y + titleH - 1, w, 1, _ink, filled: true);
    canvas.drawRect(
      x + 3,
      y + 3,
      9,
      9,
      front ? _cobaltDeep : _idle,
      filled: true,
    );
    canvas.drawRect(
      x + 4,
      y + 4,
      7,
      7,
      front ? _yellow : const UvRgb(0xc9, 0xcc, 0xd3),
      filled: true,
    );

    switch (pane.name) {
      case 'clock':
        _paintClock(canvas, pane);
      case 'globe':
        _paintGlobe(canvas, pane);
      case 'paint':
        _paintPaint(canvas, pane);
      case 'chart':
        _paintChart(canvas, pane);
    }
  }

  void _paintClock(PixelCanvas canvas, DesktopPane pane) {
    final cx = pane.x + pane.width ~/ 2;
    final cy = pane.y * 2 + desktopTitleRows * 2 + (pane.height * 2 - 12) ~/ 2;
    final radius = math.min(pane.width, pane.height * 2 - 12) ~/ 2 - 2;
    if (radius <= 2) return;
    canvas.drawCircle(cx, cy, radius, _ink, filled: true);
    canvas.drawCircle(
      cx,
      cy,
      radius - 1,
      const UvRgb(255, 253, 248),
      filled: true,
    );
    for (var hour = 0; hour < 12; hour++) {
      final angle = hour / 12 * math.pi * 2;
      final inner = radius - (hour % 3 == 0 ? 5 : 3);
      canvas.drawLine(
        cx + (math.sin(angle) * inner).round(),
        cy - (math.cos(angle) * inner).round(),
        cx + (math.sin(angle) * (radius - 2)).round(),
        cy - (math.cos(angle) * (radius - 2)).round(),
        _ink,
      );
    }
    final totalMinutes = 12 + _seconds * 1.2;
    void hand(double turn, double length, UvRgb color, bool thick) {
      final tx = cx + (math.sin(turn * math.pi * 2) * length).round();
      final ty = cy - (math.cos(turn * math.pi * 2) * length).round();
      canvas.drawLine(cx, cy, tx, ty, color);
      if (thick) canvas.drawLine(cx + 1, cy, tx + 1, ty, color);
    }

    hand((4 + totalMinutes / 60) / 12, radius * 0.5, _ink, true);
    hand(totalMinutes / 60, radius * 0.78, _ink, true);
    hand(_seconds / 6, radius * 0.84, _cobalt, false);
    canvas.drawCircle(cx, cy, 2, _yellow, filled: true);
  }

  void _paintGlobe(PixelCanvas canvas, DesktopPane pane) {
    final top = pane.y * 2 + desktopTitleRows * 2;
    final bottom = (pane.y + pane.height) * 2;
    canvas.drawRect(
      pane.x + 1,
      top,
      pane.width - 2,
      bottom - top,
      const UvRgb(0x10, 0x19, 0x2e),
      filled: true,
    );
    final cx = pane.x + pane.width ~/ 2;
    final cy = top + (bottom - top) ~/ 2;
    final radius = math.min(pane.width, bottom - top) ~/ 2 - 2;
    if (radius <= 2) return;
    final turn = _seconds * 1.1;
    for (var py = -radius; py <= radius; py++) {
      for (var px = -radius; px <= radius; px++) {
        final far = px * px + py * py;
        if (far > radius * radius) continue;
        final nx = px / radius;
        final ny = py / radius;
        final nz = math.sqrt(math.max(0.0, 1 - nx * nx - ny * ny));
        final east = math.atan2(nx, nz) + turn;
        final north = math.asin(ny.clamp(-1.0, 1.0));
        final land =
            math.sin(east * 2 + 0.4) * math.cos(north * 3) +
                0.6 * math.sin(east * 5 + north * 4) +
                0.35 * math.cos(east * 3 - north * 6) >
            0.35;
        final light = math.max(0.12, nx * -0.5 + ny * -0.55 + nz * 0.68);
        final shade = math.min(1.0, light * 1.25);
        final base = land ? const UvRgb(0xf3, 0xea, 0xd2) : _cobalt;
        canvas.setPixel(
          cx + px,
          cy + py,
          UvRgb(
            (base.r * shade).round(),
            (base.g * shade).round(),
            (base.b * shade).round(),
          ),
        );
      }
    }
    final orbit = _seconds * 2.2;
    if (math.cos(orbit) > 0) {
      canvas.drawCircle(
        cx + (math.sin(orbit) * (radius + 3)).round(),
        cy - 6 + (math.cos(orbit) * 3).round(),
        2,
        _yellow,
        filled: true,
      );
    }
  }

  void _paintPaint(PixelCanvas canvas, DesktopPane pane) {
    final left = pane.x + 6;
    final top = pane.y * 2 + desktopTitleRows * 2 + 2;
    final across = pane.width - 8;
    final down = pane.height * 2 - desktopTitleRows * 2 - 4;
    if (across <= 4 || down <= 4) return;
    const swatches = <UvRgb>[_cobalt, _yellow, _ink, UvRgb(0xe2, 0x53, 0x3b)];
    for (var i = 0; i < swatches.length; i++) {
      canvas.drawRect(pane.x + 1, top + i * 9, 4, 7, _ink, filled: true);
      canvas.drawRect(
        pane.x + 2,
        top + i * 9 + 1,
        2,
        5,
        swatches[i],
        filled: true,
      );
    }
    canvas.drawRect(
      left,
      top,
      across,
      down,
      const UvRgb(255, 255, 255),
      filled: true,
    );
    canvas.drawCircle(left + across - 10, top + 10, 5, _yellow, filled: true);
    (int, int) at(double t) => (
      (left +
              across / 2 +
              math.sin(t * 2.1) * (across / 2 - 6) * math.cos(t * 0.35))
          .round(),
      (top + down / 2 + math.sin(t * 3.3 + 0.6) * (down / 2 - 5)).round(),
    );
    final so = 0.6 + (_seconds % 9) * 0.62;
    var tip = at(0);
    for (var t = 0.0; t <= so; t += 0.012) {
      tip = at(t);
      canvas.drawCircle(tip.$1, tip.$2, 1, _cobalt, filled: true);
    }
    canvas.drawLine(tip.$1 + 1, tip.$2 - 1, tip.$1 + 6, tip.$2 - 6, _ink);
    canvas.drawLine(tip.$1 + 2, tip.$2 - 1, tip.$1 + 7, tip.$2 - 6, _ink);
  }

  void _paintChart(PixelCanvas canvas, DesktopPane pane) {
    final left = pane.x + 3;
    final top = pane.y * 2 + desktopTitleRows * 2 + 3;
    final across = pane.width - 6;
    final down = pane.height * 2 - desktopTitleRows * 2 - 7;
    if (across <= 4 || down <= 4) return;
    for (var row = 0; row <= 3; row++) {
      canvas.drawRect(
        left,
        top + (down * row ~/ 3),
        across,
        1,
        const UvRgb(0xe2, 0xdd, 0xd2),
        filled: true,
      );
    }
    final pace = _seconds * 3.2;
    final first = pace.floor();
    final slide = pace - first;
    const wide = 6;
    final count = (across / wide).ceil() + 1;
    for (var i = 0; i < count; i++) {
      final n = first + i;
      final value =
          0.5 +
          0.28 * math.sin(n * 0.7) +
          0.2 * math.sin(n * 1.9 + 1) +
          0.1 * math.sin(n * 3.1);
      final tall = math.max(2, (value * (down - 2)).round());
      final x = left + ((i - slide) * wide).round();
      final from = math.max(left, x);
      final to = math.min(left + across, x + wide - 2);
      if (to > from) {
        canvas.drawRect(
          from,
          top + down - tall,
          to - from,
          tall,
          i >= count - 2 ? _yellow : _cobalt,
          filled: true,
        );
      }
    }
    canvas.drawRect(left, top + down, across, 1, _ink, filled: true);
  }

  void _writeText(Canvas canvas, int x, int y, String text, UvRgb color) {
    if (x < 0 || y < 0) return;
    var column = x;
    final style = UvStyle(fg: color);
    for (final rune in text.runes) {
      if (column >= canvas.width()) break;
      canvas.setCell(
        column++,
        y,
        Cell(content: String.fromCharCode(rune), style: style),
      );
    }
  }
}

List<DesktopPane> _initialPanes() => <DesktopPane>[
  DesktopPane('chart', 7, 25, 43, 16),
  DesktopPane('paint', 4, 6, 48, 20),
  DesktopPane('clock', 26, 19, 31, 19),
  DesktopPane('globe', 50, 12, 34, 21),
];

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
