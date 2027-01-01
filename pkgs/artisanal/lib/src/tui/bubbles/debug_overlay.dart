import 'package:artisanal/style.dart' show Colors, Style;
import 'package:artisanal/uv.dart' as uv;

import '../../terminal/ansi.dart';

import '../cmd.dart' show Cmd;
import '../devtools.dart' show DevToolsMessageEntry;
import '../model.dart' show OutputLogEntry;
import '../msg.dart';
import 'components/base.dart' show RenderConfig;
import 'components/panel.dart';

String _formatFpsHeadline(uv.RenderMetrics metrics) {
  final delivered = metrics.deliveredFps.toStringAsFixed(1);
  final target = metrics.targetFps;
  if (target == null) return delivered;
  final targetText = target == target.roundToDouble()
      ? target.toStringAsFixed(0)
      : target.toStringAsFixed(1);
  return '$delivered/$targetText';
}

/// Which sections the debug overlay displays.
///
/// Use [DebugOverlayModel.cycleMode] to cycle through modes.
enum DebugOverlayMode {
  /// Only render metrics (FPS, frame time, etc.) — the original behavior.
  metrics,

  /// Only recent messages dispatched through the program.
  messages,

  /// Only captured output from intercepted `print()` calls.
  output,
}

/// Draggable render-metrics overlay for debugging TUI performance.
///
/// Intended to be composed by parent models:
/// - feed it `RenderMetricsMsg` + `WindowSizeMsg`
/// - call [compose] to overlay it above your main view
/// - use [toggle] to show/hide (the caller decides which key)
/// - use [cycleMode] to switch between metrics / messages / output / all
///
/// ### Message Log
///
/// Supply [DevToolsMessageEntry] items via the [messageEntries] field
/// (typically sourced from [ArtisanalDevTools.messageLog]):
///
/// ```dart
/// debugOverlay.copyWith(
///   messageEntries: devtools.messageLog.reversed.take(10).toList(),
/// )
/// ```
///
/// ### Captured Output
///
/// Supply [OutputLogEntry] items via the [outputEntries] field
/// (typically sourced from a model's [OutputLog]):
///
/// ```dart
/// debugOverlay.copyWith(
///   outputEntries: model.outputLog.entries.reversed.take(10).toList(),
/// )
/// ```
final class DebugOverlayModel {
  DebugOverlayModel({
    required this.enabled,
    required this.terminalWidth,
    required this.terminalHeight,
    required this.metrics,
    required this.customMetrics,
    required this.panelX,
    required this.panelY,
    required this.dragging,
    required this.dragOffsetX,
    required this.dragOffsetY,
    this.pointerCaptured = false,
    this.panelWidth = 40,
    this.marginRight = 2,
    this.marginTop = 0,
    this.marginBottom = 2,
    this.title = 'Render Metrics',
    this.rendererLabel = 'UV',
    this.mode = DebugOverlayMode.metrics,
    this.messageEntries = const <DevToolsMessageEntry>[],
    this.outputEntries = const <OutputLogEntry>[],
    this.maxDisplayMessages = 8,
    this.maxDisplayOutput = 8,
  });

  // Cached panel render - only rebuild when data changes.
  String? _cachedPanel;
  int _cachedPanelWidth = 0;
  int _cachedPanelHeight = 0;
  int _cachedCacheKey = 0;

  factory DebugOverlayModel.initial({
    bool enabled = false,
    int terminalWidth = 0,
    int terminalHeight = 0,
    String title = 'Render Metrics',
    String rendererLabel = 'UV',
    int panelWidth = 40,
    int marginRight = 2,
    int marginTop = 0,
    int marginBottom = 2,
  }) {
    return DebugOverlayModel(
      enabled: enabled,
      terminalWidth: terminalWidth,
      terminalHeight: terminalHeight,
      metrics: null,
      customMetrics: const <String, String>{},
      panelX: null,
      panelY: null,
      dragging: false,
      dragOffsetX: 0,
      dragOffsetY: 0,
      panelWidth: panelWidth,
      marginRight: marginRight,
      marginTop: marginTop,
      marginBottom: marginBottom,
      title: title,
      rendererLabel: rendererLabel,
    );
  }

