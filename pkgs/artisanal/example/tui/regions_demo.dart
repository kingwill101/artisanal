import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:artisanal/tui.dart';
import 'package:ultraviolet/ultraviolet.dart' hide Key;

/// A choropleth-style region map over a coarse seeded Voronoi grid.
///
/// Run with:
///
/// ```sh
/// dart run example/tui/regions_demo.dart
/// ```
///
/// Arrow keys or `h`/`j`/`k`/`l` move the inspected cell, `space` pauses or
/// resumes metric evolution, and `q`, `esc`, or `ctrl+c` quit. The selected
/// cell's region, metric, and neighbor count appear in the detail panel and
/// header.
///
/// The demo follows the ember-lite/earth/radar split: [RegionsModel] is the
/// headless simulation and painter (no terminal, timer, or wall clock), while
/// [RegionsDemoModel] is the thin TEA shell that forwards frame ticks and keys
/// and paints through a [FrameView].
///
/// ## Region assignment
///
/// A fixed [RegionsModel.gridColumns] × [RegionsModel.gridRows] grid is
/// partitioned by a seeded 3×3 jittered-lattice Voronoi diagram: 9 seed points
/// sit near the centres of a 3×3 lattice with seeded jitter, and each cell
/// centre is assigned to its nearest seed (Euclidean distance in normalized
/// `u, v` map space; ties go to the lower region id). Assignment is a pure
/// function of the seed points and never changes as metrics tick, so a cell's
/// region is stable for the lifetime of the model.
///
/// ## Metric evolution
///
/// Each region owns a metric in `[0, 1]` seeded at construction and updated by
/// a bounded random walk every [RegionsModel.sampleInterval] of simulated
/// time: `metric += noise + pull * (0.5 - metric)`, with `noise` uniform in
/// `[-walkStep, walkStep]` from the model's seeded RNG, then clamped to
/// `[0, 1]`. [RegionsModel.advance] consumes whole intervals into bounded
/// samples per tick; while paused nothing evolves.
///
/// ## Rendering
///
/// Painting follows earth's quantized palette-lerp approach: a 24-step
/// sequential palette maps metric to a colour ramp, and prebuilt background
/// [Cell] templates paint the coarse map through Canvas cells (earth/radar
/// use braille [PixelCanvas] dots for point samples; a choropleth fills cells,
/// so cell backgrounds avoid wasting braille resolution on solid regions).
/// The inspected cell is highlighted, the sidebar lists region detail, and a
/// swatch legend sits above the footer. Measured headless paint at 80×40
/// cells: ~0.1 ms/frame.
Future<void> main() async {
  await runProgram(RegionsDemoModel(), options: [.fullScreen()]);
}

/// TEA wrapper around the headless [RegionsModel].
///
/// Frame ticks advance metric evolution, keys drive
/// [RegionsModel.handleKey], and the view paints through [RegionsModel.paint]
/// into a reused [Canvas] before writing the rendered cells to the frame.
final class RegionsDemoModel implements Model, FrameTickModel {
  /// Creates the demo, optionally wrapping an existing [regions] model.
  RegionsDemoModel({RegionsModel? regions})
    : regions = regions ?? RegionsModel();

  /// Headless region map model and state.
  final RegionsModel regions;

  Canvas? _buffer;

  @override
  bool get wantsFrameTicks => !regions.paused;

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    switch (msg) {
      case FrameTickMsg(:final delta):
        regions.advance(delta);
      case final KeyMsg keyMsg:
        if (regions.handleKey(keyMsg)) return (this, Cmd.quit());
      case _:
        break;
    }
    return (this, null);
  }

  @override
  Object view() => FrameView(
    content: regions.fallbackText(),
    windowTitle: 'Artisanal regions demo',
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
    regions.paint(canvas);
    frame.write(canvas.render(trimTrailing: false), target: area, wrap: false);
  }
}

/// One Voronoi region with its fixed seed point and evolving metric.
final class Region {
  /// Creates a region at ([seedU], [seedV]) with initial [metric].
  Region({
    required this.id,
    required this.seedU,
    required this.seedV,
    required this.metric,
  });

  /// Zero-based region id, `0..regionCount - 1`.
  final int id;

  /// Normalized horizontal seed coordinate in `[0, 1]`.
  final double seedU;

  /// Normalized vertical seed coordinate in `[0, 1]` (top to bottom).
  final double seedV;

