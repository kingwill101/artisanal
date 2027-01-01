import 'dart:collection';
import 'dart:math' as math;

import 'package:artisanal/tui.dart';
import 'package:ultraviolet/ultraviolet.dart' hide Key, MouseButton;

/// Runtime settings shared by terminal and browser sessions.
List<ProgramOption> programOptions() => [.fullScreen(), .mouseCellMotion()];

/// A deterministic koi pond rendered through a half-block [PixelCanvas].
///
/// Run with:
///
/// ```sh
/// dart run example/tui/koi_demo.dart
/// ```
///
/// Twelve seeded koi wander the 180×180 pond with boids-lite steering
/// (seeded wander, pairwise separation, soft bounds and nearest-pellet
/// seeking). Space drops food at a seeded spot and a left click drops food at
/// the clicked water position; every drop adds a pellet and an expanding
/// ripple ring. `q`, `esc`, or `ctrl+c` quit.
///
/// The demo follows the ember-lite/fireworks split: [KoiPond] is the headless
/// simulation and painter (no terminal, timer, or wall clock), while
/// [KoiDemoModel] is the thin TEA shell that forwards frame ticks, keys, and
/// mouse presses and paints through a [FrameView].
///
/// ## Determinism and integration
///
/// One seeded `math.Random` drives initial fish placement (position, heading,
/// speed, palette, wander phase/rate), initial pellets, lily pads, and
/// [KoiPond.feedRandom] drops. The simulation advances on [FixedStep] ticks
/// (60 Hz, 100 ms per-call catch-up cap), so the same seed and event sequence
/// produce the same [KoiPond.signature] regardless of frame segmentation.
///
/// ## Rendering
///
/// The J1 `Sprite`/`drawSprite` helpers in `ultraviolet` draw cell-grid
/// pictures (`Sprite` rows + `Paint` palette) onto a [Screen], so they cannot
/// address sub-cell pixels. This demo therefore keeps the upstream
/// `pixels.ts`-style pixel sprites: tiny bitmap rows blitted into a
/// [PixelCanvas] (`PixelCanvasMode.blocks`, one pixel per column and two per
/// row, the half-block `present`/`plot`/`disc`/`mix` analogue). Fish bodies
/// are 6×3 pixel templates with a heading flip/transpose, animated tail
/// wiggle, and a soft shadow; ripples are antialiased-by-fade circle rings.
Future<void> main() async {
  await runProgram(KoiDemoModel(), options: programOptions());
}

/// TEA wrapper around the headless [KoiPond].
///
/// Frame ticks advance the simulation, keys drive [KoiPond.handleKey], and a
/// left mouse press feeds the pond at the clicked cell using the last painted
/// view rect (computed with [koiPondArea]).
final class KoiDemoModel implements Model, FrameTickModel {
  /// Creates the demo, optionally wrapping an existing [pond].
  KoiDemoModel({KoiPond? pond, this.viewWidth = 80, this.viewHeight = 24})
    : pond = pond ?? KoiPond() {
    _lastArea = rect(0, 0, viewWidth, viewHeight);
  }

  /// Headless pond model and state.
  final KoiPond pond;

  /// Last painted view width in cells.
  int viewWidth;

  /// Last painted view height in cells.
  int viewHeight;

  Canvas? _buffer;
  late Rectangle _lastArea;

