import 'dart:collection';
import 'dart:math' as math;

import 'package:artisanal/style.dart';
import 'package:artisanal/tui.dart';
import 'package:artisanal/uv.dart'
    show Canvas, UvRgb, UvStyle, drawMeter, drawSparklineRow, rect;

/// Runtime settings shared by terminal and browser sessions.
List<ProgramOption> programOptions() => [
  .fullScreen(),
  .fps(DashboardModel.tickFps),
];

/// A multi-panel ticking dashboard built on [FrameView] and UV draw painters.
///
/// Run with:
///
/// ```sh
/// dart run example/tui/dashboard_demo.dart
/// ```
///
/// The shell is a single TEA model over a headless [DashboardCore]. The core
/// owns a deterministic seeded series with a rolling 256-entry CPU history, a
/// simulated clock, and a rolling event log; [DashboardModel] feeds it runtime
/// frame ticks and forwards `space` (pause/resume) and `q` (quit).
///
/// Panels are sized with [FrameLayout]. The sparkline and meters are painted by
/// Ultraviolet's [drawSparklineRow] and [drawMeter] — this demo only supplies
/// data, rectangles, and colors.
Future<void> main() async {
  await runProgram(DashboardModel(), options: programOptions());
}

/// Formats [time] as a zero-padded `HH:MM:SS` clock label.
String formatDashboardClock(DateTime time) {
  String two(int value) => value.toString().padLeft(2, '0');
  return '${two(time.hour)}:${two(time.minute)}:${two(time.second)}';
}

/// Visual severity of a [DashboardEvent].
enum DashboardEventKind { info, ok, warn }

/// One entry in the scrolling dashboard event log.
final class DashboardEvent {
  /// Creates an event stamped at [time].
  const DashboardEvent({
    required this.time,
    required this.kind,
    required this.message,
  });

  /// Simulated clock time when the event was emitted.
  final DateTime time;

  /// Severity used for coloring and display.
  final DashboardEventKind kind;

  /// Human-readable event text.
  final String message;

  /// `HH:MM:SS` timestamp label.
  String get clock => formatDashboardClock(time);

  @override
  String toString() => '$clock ${kind.name} $message';
}

/// Headless, deterministic dashboard state.
///
/// Everything time-related advances through [tick], so tests can drive the
/// model with explicit deltas instead of a real timer. Series values and log
/// messages come from a `math.Random(seed)` stream, making identical seeds and
/// tick sequences reproducible while different seeds diverge.
final class DashboardCore {
  /// Creates a dashboard core.
  ///
  /// [startTime] defaults to `DateTime.now()` for the live demo; pass a fixed
  /// value for deterministic clocks in tests. [historyLength] defaults to 256
  /// samples and is prefilled from the seeded generator so the sparkline has
  /// shape on the first frame.
  DashboardCore({
    int seed = 7,
    DateTime? startTime,
    Duration sampleInterval = const Duration(milliseconds: 250),
    int historyLength = 256,
    int maxEvents = 200,
  }) : assert(sampleInterval > Duration.zero),
       assert(historyLength > 0),
       assert(maxEvents > 0),
       seed = seed,
       sampleInterval = sampleInterval,
       historyLength = historyLength,
       maxEvents = maxEvents,
       _clock = startTime ?? DateTime.now(),
       _random = math.Random(seed) {
    for (var i = 0; i < historyLength; i++) {
      _advanceSeries();
      _cpuHistory.add(_cpu);
    }
    _events.add(
      DashboardEvent(
        time: _clock,
        kind: DashboardEventKind.info,
        message: 'dashboard started (seed $seed)',
      ),
    );
  }

  /// Seed used by the deterministic series and event generator.
  final int seed;

  /// Simulated time between generated samples.
  final Duration sampleInterval;

  /// Maximum number of history entries retained per series.
  final int historyLength;

  /// Maximum number of event-log entries retained.
  final int maxEvents;

  final math.Random _random;
  final List<double> _cpuHistory = <double>[];
  final List<DashboardEvent> _events = <DashboardEvent>[];

  /// Rolling CPU history, bounded to [historyLength] entries.
  late final UnmodifiableListView<double> cpuHistory =
      UnmodifiableListView<double>(_cpuHistory);

  /// Rolling event log, bounded to [maxEvents] entries.
  late final UnmodifiableListView<DashboardEvent> events =
      UnmodifiableListView<DashboardEvent>(_events);

  DateTime _clock;
  Duration _pending = Duration.zero;
  double _cpu = 46;
  double _memory = 58;
  double _network = 38;
  int _sampleIndex = 0;
  bool _paused = false;

  /// Simulated clock.
  DateTime get clock => _clock;

  /// Whether the dashboard is paused (ticks are ignored).
  bool get paused => _paused;

