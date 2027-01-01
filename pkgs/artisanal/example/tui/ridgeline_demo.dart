import 'dart:math' as math;
import 'dart:typed_data';

import 'package:artisanal/tui.dart';
import 'package:ultraviolet/ultraviolet.dart' hide Key;

/// Latency histogram ridgelines scrolling back in braille with live stats.
///
/// Run with:
///
/// ```sh
/// dart run example/tui/ridgeline_demo.dart
/// ```
///
/// Follows the upstream `ridgeline.ts` catalogue: a 2×4 braille
/// [PixelCanvas] stacks [RidgelineModel.ridgeCount] latency histogram ridges
/// (one new 8-slices-per-second slice per [sliceIntervalMicros], keeping the
/// newest 34), colours them through [shadeBandCount] latency shade bands, and
/// culls hidden pixels with a per-column horizon buffer while painting ridges
/// front to back. A synthetic latency spike pulses every
/// [spikeIntervalSeconds] seconds (first peak at 5.25 s), and the header shows
/// live p50, p99, and rps derived from the newest slice.
///
/// Space pauses the sweep, `s` cycles simulation speed 1×/2×/4×, `l` toggles
/// filled ridges versus outline layers, and `q`, `esc`, or `ctrl+c` quit.
///
/// The demo follows the earth/radar split: [RidgelineModel] is the headless
/// simulation and painter (no terminal, timer, or wall clock), while
/// [RidgelineDemoModel] is the thin TEA shell that forwards frame ticks and
/// keys and paints the model through a [FrameView].
///
/// ## Slices and determinism
///
/// Each slice is a deterministic function of `(seed, sliceIndex)` computed
/// with lattice hashes, so startup pre-populates 34 historical slices at
/// `t = 0` and the same seed plus tick sequence always produces the same
/// frame. Simulated time is tracked in integer microseconds; [advance] scales
/// elapsed time by the speed multiplier and rebuilds only the latest 34
/// slices, so chunking ticks (one 250 ms tick versus five 50 ms ticks) yields
/// identical state. Each slice mixes a seeded base latency shape (a core bell
/// near 62–74 ms plus body and tail weights across the latency axis) with a
/// higher-latency spike bell curve scaled by the 9 s spike envelope, then
/// derives p50, p99, and rps from the resulting counts.
///
/// ## Rendering
///
/// Ridge heights are quantized to braille dots through [ridgeTopDot] and
/// [ridgeBaselineDot] (all bounded inside the canvas) and painted newest to
/// oldest so each column's horizon culls hidden older pixels. A prebuilt
/// [shadeBandCount]-step palette maps latency bins to colour bands, and the
/// HUD rows frame the view like earth/radar. Measured headless paint at 80×40
/// cells: ~1.1 ms/frame.
Future<void> main() async {
  await runProgram(RidgelineDemoModel(), options: [.fullScreen()]);
}

/// TEA wrapper around the headless [RidgelineModel].
///
/// Frame ticks advance simulated time and slices, keys drive
/// [RidgelineModel.handleKey], and the view paints through
/// [RidgelineModel.paint] into a reused [Canvas] before writing the rendered
/// cells to the frame.
final class RidgelineDemoModel implements Model, FrameTickModel {
  /// Creates the demo, optionally wrapping an existing [ridgeline] model.
  RidgelineDemoModel({RidgelineModel? ridgeline})
    : ridgeline = ridgeline ?? RidgelineModel();

  /// Headless ridgeline model and state.
  final RidgelineModel ridgeline;

  Canvas? _buffer;

  @override
  bool get wantsFrameTicks => !ridgeline.paused;

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    switch (msg) {
      case FrameTickMsg(:final delta):
        ridgeline.advance(delta);
      case final KeyMsg keyMsg:
        if (ridgeline.handleKey(keyMsg)) return (this, Cmd.quit());
      case _:
        break;
    }
    return (this, null);
  }

  @override
  Object view() => FrameView(
    content: ridgeline.fallbackText(),
    windowTitle: 'Artisanal ridgeline demo',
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
    ridgeline.paint(canvas);
    frame.write(canvas.render(trimTrailing: false), target: area, wrap: false);
  }
}