  /// Current metric in `[0, 1]`.
  double metric;

  /// Single-letter region label (`A`, `B`, …).
  String get label => String.fromCharCode(0x41 + id);
}

/// The headless-constructible region map model and painter.
///
/// Voronoi assignments, metric evolution, cursor state, and detail queries all
/// live here so tests can drive [advance] and [handleKey] without a terminal.
final class RegionsModel {
  /// Creates the region map model.
  ///
  /// [seed] determines the jittered seed points, initial metrics, and the
  /// random-walk stream. [sampleInterval] is the simulated time between
  /// metric steps.
  RegionsModel({
    int seed = defaultSeed,
    this.paused = false,
    this.sampleInterval = const Duration(milliseconds: 600),
  }) : assert(sampleInterval > Duration.zero),
       seed = seed,
       _random = math.Random(seed) {
    _buildRegions();
    _buildAssignments();
  }

  /// Default seed for deterministic regions and metrics.
  static const int defaultSeed = 1729;

  /// Logical map grid width in cells.
  static const int gridColumns = 48;

  /// Logical map grid height in cells.
  static const int gridRows = 20;

  /// Number of Voronoi regions (3×3 jittered lattice).
  static const int regionCount = 9;

  /// Metric random-walk step bound per sample interval.
  static const double walkStep = 0.035;

  /// Pull of each metric toward 0.5 per sample interval.
  static const double meanPull = 0.04;

  /// Minimum metric value.
  static const double minMetric = 0.0;

  /// Maximum metric value.
  static const double maxMetric = 1.0;

  /// Maximum metric samples consumed by one [advance] call.
  static const int maxSamplesPerTick = 64;

  /// Seed used for region placement, initial metrics, and evolution.
  final int seed;

  /// Simulated time between metric evolution samples.
  final Duration sampleInterval;

  final math.Random _random;
  final List<Region> _regions = <Region>[];
  late final Uint8List _cellRegions;
  late final Uint8List _neighborCounts;
  late final Int32List _regionCellCounts;
  late final Uint8List _metricLevels = Uint8List(regionCount);

  /// Regions in id order.
  late final UnmodifiableListView<Region> regions =
      UnmodifiableListView<Region>(_regions);

  Duration _pending = Duration.zero;
  int _sampleCount = 0;
  int _cursorColumn = gridColumns ~/ 2;
  int _cursorRow = gridRows ~/ 2;

  /// Whether metric evolution is paused.
  bool paused;

  /// Number of metric evolution samples applied so far.
  int get sampleCount => _sampleCount;

  /// Inspected map cell column in `0..gridColumns - 1`.
  int get cursorColumn => _cursorColumn;

  /// Inspected map cell row in `0..gridRows - 1`.
  int get cursorRow => _cursorRow;

  /// Region id under the cursor.
  int get selectedRegion => regionAt(_cursorColumn, _cursorRow);

  /// Region under the cursor.
  Region get selectedRegionInfo => _regions[selectedRegion];

  /// Current metric of the region under the cursor.
  double get selectedMetric => _regions[selectedRegion].metric;

  /// Number of distinct regions sharing a cell edge with the selected region.
  int get selectedNeighborCount => _neighborCounts[selectedRegion];

  /// Region id at logical grid cell ([column], [row]).
  ///
  /// This is a pure lookup into the seeded Voronoi assignment and is stable
  /// across ticks.
  int regionAt(int column, int row) {
    if (column < 0 || column >= gridColumns || row < 0 || row >= gridRows) {
      throw RangeError('cell ($column, $row) outside ${gridColumns}x$gridRows');
    }
    return _cellRegions[row * gridColumns + column];
  }

  /// Nearest-region id for normalized map coordinates ([u], [v]).
  ///
  /// Distances are Euclidean in normalized space; ties go to the lower region
  /// id. This is the pure assignment function behind [regionAt].
  int regionAtNormalized(double u, double v) {
    final clampedU = u.clamp(0.0, 1.0).toDouble();
    final clampedV = v.clamp(0.0, 1.0).toDouble();
    var bestId = 0;
    var bestDistance = double.infinity;
    for (final region in _regions) {
      final du = clampedU - region.seedU;
      final dv = clampedV - region.seedV;
      final distance = du * du + dv * dv;
      if (distance < bestDistance) {
        bestDistance = distance;
        bestId = region.id;
      }
    }
    return bestId;
  }

