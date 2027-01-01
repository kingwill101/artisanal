import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:artisanal/tui.dart';
import 'package:ultraviolet/ultraviolet.dart' hide Key, MouseButton;

/// Runtime settings shared by terminal and browser sessions.
List<ProgramOption> programOptions() => [.fullScreen(), .mouseCellMotion()];

/// A deterministic fireworks show rendered through a braille [PixelCanvas].
///
/// Run with:
///
/// ```sh
/// dart run example/tui/fireworks_demo.dart
/// ```
///
/// Rockets launch automatically on a model timer, on `space`, or on a left
/// mouse click (at the clicked x). They rise until their vertical velocity
/// turns negative, detonate into a seeded burst of sparks, and clear when `c`
/// is pressed; `q`, `esc`, or `ctrl+c` quit.
///
/// The demo follows the ember-lite/earth/radar split: [FireworksModel] is the
/// headless simulation and painter (no terminal, timer, or wall clock), while
/// [FireworksDemoModel] is the thin TEA shell that forwards frame ticks, keys,
/// and mouse presses and paints through a [FrameView].
///
/// ## Determinism and integration
///
/// A seeded `math.Random` lives in [FireworksModel]. Rocket launch parameters
/// (drift, speed, colour family, burst particle count, angles, speeds, lives)
/// consume that stream in a fixed order, so the same seed and the same launch
/// and tick sequence always produce the same show. [advance] caps one call at
/// [maxFrameDelta] (like the dashboard caps samples per tick) and splits the
/// capped delta into fixed [fixedStep] simulation substeps feeding an
/// accumulator, so state depends on simulated time rather than frame grouping.
///
/// ## Rendering
///
/// Trails and heads are plotted as braille dots through a cached
/// [PixelCanvas] (2×4 dots per cell, square on ~2:1 terminal cells), reusing
/// the earth/radar surface-cache pattern. Each spark belongs to a prebuilt
/// 12-step colour ramp whose level decays with remaining life, so old sparks
/// and their trails cool from white-hot through the burst hue to a dim ember.
/// A deterministic one-row block skyline sits below the sky and the HUD rows
/// frame the view. Measured headless paint at 80×40 cells: ~0.2 ms/frame in
/// steady auto mode and ~1.1 ms/frame at the [FireworksModel.maxParticles]
/// cap.
Future<void> main() async {
  await runProgram(FireworksDemoModel(), options: programOptions());
}

/// TEA wrapper around the headless [FireworksModel].
///
/// Frame ticks advance the simulation, keys drive
/// [FireworksModel.handleKey], left mouse presses launch at the clicked column
/// using the last painted frame width, and the view paints through
/// [FireworksModel.paint] into a reused [Canvas] before writing the rendered
/// cells to the frame.
final class FireworksDemoModel implements Model, FrameTickModel {
  /// Creates the demo, optionally wrapping an existing [fireworks] model.
  ///
  /// [viewWidth] seeds the click-to-x mapping before the first paint updates it
  /// from the frame area.
  FireworksDemoModel({FireworksModel? fireworks, this.viewWidth = 80})
    : fireworks = fireworks ?? FireworksModel();

  /// Headless fireworks model and state.
  final FireworksModel fireworks;

  /// Width in terminal cells used to normalize mouse click columns.
  int viewWidth;

  Canvas? _buffer;

  @override
  bool get wantsFrameTicks => true;

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    switch (msg) {
      case FrameTickMsg(:final delta):
        fireworks.advance(delta);
      case final KeyMsg keyMsg:
        if (fireworks.handleKey(keyMsg)) return (this, Cmd.quit());
      case MouseMsg(
        action: MouseAction.press,
        button: MouseButton.left,
        :final x,
      ):
        if (viewWidth > 0) {
          fireworks.launchAt((x + 0.5) / viewWidth);
        }
      case _:
        break;
    }
    return (this, null);
  }

  @override
  Object view() => FrameView(
    content: fireworks.fallbackText(),
    windowTitle: 'Artisanal fireworks demo',
    paint: _paint,
  );

  void _paint(Frame frame) {
    final area = frame.area;
    if (area.width <= 0 || area.height <= 0) return;
    viewWidth = area.width;
    final canvas = _buffer ??= Canvas(area.width, area.height);
    if (canvas.width() != area.width || canvas.height() != area.height) {
      canvas.resize(area.width, area.height);
    }
    canvas.clear();
    fireworks.paint(canvas);
    frame.write(canvas.render(trimTrailing: false), target: area, wrap: false);
  }
}