  final bool enabled;
  final int terminalWidth;
  final int terminalHeight;
  final uv.RenderMetrics? metrics;
  final Map<String, String> customMetrics;

  /// Stored top-left position. When null, uses default placement.
  final int? panelX;
  final int? panelY;

  // Drag state.
  final bool dragging;
  final int dragOffsetX;
  final int dragOffsetY;

  /// Whether a press began on this panel and its release belongs to it.
  final bool pointerCaptured;

  // Layout config.
  final int panelWidth;
  final int marginRight;
  final int marginTop;
  final int marginBottom;
  final String title;
  final String rendererLabel;

  /// Which sections to display. Defaults to [DebugOverlayMode.metrics].
  final DebugOverlayMode mode;

  /// Recent message log entries to display in the *Messages* section.
  ///
  /// Typically sourced from [ArtisanalDevTools.messageLog]. Entries should
  /// be ordered newest-first for display (the overlay takes the first
  /// [maxDisplayMessages] entries).
  final List<DevToolsMessageEntry> messageEntries;

  /// Recent captured output entries to display in the *Output* section.
  ///
  /// Typically sourced from an [OutputLog]. Entries should be ordered
  /// newest-first for display (the overlay takes the first
  /// [maxDisplayOutput] entries).
  final List<OutputLogEntry> outputEntries;

  /// Maximum message entries shown in the panel.
  final int maxDisplayMessages;

  /// Maximum output entries shown in the panel.
  final int maxDisplayOutput;

  DebugOverlayModel copyWith({
    bool? enabled,
    int? terminalWidth,
    int? terminalHeight,
    uv.RenderMetrics? metrics,
    Map<String, String>? customMetrics,
    Object? panelX = _unset,
    Object? panelY = _unset,
    bool? dragging,
    int? dragOffsetX,
    int? dragOffsetY,
    bool? pointerCaptured,
    int? panelWidth,
    int? marginRight,
    int? marginTop,
    int? marginBottom,
    String? title,
    String? rendererLabel,
    DebugOverlayMode? mode,
    List<DevToolsMessageEntry>? messageEntries,
    List<OutputLogEntry>? outputEntries,
    int? maxDisplayMessages,
    int? maxDisplayOutput,
  }) {
    return DebugOverlayModel(
      enabled: enabled ?? this.enabled,
      terminalWidth: terminalWidth ?? this.terminalWidth,
      terminalHeight: terminalHeight ?? this.terminalHeight,
      metrics: metrics ?? this.metrics,
      customMetrics: customMetrics ?? this.customMetrics,
      panelX: panelX == _unset ? this.panelX : panelX as int?,
      panelY: panelY == _unset ? this.panelY : panelY as int?,
      dragging: dragging ?? this.dragging,
      dragOffsetX: dragOffsetX ?? this.dragOffsetX,
      dragOffsetY: dragOffsetY ?? this.dragOffsetY,
      pointerCaptured: pointerCaptured ?? this.pointerCaptured,
      panelWidth: panelWidth ?? this.panelWidth,
      marginRight: marginRight ?? this.marginRight,
      marginTop: marginTop ?? this.marginTop,
      marginBottom: marginBottom ?? this.marginBottom,
      title: title ?? this.title,
      rendererLabel: rendererLabel ?? this.rendererLabel,
      mode: mode ?? this.mode,
      messageEntries: messageEntries ?? this.messageEntries,
      outputEntries: outputEntries ?? this.outputEntries,
      maxDisplayMessages: maxDisplayMessages ?? this.maxDisplayMessages,
      maxDisplayOutput: maxDisplayOutput ?? this.maxDisplayOutput,
    );
  }

  DebugOverlayModel toggle() {
    final next = copyWith(
      enabled: !enabled,
      dragging: false,
      pointerCaptured: false,
    );
    return next.enabled ? next._clampStoredPosition() : next;
  }

