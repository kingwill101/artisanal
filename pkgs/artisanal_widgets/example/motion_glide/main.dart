// Motion & Glide — widget proof port of the tui `motion`/`glide` examples.
//
// Proves the shared motion stack in the widget framework:
// - selection highlight springs between rows via ImplicitlyAnimatedWidget(motion:)
// - sliding panel is driven by SpringMotion through AnimationController.animateWith
// - count-up metric uses TransitionMotion through animateWith
// - ultraviolet painters (sparkline, meter, braille chart, PixelCanvas) render
//   values sampled from those simulations
// - MotionScope reduces motion to immediate snaps
//
// Run with: dart run example/motion_glide/main.dart

import 'package:artisanal/style.dart' hide Padding, Align;
import 'package:artisanal/terminal.dart' show KeyType;
import 'package:artisanal/tui.dart' as tui;
import 'package:artisanal/uv.dart' as uv;
import 'package:artisanal_widgets/charting.dart' as charting;
import 'package:artisanal_widgets/widgets.dart' as w;

void main() async {
  await tui.runProgram(
    w.WidgetApp(MotionGlideDemo()),
    legacyOptions: const tui.ProgramOptions(
      altScreen: true,
      mouseMode: tui.MouseMode.none,
    ),
  );
}

const _items = <({String name, int total})>[
  (name: 'renderer', total: 420),
  (name: 'runtime', total: 680),
  (name: 'motion', total: 960),
  (name: 'charts', total: 1280),
];

/// Combined motion/glide proof screen.
class MotionGlideDemo extends w.StatefulWidget {
  MotionGlideDemo({super.key});

  /// Controller id for the sliding panel spring.
  static const panelControllerId = 'motion-glide-panel';

  /// Controller id for the count-up metric transition.
  static const metricControllerId = 'motion-glide-metric';

  @override
  w.State<MotionGlideDemo> createState() => MotionGlideDemoState();
}