/// One latency histogram slice rendered as a single ridge.
///
/// [counts] holds request counts per latency bin and [density] normalizes them
/// to `[0, 1]` for ridge height. [p50Ms] and [p99Ms] are percentiles in
/// milliseconds over the [binCount] bins spanning `0..maxLatencyMs`; [rps] is
/// the slice's total request count divided by its duration. [startTimeSeconds]
/// is the slice's simulated start time (negative for the pre-populated
/// history), and [spikeEnvelope] is the synthetic spike amplitude in `[0, 1]`.
final class RidgeSlice {
  /// Creates a ridge slice.
  RidgeSlice({
    required this.index,
    required this.startTimeSeconds,
    required this.counts,
    required this.density,
    required this.p50Ms,
    required this.p99Ms,
    required this.rps,
    required this.spikeEnvelope,
  });

  /// Monotonic slice index; the newest slice is the current simulated slice.
  final int index;

  /// Simulated start time of this slice in seconds.
  final double startTimeSeconds;

  /// Request counts per latency bin.
  final Float64List counts;

  /// Normalized ridge heights per latency bin in `[0, 1]`.
  final Float64List density;

  /// Median latency in milliseconds.
  final double p50Ms;

  /// 99th percentile latency in milliseconds.
  final double p99Ms;

  /// Requests per second represented by this slice.
  final double rps;

  /// Synthetic spike envelope in `[0, 1]` for this slice.
  final double spikeEnvelope;

  /// Normalized ridge density at [bin], clamped to `[0, 1]`.
  double densityAt(int bin) => density[bin];
}

/// The headless-constructible ridgeline model and painter.
///
/// Latency slices are deterministic functions of the seed and slice index;
/// all motion comes from injected [Duration] ticks, never a wall clock.
final class RidgelineModel {
  /// Creates the ridgeline model pre-populated with one full screen of
  /// historical slices ending at `t = 0`.
  RidgelineModel({
    this.seed = defaultSeed,
    this.paused = false,
    this.showFill = true,
  }) {
    _slices = List<RidgeSlice>.generate(ridgeCount, (i) {
      final index = i - (ridgeCount - 1);
      return _buildSlice(seed, index);
    });
  }

  /// Default seed for deterministic latency slices.
  static const int defaultSeed = 20260118;

  /// Number of ridges kept on screen (one per slice).
  static const int ridgeCount = 34;

  /// Number of new latency slices generated per simulated second.
  static const int slicesPerSecond = 8;

  /// Duration of one slice in microseconds (125 ms at 8 slices/s).
  static const int sliceIntervalMicros = 1000000 ~/ slicesPerSecond;

  /// Number of colour shade bands mapped across the latency axis.
  static const int shadeBandCount = 14;

  /// Number of latency histogram bins per slice.
  static const int binCount = 40;

  /// Maximum latency in milliseconds covered by the histogram.
  static const double maxLatencyMs = 400;

  /// Width of one latency bin in milliseconds.
  static const double binWidthMs = maxLatencyMs / binCount;

  /// Period of the synthetic latency spike in seconds.
  static const int spikeIntervalSeconds = 9;

  /// First spike pulse offset in seconds after `t = 0`.
  static const double spikeOffsetSeconds = 4.5;

  /// Width of one synthetic spike pulse in seconds.
  static const double spikeWindowSeconds = 1.5;

  /// Slice duration in seconds.
  static const double sliceSeconds = sliceIntervalMicros / 1000000.0;

  /// Base request rate before variation and spikes.
  static const double baseRps = 1000;

  /// Additional request rate at the peak of a latency spike.
  static const double spikeRps = 700;

  /// Count that maps to a normalized ridge density of `1`.
  static const double peakReferenceCount = 26;

  /// Deterministic seed for latency slice shapes and variation.
  final int seed;

