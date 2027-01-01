import 'dart:math' as math;
import 'dart:typed_data';

import 'package:artisanal/tui.dart';
import 'package:ultraviolet/ultraviolet.dart' hide Key;

/// A rotating radar sweep display with phosphor trail and fading blips.
///
/// Run with:
///
/// ```sh
/// dart run example/tui/radar_demo.dart
/// ```
///
/// Space pauses the sweep and fade, `l` toggles target labels, and `q`, `esc`,
/// or `ctrl+c` quit.
///
/// The demo follows the ember-lite/logs split: [RadarModel] is the headless
/// model and painter (it never reads a wall clock, timer, or terminal), while
/// [RadarDemoModel] is the thin TEA shell that forwards frame ticks and keys
/// and paints through a [FrameView]. Sweep angle, trail decay, target brightness,
/// and target hit tests all advance from injected [Duration] deltas.
///
/// ## Math and aspect
///
/// Targets are seeded polar coordinates: bearing in `[0, 2π)` where zero is up
/// (north) and increases clockwise, and range as a fraction of the display
/// radius. Each [RadarModel.advance] decays the phosphor trail and blip
/// brightness, moves the sweep by `2π / sweepPeriod`, marks every trail bucket
/// crossed during the tick, and resets blips whose bearing lies on the swept
/// arc. Rendering uses a 2×4 braille [PixelCanvas]; with the terminal's ~2:1
/// cell aspect (`cellHeight ≈ 2 * cellWidth`) braille dots are square
/// (`cellWidth / 2` by `cellHeight / 4`), so circles and bearings are
/// aspect-correct without an extra horizontal stretch.
Future<void> main() async {
  await runProgram(RadarDemoModel(), options: [.fullScreen()]);
}

/// TEA wrapper around the headless [RadarModel].
///
/// Frame ticks advance the sweep and phosphor fade, keys drive
/// [RadarModel.handleKey], and the view paints through [RadarModel.paint] into
/// a reused [Canvas] before writing the rendered cells to the frame.
final class RadarDemoModel implements Model, FrameTickModel {
  /// Creates the demo, optionally wrapping an existing [radar] model.
  RadarDemoModel({RadarModel? radar}) : radar = radar ?? RadarModel();

  /// Headless radar model and state.
  final RadarModel radar;

  Canvas? _buffer;

  @override
  bool get wantsFrameTicks => !radar.paused;

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    switch (msg) {
      case FrameTickMsg(:final delta):
        radar.advance(delta);
      case final KeyMsg keyMsg:
        if (radar.handleKey(keyMsg)) return (this, Cmd.quit());
      case _:
        break;
    }
    return (this, null);
  }

  @override
  Object view() => FrameView(
    content: radar.fallbackText(),
    windowTitle: 'Artisanal radar demo',
    paint: _paint,
  );

  void _paint(Frame frame) {
    final area = frame.area;
    if (area.width <= 0 || area.height <= 0) return;
    final canvas = _buffer ??= Canvas(area.width, area.height);
    if (canvas.width() != area.width || canvas.height() != area.height) {
      canvas.resize(area.width, area.height);
    }
    canvas.clear();
    radar.paint(canvas);
    frame.write(canvas.render(trimTrailing: false), target: area, wrap: false);
  }
}

/// One tracked target on the radar scope.
///
/// [bearing] is in radians `[0, 2π)` with zero up/north and increases
/// clockwise; [range] is a fraction of the scope radius. [brightness] is the
/// current phosphor glow in `[0, 1]`, set to `1` when the sweep passes the
/// bearing and decayed by [RadarModel.advance].
final class RadarTarget {
  /// Creates a target at ([bearing], [range]).
  RadarTarget({
    required this.bearing,
    required this.range,
    required this.label,
  });

  /// Bearing in radians, zero up and increasing clockwise.
  final double bearing;

  /// Normalized range in `0..1` of the scope radius.
  final double range;

  /// Short label shown when labels are enabled.
  final String label;

  /// Current blip brightness in `[0, 1]`.
  double brightness = 0;
}

