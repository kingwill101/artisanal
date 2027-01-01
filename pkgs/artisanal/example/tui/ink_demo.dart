import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:artisanal/tui.dart';
import 'package:ultraviolet/ultraviolet.dart' hide Key, MouseButton;

/// Runtime settings shared by terminal and browser sessions.
List<ProgramOption> programOptions() => [.fullScreen(), .mouseCellMotion()];

/// An ink-on-paper drawing surface rendered through a braille [PixelCanvas].
///
/// Run with:
///
/// ```sh
/// dart run example/tui/ink_demo.dart
/// ```
///
/// This is the drawing/brush interpretation of upstream `ink.ts`: instead of a
/// fluid ink field, a headless pixel canvas records brush strokes with a
/// pressure-ramped disc brush. Mouse drags draw on the braille canvas, arrow
/// keys move the brush (space toggles pen-down drawing), `[`/`]` change brush
/// size, `e` toggles erase, `k` cycles ink colour, `c` clears the canvas and
/// stroke log, `r` clears the canvas and replays every logged stroke, and `q`,
/// `esc`, or `ctrl+c` quit.
///
/// ## Determinism and replay
///
/// [InkModel] owns the `Uint8List` pixel grid, the in-memory stroke log, and
/// every brush operation; the TEA wrapper only forwards frame, key, and mouse
/// messages. A stroke stores its input points (`x`, `y`, `pressure`) plus the
/// brush size, colour, and erase flag active when it started, so replay walks
/// the exact same interpolation and disc-stamping path and produces the same
/// [InkModel.canvasSignature]. Points are in braille pixel coordinates
/// (2×4 dots per cell): cell `(x, y)` maps to pixel `(2x+1, 4y+2)` within the
/// painted content rectangle. No files or wall clocks are touched.
///
/// ## Rendering
///
/// The pixel grid is blitted into a cached 2×4 braille [PixelCanvas] (the
/// earth/radar/fireworks surface-cache pattern), a cursor ring marks the
/// current brush position, and a deterministic HUD frames the view.
Future<void> main() async {
  await runProgram(InkDemoModel(), options: programOptions());
}

/// TEA wrapper around the headless [InkModel].
///
/// Keys drive [InkModel.handleKey], mouse messages drive
/// [InkModel.handleMouse] (cell coordinates are converted to braille pixels by
/// the model using the last painted content geometry), and the view paints
/// through [InkModel.paint] into a reused [Canvas] before writing the rendered
/// cells to the frame.
final class InkDemoModel implements Model {
  /// Creates the demo, optionally wrapping an existing [ink] model.
  InkDemoModel({InkModel? ink}) : ink = ink ?? InkModel();

  /// Headless ink model and state.
  final InkModel ink;

  Canvas? _buffer;

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    switch (msg) {
      case final KeyMsg keyMsg:
        if (ink.handleKey(keyMsg)) return (this, Cmd.quit());
      case final MouseMsg mouseMsg:
        ink.handleMouse(mouseMsg);
      case _:
        break;
    }
    return (this, null);
  }

  @override
  Object view() => FrameView(
    content: ink.fallbackText(),
    windowTitle: 'Artisanal ink demo',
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
    ink.paint(canvas);
    frame.write(canvas.render(trimTrailing: false), target: area, wrap: false);
  }
}

/// One recorded brush sample in braille pixel coordinates.
///
/// [pressure] is clamped to `0..1` and interpolated between samples to ramp the
/// stamped disc radius along the stroke.
final class InkPoint {
  /// Creates a stroke sample at ([x], [y]) with [pressure].
  const InkPoint({required this.x, required this.y, required this.pressure});

  /// Horizontal pixel coordinate.
  final int x;

  /// Vertical pixel coordinate (down positive).
  final int y;

  /// Brush pressure in `[0, 1]`.
  final double pressure;
}

/// One committed or in-progress stroke in the in-memory log.
///
/// [brushSize], [colorIndex], and [erase] are captured when the stroke starts;
/// [points] holds the input samples in order. Replaying a stroke re-runs the
/// model's line interpolation and disc stamping over [points].
final class InkStroke {
  /// Creates a stroke with the brush settings active at its start.
  InkStroke({
    required this.brushSize,
    required this.colorIndex,
    required this.erase,
  });

  /// Brush size (diameter tier) active when the stroke started.
  final int brushSize;

