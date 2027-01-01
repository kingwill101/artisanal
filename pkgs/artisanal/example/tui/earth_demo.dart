import 'dart:math' as math;
import 'dart:typed_data';

import 'package:artisanal/tui.dart';
import 'package:ultraviolet/ultraviolet.dart' hide Key;

/// A rotating terminal globe built from a deterministic sphere point set.
///
/// Run with:
///
/// ```sh
/// dart run example/tui/earth_demo.dart
/// ```
///
/// Arrow keys rotate the globe manually and pause auto-rotation, space toggles
/// the auto-rotation pause, `+`/`=` and `-` zoom, `g` toggles the latitude and
/// longitude graticule, and `q`, `esc`, or `ctrl+c` quit.
///
/// The demo follows the ember-lite/logs split: [EarthModel] is the headless
/// simulation and painter (no terminal, timer, or wall clock), while
/// [EarthDemoModel] is the thin TEA shell that forwards frame ticks and keys
/// and paints the model through a [FrameView].
///
/// ## Math and aspect
///
/// Points live on the unit sphere sampled in latitude/longitude. Land is a
/// deterministic, seeded value-noise threshold over `(lat, lon)` with longitude
/// wrapping and pole clamping, so startup needs no external assets and a given
/// seed always produces the same map. Each frame rotates the point set around
/// the vertical axis (`yaw`) and then the horizontal axis (`pitch`), culls the
/// back hemisphere (`depth <= 0`), projects orthographically onto normalized
/// `[-1, 1]` coordinates, and keeps the nearest point per screen dot in a
/// z-buffer. Illumination is `max(0, normal · light)` against a fixed light
/// direction, mapped onto night/twilight/day palettes for terminator shading.
///
/// Terminal cells are roughly twice as tall as they are wide (~1:2 character
/// aspect). A 2×4 braille cell divides that into dots of width `cellWidth / 2`
/// and height `cellHeight / 4`, which are square when `cellHeight ≈ 2 *
/// cellWidth`; the braille grid is therefore aspect-correct without stretching
/// x. (A plain cell grid would need a 2:1 horizontal compensation: twice as
/// many columns as rows for a circle.)
Future<void> main() async {
  await runProgram(EarthDemoModel(), options: [.fullScreen()]);
}

/// TEA wrapper around the headless [EarthModel].
///
/// Frame ticks advance the rotation, keys drive [EarthModel.handleKey], and the
/// view paints through [EarthModel.paint] into a reused [Canvas] before
/// writing the rendered cells to the frame.
final class EarthDemoModel implements Model, FrameTickModel {
  /// Creates the demo, optionally wrapping an existing [earth] model.
  EarthDemoModel({EarthModel? earth}) : earth = earth ?? EarthModel();

  /// Headless globe model and state.
  final EarthModel earth;

  Canvas? _buffer;

  @override
  bool get wantsFrameTicks => !earth.paused;

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    switch (msg) {
      case FrameTickMsg(:final delta):
        earth.advance(delta);
      case final KeyMsg keyMsg:
        if (earth.handleKey(keyMsg)) return (this, Cmd.quit());
      case _:
        break;
    }
    return (this, null);
  }

  @override
  Object view() => FrameView(
    content: earth.fallbackText(),
    windowTitle: 'Artisanal earth demo',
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
    earth.paint(canvas);
    frame.write(canvas.render(trimTrailing: false), target: area, wrap: false);
  }
}

/// One point on the unit sphere in the globe's local coordinates.
///
/// `x` points right, `y` points up, and `z` points at the viewer at zero
/// rotation. [land] selects the land palette instead of the ocean palette.
final class GlobePoint {
  /// Creates a sphere point.
  const GlobePoint({
    required this.x,
    required this.y,
    required this.z,
    required this.land,
  });

  /// Local x coordinate on the unit sphere.
  final double x;

  /// Local y coordinate on the unit sphere.
  final double y;

  /// Local z coordinate on the unit sphere.
  final double z;

  /// Whether this point passed the landmass noise threshold.
  final bool land;
}

/// Orthographic projection of a direction after the current rotation.
///
/// [x] and [y] are normalized screen coordinates in `[-1, 1]` with `y`
/// pointing up; [depth] is the rotated z (positive toward the viewer).
/// [illumination] is the diffuse light term in `[0, 1]`.
final class EarthProjection {
  /// Creates a projection value.
  const EarthProjection({
    required this.x,
    required this.y,
    required this.depth,
    required this.illumination,
  });

  /// Normalized horizontal position, right positive.
  final double x;

