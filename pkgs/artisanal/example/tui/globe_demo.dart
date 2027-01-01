import 'dart:math' as math;
import 'dart:typed_data';

import 'package:artisanal/tui.dart';
import 'package:ultraviolet/ultraviolet.dart' hide Key;

/// A rotating braille globe with 10° land bands, nine cities, and request arcs.
///
/// Run with:
///
/// ```sh
/// dart run example/tui/globe_demo.dart
/// ```
///
/// Unlike [earth_demo], which renders a fine seeded value-noise sphere with
/// terminator lighting, this demo follows the upstream `globe.ts` catalogue:
/// a 2×4 braille [PixelCanvas] map quantized into 10° latitude/longitude land
/// bands, nine seeded cities with short labels, a ring of request arcs that
/// travel between them, and a route list with live progress meters beside the
/// globe. Arrow keys rotate manually and pause auto-rotation, space toggles
/// pause, `l` toggles city labels, and `q`, `esc`, or `ctrl+c` quit.
///
/// The demo follows the earth/radar split: [GlobeModel] is the headless
/// simulation and painter (no terminal, timer, or wall clock), while
/// [GlobeDemoModel] is the thin TEA shell that forwards frame ticks and keys
/// and paints the model through a [FrameView].
///
/// ## Math and aspect
///
/// Land is a deterministic, seeded value-noise threshold sampled at the
/// centres of an 18×36 grid of 10° bands, so every band is uniformly land or
/// ocean and a given seed always produces the same coarse map. Cities are
/// picked on land bands by seeded farthest-point sampling (so markers stay on
/// land and spread across the sphere), and nine routes form a ring between
/// them. Each route travels along a great-circle arc sampled by spherical
/// interpolation with a seeded phase; progress advances with simulated time.
///
/// Each frame rotates the sphere around the vertical axis (`yaw`) and then the
/// horizontal axis (`pitch`), culls the back hemisphere (`depth <= 0`),
/// projects orthographically onto normalized `[-1, 1]` coordinates, and keeps
/// the nearest sample per braille dot in a z-buffer. As with earth, terminal
/// cells are roughly twice as tall as wide, so a 2×4 braille cell's dots are
/// square and the globe is aspect-correct without stretching x.
///
/// ## Rendering
///
/// Surface samples, request arcs, and city markers share a cached braille
/// [PixelCanvas] sized to the current view; the sidebar lists the nine routes
/// with 8-cell progress meters. Measured headless paint at 80×40 cells:
/// ~1.1 ms/frame (sidebar shown).
Future<void> main() async {
  await runProgram(GlobeDemoModel(), options: [.fullScreen()]);
}

/// TEA wrapper around the headless [GlobeModel].
///
/// Frame ticks advance rotation and request progress, keys drive
/// [GlobeModel.handleKey], and the view paints through [GlobeModel.paint] into
/// a reused [Canvas] before writing the rendered cells to the frame.
final class GlobeDemoModel implements Model, FrameTickModel {
  /// Creates the demo, optionally wrapping an existing [globe] model.
  GlobeDemoModel({GlobeModel? globe}) : globe = globe ?? GlobeModel();

  /// Headless globe model and state.
  final GlobeModel globe;

  Canvas? _buffer;

  @override
  bool get wantsFrameTicks => !globe.paused;

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    switch (msg) {
      case FrameTickMsg(:final delta):
        globe.advance(delta);
      case final KeyMsg keyMsg:
        if (globe.handleKey(keyMsg)) return (this, Cmd.quit());
      case _:
        break;
    }
    return (this, null);
  }

  @override
  Object view() => FrameView(
    content: globe.fallbackText(),
    windowTitle: 'Artisanal globe demo',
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
    globe.paint(canvas);
    frame.write(canvas.render(trimTrailing: false), target: area, wrap: false);
  }
}

/// A unit-sphere vector in the globe's local coordinates.
///
/// `x` points right, `y` points up, and `z` points at the viewer at zero
/// rotation.
final class GlobeVector {
  /// Creates a unit-sphere vector.
  const GlobeVector({required this.x, required this.y, required this.z});

  /// Local x coordinate.
  final double x;

  /// Local y coordinate.
  final double y;

  /// Local z coordinate.
  final double z;
}

