import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:artisanal/tui.dart';
import 'package:ultraviolet/ultraviolet.dart' hide Key, MouseButton;

/// Runtime settings shared by terminal and browser sessions.
List<ProgramOption> programOptions() => [.fullScreen(), .mouseCellMotion()];

/// A deterministic dye-in-fluid simulation rendered through a braille
/// [PixelCanvas].
///
/// Run with:
///
/// ```sh
/// dart run example/tui/fluid_demo.dart
/// ```
///
/// This is the particle-flow interpretation of upstream `fluid.ts`: instead of
/// a grid pressure solver, particles are advected by an analytic, time-varying
/// curl field and leave short dye trails. Three seeded emitter sources inject
/// the three dye families, and left mouse drags stir the flow with a decaying
/// vortex plus a burst of mixed-dye particles.
///
/// `space` pauses, `+`/`=` and `-` step through the speed tiers, `f` or `tab`
/// cycles the field mode (`curl`, `braid`, `shear`), `c` clears the particles,
/// and `q`, `esc`, or `ctrl+c` quit.
///
/// ## Determinism
///
/// All simulation state lives in [FluidModel]. Particles live in a fixed-cap
/// ring-buffer pool: spawns cycle fixed slots, overwriting the active particle
/// in the next slot instead of allocating once the ring is full. Seeded
/// emission parameters
/// come from one `math.Random` stream in a fixed order, and [advance] caps one
/// call at [FluidModel.maxFrameDelta], scales the capped delta by the speed
/// tier, and feeds whole fixed [FluidModel.fixedStep] substeps through an
/// accumulator, so state depends on simulated time and event order rather than
/// frame grouping.
///
/// ## Rendering
///
/// Trails and heads are plotted on a cached 2×4 braille [PixelCanvas] (square
/// dots on ~2:1 terminal cells), reusing the earth/radar/fireworks surface
/// cache pattern. Each dye family has a 10-step glow ramp from a dim base to a
/// near-white highlight, and a deterministic HUD frames the view.
Future<void> main() async {
  await runProgram(FluidDemoModel(), options: programOptions());
}

/// TEA wrapper around the headless [FluidModel].
///
/// Frame ticks advance the simulation, keys drive [FluidModel.handleKey],
/// mouse presses and drags stir the flow through [FluidModel.handleMouse], and
/// the view paints through [FluidModel.paint] into a reused [Canvas] before
/// writing the rendered cells to the frame.
final class FluidDemoModel implements Model, FrameTickModel {
  /// Creates the demo, optionally wrapping an existing [fluid] model.
  FluidDemoModel({FluidModel? fluid}) : fluid = fluid ?? FluidModel();

  /// Headless fluid model and state.
  final FluidModel fluid;

  Canvas? _buffer;

  @override
  bool get wantsFrameTicks => !fluid.paused;

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    switch (msg) {
      case FrameTickMsg(:final delta):
        fluid.advance(delta);
      case final KeyMsg keyMsg:
        if (fluid.handleKey(keyMsg)) return (this, Cmd.quit());
      case final MouseMsg mouseMsg:
        fluid.handleMouse(mouseMsg);
      case _:
        break;
    }
    return (this, null);
  }

  @override
  Object view() => FrameView(
    content: fluid.fallbackText(),
    windowTitle: 'Artisanal fluid demo',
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
    fluid.paint(canvas);
    frame.write(canvas.render(trimTrailing: false), target: area, wrap: false);
  }
}

/// One of the three deterministic dye sources.
///
/// [x] and [y] are normalized content coordinates (`0..1`, y down); [dyeIndex]
/// selects the palette and stays fixed for particles emitted by this source.
final class FluidEmitter {
  /// Creates an emitter at ([x], [y]) for [dyeIndex].
  const FluidEmitter({
    required this.x,
    required this.y,
    required this.dyeIndex,
  });

  /// Normalized horizontal position.
  final double x;

  /// Normalized vertical position (down positive).
  final double y;

  /// Dye palette index.
  final int dyeIndex;
}

