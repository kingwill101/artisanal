import 'package:artisanal/style.dart';
import 'package:artisanal/tui.dart';

/// Gliding highlight and sliding panel in immediate-mode [FrameView].
///
/// Run with:
///
/// ```sh
/// dart run example/tui/frame_glide_demo.dart
/// ```
///
/// Up/down (or j/k) move the selection; the highlighted row springs toward it
/// through a [MotionTicker]. Enter/space toggles a panel that slides in and
/// out through a [TransitionMotion]. Both tickers stop scheduling frames as
/// soon as their motion settles, so the example goes completely idle at rest.
/// `q` quits.
Future<void> main() async {
  await runProgram(
    GlideModel(),
    legacyOptions: const ProgramOptions(altScreen: true),
  );
}

/// Tiny TEA model proving MotionTicker-driven glide in a FrameView.
final class GlideModel implements Model {
  GlideModel({int initialSelected = 0, bool initiallyOpen = true})
    : selected = initialSelected,
      panelOpen = initiallyOpen,
      highlightTicker = MotionTicker(
        SpringMotion(
          value: initialSelected.toDouble(),
          stiffness: 170,
          damping: 24,
        ),
      ),
      panelTicker = MotionTicker(
        TransitionMotion(
          value: initiallyOpen ? 1.0 : 0.0,
          duration: const Duration(milliseconds: 240),
          easing: easeOut,
        ),
      );

  /// Row labels shown in the list.
  static const items = <String>['renderer', 'runtime', 'motion', 'charts'];

  /// Selected list index.
  int selected;

  /// Whether the sliding panel is targeted open.
  bool panelOpen;

  /// Drives the gliding highlight row position.
  final MotionTicker highlightTicker;

  /// Drives the sliding panel's normalized open amount (0 = closed).
  final MotionTicker panelTicker;

  /// Current animated highlight row position.
  double get highlightValue => highlightTicker.motion.value;

  /// Current animated panel open amount.
  double get panelValue => panelTicker.motion.value;

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    switch (msg) {
      case KeyMsg(key: Key(type: KeyType.up || KeyType.right)):
      case KeyMsg(key: Key(type: KeyType.runes, runes: [0x6B])):
        if (selected > 0) {
          selected--;
          return (this, highlightTicker.to(selected.toDouble()));
        }
      case KeyMsg(key: Key(type: KeyType.down || KeyType.left)):
      case KeyMsg(key: Key(type: KeyType.runes, runes: [0x6A])):
        if (selected < items.length - 1) {
          selected++;
          return (this, highlightTicker.to(selected.toDouble()));
        }
      case KeyMsg(key: Key(type: KeyType.enter || KeyType.space)):
      case KeyMsg(key: Key(type: KeyType.runes, runes: [0x20])):
        panelOpen = !panelOpen;
        return (this, panelTicker.to(panelOpen ? 1.0 : 0.0));
      case KeyMsg(key: Key(type: KeyType.runes, runes: [0x71])):
        return (this, Cmd.quit());
      case MotionTickMsg():
        final cmd =
            highlightTicker.handleTick(msg) ?? panelTicker.handleTick(msg);
        return (this, cmd);
      case _:
        break;
    }
    return (this, null);
  }

  @override
  Object view() => FrameView(
    content: _fallback(),
    windowTitle: 'Artisanal glide proof',
    paint: (frame) {
      frame.render(
        GlideFrame(
          selected: selected,
          highlight: highlightValue,
          panelOpen: panelOpen,
          panelValue: panelValue,
        ),
        frame.area,
      );
    },
  );

  String _fallback() =>
      'Glide highlight ${items[selected]}\n'
      'highlight ${highlightValue.toStringAsFixed(2)}\n'
      'panel ${panelOpen ? 'open' : 'closed'} '
      '(${panelValue.toStringAsFixed(2)})';
}

/// Paints the glide highlight list and sliding detail panel.
final class GlideFrame implements FrameRenderable {
  const GlideFrame({
    required this.selected,
    required this.highlight,
    required this.panelOpen,
    required this.panelValue,
  });

  final int selected;
  final double highlight;
  final bool panelOpen;
  final double panelValue;

  @override
  void render(Frame frame, FrameArea area) {
    final panel = area.centered(width: 64, height: 12);
    if (panel.isEmpty) return;
    final innerWidth = panel.width - 2;
    final innerHeight = panel.height - 2;

    final rows = <String>[
      Style().foreground(Colors.yellow).bold().render('GLIDE'),
      '',
      for (var i = 0; i < GlideModel.items.length; i++) _row(i, innerWidth),
      '',
      Style()
          .foreground(Colors.gray)
          .render(
            'highlight ${highlight.toStringAsFixed(2)}   '
            'panel ${panelValue.toStringAsFixed(2)}',
          ),
    ];
    while (rows.length < innerHeight) {
      rows.add('');
    }
    final box = Style()
        .foreground(Colors.white)
        .border(Border.rounded)
        .width(innerWidth)
        .render(rows.take(innerHeight).join('\n'));
    frame.write(box, target: panel, wrap: false);

    // Slide the detail panel in from the right above the status row.
    final panelHeight = (innerHeight - 5).clamp(0, 5);
    final panelArea = FrameArea(
      panel.x + 1 + 25,
      panel.y + 2,
      innerWidth - 25,
      panelHeight,
    );
    _paintSlidingPanel(frame, panelArea);
  }

  String _row(int index, int innerWidth) {
    final isSelected = index == selected;
    final isHighlighted = index == highlight.round();
    final marker = isSelected ? '›' : ' ';
    final text = '$marker ${GlideModel.items[index]}'.padRight(24);
    final left = isHighlighted
        ? Style()
              .foreground(Colors.black)
              .background(Colors.cyan)
              .bold()
              .render(text)
        : text;
    final padding = innerWidth - 24;
    return padding > 0 ? '$left${' ' * padding}' : left;
  }

  void _paintSlidingPanel(Frame frame, FrameArea area) {
    if (area.width <= 1 || area.height <= 1) return;
    final reveal = panelValue.clamp(0.0, 1.0).toDouble();
    final offset = ((1 - reveal) * area.width).round();
    final visibleWidth = area.width - offset;
    if (visibleWidth <= 1) return;
    final shifted = FrameArea(
      area.x + offset,
      area.y,
      visibleWidth,
      area.height,
    );
    final item = GlideModel.items[selected];
    final contentWidth = (visibleWidth - 2).clamp(0, visibleWidth);
    final panel = Style()
        .foreground(Colors.cyan)
        .border(Border.rounded)
        .width(contentWidth)
        .render(
          'DETAIL\n$item\n${panelOpen ? 'open' : 'closed'}   '
          '${panelValue.toStringAsFixed(2)}',
        );
    frame.write(panel, target: shifted, wrap: false);
  }
}
