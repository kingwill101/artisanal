import 'dart:math' as math;

import 'package:artisanal/tui.dart';
import 'package:ultraviolet/ultraviolet.dart' hide Key;

/// A frame-rate TUI shader showcase built on Ultraviolet's [drawShader].
///
/// Run with:
///
/// ```sh
/// dart run example/tui/shader_demo.dart
/// ```
///
/// This ports the spirit of the upstream `shader.ts` example: fields are
/// evaluated from `(x, y, time)` and rendered into half-block cells through
/// [drawShader], which applies 4x4 Bayer ordered dithering onto a palette.
/// The demo adds no shader engine of its own; it only supplies a field
/// function that returns a continuous RGB color per pixel.
///
/// `tab` (or `1`-`4`) switches the field pattern, `c` cycles the palette,
/// `+`/`=` and `-` adjust field scale, space pauses time, and `q`, `esc`, or
/// `ctrl+c` quit.
///
/// [ShaderModel] is the headless field/time model and painter (no terminal or
/// wall clock); [ShaderDemoModel] is the thin TEA shell that forwards ticks
/// and keys and paints through a [FrameView] using a reused [Canvas].
Future<void> main() async {
  await runProgram(ShaderDemoModel(), options: [.fullScreen()]);
}

/// TEA wrapper around the headless [ShaderModel].
final class ShaderDemoModel implements Model, FrameTickModel {
  /// Creates the demo, optionally wrapping an existing [shader] model.
  ShaderDemoModel({ShaderModel? shader}) : shader = shader ?? ShaderModel();

  /// Headless shader model and state.
  final ShaderModel shader;

  Canvas? _buffer;

  @override
  bool get wantsFrameTicks => !shader.paused;

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    switch (msg) {
      case FrameTickMsg(:final delta):
        shader.advance(delta);
      case final KeyMsg keyMsg:
        if (shader.handleKey(keyMsg)) return (this, Cmd.quit());
      case _:
        break;
    }
    return (this, null);
  }

  @override
  Object view() => FrameView(
    content: shader.fallbackText(),
    windowTitle: 'Artisanal shader demo',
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
    shader.paint(canvas);
    frame.write(canvas.render(trimTrailing: false), target: area, wrap: false);
  }
}

/// A named ordered palette used for field gradients and Bayer dithering.
final class ShaderPalette {
  /// Creates a palette from dark-to-bright [colors].
  const ShaderPalette({required this.name, required this.colors});

  /// Palette name shown in the HUD.
  final String name;

  /// Palette colors ordered from dark to bright.
  final List<UvRgb> colors;
}

/// Headless shader field model and painter.
final class ShaderModel {
  /// Creates a shader model.
  ShaderModel({
    int patternIndex = 0,
    int paletteIndex = 0,
    double scale = 1.0,
    double time = 0.0,
    bool paused = false,
  }) : _patternIndex = patternIndex % patternNames.length,
       _paletteIndex = paletteIndex % palettes.length,
       _scale = scale.clamp(minScale, maxScale).toDouble() {
    _time = time;
    _paused = paused;
  }

  /// Pattern names shown in the HUD and cycled by `tab`.
  static const List<String> patternNames = [
    'plasma',
    'waves',
    'tunnel',
    'interference',
  ];

  /// Minimum field scale.
  static const double minScale = 0.35;

  /// Maximum field scale.
  static const double maxScale = 2.5;

  /// Scale step per `+`/`-` key.
  static const double scaleStep = 0.15;

  /// Built-in palettes cycled by `c`.
  static const List<ShaderPalette> palettes = [
    ShaderPalette(
      name: 'aurora',
      colors: [
        UvRgb(6, 10, 26),
        UvRgb(16, 52, 96),
        UvRgb(24, 128, 142),
        UvRgb(104, 214, 146),
        UvRgb(238, 250, 196),
      ],
    ),
    ShaderPalette(
      name: 'ember',
      colors: [
        UvRgb(18, 4, 4),
        UvRgb(84, 14, 8),
        UvRgb(184, 46, 14),
        UvRgb(248, 136, 28),
        UvRgb(255, 236, 170),
      ],
    ),
    ShaderPalette(
      name: 'ocean',
      colors: [
        UvRgb(2, 10, 26),
        UvRgb(10, 40, 82),
        UvRgb(16, 104, 146),
        UvRgb(76, 196, 210),
        UvRgb(218, 250, 250),
      ],
    ),
    ShaderPalette(
      name: 'mono',
      colors: [
        UvRgb(6, 6, 6),
        UvRgb(38, 38, 38),
        UvRgb(88, 88, 88),
        UvRgb(158, 158, 158),
        UvRgb(232, 232, 232),
      ],
    ),
  ];

  int _patternIndex;
  int _paletteIndex;
  double _scale;
  late double _time;
  late bool _paused;

  /// Active pattern index.
  int get patternIndex => _patternIndex;