/// Fixed-capacity ring of recent normalized positions used for dye trails.
final class FluidTrail {
  /// Creates a trail holding up to [capacity] points.
  FluidTrail({this.capacity = FluidModel.maxTrailPoints})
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

/// One advected dye particle owned by a [FluidModel] pool slot.
///
/// Position and velocity are normalized (`x`, `y` in `0..1`, y down;
/// velocities in normalized units per second). [age] advances with simulated
/// time until [life]; [dyeIndex] selects the palette.
final class FluidParticle {
  /// Creates an inactive particle; [FluidModel] resets pool slots on spawn.
  FluidParticle() : trail = FluidTrail();

  /// Normalized horizontal position.
  double x = 0;

  /// Normalized vertical position (down positive).
  double y = 0;

  /// Horizontal velocity in normalized units per second.
  double vx = 0;

  /// Vertical velocity in normalized units per second.
  double vy = 0;

  /// Total lifetime in simulated seconds.
  double life = 1;

  /// Elapsed lifetime in simulated seconds.
  double age = 0;

  /// Dye palette index.
  int dyeIndex = 0;

  /// Recent positions, oldest first.
  final FluidTrail trail;

  bool _active = false;

  /// Remaining life fraction in `[0, 1]`; `1` at birth, `0` at death.
  double get remaining => (1 - age / life).clamp(0.0, 1.0).toDouble();

  /// Whether the particle is active in the pool and still alive.
  bool get isAlive => _active && age < life;

  void _reset({
    required double x,
    required double y,
    required double vx,
    required double vy,
    required double life,
    required int dyeIndex,
  }) {
    this.x = x;
    this.y = y;
    this.vx = vx;
    this.vy = vy;
    this.life = life;
    age = 0;
    this.dyeIndex = dyeIndex;
    _active = true;
    trail.clear();
    trail.add(x, y);
  }
}

/// A transient pointer vortex that stirs nearby particles.
final class FluidStir {
  /// Creates a vortex at ([x], [y]) with [spin] (`+1` or `-1`).
  FluidStir({
    required this.x,
    required this.y,
    required this.strength,
    required this.life,
    required this.spin,
  });

  /// Normalized horizontal position.
  final double x;

  /// Normalized vertical position (down positive).
  final double y;

  /// Peak swirl strength.
  final double strength;

  /// Total lifetime in simulated seconds.
  final double life;

  /// Rotation direction (`+1` clockwise, `-1` counter-clockwise).
  final int spin;

  /// Elapsed lifetime in simulated seconds.
  double age = 0;

  /// Linear strength decay in `[0, 1]`.
  double get remaining => (1 - age / life).clamp(0.0, 1.0).toDouble();

  /// Whether the stir still affects the field.
  bool get isAlive => age < life;
}

/// The headless-constructible fluid simulation and painter.
///
/// All state lives here so tests can spawn particles, drive [advance], stir,
/// inspect the fixed-cap pool, and paint without a terminal. The model never
/// reads a clock or timer: field time comes from accumulated fixed substeps and
/// random choices come from the seeded stream.
final class FluidModel {
  /// Creates the fluid model.
  ///
  /// [seed] drives emitter placement, emission jitter, lifetimes, and stir
  /// bursts. When [autoEmit] is true each emitter releases a particle every
  /// [emitInterval]. [paused] freezes [advance]. [fieldModeIndex] selects the
  /// initial field and [speedLevelIndex] the initial speed tier.
  FluidModel({
    int seed = defaultSeed,
    this.autoEmit = true,
    this.emitInterval = const Duration(milliseconds: 48),
    this.paused = false,
    int fieldModeIndex = defaultFieldModeIndex,
    int speedLevelIndex = defaultSpeedLevelIndex,
  }) : assert(emitInterval > Duration.zero),
       seed = seed,
       _fieldModeIndex =
           ((fieldModeIndex % fieldModes.length) + fieldModes.length) %
           fieldModes.length,
       _speedLevelIndex = speedLevelIndex.clamp(0, speedLevels.length - 1),
       _random = math.Random(seed),
       _pool = List<FluidParticle>.generate(
         maxParticles,
         (_) => FluidParticle(),
         growable: false,
       ) {
    _emitters = _buildEmitters();
    _emitterAccumulators = List<int>.filled(_emitters.length, 0);
  }

  /// Default seed for the deterministic show.
  static const int defaultSeed = 20260714;

  /// Hard cap on active particles and the size of the ring-buffer pool.
  static const int maxParticles = 720;

  /// Maximum retained trail positions per particle.
  static const int maxTrailPoints = 16;

