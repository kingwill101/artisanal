// Bouncing balls and a steerable player on a half-block stage (left),
// sine/cosine waves drawn as braille line series (right), and an fps
// meter with a frame-time sparkline in the footer.
import 'dart:math' as math;

import 'package:artisanal/tui.dart';
import 'package:ultraviolet/ultraviolet.dart' hide Key, MouseMode;

/// Runtime settings shared by terminal and browser sessions.
List<ProgramOption> programOptions() => [
  .fullScreen(),
  .mouseCellMotion(),
  .fps(60),
];

/// Bouncing balls, a steerable player, twin waves, and an fps meter.
///
/// Run with:
///
/// ```sh
/// dart run pkgs/artisanal/example/tui/motion_demo.dart
/// ```
///
/// Balls bounce around the left stage on frame ticks; arrow keys or
/// WASD move the white player square (a click on the stage teleports
/// it there); the right pane draws sine/cosine waves; the footer shows
/// measured fps as a meter plus a sparkline of recent frame times.
/// `q`/`ctrl+c` quit.
Future<void> main() async {
  await runProgram(MotionDemoModel(), options: programOptions());
}

/// Ball colors, in cycle order.
const List<UvRgb> motionBallColors = <UvRgb>[
  UvRgb(0xff, 0x5f, 0x5f),
  UvRgb(0xff, 0xaf, 0x00),
  UvRgb(0x5f, 0xd7, 0x5f),
  UvRgb(0x5f, 0xaf, 0xff),
  UvRgb(0xaf, 0x87, 0xff),
  UvRgb(0xff, 0x87, 0xd7),
];

/// One bouncing ball: position as a fraction of the stage, velocity in
/// pixels (half-block pixels) per second.
final class MotionBall {
  /// Creates a ball.
  MotionBall(this.x, this.y, this.vx, this.vy);

  /// Horizontal fraction of stage width.
  double x;

  /// Vertical fraction of stage height.
  double y;

  /// Horizontal speed, pixels per second.
  double vx;

  /// Vertical speed, pixels per second.
  double vy;
}

/// TEA model for the motion stage.
final class MotionDemoModel implements Model, FrameTickModel {
  /// Creates the demo with three balls.
  MotionDemoModel()
    : balls = <MotionBall>[
        MotionBall(0.2, 0.3, 31, 23),
        MotionBall(0.7, 0.6, -27, 37),
        MotionBall(0.5, 0.1, 19, -29),
      ];

  /// Bouncing balls.
  final List<MotionBall> balls;

  /// Player position in stage pixels (1px per column, 2px per row).
  double playerX = 10;
  double playerY = 10;

  int _width = 80;
  int _height = 24;
  Duration _elapsed = Duration.zero;
  Duration _secondWindow = Duration.zero;
  int _framesThisSecond = 0;
  int _measuredFps = 0;
  final List<double> _deltas = <double>[];

  Canvas? _canvas;

  /// Measured frames per second over the last completed second.
  int get measuredFps => _measuredFps;