  /// Active pattern name.
  String get patternName => patternNames[_patternIndex];

  /// Active palette index.
  int get paletteIndex => _paletteIndex;

  /// Active palette.
  ShaderPalette get palette => palettes[_paletteIndex];

  /// Current field scale multiplier.
  double get scale => _scale;

  /// Current animated time in seconds.
  double get time => _time;

  /// Whether animation time is paused.
  bool get paused => _paused;

  /// Advances animation time by [elapsed]; paused models ignore ticks.
  void advance(Duration elapsed) {
    if (elapsed <= Duration.zero || _paused) return;
    _time += elapsed.inMicroseconds / 1000000.0;
  }

  /// Selects pattern [index], wrapping around [patternNames].
  void selectPattern(int index) {
    _patternIndex =
        ((index % patternNames.length) + patternNames.length) %
        patternNames.length;
  }

  /// Advances to the next (or previous) pattern.
  void cyclePattern({bool reverse = false}) {
    selectPattern(_patternIndex + (reverse ? -1 : 1));
  }

  /// Selects palette [index], wrapping around [palettes].
  void selectPalette(int index) {
    _paletteIndex =
        ((index % palettes.length) + palettes.length) % palettes.length;
  }

  /// Advances to the next palette.
  void cyclePalette() {
    selectPalette(_paletteIndex + 1);
  }

  /// Adjusts field scale by [delta], clamped to [minScale]..[maxScale].
  void adjustScale(double delta) {
    _scale = (_scale + delta).clamp(minScale, maxScale).toDouble();
  }

  /// Toggles animation pause.
  void togglePause() {
    _paused = !_paused;
  }

  /// Handles one key event and returns `true` when the app should quit.
  bool handleKey(KeyMsg msg) {
    final key = msg.key;
    if (key.isRelease) return false;
    if (_isCtrlC(key)) return true;
    if (key.type == KeyType.escape) return true;
    if (_isPlainRune(key, 0x71)) return true; // q
    if (key.type == KeyType.tab) {
      cyclePattern(reverse: key.shift);
      return false;
    }
    if (_isPlainRune(key, 0x31) ||
        _isPlainRune(key, 0x32) ||
        _isPlainRune(key, 0x33) ||
        _isPlainRune(key, 0x34)) {
      selectPattern(key.runes.first - 0x31);
      return false;
    }
    if (_isPlainRune(key, 0x63)) {
      cyclePalette();
      return false;
    }
    if (_isPlainRune(key, 0x2b) || _isPlainRune(key, 0x3d)) {
      adjustScale(scaleStep);
      return false;
    }
    if (_isPlainRune(key, 0x2d)) {
      adjustScale(-scaleStep);
      return false;
    }
    if (_isSpaceKey(key)) {
      togglePause();
      return false;
    }
    return false;
  }

  /// Evaluates the scalar field for [pattern] at normalized coordinates.
  ///
  /// Returns a value in `[-1, 1]`. [nx] and [ny] are aspect-corrected
  /// normalized coordinates; [scale] zooms the field.
  static double fieldScalar(
    int pattern,
    double nx,
    double ny, {
    double scale = 1.0,
    double time = 0.0,
  }) {
    return _fieldValue(pattern, nx * scale, ny * scale, time).clamp(-1.0, 1.0);
  }

  /// Computes the continuous RGB color of the active field at normalized
  /// coordinates ([nx], [ny]).
  ///
  /// [drawShader] quantizes this continuous color to [palette] with Bayer
  /// dithering, so the palette is the only color storage.
  static UvRgb sampleColor({
    required int pattern,
    required ShaderPalette palette,
    required double scale,
    required double nx,
    required double ny,
    required double time,
  }) {
    final value = fieldScalar(pattern, nx, ny, scale: scale, time: time);
    final t = (value + 1.0) * 0.5;
    return _gradientColor(palette.colors, t);
  }

  static double _fieldValue(int pattern, double x, double y, double time) {
    switch (pattern % patternNames.length) {
      case 0:
        final r = math.sqrt(x * x + y * y);
        return (math.sin(x * 3.0 + time * 0.9) +
                math.sin((x + y) * 2.4 - time * 1.3) +
                math.cos(r * 5.0 - time * 1.7)) /
            3.0;
      case 1:
        return (math.sin(x * 4.0 + time * 1.1) *
                    math.cos(y * 3.2 - time * 0.7) +
                math.sin((x - y) * 2.2 + time * 0.6)) /
            2.0;
      case 2:
        final r = math.sqrt(x * x + y * y) + 0.12;
        final angle = math.atan2(y, x);
        return (math.sin(angle * 6.0 + time * 1.4) * 0.5 +
            math.cos(10.0 / r - time * 2.1) * 0.5);
      default:
        return (math.sin(x * 6.0 + time * 0.8) +
                math.sin(y * 5.0 - time * 1.1) +
                math.sin((x + y) * 4.0 + time * 0.5)) /
            3.0;
    }
  }