  /// Number of distinct regions sharing a cell edge with [regionId].
  int neighborCount(int regionId) => _neighborCounts[regionId];

  /// Number of logical grid cells assigned to [regionId].
  int cellCount(int regionId) => _regionCellCounts[regionId];

  /// Region with the given [regionId].
  Region region(int regionId) => _regions[regionId];

  /// Moves the inspected cell by ([deltaColumn], [deltaRow]), clamped to the
  /// grid bounds.
  void moveCursor(int deltaColumn, int deltaRow) {
    _cursorColumn = (_cursorColumn + deltaColumn).clamp(0, gridColumns - 1);
    _cursorRow = (_cursorRow + deltaRow).clamp(0, gridRows - 1);
  }

  /// Toggles metric evolution pause.
  void togglePause() {
    paused = !paused;
  }

  /// Advances metric evolution by [elapsed].
  ///
  /// Paused models ignore the tick. Whole [sampleInterval]s accumulated in
  /// [elapsed] apply one random-walk sample per region, capped at
  /// [maxSamplesPerTick] samples per call (leftover whole intervals are
  /// dropped when the cap is hit).
  void advance(Duration elapsed) {
    if (paused || elapsed <= Duration.zero) return;
    _pending += elapsed;
    var samples = 0;
    while (_pending >= sampleInterval && samples < maxSamplesPerTick) {
      _pending -= sampleInterval;
      _evolveMetrics();
      _sampleCount++;
      samples++;
    }
    if (samples == maxSamplesPerTick && _pending >= sampleInterval) {
      _pending = Duration.zero;
    }
  }