/// The headless-constructible radar sweep model and painter.
///
/// The sweep angle, phosphor trail buckets, target positions, and blip
/// brightness are all deterministic functions of the seed and injected
/// [Duration] ticks. No wall clock, timer, or terminal is touched here.
final class RadarModel {
  /// Creates the radar model.
  ///
  /// [seed] deterministically places [targetCount] targets. [sweepPeriod] is
  /// the duration of one full sweep revolution, [blipFade] is the time for a
  /// full-brightness blip to fade to zero, and [phosphorTau] is the exponential
  /// time constant for the sweep trail. [trailBuckets] is the angular
  /// resolution of the trail (360 buckets = 1° per bucket by default).
  RadarModel({
    int seed = defaultSeed,
    int targetCount = defaultTargetCount,
    this.sweepPeriod = const Duration(seconds: 4),
    this.blipFade = const Duration(seconds: 2),
    this.phosphorTau = const Duration(milliseconds: 320),
    this.trailBuckets = 360,
    this.paused = false,
    this.showLabels = false,
    double initialSweepAngle = 0,
  }) : assert(targetCount >= 0),
       assert(sweepPeriod > Duration.zero),
       assert(blipFade > Duration.zero),
       assert(phosphorTau > Duration.zero),
       assert(trailBuckets > 0),
       _sweepAngle = _normalizeAngle(initialSweepAngle) {
    _trail = Float64List(trailBuckets);
    _buildTargets(seed, targetCount);
  }

  /// Default seed for deterministic target placement.
  static const int defaultSeed = 20260117;

  /// Default number of seeded targets.
  static const int defaultTargetCount = 7;

  /// Duration of one full sweep revolution.
  final Duration sweepPeriod;

  /// Time for a full-brightness blip to decay to zero.
  final Duration blipFade;

  /// Exponential time constant for the sweep phosphor trail.
  final Duration phosphorTau;

  /// Number of angular buckets in the phosphor trail.
  final int trailBuckets;

  /// Deterministic target set seeded at construction.
  final List<RadarTarget> targets = <RadarTarget>[];

  late final Float64List _trail;
  double _sweepAngle;

  /// Whether the sweep and fade are paused.
  bool paused;

  /// Whether target labels are drawn.
  bool showLabels;

  _RadarSurface? _surface;

  /// Current sweep angle in radians, normalized to `[0, 2π)`.
  double get sweepAngle => _sweepAngle;

  /// Sweep angular velocity in radians per second.
  double get sweepRadiansPerSecond =>
      2 * math.pi / (sweepPeriod.inMicroseconds / 1000000.0);

  /// Timeline progress helper for tests and HUDs.
  int get totalTargets => targets.length;

  /// Trail intensity at [angle], normalized to `[0, 1]`.
  double trailIntensityAt(double angle) {
    final value = _trail[_bucketForAngle(angle)];
    if (value <= 0) return 0;
    if (value >= 1) return 1;
    return value;
  }

  /// Raw trail bucket [index] clamped to `[0, 1]`.
  double trailBucket(int index) {
    final value = _trail[index];
    if (value <= 0) return 0;
    if (value >= 1) return 1;
    return value;
  }

  /// Advances the sweep, trail decay, and blip fade by [elapsed].
  ///
  /// Paused models ignore the tick. Trail buckets decay exponentially with
  /// [phosphorTau], blip brightness decays linearly over [blipFade], buckets
  /// crossed by the sweep are set to `1`, and every target whose bearing lies
  /// on the swept arc is re-brightened to `1`.
  void advance(Duration elapsed) {
    if (elapsed <= Duration.zero || paused) return;
    final seconds = elapsed.inMicroseconds / 1000000.0;
    final trailDecay = math.exp(
      -seconds / (phosphorTau.inMicroseconds / 1000000.0),
    );
    for (var i = 0; i < _trail.length; i++) {
      final next = _trail[i] * trailDecay;
      _trail[i] = next < 0.0001 ? 0 : next;
    }
    final blipDecay = seconds / (blipFade.inMicroseconds / 1000000.0);
    for (final target in targets) {
      final next = target.brightness - blipDecay;
      target.brightness = next < 0 ? 0 : next;
    }

    const turn = 2 * math.pi;
    final from = _sweepAngle;
    final deltaAngle = sweepRadiansPerSecond * seconds;
    final to = _normalizeAngle(from + deltaAngle);
    if (deltaAngle >= turn) {
      _trail.fillRange(0, _trail.length, 1.0);
      for (final target in targets) {
        target.brightness = 1;
      }
    } else if (deltaAngle > 0) {
      final bucketAngle = turn / trailBuckets;
      final steps = math.max(1, (deltaAngle / bucketAngle).ceil());
      for (var step = 0; step <= steps; step++) {
        final angle = from + deltaAngle * (step / steps);
        _trail[_bucketForAngle(angle)] = 1.0;
      }
      for (final target in targets) {
        if (_sweepCrossedBearing(from, to, deltaAngle, target.bearing)) {
          target.brightness = 1;
        }
      }
    }
    _sweepAngle = to;
  }