  DebugOverlayModel setEnabled(bool v) => v == enabled
      ? this
      : copyWith(
          enabled: v,
          dragging: v && dragging,
          pointerCaptured: v && pointerCaptured,
        );

  /// Cycles through [DebugOverlayMode] values.
  ///
  /// Preserves the selected position; composition clamps the new panel size
  /// to the terminal bounds.
  DebugOverlayModel cycleMode() {
    final modes = DebugOverlayMode.values;
    final next = modes[(mode.index + 1) % modes.length];
    return selectMode(next);
  }

  /// Selects a tab while keeping a manually positioned panel on screen.
  DebugOverlayModel selectMode(DebugOverlayMode value) =>
      copyWith(mode: value, dragging: false)._clampStoredPosition();

  /// Updates overlay state and reports whether the message was consumed.
  ({DebugOverlayModel model, Cmd? cmd, bool consumed}) update(Msg msg) {
    switch (msg) {
      case RenderMetricsMsg(:final metrics):
        return (model: copyWith(metrics: metrics), cmd: null, consumed: false);

      case WindowSizeMsg(:final width, :final height):
        final next = copyWith(terminalWidth: width, terminalHeight: height);
        // Clamp stored position if set.
        if (next.panelX != null || next.panelY != null) {
          final (:x, :y, :w, :h) = next._panelRect();
          final clampedX = x.clamp(0, (width - w).clamp(0, width));
          final clampedY = y.clamp(0, (height - h).clamp(0, height));
          return (
            model: next.copyWith(panelX: clampedX, panelY: clampedY),
            cmd: null,
            consumed: false,
          );
        }
        return (model: next, cmd: null, consumed: false);

      case MouseMsg(:final x, :final y, :final button, :final action):
        if (!enabled) return (model: this, cmd: null, consumed: false);

        // When dragging, consume ALL mouse events to prevent selection bleed.
        if (dragging) {
          if (action == MouseAction.release) {
            return (
              model: copyWith(dragging: false, pointerCaptured: false),
              cmd: null,
              consumed: true,
            );
          }
          if (action == MouseAction.motion) {
            final bounds = panelBounds;
            final maxX = (terminalWidth - bounds.w).clamp(0, terminalWidth);
            final maxY = (terminalHeight - bounds.h).clamp(0, terminalHeight);
            final nx = (x - dragOffsetX).clamp(0, maxX);
            final ny = (y - dragOffsetY).clamp(0, maxY);
            return (
              model: copyWith(panelX: nx, panelY: ny),
              cmd: null,
              consumed: true,
            );
          }
          return (model: this, cmd: null, consumed: true);
        }

        if (pointerCaptured) {
          return (
            model: action == MouseAction.release
                ? copyWith(pointerCaptured: false)
                : this,
            cmd: null,
            consumed: true,
          );
        }

        // Tabs and the title bar have distinct pointer actions. Neither takes
        // keyboard focus from the application.
        if (action == MouseAction.press && button == MouseButton.left) {
          final tab = _tabAt(x, y);
          if (tab != null) {
            return (
              model: selectMode(tab).copyWith(pointerCaptured: true),
              cmd: null,
              consumed: true,
            );
          }
          final bounds = panelBounds;
          if (containsPoint(x, y) && y == bounds.y) {
            return (
              model: copyWith(
                panelX: bounds.x,
                panelY: bounds.y,
                dragging: true,
                pointerCaptured: true,
                dragOffsetX: x - bounds.x,
                dragOffsetY: y - bounds.y,
              ),
              cmd: null,
              consumed: true,
            );
          }
        }

        // Do not activate application buttons hidden behind the opaque panel.
        if (action == MouseAction.press &&
            button == MouseButton.left &&
            containsPoint(x, y)) {
          return (
            model: copyWith(pointerCaptured: true),
            cmd: null,
            consumed: true,
          );
        }
        return (model: this, cmd: null, consumed: false);

      default:
        return (model: this, cmd: null, consumed: false);
    }
  }

