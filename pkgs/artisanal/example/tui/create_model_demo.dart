import 'package:artisanal/tui.dart';

/// Motion playground built entirely with [createModel] — no model class.
///
/// Two clock-free motions (a spring and a timed transition) are driven by
/// their own [MotionTicker] tick loops: `createModel(motions: ...)` routes
/// each `MotionTickMsg` to the matching ticker, which advances the motion
/// and stops scheduling frames once it settles. The program-wide frame
/// timer is off (`frameTick: false`); the tickers are the only clock.
///
/// Run with:
///
/// ```sh
/// dart run example/tui/create_model_demo.dart
/// ```
///
/// Keys: `space` toggles the target (0 ⇄ 1) for both motions, `q` quits.
///
/// State lives in a plain mutable holder (the mutable style of
/// [createModel]); the tickers inside it are themselves mutable
/// simulations, which is exactly the shape the `motions:` routing expects.
final class MotionDemoState {
  /// Creates the demo state with both motions at rest at 0.
  MotionDemoState()
    : spring = MotionTicker(SpringMotion(value: 0)),
      fade = MotionTicker(
        TransitionMotion(value: 0, duration: const Duration(milliseconds: 900)),
      );

  /// Spring-driven value (slightly under-damped: it overshoots, then settles).
  final MotionTicker spring;

  /// Timed ease-out transition value.
  final MotionTicker fade;

  /// Current toggle direction: motions are heading (or headed) to 1 when true.
  bool up = false;
}

/// Creates the playground model; pass [state] to inspect/drive it in tests.
Model createMotionDemoModel({MotionDemoState? state}) {
  return createModel<MotionDemoState>(
    initialState: () => state ?? MotionDemoState(),
    // Start both motions heading to 1; each ticker schedules its own frames.
    init: (s) => _batch([s.spring.to(1), s.fade.to(1)]),
    // Route MotionTickMsgs to the state's tickers (matched by ticker id).
    motions: (s) => [s.spring, s.fade],
    update: (s, msg) => switch (msg) {
      KeyMsg(key: Key(ctrl: true, runes: [0x63])) => (s, Cmd.quit()),
      KeyMsg(key: Key(type: KeyType.escape)) => (s, Cmd.quit()),
      KeyMsg(key: Key(type: KeyType.runes, runes: [0x71])) => (s, Cmd.quit()),
      KeyMsg(key: Key(type: KeyType.runes, runes: [0x20])) => (
        s,
        _toggle(s),
      ),
      _ => (s, null),
    },
    view: (s) => [
      'createModel + motions — no model class, no global frame timer',
      '',
      'spring ${s.spring.motion.value.toStringAsFixed(2).padLeft(4)} ${_bar(s.spring.motion.value)}',
      'fade   ${s.fade.motion.value.toStringAsFixed(2).padLeft(4)} ${_bar(s.fade.motion.value)}',
      '',
      'space: toggle target · q: quit',
    ].join('\n'),
  );
}

Cmd? _toggle(MotionDemoState s) {
  s.up = !s.up;
  final target = s.up ? 1.0 : 0.0;
  return _batch([s.spring.to(target), s.fade.to(target)]);
}

Cmd? _batch(List<Cmd?> cmds) {
  final present = cmds.nonNulls.toList();
  if (present.isEmpty) return null;
  return present.length == 1 ? present.single : Cmd.batch(present);
}

String _bar(double value) {
  const width = 32;
  final clamped = value.clamp(0.0, 1.0);
  final filled = (clamped * width).round();
  return '[${'#' * filled}${'·' * (width - filled)}]';
}

Future<void> main() async {
  await runProgram(
    createMotionDemoModel(),
    legacyOptions: const ProgramOptions(altScreen: true, frameTick: false),
  );
}