  /// Index into [InkModel.inkColors] active when the stroke started.
  final int colorIndex;

  /// Whether the stroke erases instead of painting.
  final bool erase;

  final List<InkPoint> _points = <InkPoint>[];

  /// Input samples in stroke order.
  late final UnmodifiableListView<InkPoint> points =
      UnmodifiableListView<InkPoint>(_points);

  /// Number of recorded samples.
  int get pointCount => _points.length;
}

/// The headless ink canvas, brush engine, and in-memory stroke log.
///
/// The logical canvas is a braille-resolution pixel grid: terminal content
/// cells resize it to `cellWidth * 2` by `cellHeight * 4` pixels while
/// preserving the overlapping pixels. Defaults match an 80×24 screen with a
/// two-row HUD, so headless tests and mouse events work before the first paint.
final class InkModel {
  /// Creates an ink model.
  ///
  /// [viewCellWidth] and [viewCellHeight] describe the painted content
  /// rectangle in terminal cells; the pixel grid is derived from it at 2×4
  /// dots per cell. [brushSize] is clamped to `1..12` and [colorIndex] wraps
  /// around [inkColors].
  InkModel({
    int viewCellWidth = defaultViewCellWidth,
    int viewCellHeight = defaultViewCellHeight,
    int brushSize = defaultBrushSize,
    int colorIndex = 0,
    this.eraseMode = false,
  }) : assert(viewCellWidth > 0 && viewCellHeight > 0),
       _viewCellWidth = viewCellWidth,
       _viewCellHeight = viewCellHeight,
       _brushSize = brushSize.clamp(minBrushSize, maxBrushSize),
       _colorIndex =
           ((colorIndex % inkColors.length) + inkColors.length) %
           inkColors.length,
       _pixelWidth = viewCellWidth * 2,
       _pixelHeight = viewCellHeight * 4,
       _pixels = Uint8List(viewCellWidth * 2 * viewCellHeight * 4) {
    _cursorX = (_pixelWidth - 1) ~/ 2;
    _cursorY = (_pixelHeight - 1) ~/ 2;
  }

  /// Default content cell width (matches an 80-column screen).
  static const int defaultViewCellWidth = 80;

  /// Default content cell height (80×24 screen minus two HUD rows).
  static const int defaultViewCellHeight = 22;

  /// Default content origin column.
  static const int defaultViewOriginX = 0;

  /// Default content origin row (below the header HUD row).
  static const int defaultViewOriginY = 1;

  /// Minimum brush size tier.
  static const int minBrushSize = 1;

  /// Maximum brush size tier.
  static const int maxBrushSize = 12;

  /// Default brush size tier.
  static const int defaultBrushSize = 3;

  /// Default pressure used by keyboard strokes.
  static const double defaultPressure = 0.75;

  /// Mouse pressure without modifiers.
  static const double mousePressure = 0.7;

  /// Mouse pressure while Shift is held (light ink).
  static const double lightPressure = 0.35;

  /// Mouse pressure while Alt is held (heavy ink).
  static const double heavyPressure = 1.0;

  /// Ink palettes stored in the canvas grid as index + 1 (`0` is paper).
  static const List<UvRgb> inkColors = <UvRgb>[
    UvRgb(244, 246, 250),
    UvRgb(110, 214, 255),
    UvRgb(255, 152, 110),
    UvRgb(160, 240, 170),
  ];

  int _viewCellWidth;
  int _viewCellHeight;
  int _viewOriginX = defaultViewOriginX;
  int _viewOriginY = defaultViewOriginY;
  int _pixelWidth;
  int _pixelHeight;
  Uint8List _pixels;
  int _paintedCount = 0;
  int _brushSize;
  int _colorIndex;

  /// Whether new strokes erase instead of painting.
  bool eraseMode;
  int _cursorX = 0;
  int _cursorY = 0;
  int _recordedPointCount = 0;
  bool _penDown = false;
  bool _pointerDown = false;
  bool _mouseStroke = false;
  final List<InkStroke> _strokes = <InkStroke>[];
  InkStroke? _activeStroke;
  _InkSurface? _surface;

  /// Logical pixel canvas width.
  int get pixelWidth => _pixelWidth;

  /// Logical pixel canvas height.
  int get pixelHeight => _pixelHeight;

  /// Painted content cell width.
  int get viewCellWidth => _viewCellWidth;