/// State for [MotionGlideDemo].
///
/// Public so tests can drive deterministic animation ticks against the
/// controllers owned by the example.
class MotionGlideDemoState extends w.State<MotionGlideDemo>
    with w.AnimationMixin {
  static const _maxSamples = 20;
  static const _metricScale = 1500.0;

  late final w.AnimationController _panelController;
  late final w.SpringMotion _panelMotion;
  late final w.AnimationController _metricController;
  late final w.TransitionMotion _metricTransition;
  late final List<double> _panelHistory;
  late final List<double> _countHistory;

  int _selected = 0;
  int _metricTarget = _items.first.total;
  bool _panelOpen = true;
  bool _reduceMotion = false;

  /// Controller driving the sliding panel with [SpringMotion].
  w.AnimationController get panelController => _panelController;

  /// Controller driving the count-up metric with [TransitionMotion].
  w.AnimationController get metricController => _metricController;

  /// Currently selected list index.
  int get selectedIndex => _selected;

  /// Target value of the count-up metric.
  int get metricTarget => _metricTarget;

  /// Whether the sliding panel is targeted open.
  bool get panelOpen => _panelOpen;

  /// Whether the in-demo reduced-motion toggle is on.
  bool get reduceMotion => _reduceMotion;

  @override
  void initState() {
    super.initState();
    _panelHistory = List<double>.filled(_maxSamples, 1.0, growable: true);
    _countHistory = List<double>.filled(
      _maxSamples,
      _metricTarget.toDouble(),
      growable: true,
    );
    _panelController = createAnimationController(
      value: 1.0,
      fps: 60,
      id: MotionGlideDemo.panelControllerId,
    );
    _panelMotion = w.SpringMotion(value: 1.0, stiffness: 170, damping: 24);
    _metricController = createAnimationController(
      value: _metricTarget.toDouble(),
      lowerBound: 0,
      upperBound: _metricScale,
      fps: 60,
      id: MotionGlideDemo.metricControllerId,
    );
    _metricTransition = w.TransitionMotion(
      value: _metricTarget.toDouble(),
      duration: const Duration(milliseconds: 650),
      easing: w.easeOut,
    );
    _panelController.addListener(_recordSample);
    _metricController.addListener(_recordSample);
  }

  void _recordSample() {
    if (!mounted) return;
    final a = _panelController.value;
    final b = _metricController.value;
    setState(() {
      _appendSample(_panelHistory, a);
      _appendSample(_countHistory, b);
    });
  }

  static void _appendSample(List<double> history, double value) {
    history.add(value);
    if (history.length > _maxSamples) history.removeAt(0);
  }

  @override
  tui.Cmd? handleUpdate(tui.Msg msg) {
    if (msg is w.AnimationTickMsg) return super.handleUpdate(msg);
    if (msg is! tui.KeyMsg) return super.handleUpdate(msg);
    final key = msg.key;
    if (key.char == 'q' || key.type == KeyType.escape) return tui.Cmd.quit();
    if (key.type == KeyType.up || key.char == 'k') {
      return _select(_selected - 1);
    }
    if (key.type == KeyType.down || key.char == 'j') {
      return _select(_selected + 1);
    }
    if (key.type == KeyType.enter ||
        key.type == KeyType.space ||
        key.char == ' ') {
      return _togglePanel();
    }
    if (key.char == 'r') {
      setState(() => _reduceMotion = !_reduceMotion);
      return null;
    }
    return super.handleUpdate(msg);
  }

  tui.Cmd? _select(int index) {
    final next = index.clamp(0, _items.length - 1);
    if (next == _selected) return null;
    final target = _items[next].total;
    setState(() {
      _selected = next;
      _metricTarget = target;
    });
    _metricTransition.to(target.toDouble());
    return _metricController.animateWith(_metricTransition);
  }

  tui.Cmd? _togglePanel() {
    setState(() => _panelOpen = !_panelOpen);
    _panelMotion.to(_panelOpen ? 1.0 : 0.0);
    return _panelController.animateWith(_panelMotion);
  }

  @override
  w.Widget build(w.BuildContext context) {
    final theme = widget.theme;
    final label = theme.labelSmall.copy()..foreground(theme.onBackground);
    final dim = theme.bodySmall.copy()..foreground(theme.muted);
    final panelValue = _panelController.value;
    final metricValue = _metricController.value;

    return w.Container(
      padding: const w.EdgeInsets.all(1),
      color: theme.background,
      child: w.MotionScope(
        enabled: !_reduceMotion,
        child: w.Column(
          crossAxisAlignment: w.CrossAxisAlignment.start,
          children: [
            w.Text(
              'Motion & Glide — widgets proof',
              style: theme.titleLarge,
              softWrap: false,
            ),
            w.Text(
              '↑/↓ select · enter/space panel · r reduced motion: '
              '${_reduceMotion ? 'on' : 'off'} · q quit',
              style: label,
              softWrap: false,
            ),
            w.Divider(width: 78),
            w.Row(
              gap: 1,
              crossAxisAlignment: w.CrossAxisAlignment.start,
              children: [
                w.Column(
                  crossAxisAlignment: w.CrossAxisAlignment.start,
                  children: [
                    w.Text(
                      'Glide selection (spring)',
                      style: theme.titleSmall,
                      softWrap: false,
                    ),
                    GlideSelectionHighlight(
                      selectedIndex: _selected,
                      items: [for (final item in _items) item.name],
                      duration: const Duration(milliseconds: 320),
                      motion: () => w.SpringMotion(stiffness: 170, damping: 24),
                    ),
                    w.SizedBox(height: 1),
                    w.Text(
                      'Count-up metric (transition)',
                      style: theme.titleSmall,
                      softWrap: false,
                    ),
                    w.Text(
                      'total ${metricValue.round()}',
                      style: theme.bodyMedium,
                      softWrap: false,
                    ),
                    w.Text(
                      'spring ${panelValue.toStringAsFixed(2)}  '
                      'count ${metricValue.toStringAsFixed(2)}',
                      style: dim,
                      softWrap: false,
                    ),
                  ],
                ),
                w.Column(
                  crossAxisAlignment: w.CrossAxisAlignment.start,
                  children: [
                    w.Text(
                      'Sliding panel (SpringMotion)',
                      style: theme.titleSmall,
                      softWrap: false,
                    ),
                    _slidingPanel(panelValue, theme),
                    w.Text(
                      'UV painters from motion values',
                      style: theme.titleSmall,
                      softWrap: false,
                    ),
                    w.Row(
                      crossAxisAlignment: w.CrossAxisAlignment.center,
                      children: [
                        w.Text('spark ', style: dim, softWrap: false),
                        charting.CustomChart(
                          width: 42,
                          height: 1,
                          painter: _paintSparkline,
                        ),
                      ],
                    ),
                    charting.CustomChart(
                      width: 48,
                      height: 2,
                      painter: _paintMeters,
                    ),
                    charting.CustomChart(
                      width: 48,
                      height: 4,
                      painter: _paintBrailleChart,
                    ),
                    charting.CustomChart(
                      width: 48,
                      height: 3,
                      painter: _paintPixelBall,
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  w.Widget _slidingPanel(double value, w.Theme theme) {
    const stackWidth = 48;
    const panelWidth = 46;
    final reveal = value.clamp(0.0, 1.0).toDouble();
    final offset = ((1 - reveal) * stackWidth).round();
    final bodyStyle = theme.bodySmall.copy()..foreground(theme.onSurface);
    return w.Stack(
      width: stackWidth,
      height: 6,
      children: [
        w.Positioned(
          left: offset,
          top: 0,
          child: w.Container(
            width: panelWidth,
            height: 6,
            child: w.Frame(
              border: Border.rounded,
              borderColor: theme.border,
              background: theme.surface,
              padding: const w.EdgeInsets.symmetric(horizontal: 1),
              child: w.Text(
                'DETAIL\n${_items[_selected].name}\n'
                'slide ${value.toStringAsFixed(2)}',
                style: bodyStyle,
                softWrap: false,
              ),
            ),
          ),
        ),
      ],
    );
  }

  void _paintSparkline(uv.Screen screen, uv.Rectangle area) {
    uv.drawSparklineRow(
      screen,
      area,
      _countHistory,
      style: const uv.UvStyle(fg: uv.UvColor.rgb(86, 204, 242)),
    );
  }

  void _paintMeters(uv.Screen screen, uv.Rectangle area) {
    if (area.height < 2) return;
    const track = uv.UvStyle(fg: uv.UvColor.rgb(66, 82, 104));
    final row0 = area.minY;
    final row1 = area.minY + 1;
    _writeLabel(screen, area.minX, row0, 'glide');
    uv.drawMeter(
      screen,
      uv.rect(area.minX + 6, row0, area.width - 6, 1),
      _panelController.value,
      fillStyle: const uv.UvStyle(fg: uv.UvColor.rgb(86, 204, 242)),
      trackStyle: track,
    );
    _writeLabel(screen, area.minX, row1, 'count');
    final countNorm = (_metricController.value / _metricScale)
        .clamp(0.0, 1.0)
        .toDouble();
    uv.drawMeter(
      screen,
      uv.rect(area.minX + 6, row1, area.width - 6, 1),
      countNorm,
      fillStyle: const uv.UvStyle(fg: uv.UvColor.rgb(255, 170, 84)),
      trackStyle: track,
    );
  }

  void _paintBrailleChart(uv.Screen screen, uv.Rectangle area) {
    final glide = [for (final value in _panelHistory) value];
    final count = [
      for (final value in _countHistory)
        (value / _metricScale).clamp(0.0, 1.0).toDouble(),
    ];
    uv.drawBrailleChart(
      screen,
      area,
      [
        uv.BrailleChartSeries(
          values: glide,
          style: const uv.UvStyle(fg: uv.UvColor.rgb(86, 204, 242)),
        ),
        uv.BrailleChartSeries(
          values: count,
          style: const uv.UvStyle(fg: uv.UvColor.rgb(255, 170, 84)),
        ),
      ],
      min: 0,
      max: 1,
      axisStyle: const uv.UvStyle(fg: uv.UvColor.rgb(118, 138, 162)),
    );
  }

  void _paintPixelBall(uv.Screen screen, uv.Rectangle area) {
    if (area.width < 4 || area.height < 3) return;
    final pixel = uv.PixelCanvas(area.width, area.height * 2);
    const groundColor = uv.UvRgb(52, 70, 96);
    for (var x = 1; x < pixel.width - 1; x++) {
      pixel.setPixel(x, pixel.height - 1, groundColor);
    }
    final panelReveal = _panelController.value.clamp(0.0, 1.0).toDouble();
    final px = 2 + (panelReveal * (pixel.width - 5)).round();
    final metricNorm = (_metricController.value / _metricScale)
        .clamp(0.0, 1.0)
        .toDouble();
    final py = (pixel.height - 2 - (metricNorm * (pixel.height - 4)).round())
        .clamp(1, pixel.height - 2);
    pixel.drawCircle(px, py, 1, const uv.UvRgb(255, 170, 84), filled: true);
    pixel.draw(screen, area);
  }

  static void _writeLabel(uv.Screen screen, int x, int y, String text) {
    const style = uv.UvStyle(fg: uv.UvColor.rgb(118, 138, 162));
    for (var i = 0; i < text.length; i++) {
      screen.setCell(x + i, y, uv.Cell(content: text[i], style: style));
    }
  }
}

/// A list whose highlighted row springs to follow [selectedIndex].
class GlideSelectionHighlight extends w.ImplicitlyAnimatedWidget {
  GlideSelectionHighlight({
    required this.selectedIndex,
    required this.items,
    required super.duration,
    super.curve,
    super.motion,
    super.key,
  });

  /// Index of the selected row.
  final int selectedIndex;

  /// Row labels.
  final List<String> items;

  @override
  w.AnimatedWidgetBaseState<GlideSelectionHighlight> createState() =>
      GlideSelectionHighlightState();
}

/// State for [GlideSelectionHighlight].
class GlideSelectionHighlightState
    extends w.AnimatedWidgetBaseState<GlideSelectionHighlight> {
  w.Tween<double>? _rowTween;

  /// The spring-driven row position between list rows.
  double get animatedRow =>
      _rowTween?.evaluate(controller) ?? widget.selectedIndex.toDouble();

  @override
  void forEachTween(w.TweenVisitor visitor) {
    _rowTween = visitor(
      _rowTween,
      widget.selectedIndex.toDouble(),
      (value) => w.Tween<double>(begin: value as double, end: value),
    ) as w.Tween<double>?;
  }

  @override
  w.Widget build(w.BuildContext context) {
    final theme = widget.theme;
    final position = animatedRow;
    final highlightRow = position.round();
    final rows = <w.Widget>[];
    for (var i = 0; i < widget.items.length; i++) {
      final isTarget = i == widget.selectedIndex;
      final isHighlighted = i == highlightRow;
      final marker = isTarget ? '›' : ' ';
      final style = isHighlighted
          ? (theme.labelSmall.copy()
              ..foreground(theme.onPrimary)
              ..bold())
          : (theme.labelSmall.copy()
              ..foreground(isTarget ? theme.primary : theme.onBackground));
      rows.add(
        w.Container(
          width: 26,
          color: isHighlighted ? theme.primary : null,
          padding: const w.EdgeInsets.only(left: 1),
          child: w.Text(
            '$marker ${widget.items[i]}',
            style: style,
            softWrap: false,
          ),
        ),
      );
    }
    rows.add(
      w.Text(
        'highlight ${position.toStringAsFixed(2)} -> ${widget.selectedIndex}',
        style: theme.labelSmall.copy()..foreground(theme.muted),
        softWrap: false,
      ),
    );
    return w.Column(
      crossAxisAlignment: w.CrossAxisAlignment.start,
      children: rows,
    );
  }
}
