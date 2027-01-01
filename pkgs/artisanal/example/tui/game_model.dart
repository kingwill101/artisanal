import 'package:artisanal/tui.dart';
import 'package:artisanal/uv.dart' as uv;

/// Runs a screen painter with the program clock. Keyboard repeat renews
/// movement for terminals that don't send key releases.
final class GameModel implements Model, FrameTickModel {
  GameModel({
    required this.advance,
    required this.paint,
    this.move,
    this.fire,
    this.onKey,
    this.stopMoving,
  });

  final void Function(Duration) advance;
  final void Function(uv.Canvas) paint;
  final void Function(double, double)? move;
  final void Function(bool)? fire;
  final void Function(String)? onKey;
  final void Function()? stopMoving;
  uv.Canvas? _canvas;
  Duration _movement = Duration.zero, _shooting = Duration.zero;
  static const _hold = Duration(milliseconds: 350);

  @override
  bool get wantsFrameTicks => true;

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg case FrameTickMsg(:final delta)) {
      if (_movement > Duration.zero && (_movement -= delta) <= Duration.zero) {
        move?.call(0, 0);
        stopMoving?.call();
      }
      if (_shooting > Duration.zero && (_shooting -= delta) <= Duration.zero) {
        fire?.call(false);
      }
      advance(delta);
    } else if (msg case KeyMsg(:final key) when !key.isRelease) {
      final name = switch (key.type) {
        KeyType.runes => String.fromCharCodes(key.runes),
        KeyType.space => ' ',
        _ => key.type.name,
      };
      if (name == 'q' || name == 'escape' || (key.ctrl && name == 'c')) {
        return (this, Cmd.quit());
      }
      final direction = switch (name) {
        'w' || 'up' => (0.0, -1.0),
        's' || 'down' => (0.0, 1.0),
        'a' || 'left' => (-1.0, 0.0),
        'd' || 'right' => (1.0, 0.0),
        _ => null,
      };
      if (direction != null) {
        _movement = _hold;
        move?.call(direction.$1, direction.$2);
      }
      if (name == ' ' || name == 'f') {
        _shooting = _hold;
        fire?.call(true);
      }
      onKey?.call(name);
    }
    return (this, null);
  }

  @override
  Object view() => FrameView(
    content: '',
    paint: (frame) {
      final area = frame.area;
      if (area.width <= 0 || area.height <= 0) return;
      final canvas = _canvas ??= uv.Canvas(area.width, area.height);
      if (canvas.width() != area.width || canvas.height() != area.height) {
        canvas.resize(area.width, area.height);
      }
      canvas.clear();
      paint(canvas);
      frame.write(canvas.render(trimTrailing: false), wrap: false);
    },
  );
}