  /// Renders just the debug panel (cached for performance).
  String panel({int? terminalWidthOverride}) {
    final m = metrics;
    final currentFrame = m?.frameCount ?? 0;
    final customHash = Object.hashAll(
      customMetrics.entries.map((e) => Object.hash(e.key, e.value)),
    );

    // Include mode, message count, and output count in cache key.
    final messageHash = Object.hashAll(
      messageEntries.map(
        (entry) => Object.hash(
          entry.timestamp,
          entry.messageType,
          entry.summary,
          entry.processingTime,
        ),
      ),
    );
    final outputHash = Object.hashAll(
      outputEntries.map(
        (entry) => Object.hash(entry.timestamp, entry.source, entry.line),
      ),
    );
    final cacheKey = Object.hash(
      currentFrame,
      m?.deliveredFps,
      m?.targetFps,
      m?.p95FrameTime,
      panelWidth,
      terminalWidthOverride ?? terminalWidth,
      terminalHeight,
      title,
      rendererLabel,
      maxDisplayMessages,
      maxDisplayOutput,
      customHash,
      mode,
      messageHash,
      outputHash,
    );

    // Use cached panel if nothing has changed.
    if (_cachedPanel != null && _cachedCacheKey == cacheKey) {
      return _cachedPanel!;
    }

    final label = Style().foreground(Colors.yellow).bold();
    final dim = Style().dim();
    final content = StringBuffer();
    final tabs = DebugOverlayMode.values.map(_tabLabel).join(' ');
    content
      ..writeln(dim.render(tabs))
      ..writeln();

    // --- Metrics section ---
    if (mode == DebugOverlayMode.metrics) {
      final avgFrameTimeUs = m?.averageFrameTime.inMicroseconds ?? 0;
      final p95FrameTime = m?.p95FrameTime ?? Duration.zero;
      final avgRenderTimeUs = m?.averageRenderDuration.inMicroseconds ?? 0;
      final frameCount = m?.frameCount ?? 0;
      final skippedFrames = m?.skippedFrames ?? 0;
      final renderPct = m?.renderTimePercentage ?? 0.0;
      final fpsText = m == null || m.frameCount == 0
          ? 'pending'
          : _formatFpsHeadline(m);

      content
        ..writeln('${label.render('FPS:')} $fpsText')
        ..writeln(
          '${label.render('Frame Time:')} ${(avgFrameTimeUs / 1000).toStringAsFixed(2)}ms '
          '(p95 ${(p95FrameTime.inMicroseconds / 1000).toStringAsFixed(2)}ms)',
        )
        ..writeln(
          '${label.render('Render Time:')} $avgRenderTimeUsµs '
          '(${renderPct.toStringAsFixed(1)}%)',
        )
        ..writeln(
          '${label.render('Frames:')} $frameCount (skipped: $skippedFrames)',
        )
        ..writeln('${label.render('Cells:')} ${terminalWidth * terminalHeight}')
        ..writeln('${label.render('Renderer:')} $rendererLabel');

      for (final entry in customMetrics.entries) {
        content.writeln('${label.render('${entry.key}:')} ${entry.value}');
      }
    }

    // --- Messages section ---
    if (mode == DebugOverlayMode.messages) {
      if (messageEntries.isEmpty) {
        content.writeln(dim.render('(no messages)'));
      } else {
        final display = messageEntries.take(maxDisplayMessages);
        for (final entry in display) {
          final elapsed = entry.processingTime.inMicroseconds;
          final line = '${entry.summary}  ${dim.render('$elapsed\u00b5s')}';
          // Truncate to fit panel width (leaving room for borders + padding).
          final maxLen = panelWidth - 4;
          if (Style.visibleLength(line) > maxLen && maxLen > 3) {
            content.writeln(
              '${_truncateVisible(line, maxLen - 3)}${dim.render('...')}',
            );
          } else {
            content.writeln(line);
          }
        }
        if (messageEntries.length > maxDisplayMessages) {
          content.writeln(
            dim.render('(+${messageEntries.length - maxDisplayMessages} more)'),
          );
        }
      }
    }

    // --- Output section ---
    if (mode == DebugOverlayMode.output) {
      if (outputEntries.isEmpty) {
        content.writeln(dim.render('(no output)'));
      } else {
        final display = outputEntries.take(maxDisplayOutput);
        for (final entry in display) {
          final prefix = entry.source.name == 'stderr'
              ? Style().foreground(Colors.red).render('err')
              : '';
          final lineText = prefix.isNotEmpty
              ? '$prefix ${entry.line}'
              : entry.line;
          final maxLen = panelWidth - 4;
          if (Style.visibleLength(lineText) > maxLen && maxLen > 3) {
            content.writeln(
              '${_truncateVisible(lineText, maxLen - 3)}${dim.render('...')}',
            );
          } else {
            content.writeln(lineText);
          }
        }
        if (outputEntries.length > maxDisplayOutput) {
          content.writeln(
            dim.render('(+${outputEntries.length - maxDisplayOutput} more)'),
          );
        }
      }
    }

    // Determine panel title based on mode.
    final panelTitle = switch (mode) {
      DebugOverlayMode.metrics => title,
      DebugOverlayMode.messages => 'Messages',
      DebugOverlayMode.output => 'Captured Output',
    };

    final rendered = PanelComponent(
      title: panelTitle,
      content: content.toString().trimRight(),
      width: panelWidth,
      renderConfig: RenderConfig(
        // Keep panel construction valid in small terminals; composition
        // clips the completed panel to the actual viewport.
        terminalWidth: mathMax(
          tabs.length + 4,
          mathMax(panelWidth, terminalWidthOverride ?? terminalWidth),
        ),
      ),
    ).render();

    // Cache the result.
    _cachedPanel = rendered;
    _cachedCacheKey = cacheKey;
    final lines = rendered.split('\n');
    _cachedPanelHeight = lines.length;
    _cachedPanelWidth = lines.fold(
      0,
      (width, line) => mathMax(width, Style.visibleLength(line)),
    );

    return rendered;
  }