  /// Painted content cell height.
  int get viewCellHeight => _viewCellHeight;

  /// Painted content origin column.
  int get viewOriginX => _viewOriginX;

  /// Painted content origin row.
  int get viewOriginY => _viewOriginY;

  /// Current brush size tier.
  int get brushSize => _brushSize;

  /// Current ink colour index into [inkColors].
  int get colorIndex => _colorIndex;

  /// Whether keyboard pen-down drawing is active.
  bool get penDown => _penDown;

  /// Current keyboard brush cursor column.
  int get cursorX => _cursorX;

  /// Current keyboard brush cursor row.
  int get cursorY => _cursorY;

  /// Number of painted pixels currently on the canvas.
  int get paintedPixels => _paintedCount;

  /// Number of recorded strokes in the in-memory log.
  int get strokeCount => _strokes.length;

  /// In-memory stroke log in recording order.
  UnmodifiableListView<InkStroke> get strokes =>
      UnmodifiableListView<InkStroke>(_strokes);

  /// Total recorded input samples across all strokes.
  int get pointCount => _recordedPointCount;

  /// Flattened in-memory copy of every recorded stroke point.
  List<InkPoint> get strokePoints => <InkPoint>[
    for (final stroke in _strokes) ...stroke.points,
  ];

  /// Disc radius in pixels for [brushSize] at [pressure].
  ///
  /// Size 1 is always a single pixel; larger tiers ramp from 30% to 100% of
  /// their `size - 1` radius. The result is deterministic for replay.
  static int radiusFor(int brushSize, double pressure) {
    final size = brushSize.clamp(minBrushSize, maxBrushSize);
    final p = pressure.clamp(0.0, 1.0).toDouble();
    return ((size - 1) * (0.3 + 0.7 * p)).round();
  }

  /// Whether pixel ([x], [y]) is currently painted.
  bool isPainted(int x, int y) {
    if (x < 0 || y < 0 || x >= _pixelWidth || y >= _pixelHeight) return false;
    return _pixels[y * _pixelWidth + x] != 0;
  }

  /// Ink colour index at pixel ([x], [y]), or `-1` when unpainted.
  int colorIndexAt(int x, int y) {
    if (x < 0 || y < 0 || x >= _pixelWidth || y >= _pixelHeight) return -1;
    final value = _pixels[y * _pixelWidth + x];
    return value == 0 ? -1 : value - 1;
  }

  /// Deterministic 32-bit FNV-1a hash of the pixel grid and its dimensions.
  int canvasSignature() {
    var hash = 2166136261;
    void mix(int value) {
      hash = ((hash ^ (value & 0xFF)) * 16777619) & 0xFFFFFFFF;
    }

    mix(_pixelWidth & 0xFF);
    mix((_pixelWidth >> 8) & 0xFF);
    mix(_pixelHeight & 0xFF);
    mix((_pixelHeight >> 8) & 0xFF);
    for (var i = 0; i < _pixels.length; i++) {
      mix(_pixels[i]);
    }
    return hash;
  }

  /// Updates the painted content geometry in terminal cells and resizes the
  /// pixel grid to `cellWidth * 2` by `cellHeight * 4`, preserving overlap.
  void setViewGeometry(
    int cellWidth,
    int cellHeight, {
    int originX = defaultViewOriginX,
    int originY = defaultViewOriginY,
  }) {
    if (cellWidth <= 0 || cellHeight <= 0) return;
    final newWidth = cellWidth * 2;
    final newHeight = cellHeight * 4;
    _viewCellWidth = cellWidth;
    _viewCellHeight = cellHeight;
    _viewOriginX = originX;
    _viewOriginY = originY;
    if (newWidth == _pixelWidth && newHeight == _pixelHeight) return;
    final next = Uint8List(newWidth * newHeight);
    final copyWidth = math.min(newWidth, _pixelWidth);
    final copyHeight = math.min(newHeight, _pixelHeight);
    for (var y = 0; y < copyHeight; y++) {
      next.setRange(
        y * newWidth,
        y * newWidth + copyWidth,
        _pixels,
        y * _pixelWidth,
      );
    }
    _pixels = next;
    _pixelWidth = newWidth;
    _pixelHeight = newHeight;
    _recountPainted();
    _cursorX = _cursorX.clamp(0, _pixelWidth - 1).toInt();
    _cursorY = _cursorY.clamp(0, _pixelHeight - 1).toInt();
  }