  /// Toggles pause for the sweep and phosphor fade.
  void togglePause() {
    paused = !paused;
  }

  /// Toggles target labels.
  void toggleLabels() {
    showLabels = !showLabels;
  }

  /// Handles one key event and returns `true` when the app should quit.
  bool handleKey(KeyMsg msg) {
    final key = msg.key;
    if (key.isRelease) return false;
    if (_isCtrlC(key)) return true;
    if (key.type == KeyType.escape) return true;
    if (_isPlainRune(key, 0x71)) return true; // q
    if (_isSpaceKey(key)) {
      togglePause();
      return false;
    }
    if (_isPlainRune(key, 0x6c)) {
      toggleLabels();
      return false;
    }
    return false;
  }

  /// Plain-text fallback for non-frame renderers.
  String fallbackText() =>
      'RADAR sweep ${_sweepDegrees().toString().padLeft(3, '0')}deg '
      '${paused ? 'PAUSED' : 'LIVE'} labels ${showLabels ? 'on' : 'off'}\n'
      'space pause, l labels, q quit';

  /// Paints the scope rings, ticks, sweep trail, blips, and HUD into [screen].
  void paint(Screen screen) {
    final bounds = screen.bounds();
    if (bounds.isEmpty) return;
    final hudRows = bounds.height >= 6 ? 2 : 0;
    final viewHeight = bounds.height - hudRows;
    if (viewHeight <= 0) return;
    final view = rect(
      bounds.minX,
      bounds.minY + (hudRows > 0 ? 1 : 0),
      bounds.width,
      viewHeight,
    );
    final surface = _surfaceFor(view.width, view.height);
    final canvas = surface.canvas;
    canvas.clear();

    final dotWidth = canvas.width;
    final dotHeight = canvas.height;
    final centerX = (dotWidth - 1) / 2.0;
    final centerY = (dotHeight - 1) / 2.0;
    final radius = math.max(1.0, math.min(dotWidth, dotHeight) * 0.45);
    _paintScope(canvas, centerX, centerY, radius);
    _paintTrail(canvas, centerX, centerY, radius);
    _paintBlips(canvas, centerX, centerY, radius);
    canvas.draw(screen, view);
    if (showLabels) _paintLabels(screen, view, centerX, centerY, radius);

    if (hudRows > 0) {
      _writeCenteredLine(
        screen,
        bounds,
        bounds.minY,
        _headerText(bounds.width),
        _headerStyle,
      );
      _writeCenteredLine(
        screen,
        bounds,
        bounds.maxY - 1,
        _footerText(bounds.width),
        _footerStyle,
      );
    }
  }

  _RadarSurface _surfaceFor(int cellWidth, int cellHeight) {
    final existing = _surface;
    if (existing != null &&
        existing.cellWidth == cellWidth &&
        existing.cellHeight == cellHeight) {
      return existing;
    }
    final surface = _RadarSurface(
      cellWidth: cellWidth,
      cellHeight: cellHeight,
      canvas: PixelCanvas(
        cellWidth * 2,
        cellHeight * 4,
        mode: PixelCanvasMode.braille,
      ),
    );
    _surface = surface;
    return surface;
  }

  void _paintScope(
    PixelCanvas canvas,
    double centerX,
    double centerY,
    double radius,
  ) {
    final cx = centerX.round();
    final cy = centerY.round();
    final outer = radius.round();
    if (outer <= 0) return;
    // Range rings at quarter-radius intervals.
    for (var ring = 1; ring <= 4; ring++) {
      final r = (outer * ring / 4).round();
      if (r > 0) canvas.drawCircle(cx, cy, r, _ringColor);
    }
    // Bearing ticks every 30°, longer on the four cardinal bearings.
    for (var i = 0; i < 12; i++) {
      final angle = i * math.pi / 6;
      final cardinal = i % 3 == 0;
      final inner = radius * (cardinal ? 0.86 : 0.93);
      final x0 = (centerX + math.sin(angle) * inner).round();
      final y0 = (centerY - math.cos(angle) * inner).round();
      final x1 = (centerX + math.sin(angle) * radius).round();
      final y1 = (centerY - math.cos(angle) * radius).round();
      canvas.drawLine(x0, y0, x1, y1, _tickColor);
    }
  }