  /// Normalized vertical position, up positive.
  final double y;

  /// Rotated depth; positive means the point faces the viewer.
  final double depth;

  /// Diffuse terminator illumination in `[0, 1]`.
  final double illumination;

  /// Whether the point survives back-face culling.
  bool get visible => depth > _visibilityEpsilon;
}

/// The headless-constructible rotating globe model and painter.
///
/// All simulation state lives here so tests can project known points, drive
/// [advance] and [handleKey], and inspect [points] without a terminal. The
/// model never reads a clock or timer.
final class EarthModel {
  /// Creates the globe model.
  ///
  /// [seed] selects the deterministic landmass map. [yaw] and [pitch] are in
  /// radians; [pitch] is clamped to the tilt limit. Auto-rotation starts
  /// running unless [paused] is true.
  EarthModel({
    int seed = defaultSeed,
    double yaw = 0,
    double pitch = 0,
    double zoom = 1,
    this.paused = false,
    this.showGraticule = false,
  }) : _yaw = _wrapAngle(yaw),
       _pitch = pitch.clamp(-maxPitch, maxPitch).toDouble(),
       _zoom = zoom.clamp(minZoom, maxZoom).toDouble(),
       points = _buildPoints(seed) {
    for (final point in points) {
      if (point.land) landPointCount++;
    }
  }

  /// Default seed for the deterministic landmass noise.
  static const int defaultSeed = 1729;

  /// Seconds for one full automatic revolution.
  static const double rotationPeriodSeconds = 24;

  /// Automatic yaw rate in radians per second.
  static const double autoRotateRadiansPerSecond =
      (2 * math.pi) / rotationPeriodSeconds;

  /// Manual rotation step per arrow key press in radians (10°).
  static const double manualStepRadians = math.pi / 18;

  /// Minimum zoom factor.
  static const double minZoom = 0.6;

  /// Maximum zoom factor.
  static const double maxZoom = 1.5;

  /// Maximum pitch in radians (80°).
  static const double maxPitch = 80 * math.pi / 180;

  /// Normalized light direction pointing from the upper-left front.
  static const double lightX = -0.48;
  static const double lightY = 0.42;
  static const double lightZ = 0.769;

  /// Deterministic sphere point set, ordered ocean points then land points so
  /// cells shared by both keep the land palette on the final paint.
  final List<GlobePoint> points;

  /// Number of points that pass the land threshold.
  int landPointCount = 0;

  double _yaw;
  double _pitch;
  double _zoom;

  /// Whether auto-rotation is paused.
  bool paused;

  /// Whether the latitude/longitude graticule is drawn.
  bool showGraticule;

  _EarthSurface? _surface;

  /// Current yaw in radians, wrapped to `(-π, π]`.
  double get yaw => _yaw;

  /// Current pitch in radians, clamped to `±maxPitch`.
  double get pitch => _pitch;

  /// Current zoom factor.
  double get zoom => _zoom;

  /// Number of points in the deterministic sphere set.
  int get pointCount => points.length;

  /// Rotates a local unit-sphere direction by the current yaw and pitch.
  ///
  /// Returns normalized screen coordinates with `y` up plus the rotated depth.
  EarthProjection project(double x, double y, double z) {
    final yawSin = math.sin(_yaw);
    final yawCos = math.cos(_yaw);
    final x1 = x * yawCos + z * yawSin;
    final z1 = -x * yawSin + z * yawCos;
    final pitchSin = math.sin(_pitch);
    final pitchCos = math.cos(_pitch);
    final y2 = y * pitchCos - z1 * pitchSin;
    final z2 = y * pitchSin + z1 * pitchCos;
    final illumination = _illumination(x1, y2, z2);
    return EarthProjection(x: x1, y: y2, depth: z2, illumination: illumination);
  }

  /// Projects the point at ([latitudeDeg], [longitudeDeg]) on the sphere.
  ///
  /// `(0, 0)` is the center of the initial view; positive latitude is north
  /// and positive longitude is east.
  EarthProjection projectLatLon(double latitudeDeg, double longitudeDeg) {
    final lat = latitudeDeg * math.pi / 180;
    final lon = longitudeDeg * math.pi / 180;
    final cosLat = math.cos(lat);
    return project(
      cosLat * math.sin(lon),
      math.sin(lat),
      cosLat * math.cos(lon),
    );
  }

  /// Advances auto-rotation by [elapsed]; paused models ignore the tick.
  void advance(Duration elapsed) {
    if (elapsed <= Duration.zero || paused) return;
    final seconds = elapsed.inMicroseconds / 1000000.0;
    _yaw = _wrapAngle(_yaw + autoRotateRadiansPerSecond * seconds);
  }