  /// Begins a stroke at pixel ([x], [y]) using the active brush settings.
  ///
  /// [pressure] is clamped to `0..1`; [erase] overrides [eraseMode] when given.
  /// Any in-progress stroke is ended first.
  void beginStrokeAt(
    int x,
    int y, {
    double pressure = defaultPressure,
    bool? erase,
  }) {
    endStroke();
    x = x.clamp(0, _pixelWidth - 1).toInt();
    y = y.clamp(0, _pixelHeight - 1).toInt();
    final p = pressure.clamp(0.0, 1.0).toDouble();
    final stroke = InkStroke(
      brushSize: _brushSize,
      colorIndex: _colorIndex,
      erase: erase ?? eraseMode,
    );
    stroke._points.add(InkPoint(x: x, y: y, pressure: p));
    _recordedPointCount++;
    _strokes.add(stroke);
    _activeStroke = stroke;
    _stampPoint(stroke, x, y, p);
  }

  /// Extends the active stroke to pixel ([x], [y]), interpolating samples and
  /// stamping discs with the pressure ramp between the previous point and this
  /// one. Does nothing when no stroke is active.
  void extendStrokeTo(int x, int y, {double pressure = defaultPressure}) {
    final stroke = _activeStroke;
    if (stroke == null) return;
    x = x.clamp(0, _pixelWidth - 1).toInt();
    y = y.clamp(0, _pixelHeight - 1).toInt();
    final p = pressure.clamp(0.0, 1.0).toDouble();
    final last = stroke._points.last;
    if (last.x == x && last.y == y) return;
    stroke._points.add(InkPoint(x: x, y: y, pressure: p));
    _recordedPointCount++;
    _stampSegment(stroke, last.x, last.y, last.pressure, x, y, p);
  }

  /// Ends the active stroke, if any.
  void endStroke() {
    _activeStroke = null;
  }

  /// Clears the pixel grid and resets the in-memory stroke log.
  void clear() {
    _pixels.fillRange(0, _pixels.length, 0);
    _paintedCount = 0;
    _strokes.clear();
    _activeStroke = null;
    _recordedPointCount = 0;
    _penDown = false;
    _pointerDown = false;
    _mouseStroke = false;
  }

  /// Clears the pixel grid and re-stamps every logged stroke in order.
  ///
  /// The stroke log, cursor, and brush settings are unchanged, so the result
  /// has the same [canvasSignature] as before the call.
  void replay() {
    _activeStroke = null;
    _pixels.fillRange(0, _pixels.length, 0);
    _paintedCount = 0;
    for (final stroke in _strokes) {
      if (stroke._points.isEmpty) continue;
      final first = stroke._points.first;
      _stampPoint(stroke, first.x, first.y, first.pressure);
      for (var i = 1; i < stroke._points.length; i++) {
        final a = stroke._points[i - 1];
        final b = stroke._points[i];
        _stampSegment(stroke, a.x, a.y, a.pressure, b.x, b.y, b.pressure);
      }
    }
  }

  /// Handles one key event and returns `true` when the app should quit.
  ///
  /// `space` toggles pen-down drawing at the cursor, arrows move the cursor
  /// (and draw while pen-down), `[`/`]` change brush size, `e` toggles erase,
  /// `k` cycles ink colour, `c` clears, `r` replays the logged strokes, and
  /// `q`, `esc`, and `ctrl+c` quit.
  bool handleKey(KeyMsg msg) {
    final key = msg.key;
    if (key.isRelease) return false;
    if (_isCtrlC(key)) return true;
    if (key.type == KeyType.escape) return true;
    if (_isPlainRune(key, 0x71)) return true; // q
    if (_isSpaceKey(key)) {
      _togglePen();
      return false;
    }
    if (_isPlainRune(key, 0x5b)) {
      _adjustBrushSize(-1);
      return false;
    }
    if (_isPlainRune(key, 0x5d)) {
      _adjustBrushSize(1);
      return false;
    }
    if (_isPlainRune(key, 0x65)) {
      _toggleErase();
      return false;
    }
    if (_isPlainRune(key, 0x6b)) {
      _cycleColor();
      return false;
    }
    if (_isPlainRune(key, 0x63)) {
      clear();
      return false;
    }
    if (_isPlainRune(key, 0x72)) {
      replay();
      return false;
    }
    switch (key.type) {
      case KeyType.left:
        _moveCursor(-1, 0);
      case KeyType.right:
        _moveCursor(1, 0);
      case KeyType.up:
        _moveCursor(0, -1);
      case KeyType.down:
        _moveCursor(0, 1);
      default:
        break;
    }
    return false;
  }