  late List<RidgeSlice> _slices;
  int _simMicros = 0;
  int _latestSliceIndex = 0;
  int _speedMultiplier = 1;

  /// Whether simulated time and slice generation are paused.
  bool paused;

  /// Whether ridges are filled down to their baseline (layer toggle).
  bool showFill;

  _RidgeSurface? _surface;

  /// Simulated time in seconds.
  double get simTimeSeconds => _simMicros / 1000000.0;

  /// Current speed multiplier (`1`, `2`, or `4`).
  int get speedMultiplier => _speedMultiplier;

  /// Slice list oldest to newest; always [ridgeCount] entries after startup.
  List<RidgeSlice> get slices => List<RidgeSlice>.unmodifiable(_slices);

  /// Number of ridges currently stored.
  int get sliceCount => _slices.length;

  /// Newest slice at the current simulated time.
  RidgeSlice get currentSlice => _slices.last;

  /// Live p50 latency in milliseconds from [currentSlice].
  double get p50Ms => currentSlice.p50Ms;

  /// Live p99 latency in milliseconds from [currentSlice].
  double get p99Ms => currentSlice.p99Ms;

  /// Live requests per second from [currentSlice].
  double get rps => currentSlice.rps;

  /// Synthetic spike envelope at [timeSeconds], in `[0, 1]`.
  ///
  /// Pulses start at [spikeOffsetSeconds] and repeat every
  /// [spikeIntervalSeconds] seconds with a [spikeWindowSeconds] sine window.
  double spikeEnvelopeAt(double timeSeconds) => _spikeEnvelopeAt(timeSeconds);

  /// Advances simulated time by [elapsed] times [speedMultiplier].
  ///
  /// Paused models ignore the tick. New slices are generated for each crossed
  /// [sliceIntervalMicros], keeping the newest [ridgeCount] slices.
  void advance(Duration elapsed) {
    if (elapsed <= Duration.zero || paused) return;
    _simMicros += elapsed.inMicroseconds * _speedMultiplier;
    _syncSlices();
  }

  /// Toggles pause for simulated time and slice generation.
  void togglePause() {
    paused = !paused;
  }

  /// Toggles filled ridges versus outline layers.
  void toggleLayer() {
    showFill = !showFill;
  }

  /// Cycles the simulation speed multiplier through `1`, `2`, and `4`.
  void cycleSpeed() {
    _speedMultiplier = switch (_speedMultiplier) {
      1 => 2,
      2 => 4,
      _ => 1,
    };
  }