/// A rising firework rocket waiting to detonate at its apex.
///
/// Positions are in normalized world coordinates: `x` runs `0..1` left to
/// right and `y` runs `0..1` bottom to top above the skyline. [paletteIndex]
/// selects the colour family shared by the rocket and its burst particles.
final class FireworkRocket {
  /// Creates a rocket at ([x], [y]) with velocity ([vx], [vy]).
  FireworkRocket({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.paletteIndex,
  }) {
    trail.add(x, y);
  }

  /// Normalized horizontal position.
  double x;

  /// Normalized vertical position (up positive).
  double y;

  /// Horizontal velocity in world units per second.
  double vx;

  /// Vertical velocity in world units per second.
  double vy;

  /// Index into the demo's colour-family palettes.
  final int paletteIndex;

  /// Recent positions, oldest first.
  final FireworkTrail trail = FireworkTrail();
}

/// One glowing spark from a rocket burst.
///
/// Sparks age linearly to [life]; motion applies exponential [drag] and
/// [FireworksModel.gravity]. The renderer fades colour by the remaining
/// fraction and drops the spark once `age >= life`.
final class FireworkParticle {
  /// Creates a spark at ([x], [y]) with velocity ([vx], [vy]).
  FireworkParticle({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.life,
    required this.drag,
    required this.paletteIndex,
  });

  /// Normalized horizontal position.
  double x;

  /// Normalized vertical position (up positive).
  double y;

  /// Horizontal velocity in world units per second.
  double vx;

  /// Vertical velocity in world units per second.
  double vy;

  /// Total lifetime in seconds.
  final double life;

  /// Exponential velocity damping per second.
  final double drag;

  /// Index into the demo's colour-family palettes.
  final int paletteIndex;

  /// Elapsed lifetime in seconds.
  double age = 0;

  /// Recent positions, oldest first.
  final FireworkTrail trail = FireworkTrail();

  /// Remaining life fraction in `[0, 1]`; `1` at birth, `0` at death.
  double get remaining => (1 - age / life).clamp(0.0, 1.0).toDouble();

  /// Whether the spark is still alive.
  bool get isAlive => age < life;
}

/// Fixed-capacity ring of recent world positions used for motion trails.
final class FireworkTrail {
  /// Creates an empty trail holding up to [capacity] points.
  FireworkTrail({this.capacity = FireworksModel.maxTrailPoints})
    : assert(capacity > 0),
      _xs = Float64List(capacity),
      _ys = Float64List(capacity);

  /// Maximum retained positions.
  final int capacity;

  final Float64List _xs;
  final Float64List _ys;
  int _start = 0;
  int _count = 0;

  /// Number of retained positions.
  int get length => _count;

  /// Whether the trail has no positions yet.
  bool get isEmpty => _count == 0;

  /// Horizontal coordinate of the `index`-th retained point, oldest first.
  double xAt(int index) => _xs[(_start + index) % capacity];

  /// Vertical coordinate of the `index`-th retained point, oldest first.
  double yAt(int index) => _ys[(_start + index) % capacity];

  /// Appends ([x], [y]), dropping the oldest point when full.
  void add(double x, double y) {
    final slot = (_start + _count) % capacity;
    _xs[slot] = x;
    _ys[slot] = y;
    if (_count < capacity) {
      _count++;
    } else {
      _start = (_start + 1) % capacity;
    }
  }

  /// Removes every retained point.
  void clear() {
    _start = 0;
    _count = 0;
  }
}