  /// Handles one key event and returns `true` when the app should quit.
  ///
  /// Arrows and `h`/`j`/`k`/`l` move the cursor, space toggles pause, and `q`,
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
    switch (key.type) {
      case KeyType.left:
        moveCursor(-1, 0);
        return false;
      case KeyType.right:
        moveCursor(1, 0);
        return false;
      case KeyType.up:
        moveCursor(0, -1);
        return false;
      case KeyType.down:
        moveCursor(0, 1);
        return false;
      default:
        break;
    }
    if (_isPlainRune(key, 0x68)) {
      moveCursor(-1, 0);
    } else if (_isPlainRune(key, 0x6a)) {
      moveCursor(0, 1);
    } else if (_isPlainRune(key, 0x6b)) {
      moveCursor(0, -1);
    } else if (_isPlainRune(key, 0x6c)) {
      moveCursor(1, 0);
    }
    return false;
  }

  /// Plain-text fallback for non-frame renderers.
  String fallbackText() {
    final selected = selectedRegionInfo;
    return 'REGIONS ${paused ? 'PAUSED' : 'LIVE'} seed $seed '
        'sel ${selected.label} metric ${selected.metric.toStringAsFixed(2)} '
        'neighbors $selectedNeighborCount '
        'cursor ($_cursorColumn, $_cursorRow)\n'
        'arrows/jk move, space pause, q quit';
  }

  /// Paints the map, cursor highlight, sidebar, legend, and HUD into [screen].
  void paint(Screen screen) {
    final bounds = screen.bounds();
    if (bounds.isEmpty) return;
    if (bounds.height < 4) {
      _paintMap(screen, bounds);
      return;
    }
    final showLegend = bounds.height >= 8 && bounds.width >= 16;
    final headerY = bounds.minY;
    final footerY = bounds.maxY - 1;
    final legendY = showLegend ? footerY - 1 : -1;
    final bodyTop = headerY + 1;
    final bodyBottom = showLegend ? footerY - 1 : footerY;
    final bodyHeight = bodyBottom - bodyTop;
    if (bodyHeight <= 0) {
      _paintMap(screen, bounds);
      return;
    }
    const sidebarWidth = 22;
    const sidebarGap = 1;
    final hasSidebar = bounds.width >= 64;
    final mapWidth = hasSidebar
        ? bounds.width - sidebarWidth - sidebarGap
        : bounds.width;
    final mapArea = rect(bounds.minX, bodyTop, mapWidth, bodyHeight);
    _paintMap(screen, mapArea);
    if (hasSidebar) {
      final sidebar = rect(
        bounds.minX + mapWidth + sidebarGap,
        bodyTop,
        sidebarWidth,
        bodyHeight,
      );
      _paintSidebar(screen, sidebar);
    }
    if (showLegend) _paintLegend(screen, bounds, legendY);
    _writeCenteredLine(
      screen,
      bounds,
      headerY,
      _headerText(bounds.width),
      _headerStyle,
    );
    _writeCenteredLine(
      screen,
      bounds,
      footerY,
      _footerText(bounds.width),
      _footerStyle,
    );
  }

  void _buildRegions() {
    const latticeColumns = 3;
    const latticeRows = 3;
    const jitter = 0.17;
    for (var gy = 0; gy < latticeRows; gy++) {
      for (var gx = 0; gx < latticeColumns; gx++) {
        final id = gy * latticeColumns + gx;
        final baseU = (gx + 0.5) / latticeColumns;
        final baseV = (gy + 0.5) / latticeRows;
        final seedU = (baseU + (_random.nextDouble() - 0.5) * jitter)
            .clamp(0.04, 0.96)
            .toDouble();
        final seedV = (baseV + (_random.nextDouble() - 0.5) * jitter)
            .clamp(0.04, 0.96)
            .toDouble();
        final metric = 0.18 + _random.nextDouble() * 0.64;
        _regions.add(
          Region(id: id, seedU: seedU, seedV: seedV, metric: metric),
        );
      }
    }
  }

  void _buildAssignments() {
    _cellRegions = Uint8List(gridColumns * gridRows);
    _neighborCounts = Uint8List(regionCount);
    _regionCellCounts = Int32List(regionCount);
    final adjacency = List<Set<int>>.generate(regionCount, (_) => <int>{});
    for (var row = 0; row < gridRows; row++) {
      final v = (row + 0.5) / gridRows;
      for (var column = 0; column < gridColumns; column++) {
        final u = (column + 0.5) / gridColumns;
        final regionId = regionAtNormalized(u, v);
        _cellRegions[row * gridColumns + column] = regionId;
        _regionCellCounts[regionId]++;
        if (column + 1 < gridColumns) {
          final right = regionAtNormalized((column + 1.5) / gridColumns, v);
          if (right != regionId) {
            adjacency[regionId].add(right);
            adjacency[right].add(regionId);
          }
        }
        if (row + 1 < gridRows) {
          final below = regionAtNormalized(u, (row + 1.5) / gridRows);
          if (below != regionId) {
            adjacency[regionId].add(below);
            adjacency[below].add(regionId);
          }
        }
      }
    }
    for (var id = 0; id < regionCount; id++) {
      _neighborCounts[id] = adjacency[id].length;
    }
  }

  void _evolveMetrics() {
    for (final region in _regions) {
      final noise = (_random.nextDouble() - 0.5) * 2 * walkStep;
      final pull = (0.5 - region.metric) * meanPull;
      region.metric = (region.metric + noise + pull)
          .clamp(minMetric, maxMetric)
          .toDouble();
    }
  }

  void _paintMap(Screen screen, Rectangle area) {
    if (area.width <= 0 || area.height <= 0) return;
    for (final region in _regions) {
      final normalized = (region.metric - minMetric) / (maxMetric - minMetric);
      _metricLevels[region.id] = (normalized * (_metricPalette.length - 1))
          .round()
          .clamp(0, _metricPalette.length - 1);
    }
    for (var cy = 0; cy < area.height; cy++) {
      final gridRow = (cy * gridRows ~/ area.height).clamp(0, gridRows - 1);
      for (var cx = 0; cx < area.width; cx++) {
        final gridColumn = (cx * gridColumns ~/ area.width).clamp(
          0,
          gridColumns - 1,
        );
        final regionId = _cellRegions[gridRow * gridColumns + gridColumn];
        final cell = gridColumn == _cursorColumn && gridRow == _cursorRow
            ? _cursorCell
            : _mapCells[_metricLevels[regionId]];
        screen.setCell(area.minX + cx, area.minY + cy, cell);
      }
    }
  }

  void _paintSidebar(Screen screen, Rectangle area) {
    final region = selectedRegionInfo;
    final lines = <(String, UvStyle)>[
      ('REGION DETAIL', _panelTitleStyle),
      ('region ${region.label} (#${region.id + 1})', _panelValueStyle),
      ('metric ${region.metric.toStringAsFixed(2)}', _panelValueStyle),
      ('neighbors $selectedNeighborCount', _panelValueStyle),
      ('cells ${cellCount(region.id)}', _panelMutedStyle),
      ('cursor ($_cursorColumn, $_cursorRow)', _panelMutedStyle),
      ('seed $seed  ${paused ? 'PAUSED' : 'LIVE'}', _panelMutedStyle),
    ];
    var y = area.minY;
    for (final line in lines) {
      if (y >= area.maxY) break;
      _writeTextClipped(screen, area, area.minX, y, line.$1, line.$2);
      y++;
    }
  }

  void _paintLegend(Screen screen, Rectangle bounds, int y) {
    const swatchCount = 8;
    const low = 'LOW ';
    const high = ' HIGH';
    const total = low.length + swatchCount + high.length;
    if (bounds.width < total) return;
    var x = bounds.minX + (bounds.width - total) ~/ 2;
    for (final rune in low.runes) {
      screen.setCell(
        x++,
        y,
        Cell(content: String.fromCharCode(rune), style: _legendLabelStyle),
      );
    }
    for (var i = 0; i < swatchCount; i++) {
      screen.setCell(x++, y, _legendSwatchCells[i]);
    }
    for (final rune in high.runes) {
      screen.setCell(
        x++,
        y,
        Cell(content: String.fromCharCode(rune), style: _legendLabelStyle),
      );
    }
  }

  String _headerText(int width) {
    final mode = paused ? 'PAUSED' : 'LIVE';
    final region = selectedRegionInfo;
    if (width >= 68) {
      return 'REGIONS  seed $seed  $mode  sel ${region.label} '
          'metric ${region.metric.toStringAsFixed(2)}  '
          'neighbors $selectedNeighborCount';
    }
    if (width >= 36) {
      return 'REGIONS $mode sel ${region.label} '
          '${region.metric.toStringAsFixed(2)}';
    }
    return 'REGIONS $mode';
  }

  String _footerText(int width) {
    if (width >= 48) return 'arrows/jk move  space pause  q quit';
    if (width >= 22) return 'arrows  space  q quit';
    return 'space  q quit';
  }
}

