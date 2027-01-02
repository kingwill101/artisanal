// Divergence: upstream draws a true Kitty-graphics image at the
// terminal's real cell pixel size, rendering progressively into a
// capped cache. Artisanal's UV renderer is not used for graphics
// placeholders here, so the Mandelbrot is rendered instead onto a
// half-block [PixelCanvas] (1px per column, 2px per row) — still
// progressive across frame ticks, still cached per size (max 4),
// still showing a small preview while the full size renders.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:artisanal/style.dart';
import 'package:artisanal/tui.dart';
import 'package:ultraviolet/ultraviolet.dart' hide Key, MouseMode;

/// Most finished images kept, one per window size (upstream `CACHED`).
const int imageCacheLimit = 4;

/// Preview edge in pixels, shown while a full-size render runs.
const int imagePreviewPixels = 96;

/// Mandelbrot color for one pixel, upstream's escape-time palette.
UvRgb mandelbrotColor(double real, double imaginary) {
  var a = 0.0;
  var b = 0.0;
  var step = 0;
  while (step < 64 && a * a + b * b < 4) {
    final next = a * a - b * b + real;
    b = 2 * a * b + imaginary;
    a = next;
    step++;
  }
  if (step == 64) return const UvRgb(10, 10, 30);
  final share = step / 64;
  return UvRgb(
    (255 * math.sqrt(share)).round(),
    (120 * share).round(),
    (255 * (1 - share) * 0.8 + 40).round(),
  );
}

/// Renders Mandelbrot rows `from..to` of a [width]×[height] image into
/// ARGB pixels, centered on (-0.7, 0) at upstream's scale.
void renderMandelbrotRows(
  Uint32List pixels,
  int width,
  int height,
  int from,
  int to,
) {
  final scale = 2.8 / math.max(width, height);
  final left = -0.7 - (width * scale) / 2;
  final top = -(height * scale) / 2;
  for (var y = from; y < to; y++) {
    final imaginary = top + y * scale;
    for (var x = 0; x < width; x++) {
      final color = mandelbrotColor(left + x * scale, imaginary);
      pixels[y * width + x] =
          0xFF000000 | (color.r << 16) | (color.g << 8) | color.b;
    }
  }
}

/// A progressive Mandelbrot render: pixels plus rows completed.
final class ImageJob {
  /// Creates a job for a [width]×[height] pixel image.
  ImageJob(this.width, this.height) : pixels = Uint32List(width * height);

  /// Image width in pixels.
  final int width;

  /// Image height in pixels.
  final int height;

  /// ARGB pixels, row-major; rows below [row] are done.
  final Uint32List pixels;

  /// Rows rendered so far.
  int row = 0;

  /// Fraction rendered, 0..1.
  double get progress => height == 0 ? 1 : row / height;
}

/// The Mandelbrot, drawn progressively at the largest square fitting
/// the window, on a half-block canvas.
///
/// Run with:
///
/// ```sh
/// dart run example/tui/image_demo.dart
/// ```
///
/// Resizing starts a render for the new size (pumped a few rows per
/// frame tick, preview shown meanwhile) and keeps up to
/// [imageCacheLimit] finished sizes. `q`/`ctrl+c` quit.
Future<void> main() async {
  await runProgram(ImageDemoModel(), options: [.fullScreen(), .fps(30)]);
}

/// TEA model for the progressive image demo.
final class ImageDemoModel implements Model, FrameTickModel {
  /// Creates the demo.
  ImageDemoModel();

  int _width = 80;
  int _height = 24;

  final Map<String, PixelCanvas> _cache = <String, PixelCanvas>{};
  ImageJob? _job;
  PixelCanvas? _preview;
  Canvas? _canvas;

  /// Cache keys (`"<w>x<h>"` pixel sizes), oldest first.
  List<String> get cacheKeys => List<String>.unmodifiable(_cache.keys);

  /// Rows rendered in the current job, or 0 when finished/idle.
  int get jobRow => _job?.row ?? 0;

  /// Fraction of the current job rendered, or 1 when idle.
  double get jobProgress => _job?.progress ?? 1;

