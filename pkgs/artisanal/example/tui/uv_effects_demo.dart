// Animated plasma stage for Ultraviolet's buffer filters and color effects.
import 'dart:math' as math;

import 'package:artisanal/tui.dart';
import 'package:ultraviolet/ultraviolet.dart'
    show
        AtmosphereFilter,
        Buffer,
        BufferFilter,
        BufferRenderSink,
        Canvas,
        ColorMatrixFilter,
        CrtFilter,
        GhostingFilter,
        LiquifyFilter,
        ScanlineFilter,
        UvRgb,
        VignetteFilter,
        WaveDistortionFilter,
        drawShader;

List<ProgramOption> programOptions() => [.fullScreen(), .fps(60)];

/// Animated plasma run through Ultraviolet's buffer filters and color effects.
///
/// Run with:
///
/// ```sh
/// dart run example/tui/uv_effects_demo.dart
/// ```
///
/// Left/right cycle through [UvEffectPreset]s, `1`-`9` jump to a filter and
/// `0` selects the last one (Tint), space pauses animation, and `q` or
/// `ctrl+c` quits. The HUD stays outside the filtered scene.
///
/// Every frame paints a moving plasma into a scene [Buffer], runs the selected
/// [BufferFilter] through a [BufferRenderSink], and writes the resulting cells
/// into a [FrameView]. Stateful filters (wave, scanline, ghosting, liquify) are
/// created once with the model and advanced only when a new frame is rendered,
/// so pausing freezes both the scene and the filter state.
Future<void> main() async {
  await runProgram(UvEffectsDemoModel(), options: programOptions());
}

/// One selectable filter in the demo cycle.
final class UvEffectPreset {
  /// Creates a preset named [name] backed by [filter], or unfiltered when
  /// [filter] is null.
  const UvEffectPreset(this.name, this.filter);

  /// Label shown in the HUD.
  final String name;

  /// Filter applied to the scene, or null for passthrough.
  final BufferFilter? filter;
}

/// TEA model and painter for the UV effects showcase.
final class UvEffectsDemoModel implements Model, FrameTickModel {
  /// Creates the demo with fresh stateful filter instances.
  UvEffectsDemoModel() : effects = _buildEffects();

  /// Selectable filters in cycle order.
  final List<UvEffectPreset> effects;

  final _quit = KeyBinding(keys: ['q', 'ctrl+c']);
  final _pause = KeyBinding(keys: ['space']);
  final _next = KeyBinding(keys: ['right']);
  final _previous = KeyBinding(keys: ['left']);

  int _filterIndex = 0;
  bool _paused = false;
  int _frameIndex = 0;
  double _elapsedSeconds = 0;
  double _lastStepSeconds = 1 / 60;

  Canvas? _scene;
  BufferRenderSink? _sink;
  Buffer? _filtered;
  int _filteredFrame = -1;
  int _filteredIndex = -1;
  int _filteredWidth = 0;
  int _filteredHeight = 0;

  /// Active filter index.
  int get filterIndex => _filterIndex;

  /// Active filter name.
  String get filterName => effects[_filterIndex].name;

  /// Whether animation is paused.
  bool get paused => _paused;

  /// Monotonic frame counter advanced by each unpaused frame tick.
  int get frameIndex => _frameIndex;

  /// Scene animation time in seconds.
  double get elapsedSeconds => _elapsedSeconds;

  /// Effect names in cycle order.
  List<String> get effectNames => [for (final effect in effects) effect.name];