  /// Handles one key event and returns `true` when the app should quit.
  ///
  /// Space pauses, `s` cycles speed, `l` toggles the fill layer, and `q`,
  /// `esc`, and `ctrl+c` quit.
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
    if (_isPlainRune(key, 0x73)) {
      cycleSpeed();
      return false;
    }
    if (_isPlainRune(key, 0x6c)) {
      toggleLayer();
      return false;
    }
    return false;
  }

  /// Plain-text fallback for non-frame renderers.
  String fallbackText() =>
      'RIDGELINE p50 ${p50Ms.round()}ms p99 ${p99Ms.round()}ms '
      'rps ${rps.round()} ${_speedMultiplier}x '
      '${paused ? 'PAUSED' : 'LIVE'} ${showFill ? 'FILL' : 'LINE'}\n'
      'space pause, s speed, l layer, q quit';

  /// Paints the ridgelines and HUD into [screen].
  ///
  /// The view uses a braille [PixelCanvas] cached for the current size. Ridges
  /// are painted newest (front, bottom) to oldest (back, top): a per-column
  /// horizon buffer records the topmost dot painted so far, so older ridges
  /// only paint pixels above the horizon and hidden overlap is culled.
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
    final horizon = surface.horizon;
    horizon.fillRange(0, horizon.length, dotHeight);

    for (var position = _slices.length - 1; position >= 0; position--) {
      final baseline = ridgeBaselineDot(position, dotHeight);
      for (var x = 0; x < dotWidth; x++) {
        final lift = ridgeLiftDot(position, x, dotWidth, dotHeight);
        if (lift <= 0) continue;
        final top = ridgeTopDot(position, x, dotWidth, dotHeight);
        final color = _shadePalette[_shadeBandForColumn(x, dotWidth)];
        if (showFill) {
          final limit = math.min(baseline, horizon[x] - 1);
          if (limit < top) continue;
          for (var y = top; y <= limit; y++) {
            canvas.setPixel(x, y, color);
          }
          if (top < horizon[x]) horizon[x] = top;
        } else {
          if (top >= horizon[x]) continue;
          canvas.setPixel(x, top, color);
          horizon[x] = top;
        }
      }
    }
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

  /// Normalized ridge density at ([column], [dotWidth]) for slice position
  /// [slicePosition] in the current slice list.
  double ridgeDensityAt(int slicePosition, int column, int dotWidth) {
    if (dotWidth <= 0) return 0;
    final slice = _slices[slicePosition];
    final bin = ((column * binCount) / dotWidth).floor().clamp(0, binCount - 1);
    return slice.density[bin];
  }

  /// Baseline dot row for slice position [slicePosition] in a canvas of
  /// [dotHeight] dots.
  ///
  /// Slice position 0 is the oldest (top) ridge and the last position is the
  /// newest (bottom) ridge; the result is always clamped to the canvas.
  int ridgeBaselineDot(int slicePosition, int dotHeight) {
    if (dotHeight <= 0) return 0;
    final spacing = (dotHeight - 1) / (ridgeCount + 1);
    return ((slicePosition + 1) * spacing).round().clamp(0, dotHeight - 1);
  }

  /// Maximum ridge lift in dots for a canvas of [dotHeight] dots.
  int ridgeMaxLiftDots(int dotHeight) {
    if (dotHeight <= 0) return 0;
    final spacing = (dotHeight - 1) / (ridgeCount + 1);
    return math.max(2, (spacing * 2.4).round());
  }

  /// Ridge lift in dots at ([column], [dotWidth]) for slice [slicePosition].
  ///
  /// Lift uses a square-root curve so small tail densities still register at
  /// braille resolution instead of vanishing into the baseline.
  int ridgeLiftDot(int slicePosition, int column, int dotWidth, int dotHeight) {
    final density = ridgeDensityAt(slicePosition, column, dotWidth);
    if (density <= 0) return 0;
    return (math.sqrt(density) * ridgeMaxLiftDots(dotHeight)).round();
  }

  /// Topmost dot row of the ridge at ([column], [dotWidth]), clamped inside a
  /// [dotHeight]-dot canvas.
  int ridgeTopDot(int slicePosition, int column, int dotWidth, int dotHeight) {
    if (dotHeight <= 0) return 0;
    final baseline = ridgeBaselineDot(slicePosition, dotHeight);
    final lift = ridgeLiftDot(slicePosition, column, dotWidth, dotHeight);
    return (baseline - lift).clamp(0, dotHeight - 1);
  }

  _RidgeSurface _surfaceFor(int cellWidth, int cellHeight) {
    final existing = _surface;
    if (existing != null &&
        existing.cellWidth == cellWidth &&
        existing.cellHeight == cellHeight) {
      return existing;
    }
    final pixelWidth = cellWidth * 2;
    final pixelHeight = cellHeight * 4;
    final surface = _RidgeSurface(
      cellWidth: cellWidth,
      cellHeight: cellHeight,
      canvas: PixelCanvas(
        pixelWidth,
        pixelHeight,
        mode: PixelCanvasMode.braille,
      ),
      horizon: Int32List(pixelWidth),
    );
    _surface = surface;
    return surface;
  }

  void _syncSlices() {
    final target = _simMicros ~/ sliceIntervalMicros;
    if (target <= _latestSliceIndex) return;
    if (target - _latestSliceIndex >= ridgeCount) {
      _slices = List<RidgeSlice>.generate(ridgeCount, (i) {
        return _buildSlice(seed, target - ridgeCount + 1 + i);
      });
    } else {
      for (var index = _latestSliceIndex + 1; index <= target; index++) {
        _slices.add(_buildSlice(seed, index));
      }
      while (_slices.length > ridgeCount) {
        _slices.removeAt(0);
      }
    }
    _latestSliceIndex = target;
  }

  String _headerText(int width) {
    final p50 = p50Ms.round();
    final p99 = p99Ms.round();
    final rate = rps.round();
    final speed = '${_speedMultiplier}x';
    final mode = paused ? 'PAUSED' : 'LIVE';
    final layer = showFill ? 'FILL' : 'LINE';
    if (width >= 66) {
      return 'RIDGELINE  p50 ${p50}ms  p99 ${p99}ms  rps $rate  '
          '$speed  $layer  $mode';
    }
    if (width >= 44) {
      return 'RIDGELINE p50 ${p50}ms p99 ${p99}ms rps $rate $speed $layer';
    }
    if (width >= 28) return 'RIDGELINE p50 $p50 p99 $p99 $speed';
    return 'RIDGELINE $speed $mode';
  }

  String _footerText(int width) {
    if (width >= 48) return 'space pause  s speed  l layer  q quit';
    if (width >= 28) return 'space pause  s speed  q quit';
    return 'space  q quit';
  }
}