  @override
  bool get wantsFrameTicks => true;

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    switch (msg) {
      case FrameTickMsg(:final delta):
        pond.advance(delta);
      case final KeyMsg keyMsg:
        if (pond.handleKey(keyMsg)) return (this, Cmd.quit());
      case MouseMsg(
        action: MouseAction.press,
        button: MouseButton.left,
        :final x,
        :final y,
      ):
        _feedAtScreen(x, y);
      case _:
        break;
    }
    return (this, null);
  }

  void _feedAtScreen(int x, int y) {
    final area = koiPondArea(_lastArea);
    if (area.isEmpty ||
        x < area.minX ||
        x >= area.maxX ||
        y < area.minY ||
        y >= area.maxY) {
      return;
    }
    final nx = (x - area.minX + 0.5) / area.width;
    final ny = (y - area.minY + 0.5) / area.height;
    pond.dropFood(nx, ny);
  }

  @override
  Object view() => FrameView(
    content: pond.fallbackText(),
    windowTitle: 'Artisanal koi demo',
    paint: _paint,
  );

  void _paint(Frame frame) {
    final area = frame.area;
    if (area.width <= 0 || area.height <= 0) return;
    viewWidth = area.width;
    viewHeight = area.height;
    _lastArea = rect(area.x, area.y, area.width, area.height);
    final canvas = _buffer ??= Canvas(area.width, area.height);
    if (canvas.width() != area.width || canvas.height() != area.height) {
      canvas.resize(area.width, area.height);
    }
    canvas.clear();
    pond.paint(canvas);
    frame.write(canvas.render(trimTrailing: false), target: area, wrap: false);
  }
}

/// The cell rectangle the square pond occupies inside [area].
///
/// With terminal cells twice as tall as wide, a physically square pond needs
/// `columns ≈ 2 × rows`; the rect is centred in the area left after the two
/// HUD rows (when there is room for them).
Rectangle koiPondArea(Rectangle area) {
  if (area.isEmpty) {
    return const Rectangle(minX: 0, minY: 0, maxX: 0, maxY: 0);
  }
  final hudRows = area.height >= 6 ? 2 : 0;
  final viewHeight = area.height - hudRows;
  if (viewHeight <= 0) {
    return const Rectangle(minX: 0, minY: 0, maxX: 0, maxY: 0);
  }
  final viewY = area.minY + (hudRows > 0 ? 1 : 0);
  var rows = math.min(viewHeight, area.width ~/ 2);
  if (rows < 1) rows = 1;
  var columns = rows * 2;
  if (columns > area.width) columns = area.width;
  rows = math.min(rows, viewHeight);
  final offsetX = area.minX + (area.width - columns) ~/ 2;
  final offsetY = viewY + (viewHeight - rows) ~/ 2;
  return rect(offsetX, offsetY, columns, rows);
}

/// One koi agent in the pond simulation.
///
/// Positions and velocities are in pond units (`0..pondSize`); the renderer
/// maps that square world onto the pixel canvas. Steering is boids-lite:
/// seeded wander, pairwise separation, soft bounds, and nearest-pellet seek.
final class Koi {
  /// Creates a koi at ([x], [y]) with velocity ([vx], [vy]).
  Koi({
    required this.id,
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.paletteIndex,
    required this.wanderPhase,
    required this.wanderRate,
  });

  /// Stable index in spawn order.
  final int id;

  /// Horizontal position in pond units.
  double x;

  /// Vertical position in pond units.
  double y;

  /// Horizontal velocity in pond units per second.
  double vx;

  /// Vertical velocity in pond units per second.
  double vy;

  /// Index into the demo's koi palettes.
  final int paletteIndex;

  /// Current wander angle in radians.
  double wanderPhase;

  /// Angular speed of the wander phase in radians per second.
  final double wanderRate;

  /// Tail-wiggle phase in radians, advanced from swimming speed.
  double swimPhase = 0;

  /// Current speed in pond units per second.
  double get speed => math.sqrt(vx * vx + vy * vy);
}

/// A food pellet floating in the pond until eaten or expired.
final class Pellet {
  /// Creates a pellet at ([x], [y]) in pond units.
  Pellet({required this.x, required this.y});

  /// Horizontal position in pond units.
  final double x;

  /// Vertical position in pond units.
  final double y;

  /// Seconds since the pellet was dropped.
  double age = 0;
}

/// An expanding ripple ring left by food dropping or being eaten.
final class Ripple {
  /// Creates a ripple at ([x], [y]).
  Ripple({
    required this.x,
    required this.y,
    required this.maxRadius,
    required this.life,
  });

  /// Horizontal centre in pond units.
  final double x;

  /// Vertical centre in pond units.
  final double y;