  @override
  bool get wantsFrameTicks => !_paused;

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    switch (msg) {
      case FrameTickMsg(:final delta):
        _advance(delta);
      case KeyMsg() when !msg.key.isRelease:
        if (_quit.matches(msg)) return (this, Cmd.quit());
        if (_pause.matches(msg)) {
          _paused = !_paused;
        } else if (_next.matches(msg)) {
          selectFilter(_filterIndex + 1);
        } else if (_previous.matches(msg)) {
          selectFilter(_filterIndex - 1);
        } else {
          final digit = _digit(msg.key);
          if (digit != null) {
            // 1..9 select entries 0..8; 0 selects the last entry (Tint).
            selectFilter(digit == 0 ? effects.length - 1 : digit - 1);
          }
        }
    }
    return (this, null);
  }

  void _advance(Duration delta) {
    if (_paused) return;
    final seconds = delta.inMicroseconds / Duration.microsecondsPerSecond;
    if (seconds <= 0) return;
    final step = math.min(0.1, seconds);
    _lastStepSeconds = step;
    _elapsedSeconds += step;
    _frameIndex++;
  }

  /// Selects [index] modulo the effect count.
  void selectFilter(int index) {
    _filterIndex = ((index % effects.length) + effects.length) % effects.length;
  }

  @override
  Object view() => FrameView(
    content: fallbackText(),
    windowTitle: 'Artisanal UV effects demo',
    paint: _paint,
  );

  /// Plain-text fallback for renderers that do not support [FrameView].
  String fallbackText() =>
      'UV effects: $filterName${_paused ? ' (paused)' : ''}\n'
      '←/→ filter · 1-0 pick · space pause · q quit';

  void _paint(Frame frame) {
    final area = frame.area;
    final w = area.width;
    final h = area.height - 2;
    if (w < 1 || h < 1) return;

    final scene = _scene ??= Canvas(w, h);
    if (scene.width() != w || scene.height() != h) {
      scene.resize(w, h);
    }
    if (_filtered == null ||
        _filteredFrame != _frameIndex ||
        _filteredIndex != _filterIndex ||
        _filteredWidth != w ||
        _filteredHeight != h) {
      scene.clear();
      drawShader(
        scene,
        scene.bounds(),
        (x, y, time) => _sceneColor(x, y, w, h, time),
        time: _elapsedSeconds,
      );
      final sink = _sink ??= BufferRenderSink(width: w, height: h);
      final filter = effects[_filterIndex].filter;
      _filtered = sink.render(
        scene.buffer,
        filter == null ? const <BufferFilter>[] : <BufferFilter>[filter],
        dt: _lastStepSeconds,
      );
      _filteredFrame = _frameIndex;
      _filteredIndex = _filterIndex;
      _filteredWidth = w;
      _filteredHeight = h;
    }

    frame.write(
      _filtered!.render(trimTrailing: false),
      target: FrameArea(area.x, area.y + 1, w, h),
      wrap: false,
    );

    void label(int x, int y, String value, {bool title = false}) {
      if (x < 0 || x >= w) return;
      final style = title ? '1;38;2;120;220;255' : '2';
      frame.write(
        '\x1b[${style}m$value\x1b[0m',
        target: FrameArea(area.x + x, area.y + y, w - x, 1),
        wrap: false,
      );
    }

    label(1, 0, '◆ UV effects', title: true);
    label(14, 0, 'filter: $filterName');
    final hints = _paused
        ? 'paused · ←/→ filter · 1-0 pick · space resume · q quits'
        : '←/→ filter · 1-0 pick · space pause · q quits';
    label(1, h + 1, hints);
  }

  /// Plasma color for one shader pixel, with moving transparent gaps so
  /// [GhostingFilter] has empty cells to refill with fading trails.
  static UvRgb _sceneColor(int x, int y, int width, int height, double time) {
    final fx = ((x + 0.5) / width) * 2.0 - 1.0;
    final fy = ((y + 0.5) / (height * 2)) * 2.0 - 1.0;
    final row = (y >> 1) / height;
    final gap = math.sin(fx * 3.2 + row * 4.4 - time * 1.6);
    if (gap > 0.86) return const UvRgb(0, 0, 0, a: 0);

    final p = math.sin(fx * 2.7 + time * 0.9) + math.sin(fy * 2.3 - time * 0.7);
    final q =
        math.sin(fy * 3.1 + time * 1.1) +
        math.cos((fx + fy) * 2.0 - time * 0.5);
    final r =
        math.sin((fx - fy) * 2.4 + time * 0.8) +
        math.cos(fx * 1.6 + time * 0.6);
    int channel(double value) =>
        ((0.5 + 0.5 * math.sin(value)).clamp(0.0, 1.0) * 255).round();
    return UvRgb(
      channel(p * 1.15 + 0.2),
      channel(q * 1.2 + 2.1),
      channel(r * 1.1 + 4.2),
    );
  }
}

List<UvEffectPreset> _buildEffects() => [
  const UvEffectPreset('None', null),
  UvEffectPreset(
    'CRT',
    CrtFilter(
      distortion: 1.0,
      vignette: 0.22,
      scanline: 0.12,
      rollingBar: 0.12,
    ),
  ),
  UvEffectPreset('Scanline', ScanlineFilter()),
  UvEffectPreset('Vignette', VignetteFilter()),
  UvEffectPreset('Wave', WaveDistortionFilter()),
  UvEffectPreset('Ghosting', GhostingFilter()),
  UvEffectPreset(
    'Liquify',
    LiquifyFilter(strength: 6.0, damping: 0.92, flow: 1.4, noise: 0.4, seed: 7),
  ),
  UvEffectPreset(
    'Atmosphere',
    AtmosphereFilter(distortion: 0.9, vignette: 0.24),
  ),
  UvEffectPreset('Grayscale', ColorMatrixFilter.grayscale()),
  UvEffectPreset(
    'Tint',
    ColorMatrixFilter.tint(const UvRgb(84, 211, 255), amount: 0.45),
  ),
];

int? _digit(Key key) {
  if (key.ctrl || key.alt || key.meta || key.hyper || key.superKey) {
    return null;
  }
  if (key.type != KeyType.runes || key.runes.length != 1) return null;
  final rune = key.runes.single;
  if (rune < 0x30 || rune > 0x39) return null;
  return rune - 0x30;
}