  /// Manually rotates by ([deltaYaw], [deltaPitch]) and pauses auto-rotation.
  void rotateBy(double deltaYaw, double deltaPitch) {
    paused = true;
    _yaw = _wrapAngle(_yaw + deltaYaw);
    _pitch = (_pitch + deltaPitch).clamp(-maxPitch, maxPitch).toDouble();
  }

  /// Toggles auto-rotation pause.
  void togglePause() {
    paused = !paused;
  }

  /// Adjusts zoom by [delta], clamped to `[minZoom, maxZoom]`.
  void zoomBy(double delta) {
    _zoom = (_zoom + delta).clamp(minZoom, maxZoom).toDouble();
  }

  /// Toggles the latitude/longitude graticule.
  void toggleGraticule() {
    showGraticule = !showGraticule;
  }

  /// Handles one key event and returns `true` when the app should quit.
  ///
  /// Arrows rotate manually and pause auto-rotation; space toggles pause;
  /// `+`/`=`/`-` zoom; `g` toggles the graticule; `q`, `esc`, and `ctrl+c`
  /// quit.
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
    if (_isPlainRune(key, 0x67)) {
      toggleGraticule();
      return false;
    }
    if (_isPlainRune(key, 0x2b) || _isPlainRune(key, 0x3d)) {
      zoomBy(0.1);
      return false;
    }
    if (_isPlainRune(key, 0x2d)) {
      zoomBy(-0.1);
      return false;
    }
    switch (key.type) {
      case KeyType.left:
        rotateBy(-manualStepRadians, 0);
      case KeyType.right:
        rotateBy(manualStepRadians, 0);
      case KeyType.up:
        rotateBy(0, manualStepRadians);
      case KeyType.down:
        rotateBy(0, -manualStepRadians);
      default:
        break;
    }
    return false;
  }

  /// Plain-text fallback for non-frame renderers.
  String fallbackText() =>
      'EARTH yaw ${_formatYaw()} pitch ${_formatPitch()} zoom ${_formatZoom()}\n'
      'arrows rotate, space pause, +/- zoom, g graticule, q quit';

  /// Paints the globe and its HUD into [screen].
  ///
  /// The globe is centred in the area above the footer and uses a braille
  /// [PixelCanvas] cached for the current size. Surface points are combined
  /// with a float z-buffer so overlapping samples keep the nearest depth; the
  /// optional graticule is painted first so the surface keeps its own colours
  /// while the grid still adds dots in the gaps.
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
    surface.zBuffer.fillRange(0, surface.zBuffer.length, -2.0);

    final dotWidth = canvas.width;
    final dotHeight = canvas.height;
    final centerX = (dotWidth - 1) / 2.0;
    final centerY = (dotHeight - 1) / 2.0;
    final fitRadius = math.min(dotWidth, dotHeight) / 2.0 - 1.0;
    final radius = math.max(1.0, fitRadius * _zoom);

    if (showGraticule) _paintGraticule(canvas, centerX, centerY, radius);
    _paintGlobe(surface, centerX, centerY, radius);
    canvas.draw(screen, view);

    if (hudRows > 0) {
      _writeCenteredLine(
        screen,
        bounds,
        bounds.minY,
        _headerText(),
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

  _EarthSurface _surfaceFor(int cellWidth, int cellHeight) {
    final existing = _surface;
    if (existing != null &&
        existing.cellWidth == cellWidth &&
        existing.cellHeight == cellHeight) {
      return existing;
    }
    final pixelWidth = cellWidth * 2;
    final pixelHeight = cellHeight * 4;
    final surface = _EarthSurface(
      cellWidth: cellWidth,
      cellHeight: cellHeight,
      canvas: PixelCanvas(
        pixelWidth,
        pixelHeight,
        mode: PixelCanvasMode.braille,
      ),
      zBuffer: Float32List(pixelWidth * pixelHeight),
    );
    _surface = surface;
    return surface;
  }

  void _paintGlobe(
    _EarthSurface surface,
    double centerX,
    double centerY,
    double radius,
  ) {
    final canvas = surface.canvas;
    final zBuffer = surface.zBuffer;
    final dotWidth = canvas.width;
    final dotHeight = canvas.height;
    final yawSin = math.sin(_yaw);
    final yawCos = math.cos(_yaw);
    final pitchSin = math.sin(_pitch);
    final pitchCos = math.cos(_pitch);

    for (final point in points) {
      final x1 = point.x * yawCos + point.z * yawSin;
      final z1 = -point.x * yawSin + point.z * yawCos;
      final y2 = point.y * pitchCos - z1 * pitchSin;
      final z2 = point.y * pitchSin + z1 * pitchCos;
      if (z2 <= _visibilityEpsilon) continue;
      final px = (centerX + x1 * radius).round();
      final py = (centerY - y2 * radius).round();
      if (px < 0 || py < 0 || px >= dotWidth || py >= dotHeight) continue;
      final index = py * dotWidth + px;
      if (z2 <= zBuffer[index]) continue;
      zBuffer[index] = z2;
      final level = _shadeLevel(_illumination(x1, y2, z2));
      canvas.setPixel(
        px,
        py,
        point.land ? _landPalette[level] : _oceanPalette[level],
      );
    }
  }

  void _paintGraticule(
    PixelCanvas canvas,
    double centerX,
    double centerY,
    double radius,
  ) {
    final yawSin = math.sin(_yaw);
    final yawCos = math.cos(_yaw);
    final pitchSin = math.sin(_pitch);
    final pitchCos = math.cos(_pitch);

    void plot(double latDeg, double lonDeg) {
      final lat = latDeg * math.pi / 180;
      final lon = lonDeg * math.pi / 180;
      final cosLat = math.cos(lat);
      final x = cosLat * math.sin(lon);
      final y = math.sin(lat);
      final z = cosLat * math.cos(lon);
      final x1 = x * yawCos + z * yawSin;
      final z1 = -x * yawSin + z * yawCos;
      final y2 = y * pitchCos - z1 * pitchSin;
      final z2 = y * pitchSin + z1 * pitchCos;
      if (z2 <= _visibilityEpsilon) return;
      final px = (centerX + x1 * radius).round();
      final py = (centerY - y2 * radius).round();
      canvas.setPixel(px, py, _graticuleColor);
    }

    for (var latDeg = -60; latDeg <= 60; latDeg += 30) {
      for (var lonDeg = -180; lonDeg < 180; lonDeg += 2) {
        plot(latDeg.toDouble(), lonDeg.toDouble());
      }
    }
    for (var lonDeg = 0; lonDeg < 360; lonDeg += 30) {
      for (var latDeg = -90; latDeg <= 90; latDeg += 2) {
        plot(latDeg.toDouble(), lonDeg.toDouble());
      }
    }
  }

  String _headerText() {
    final yawDeg = (_yaw * 180 / math.pi).round();
    final pitchDeg = (_pitch * 180 / math.pi).round();
    return 'EARTH  yaw ${yawDeg.toString().padLeft(3)}  '
        'pitch ${pitchDeg.toString().padLeft(2)}  '
        'zoom ${(_zoom * 100).round()}%  '
        '${paused ? 'PAUSED' : 'AUTO'}'
        '${showGraticule ? '  GRID' : ''}';
  }

  String _footerText(int width) {
    if (width >= 58) {
      return 'arrows rotate  space pause  +/- zoom  g graticule  q quit';
    }
    if (width >= 38) {
      return 'arrows rotate  space pause  q quit';
    }
    return 'space  q quit';
  }

  String _formatYaw() => (_yaw * 180 / math.pi).round().toString();

  String _formatPitch() => (_pitch * 180 / math.pi).round().toString();

  String _formatZoom() => '${(_zoom * 100).round()}%';
}

final class _EarthSurface {
  _EarthSurface({
    required this.cellWidth,
    required this.cellHeight,
    required this.canvas,
    required this.zBuffer,
  });

  final int cellWidth;
  final int cellHeight;
  final PixelCanvas canvas;
  final Float32List zBuffer;
}

const double _visibilityEpsilon = 1e-12;
const int _paletteSteps = 24;

const UvStyle _headerStyle = UvStyle(
  fg: UvRgb(120, 220, 240),
  attrs: Attr.bold,
);
const UvStyle _footerStyle = UvStyle(fg: UvRgb(140, 156, 176));
const UvRgb _graticuleColor = UvRgb(64, 92, 128);

final List<UvRgb> _oceanPalette = _buildPalette(
  night: const UvRgb(8, 16, 34),
  twilight: const UvRgb(24, 58, 96),
  day: const UvRgb(44, 150, 214),
);

final List<UvRgb> _landPalette = _buildPalette(
  night: const UvRgb(14, 28, 24),
  twilight: const UvRgb(98, 82, 44),
  day: const UvRgb(112, 214, 128),
);

List<UvRgb> _buildPalette({
  required UvRgb night,
  required UvRgb twilight,
  required UvRgb day,
}) {
  final out = <UvRgb>[];
  for (var i = 0; i < _paletteSteps; i++) {
    final t = i / (_paletteSteps - 1);
    final UvRgb a;
    final UvRgb b;
    final double local;
    if (t < 0.22) {
      a = night;
      b = twilight;
      local = t / 0.22;
    } else {
      a = twilight;
      b = day;
      local = (t - 0.22) / 0.78;
    }
    out.add(
      UvRgb(
        _mix(a.r, b.r, local),
        _mix(a.g, b.g, local),
        _mix(a.b, b.b, local),
      ),
    );
  }
  return List<UvRgb>.unmodifiable(out);
}

int _mix(int a, int b, double t) =>
    (a + (b - a) * t).round().clamp(0, 255).toInt();

int _shadeLevel(double illumination) => (illumination * (_paletteSteps - 1))
    .round()
    .clamp(0, _paletteSteps - 1)
    .toInt();

double _illumination(double x, double y, double z) {
  final dot =
      x * EarthModel.lightX + y * EarthModel.lightY + z * EarthModel.lightZ;
  if (dot <= 0) return 0;
  return dot > 1 ? 1 : dot;
}

double _wrapAngle(double angle) {
  const turn = 2 * math.pi;
  var wrapped = angle % turn;
  if (wrapped <= -math.pi) wrapped += turn;
  if (wrapped > math.pi) wrapped -= turn;
  return wrapped;
}

List<GlobePoint> _buildPoints(int seed) {
  const latRows = 120;
  const lonCols = 240;
  final ocean = <GlobePoint>[];
  final land = <GlobePoint>[];
  for (var row = 0; row < latRows; row++) {
    final lat = -math.pi / 2 + (row + 0.5) * math.pi / latRows;
    final cosLat = math.cos(lat);
    final sinLat = math.sin(lat);
    for (var col = 0; col < lonCols; col++) {
      final lon = -math.pi + (col + 0.5) * 2 * math.pi / lonCols;
      final isLand = _landValue(lat, lon, seed) > 0.52;
      final point = GlobePoint(
        x: cosLat * math.sin(lon),
        y: sinLat,
        z: cosLat * math.cos(lon),
        land: isLand,
      );
      (isLand ? land : ocean).add(point);
    }
  }
  return List<GlobePoint>.unmodifiable([...ocean, ...land]);
}

double _landValue(double lat, double lon, int seed) {
  final u = (lon + math.pi) / (2 * math.pi);
  final v = (lat + math.pi / 2) / math.pi;
  final coarse = _valueNoise(u, v, 6, 4, seed);
  final medium = _valueNoise(u, v, 13, 7, seed + 17);
  final fine = _valueNoise(u, v, 27, 13, seed + 31);
  return 0.58 * coarse + 0.28 * medium + 0.14 * fine;
}

// Seeded value noise with longitude wrapping and pole clamping.
double _valueNoise(double u, double v, int freqU, int freqV, int seed) {
  final gx = u * freqU;
  final gy = v * freqV;
  final x0 = gx.floor();
  final y0 = gy.floor();
  final tx = gx - x0;
  final ty = gy - y0;
  final sx = tx * tx * (3 - 2 * tx);
  final sy = ty * ty * (3 - 2 * ty);
  final xa = x0 % freqU;
  final xb = (x0 + 1) % freqU;
  final ya = y0.clamp(0, freqV).toInt();
  final yb = (y0 + 1).clamp(0, freqV).toInt();
  final v00 = _hash(xa, ya, seed);
  final v10 = _hash(xb, ya, seed);
  final v01 = _hash(xa, yb, seed);
  final v11 = _hash(xb, yb, seed);
  final top = v00 + (v10 - v00) * sx;
  final bottom = v01 + (v11 - v01) * sx;
  return top + (bottom - top) * sy;
}

// Deterministic 24-bit lattice hash in [0, 1].
double _hash(int x, int y, int seed) {
  var h = (x * 0x1f123bb5 + y * 0x5f356495 + seed * 0x6c8e9cf5) & 0xFFFFFFFF;
  h ^= h >> 15;
  h = (h * 0x2c1b3c6d) & 0xFFFFFFFF;
  h ^= h >> 12;
  h = (h * 0x297a2d39) & 0xFFFFFFFF;
  h ^= h >> 15;
  return (h & 0xFFFFFF) / 0xFFFFFF;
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