  /// Current CPU percentage (0..100).
  double get cpu => _cpu;

  /// Current memory percentage (0..100).
  double get memory => _memory;

  /// Current normalized network percentage (0..100).
  double get network => _network;

  /// Number of samples emitted after construction.
  int get sampleCount => _sampleIndex;

  /// Pauses or resumes ticking.
  void setPaused(bool value) => _paused = value;

  /// Toggles [paused].
  void togglePause() => _paused = !_paused;

  /// Advances the simulated clock and series by [delta].
  ///
  /// While [paused], nothing changes. Otherwise the clock advances by the full
  /// delta and one sample is emitted for each whole [sampleInterval] elapsed.
  /// A single tick emits at most [historyLength] samples so a huge delta cannot
  /// stall the UI; any leftover whole intervals are dropped in that case.
  void tick(Duration delta) {
    if (_paused || delta <= Duration.zero) return;
    _clock = _clock.add(delta);
    _pending += delta;
    var emitted = 0;
    while (_pending >= sampleInterval && emitted < historyLength) {
      _pending -= sampleInterval;
      _emitSample();
      emitted++;
    }
    if (emitted == historyLength && _pending >= sampleInterval) {
      _pending = Duration.zero;
    }
  }

  void _advanceSeries() {
    _cpu = _nextValue(_cpu, center: 46, swing: 10, pull: 0.06);
    _memory = _nextValue(_memory, center: 58, swing: 3.5, pull: 0.04);
    _network = _nextValue(_network, center: 38, swing: 16, pull: 0.07);
  }

  double _nextValue(
    double current, {
    required double center,
    required double swing,
    required double pull,
  }) {
    final noise = (_random.nextDouble() - 0.5) * 2 * swing;
    final next = current + noise + (center - current) * pull;
    return next.clamp(2.0, 98.0).toDouble();
  }

  void _emitSample() {
    _advanceSeries();
    _sampleIndex++;
    _cpuHistory.add(_cpu);
    if (_cpuHistory.length > historyLength) {
      _cpuHistory.removeRange(0, _cpuHistory.length - historyLength);
    }
    _events.add(_buildEvent());
    if (_events.length > maxEvents) {
      _events.removeRange(0, _events.length - maxEvents);
    }
  }

  DashboardEvent _buildEvent() {
    if (_cpu >= 88) {
      return DashboardEvent(
        time: _clock,
        kind: DashboardEventKind.warn,
        message: 'cpu ${_cpu.toStringAsFixed(1)}% above threshold',
      );
    }
    if (_memory >= 92) {
      return DashboardEvent(
        time: _clock,
        kind: DashboardEventKind.warn,
        message: 'memory ${_memory.toStringAsFixed(1)}% above threshold',
      );
    }
    final roll = _random.nextInt(10);
    final detail = 1 + _random.nextInt(40);
    if (roll == 0) {
      return DashboardEvent(
        time: _clock,
        kind: DashboardEventKind.warn,
        message: 'queue depth $detail waiting',
      );
    }
    if (roll < 4) {
      return DashboardEvent(
        time: _clock,
        kind: DashboardEventKind.ok,
        message: 'ingest batch #$_sampleIndex committed ($detail rows)',
      );
    }
    if (roll < 7) {
      return DashboardEvent(
        time: _clock,
        kind: DashboardEventKind.info,
        message: 'cache hit ratio ${80 + _random.nextInt(20)}%',
      );
    }
    return DashboardEvent(
      time: _clock,
      kind: DashboardEventKind.info,
      message:
          'worker pool ${4 + _random.nextInt(5)} threads active · '
          'p95 ${10 + _random.nextInt(35)}ms',
    );
  }
}

/// TEA model wrapping [DashboardCore].
///
/// Runtime [FrameTickMsg]s advance the core; `space` toggles pause, `q` quits.
/// Keeping the state in [DashboardCore] lets tests tick deterministically
/// without starting a terminal loop.
final class DashboardModel implements Model, FrameTickModel {
  /// Creates the model, optionally wrapping an existing [core].
  DashboardModel({DashboardCore? core}) : core = core ?? DashboardCore();

  /// Headless dashboard state.
  final DashboardCore core;

  /// Ticks per second used by the demo's frame tick loop.
  static const int tickFps = 30;