  /// Radius when the ripple reaches the end of its life.
  final double maxRadius;

  /// Total lifetime in seconds.
  final double life;

  /// Seconds since the drop.
  double age = 0;

  /// Normalized age in `[0, 1]`.
  double get progress => (age / life).clamp(0.0, 1.0).toDouble();

  /// Current radius with an ease-out expansion curve.
  double get radius {
    final t = progress;
    return maxRadius * (1 - (1 - t) * (1 - t));
  }

  /// Whether the ripple still renders.
  bool get isAlive => age < life;
}

/// A decorative lily pad anchored in pond coordinates.
final class LilyPad {
  /// Creates a pad at ([x], [y]) with [radius] in pond units.
  const LilyPad({required this.x, required this.y, required this.radius});

  /// Horizontal centre in pond units.
  final double x;

  /// Vertical centre in pond units.
  final double y;

  /// Disc radius in pond units.
  final double radius;
}

/// The headless koi pond simulation and painter.
///
/// All state lives here so tests can construct a seeded pond, drive [advance],
/// inject food drops/keys, inspect fish kinematics, and paint into a [Canvas]
/// without a terminal. The pond never reads a clock or timer.
final class KoiPond {
  /// Creates a seeded pond with [fishCount] koi and initial pellets.
  KoiPond({this.seed = defaultSeed}) : _random = math.Random(seed) {
    _spawnFish();
    _spawnInitialPellets();
    _spawnLilyPads();
    fixed = FixedStep(_step, rate: tickRate, maxCatchUp: maxFrameDelta);
  }

  /// Default seed for the deterministic pond.
  static const int defaultSeed = 20260321;

  /// Number of koi in the pond (mirrors the reference 12-fish pond).
  static const int fishCount = 12;

  /// Number of pellets present at startup.
  static const int initialPellets = 6;

  /// Hard cap on pellets; the oldest pellet leaves when full.
  static const int maxPellets = 24;

  /// Hard cap on active ripples; the oldest ripple leaves when full.
  static const int maxRipples = 32;

  /// Logical pond side length in simulation units.
  static const double pondSize = 180;

  /// Soft/hard margin keeping fish centres away from the pond edge.
  static const double boundsMargin = 12;

  /// Speed bounds in pond units per second.
  static const double minSpeed = 10;
  static const double maxSpeed = 34;

  /// Simulation tick rate in Hz.
  static const double tickRate = 60;

  /// Maximum simulated time consumed by one [advance] call.
  static const Duration maxFrameDelta = Duration(milliseconds: 100);

  /// Pellet lifetime in seconds before it dissolves.
  static const double pelletLife = 45;

  // Steering force weights in pond units per second squared.
  static const double _wanderForce = 16;
  static const double _separationRadius = 34;
  static const double _separationForce = 85;
  static const double _boundsForce = 120;
  static const double _foodForce = 50;
  static const double _senseRadius = 78;
  static const double _eatRadius = 6;

  /// Seed used for the deterministic RNG stream.
  final int seed;

  final math.Random _random;
  final List<Koi> _fish = <Koi>[];
  final List<Pellet> _pellets = <Pellet>[];
  final List<Ripple> _ripples = <Ripple>[];
  final List<LilyPad> _lilyPads = <LilyPad>[];
  late final FixedStep fixed;
  _KoiSurface? _surface;
  double _simTime = 0;
  int _eatenCount = 0;
  int _foodDropCount = 0;

  /// Koi in spawn order.
  late final UnmodifiableListView<Koi> fish = UnmodifiableListView<Koi>(_fish);

  /// Live food pellets in drop order.
  late final UnmodifiableListView<Pellet> pellets =
      UnmodifiableListView<Pellet>(_pellets);

  /// Live ripples in spawn order.
  late final UnmodifiableListView<Ripple> ripples =
      UnmodifiableListView<Ripple>(_ripples);

  /// Decorative lily pads (fixed at startup).
  late final UnmodifiableListView<LilyPad> lilyPads =
      UnmodifiableListView<LilyPad>(_lilyPads);