  /// A trail position is recorded every this many simulation substeps.
  static const int trailSampleStride = 2;

  /// Fixed simulation substep.
  static const Duration fixedStep = Duration(milliseconds: 8);

  /// Maximum simulated input time consumed by one [advance] call.
  static const Duration maxFrameDelta = Duration(milliseconds: 100);

  /// Particle lifetime bounds in simulated seconds.
  static const double minParticleLife = 2.2;
  static const double maxParticleLife = 4.6;

  /// Maximum simultaneous pointer vortices; the oldest is dropped first.
  static const int maxStirs = 8;

  /// Pointer vortex lifetime in simulated seconds.
  static const Duration stirLife = Duration(milliseconds: 1200);

  /// Particles spawned per pointer stir.
  static const int stirSpawnCount = 6;

  /// Vortex falloff radius in normalized content units.
  static const double stirSigma = 0.16;

  /// Speed tiers stepped by `+`/`=` and `-`.
  static const List<double> speedLevels = <double>[0.25, 0.5, 1.0, 2.0, 4.0];

  /// Default index into [speedLevels] (`1.0x`).
  static const int defaultSpeedLevelIndex = 2;

  /// Analytic field modes cycled by `f` or `tab`.
  static const List<String> fieldModes = <String>['curl', 'braid', 'shear'];

  /// Default index into [fieldModes].
  static const int defaultFieldModeIndex = 0;

  /// Seed used by the model's deterministic RNG.
  final int seed;

  /// Whether emitters release particles during [advance].
  final bool autoEmit;

  /// Simulated time between emissions from each emitter.
  final Duration emitInterval;

  /// Whether [advance] ignores ticks.
  bool paused;

  final math.Random _random;
  final List<FluidParticle> _pool;
  late final List<FluidEmitter> _emitters;
  late final List<int> _emitterAccumulators;
  final List<FluidStir> _stirs = <FluidStir>[];

  /// Seeded emitter sources, one per dye family.
  late final UnmodifiableListView<FluidEmitter> emitters =
      UnmodifiableListView<FluidEmitter>(_emitters);

  int _nextSlot = 0;
  int _count = 0;
  int _accumulatorMicros = 0;
  int _stepCounter = 0;
  int _fieldModeIndex;
  int _speedLevelIndex;
  int _spawnCount = 0;
  int _overwriteCount = 0;
  int _totalStirs = 0;
  double _simTime = 0;
  bool _pointerDown = false;

  // Content geometry from the last paint, defaulting to a 80×24 screen's
  // two-row HUD layout so mouse events work before the first paint.
  int _viewOriginX = 0;
  int _viewOriginY = 1;
  int _viewCellWidth = 80;
  int _viewCellHeight = 22;

  _FluidSurface? _surface;

  /// Simulated time advanced through fixed substeps, in seconds.
  double get simTime => _simTime;

  /// Number of active particles (never above [maxParticles]).
  int get particleCount => _count;

  /// Total particles spawned since construction (cumulative).
  int get spawnCount => _spawnCount;

  /// Total spawns that overwrote an active pooled particle.
  int get overwriteCount => _overwriteCount;

  /// Total pointer stirs requested since construction (cumulative).
  int get totalStirs => _totalStirs;

  /// Active pointer vortices.
  int get activeStirCount => _stirs.length;

  /// Active field mode index.
  int get fieldModeIndex => _fieldModeIndex;

  /// Active field mode name.
  String get fieldModeName => fieldModes[_fieldModeIndex];

  /// Active speed tier index.
  int get speedLevelIndex => _speedLevelIndex;

  /// Active speed multiplier.
  double get speed => speedLevels[_speedLevelIndex];

  /// Active particles in ring order, starting at the next slot to overwrite.
  Iterable<FluidParticle> get particles sync* {
    for (var i = 0; i < _pool.length; i++) {
      final particle = _pool[(_nextSlot + i) % _pool.length];
      if (particle._active) yield particle;
    }
  }

  /// The active particle at [index] in ring order.
  FluidParticle particleAt(int index) {
    if (index < 0 || index >= _count) {
      throw RangeError.range(index, 0, _count - 1, 'index');
    }
    var seen = 0;
    for (var i = 0; i < _pool.length; i++) {
      final particle = _pool[(_nextSlot + i) % _pool.length];
      if (!particle._active) continue;
      if (seen == index) return particle;
      seen++;
    }
    throw StateError('particle pool accounting is inconsistent');
  }