int _mix(int a, int b, double t) =>
    (a + (b - a) * t).round().clamp(0, 255).toInt();

const int _metricPaletteSteps = 24;
const List<UvRgb> _metricStops = <UvRgb>[
  UvRgb(16, 28, 68),
  UvRgb(28, 116, 150),
  UvRgb(92, 190, 122),
  UvRgb(246, 188, 74),
  UvRgb(250, 88, 84),
];

final List<UvRgb> _metricPalette = _buildMetricPalette();

List<UvRgb> _buildMetricPalette() {
  final out = <UvRgb>[];
  for (var i = 0; i < _metricPaletteSteps; i++) {
    final t = i / (_metricPaletteSteps - 1);
    final scaled = t * (_metricStops.length - 1);
    final segment = math.min(scaled.floor(), _metricStops.length - 2);
    final local = scaled - segment;
    final a = _metricStops[segment];
    final b = _metricStops[segment + 1];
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

final List<Cell> _mapCells = List<Cell>.generate(_metricPalette.length, (i) {
  return Cell(
    content: ' ',
    style: UvStyle(bg: _metricPalette[i]),
  );
});

final Cell _cursorCell = Cell(
  content: '+',
  style: const UvStyle(
    fg: UvRgb(12, 14, 22),
    bg: UvRgb(255, 255, 255),
    attrs: Attr.bold,
  ),
);

final List<Cell> _legendSwatchCells = List<Cell>.generate(8, (i) {
  final index = (i * (_metricPalette.length - 1) / 7).round();
  return Cell(
    content: '█',
    style: UvStyle(fg: _metricPalette[index]),
  );
});

const UvStyle _headerStyle = UvStyle(
  fg: UvRgb(255, 214, 130),
  attrs: Attr.bold,
);
const UvStyle _footerStyle = UvStyle(fg: UvRgb(146, 158, 180));
const UvStyle _panelTitleStyle = UvStyle(
  fg: UvRgb(255, 214, 130),
  attrs: Attr.bold,
);
const UvStyle _panelValueStyle = UvStyle(fg: UvRgb(236, 238, 244));
const UvStyle _panelMutedStyle = UvStyle(fg: UvRgb(146, 158, 180));
const UvStyle _legendLabelStyle = UvStyle(fg: UvRgb(146, 158, 180));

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