  @override
  bool get wantsFrameTicks => true;

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    switch (msg) {
      case InterruptMsg():
        return (this, Cmd.quit());
      case WindowSizeMsg(:final width, :final height):
        _width = width;
        _height = height;
        _ensureJob();
      case FrameTickMsg():
        _pump();
      case KeyMsg(key: final key) when !key.isRelease:
        if (_isCtrlC(key) || _isPlainRune(key, 0x71)) return (this, Cmd.quit());
      case _:
        break;
    }
    return (this, null);
  }

  /// Largest square fitting the body, in half-block pixels.
  ({int width, int height, int cols, int rows}) get _fit {
    final bodyRows = math.max(1, _height - 1);
    final side = math.min(_width, bodyRows * 2);
    final w = math.max(1, side);
    final h = math.max(2, side - side % 2);
    return (width: w, height: h, cols: w, rows: h ~/ 2);
  }

  String _key(int w, int h) => '${w}x$h';

  void _ensureJob() {
    final fit = _fit;
    final key = _key(fit.width, fit.height);
    if (_cache.containsKey(key)) {
      _job = null;
      return;
    }
    if (_job == null ||
        _job!.width != fit.width ||
        _job!.height != fit.height) {
      _job = ImageJob(fit.width, fit.height);
    }
  }

  void _pump() {
    _ensureJob();
    final job = _job;
    if (job == null) return;
    // A few rows per tick keeps the preview animating without hitching.
    final rowsPerTick = math.max(1, 4000 ~/ math.max(1, job.width));
    final to = math.min(job.height, job.row + rowsPerTick);
    renderMandelbrotRows(job.pixels, job.width, job.height, job.row, to);
    job.row = to;
    if (job.row >= job.height) {
      _keep(_canvasFor(job), job.width, job.height);
      _job = null;
    }
  }

  PixelCanvas _canvasFor(ImageJob job) {
    final canvas = PixelCanvas(job.width, job.height);
    for (var y = 0; y < job.height; y++) {
      for (var x = 0; x < job.width; x++) {
        final argb = job.pixels[y * job.width + x];
        canvas.setPixel(
          x,
          y,
          UvRgb((argb >> 16) & 0xff, (argb >> 8) & 0xff, argb & 0xff),
        );
      }
    }
    return canvas;
  }

  void _keep(PixelCanvas canvas, int width, int height) {
    final key = _key(width, height);
    _cache
      ..remove(key)
      ..[key] = canvas;
    while (_cache.length > imageCacheLimit) {
      _cache.remove(_cache.keys.first);
    }
  }

  PixelCanvas get _previewCanvas {
    final existing = _preview;
    if (existing != null) return existing;
    final pixels = Uint32List(imagePreviewPixels * imagePreviewPixels);
    renderMandelbrotRows(
      pixels,
      imagePreviewPixels,
      imagePreviewPixels,
      0,
      imagePreviewPixels,
    );
    final job = ImageJob(imagePreviewPixels, imagePreviewPixels)
      ..pixels.setAll(0, pixels)
      ..row = imagePreviewPixels;
    return _preview = _canvasFor(job);
  }

  @override
  Object view() => FrameView(
    content: _footerText(),
    windowTitle: 'Artisanal image demo',
    paint: _paint,
  );

  String _footerText() {
    final fit = _fit;
    final note = _job == null
        ? ''
        : ' · rendering ${(jobProgress * 100).floor()}%';
    return '${fit.width}×${fit.height} pixels · '
        '${fit.cols}×${fit.rows} cells (half-block)$note · q/ctrl+c quits';
  }

  void _paint(Frame frame) {
    final area = frame.area;
    if (area.width <= 0 || area.height <= 1) return;
    _ensureJob();
    final fit = _fit;
    final key = _key(fit.width, fit.height);
    final image = _cache[key] ?? _previewCanvas;

    final canvas = _canvas ??= Canvas(area.width, area.height);
    if (canvas.width() != area.width || canvas.height() != area.height) {
      canvas.resize(area.width, area.height);
    }
    canvas.clear();
    // Center the image in the body (all rows but the footer).
    final x = (area.width - fit.cols) ~/ 2;
    final y = (area.height - 1 - fit.rows) ~/ 2;
    image.draw(canvas, rect(x, y, fit.cols, fit.rows));
    frame.write(canvas.render(trimTrailing: false), target: area, wrap: false);
    frame.write(
      Style().foreground(Colors.muted).render(_footerText()),
      target: FrameArea(area.x, area.y + area.height - 1, area.width, 1),
      wrap: false,
    );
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