  /// Spawns a particle at normalized ([x], [y]) with initial ([vx], [vy]).
  ///
  /// Coordinates are clamped to `0..1`. Spawns take the next fixed ring slot;
  /// if that slot is active it is overwritten, so [particleCount] never
  /// exceeds [maxParticles]. The particle's lifetime is drawn from the seeded
  /// stream.
  FluidParticle spawnAt(
    double x,
    double y, {
    int dyeIndex = 0,
    double vx = 0,
    double vy = 0,
  }) {
    final particle = _pool[_nextSlot];
    _nextSlot = (_nextSlot + 1) % _pool.length;
    if (particle._active) {
      _overwriteCount++;
    } else {
      _count++;
    }
    final life =
        minParticleLife +
        _random.nextDouble() * (maxParticleLife - minParticleLife);
    particle._reset(
      x: x.clamp(0.0, 1.0).toDouble(),
      y: y.clamp(0.0, 1.0).toDouble(),
      vx: vx,
      vy: vy,
      life: life,
      dyeIndex:
          ((dyeIndex % _dyePalettes.length) + _dyePalettes.length) %
          _dyePalettes.length,
    );
    _spawnCount++;
    return particle;
  }

  /// Adds a decaying pointer vortex at normalized ([x], [y]) and injects a
  /// seeded burst of [stirSpawnCount] mixed-dye particles around it.
  void stirAt(double x, double y) {
    final sx = x.clamp(0.0, 1.0).toDouble();
    final sy = y.clamp(0.0, 1.0).toDouble();
    final spin = _random.nextBool() ? 1 : -1;
    _stirs.add(
      FluidStir(
        x: sx,
        y: sy,
        strength: 0.55,
        life: stirLife.inMicroseconds / 1000000.0,
        spin: spin,
      ),
    );
    if (_stirs.length > maxStirs) {
      _stirs.removeAt(0);
    }
    _totalStirs++;
    for (var i = 0; i < stirSpawnCount; i++) {
      final angle = _random.nextDouble() * 2 * math.pi;
      final speed = 0.02 + _random.nextDouble() * 0.045;
      final jitterX = (_random.nextDouble() - 0.5) * 0.05;
      final jitterY = (_random.nextDouble() - 0.5) * 0.05;
      final dyeIndex = _random.nextInt(_dyePalettes.length);
      spawnAt(
        sx + jitterX,
        sy + jitterY,
        dyeIndex: dyeIndex,
        vx: math.cos(angle) * speed,
        vy: math.sin(angle) * speed,
      );
    }
  }

  /// Removes all particles and vortexes and resets emission timing.
  void clear() {
    for (final particle in _pool) {
      particle._active = false;
    }
    _count = 0;
    _nextSlot = 0;
    _stirs.clear();
    _emitterAccumulators.fillRange(0, _emitterAccumulators.length, 0);
    _pointerDown = false;
  }

  /// Advances the simulation by [elapsed] through capped fixed substeps.
  ///
  /// Paused models ignore ticks entirely. One call consumes at most
  /// [maxFrameDelta], scales the capped input by [speed], accumulates it, and
  /// runs whole [fixedStep] steps. While the accumulator is below one step,
  /// nothing changes (not even [simTime]).
  void advance(Duration elapsed) {
    if (elapsed <= Duration.zero || paused) return;
    final cappedMicros = math.min(
      elapsed.inMicroseconds,
      maxFrameDelta.inMicroseconds,
    );
    _accumulatorMicros += (cappedMicros * speed).round();
    final stepMicros = fixedStep.inMicroseconds;
    while (_accumulatorMicros >= stepMicros) {
      _accumulatorMicros -= stepMicros;
      _step(stepMicros / 1000000.0, stepMicros);
    }
  }

  /// Toggles pause; paused models ignore [advance].
  void togglePause() {
    paused = !paused;
  }

  /// Selects field mode [index], wrapping around [fieldModes].
  void selectFieldMode(int index) {
    _fieldModeIndex =
        ((index % fieldModes.length) + fieldModes.length) % fieldModes.length;
  }

  /// Advances to the next (or previous) field mode.
  void cycleField({bool reverse = false}) {
    selectFieldMode(_fieldModeIndex + (reverse ? -1 : 1));
  }