  static UvRgb _gradientColor(List<UvRgb> colors, double t) {
    final clamped = t.clamp(0.0, 1.0);
    final last = colors.length - 1;
    if (last <= 0) return colors.first;
    final position = clamped * last;
    final lower = position.floor().clamp(0, last - 1);
    final upper = math.min(lower + 1, last);
    final fraction = position - lower;
    final a = colors[lower];
    final b = colors[upper];
    return UvRgb(
      (a.r + (b.r - a.r) * fraction).round(),
      (a.g + (b.g - a.g) * fraction).round(),
      (a.b + (b.b - a.b) * fraction).round(),
    );
  }

  /// Plain-text fallback for non-frame renderers.
  String fallbackText() =>
      'SHADER pattern:$patternName palette:${palette.name} '
      'scale:${_scale.toStringAsFixed(2)}x time:${_time.toStringAsFixed(1)}s '
      '${_paused ? 'PAUSED' : 'RUNNING'}\n'
      'tab pattern, c palette, +/- scale, space pause, q quit';

  /// Paints the shader field and HUD into [screen].
  void paint(Screen screen) {
    final bounds = screen.bounds();
    if (bounds.isEmpty) return;
    final showHud = bounds.height >= 3;
    final fieldTop = showHud ? 1 : 0;
    final fieldHeight = bounds.height - (showHud ? 2 : 0);
    final field = rect(
      bounds.minX,
      bounds.minY + fieldTop,
      bounds.width,
      fieldHeight,
    );
    if (!field.isEmpty) {
      final pixelWidth = field.width;
      final pixelHeight = field.height * 2;
      final aspect = pixelWidth / math.max(1, pixelHeight);
      final pattern = _patternIndex;
      final palette = this.palette;
      final scale = _scale;
      drawShader(
        screen,
        field,
        (x, y, time) {
          final nx =
              (pixelWidth <= 1 ? 0.0 : (x / (pixelWidth - 1)) * 2.0 - 1.0) *
              aspect;
          final ny = pixelHeight <= 1
              ? 0.0
              : (y / (pixelHeight - 1)) * 2.0 - 1.0;
          return sampleColor(
            pattern: pattern,
            palette: palette,
            scale: scale,
            nx: nx,
            ny: ny,
            time: time,
          );
        },
        time: _time,
        palette: palette.colors,
        dither: true,
      );
    }
    if (showHud) {
      _fillRow(screen, bounds.minX, bounds.minY, bounds.width, _hudBgStyle);
      _writeLine(
        screen,
        bounds.minX,
        bounds.minY,
        _headerText(bounds.width),
        _headerStyle,
        maxWidth: bounds.width,
      );
      final footerY = bounds.maxY - 1;
      _fillRow(screen, bounds.minX, footerY, bounds.width, _hudBgStyle);
      _writeLine(
        screen,
        bounds.minX,
        footerY,
        _footerText(bounds.width),
        _footerStyle,
        maxWidth: bounds.width,
      );
    }
  }

  String _headerText(int width) {
    final state = _paused ? 'PAUSED' : 'RUNNING';
    if (width >= 64) {
      return 'SHADER  pattern:$patternName  palette:${palette.name}  '
          'scale:${_scale.toStringAsFixed(2)}x  t:${_time.toStringAsFixed(1)}s  '
          '$state';
    }
    if (width >= 32) {
      return 'SHADER $patternName/${palette.name} '
          '${_scale.toStringAsFixed(2)}x $state';
    }
    return 'SHDR $patternName ${palette.name}';
  }

  String _footerText(int width) {
    if (width >= 72) {
      return 'tab/1-4 pattern  c palette  +/- scale  space pause  q quit';
    }
    if (width >= 44) {
      return 'tab pattern  c palette  space pause  q quit';
    }
    return 'tab c space q';
  }
}

const UvStyle _hudBgStyle = UvStyle(bg: UvRgb(10, 16, 24));
const UvStyle _headerStyle = UvStyle(
  fg: UvRgb(140, 230, 255),
  bg: UvRgb(10, 16, 24),
  attrs: Attr.bold,
);
const UvStyle _footerStyle = UvStyle(
  fg: UvRgb(130, 146, 168),
  bg: UvRgb(10, 16, 24),
);

void _fillRow(Screen screen, int x, int y, int width, UvStyle style) {
  for (var i = 0; i < width; i++) {
    screen.setCell(x + i, y, Cell(content: ' ', style: style));
  }
}

void _writeLine(
  Screen screen,
  int x,
  int y,
  String text,
  UvStyle style, {
  required int maxWidth,
}) {
  final limit = math.min(text.length, math.max(0, maxWidth));
  for (var i = 0; i < limit; i++) {
    screen.setCell(x + i, y, Cell(content: text[i], style: style));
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