  void _paintTrail(
    PixelCanvas canvas,
    double centerX,
    double centerY,
    double radius,
  ) {
    final bucketAngle = 2 * math.pi / trailBuckets;
    final cx = centerX.round();
    final cy = centerY.round();
    // Draw the oldest, dimmest trail rays first so the newest ray's colour
    // wins per braille cell (PixelCanvas keeps one foreground colour per cell).
    for (var back = trailBuckets; back >= 1; back--) {
      final angle = _sweepAngle - back * bucketAngle;
      final intensity = trailIntensityAt(angle);
      if (intensity < 0.03) continue;
      final level = (intensity * (_trailPalette.length - 1)).round();
      final x1 = (centerX + math.sin(angle) * radius).round();
      final y1 = (centerY - math.cos(angle) * radius).round();
      canvas.drawLine(cx, cy, x1, y1, _trailPalette[level]);
    }
    // Bright leading edge.
    final x1 = (centerX + math.sin(_sweepAngle) * radius).round();
    final y1 = (centerY - math.cos(_sweepAngle) * radius).round();
    canvas.drawLine(cx, cy, x1, y1, _sweepLeadingColor);
  }

  void _paintBlips(
    PixelCanvas canvas,
    double centerX,
    double centerY,
    double radius,
  ) {
    for (final target in targets) {
      final bx = centerX + math.sin(target.bearing) * target.range * radius;
      final by = centerY - math.cos(target.bearing) * target.range * radius;
      final px = bx.round();
      final py = by.round();
      if (target.brightness <= 0.02) {
        canvas.setPixel(px, py, _blipIdleColor);
        continue;
      }
      final level = (target.brightness * (_blipPalette.length - 1)).round();
      final color = _blipPalette[level];
      canvas.setPixel(px, py, color);
      canvas.setPixel(px - 1, py, color);
      canvas.setPixel(px + 1, py, color);
      canvas.setPixel(px, py - 1, color);
      canvas.setPixel(px, py + 1, color);
    }
  }

  void _paintLabels(
    Screen screen,
    Rectangle view,
    double centerX,
    double centerY,
    double radius,
  ) {
    for (final target in targets) {
      final bx = centerX + math.sin(target.bearing) * target.range * radius;
      final by = centerY - math.cos(target.bearing) * target.range * radius;
      final cellX = view.minX + (bx / 2).floor() + 1;
      final cellY = view.minY + (by / 4).floor();
      _writeTextClipped(screen, view, cellX, cellY, target.label, _labelStyle);
    }
  }

  String _headerText(int width) {
    final sweep = _sweepDegrees().toString().padLeft(3, '0');
    final mode = paused ? 'PAUSED' : 'LIVE';
    final labels = showLabels ? 'on' : 'off';
    if (width >= 54) {
      return 'RADAR  sweep ${sweep}deg  $mode  labels $labels  '
          'targets ${targets.length}';
    }
    if (width >= 28) {
      return 'RADAR ${sweep}deg $mode labels $labels';
    }
    return 'RADAR ${sweep}deg';
  }

  String _footerText(int width) {
    if (width >= 34) return 'space pause  l labels  q quit';
    return 'space  q quit';
  }

  int _sweepDegrees() => (_sweepAngle * 180 / math.pi).round() % 360;

  int _bucketForAngle(double angle) {
    final normalized = _normalizeAngle(angle);
    return ((normalized / (2 * math.pi) * trailBuckets).floor()) % trailBuckets;
  }

  bool _sweepCrossedBearing(
    double from,
    double to,
    double deltaAngle,
    double bearing,
  ) {
    const turn = 2 * math.pi;
    if (deltaAngle >= turn) return true;
    if (deltaAngle <= 0) return false;
    final b = _normalizeAngle(bearing);
    // Half-open swept arc: the leading endpoint is picked up on the next tick
    // when it becomes the start of that tick's arc.
    if (to >= from) {
      return b >= from && b < to;
    }
    return b >= from || b < to;
  }