  @override
  bool get wantsFrameTicks => !core.paused;

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    switch (msg) {
      case FrameTickMsg(:final delta):
        core.tick(delta);
      case KeyMsg(key: Key(type: KeyType.space)):
      case KeyMsg(key: Key(type: KeyType.runes, runes: [0x20])):
        core.togglePause();
      case KeyMsg(key: Key(type: KeyType.runes, runes: [0x71])):
        return (this, Cmd.quit());
      case _:
        break;
    }
    return (this, null);
  }

  @override
  Object view() => FrameView(
    content: fallbackText(),
    windowTitle: 'Artisanal dashboard demo',
    paint: (frame) => frame.render(DashboardFrame(core), frame.area),
  );

  /// Plain-text fallback for renderers that do not support [FrameView].
  String fallbackText() {
    final buffer = StringBuffer()
      ..writeln(
        'ARTISANAL DASHBOARD  clock ${formatDashboardClock(core.clock)}  '
        '${core.paused ? 'PAUSED' : 'LIVE'}',
      )
      ..writeln(
        'cpu ${core.cpu.toStringAsFixed(1)}%   '
        'mem ${core.memory.toStringAsFixed(1)}%   '
        'net ${core.network.toStringAsFixed(1)}%',
      );
    for (final event in core.events.reversed.take(5).toList().reversed) {
      buffer.writeln(event.toString());
    }
    return buffer.toString().trimRight();
  }
}

/// Frame renderer for [DashboardCore].
///
/// Reads core state only. Panels are allocated with [FrameLayout] and painted
/// through artisanal [Style] borders plus Ultraviolet draw painters for the
/// sparkline and meters.
final class DashboardFrame implements FrameRenderable {
  /// Creates a frame renderer for [core].
  const DashboardFrame(this.core);

  /// Headless dashboard state.
  final DashboardCore core;

  @override
  void render(Frame frame, FrameArea area) {
    if (area.width <= 0 || area.height <= 0) return;
    if (area.width < 30 || area.height < 12) {
      frame.write(
        Style()
            .foreground(Colors.yellow)
            .render(_fit(' resize terminal (need 30x12)', area.width)),
        target: area,
        wrap: false,
      );
      return;
    }

    final sections = FrameLayout.vertical(area, const [
      FrameLength(1),
      FrameFill(),
      FrameLength(1),
    ]);
    frame.write(_header(sections[0]), target: sections[0], wrap: false);
    _paintBody(frame, sections[1]);
    frame.write(_footer(sections[2]), target: sections[2], wrap: false);
  }

  String _header(FrameArea area) {
    final state = core.paused ? 'PAUSED' : 'LIVE';
    final left = area.width < 44 ? ' DASH' : ' ARTISANAL DASHBOARD';
    final right = 'clock ${formatDashboardClock(core.clock)}  [$state] ';
    final gap = area.width - left.length - right.length;
    if (area.width <= 0) return '';
    if (gap >= 0) {
      final leftStyled = Style().foreground(Colors.cyan).bold().render(left);
      final rightStyled = Style()
          .foreground(core.paused ? Colors.yellow : Colors.green)
          .bold()
          .render(right);
      return '$leftStyled${' ' * gap}$rightStyled';
    }
    return Style()
        .foreground(Colors.cyan)
        .bold()
        .render(
          _fit(
            '$left clock ${formatDashboardClock(core.clock)} [$state]',
            area.width,
          ),
        );
  }

  String _footer(FrameArea area) {
    final text =
        ' space: pause/resume   q: quit   sample '
        '${core.sampleInterval.inMilliseconds}ms   history ${core.cpuHistory.length}';
    return Style().foreground(Colors.gray).render(_fit(text, area.width));
  }

  void _paintBody(Frame frame, FrameArea area) {
    if (area.width <= 0 || area.height <= 0) return;
    if (area.width >= 72) {
      final columns = FrameLayout.horizontal(area, const [
        FramePercentage(44),
        FrameFill(),
      ], gap: 1);
      final left = FrameLayout.vertical(columns[0], const [
        FramePercentage(42),
        FrameFill(),
      ]);
      _paintSparkline(frame, left[0]);
      _paintMeters(frame, left[1]);
      _paintLog(frame, columns[1]);
    } else {
      final rows = FrameLayout.vertical(area, const [
        FramePercentage(34),
        FramePercentage(33),
        FrameFill(),
      ]);
      _paintSparkline(frame, rows[0]);
      _paintMeters(frame, rows[1]);
      _paintLog(frame, rows[2]);
    }
  }

  void _paintSparkline(Frame frame, FrameArea area) {
    if (area.width < 2 || area.height < 2) return;
    final innerWidth = area.width - 2;
    final stats = _historyStats(core.cpuHistory);
    _writePanel(frame, area, <String>[
      Style()
          .foreground(Colors.yellow)
          .bold()
          .render('SPARKLINE · ${core.cpuHistory.length} samples'),
      _sparklineRow(innerWidth, core.cpuHistory),
      Style()
          .foreground(Colors.gray)
          .render(
            _fit(
              'now ${core.cpu.toStringAsFixed(1)}%  '
              'min ${stats.min.toStringAsFixed(1)}%  '
              'max ${stats.max.toStringAsFixed(1)}%',
              innerWidth,
            ),
          ),
    ]);
  }