final class _RidgeSurface {
  _RidgeSurface({
    required this.cellWidth,
    required this.cellHeight,
    required this.canvas,
    required this.horizon,
  });

  final int cellWidth;
  final int cellHeight;
  final PixelCanvas canvas;
  final Int32List horizon;
}

RidgeSlice _buildSlice(int seed, int index) {
  final startSeconds = index * RidgelineModel.sliceSeconds;
  final centerSeconds = startSeconds + RidgelineModel.sliceSeconds / 2;
  final spikeEnvelope = _spikeEnvelopeAt(centerSeconds);
  final variation = 0.85 + 0.3 * _hash01(seed, index, 0);
  final baseMean = 62 + 12 * _hash01(seed, index, 1);
  final baseSigma = 16 + 6 * _hash01(seed, index, 2);
  final bodyMean = 136 + 22 * _hash01(seed, index, 3);
  final bodySigma = 30 + 10 * _hash01(seed, index, 4);
  final tailMean = 220 + 35 * _hash01(seed, index, 5);
  final tailSigma = 34 + 14 * _hash01(seed, index, 6);
  final spikeMean = 268 + 38 * _hash01(seed, index, 7);
  final spikeSigma = 28 + 12 * _hash01(seed, index, 8);

  final baseShape = Float64List(RidgelineModel.binCount);
  final spikeShape = Float64List(RidgelineModel.binCount);
  var baseSum = 0.0;
  var spikeSum = 0.0;
  for (var bin = 0; bin < RidgelineModel.binCount; bin++) {
    final centerMs = (bin + 0.5) * RidgelineModel.binWidthMs;
    final coreZ = (centerMs - baseMean) / baseSigma;
    final bodyZ = (centerMs - bodyMean) / bodySigma;
    final tailZ = (centerMs - tailMean) / tailSigma;
    final spikeZ = (centerMs - spikeMean) / spikeSigma;
    final base =
        0.76 * math.exp(-0.5 * coreZ * coreZ) +
        0.20 * math.exp(-0.5 * bodyZ * bodyZ) +
        0.04 * math.exp(-0.5 * tailZ * tailZ);
    final spike = math.exp(-0.5 * spikeZ * spikeZ);
    baseShape[bin] = base;
    spikeShape[bin] = spike;
    baseSum += base;
    spikeSum += spike;
  }

  final baseTotal =
      RidgelineModel.baseRps * RidgelineModel.sliceSeconds * variation;
  final spikeTotal =
      RidgelineModel.spikeRps *
      RidgelineModel.sliceSeconds *
      spikeEnvelope *
      variation;
  final counts = Float64List(RidgelineModel.binCount);
  final density = Float64List(RidgelineModel.binCount);
  var total = 0.0;
  for (var bin = 0; bin < RidgelineModel.binCount; bin++) {
    final baseCount = baseSum > 0 ? baseTotal * baseShape[bin] / baseSum : 0.0;
    final spikeCount = spikeSum > 0
        ? spikeTotal * spikeShape[bin] / spikeSum
        : 0.0;
    final count = baseCount + spikeCount;
    counts[bin] = count;
    total += count;
    density[bin] = (count / RidgelineModel.peakReferenceCount)
        .clamp(0.0, 1.0)
        .toDouble();
  }
  final p50 = _percentileMs(counts, total, 0.5);
  final p99 = _percentileMs(counts, total, 0.99);
  final rps = total / RidgelineModel.sliceSeconds;
  return RidgeSlice(
    index: index,
    startTimeSeconds: startSeconds,
    counts: counts,
    density: density,
    p50Ms: p50,
    p99Ms: p99,
    rps: rps,
    spikeEnvelope: spikeEnvelope,
  );
}

