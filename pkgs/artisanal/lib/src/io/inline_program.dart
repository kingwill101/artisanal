import 'dart:async';

import '../terminal/terminal.dart';
import '../tui/cmd.dart';
import '../tui/model.dart';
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
  ProgramOption.fps(120),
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
  }) : _renderer = InlineTuiRenderer(
         terminal: terminal,
         options: const TuiRendererOptions(
           fps: _inlineAnimationFps,
           altScreen: false,
           hideCursor: true,
           screenMode: ScreenMode.inline,
           inlineHeight: 1,
           uiAnchor: UiAnchor.bottom,
         ),
       ) {
    final model = createModel<S>(
      initialState: () => state,
      init: init,
      update: update,
      view: view,
    );
    _program = Program<Model>(
      model,
      options: [_inlineAnimationOptions],
      host: ProgramHost.terminal(
        terminal,
        renderer: _renderer,
        ownsTerminal: false,
      ),
    );
  }

  final InlineTuiRenderer _renderer;
  late final Program<Model> _program;

  /// Runs [update]/[init]/[view] until the model quits.
  ///
  /// Homes the cursor once before the first frame so the renderer starts on a
  /// fresh line column, matching the previous inline operations.
  Future<void> run() async {
    _renderer.terminal.cursorToColumn(1);
    await _program.run();
  }

  /// Sends [msg] to the running program; ignored after it has quit.
  void send(Msg msg) {
    if (_program.isRunning) _program.send(msg);
  }

  /// Runs [action] while the rendered frame is suspended, then repaints.
  void suspend(void Function() action) {
    _renderer.clear();
    action();
    if (_program.isRunning) _program.forceRepaint();
  }
}