/// The headless-constructible fireworks model and painter.
///
/// All simulation state lives here so tests can launch rockets, drive
/// [advance], inspect [rockets]/[particles], and paint without a terminal.
/// The model never reads a clock or timer: auto launches run from accumulated
/// fixed substeps and the seeded random stream.
final class FireworksModel {
  /// Creates the fireworks model.
  ///
  /// [seed] drives every random launch and burst choice. When [autoLaunch] is
  /// true the model launches a rocket every [autoLaunchInterval] of simulated
  /// time.
  FireworksModel({
    int seed = defaultSeed,
    this.autoLaunch = true,
    this.autoLaunchInterval = const Duration(milliseconds: 950),
  }) : assert(autoLaunchInterval > Duration.zero),
       seed = seed,
       _random = math.Random(seed);

  /// Default seed for the deterministic show.
  static const int defaultSeed = 20260704;

  /// Minimum sparks spawned by one burst.
  static const int minBurstParticles = 32;

  /// Maximum sparks spawned by one burst.
  static const int maxBurstParticles = 56;

  /// Hard cap on active sparks; bursts are truncated to fit.
  static const int maxParticles = 800;

  /// Hard cap on simultaneous rockets; extra launches are ignored.
  static const int maxRockets = 24;

  /// Trail ring capacity per rocket or spark.
  static const int maxTrailPoints = 8;

  /// A trail point is recorded every this many simulation substeps.
  static const int trailSampleStride = 2;

  /// Downward acceleration in world units per second squared.
  static const double gravity = 0.58;

  /// Rocket launch speed bounds in world units per second.
  static const double minLaunchSpeed = 0.72;
  static const double maxLaunchSpeed = 1.02;

  /// Rocket exponential drag per second.
  static const double rocketDrag = 0.08;

  /// Spark lifetime bounds in seconds.
  static const double minParticleLife = 0.9;
  static const double maxParticleLife = 1.8;

  /// Spark burst speed bounds in world units per second.
  static const double minBurstSpeed = 0.13;
  static const double maxBurstSpeed = 0.4;

  /// Spark exponential drag per second.
  static const double particleDrag = 0.9;

  /// Launch x is clamped to this inset range so rockets stay on screen.
  static const double launchXMin = 0.04;
  static const double launchXMax = 0.96;

  /// Fixed simulation substep.
  static const Duration fixedStep = Duration(milliseconds: 8);

  /// Maximum simulated time consumed by one [advance] call.
  static const Duration maxFrameDelta = Duration(milliseconds: 100);

  /// Seed used by the model's deterministic RNG.
  final int seed;

  /// Whether the model auto-launches rockets on [autoLaunchInterval].
  final bool autoLaunch;

  /// Simulated time between automatic rocket launches.
  final Duration autoLaunchInterval;

  final math.Random _random;
  final List<FireworkRocket> _rockets = <FireworkRocket>[];
  final List<FireworkParticle> _particles = <FireworkParticle>[];

  /// Active rockets in launch order.
  late final UnmodifiableListView<FireworkRocket> rockets =
      UnmodifiableListView<FireworkRocket>(_rockets);

  /// Active sparks in spawn order.
  late final UnmodifiableListView<FireworkParticle> particles =
      UnmodifiableListView<FireworkParticle>(_particles);

  int _accumulatorMicros = 0;
  int _autoAccumulatorMicros = 0;
  int _stepCounter = 0;
  int _launchCount = 0;
  int _burstCount = 0;
  double _simTime = 0;
  _FireworksSurface? _surface;

  /// Simulated time advanced through fixed substeps, in seconds.
  double get simTime => _simTime;

  /// Total rockets launched (including rockets since cleared).
  int get launchCount => _launchCount;

  /// Total apex bursts detonated.
  int get burstCount => _burstCount;