/// One sphere sample used by the surface painter.
///
/// [land] selects the land colour instead of the ocean colour. Samples are
/// stored ocean-first so cells shared by both keep the land colour on the
/// final paint.
final class GlobeSample {
  /// Creates a sphere sample.
  const GlobeSample({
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

  /// Whether the sample's 10° band is land.
  final bool land;
}

/// One city marker on the globe.
///
/// Coordinates are the centre of the city's 10° land band. [label] is a short
/// three-character code shown in the sidebar, map labels, and route list.
final class GlobeCity {
  /// Creates a city marker at ([latitudeDeg], [longitudeDeg]).
  const GlobeCity({
    required this.latitudeDeg,
    required this.longitudeDeg,
    required this.label,
  });

  /// Latitude in degrees, positive north.
  final double latitudeDeg;

  /// Longitude in degrees, positive east.
  final double longitudeDeg;

  /// Short city label.
  final String label;
}

/// One request route between two cities.
///
/// [phase] offsets the route's progress within the shared request period so
/// requests are staggered deterministically from the seed.
final class GlobeRoute {
  /// Creates a route from [from] to [to].
  const GlobeRoute({required this.from, required this.to, required this.phase});

  /// Origin city.
  final GlobeCity from;

  /// Destination city.
  final GlobeCity to;

  /// Progress phase offset in `[0, 1)`.
  final double phase;

  /// Short route label such as `SFO>NYC`.
  String get label => '${from.label}>${to.label}';
}

/// Orthographic projection of a direction after the current rotation.
///
/// [x] and [y] are normalized screen coordinates in `[-1, 1]` with `y`
/// pointing up; [depth] is the rotated z (positive toward the viewer).
final class GlobeProjection {
  /// Creates a projection value.
  const GlobeProjection({
    required this.x,
    required this.y,
    required this.depth,
  });

  /// Normalized horizontal position, right positive.
  final double x;

  /// Normalized vertical position, up positive.
  final double y;

  /// Rotated depth; positive means the point faces the viewer.
  final double depth;

  /// Whether the point survives back-face culling.
  bool get visible => depth > _visibilityEpsilon;
}

/// The headless-constructible rotating globe model and painter.
///
/// All simulation state lives here so tests can project known points, drive
/// [advance] and [handleKey], inspect cities/routes/land bands, and paint
/// without a terminal. The model never reads a clock or timer.
final class GlobeModel {
  /// Creates the globe model.
  ///
  /// [seed] selects the deterministic 10° land bands, cities, routes, and
  /// route phases. [yaw] and [pitch] are in radians; [pitch] is clamped to
  /// the tilt limit. Auto-rotation and request progress start running unless
  /// [paused] is true.
  GlobeModel({
    this.seed = defaultSeed,
    double yaw = 0,
    double pitch = 0,
    this.paused = false,
    this.showLabels = false,
  }) : _yaw = _wrapAngle(yaw),
       _pitch = pitch.clamp(-maxPitch, maxPitch).toDouble() {
    _landBands = _buildLandBands(seed);
    for (final land in _landBands) {
      if (land) landBandCount++;
    }
    cities = _buildCities(seed, _landBands);
    routes = _buildRoutes(seed, cities);
    samples = _buildSamples(_landBands);
    for (final sample in samples) {
      if (sample.land) landSampleCount++;
    }
  }

  /// Default seed for the deterministic land bands and city selection.
  static const int defaultSeed = 1729;

  /// Width of one land band in degrees of latitude and longitude.
  static const double bandDegrees = 10;

  /// Number of 10° latitude bands from pole to pole.
  static const int latBandCount = 18;

  /// Number of 10° longitude bands around the globe.
  static const int lonBandCount = 36;

  /// Number of seeded cities.
  static const int cityCount = 9;

  /// Number of seeded request routes.
  static const int routeCount = 9;

  /// Fixed city labels assigned to the seeded land bands in selection order.
  static const List<String> cityLabels = <String>[
    'SFO',
    'NYC',
    'LON',
    'FRA',
    'DXB',
    'SIN',
    'TYO',
    'SYD',
    'GRU',
  ];

  /// Seconds for one full automatic revolution.
  static const double rotationPeriodSeconds = 24;

  /// Automatic yaw rate in radians per second.
  static const double autoRotateRadiansPerSecond =
      (2 * math.pi) / rotationPeriodSeconds;

  /// Manual rotation step per arrow key press in radians (10°).
  static const double manualStepRadians = math.pi / 18;

  /// Maximum pitch in radians (80°).
  static const double maxPitch = 80 * math.pi / 180;

  /// Seconds for one full request arc travel cycle.
  static const double routePeriodSeconds = 8;

  /// Deterministic seed for land bands, cities, routes, and phases.
  final int seed;

  /// Number of 10° bands that passed the land threshold.
  int landBandCount = 0;

  /// Number of sphere samples that fall in land bands.
  int landSampleCount = 0;

  /// Seeded cities in selection order.
  late final List<GlobeCity> cities;

  /// Seeded request routes between cities.
  late final List<GlobeRoute> routes;

  /// Deterministic sphere sample set, ocean samples then land samples.
  late final List<GlobeSample> samples;

  late final List<bool> _landBands;
  double _yaw;
  double _pitch;
  int _simMicros = 0;

  /// Whether auto-rotation and request progress are paused.
  bool paused;

  /// Whether city labels are drawn beside markers on the globe.
  bool showLabels;

  _GlobeSurface? _surface;

  /// Current yaw in radians, wrapped to `(-π, π]`.
  double get yaw => _yaw;

  /// Current pitch in radians, clamped to `±maxPitch`.
  double get pitch => _pitch;

  /// Simulated time in seconds driving request progress.
  double get simTimeSeconds => _simMicros / 1000000.0;

  /// Number of sphere samples.
  int get sampleCount => samples.length;

  /// Whether the 10° band at ([latBand], [lonBand]) is land.
  ///
  /// Latitude bands are `0..latBandCount-1` from south to north; longitude
  /// bands wrap around `lonBandCount`.
  bool isLandBand(int latBand, int lonBand) {
    if (latBand < 0 || latBand >= latBandCount) return false;
    final wrappedLon = ((lonBand % lonBandCount) + lonBandCount) % lonBandCount;
    return _landBands[latBand * lonBandCount + wrappedLon];
  }

  /// Whether the point at ([latitudeDeg], [longitudeDeg]) is in a land band.
  bool landAtLatLon(double latitudeDeg, double longitudeDeg) {
    final lat = latitudeDeg.clamp(-90.0, 90.0).toDouble();
    final wrappedLon = ((longitudeDeg + 180) % 360 + 360) % 360 - 180;
    final latBand = ((lat + 90) / bandDegrees).floor().clamp(
      0,
      latBandCount - 1,
    );
    final lonBand = ((wrappedLon + 180) / bandDegrees).floor().clamp(
      0,
      lonBandCount - 1,
    );
    return isLandBand(latBand, lonBand);
  }

  /// Rotates a local unit-sphere direction by the current yaw and pitch.
  ///
  /// Returns normalized screen coordinates with `y` up plus the rotated depth.
  GlobeProjection project(double x, double y, double z) {
    final yawSin = math.sin(_yaw);
    final yawCos = math.cos(_yaw);
    final x1 = x * yawCos + z * yawSin;
    final z1 = -x * yawSin + z * yawCos;
    final pitchSin = math.sin(_pitch);
    final pitchCos = math.cos(_pitch);
    final y2 = y * pitchCos - z1 * pitchSin;
    final z2 = y * pitchSin + z1 * pitchCos;
    return GlobeProjection(x: x1, y: y2, depth: z2);
  }

  /// Projects the point at ([latitudeDeg], [longitudeDeg]) on the sphere.
  ///
  /// `(0, 0)` is the centre of the initial view; positive latitude is north
  /// and positive longitude is east.
  GlobeProjection projectLatLon(double latitudeDeg, double longitudeDeg) {
    final lat = latitudeDeg * math.pi / 180;
    final lon = longitudeDeg * math.pi / 180;
    final cosLat = math.cos(lat);
    return project(
      cosLat * math.sin(lon),
      math.sin(lat),
      cosLat * math.cos(lon),
    );
  }

  /// Returns the unit-sphere point at fraction [t] along [route]'s
  /// great-circle arc.
  ///
  /// `t = 0` is the origin city and `t = 1` is the destination city; values
  /// outside `[0, 1]` are clamped.
  GlobeVector arcPoint(GlobeRoute route, double t) {
    final a = _unitVector(route.from.latitudeDeg, route.from.longitudeDeg);
    final b = _unitVector(route.to.latitudeDeg, route.to.longitudeDeg);
    final clampedT = t.clamp(0.0, 1.0).toDouble();
    if (clampedT <= 0) return a;
    if (clampedT >= 1) return b;
    final dot = (a.x * b.x + a.y * b.y + a.z * b.z).clamp(-1.0, 1.0).toDouble();
    if (dot > 0.9995) {
      return _normalize(
        a.x + (b.x - a.x) * clampedT,
        a.y + (b.y - a.y) * clampedT,
        a.z + (b.z - a.z) * clampedT,
      );
    }
    // Tangent toward b from a. The tangent length is sin(omega), so rotating
    // a along it by t * omega gives an exact, numerically stable great-circle
    // interpolation even for near-antipodal city pairs.
    final tx = b.x - a.x * dot;
    final ty = b.y - a.y * dot;
    final tz = b.z - a.z * dot;
    final tangentLength = math.sqrt(tx * tx + ty * ty + tz * tz);
    final double dirX;
    final double dirY;
    final double dirZ;
    if (tangentLength > 1e-9) {
      dirX = tx / tangentLength;
      dirY = ty / tangentLength;
      dirZ = tz / tangentLength;
    } else {
      // Exactly antipodal: pick a deterministic great circle orthogonal to a.
      final crossX = -a.z;
      final crossY = 0.0;
      final crossZ = a.x;
      final crossLength = math.sqrt(
        crossX * crossX + crossY * crossY + crossZ * crossZ,
      );
      if (crossLength > 1e-9) {
        dirX = crossX / crossLength;
        dirY = crossY / crossLength;
        dirZ = crossZ / crossLength;
      } else {
        dirX = 0;
        dirY = 1;
        dirZ = 0;
      }
    }
    final omega = math.acos(dot);
    final cosOmega = math.cos(clampedT * omega);
    final sinOmega = math.sin(clampedT * omega);
    return _normalize(
      a.x * cosOmega + dirX * sinOmega,
      a.y * cosOmega + dirY * sinOmega,
      a.z * cosOmega + dirZ * sinOmega,
    );
  }

  /// Progress of route [index] in `[0, 1)` at the current simulated time.
  double routeProgress(int index) {
    final route = routes[index];
    final turns = simTimeSeconds / routePeriodSeconds + route.phase;
    return turns - turns.floorToDouble();
  }

  /// Advances auto-rotation and request progress by [elapsed].
  ///
  /// Paused models ignore the tick.
  void advance(Duration elapsed) {
    if (elapsed <= Duration.zero || paused) return;
    _simMicros += elapsed.inMicroseconds;
    final seconds = elapsed.inMicroseconds / 1000000.0;
    _yaw = _wrapAngle(_yaw + autoRotateRadiansPerSecond * seconds);
  }

  /// Manually rotates by ([deltaYaw], [deltaPitch]) and pauses auto-rotation.
  void rotateBy(double deltaYaw, double deltaPitch) {
    paused = true;
    _yaw = _wrapAngle(_yaw + deltaYaw);
    _pitch = (_pitch + deltaPitch).clamp(-maxPitch, maxPitch).toDouble();
  }

  /// Toggles auto-rotation and request progress pause.
  void togglePause() {
    paused = !paused;
  }

  /// Toggles city labels beside markers on the globe.
  void toggleLabels() {
    showLabels = !showLabels;
  }

  /// Handles one key event and returns `true` when the app should quit.
  ///
  /// Arrows rotate manually and pause auto-rotation; space toggles pause; `l`
  /// toggles city labels; `q`, `esc`, and `ctrl+c` quit.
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
      'GLOBE yaw ${_formatYaw()} pitch ${_formatPitch()} '
      'cities $cityCount routes $routeCount '
      '${paused ? 'PAUSED' : 'LIVE'} labels ${showLabels ? 'on' : 'off'}\n'
      'arrows rotate, space pause, l labels, q quit';

  /// Paints the globe, request arcs, city markers, sidebar, and HUD into
  /// [screen].
  ///
  /// The globe is centred in the body area and uses a braille [PixelCanvas]
  /// cached for the current size. Surface samples are combined with a float
  /// z-buffer, request arcs and markers are painted over the surface, and a
  /// 24-column sidebar with nine route meters appears when the screen is at
  /// least 64 columns wide and 10 body rows tall.
  void paint(Screen screen) {
    final bounds = screen.bounds();
    if (bounds.isEmpty) return;
    final hudRows = bounds.height >= 6 ? 2 : 0;
    final viewHeight = bounds.height - hudRows;
    if (viewHeight <= 0) return;
    final bodyTop = bounds.minY + (hudRows > 0 ? 1 : 0);
    const sidebarWidth = 24;
    const sidebarGap = 1;
    final hasSidebar = bounds.width >= 64 && viewHeight >= 10;
    final globeWidth = hasSidebar
        ? bounds.width - sidebarWidth - sidebarGap
        : bounds.width;
    final view = rect(bounds.minX, bodyTop, globeWidth, viewHeight);
    final surface = _surfaceFor(view.width, view.height);
    final canvas = surface.canvas;
    canvas.clear();
    surface.zBuffer.fillRange(0, surface.zBuffer.length, -2.0);

    final dotWidth = canvas.width;
    final dotHeight = canvas.height;
    final centerX = (dotWidth - 1) / 2.0;
    final centerY = (dotHeight - 1) / 2.0;
    final radius = math.max(1.0, math.min(dotWidth, dotHeight) / 2.0 - 1.0);

    _paintSurface(surface, centerX, centerY, radius);
    _paintArcs(canvas, centerX, centerY, radius);
    _paintCities(canvas, centerX, centerY, radius);
    canvas.draw(screen, view);
    if (showLabels) _paintCityLabels(screen, view, centerX, centerY, radius);
    if (hasSidebar) {
      final sidebar = rect(
        bounds.minX + globeWidth + sidebarGap,
        bodyTop,
        sidebarWidth,
        viewHeight,
      );
      _paintSidebar(screen, sidebar);
    }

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

  _GlobeSurface _surfaceFor(int cellWidth, int cellHeight) {
    final existing = _surface;
    if (existing != null &&
        existing.cellWidth == cellWidth &&
        existing.cellHeight == cellHeight) {
      return existing;
    }
    final pixelWidth = cellWidth * 2;
    final pixelHeight = cellHeight * 4;
    final surface = _GlobeSurface(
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

  void _paintSurface(
    _GlobeSurface surface,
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

    for (final sample in samples) {
      final x1 = sample.x * yawCos + sample.z * yawSin;
      final z1 = -sample.x * yawSin + sample.z * yawCos;
      final y2 = sample.y * pitchCos - z1 * pitchSin;
      final z2 = sample.y * pitchSin + z1 * pitchCos;
      if (z2 <= _visibilityEpsilon) continue;
      final px = (centerX + x1 * radius).round();
      final py = (centerY - y2 * radius).round();
      if (px < 0 || py < 0 || px >= dotWidth || py >= dotHeight) continue;
      final index = py * dotWidth + px;
      if (z2 <= zBuffer[index]) continue;
      zBuffer[index] = z2;
      canvas.setPixel(px, py, sample.land ? _landColor : _oceanColor);
    }
  }

  void _paintArcs(
    PixelCanvas canvas,
    double centerX,
    double centerY,
    double radius,
  ) {
    const steps = 32;
    for (var i = 0; i < routes.length; i++) {
      final route = routes[i];
      final progress = routeProgress(i);
      // Full route path in the dim colour first, then the travelled segment
      // over it so the active request stays bright at shared pixels.
      for (var step = 0; step <= steps; step++) {
        final v = arcPoint(route, step / steps);
        final proj = project(v.x, v.y, v.z);
        if (!proj.visible) continue;
        final px = (centerX + proj.x * radius).round();
        final py = (centerY - proj.y * radius).round();
        canvas.setPixel(px, py, _arcDimColor);
      }
      for (var step = 0; step <= steps; step++) {
        final t = step / steps;
        if (t > progress) break;
        final v = arcPoint(route, t);
        final proj = project(v.x, v.y, v.z);
        if (!proj.visible) continue;
        final px = (centerX + proj.x * radius).round();
        final py = (centerY - proj.y * radius).round();
        canvas.setPixel(px, py, _arcActiveColor);
      }
      final head = arcPoint(route, progress);
      final headProj = project(head.x, head.y, head.z);
      if (headProj.visible) {
        final px = (centerX + headProj.x * radius).round();
        final py = (centerY - headProj.y * radius).round();
        canvas.setPixel(px, py, _arcHeadColor);
        canvas.setPixel(px - 1, py, _arcHeadColor);
        canvas.setPixel(px + 1, py, _arcHeadColor);
        canvas.setPixel(px, py - 1, _arcHeadColor);
        canvas.setPixel(px, py + 1, _arcHeadColor);
      }
    }
  }

  void _paintCities(
    PixelCanvas canvas,
    double centerX,
    double centerY,
    double radius,
  ) {
    final dotWidth = canvas.width;
    final dotHeight = canvas.height;
    for (final city in cities) {
      final proj = projectLatLon(city.latitudeDeg, city.longitudeDeg);
      if (!proj.visible) continue;
      final px = (centerX + proj.x * radius).round();
      final py = (centerY - proj.y * radius).round();
      if (px < 0 || py < 0 || px >= dotWidth || py >= dotHeight) continue;
      canvas.setPixel(px, py, _cityColor);
      canvas.setPixel(px - 1, py, _cityColor);
      canvas.setPixel(px + 1, py, _cityColor);
      canvas.setPixel(px, py - 1, _cityColor);
      canvas.setPixel(px, py + 1, _cityColor);
    }
  }

  void _paintCityLabels(
    Screen screen,
    Rectangle view,
    double centerX,
    double centerY,
    double radius,
  ) {
    for (final city in cities) {
      final proj = projectLatLon(city.latitudeDeg, city.longitudeDeg);
      if (!proj.visible) continue;
      final px = (centerX + proj.x * radius).round();
      final py = (centerY - proj.y * radius).round();
      final cellX = view.minX + (px / 2).floor() + 1;
      final cellY = view.minY + (py / 4).floor();
      _writeTextClipped(screen, view, cellX, cellY, city.label, _labelStyle);
    }
  }

  void _paintSidebar(Screen screen, Rectangle area) {
    var y = area.minY;
    _writeTextClipped(screen, area, area.minX, y, 'REQUESTS', _panelTitleStyle);
    y++;
    for (var i = 0; i < routes.length; i++) {
      if (y >= area.maxY) break;
      final route = routes[i];
      final progress = routeProgress(i);
      final pct = (progress * 100).round().clamp(0, 100);
      const barWidth = 8;
      final filled = (progress * barWidth).round().clamp(0, barWidth);
      final prefix = '${(i + 1).toString().padLeft(2, '0')} ${route.label} ';
      _writeTextClipped(screen, area, area.minX, y, prefix, _panelLabelStyle);
      var x = area.minX + prefix.length;
      for (var bar = 0; bar < barWidth; bar++) {
        if (x >= area.maxX) break;
        screen.setCell(x, y, bar < filled ? _meterFillCell : _meterEmptyCell);
        x++;
      }
      _writeTextClipped(
        screen,
        area,
        x,
        y,
        ' ${pct.toString().padLeft(3)}%',
        _panelValueStyle,
      );
      y++;
    }
  }

  String _headerText(int width) {
    final yawDeg = (_yaw * 180 / math.pi).round();
    final pitchDeg = (_pitch * 180 / math.pi).round();
    final mode = paused ? 'PAUSED' : 'LIVE';
    final labels = showLabels ? 'on' : 'off';
    if (width >= 72) {
      return 'GLOBE  yaw ${yawDeg.toString().padLeft(3)}  '
          'pitch ${pitchDeg.toString().padLeft(2)}  $mode  '
          'cities $cityCount  routes $routeCount  labels $labels';
    }
    if (width >= 46) {
      return 'GLOBE yaw ${yawDeg.toString().padLeft(3)} '
          'pitch ${pitchDeg.toString().padLeft(2)} $mode labels $labels';
    }
    if (width >= 24) return 'GLOBE $mode labels $labels';
    return 'GLOBE';
  }

  String _footerText(int width) {
    if (width >= 58) {
      return 'arrows rotate  space pause  l labels  q quit';
    }
    if (width >= 38) return 'arrows rotate  space pause  q quit';
    return 'space  q quit';
  }

  String _formatYaw() => (_yaw * 180 / math.pi).round().toString();

  String _formatPitch() => (_pitch * 180 / math.pi).round().toString();
}

final class _GlobeSurface {
  _GlobeSurface({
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

const UvStyle _headerStyle = UvStyle(
  fg: UvRgb(120, 220, 240),
  attrs: Attr.bold,
);
const UvStyle _footerStyle = UvStyle(fg: UvRgb(140, 156, 176));
const UvStyle _labelStyle = UvStyle(fg: UvRgb(255, 226, 150));
const UvStyle _panelTitleStyle = UvStyle(
  fg: UvRgb(120, 220, 240),
  attrs: Attr.bold,
);
const UvStyle _panelLabelStyle = UvStyle(fg: UvRgb(170, 200, 220));
const UvStyle _panelValueStyle = UvStyle(fg: UvRgb(255, 214, 140));

final Cell _meterFillCell = Cell(
  content: '█',
  style: const UvStyle(fg: UvRgb(255, 176, 72)),
);
final Cell _meterEmptyCell = Cell(
  content: '░',
  style: const UvStyle(fg: UvRgb(54, 72, 96)),
);

const UvRgb _oceanColor = UvRgb(22, 58, 104);
const UvRgb _landColor = UvRgb(72, 176, 112);
const UvRgb _cityColor = UvRgb(255, 230, 160);
const UvRgb _arcDimColor = UvRgb(46, 96, 144);
const UvRgb _arcActiveColor = UvRgb(255, 176, 72);
const UvRgb _arcHeadColor = UvRgb(255, 246, 214);

List<bool> _buildLandBands(int seed) {
  const latBandCount = GlobeModel.latBandCount;
  const lonBandCount = GlobeModel.lonBandCount;
  final bands = List<bool>.filled(latBandCount * lonBandCount, false);
  for (var latBand = 0; latBand < latBandCount; latBand++) {
    final latDeg = -90 + (latBand + 0.5) * GlobeModel.bandDegrees;
    final lat = latDeg * math.pi / 180;
    for (var lonBand = 0; lonBand < lonBandCount; lonBand++) {
      final lonDeg = -180 + (lonBand + 0.5) * GlobeModel.bandDegrees;
      final lon = lonDeg * math.pi / 180;
      bands[latBand * lonBandCount + lonBand] =
          _landValue(lat, lon, seed) > 0.52;
    }
  }
  return List<bool>.unmodifiable(bands);
}

List<GlobeCity> _buildCities(int seed, List<bool> bands) {
  const latBandCount = GlobeModel.latBandCount;
  const lonBandCount = GlobeModel.lonBandCount;
  const cityCount = GlobeModel.cityCount;
  final candidates = <(int, int)>[];
  for (var latBand = 2; latBand <= 15; latBand++) {
    for (var lonBand = 0; lonBand < lonBandCount; lonBand++) {
      if (bands[latBand * lonBandCount + lonBand]) {
        candidates.add((latBand, lonBand));
      }
    }
  }
  if (candidates.length < cityCount) {
    candidates.clear();
    for (var latBand = 0; latBand < latBandCount; latBand++) {
      for (var lonBand = 0; lonBand < lonBandCount; lonBand++) {
        if (bands[latBand * lonBandCount + lonBand]) {
          candidates.add((latBand, lonBand));
        }
      }
    }
  }
  final random = math.Random(seed ^ 0x51ed270b);
  final selected = <(int, int)>[];
  if (candidates.isNotEmpty) {
    selected.add(candidates[random.nextInt(candidates.length)]);
  }
  while (selected.length < cityCount && selected.length < candidates.length) {
    var bestIndex = 0;
    var bestDistance = -1.0;
    for (var i = 0; i < candidates.length; i++) {
      final candidate = candidates[i];
      if (selected.contains(candidate)) continue;
      final vector = _bandCenterVector(candidate.$1, candidate.$2);
      var minDistance = double.infinity;
      for (final chosen in selected) {
        final other = _bandCenterVector(chosen.$1, chosen.$2);
        final dot =
            (vector.x * other.x + vector.y * other.y + vector.z * other.z)
                .clamp(-1.0, 1.0)
                .toDouble();
        final distance = math.acos(dot);
        if (distance < minDistance) minDistance = distance;
      }
      if (minDistance > bestDistance + 1e-12) {
        bestDistance = minDistance;
        bestIndex = i;
      }
    }
    selected.add(candidates[bestIndex]);
  }
  final cities = <GlobeCity>[];
  for (var i = 0; i < selected.length; i++) {
    final (latBand, lonBand) = selected[i];
    cities.add(
      GlobeCity(
        latitudeDeg: -90 + (latBand + 0.5) * GlobeModel.bandDegrees,
        longitudeDeg: -180 + (lonBand + 0.5) * GlobeModel.bandDegrees,
        label: GlobeModel.cityLabels[i],
      ),
    );
  }
  return List<GlobeCity>.unmodifiable(cities);
}

List<GlobeRoute> _buildRoutes(int seed, List<GlobeCity> cities) {
  const cityCount = GlobeModel.cityCount;
  final random = math.Random(seed ^ 0x2545f491);
  final routes = <GlobeRoute>[];
  for (var i = 0; i < cityCount && i < cities.length; i++) {
    routes.add(
      GlobeRoute(
        from: cities[i],
        to: cities[(i + 1) % cities.length],
        phase: random.nextDouble(),
      ),
    );
  }
  return List<GlobeRoute>.unmodifiable(routes);
}

List<GlobeSample> _buildSamples(List<bool> bands) {
  const latRows = 120;
  const lonCols = 240;
  final ocean = <GlobeSample>[];
  final land = <GlobeSample>[];
  for (var row = 0; row < latRows; row++) {
    final lat = -math.pi / 2 + (row + 0.5) * math.pi / latRows;
    final latDeg = lat * 180 / math.pi;
    final latBand = ((latDeg + 90) / GlobeModel.bandDegrees).floor().clamp(
      0,
      GlobeModel.latBandCount - 1,
    );
    final cosLat = math.cos(lat);
    final sinLat = math.sin(lat);
    for (var col = 0; col < lonCols; col++) {
      final lon = -math.pi + (col + 0.5) * 2 * math.pi / lonCols;
      final lonDeg = lon * 180 / math.pi;
      final lonBand = ((lonDeg + 180) / GlobeModel.bandDegrees).floor().clamp(
        0,
        GlobeModel.lonBandCount - 1,
      );
      final isLand = bands[latBand * GlobeModel.lonBandCount + lonBand];
      final sample = GlobeSample(
        x: cosLat * math.sin(lon),
        y: sinLat,
        z: cosLat * math.cos(lon),
        land: isLand,
      );
      (isLand ? land : ocean).add(sample);
    }
  }
  return List<GlobeSample>.unmodifiable([...ocean, ...land]);
}

GlobeVector _bandCenterVector(int latBand, int lonBand) {
  final latDeg = -90 + (latBand + 0.5) * GlobeModel.bandDegrees;
  final lonDeg = -180 + (lonBand + 0.5) * GlobeModel.bandDegrees;
  return _unitVector(latDeg, lonDeg);
}

GlobeVector _unitVector(double latitudeDeg, double longitudeDeg) {
  final lat = latitudeDeg * math.pi / 180;
  final lon = longitudeDeg * math.pi / 180;
  final cosLat = math.cos(lat);
  return GlobeVector(
    x: cosLat * math.sin(lon),
    y: math.sin(lat),
    z: cosLat * math.cos(lon),
  );
}

GlobeVector _normalize(double x, double y, double z) {
  final length = math.sqrt(x * x + y * y + z * z);
  if (length <= 0) return const GlobeVector(x: 0, y: 0, z: 1);
  return GlobeVector(x: x / length, y: y / length, z: z / length);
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

double _wrapAngle(double angle) {
  const turn = 2 * math.pi;
  var wrapped = angle % turn;
  if (wrapped <= -math.pi) wrapped += turn;
  if (wrapped > math.pi) wrapped -= turn;
  return wrapped;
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