  /// Handles mouse presses, drags, and releases in terminal cell coordinates.
  ///
  /// Left press starts a stroke at the mapped braille pixel; dragging extends
  /// it with pressure taken from modifiers (Shift light, Alt heavy, otherwise
  /// [mousePressure]); release ends the stroke. Presses outside the painted
  /// content rectangle (for example on the HUD) and non-left buttons are
  /// ignored.
  void handleMouse(MouseMsg msg) {
    switch (msg.action) {
      case MouseAction.press:
        if (msg.button != MouseButton.left) return;
        final point = _pointForCell(msg.x, msg.y, _mousePressureFor(msg));
        if (point == null) return;
        _pointerDown = true;
        _mouseStroke = true;
        _penDown = false;
        _cursorX = point.x;
        _cursorY = point.y;
        beginStrokeAt(point.x, point.y, pressure: point.pressure);
      case MouseAction.motion:
        if (!_pointerDown && msg.button != MouseButton.left) return;
        final point = _pointForCell(msg.x, msg.y, _mousePressureFor(msg));
        if (point == null) return;
        _cursorX = point.x;
        _cursorY = point.y;
        if (!_pointerDown) {
          _pointerDown = true;
          _mouseStroke = true;
          _penDown = false;
          beginStrokeAt(point.x, point.y, pressure: point.pressure);
          return;
        }
        if (_mouseStroke && _activeStroke != null) {
          extendStrokeTo(point.x, point.y, pressure: point.pressure);
        }
      case MouseAction.release:
        if (msg.button != MouseButton.left) return;
        if (_mouseStroke) {
          endStroke();
          _mouseStroke = false;
        }
        _pointerDown = false;
      case MouseAction.wheel:
        break;
    }
  }

  /// Plain-text fallback for non-frame renderers.
  String fallbackText() =>
      'INK strokes $strokeCount points $pointCount size $_brushSize '
      '${eraseMode ? 'ERASE' : 'INK'} painted $_paintedCount\n'
      'space pen, arrows draw, [ ] size, e erase, c clear, r replay, q quit';

  /// Paints the pixel grid, cursor ring, and HUD into [screen].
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
    setViewGeometry(
      view.width,
      view.height,
      originX: view.minX,
      originY: view.minY,
    );
    final surface = _surfaceFor(view.width, view.height);
    final canvas = surface.canvas;
    canvas.clear();
    for (var y = 0; y < _pixelHeight; y++) {
      final row = y * _pixelWidth;
      for (var x = 0; x < _pixelWidth; x++) {
        final value = _pixels[row + x];
        if (value == 0) continue;
        canvas.setPixel(x, y, inkColors[value - 1]);
      }
    }
    final cursorRadius = radiusFor(_brushSize, defaultPressure) + 1;
    canvas.drawCircle(
      _cursorX,
      _cursorY,
      cursorRadius,
      eraseMode ? _eraseCursorColor : _cursorColor,
      filled: false,
    );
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

