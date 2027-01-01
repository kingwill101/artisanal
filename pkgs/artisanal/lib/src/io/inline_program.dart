import 'dart:async';

import '../terminal/terminal.dart';
import '../tui/cmd.dart';
import '../tui/model.dart';
import '../tui/motion.dart';
import '../tui/motion_ticker.dart';
import '../tui/msg.dart';
import '../tui/program.dart';
import '../tui/program_option.dart';
import '../tui/renderer.dart';

/// Options shared by nested inline console animation programs.
///
/// These programs render a single cursor-relative line in the console's
/// normal output flow, so they must not take over the alternate screen,
/// subscribe to input, install signal handlers, or shut down a shared stdin
/// stream owned by an outer interactive program. The classic
/// [InlineTuiRenderer] is selected because the ultraviolet inline renderer
/// anchors its UI to the bottom edge of the viewport rather than the cursor.
final ProgramOption _inlineAnimationOptions = ProgramOption.group([
  ProgramOption.inline(height: 1),
  ProgramOption.hideCursor(),
  ProgramOption.fps(_inlineAnimationFps),
  ProgramOption.noMouse(),
  ProgramOption.bracketedPaste(false),
  ProgramOption.noInput(),
  ProgramOption.signalHandlers(false),
  ProgramOption.sendInterrupt(false),
  ProgramOption.sendSuspendSignal(false),
  ProgramOption.startupProbes(false),
  ProgramOption.hotReload(false),
  ProgramOption.ultravioletRenderer(false),
  ProgramOption.ultravioletInputDecoder(false),
  ProgramOption.keepStdinOpen(),
  ProgramOption.catchPanics(false),
]);

const int _inlineAnimationFps = 120;

/// Renderer options shared by every cursor-relative inline animation.
const TuiRendererOptions _inlineRendererOptions = TuiRendererOptions(
  fps: _inlineAnimationFps,
  altScreen: false,
  hideCursor: true,
  screenMode: ScreenMode.inline,
  inlineHeight: 1,
  uiAnchor: UiAnchor.bottom,
);

/// Creates the cursor-relative inline renderer used by console animations.
///
/// Shared by the nested TEA programs and the synchronous
/// `progressIterate` operations so framing stays identical across both.
InlineTuiRenderer createInlineAnimationRenderer(Terminal terminal) =>
    InlineTuiRenderer(terminal: terminal, options: _inlineRendererOptions);

/// A [Motion] that never settles: its value is elapsed simulation time in
/// seconds, so `floor(value * fps)` is a tick counter driven entirely by
/// the ticker's own frame cadence (like the continuous motions driving
/// widget/TEA simulations, where motion advance — not wall-clock reads in
/// the model — produces ticks).
final class _PhaseMotion implements Motion {
  double _value = 0;

  @override
  double get value => _value;

  @override
  double get target => double.infinity;

  @override
  bool get moving => true;

  @override
  void to(double target) {}

  @override
  void set(double value) => _value = value;

  @override
  bool update(Duration dt) {
    _value += dt.inMicroseconds / 1e6;
    return true;
  }
}

/// Creates a [MotionTicker] over a never-settling [_PhaseMotion] at [fps].
///
/// Spinner/phase advance in inline animations is ticker-driven: the
/// model's view derives its frame index from `ticker.motion.value * fps`,
/// keeping tick cadence identical to a hand-rolled `Cmd.tick` loop while
/// routing through the standard motion substrate.
MotionTicker createPhaseTicker(int fps) => MotionTicker(_PhaseMotion(), fps: fps);

/// Active inline programs per terminal.
///
/// Keyed by terminal identity (`Console.promptTerminal` is cached per
/// console), so every inline animation sharing a terminal serializes its
/// rendering through one stack.
final Expando<_InlineSession> _inlineSessions =
    Expando<_InlineSession>('inlineAnimationSessions');

/// Stack of active inline animation programs for one terminal.
///
/// Only the top program paints; every program below it is suspended for the
/// duration of the program above it and repainted when that program finishes.
final class _InlineSession {
  final List<InlineAnimationProgram<Object?>> _stack = [];

  InlineAnimationProgram<Object?>? get top => _stack.isEmpty ? null : _stack.last;

  void push(InlineAnimationProgram<Object?> program) => _stack.add(program);

  void remove(InlineAnimationProgram<Object?> program) => _stack.remove(program);
}

/// Quits the program on the next event-loop turn.
///
/// A completion update for a fast task can run during program initialization,
/// before the first frame has painted. Quitting on a microtask can win the race
/// against that first render and leave the final frame unpainted; waiting one
/// event-loop turn lets the coalesced render (or the initialization render)
/// flush first.
Cmd quitAfterFrame() => Cmd(() async {
  await Future<void>.delayed(Duration.zero);
  return const QuitMsg();
});