  /// Simulated time advanced through fixed ticks, in seconds.
  double get simTime => _simTime;

  /// Total pellets eaten by fish.
  int get eatenCount => _eatenCount;

  /// Total food drops requested by keys/clicks/feedRandom.
  int get foodDropCount => _foodDropCount;

  /// Advances the pond by [elapsed] through capped fixed [FixedStep] ticks.
  ({int steps, double alpha}) advance(Duration elapsed) {
    if (elapsed <= Duration.zero) {
      return (steps: 0, alpha: fixed.alpha);
    }
    return fixed.advance(elapsed);
  }

  /// Drops food at normalized pond coordinates ([nx], [ny]) in `[0, 1]`.
  ///
  /// Clamps out-of-range coordinates, adds a pellet (evicting the oldest at
  /// [maxPellets]), adds a ripple ring, and bumps [foodDropCount].
  Pellet dropFood(double nx, double ny) {
    final x = nx.clamp(0.0, 1.0).toDouble() * pondSize;
    final y = ny.clamp(0.0, 1.0).toDouble() * pondSize;
    if (_pellets.length >= maxPellets) {
      _pellets.removeAt(0);
    }
    final pellet = Pellet(x: x, y: y);
    _pellets.add(pellet);
    _addRipple(x, y, maxRadius: 34, life: 1.6);
    _foodDropCount++;
    return pellet;
  }

  /// Drops food at a seeded random spot inside the fish-safe inset.
  Pellet feedRandom() {
    final x =
        boundsMargin + _random.nextDouble() * (pondSize - 2 * boundsMargin);
    final y =
        boundsMargin + _random.nextDouble() * (pondSize - 2 * boundsMargin);
    return dropFood(x / pondSize, y / pondSize);
  }

  /// Handles one key event; returns `true` when the app should quit.
  ///
  /// Space feeds at a seeded random spot; `q`, `esc`, and `ctrl+c` quit.
  bool handleKey(KeyMsg msg) {
    final key = msg.key;
    if (key.isRelease) return false;
    if (_isCtrlC(key)) return true;
    if (key.type == KeyType.escape) return true;
    if (_isPlainRune(key, 0x71)) return true; // q
    if (_isSpaceKey(key)) {
      feedRandom();
      return false;
    }
    return false;
  }

  /// Plain-text fallback for non-frame renderers.
  String fallbackText() =>
      'KOI fish ${_fish.length} pellets ${_pellets.length} eaten $_eatenCount '
      'drops $_foodDropCount\nspace/click feed, q quit';

  /// Stable state signature for determinism tests.
  String signature() {
    final b = StringBuffer('t=${_fmt(_simTime)};ticks=${fixed.ticks};');
    b.write('eaten=$_eatenCount;drops=$_foodDropCount;');
    for (final fish in _fish) {
      b.write(
        'f${fish.id}:${_fmt(fish.x)},${_fmt(fish.y)},'
        '${_fmt(fish.vx)},${_fmt(fish.vy)},${_fmt(fish.wanderPhase)};',
      );
    }
    for (final pellet in _pellets) {
      b.write('p:${_fmt(pellet.x)},${_fmt(pellet.y)},${_fmt(pellet.age)};');
    }
    for (final ripple in _ripples) {
      b.write('r:${_fmt(ripple.x)},${_fmt(ripple.y)},${_fmt(ripple.age)};');
    }
    return b.toString();
  }