  _InkSurface _surfaceFor(int cellWidth, int cellHeight) {
    final existing = _surface;
    if (existing != null &&
        existing.cellWidth == cellWidth &&
        existing.cellHeight == cellHeight) {
      return existing;
    }
    final surface = _InkSurface(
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

  void _stampPoint(InkStroke stroke, int cx, int cy, double pressure) {
    final radius = radiusFor(stroke.brushSize, pressure);
    final value = stroke.erase ? 0 : stroke.colorIndex + 1;
    final radiusSquared = radius * radius;
    for (var dy = -radius; dy <= radius; dy++) {
      final py = cy + dy;
      if (py < 0 || py >= _pixelHeight) continue;
      final dxMax = math.sqrt(radiusSquared - dy * dy).floor();
      final row = py * _pixelWidth;
      for (var dx = -dxMax; dx <= dxMax; dx++) {
        final px = cx + dx;
        if (px < 0 || px >= _pixelWidth) continue;
        final index = row + px;
        final previous = _pixels[index];
        if (previous == value) continue;
        if (previous == 0) {
          _paintedCount++;
        } else if (value == 0) {
          _paintedCount--;
        }
        _pixels[index] = value;
      }
    }
  }

  void _stampSegment(
    InkStroke stroke,
    int x0,
    int y0,
    double p0,
    int x1,
    int y1,
    double p1,
  ) {
    final dx = x1 - x0;
    final dy = y1 - y0;
    final steps = math.max(dx.abs(), dy.abs());
    if (steps == 0) {
      _stampPoint(stroke, x1, y1, p1);
      return;
    }
    for (var i = 1; i <= steps; i++) {
      final t = i / steps;
      final x = (x0 + dx * t).round();
      final y = (y0 + dy * t).round();
      final pressure = p0 + (p1 - p0) * t;
      _stampPoint(stroke, x, y, pressure);
    }
  }

  void _togglePen() {
    _mouseStroke = false;
    _pointerDown = false;
    if (_penDown) {
      _penDown = false;
      endStroke();
      return;
    }
    _penDown = true;
    beginStrokeAt(_cursorX, _cursorY);
  }

  void _moveCursor(int dx, int dy) {
    final oldX = _cursorX;
    final oldY = _cursorY;
    final nextX = (oldX + dx).clamp(0, _pixelWidth - 1).toInt();
    final nextY = (oldY + dy).clamp(0, _pixelHeight - 1).toInt();
    if (nextX == oldX && nextY == oldY) return;
    _cursorX = nextX;
    _cursorY = nextY;
    if (!_penDown) return;
    if (_activeStroke == null) beginStrokeAt(oldX, oldY);
    extendStrokeTo(nextX, nextY);
  }

  void _adjustBrushSize(int delta) {
    final next = (_brushSize + delta).clamp(minBrushSize, maxBrushSize);
    if (next == _brushSize) return;
    if (_activeStroke != null) endStroke();
    _brushSize = next;
  }

  void _toggleErase() {
    if (_activeStroke != null) endStroke();
    eraseMode = !eraseMode;
  }

  void _cycleColor() {
    if (_activeStroke != null) endStroke();
    _colorIndex = (_colorIndex + 1) % inkColors.length;
  }

  InkPoint? _pointForCell(int cellX, int cellY, double pressure) {
    final localX = cellX - _viewOriginX;
    final localY = cellY - _viewOriginY;
    if (localX < 0 ||
        localY < 0 ||
        localX >= _viewCellWidth ||
        localY >= _viewCellHeight) {
      return null;
    }
    final px = (localX * 2 + 1).clamp(0, _pixelWidth - 1).toInt();
    final py = (localY * 4 + 2).clamp(0, _pixelHeight - 1).toInt();
    return InkPoint(x: px, y: py, pressure: pressure);
  }

  double _mousePressureFor(MouseMsg msg) {
    if (msg.alt) return heavyPressure;
    if (msg.shift) return lightPressure;
    return mousePressure;
  }

  void _recountPainted() {
    var count = 0;
    for (var i = 0; i < _pixels.length; i++) {
      if (_pixels[i] != 0) count++;
    }
    _paintedCount = count;
  }

  String _headerText(int width) {
    final mode = eraseMode ? 'ERASE' : 'INK';
    if (width >= 68) {
      return 'INK  strokes $strokeCount  points $pointCount  size $_brushSize'
          '  $mode  painted $_paintedCount';
    }
    if (width >= 36) {
      return 'INK s$strokeCount p$pointCount size $_brushSize $mode';
    }
    return 'INK $_paintedCount';
  }

  String _footerText(int width) {
    if (width >= 62) {
      return 'space pen  arrows draw  [ ] size  e erase  c clear  r replay'
          '  q quit';
    }
    if (width >= 34) return 'space/arrows  [ ]  e  c  r  q quit';
    if (width >= 18) return 'space r q quit';
    return 'q quit';
  }
}

final class _InkSurface {
  _InkSurface({
    required this.cellWidth,
    required this.cellHeight,
    required this.canvas,
  });

  final int cellWidth;
  final int cellHeight;
  final PixelCanvas canvas;
}

const UvRgb _cursorColor = UvRgb(255, 214, 130);
const UvRgb _eraseCursorColor = UvRgb(255, 120, 120);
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