double _spikeEnvelopeAt(double timeSeconds) {
  var local =
      (timeSeconds - RidgelineModel.spikeOffsetSeconds) %
      RidgelineModel.spikeIntervalSeconds;
  if (local < 0) local += RidgelineModel.spikeIntervalSeconds;
  if (local >= RidgelineModel.spikeWindowSeconds) return 0;
  return math.sin(math.pi * local / RidgelineModel.spikeWindowSeconds);
}

double _percentileMs(Float64List counts, double total, double quantile) {
  if (total <= 0) return 0;
  final target = total * quantile;
  var cumulative = 0.0;
  for (var bin = 0; bin < counts.length; bin++) {
    cumulative += counts[bin];
    if (cumulative >= target) {
      return (bin + 0.5) * RidgelineModel.binWidthMs;
    }
  }
  return RidgelineModel.maxLatencyMs - RidgelineModel.binWidthMs / 2;
}

double _hash01(int x, int y, int salt) {
  var h =
      (x * 0x1f123bb5 + y * 0x5f356495 + salt * 0x6c8e9cf5 + 0x9e3779b9) &
      0xFFFFFFFF;
  h ^= h >> 15;
  h = (h * 0x2c1b3c6d) & 0xFFFFFFFF;
  h ^= h >> 12;
  h = (h * 0x297a2d39) & 0xFFFFFFFF;
  h ^= h >> 15;
  return (h & 0xFFFFFF) / 0xFFFFFF;
}

int _shadeBandForColumn(int column, int dotWidth) {
  final bin = ((column * RidgelineModel.binCount) / dotWidth).floor().clamp(
    0,
    RidgelineModel.binCount - 1,
  );
  return (bin * RidgelineModel.shadeBandCount / RidgelineModel.binCount)
      .floor()
      .clamp(0, RidgelineModel.shadeBandCount - 1);
}

const List<UvRgb> _shadeStops = <UvRgb>[
  UvRgb(28, 72, 132),
  UvRgb(36, 132, 150),
  UvRgb(64, 184, 128),
  UvRgb(152, 210, 96),
  UvRgb(246, 204, 84),
  UvRgb(248, 132, 72),
  UvRgb(236, 68, 88),
];

final List<UvRgb> _shadePalette = _buildShadePalette();

List<UvRgb> _buildShadePalette() {
  final out = <UvRgb>[];
  for (var i = 0; i < RidgelineModel.shadeBandCount; i++) {
    final t = i / (RidgelineModel.shadeBandCount - 1);
    final scaled = t * (_shadeStops.length - 1);
    final segment = math.min(scaled.floor(), _shadeStops.length - 2);
    final local = scaled - segment;
    final a = _shadeStops[segment];
    final b = _shadeStops[segment + 1];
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

const UvStyle _headerStyle = UvStyle(
  fg: UvRgb(150, 220, 245),
  attrs: Attr.bold,
);
const UvStyle _footerStyle = UvStyle(fg: UvRgb(132, 152, 174));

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