/// Runs a [createModel] state machine as a nested inline TUI program on an
/// existing terminal.
///
/// Handles terminal ownership (the caller keeps its terminal) and exposes the
/// two pieces console operations need while the program lives:
///
/// - [send] injects messages from callbacks invoked outside the program (for
///   example a progress setter).
/// - [suspend] lets an external print run without colliding with the rendered
///   frame: the renderer clears the frame, the caller prints on its own line(s),
///   then the frame is repainted underneath. This mirrors the console
///   `suspendInlineAnimation` contract using the renderer's own clear/repaint
///   primitives rather than raw cursor escapes.
final class InlineAnimationProgram<S> {
  /// Creates a nested inline program over [state].
  InlineAnimationProgram({
    required Terminal terminal,
    required S state,
    required (S, Cmd?) Function(S state, Msg msg) update,
    required Object Function(S state) view,
    required Cmd? Function(S state) init,
    List<MotionTicker> Function(S state)? motions,
  }) : _terminal = terminal,
       _renderer = createInlineAnimationRenderer(terminal) {
    _guardedRenderer = _SuspendableRenderer(_renderer);
    final model = createModel<S>(
      initialState: () => state,
      init: init,
      update: update,
      view: view,
      motions: motions,
    );
    _program = Program<Model>(
      model,
      options: [_inlineAnimationOptions],
      host: ProgramHost.terminal(
        terminal,
        renderer: _guardedRenderer,
        ownsTerminal: false,
      ),
    );
  }

  final Terminal _terminal;
  final InlineTuiRenderer _renderer;
  late final _SuspendableRenderer _guardedRenderer;
  late final Program<Model> _program;

  /// Runs [update]/[init]/[view] until the model quits.
  ///
  /// Programs are stacked per terminal: when another program is already
  /// active, this program suspends it for its whole lifetime and the parent
  /// repaints once this program finishes. Nested and concurrent calls both
  /// take this path; only the top of the stack ever paints.
  Future<void> run() async {
    final session =
        _inlineSessions[_terminal] ??= _InlineSession();
    final parent = session.top;
    session.push(this);
    try {
      if (parent != null) {
        await parent.suspendAsync(_runProgram);
      } else {
        await _runProgram();
      }
    } finally {
      session.remove(this);
    }
  }

  Future<void> _runProgram() async {
    // Home the cursor once before the first frame so the renderer starts on a
    // fresh line column, matching the previous inline operations.
    _terminal.cursorToColumn(1);
    await _program.run();
  }

  /// Sends [msg] to the running program; ignored after it has quit.
  void send(Msg msg) {
    if (_program.isRunning) _program.send(msg);
  }

  /// Runs [action] while the rendered frame is suspended, then repaints.
  void suspend(void Function() action) {
    _guardedRenderer.clear();
    action();
    if (_program.isRunning && !_guardedRenderer.suspended) {
      _program.forceRepaint();
    }
  }

  /// Suspends painting and clears the frame while [body] runs, then repaints
  /// the current view if the program is still running.
  ///
  /// Rendering from this program is suppressed for the duration of [body], so
  /// the program that called this (the new top of the session stack) owns the
  /// terminal. A program that finishes while suspended does not resurrect its
  /// running frame; its already-rendered final frame is emitted once when the
  /// suspending program completes so a concurrent operation's completion line
  /// is not lost.
  Future<T> suspendAsync<T>(Future<T> Function() body) async {
    _guardedRenderer.suspended = true;
    _guardedRenderer.clear();
    try {
      return await body();
    } finally {
      _guardedRenderer.suspended = false;
      if (_program.isRunning) {
        _program.forceRepaint();
      } else {
        final finalView = _guardedRenderer.takeFinalView();
        if (finalView != null) _guardedRenderer.render(finalView);
      }
    }
  }
}

/// Renderer gate that suppresses painting while its program is suspended.
///
/// The program keeps processing messages while another program owns the
/// terminal; its renders are recorded instead of written. Recording the latest
/// view lets a program that finishes while suspended hand its final frame to
/// the session once the suspending program completes — including when that
/// final frame was painted just before the suspension cleared it.
final class _SuspendableRenderer implements TuiRenderer {
  _SuspendableRenderer(this._inner);

  final InlineTuiRenderer _inner;

  /// Whether renders should be held back instead of painted.
  bool suspended = false;

  /// Latest view passed to [render], painted or held back.
  Object? _lastView;

  /// Takes the most recent view, clearing it so it is emitted at most once.
  Object? takeFinalView() {
    final view = _lastView;
    _lastView = null;
    return view;
  }

  @override
  RenderMetrics? get metrics => _inner.metrics;

  @override
  void initialize() => _inner.initialize();

  @override
  void render(Object view) {
    _lastView = view;
    if (suspended) return;
    _inner.render(view);
  }

  @override
  void clear() {
    _inner.clear();
  }

  @override
  void invalidate() => _inner.invalidate();

  @override
  Future<void> flush() => _inner.flush();

  @override
  void dispose() => _inner.dispose();
}