  /// Paints the pond, koi, shadows, pellets, ripples, and HUD into [screen].
  void paint(Screen screen) {
    final bounds = screen.bounds();
    if (bounds.isEmpty) return;
    final hudRows = bounds.height >= 6 ? 2 : 0;
    final area = koiPondArea(bounds);
    if (!area.isEmpty) {
      final surface = _surfaceFor(area.width, area.height);
      final canvas = surface.canvas;
      canvas.clear();
      canvas.fill(_waterColor);
      _paintPads(canvas);
      _paintShadows(canvas);
      _paintFish(canvas);
      _paintPellets(canvas);
      _paintRipples(canvas);
      canvas.draw(screen, area);
    }
    if (hudRows > 0 && bounds.height >= 2) {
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

  void _spawnFish() {
    for (var i = 0; i < fishCount; i++) {
      final x =
          boundsMargin + _random.nextDouble() * (pondSize - 2 * boundsMargin);
      final y =
          boundsMargin + _random.nextDouble() * (pondSize - 2 * boundsMargin);
      final heading = _random.nextDouble() * 2 * math.pi;
      final speed =
          minSpeed + 2 + _random.nextDouble() * (maxSpeed - minSpeed - 4);
      final paletteIndex = _random.nextInt(_koiPalettes.length);
      final phase = _random.nextDouble() * 2 * math.pi;
      final rateSign = _random.nextBool() ? 1.0 : -1.0;
      final rate = (0.45 + _random.nextDouble() * 0.75) * rateSign;
      _fish.add(
        Koi(
          id: i,
          x: x,
          y: y,
          vx: math.cos(heading) * speed,
          vy: math.sin(heading) * speed,
          paletteIndex: paletteIndex,
          wanderPhase: phase,
          wanderRate: rate,
        ),
      );
    }
  }

  void _spawnInitialPellets() {
    for (var i = 0; i < initialPellets; i++) {
      final x =
          boundsMargin + _random.nextDouble() * (pondSize - 2 * boundsMargin);
      final y =
          boundsMargin + _random.nextDouble() * (pondSize - 2 * boundsMargin);
      _pellets.add(Pellet(x: x, y: y));
    }
  }

  void _spawnLilyPads() {
    for (var i = 0; i < 3; i++) {
      final x = 24 + _random.nextDouble() * (pondSize - 48);
      final y = 24 + _random.nextDouble() * (pondSize - 48);
      final radius = 11 + _random.nextDouble() * 8;
      _lilyPads.add(LilyPad(x: x, y: y, radius: radius));
    }
  }

  void _step(double dt) {
    _simTime += dt;

    for (var i = _pellets.length - 1; i >= 0; i--) {
      final pellet = _pellets[i];
      pellet.age += dt;
      if (pellet.age >= pelletLife) _pellets.removeAt(i);
    }
    for (var i = _ripples.length - 1; i >= 0; i--) {
      final ripple = _ripples[i];
      ripple.age += dt;
      if (!ripple.isAlive) _ripples.removeAt(i);
    }

    for (final fish in _fish) {
      _steerAndMove(fish, dt);
    }

    for (var i = _pellets.length - 1; i >= 0; i--) {
      final pellet = _pellets[i];
      var eaten = false;
      for (final fish in _fish) {
        final dx = fish.x - pellet.x;
        final dy = fish.y - pellet.y;
        if (dx * dx + dy * dy <= _eatRadius * _eatRadius) {
          eaten = true;
          break;
        }
      }
      if (eaten) {
        _pellets.removeAt(i);
        _eatenCount++;
        _addRipple(pellet.x, pellet.y, maxRadius: 16, life: 1.1);
      }
    }
  }

  void _steerAndMove(Koi fish, double dt) {
    fish.wanderPhase += fish.wanderRate * dt;
    var ax = math.cos(fish.wanderPhase) * _wanderForce;
    var ay = math.sin(fish.wanderPhase) * _wanderForce;

    // Pairwise separation.
    for (final other in _fish) {
      if (identical(fish, other)) continue;
      final dx = fish.x - other.x;
      final dy = fish.y - other.y;
      final d2 = dx * dx + dy * dy;
      if (d2 >= _separationRadius * _separationRadius) continue;
      if (d2 < 1e-6) {
        final angle = fish.id * 2.399963229728653 + other.id * 0.7;
        ax += math.cos(angle) * _separationForce;
        ay += math.sin(angle) * _separationForce;
        continue;
      }
      final d = math.sqrt(d2);
      final push = (1 - d / _separationRadius) * _separationForce;
      ax += (dx / d) * push;
      ay += (dy / d) * push;
    }

    // Soft bounds push away from the pond edges.
    final high = pondSize - boundsMargin;
    if (fish.x < boundsMargin) {
      ax += (boundsMargin - fish.x) / boundsMargin * _boundsForce;
    } else if (fish.x > high) {
      ax -= (fish.x - high) / boundsMargin * _boundsForce;
    }
    if (fish.y < boundsMargin) {
      ay += (boundsMargin - fish.y) / boundsMargin * _boundsForce;
    } else if (fish.y > high) {
      ay -= (fish.y - high) / boundsMargin * _boundsForce;
    }

    // Seek the nearest pellet within sensing range.
    Pellet? target;
    var best = _senseRadius * _senseRadius;
    for (final pellet in _pellets) {
      final dx = pellet.x - fish.x;
      final dy = pellet.y - fish.y;
      final d2 = dx * dx + dy * dy;
      if (d2 < best) {
        best = d2;
        target = pellet;
      }
    }
    if (target != null) {
      final dx = target.x - fish.x;
      final dy = target.y - fish.y;
      final d = math.sqrt(best);
      if (d > 1e-6) {
        ax += (dx / d) * _foodForce;
        ay += (dy / d) * _foodForce;
      }
    }

    var vx = fish.vx + ax * dt;
    var vy = fish.vy + ay * dt;
    if (!vx.isFinite || !vy.isFinite) {
      vx = math.cos(fish.wanderPhase) * minSpeed;
      vy = math.sin(fish.wanderPhase) * minSpeed;
    }
    var speed = math.sqrt(vx * vx + vy * vy);
    if (!speed.isFinite || speed < 1e-6) {
      vx = math.cos(fish.wanderPhase) * minSpeed;
      vy = math.sin(fish.wanderPhase) * minSpeed;
      speed = minSpeed;
    }
    if (speed > maxSpeed) {
      final scale = maxSpeed / speed;
      vx *= scale;
      vy *= scale;
    } else if (speed < minSpeed) {
      final scale = minSpeed / speed;
      vx *= scale;
      vy *= scale;
    }

    fish.x += vx * dt;
    fish.y += vy * dt;

    // Hard bounds reflection; re-clamp speed afterward.
    if (fish.x < boundsMargin) {
      fish.x = boundsMargin;
      if (vx < 0) vx = -vx * 0.5;
    } else if (fish.x > high) {
      fish.x = high;
      if (vx > 0) vx = -vx * 0.5;
    }
    if (fish.y < boundsMargin) {
      fish.y = boundsMargin;
      if (vy < 0) vy = -vy * 0.5;
    } else if (fish.y > high) {
      fish.y = high;
      if (vy > 0) vy = -vy * 0.5;
    }
    speed = math.sqrt(vx * vx + vy * vy);
    if (!speed.isFinite || speed < 1e-6) {
      vx = math.cos(fish.wanderPhase) * minSpeed;
      vy = math.sin(fish.wanderPhase) * minSpeed;
      speed = minSpeed;
    }
    if (speed > maxSpeed) {
      final scale = maxSpeed / speed;
      vx *= scale;
      vy *= scale;
    } else if (speed < minSpeed) {
      final scale = minSpeed / speed;
      vx *= scale;
      vy *= scale;
    }
    fish.vx = vx;
    fish.vy = vy;
    fish.swimPhase += (3 + speed * 0.45) * dt;
  }

  void _addRipple(
    double x,
    double y, {
    required double maxRadius,
    required double life,
  }) {
    if (_ripples.length >= maxRipples) {
      _ripples.removeAt(0);
    }
    _ripples.add(Ripple(x: x, y: y, maxRadius: maxRadius, life: life));
  }

  _KoiSurface _surfaceFor(int cellWidth, int cellHeight) {
    final existing = _surface;
    if (existing != null &&
        existing.cellWidth == cellWidth &&
        existing.cellHeight == cellHeight) {
      return existing;
    }
    final surface = _KoiSurface(
      cellWidth: cellWidth,
      cellHeight: cellHeight,
      canvas: PixelCanvas(
        cellWidth,
        cellHeight * 2,
        mode: PixelCanvasMode.blocks,
      ),
    );
    _surface = surface;
    return surface;
  }

  void _paintPads(PixelCanvas canvas) {
    final width = canvas.width;
    final height = canvas.height;
    if (width < 4 || height < 4) return;
    for (final pad in _lilyPads) {
      final cx = _pixel(pad.x, width);
      final cy = _pixel(pad.y, height);
      final radius = math.max(1, (pad.radius / pondSize * width).round());
      canvas.drawCircle(cx, cy, radius, _padColor, filled: true);
      if (radius >= 2) {
        canvas.drawCircle(cx, cy, radius - 1, _padInnerColor, filled: true);
      }
    }
  }

  void _paintShadows(PixelCanvas canvas) {
    final width = canvas.width;
    final height = canvas.height;
    for (final fish in _fish) {
      final cx = _pixel(fish.x, width);
      final cy = _pixel(fish.y, height);
      for (var dx = -1; dx <= 1; dx++) {
        _setPixelSafe(canvas, cx + dx, cy + 1, _shadowColor);
      }
      _setPixelSafe(canvas, cx, cy + 2, _shadowColor);
    }
  }

  void _paintFish(PixelCanvas canvas) {
    final width = canvas.width;
    final height = canvas.height;
    for (final fish in _fish) {
      final cx = _pixel(fish.x, width);
      final cy = _pixel(fish.y, height);
      final palette = _koiPalettes[fish.paletteIndex % _koiPalettes.length];
      final horizontal = fish.vx.abs() >= fish.vy.abs();
      final flipX = fish.vx < 0;
      final flipY = fish.vy < 0;
      final tailWave = (math.sin(fish.swimPhase)).round();
      for (var row = 0; row < _koiSpriteRows.length; row++) {
        final line = _koiSpriteRows[row];
        for (var col = 0; col < line.length; col++) {
          final key = line[col];
          if (key == ' ') continue;
          int dx;
          int dy;
          if (horizontal) {
            dx = col - 2;
            if (flipX) dx = -dx;
            dy = row - 1;
          } else {
            dy = col - 2;
            if (flipY) dy = -dy;
            dx = row - 1;
          }
          if (key == 'T') {
            if (horizontal) {
              dy += tailWave;
            } else {
              dx += tailWave;
            }
          }
          final color = switch (key) {
            'B' => palette.body,
            'P' => palette.patch,
            'T' => palette.tail,
            'E' => _eyeColor,
            _ => palette.body,
          };
          _setPixelSafe(canvas, cx + dx, cy + dy, color);
        }
      }
    }
  }

  void _paintPellets(PixelCanvas canvas) {
    final width = canvas.width;
    final height = canvas.height;
    for (final pellet in _pellets) {
      final cx = _pixel(pellet.x, width);
      final cy = _pixel(pellet.y, height);
      _setPixelSafe(canvas, cx, cy, _pelletColor);
      if (width >= 36) {
        _setPixelSafe(canvas, cx - 1, cy, _pelletGlowColor);
        _setPixelSafe(canvas, cx + 1, cy, _pelletGlowColor);
        _setPixelSafe(canvas, cx, cy - 1, _pelletGlowColor);
        _setPixelSafe(canvas, cx, cy + 1, _pelletGlowColor);
      }
    }
  }

  void _paintRipples(PixelCanvas canvas) {
    final width = canvas.width;
    final height = canvas.height;
    for (final ripple in _ripples) {
      final t = ripple.progress;
      final cx = _pixel(ripple.x, width);
      final cy = _pixel(ripple.y, height);
      final radius = (ripple.radius / pondSize * width).round();
      final outer = _mixRgb(_waterColor, _rippleColor, (1 - t) * 0.85);
      if (radius <= 0) {
        _setPixelSafe(canvas, cx, cy, outer);
        continue;
      }
      canvas.drawCircle(cx, cy, radius, outer, filled: false);
      if (radius >= 4) {
        final inner = _mixRgb(_waterColor, _rippleColor, (1 - t) * 0.45);
        canvas.drawCircle(
          cx,
          cy,
          (radius * 0.62).round(),
          inner,
          filled: false,
        );
      }
    }
  }

  String _headerText(int width) {
    if (width >= 64) {
      return 'KOI  fish ${_fish.length}  pellets ${_pellets.length}  '
          'eaten $_eatenCount  drops $_foodDropCount';
    }
    if (width >= 34) {
      return 'KOI fish ${_fish.length} pellets ${_pellets.length} '
          'eaten $_eatenCount';
    }
    return 'KOI ${_fish.length}';
  }

  String _footerText(int width) {
    if (width >= 38) return 'space food  click feed  q quit';
    if (width >= 22) return 'space feed  q quit';
    return 'q quit';
  }
}

final class _KoiSurface {
  _KoiSurface({
    required this.cellWidth,
    required this.cellHeight,
    required this.canvas,
  });

  final int cellWidth;
  final int cellHeight;
  final PixelCanvas canvas;
}

final class _KoiPalette {
  const _KoiPalette({
    required this.body,
    required this.patch,
    required this.tail,
  });

  final UvRgb body;
  final UvRgb patch;
  final UvRgb tail;
}

const List<_KoiPalette> _koiPalettes = <_KoiPalette>[
  _KoiPalette(
    body: UvRgb(236, 126, 48),
    patch: UvRgb(252, 232, 204),
    tail: UvRgb(214, 96, 36),
  ),
  _KoiPalette(
    body: UvRgb(244, 238, 224),
    patch: UvRgb(214, 58, 44),
    tail: UvRgb(224, 208, 190),
  ),
  _KoiPalette(
    body: UvRgb(232, 184, 68),
    patch: UvRgb(255, 244, 206),
    tail: UvRgb(200, 148, 48),
  ),
  _KoiPalette(
    body: UvRgb(48, 44, 50),
    patch: UvRgb(236, 150, 62),
    tail: UvRgb(38, 34, 40),
  ),
  _KoiPalette(
    body: UvRgb(238, 144, 74),
    patch: UvRgb(52, 46, 52),
    tail: UvRgb(206, 112, 56),
  ),
];

const List<String> _koiSpriteRows = <String>['  PPP ', 'TTBBBE', '  BBB '];

const UvRgb _waterColor = UvRgb(12, 42, 52);
const UvRgb _shadowColor = UvRgb(7, 24, 31);
const UvRgb _rippleColor = UvRgb(166, 222, 228);
const UvRgb _pelletColor = UvRgb(248, 212, 112);
const UvRgb _pelletGlowColor = UvRgb(176, 146, 72);
const UvRgb _eyeColor = UvRgb(20, 16, 18);
const UvRgb _padColor = UvRgb(24, 76, 58);
const UvRgb _padInnerColor = UvRgb(30, 92, 68);

UvRgb _mixRgb(UvRgb a, UvRgb b, double t) {
  final clamped = t.clamp(0.0, 1.0);
  return UvRgb(
    (a.r + (b.r - a.r) * clamped).round(),
    (a.g + (b.g - a.g) * clamped).round(),
    (a.b + (b.b - a.b) * clamped).round(),
  );
}

int _pixel(double world, int pixels) {
  if (pixels <= 1) return 0;
  return (world / KoiPond.pondSize * (pixels - 1)).round().clamp(0, pixels - 1);
}

void _setPixelSafe(PixelCanvas canvas, int x, int y, UvRgb color) {
  if (x < 0 || y < 0 || x >= canvas.width || y >= canvas.height) return;
  canvas.setPixel(x, y, color);
}

String _fmt(double value) => value.toStringAsFixed(6);

const UvStyle _headerStyle = UvStyle(
  fg: UvRgb(255, 214, 130),
  attrs: Attr.bold,
);
const UvStyle _footerStyle = UvStyle(fg: UvRgb(138, 148, 170));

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