  /// Selects speed tier [index], clamped to the available tiers.
  void selectSpeedLevel(int index) {
    _speedLevelIndex = index.clamp(0, speedLevels.length - 1);
  }

  /// Steps up one speed tier.
  void speedUp() => selectSpeedLevel(_speedLevelIndex + 1);

  /// Steps down one speed tier.
  void speedDown() => selectSpeedLevel(_speedLevelIndex - 1);

  /// Handles one key event and returns `true` when the app should quit.
  ///
  /// `space` toggles pause, `f`/`tab` cycle the field mode, `+`/`=`/`-` change
  /// speed, `c` clears the flow, and `q`, `esc`, and `ctrl+c` quit.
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
    if (key.type == KeyType.tab || _isPlainRune(key, 0x66)) {
      cycleField();
      return false;
    }
    if (_isPlainRune(key, 0x2b) || _isPlainRune(key, 0x3d)) {
      speedUp();
      return false;
    }
    if (_isPlainRune(key, 0x2d)) {
      speedDown();
      return false;
    }
    if (_isPlainRune(key, 0x63)) {
      clear();
      return false;
    }
    return false;
  }

  /// Handles mouse press/drag/release events by stirring at the pointer.
  ///
  /// Left presses start a drag and stir immediately; motion while dragging (or
  /// carrying the left button) stirs again; release ends the drag. Events in
  /// the HUD rows outside the painted content are ignored.
  void handleMouse(MouseMsg msg) {
    switch (msg.action) {
      case MouseAction.press:
        if (msg.button != MouseButton.left) return;
        if (!_stirFromCell(msg.x, msg.y)) return;
        _pointerDown = true;
      case MouseAction.motion:
        if (!_pointerDown && msg.button != MouseButton.left) return;
        if (!_stirFromCell(msg.x, msg.y)) return;
        _pointerDown = true;
      case MouseAction.release:
        if (msg.button == MouseButton.left) _pointerDown = false;
      case MouseAction.wheel:
        break;
    }
  }

  bool _stirFromCell(int cellX, int cellY) {
    final localX = cellX - _viewOriginX;
    final localY = cellY - _viewOriginY;
    if (localX < 0 ||
        localY < 0 ||
        localX >= _viewCellWidth ||
        localY >= _viewCellHeight) {
      return false;
    }
    final nx = (localX + 0.5) / _viewCellWidth;
    final ny = (localY + 0.5) / _viewCellHeight;
    stirAt(nx, ny);
    return true;
  }

  /// Plain-text fallback for non-frame renderers.
  String fallbackText() =>
      'FLUID particles $_count field $fieldModeName speed ${_speedLabel()}'
      '${paused ? ' PAUSED' : ''}\n'
      'space pause, +/- speed, f mode, c clear, drag stirs, q quit';

  /// Paints the dye trails, emitters, and HUD into [screen].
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
    _viewOriginX = view.minX;
    _viewOriginY = view.minY;
    _viewCellWidth = view.width;
    _viewCellHeight = view.height;
    final surface = _surfaceFor(view.width, view.height);
    final canvas = surface.canvas;
    canvas.clear();
    _paintParticles(canvas);
    _paintEmitters(canvas);
    canvas.draw(screen, view);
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