  void _buildTargets(int seed, int count) {
    final random = math.Random(seed);
    for (var i = 0; i < count; i++) {
      targets.add(
        RadarTarget(
          bearing: random.nextDouble() * 2 * math.pi,
          range: 0.22 + random.nextDouble() * 0.68,
          label: 'T${i + 1}',
        ),
      );
    }
  }
}

final class _RadarSurface {
  _RadarSurface({
    required this.cellWidth,
    required this.cellHeight,
    required this.canvas,
  });

  final int cellWidth;
  final int cellHeight;
  final PixelCanvas canvas;
}

const UvStyle _headerStyle = UvStyle(
  fg: UvRgb(110, 245, 165),
  attrs: Attr.bold,
);
const UvStyle _footerStyle = UvStyle(fg: UvRgb(130, 168, 145));
const UvStyle _labelStyle = UvStyle(fg: UvRgb(150, 255, 185));
const UvRgb _ringColor = UvRgb(28, 108, 62);
const UvRgb _tickColor = UvRgb(64, 176, 104);
const UvRgb _sweepLeadingColor = UvRgb(214, 255, 222);
const UvRgb _blipIdleColor = UvRgb(38, 86, 50);

const int _trailSteps = 12;
final List<UvRgb> _trailPalette = _buildTrailPalette();

List<UvRgb> _buildTrailPalette() {
  const low = UvRgb(8, 44, 24);
  const high = UvRgb(92, 232, 138);
  final out = <UvRgb>[];
  for (var i = 0; i < _trailSteps; i++) {
    final t = i / (_trailSteps - 1);
    out.add(
      UvRgb(
        _mix(low.r, high.r, t),
        _mix(low.g, high.g, t),
        _mix(low.b, high.b, t),
      ),
    );
  }
  return List<UvRgb>.unmodifiable(out);
}

final List<UvRgb> _blipPalette = _buildBlipPalette();

List<UvRgb> _buildBlipPalette() {
  const low = UvRgb(86, 200, 120);
  const high = UvRgb(255, 244, 148);
  final out = <UvRgb>[];
  for (var i = 0; i < _trailSteps; i++) {
    final t = i / (_trailSteps - 1);
    out.add(
      UvRgb(
        _mix(low.r, high.r, t),
        _mix(low.g, high.g, t),
        _mix(low.b, high.b, t),
      ),
    );
  }
  return List<UvRgb>.unmodifiable(out);
}

int _mix(int a, int b, double t) =>
    (a + (b - a) * t).round().clamp(0, 255).toInt();

double _normalizeAngle(double angle) {
  const turn = 2 * math.pi;
  var normalized = angle % turn;
  if (normalized < 0) normalized += turn;
  return normalized;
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

bool _isSpaceKey(Key key) =>
    !key.ctrl &&
    !key.alt &&
    !key.meta &&
    !key.hyper &&
    !key.superKey &&
    (key.type == KeyType.space ||
        (key.type == KeyType.runes &&
            key.runes.length == 1 &&
            key.runes.first == 0x20));

void _writeCenteredLine(
  Screen screen,
  Rectangle area,
  int y,
  String text,
  UvStyle style,
) {
  if (y < area.minY || y >= area.maxY) return;
  final runes = text.runes.toList(growable: false);
  final visible = math.min(runes.length, area.width);
  if (visible <= 0) return;
  var column = area.minX + (area.width - visible) ~/ 2;
  for (var i = 0; i < visible; i++) {
    screen.setCell(
      column++,
      y,
      Cell(content: String.fromCharCode(runes[i]), style: style),
    );
  }
}

void _writeTextClipped(
  Screen screen,
  Rectangle clip,
  int x,
  int y,
  String text,
  UvStyle style,
) {
  if (y < clip.minY || y >= clip.maxY) return;
  var column = x;
  for (final rune in text.runes) {
    if (column < clip.minX) {
      column++;
      continue;
    }
    if (column >= clip.maxX) break;
    screen.setCell(
      column++,
      y,
      Cell(content: String.fromCharCode(rune), style: style),
    );
  }
}