  /// Launches a rocket at [normalizedX] (clamped to the launch inset).
  ///
  /// Returns the new rocket, or `null` when [maxRockets] are already active.
  FireworkRocket? launchAt(double normalizedX) {
    if (_rockets.length >= maxRockets) return null;
    final x = normalizedX.clamp(launchXMin, launchXMax).toDouble();
    final drift = (_random.nextDouble() - 0.5) * 0.14;
    final speed =
        minLaunchSpeed +
        _random.nextDouble() * (maxLaunchSpeed - minLaunchSpeed);
    final paletteIndex = _random.nextInt(_fireworkPalettes.length);
    final rocket = FireworkRocket(
      x: x,
      y: 0.02,
      vx: drift,
      vy: speed,
      paletteIndex: paletteIndex,
    );
    _rockets.add(rocket);
    _launchCount++;
    return rocket;
  }

  /// Launches a rocket at a seeded random x in the central 76% of the sky.
  FireworkRocket? launchRandom() {
    final x = 0.12 + _random.nextDouble() * 0.76;
    return launchAt(x);
  }

  /// Removes all active rockets and sparks and resets the auto-launch timer.
  void clear() {
    _rockets.clear();
    _particles.clear();
    _autoAccumulatorMicros = 0;
  }

  /// Advances the show by [elapsed] through capped fixed substeps.
  ///
  /// One call consumes at most [maxFrameDelta]; extra time is dropped so a
  /// stalled frame cannot fast-forward the show. The capped delta accumulates
  /// and runs whole [fixedStep] steps. While the accumulator is below one
  /// step, nothing changes (not even [simTime]).
  void advance(Duration elapsed) {
    if (elapsed <= Duration.zero) return;
    final cappedMicros = math.min(
      elapsed.inMicroseconds,
      maxFrameDelta.inMicroseconds,
    );
    _accumulatorMicros += cappedMicros;
    final stepMicros = fixedStep.inMicroseconds;
    while (_accumulatorMicros >= stepMicros) {
      _accumulatorMicros -= stepMicros;
      _step(stepMicros / 1000000.0);
    }
  }

  /// Handles one key event and returns `true` when the app should quit.
  ///
  /// `space` launches a rocket at a seeded x, `c` clears the sky, and `q`,
  /// `esc`, and `ctrl+c` quit.
  bool handleKey(KeyMsg msg) {
    final key = msg.key;
    if (key.isRelease) return false;
    if (_isCtrlC(key)) return true;
    if (key.type == KeyType.escape) return true;
    if (_isPlainRune(key, 0x71)) return true; // q
    if (_isSpaceKey(key)) {
      launchRandom();
      return false;
    }
    if (_isPlainRune(key, 0x63)) {
      clear();
      return false;
    }
    return false;
  }

  /// Plain-text fallback for non-frame renderers.
  String fallbackText() =>
      'FIREWORKS rockets ${_rockets.length} sparks ${_particles.length} '
      'launched $_launchCount\nspace/click launch, c clear, q quit';