  _FluidSurface _surfaceFor(int cellWidth, int cellHeight) {
    final existing = _surface;
    if (existing != null &&
        existing.cellWidth == cellWidth &&
        existing.cellHeight == cellHeight) {
      return existing;
    }
    final surface = _FluidSurface(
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

  void _step(double dt, int stepMicros) {
    _simTime += dt;
    _stepCounter++;
    if (autoEmit) {
      final intervalMicros = emitInterval.inMicroseconds;
      for (var i = 0; i < _emitters.length; i++) {
        var accumulated = _emitterAccumulators[i] + stepMicros;
        while (accumulated >= intervalMicros) {
          accumulated -= intervalMicros;
          _emit(i);
        }
        _emitterAccumulators[i] = accumulated;
      }
    }
    for (var i = _stirs.length - 1; i >= 0; i--) {
      final stir = _stirs[i];
      stir.age += dt;
      if (!stir.isAlive) _stirs.removeAt(i);
    }
    final time = _simTime;
    for (final particle in _pool) {
      if (!particle._active) continue;
      final (u0, v0) = _fieldAt(particle.x, particle.y, time);
      final midX = particle.x + u0 * dt * 0.5;
      final midY = particle.y + v0 * dt * 0.5;
      final (u1, v1) = _fieldAt(midX, midY, time + dt * 0.5);
      particle.vx = u1;
      particle.vy = v1;
      particle.x = _wrap01(particle.x + u1 * dt);
      particle.y = _wrap01(particle.y + v1 * dt);
      particle.age += dt;
      if (_stepCounter % trailSampleStride == 0) {
        particle.trail.add(particle.x, particle.y);
      }
      if (!particle.isAlive) {
        particle._active = false;
        _count--;
      }
    }
  }

  void _emit(int emitterIndex) {
    final emitter = _emitters[emitterIndex];
    final jitterX = (_random.nextDouble() - 0.5) * 0.036;
    final jitterY = (_random.nextDouble() - 0.5) * 0.052;
    final angle = _random.nextDouble() * 2 * math.pi;
    final speed = 0.012 + _random.nextDouble() * 0.03;
    spawnAt(
      emitter.x + jitterX,
      emitter.y + jitterY,
      dyeIndex: emitter.dyeIndex,
      vx: math.cos(angle) * speed,
      vy: math.sin(angle) * speed,
    );
  }

  List<FluidEmitter> _buildEmitters() {
    const baseXs = <double>[0.18, 0.5, 0.82];
    const baseYs = <double>[0.36, 0.68, 0.44];
    final out = <FluidEmitter>[];
    for (var i = 0; i < baseXs.length; i++) {
      final dx = (_random.nextDouble() - 0.5) * 0.11;
      final dy = (_random.nextDouble() - 0.5) * 0.16;
      out.add(
        FluidEmitter(
          x: (baseXs[i] + dx).clamp(0.08, 0.92).toDouble(),
          y: (baseYs[i] + dy).clamp(0.12, 0.88).toDouble(),
          dyeIndex: i,
        ),
      );
    }
    return out;
  }

  (double, double) _fieldAt(double x, double y, double t) {
    const twoPi = 2 * math.pi;
    double u;
    double v;
    switch (_fieldModeIndex) {
      case 0: // curl: single aspect-biased(2:1) cellular wave
        const amplitude = 0.030;
        const p = twoPi * 2;
        const q = twoPi;
        final a = p * x + t * 0.85;
        final b = q * y - t * 0.65;
        u = amplitude * q * math.sin(a) * math.cos(b);
        v = -amplitude * p * math.cos(a) * math.sin(b);
      case 1: // braid: counter-tilted cells of two wave numbers
        const a1 = 0.022;
        const a2 = 0.014;
        const p1 = twoPi * 2;
        const q1 = twoPi;
        final aA = p1 * x + t * 1.05;
        final bA = q1 * y - t * 0.75;
        final p2 = twoPi;
        const q2 = twoPi * 2;
        final aB = p2 * x - t * 0.85;
        final bB = q2 * y + t * 0.95;
        u =
            a1 * q1 * math.sin(aA) * math.cos(bA) +
            a2 * q2 * math.sin(aB) * math.cos(bB);
        v =
            -a1 * p1 * math.cos(aA) * math.sin(bA) -
            a2 * p2 * math.cos(aB) * math.sin(bB);
      default: // shear: crossing banded jets
        const uAmp = 0.022;
        const vAmp = 0.018;
        u = uAmp * twoPi * 2 * math.cos(twoPi * 2 * y + t * 1.1);
        v = -vAmp * twoPi * 2 * math.cos(twoPi * 2 * x - t * 0.9);
    }
    for (final stir in _stirs) {
      var dx = x - stir.x;
      var dy = y - stir.y;
      if (dx > 0.5) {
        dx -= 1;
      } else if (dx < -0.5) {
        dx += 1;
      }
      if (dy > 0.5) {
        dy -= 1;
      } else if (dy < -0.5) {
        dy += 1;
      }
      final remaining = stir.remaining;
      if (remaining <= 0) continue;
      final r2 = dx * dx + dy * dy;
      final falloff = math.exp(-r2 / (2 * stirSigma * stirSigma));
      final swirl = stir.spin * stir.strength * remaining * 2.4 * falloff;
      u += -dy * swirl;
      v += dx * swirl;
    }
    return (u, v);
  }

  void _paintParticles(PixelCanvas canvas) {
    final width = canvas.width;
    final height = canvas.height;
    if (width == 0 || height == 0) return;
    final maxLevel = _dyePalettes.first.length - 1;
    for (var p = 0; p < _pool.length; p++) {
      final particle = _pool[(_nextSlot + p) % _pool.length];
      if (!particle._active) continue;
      final palette = _dyePalettes[particle.dyeIndex];
      final trail = particle.trail;
      final remaining = particle.remaining;
      var hasPrevious = false;
      var previousX = 0;
      var previousY = 0;
      for (var i = 0; i < trail.length; i++) {
        final fade = remaining * (i + 1) / trail.length;
        final level = (fade * maxLevel).round().clamp(0, maxLevel);
        final px = _pixelX(trail.xAt(i), width);
        final py = _pixelY(trail.yAt(i), height);
        if (hasPrevious &&
            (px - previousX).abs() < width ~/ 2 &&
            (py - previousY).abs() < height ~/ 2) {
          canvas.drawLine(previousX, previousY, px, py, palette[level]);
        } else {
          canvas.setPixel(px, py, palette[level]);
        }
        hasPrevious = true;
        previousX = px;
        previousY = py;
      }
      final headLevel = (remaining * maxLevel).round().clamp(0, maxLevel);
      canvas.setPixel(
        _pixelX(particle.x, width),
        _pixelY(particle.y, height),
        palette[headLevel],
      );
    }
  }

  void _paintEmitters(PixelCanvas canvas) {
    for (final emitter in _emitters) {
      final palette = _dyePalettes[emitter.dyeIndex];
      final px = _pixelX(emitter.x, canvas.width);
      final py = _pixelY(emitter.y, canvas.height);
      canvas.drawCircle(px, py, 1, palette[1]);
      canvas.setPixel(px, py, palette[_dyeMaxLevel]);
    }
  }

  String _headerText(int width) {
    final state = paused ? 'PAUSED' : 'FLOW';
    if (width >= 68) {
      return 'FLUID  particles $_count  field $fieldModeName  speed '
          '${_speedLabel()}  $state';
    }
    if (width >= 40) {
      return 'FLUID $_count  $fieldModeName ${_speedLabel()}  $state';
    }
    return 'FLUID $_count';
  }

  String _footerText(int width) {
    if (width >= 64) {
      return 'space pause  +/- speed  f field  c clear  drag stir  q quit';
    }
    if (width >= 34) return 'space  +/-  f  c  drag  q quit';
    if (width >= 18) return 'space f q quit';
    return 'q quit';
  }

  String _speedLabel() {
    final value = speed;
    if (value == value.roundToDouble()) return '${value.toInt()}x';
    return '${value}x';
  }
}

final class _FluidSurface {
  _FluidSurface({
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
  return (y * (height - 1)).round();
}

double _wrap01(double value) {
  final wrapped = value - value.floorToDouble();
  if (wrapped >= 1) return 0;
  if (wrapped < 0) return 0;
  return wrapped;
}

int _mix(int a, int b, double t) =>
    (a + (b - a) * t).round().clamp(0, 255).toInt();

const int _dyePaletteSteps = 10;
const int _dyeMaxLevel = _dyePaletteSteps - 1;
const List<UvRgb> _dyeBases = <UvRgb>[
  UvRgb(64, 224, 255),
  UvRgb(255, 86, 190),
  UvRgb(255, 196, 86),
];

final List<List<UvRgb>> _dyePalettes = List<List<UvRgb>>.unmodifiable(
  _dyeBases.map(_buildDyePalette),
);

List<UvRgb> _buildDyePalette(UvRgb base) {
  final out = <UvRgb>[];
  for (var i = 0; i < _dyePaletteSteps; i++) {
    final t = i / (_dyePaletteSteps - 1);
    if (t < 0.65) {
      final local = t / 0.65;
      out.add(
        UvRgb(
          _mix((base.r * 0.10).round(), base.r, local),
          _mix((base.g * 0.10).round(), base.g, local),
          _mix((base.b * 0.10).round(), base.b, local),
        ),
      );
    } else {
      final local = (t - 0.65) / 0.35 * 0.8;
      out.add(
        UvRgb(
          _mix(base.r, 255, local),
          _mix(base.g, 250, local),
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