  /// Recent frame times in milliseconds, oldest first.
  List<double> get deltas => List<double>.unmodifiable(_deltas);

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
      case FrameTickMsg(:final delta):
        _advance(delta);
      case MouseMsg(action: MouseAction.press, :final x, :final y)
          when x < _leftWidth:
        // A click on the left moves the player there (stage starts at
        // row 0; a cell row is two pixels tall).
        playerX = (x - 1).clamp(0.0, _stagePixelWidth - 3).toDouble();
        playerY = (y * 2 - 1).clamp(0.0, _stagePixelHeight - 3).toDouble();
      case KeyMsg(key: final key) when !key.isRelease:
        if (_isCtrlC(key) || _isPlainRune(key, 0x71)) return (this, Cmd.quit());
        _movePlayer(key);
      case _:
        break;
    }
    return (this, null);
  }

  int get _leftWidth => (_width - 1) ~/ 2;
  int get _stagePixelWidth => math.max(1, _leftWidth);
  int get _stagePixelHeight => math.max(1, (_height - 2) * 2);

  void _advance(Duration delta) {
    _elapsed += delta;
    _secondWindow += delta;
    _framesThisSecond++;
    if (_secondWindow >= const Duration(seconds: 1)) {
      _measuredFps = math.min(60, _framesThisSecond);
      _framesThisSecond = 0;
      _secondWindow = Duration.zero;
    }
    _deltas.add(delta.inMicroseconds / 1000);
    if (_deltas.length > _width) _deltas.removeAt(0);

    final seconds = delta.inMicroseconds / Duration.microsecondsPerSecond;
    final w = _stagePixelWidth;
    final h = _stagePixelHeight;
    for (final ball in balls) {
      var x = ball.x * w + ball.vx * seconds;
      var y = ball.y * h + ball.vy * seconds;
      if (x < 2 || x > w - 2) {
        ball.vx = -ball.vx;
        x = x.clamp(2.0, math.max(2.0, w - 2.0)).toDouble();
      }
      if (y < 2 || y > h - 2) {
        ball.vy = -ball.vy;
        y = y.clamp(2.0, math.max(2.0, h - 2.0)).toDouble();
      }
      ball.x = w > 0 ? x / w : 0;
      ball.y = h > 0 ? y / h : 0;
    }
  }

  void _movePlayer(Key key) {
    // Key presses move the player directly; terminal auto-repeat
    // repeats them while a key is held.
    const step = 2.0;
    var dx = 0.0;
    var dy = 0.0;
    if (key.type == KeyType.right || _isPlainRune(key, 0x64)) dx = step;
    if (key.type == KeyType.left || _isPlainRune(key, 0x61)) dx = -step;
    if (key.type == KeyType.down || _isPlainRune(key, 0x73)) dy = step;
    if (key.type == KeyType.up || _isPlainRune(key, 0x77)) dy = -step;
    playerX = (playerX + dx).clamp(0.0, math.max(0.0, _stagePixelWidth - 3));
    playerY = (playerY + dy).clamp(0.0, math.max(0.0, _stagePixelHeight - 3));
  }

  @override
  Object view() => FrameView(
    content:
        '${_measuredFps == 0 ? '–' : _measuredFps} fps · arrows/WASD move · click teleports · q quits',
    windowTitle: 'Artisanal motion demo',
    paint: _paint,
  );

  void _paint(Frame frame) {
    final area = frame.area;
    final w = area.width;
    final h = area.height;
    if (w <= 0 || h <= 2) return;
    final stageRows = h - 2;
    final leftCols = (w - 1) ~/ 2;
    final rightCols = w - 1 - leftCols;
    final rightX = leftCols + 1;

    final canvas = _canvas ??= Canvas(w, h);
    if (canvas.width() != w || canvas.height() != h) canvas.resize(w, h);
    canvas.clear();

    // Left: balls and player on a half-block canvas.
    final stage = PixelCanvas(leftCols, stageRows * 2);
    for (var i = 0; i < balls.length; i++) {
      final ball = balls[i];
      stage.drawCircle(
        (ball.x * leftCols).round(),
        (ball.y * stageRows * 2).round(),
        3,
        motionBallColors[i % motionBallColors.length],
        filled: true,
      );
    }
    stage.drawRect(
      playerX.round(),
      playerY.round(),
      3,
      3,
      const UvRgb(255, 255, 255),
      filled: true,
    );
    stage.draw(canvas, rect(0, 0, leftCols, stageRows));

    // Right: sine/cosine as braille line series.
    final chart = PixelCanvas(
      rightCols * 2,
      stageRows * 4,
      mode: PixelCanvasMode.braille,
    );
    final t = _elapsed.inMicroseconds / Duration.microsecondsPerSecond;
    void wave(double Function(int x) value, UvRgb color) {
      var previousX = 0;
      var previousY = _chartY(value(0), stageRows);
      for (var x = 1; x < chart.width; x++) {
        final y = _chartY(value(x), stageRows);
        chart.drawLine(previousX, previousY, x, y, color);
        previousX = x;
        previousY = y;
      }
    }

    wave((x) => math.sin(x / 18 + t * 2.5), const UvRgb(0x5f, 0xaf, 0xff));
    wave(
      (x) => math.cos(x / 26 - t * 1.8) * 0.6,
      const UvRgb(0xff, 0x87, 0xd7),
    );
    chart.draw(canvas, rect(rightX, 0, rightCols, stageRows));

    // Footer: fps label + meter, then a frame-time sparkline.
    final label = _measuredFps == 0 ? '– fps' : '$_measuredFps fps';
    _writeText(
      canvas,
      0,
      stageRows,
      label,
      const UvStyle(fg: UvRgb(140, 156, 176)),
    );
    final meterWidth = w - label.length - 1;
    if (meterWidth > 0) {
      drawMeter(
        canvas,
        rect(label.length + 1, stageRows, meterWidth, 1),
        (_measuredFps / 60).clamp(0.0, 1.0),
        fillStyle: const UvStyle(fg: UvRgb(95, 175, 255)),
        trackStyle: const UvStyle(fg: UvRgb(66, 82, 104)),
      );
    }
    if (stageRows + 1 < h) {
      drawSparklineRow(
        canvas,
        rect(0, stageRows + 1, w, 1),
        _deltas,
        style: const UvStyle(fg: UvRgb(140, 156, 176)),
        max: 50,
      );
    }

    frame.write(canvas.render(trimTrailing: false), target: area, wrap: false);
  }

  int _chartY(double value, int rows) {
    final clamped = value.clamp(-1.0, 1.0);
    final mid = (rows * 4 - 1) / 2;
    return (mid - clamped * mid).round();
  }

  void _writeText(Canvas canvas, int x, int y, String text, UvStyle style) {
    var column = x;
    for (final rune in text.runes) {
      canvas.setCell(
        column++,
        y,
        Cell(content: String.fromCharCode(rune), style: style),
      );
    }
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