  /// Overlays the debug panel above [base] using direct string manipulation.
  ///
  /// If not enabled, returns [base] unchanged.
  ///
  /// This is a lightweight alternative to using the UV Compositor, avoiding
  /// the overhead of Canvas allocation and cell-by-cell rendering.
  String compose(String base) {
    if (!enabled) return base;
    final p = panel();
    final bounds = panelBounds;

    // Fast path: overlay panel onto base using string manipulation
    return _overlayStrings(
      base,
      p,
      bounds.x,
      bounds.y,
      terminalWidth,
      terminalHeight,
    );
  }

  /// Truncates [s] to [maxVisible] visible characters, preserving ANSI.
  static String _truncateVisible(String s, int maxVisible) {
    return _truncateAtVisiblePos(s, maxVisible);
  }

  /// Overlays [overlay] onto [base] at position (x, y) using string manipulation.
  /// Much faster than Compositor for simple overlays.
  static String _overlayStrings(
    String base,
    String overlay,
    int x,
    int y,
    int screenW,
    int screenH,
  ) {
    final baseLines = base.split('\n');
    final overlayLines = overlay.split('\n');

    // Ensure we have enough base lines
    while (baseLines.length < screenH) {
      baseLines.add('');
    }

    // Overlay each line
    for (
      var i = 0;
      i < overlayLines.length && (y + i) < baseLines.length;
      i++
    ) {
      final targetY = y + i;
      if (targetY < 0) continue;

      final baseLine = baseLines[targetY];
      final overlayLine = overlayLines[i];

      baseLines[targetY] = _overlayLine(baseLine, overlayLine, x, screenW);
    }

    return baseLines.join('\n');
  }