  /// Paints the sky, trails, sparks, skyline, and HUD into [screen].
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
    final skylineRows = view.height >= 4 ? 1 : 0;
    final skyHeight = view.height - skylineRows;
    if (skyHeight <= 0) return;
    final sky = rect(view.minX, view.minY, view.width, skyHeight);
    final surface = _surfaceFor(sky.width, sky.height);
    final canvas = surface.canvas;
    canvas.clear();
    _paintTrails(canvas);
    _paintHeads(canvas);
    canvas.draw(screen, sky);
    if (skylineRows > 0) {
      _paintSkyline(
        screen,
        rect(view.minX, view.minY + skyHeight, view.width, skylineRows),
      );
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

  _FireworksSurface _surfaceFor(int cellWidth, int cellHeight) {
    final existing = _surface;
    if (existing != null &&
        existing.cellWidth == cellWidth &&
        existing.cellHeight == cellHeight) {
      return existing;
    }
    final surface = _FireworksSurface(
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

  void _step(double dt) {
    _simTime += dt;
    _stepCounter++;
    if (autoLaunch) {
      _autoAccumulatorMicros += (dt * 1000000).round();
      final intervalMicros = autoLaunchInterval.inMicroseconds;
      while (_autoAccumulatorMicros >= intervalMicros) {
        _autoAccumulatorMicros -= intervalMicros;
        launchRandom();
      }
    }

    for (var i = _particles.length - 1; i >= 0; i--) {
      final particle = _particles[i];
      final damping = math.exp(-particle.drag * dt);
      particle.vx *= damping;
      particle.vy = particle.vy * damping - gravity * dt;
      particle.x += particle.vx * dt;
      particle.y += particle.vy * dt;
      particle.age += dt;
      if (_stepCounter % trailSampleStride == 0) {
        particle.trail.add(particle.x, particle.y);
      }
      if (particle.age >= particle.life) {
        _particles.removeAt(i);
      }
    }

    var index = 0;
    while (index < _rockets.length) {
      final rocket = _rockets[index];
      final damping = math.exp(-rocketDrag * dt);
      rocket.vx *= damping;
      rocket.vy = rocket.vy * damping - gravity * dt;
      rocket.x += rocket.vx * dt;
      rocket.y += rocket.vy * dt;
      if (_stepCounter % trailSampleStride == 0) {
        rocket.trail.add(rocket.x, rocket.y);
      }
      if (rocket.vy <= 0) {
        _rockets.removeAt(index);
        _detonate(rocket);
      } else {
        index++;
      }
    }
  }

  void _detonate(FireworkRocket rocket) {
    _burstCount++;
    final available = maxParticles - _particles.length;
    if (available <= 0) return;
    final requested =
        minBurstParticles +
        _random.nextInt(maxBurstParticles - minBurstParticles + 1);
    final count = math.min(requested, available);
    for (var i = 0; i < count; i++) {
      final angle = _random.nextDouble() * 2 * math.pi;
      final speed =
          minBurstSpeed +
          _random.nextDouble() * (maxBurstSpeed - minBurstSpeed);
      final life =
          minParticleLife +
          _random.nextDouble() * (maxParticleLife - minParticleLife);
      _particles.add(
        FireworkParticle(
          x: rocket.x,
          y: rocket.y,
          vx: math.cos(angle) * speed,
          vy: math.sin(angle) * speed,
          life: life,
          drag: particleDrag,
          paletteIndex: rocket.paletteIndex,
        ),
      );
    }
  }

  void _paintTrails(PixelCanvas canvas) {
    final width = canvas.width;
    final height = canvas.height;
    final maxLevel = _fireworkPalettes.first.length - 1;
    for (final particle in _particles) {
      final trail = particle.trail;
      if (trail.isEmpty) continue;
      final palette = _fireworkPalettes[particle.paletteIndex];
      final remaining = particle.remaining;
      for (var i = 0; i < trail.length; i++) {
        final fade = remaining * (i + 1) / trail.length;
        final level = (fade * maxLevel).round().clamp(0, maxLevel);
        canvas.setPixel(
          _pixelX(trail.xAt(i), width),
          _pixelY(trail.yAt(i), height),
          palette[level],
        );
      }
    }
    for (final rocket in _rockets) {
      final trail = rocket.trail;
      if (trail.isEmpty) continue;
      final palette = _fireworkPalettes[rocket.paletteIndex];
      for (var i = 0; i < trail.length; i++) {
        final fade = (i + 1) / (trail.length + 1);
        final level = (fade * maxLevel).round().clamp(0, maxLevel);
        canvas.setPixel(
          _pixelX(trail.xAt(i), width),
          _pixelY(trail.yAt(i), height),
          palette[level],
        );
      }
    }
  }

  void _paintHeads(PixelCanvas canvas) {
    final width = canvas.width;
    final height = canvas.height;
    final maxLevel = _fireworkPalettes.first.length - 1;
    for (final particle in _particles) {
      final palette = _fireworkPalettes[particle.paletteIndex];
      final level = (particle.remaining * maxLevel).round().clamp(0, maxLevel);
      canvas.setPixel(
        _pixelX(particle.x, width),
        _pixelY(particle.y, height),
        palette[level],
      );
    }
    for (final rocket in _rockets) {
      final palette = _fireworkPalettes[rocket.paletteIndex];
      canvas.setPixel(
        _pixelX(rocket.x, width),
        _pixelY(rocket.y, height),
        palette[maxLevel],
      );
    }
  }

  void _paintSkyline(Screen screen, Rectangle area) {
    for (var x = 0; x < area.width; x++) {
      final level = _skylineLevel(x, seed);
      screen.setCell(area.minX + x, area.minY, _skylineCells[level]);
    }
  }

  String _headerText(int width) {
    final mode = autoLaunch ? 'AUTO' : 'MANUAL';
    if (width >= 62) {
      return 'FIREWORKS  rockets ${_rockets.length}  sparks '
          '${_particles.length}  launched $_launchCount  $mode';
    }
    if (width >= 34) {
      return 'FIREWORKS rockets ${_rockets.length} '
          'sparks ${_particles.length}';
    }
    return 'FIREWORKS ${_particles.length}';
  }

  String _footerText(int width) {
    if (width >= 38) return 'space/click launch  c clear  q quit';
    if (width >= 22) return 'space  c  q quit';
    return 'q quit';
  }
}

final class _FireworksSurface {
  _FireworksSurface({
    required this.cellWidth,
    required this.cellHeight,
    required this.canvas,
  });

  final int cellWidth;
  final int cellHeight;
  final PixelCanvas canvas;
}

int _pixelX(double x, int width) {
  if (width <= 1) return 0;
  return (x * (width - 1)).round();
}

int _pixelY(double y, int height) {
  if (height <= 1) return 0;
  return ((1 - y) * (height - 1)).round();
}

int _skylineLevel(int column, int seed) {
  final building = column ~/ 3;
  var height = 1 + (_hash(building, 11, seed) * 6).floor();
  if (_hash(building, 53, seed) > 0.84) height += 2;
  return height.clamp(1, _skylineRamp.length) - 1;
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

int _mix(int a, int b, double t) =>
    (a + (b - a) * t).round().clamp(0, 255).toInt();

const int _fireworkPaletteSteps = 12;
const List<UvRgb> _fireworkHues = <UvRgb>[
  UvRgb(255, 92, 106),
  UvRgb(255, 138, 76),
  UvRgb(255, 206, 84),
  UvRgb(186, 242, 92),
  UvRgb(104, 234, 150),
  UvRgb(86, 226, 226),
  UvRgb(104, 168, 255),
  UvRgb(168, 140, 255),
  UvRgb(255, 128, 224),
  UvRgb(255, 244, 214),
];

final List<List<UvRgb>> _fireworkPalettes = List<List<UvRgb>>.unmodifiable(
  _fireworkHues.map(_buildFireworkPalette),
);

List<UvRgb> _buildFireworkPalette(UvRgb base) {
  final out = <UvRgb>[];
  for (var i = 0; i < _fireworkPaletteSteps; i++) {
    final t = i / (_fireworkPaletteSteps - 1);
    if (t < 0.6) {
      final local = t / 0.6;
      out.add(
        UvRgb(
          _mix((base.r * 0.18).round(), base.r, local),
          _mix((base.g * 0.18).round(), base.g, local),
          _mix((base.b * 0.18).round(), base.b, local),
        ),
      );
    } else {
      final local = (t - 0.6) / 0.4 * 0.85;
      out.add(
        UvRgb(
          _mix(base.r, 255, local),
          _mix(base.g, 252, local),
          _mix(base.b, 240, local),
        ),
      );
    }
  }
  return List<UvRgb>.unmodifiable(out);
}

const UvStyle _headerStyle = UvStyle(
  fg: UvRgb(255, 214, 130),
  attrs: Attr.bold,
);
const UvStyle _footerStyle = UvStyle(fg: UvRgb(138, 148, 170));
const UvStyle _skylineStyle = UvStyle(fg: UvRgb(40, 48, 72));
const List<String> _skylineRamp = <String>[
  '▁',
  '▂',
  '▃',
  '▄',
  '▅',
  '▆',
  '▇',
  '█',
];
final List<Cell> _skylineCells = List<Cell>.generate(
  _skylineRamp.length,
  (i) => Cell(content: _skylineRamp[i], style: _skylineStyle),
);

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
