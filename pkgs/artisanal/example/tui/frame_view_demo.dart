import 'package:artisanal/tui.dart';
import 'package:artisanal/style.dart';

/// Immediate-mode TEA rendering without `artisanal_widgets`.
///
/// Run with:
///
/// ```sh
/// dart run example/tui/frame_view_demo.dart
/// ```
///
/// Use the arrow keys to retarget the value and press `q` to quit. The value
/// eases toward its target with a spring on [MotionTicker] frame ticks and
/// goes idle as soon as the spring settles.
Future<void> main() async {
  await runProgram(
    CounterModel(),
    legacyOptions: const ProgramOptions(altScreen: true),
  );
}

final class CounterModel implements Model {
  CounterModel({Motion? motion})
    : ticker = MotionTicker(motion ?? SpringMotion());

  static const maxCount = 10;

  int count = 0;
  final MotionTicker ticker;

  /// The currently displayed spring value.
  double get animatedValue => ticker.motion.value;

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    switch (msg) {
      case KeyMsg(key: Key(type: KeyType.up || KeyType.right)):
        if (count < maxCount) {
          count++;
          return (this, ticker.to(count.toDouble()));
        }
      case KeyMsg(key: Key(type: KeyType.down || KeyType.left)):
        if (count > 0) {
          count--;
          return (this, ticker.to(count.toDouble()));
        }
      case KeyMsg(key: Key(type: KeyType.runes, runes: [0x71])):
        return (this, Cmd.quit());
      case MotionTickMsg():
        return (this, ticker.handleTick(msg));
      case _:
        break;
    }
    return (this, null);
  }

  @override
  Object view() {
    return FrameView(
      content: 'Value: $count\nArrow keys change the value; q quits.',
      windowTitle: 'Artisanal immediate-mode counter',
      paint: (frame) {
        frame.render(CounterPanel(count, animatedValue), frame.area);
      },
    );
  }
}

final class CounterPanel implements FrameRenderable {
  const CounterPanel(this.target, this.value);

  static const _trackWidth = 24;

  final int target;
  final double value;

  @override
  void render(Frame frame, FrameArea area) {
    final panel = area.centered(width: 48, height: 9);
    if (panel.isEmpty) return;

    final border = Style()
        .foreground(Colors.cyan)
        .border(Border.rounded)
        // Style dimensions describe the content box. Leave one cell on each
        // horizontal edge for the border so the final output fits the area.
        .width((panel.width - 2).clamp(0, panel.width))
        .height(panel.height)
        .alignHorizontal(HorizontalAlign.center)
        .alignVertical(VerticalAlign.center);
    final title = Style()
        .foreground(Colors.yellow)
        .bold()
        .render('IMMEDIATE TEA');
    final status = Style()
        .foreground(Colors.green)
        .bold()
        .render('target $target   spring ${value.toStringAsFixed(2)}');
    final progress = (value / CounterModel.maxCount).clamp(0.0, 1.0);
    final marker = (progress * (_trackWidth - 1)).round();
    final track = [
      for (var i = 0; i < _trackWidth; i++) i == marker ? '●' : '·',
    ].join();
    final trackLine = Style().foreground(Colors.yellow).render(track);
    final hint = Style()
        .foreground(Colors.gray)
        .render('arrow keys: change   q: quit');

    frame.write(
      border.render('$title\n\n$status\n$trackLine\n\n$hint'),
      target: panel,
      wrap: false,
    );
  }
}