  void _paintMeters(Frame frame, FrameArea area) {
    if (area.width < 2 || area.height < 2) return;
    final innerWidth = area.width - 2;
    _writePanel(frame, area, <String>[
      Style().foreground(Colors.yellow).bold().render('METERS'),
      _meterRow('CPU', core.cpu, innerWidth),
      _meterRow('MEM', core.memory, innerWidth),
      _meterRow('NET', core.network, innerWidth),
    ]);
  }

  void _paintLog(Frame frame, FrameArea area) {
    if (area.width < 2 || area.height < 2) return;
    final innerWidth = area.width - 2;
    final innerHeight = area.height - 2;
    final rows = <String>[
      Style()
          .foreground(Colors.yellow)
          .bold()
          .render('EVENT LOG · ${core.events.length} events'),
    ];
    final maxLines = innerHeight - 1;
    if (maxLines > 0) {
      final events = core.events;
      final visible = events.length > maxLines
          ? events.sublist(events.length - maxLines)
          : events;
      for (final event in visible) {
        final kind = switch (event.kind) {
          DashboardEventKind.info => 'INFO',
          DashboardEventKind.ok => 'OK  ',
          DashboardEventKind.warn => 'WARN',
        };
        final kindColor = switch (event.kind) {
          DashboardEventKind.info => Colors.cyan,
          DashboardEventKind.ok => Colors.green,
          DashboardEventKind.warn => Colors.yellow,
        };
        rows.add(
          _fit(
            '${Style().foreground(Colors.gray).render(event.clock)} '
            '${Style().foreground(kindColor).bold().render(kind)} '
            '${Style().foreground(Colors.white).render(event.message)}',
            innerWidth,
          ),
        );
      }
    }
    _writePanel(frame, area, rows);
  }

  void _writePanel(Frame frame, FrameArea area, List<String> rows) {
    if (area.width < 2 || area.height < 2) return;
    final innerWidth = area.width - 2;
    final innerHeight = area.height - 2;
    final fitted = <String>[];
    for (var i = 0; i < innerHeight; i++) {
      fitted.add(i < rows.length ? _fit(rows[i], innerWidth) : '');
    }
    final box = Style()
        .border(Border.rounded)
        .borderForeground(Colors.gray)
        .width(innerWidth)
        .render(fitted.join('\n'));
    frame.write(box, target: area, wrap: false);
  }

  String _sparklineRow(int width, List<double> values) {
    if (width <= 0) return '';
    final canvas = Canvas(width, 1);
    drawSparklineRow(
      canvas,
      rect(0, 0, width, 1),
      values,
      style: const UvStyle(fg: UvRgb(86, 204, 242)),
    );
    final rendered = canvas.render(trimTrailing: false);
    canvas.dispose();
    return rendered;
  }

  String _meterRow(String label, double value, int innerWidth) {
    final labelText = label.padRight(4);
    final percent = '${value.round().clamp(0, 100).toString().padLeft(3)}%';
    const separators = 2;
    final barWidth =
        innerWidth - labelText.length - separators - percent.length;
    if (barWidth < 4) {
      return _fit('$labelText $percent', innerWidth);
    }
    final bar = _meterBar(
      barWidth,
      (value / 100).clamp(0.0, 1.0).toDouble(),
      _meterColor(value),
    );
    return '${Style().foreground(Colors.white).bold().render(labelText)} '
        '$bar '
        '${Style().foreground(Colors.gray).render(percent)}';
  }

  String _meterBar(int width, double value, UvRgb color) {
    final canvas = Canvas(width, 1);
    drawMeter(
      canvas,
      rect(0, 0, width, 1),
      value,
      fillStyle: UvStyle(fg: color),
      trackStyle: const UvStyle(fg: UvRgb(66, 82, 104)),
    );
    final rendered = canvas.render(trimTrailing: false);
    canvas.dispose();
    return rendered;
  }

  UvRgb _meterColor(double value) {
    if (value >= 85) return const UvRgb(248, 112, 112);
    if (value >= 65) return const UvRgb(248, 204, 92);
    return const UvRgb(104, 216, 140);
  }

  ({double min, double max}) _historyStats(List<double> values) {
    if (values.isEmpty) return (min: 0, max: 0);
    var min = values.first;
    var max = values.first;
    for (final value in values) {
      if (value < min) min = value;
      if (value > max) max = value;
    }
    return (min: min, max: max);
  }
}

String _fit(String text, int width) {
  if (width <= 0) return '';
  final clipped = Style().maxWidth(width).render(text);
  final visible = Style.visibleLength(clipped);
  return visible >= width ? clipped : '$clipped${' ' * (width - visible)}';
}