  /// Overlays [overlay] onto [base] at column [x].
  static String _overlayLine(String base, String overlay, int x, int screenW) {
    if (x >= screenW) return base;

    final baseVisLen = Style.visibleLength(base);
    final available = screenW - x;
    final overlayVisLen = Style.visibleLength(overlay).clamp(0, available);
    if (overlayVisLen == 0) return base;

    // Slice by terminal cells, not Dart code units. In particular, markdown
    // links contain zero-width OSC 8 sequences (terminated by either BEL or
    // ST), and wide graphemes occupy two cells. Cutting either by character
    // count can leave a partial OSC sequence in the next layer.
    final buf = StringBuffer();
    if (x > 0) {
      if (baseVisLen <= x) {
        buf
          ..write(base)
          ..write(' ' * (x - baseVisLen));
      } else {
        buf.write(uv.clipAnsiByCells(base, 0, x));
      }
    }

    // The base pen must not leak into the opaque panel (notably an OSC 8
    // hyperlink). Restore the base pen at the suffix boundary below.
    buf
      ..write(Ansi.reset)
      ..write(uv.UvAnsi.resetHyperlinkSt())
      ..write(uv.clipAnsiByCells(overlay, 0, overlayVisLen))
      // Cutting at the final visible cell may omit trailing pen resets.
      // A default-styled suffix has no opening state of its own.
      ..write(Ansi.reset)
      ..write(uv.UvAnsi.resetHyperlinkSt());

    final endX = x + overlayVisLen;
    if (baseVisLen > endX) {
      buf.write(uv.clipAnsiByCells(base, endX, baseVisLen));
    }

    return buf.toString();
  }

  /// Truncates a string at the given visible position, preserving ANSI codes.
  static String _truncateAtVisiblePos(String s, int visPos) {
    if (visPos <= 0) return '';
    return uv.cutAnsiByCells(s, 0, visPos);
  }

  ({int w, int h}) _panelSize() {
    // Ensure panel is rendered to populate cache
    panel();
    return (w: _cachedPanelWidth, h: _cachedPanelHeight);
  }

  /// Current panel height based on cached render data.
  ///
  /// Renders the panel if necessary so input and painting use the same size.
  int get panelHeight => _panelSize().h;

  /// Rendered bounds shared by composition and pointer input.
  ({int x, int y, int w, int h}) get panelBounds => _panelRect();

  /// Whether a terminal coordinate lies on the visible part of this panel.
  bool containsPoint(int x, int y) {
    final bounds = panelBounds;
    return x >= 0 &&
        y >= 0 &&
        x < terminalWidth &&
        y < terminalHeight &&
        x >= bounds.x &&
        x < bounds.x + bounds.w &&
        y >= bounds.y &&
        y < bounds.y + bounds.h;
  }

  String _tabLabel(DebugOverlayMode value) =>
      value == mode ? '[${value.name}]' : value.name;

  DebugOverlayMode? _tabAt(int x, int y) {
    final bounds = panelBounds;
    if (!containsPoint(x, y) || y != bounds.y + 1) return null;
    // PanelComponent has one border cell and one horizontal padding cell.
    var column = bounds.x + 2;
    for (final value in DebugOverlayMode.values) {
      final end = column + _tabLabel(value).length;
      if (x >= column && x < end) return value;
      column = end + 1;
    }
    return null;
  }

  ({int x, int y, int w, int h}) _panelRect() {
    final (:w, :h) = _panelSize();
    // Explicit caller coordinates may intentionally clip a panel. Interactive
    // dragging/resizing/tab changes clamp those coordinates at the update.
    final x =
        panelX ??
        (terminalWidth - w - marginRight).clamp(
          0,
          mathMax(0, terminalWidth - w),
        );
    final y =
        panelY ??
        (terminalHeight - h - marginBottom).clamp(
          0,
          mathMax(0, terminalHeight - h),
        );
    return (x: x, y: y, w: w, h: h);
  }

  DebugOverlayModel _clampStoredPosition() {
    if (panelX == null && panelY == null) return this;
    final (:w, :h) = _panelSize();
    return copyWith(
      panelX: panelX?.clamp(0, mathMax(0, terminalWidth - w)),
      panelY: panelY?.clamp(0, mathMax(0, terminalHeight - h)),
    );
  }
}

const _unset = Object();

int mathMax(int a, int b) => a > b ? a : b;
