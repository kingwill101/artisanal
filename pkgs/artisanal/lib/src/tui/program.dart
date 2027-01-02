import 'dart:async';
import 'dart:collection';
import 'dart:developer' as dev;

import '../platform/platform.dart' as platform;

import 'package:ultraviolet/unicode.dart' as uni_width;

import 'agent/agent_runtime.dart';
import 'agent/agent_semantics.dart';
import 'agent/agent_transport.dart';
import 'cmd.dart';
import 'degradation.dart';
import 'devtools.dart';
import 'evidence.dart';
import 'emoji_width_probe.dart';
import 'key.dart'
    show Key, KeyParser, KeyResult, KeyType, MsgResult, ParseResult;
import 'model.dart';
import 'msg.dart';
import 'renderer.dart';
import 'startup_probe.dart';
import 'terminal.dart';
import 'terminal_native_frame.dart';
import 'trace.dart';
import 'resize_coalescer.dart';
import 'view.dart';
import '../layout/layout.dart' show Layout;
import '../style/chars.dart';
import '../style/color.dart' show Color;
import 'background_color_probe.dart';
import 'program_status_probe.dart';
import 'uv_capability_probe.dart';

import 'package:ultraviolet/terminal.dart'
    hide
        sharedStdinStream,
        isSharedStdinStreamStarted,
        shutdownSharedStdinStream,
        SharedInputStream;

import '../uv/tui_adapter.dart' show UvTuiInputParser;
import 'hot_reload_mixin.dart';
import 'program_devtools.dart';
import 'program_option.dart';

import 'package:ultraviolet/input.dart' as uvev;

/// The TUI program runtime.
///
/// [Program] manages the event loop, input decoding, state updates, and
/// rendering for an [artisanal.tui] application.
///
/// {@category TUI}
///
/// {@macro artisanal_tui_tea_overview}
/// {@macro artisanal_tui_program_lifecycle}
/// {@macro artisanal_tui_rendering_overview}
///
/// ## Usage
///
/// ```dart
/// final program = Program(MyModel());
/// await program.run();
/// ```
///
/// Or use the convenience helper:
///
/// ```dart
/// await runProgram(MyModel());
/// ```
// Re-export control messages for convenience
export 'cmd.dart'
    show
        ProgramStatusChangeCmd,
        ClearProgramStatusCmd,
        SetWindowTitleMsg,
        ClearScreenMsg,
        EnterAltScreenMsg,
        ExitAltScreenMsg,
        ShowCursorMsg,
        HideCursorMsg,
        EnableMouseCellMotionMsg,
        EnableMouseAllMotionMsg,
        DisableMouseMsg,
        EnableBracketedPasteMsg,
        DisableBracketedPasteMsg,
        EnableReportFocusMsg,
        DisableReportFocusMsg,
        RequestWindowSizeMsg,
        SuspendMsg,
        ResumeMsg,
        PrintLineMsg,
        WriteRawMsg,
        ExecProcessMsg,
        ExecResult,
        RepaintRequestMsg;

// Re-export InterruptMsg and RepaintMsg from msg.dart
export 'msg.dart' show InterruptMsg, RepaintMsg;

/// A function that filters messages before they reach the model.
///
/// The filter receives the current model and the incoming message.
/// Return the message (possibly modified) to allow it through,
/// or return `null` to filter it out completely.
///
/// This is useful for:
/// - Preventing quit on unsaved changes
/// - Modifying messages before they reach the model
/// - Logging or debugging message flow
/// - Implementing global key bindings
///
/// Example:
/// ```dart
/// Msg? preventQuitFilter(Model model, Msg msg) {
///   if (msg is InterruptMsg && model is MyModel && model.hasUnsavedChanges) {
///     // Block Ctrl+C and show a warning instead.
///     return const ShowUnsavedWarningMsg();
///   }
///   return msg; // Allow message through.
/// }
/// ```
typedef MessageFilter = Msg? Function(Model model, Msg msg);

/// Intercepts program messages and lifecycle events.
///
/// Use this to observe/transform queued messages, inject automation events,
/// and collect timing metrics for test harnesses.
abstract class ProgramInterceptor {
  /// Whether this interceptor needs native cell snapshots after each render.
  ///
  /// Capturing native frames is intentionally opt-in because it snapshots the
  /// whole terminal cell buffer and can dominate render-heavy workloads.
  bool get wantsNativeFrames => false;

  /// Called once after program initialization.
  ///
  /// Use [send] to inject messages (for example, replay scripts).
  void onStart(void Function(Msg msg) send) {}

  /// Called for each message before it is queued.
  ///
  /// Return the same message to keep it, a modified message to transform it,
  /// or `null` to drop it.
  Msg? onSend(Msg msg) => msg;

  /// Called after a message has been processed.
  void onProcessed(Msg msg, Duration elapsed) {}

  /// Called after a render has completed.
  void onRendered({
    required int renderGeneration,
    required Object view,
    required DegradationLevel degradationLevel,
    required Duration renderDuration,
    int? width,
    int? height,
    TerminalNativeFrame? nativeFrame,
    TerminalNativeDeltaFrame? nativeDelta,
    TerminalNativeCellDeltaFrame? nativeCellDelta,
    List<TerminalNativeSpanDelta>? nativeSpanDelta,
  }) {}

  /// Called during program cleanup.
  void onStop() {}
}

/// Interceptors that hold multi-step state (chords, macros) implement this so
/// [KeymapHub] can clear them when a surface is popped or deactivated.
abstract interface class ResettableInterceptor {
  /// Clear pending multi-key / modal capture state.
  void reset();
}

/// One replay step for [ProgramReplay.script].
final class ProgramReplayStep {
  const ProgramReplayStep({required this.after, required this.msg});

  /// Delay before [msg] is emitted.
  final Duration after;

  /// Message emitted after [after].
  final Msg msg;
}

/// Message replay source for [ProgramConfig.replay].
///
/// Use [ProgramReplay.stream] to reuse an existing stream or
/// [ProgramReplay.script] to define timed steps.
final class ProgramReplay {
  ProgramReplay.stream(Stream<Msg> messages) : _messages = messages;

  ProgramReplay.script(List<ProgramReplayStep> steps, {bool loop = false})
    : _messages = _scriptStream(steps, loop: loop);

  final Stream<Msg> _messages;

  Stream<Msg> toStream() => _messages;

  static Stream<Msg> _scriptStream(
    List<ProgramReplayStep> steps, {
    required bool loop,
  }) async* {
    if (steps.isEmpty) return;
    do {
      for (final step in steps) {
        if (step.after > Duration.zero) {
          await Future<void>.delayed(step.after);
        }
        yield step.msg;
      }
    } while (loop);
  }
}

/// Recorded user-input macro that can be replayed later.
final class ProgramMacro {
  /// Creates a macro from timed replay steps.
  const ProgramMacro(this.steps);

  /// The recorded timed steps.
  final List<ProgramReplayStep> steps;

  /// Converts this macro into a [ProgramReplay].
  ProgramReplay toReplay({bool loop = false}) =>
      ProgramReplay.script(steps, loop: loop);
}

/// Controls how the TUI renders relative to the terminal's primary screen.
///
/// [ScreenMode.fullScreen] takes over the entire terminal via the alternate
/// screen buffer. [ScreenMode.inline] and [ScreenMode.inlineAuto] preserve
/// scrollback and render the
/// UI within a region anchored to the top or bottom of the visible
/// viewport.
enum ScreenMode {
  /// Full-screen alternate-screen mode. Restores previous terminal content
  /// on exit.
  fullScreen,

  /// Inline mode with a fixed UI height in rows. Scrollback is preserved
  /// above or below the UI region.
  inline,

  /// Inline mode reserved for content-aware height selection.
  ///
  /// This currently behaves the same as [ScreenMode.inline] and uses
  /// [ProgramConfig.inlineHeight] until automatic sizing lands.
  inlineAuto,

  /// Renders inside an arbitrary fixed rectangle on the primary screen.
  /// Content outside the rectangle is preserved.
  fixed,
}

/// A fixed terminal rectangle, using zero-based cell coordinates.
final class FixedViewport {
  /// Creates a viewport at ([x], [y]) with the requested [width] and [height].
  const FixedViewport({
    required this.x,
    required this.y,
    required this.width,
    required this.height,
  }) : assert(x >= 0),
       assert(y >= 0),
       assert(width > 0),
       assert(height > 0);

  /// Zero-based left column.
  final int x;

  /// Zero-based top row.
  final int y;

  /// Requested width in terminal cells.
  final int width;

  /// Requested height in terminal cells.
  final int height;
}

/// Which edge of the terminal the inline UI region is anchored to.
enum UiAnchor {
  /// UI region is at the bottom of the viewport. Log output scrolls above it.
  bottom,

  /// UI region is at the top of the viewport. Log output scrolls below it.
  top,
}

/// Binds resources for one run after the configuration has been finalized.
typedef ProgramHostResolver = ProgramHostBinding Function(ProgramConfig config);

/// Resources for one session. The program restores terminal modes on exit.
/// By default the program disposes supplied resources, including on failure.
/// Set ownership flags to false for resources managed by the embedding app.
final class ProgramHostBinding {
  /// Creates a binding. An omitted terminal selects stdio.
  const ProgramHostBinding({
    this.terminal,
    this.renderer,
    this.inputTTY = false,
    this.ownsTerminal = true,
    this.ownsRenderer = true,
    this.onClose,
  });

  /// The session terminal, if supplied.
  final TuiTerminal? terminal;

  /// Optional renderer for this session.
  final TuiRenderer? renderer;

  /// Read from the controlling TTY when using stdio.
  final bool inputTTY;

  /// Whether the program disposes the supplied terminal.
  final bool ownsTerminal;

  /// Whether the program disposes the supplied renderer.
  final bool ownsRenderer;

  /// Additional session cleanup, awaited after terminal restoration.
  final FutureOr<void> Function()? onClose;
}

/// Launch target. Only the stdio host is reusable across runs: a
/// [ProgramHost.backend] or [ProgramHost.bridge] captures a single-use
/// backend/bridge, a run disposes it on cleanup, and binding it again
/// afterwards throws a [StateError]. A supplied terminal is likewise
/// disposed on cleanup unless `ownsTerminal` is false. Defaults precede
/// package and caller options. Bindings receive the finalized
/// configuration once per run.
abstract interface class ProgramHost {
  /// Use stdio, optionally reading input from the controlling TTY.
  /// This host can be reused for sequential runs in one process.
  factory ProgramHost.stdio({bool inputTTY = false}) =>
      ProgramHost.custom((config) => ProgramHostBinding(inputTTY: inputTTY));

  /// Create a terminal around [backend] for one binding only.
  ///
  /// Throws a [StateError] from `bind` if the backend has already been
  /// disposed (including by a previous run through this host).
  factory ProgramHost.backend(TerminalBackend backend) =>
      ProgramHost.custom((_) {
        if (backend.isDisposed) {
          throw StateError(
            'TerminalBackend has already been disposed; backends are '
            'single-use. Create a new backend for a new session.',
          );
        }
        return ProgramHostBinding(terminal: BackendTerminal(backend));
      });

  /// Use [bridge]'s backend for one binding only.
  ///
  /// The binding disposes the bridge on close. Throws a [StateError]
  /// from `bind` if the bridge has already been disposed.
  factory ProgramHost.bridge(TerminalBridge bridge) => ProgramHost.custom((_) {
    if (bridge.isDisposed) {
      throw StateError(
        'TerminalBridge has already been disposed; bridges are '
        'single-use. Create a new bridge for a new session.',
      );
    }
    return ProgramHostBinding(
      terminal: BackendTerminal(bridge.backend),
      onClose: bridge.dispose,
    );
  });

  /// Supply an existing terminal and optionally a renderer.
  ///
  /// The terminal is single-use per binding unless `ownsTerminal` is
  /// false, in which case the caller keeps ownership (and its stdin).
  factory ProgramHost.terminal(
    TuiTerminal terminal, {
    TuiRenderer? renderer,
    bool ownsTerminal = true,
    bool ownsRenderer = true,
  }) => ProgramHost.custom(
    (_) => ProgramHostBinding(
      terminal: terminal,
      renderer: renderer,
      ownsTerminal: ownsTerminal,
      ownsRenderer: ownsRenderer,
    ),
  );

  /// Separate the control and output terminals.
  factory ProgramHost.split({
    required TuiTerminal control,
    required TuiTerminal output,
  }) => ProgramHost.custom(
    (_) => ProgramHostBinding(
      terminal: SplitTerminal(control: control, output: output),
    ),
  );

  /// Provide optional defaults and a resource factory. A factory that throws
  /// before returning a binding must release its own partially acquired resources.
  factory ProgramHost.custom(
    ProgramHostResolver resolver, {
    Iterable<ProgramOption> defaults = const [],
  }) => _CustomProgramHost(resolver, List.unmodifiable(defaults));

  /// Applied before package and application options.
  List<ProgramOption> get defaults;

  /// Acquire resources for a single run.
  ProgramHostBinding bind(ProgramConfig config);
}

final class _CustomProgramHost implements ProgramHost {
  const _CustomProgramHost(this._resolver, this.defaults);
  final ProgramHostResolver _resolver;
  @override
  final List<ProgramOption> defaults;
  @override
  ProgramHostBinding bind(ProgramConfig config) => _resolver(config);
}

final class _ResolvedProgramSetup {
  const _ResolvedProgramSetup(this.config, this.host);
  final ProgramConfig config;
  final ProgramHost host;
}

/// A pre-resolved config includes its defaults. Binding waits until run().
_ResolvedProgramSetup _resolveProgramSetup({
  required List<ProgramOption> options,
  ProgramConfig? config,
  ProgramHost? host,
  TuiTerminal? terminal,
}) {
  if (host != null && terminal != null) {
    throw ArgumentError(
      'Provide either a ProgramHost or a terminal, not both.',
    );
  }
  if (config != null && options.isNotEmpty) {
    throw ArgumentError('Provide either config or options, not both.');
  }
  final target =
      host ??
      (terminal == null ? ProgramHost.stdio() : ProgramHost.terminal(terminal));
  return _ResolvedProgramSetup(
    config ??
        ProgramConfig.resolve(hostDefaults: target.defaults, options: options),
    target,
  );
}

/// Error thrown when a program is cancelled via an external signal.
class ProgramCancelledError implements Exception {
  @override
  String toString() => 'ProgramCancelledError';
}

/// The TUI program runtime.
///
/// [Program] manages the complete lifecycle of a TUI application:
///
/// 1. Initializes the terminal (raw mode, alt screen, etc.)
/// 2. Calls [Model.init] and executes any returned command
/// 3. Renders the initial view
/// 4. Listens for input and dispatches messages to [Model.update]
/// 5. Re-renders after each update
/// 6. Executes commands returned from updates
/// 7. Cleans up on exit (restores terminal state)
///
/// ## Example
///
/// ```dart
/// void main() async {
///   final program = Program(MyModel());
///   await program.run();
/// }
/// ```
///
/// ## With Options
///
/// ```dart
/// void main() async {
///   final program = Program(
///     MyModel(),
///     options: [
///       .fullScreen(),
///       .mouseCellMotion(),
///       .fps(30),
///     ],
///   );
///   await program.run();
/// }
/// ```
///
/// ## Panic Recovery
///
/// By default, the program catches all exceptions, restores the terminal
/// state, and prints a formatted error message. This ensures the terminal
/// is never left in a broken state.
///
/// ```dart
/// // Disable panic catching for debugging
/// final program = Program(
///   MyModel(),
///   options: [.catchPanics(false)],
/// );
/// ```
///
/// ## Message Filtering
///
/// You can filter messages before they reach the model using a filter function:
///
/// ```dart
/// final program = Program(
///   MyModel(),
///   options: [
///     .filter((model, msg) {
///       // Prevent quit if there are unsaved changes
///       if (msg is QuitMsg && model is MyModel && model.hasUnsavedChanges) {
///         return const ShowSavePromptMsg();
///       }
///       return msg; // Allow message through
///     }),
///   ],
/// );
/// ```
///
///
/// {@macro artisanal_tui_tea_overview}
///
/// {@macro artisanal_tui_program_lifecycle}
///
/// {@macro artisanal_tui_rendering_overview}
///
/// {@category TUI}
class Program<M extends Model> with HotReloadMixin {
  /// Creates a new TUI program with the given initial model.
  ///
  /// Use [options] for ordered settings or [config] for an already resolved
  /// snapshot. Supplying both is an error.
  Program(
    M initialModel, {
    List<ProgramOption> options = const [],
    ProgramConfig? config,
    ProgramHost? host,
    TuiTerminal? terminal,
    TuiRenderer? renderer,
  }) : this._resolved(
         initialModel,
         _resolveProgramSetup(
           options: options,
           config: config,
           host: host,
           terminal: terminal,
         ),
         renderer: renderer,
       );

  Program._resolved(
    this._initialModel,
    _ResolvedProgramSetup setup, {
    TuiRenderer? renderer,
  }) : _config = setup.config,
       _host = setup.host,
       _customRenderer = renderer {
    final options = _config.diagnostics;
    final devToolsInterceptors = _config.interceptors
        .whereType<ArtisanalDevTools>()
        .toList(growable: false);
    if (!const bool.fromEnvironment('dart.vm.product') &&
        (options != null || devToolsInterceptors.isNotEmpty)) {
      _diagnostics = ProgramDiagnostics(
        messageCapacity: options?.maxMessages ?? 500,
      );
      if (options != null) {
        _programDevTools = ProgramDevToolsController(
          options,
          diagnostics: _diagnostics,
        );
      }
      for (final devTools in devToolsInterceptors) {
        devTools.attachDiagnostics(_diagnostics!);
      }
    }
    final agentOptions = _config.agent;
    if (agentOptions != null && agentOptions.enabled) {
      final adapter = agentOptions.semantics ?? AgentSemantics();
      // Semantic handlers enqueue ordinary TEA messages through Program.send;
      // model.update stays the sole transition boundary and returned Cmds run
      // through the normal command executor.
      adapter.bindDispatch(send);
      _agentRuntime = AgentRuntime(
        adapter: adapter,
        allow: agentOptions.allow,
        name: agentOptions.name,
        actTimeout: agentOptions.actTimeout,
        enqueueInternal: _enqueueAgentInternalMessage,
        dispatch: send,
        isRunning: () => _running,
      );
    }
  }

  final M _initialModel;

  /// Resolved, immutable settings for this session (single source of truth).
  final ProgramConfig _config;

  final ProgramHost _host;
  ProgramHostBinding? _binding;
  bool _wasRaw = false;
  bool get _ownsRenderer =>
      _binding?.renderer == null || _binding!.ownsRenderer;
  TuiTerminal? _terminal;
  AgentRuntime? _agentRuntime;
  AgentTransportServer? _agentTransport;
  Object? _agentTransportError;

  /// An optional custom renderer provided by the caller.
  ///
  /// When set, [Program] uses this renderer instead of creating one via
  /// [_createRenderer]. This allows callers (e.g. web bootstrap) to inject
  /// a renderer that bridges the UV screen buffer to an alternative output
  /// target such as an HTML5 canvas.
  final TuiRenderer? _customRenderer;
  ProgramDevToolsController? _programDevTools;
  ProgramDiagnostics? _diagnostics;
  StreamSubscription<Map<String, String>>? _devToolsMetricsSubscription;
  int _lastRenderedDevToolsRevision = -1;

  /// The current render-budget state.
  ///
  /// This is primarily useful for tests, diagnostics, and host integrations
  /// that want to observe whether runtime degradation is active.
  RenderBudgetState get renderBudgetState => _renderBudgetController.state;

  /// The current model state.
  M? _model;

  /// The last view object returned by the model.
  View? _lastView;

  /// The last view object returned by model.view(), used for identity-based
  /// skip in _render() to avoid the full ANSI-parse/draw/diff pipeline
  /// when the model returned the exact same cached object.
  Object? _lastRenderedView;

  /// Whether a render has been scheduled but not yet flushed.
  ///
  /// Used by [scheduleRender] to coalesce multiple render requests into
  /// a single [_render] call per microtask turn.  Multiple calls to
  /// [scheduleRender] between event-loop ticks set this flag but only
  /// the first one schedules the microtask; [_flushRender] clears it.
  bool _needsRender = false;
  bool _scheduledRenderIsMetricsOnly = false;

  /// Monotonic clock for frame-budget coalescing of flood messages
  /// (mouse motion, render metrics). Deliberately not [_now]: pacing
  /// is wall-clock, and consuming logical-clock readings here would
  /// perturb deterministic nowProvider sequences in tests/apps.
  final Stopwatch _renderClock = Stopwatch()..start();
  Duration? _lastRenderElapsed;

  /// Non-null while a coalesceable render is deferred to the frame
  /// budget. The timer flushes the pending render at budget expiry;
  /// [_flushRender] no-ops while this is active so drain-end flushes
  /// cannot paint early. Immediate (non-coalesceable) requests cancel
  /// it and render on the usual microtask/drain path.
  Timer? _coalesceRenderTimer;

  /// The zone in which the program is running.
  ///
  /// When [ProgramConfig.captureOutput] is enabled, this is the zone
  /// created by [runZoned] that intercepts `print()`. Message processing
  /// via [_drainMessageQueue] runs inside this zone so that `print()`
  /// calls from model code are always captured, regardless of whether
  /// the drain was triggered by an external [send] call or an internal
  /// event.
  Zone? _programZone;

  /// Terminal size at the last successful render.
  ///
  /// Even when the model returns the same view object, a window resize must
  /// still trigger rendering so the renderer can resize/reflow buffers.
  int? _lastRenderWidth;
  int? _lastRenderHeight;

  /// Last window size dispatched to the model from passive resize sources.
  int? _lastWindowSizeWidth;
  int? _lastWindowSizeHeight;

  /// The renderer for output.
  TuiRenderer? _renderer;

  /// The key parser for input.
  final KeyParser _keyParser = KeyParser();
  final UvTuiInputParser _uvInputParser = UvTuiInputParser();

  /// Flushes pending input from whichever parser is active (UV or legacy)
  /// after [ProgramConfig.inputTimeout].
  Timer? _inputTimeoutTimer;
  Timer? _metricsTimer;
  Timer? _frameTickTimer;
  Timer? _resizeCoalesceTimer;
  int? _pendingResizeWidth;
  int? _pendingResizeHeight;
  ResizeCoalescerState _resizeCoalescerState = const ResizeCoalescerState();
  static const ResizeCoalescer _resizeCoalescer = ResizeCoalescer();
  bool _degradationRepaintScheduled = false;
  DegradationLevel? _lastRenderedDegradationLevel;
  late final RenderBudgetController _renderBudgetController =
      RenderBudgetController(
        options: _config.renderBudget,
        frameBudget: Duration(
          milliseconds: Duration.millisecondsPerSecond ~/ _config.fps,
        ),
      );

  /// Frame tick state for FrameTickMsg.
  int _frameNumber = 0;
  DateTime? _lastFrameTime;

  StartupProbeRunner? _startupProbes;
  StartupProbeContext? _startupProbeContext;
  ProgramStatusSupport? _programStatusSupport;
  bool _runFailed = false;

  /// Stream subscription for input.
  StreamSubscription<List<int>>? _inputSubscription;
  StreamSubscription<Msg>? _replaySubscription;
  int _replayDepth = 0;
  Timer? _cancelTimeoutTimer;
  bool _cancelSourcesListening = false;
  Object? _cancellationError;
  StackTrace? _cancellationStackTrace;
  bool _macroRecording = false;
  final List<ProgramReplayStep> _macroSteps = <ProgramReplayStep>[];
  DateTime? _lastMacroEventAt;

  /// Active stream commands.
  final List<StreamCmd> _streamCommands = [];

  /// Active repeating commands.
  final List<EveryCmd> _everyCommands = [];

  /// Delayed one-shot commands (tick/delayed) with a pending timer.
  final List<DelayedCmd> _delayedCommands = [];

  /// Whether the program is running.
  bool _running = false;

  /// Whether [run] has ever been called; a Program is single-use.
  bool _hasRun = false;
  bool _cancelled = false;

  /// Message queue for sequential processing.
  final Queue<Msg> _messageQueue = Queue<Msg>();

  /// Whether we're currently processing a message (prevents reentrant calls).
  bool _processingMessage = false;

  int _traceMsgId = 0;
  DateTime? _lastQueuedKeyAt;
  DateTime? _lastProcessedKeyAt;
  DateTime? _lastInteractiveInputAt;
  int _traceRenderId = 0;
  int _renderGeneration = 0;
  static const Duration _recentInputBackpressureWindow = Duration(
    milliseconds: 120,
  );

  /// Whether we're in the initialization phase (suppresses renders until init completes).
  bool _initializing = false;

  /// Whether init-command completions are being drained before the first frame.
  bool _drainingInitMessages = false;

  /// Whether the first user-visible frame has already been painted.
  bool _initialRenderComplete = false;

  /// Whether a graceful quit should happen immediately after the first render.
  bool _quitAfterInitialRender = false;

  /// Messages deferred until after the first frame is painted.
  ///
  /// This is mainly for async init-time exec completions: the process may
  /// finish before the first render, but the initialized view should still
  /// paint once before completion logic runs.
  final List<Msg> _deferredUntilAfterInitialRender = <Msg>[];

  /// Whether cleanup has already been performed (prevents double cleanup).
  bool _cleanedUp = false;

  /// Whether the terminal background color was overridden via OSC 11.
  bool _bgColorOverridden = false;

  /// Whether the terminal foreground color was overridden via OSC 10.
  bool _fgColorOverridden = false;

  /// Whether the terminal cursor color was overridden via OSC 12.
  bool _cursorColorOverridden = false;

  /// Whether the terminal cursor style was overridden from the default block blink.
  bool _cursorStyleOverridden = false;

  /// Whether the terminal progress bar was overridden via OSC 9;4.
  bool _progressBarOverridden = false;

  /// Whether the terminal is temporarily released for exec/suspend.
  bool _terminalReleased = false;

  /// Sticky cursor visibility override requested by control messages.
  bool? _desiredCursorVisibilityOverride;

  DateTime _now() => _config.nowProvider();
  bool? _appliedCursorVisibilityOverride;

  /// Monotonic token for released-terminal exec lifecycles.
  int _terminalReleaseGeneration = 0;

  /// The last window title this program believes it applied.
  String? _appliedWindowTitle;

  /// A window title requested while the terminal was temporarily released.
  String? _releasedWindowTitle;

  /// Desired mouse tracking mode for the current runtime/view state.
  MouseMode _desiredMouseMode = MouseMode.none;

  /// Mouse tracking mode currently applied to the terminal.
  MouseMode _appliedMouseMode = MouseMode.none;

  /// Whether bracketed paste should be enabled for the current runtime/view state.
  bool _desiredBracketedPaste = false;

  /// Whether bracketed paste is currently enabled on the terminal.
  bool _appliedBracketedPaste = false;

  /// Whether focus reporting should be enabled for the current runtime/view state.
  bool _desiredFocusReporting = false;

  /// Whether focus reporting is currently enabled on the terminal.
  bool _appliedFocusReporting = false;

  /// Desired kitty keyboard enhancement flags for the current runtime/view state.
  int _desiredKeyboardEnhancementFlags = 0;

  /// Kitty keyboard enhancement flags currently applied to the terminal.
  int _appliedKeyboardEnhancementFlags = 0;

  /// Persistent alt-screen state requested by control messages in inline mode.
  bool _commandAltScreenEnabled = false;

  /// Per-view alt-screen override for inline-mode programs.
  bool? _viewAltScreenOverride;

  /// Whether inline-mode dynamic alt-screen is currently active.
  bool _appliedDynamicAltScreen = false;

  /// Completer for the run() method.
  Completer<void>? _runCompleter;

  /// Final model snapshot captured during cleanup.
  M? _finalModel;

  /// Signal subscriptions.
  StreamSubscription<void>? _sigintSubscription;
  StreamSubscription<void>? _sigtermSubscription;
  StreamSubscription<void>? _sighupSubscription;
  StreamSubscription<void>? _sigwinchSubscription;
  StreamSubscription<TerminalDimensions>? _backendResizeSubscription;
  StreamSubscription<void>? _backendShutdownSubscription;
  bool _backendShutdownRequested = false;

  /// Stored panic for re-throwing after cleanup.
  Object? _panic;
  StackTrace? _panicStackTrace;

  /// Errors that occurred during cleanup (for debugging).
  final List<Object> _cleanupErrors = [];

  /// Returns any errors that occurred during cleanup.
  ///
  /// This is useful for debugging cleanup issues. Cleanup errors are
  /// normally swallowed to ensure terminal restoration always completes,
  /// but they are collected here for inspection.
  List<Object> get cleanupErrors => List.unmodifiable(_cleanupErrors);

  /// OSC 7501 support detected by startup probing or feature replies.
  ///
  /// `null` when probes were skipped, unsupported, or no reply arrived.
  ProgramStatusSupport? get programStatusSupport => _programStatusSupport;

  /// Returns the current model (for testing).
  M? get currentModel => _model;

  /// Program-attached agent runtime, or `null` when the agent surface is
  /// disabled (`ProgramConfig.agent` absent or `enabled: false`).
  AgentRuntime? get agentRuntime => _agentRuntime;

  /// Error captured if the optional agent transport failed to start.
  ///
  /// Transport startup failure never blocks the TUI; the in-process
  /// [agentRuntime] remains usable.
  Object? get agentTransportError => _agentTransportError;

  /// Whether the program is currently running.
  bool get isRunning => _running;

  /// Final model after the program exits (captured before cleanup).
  M? get finalModel => _finalModel;

  /// Runs the TUI program.
  ///
  /// This method:
  /// 1. Sets up the terminal
  /// 2. Initializes the model
  /// 3. Starts the event loop
  /// 4. Waits for quit signal
  /// 5. Cleans up and exits
  ///
  /// Returns the final model on exit, or the initial model if no snapshot exists.
  ///
  /// If [ProgramConfig.catchPanics] is true (default), exceptions are caught,
  /// the terminal is restored, and a formatted error is printed.
  ///
  /// A Program instance is single-use: calling [run] a second time throws a
  /// [StateError] instead of reusing stale runtime state.
  Future<M> run() async {
    if (_running) {
      throw StateError('Program is already running');
    }
    if (_hasRun) {
      throw StateError(
        'Program instances are single-use; create a new Program to run again',
      );
    }
    _hasRun = true;

    TuiTrace.startSession();
    _running = true;
    _cancelled = false;
    _runFailed = false;
    _killed = false;
    _cleanedUp = false;
    _cancelSourcesListening = false;
    _cancellationError = null;
    _cancellationStackTrace = null;
    _cancelTimeoutTimer?.cancel();
    _cancelTimeoutTimer = null;
    _diagnostics?.reset();
    final programDevTools = _programDevTools;
    if (programDevTools != null) {
      programDevTools.updateCustomMetrics(ProgramDiagnosticsMetrics.values);
      _devToolsMetricsSubscription = ProgramDiagnosticsMetrics.changes.listen((
        metrics,
      ) {
        programDevTools.updateCustomMetrics(metrics);
        _scheduleRender(metricsOnly: true);
      });
    }
    _cleanupErrors.clear();
    _runCompleter = Completer<void>();
    _panic = null;
    _panicStackTrace = null;

    if (_config.captureOutput ||
        (_config.diagnostics?.captureOutput ?? false)) {
      await runZoned(
        _runInner,
        zoneSpecification: ZoneSpecification(
          print: (self, parent, zone, line) {
            // Intercept print() and dispatch as a message instead of
            // writing to stdout (which would corrupt the TUI display).
            if (_running) {
              send(CapturedOutputMsg(line));
            }
          },
        ),
      );
    } else {
      await _runInner();
    }
    return _finalModel ?? _initialModel;
  }

  /// Common run body shared by the zone-wrapped and unwrapped paths.
  Future<void> _runInner() async {
    _programZone = Zone.current;
    if (_config.catchPanics) {
      await _runWithPanicRecovery();
    } else {
      await _runWithoutPanicRecovery();
    }
  }

  /// Runs the program with panic recovery enabled.
  Future<void> _runWithPanicRecovery() async {
    try {
      await _setup();
      _setupCancelListener();
      await _initialize();
      await _runCompleter!.future;
    } catch (e, st) {
      _panic = e;
      _panicStackTrace = st;
    } finally {
      await _cleanup();
      _running = false;
    }

    // Print panic information after terminal is restored
    if (_panic != null) {
      _printPanic(_panic!, _panicStackTrace);
      return;
    }

    if (_cancelled) {
      throw ProgramCancelledError();
    }
  }

  /// Runs the program without panic recovery (for debugging).
  Future<void> _runWithoutPanicRecovery() async {
    try {
      await _setup();
      _setupCancelListener();
      await _initialize();
      await _runCompleter!.future;
      final cancellationError = _cancellationError;
      if (cancellationError != null) {
        Error.throwWithStackTrace(
          cancellationError,
          _cancellationStackTrace ?? StackTrace.current,
        );
      }
    } catch (_) {
      _runFailed = true;
      rethrow;
    } finally {
      await _cleanup();
      _running = false;
      if (_cancelled) {
        throw ProgramCancelledError();
      }
    }
  }

  /// Starts the configured cancellation sources.
  ///
  /// Registration occurs after
  /// terminal setup ([_setup]) and before model initialization ([_initialize]).
  /// Each factory in [ProgramConfig.cancellations] is invoked once per run.
  /// The first factory future or timeout to complete cancels the run
  /// with [ProgramCancelledError]. Listeners are detached in [_cleanup]; an
  /// arbitrary Dart future cannot itself be cancelled, so late completions are
  /// ignored. Errors thrown by factories or their futures follow the program's
  /// [ProgramConfig.catchPanics] policy.
  void _setupCancelListener() {
    final cancellations = _config.cancellations;
    final timeout = _config.timeout;
    if (cancellations.isEmpty && timeout == null) return;

    _cancelSourcesListening = true;
    _cancellationError = null;
    _cancellationStackTrace = null;

    for (final factory in cancellations) {
      // A synchronous throw propagates out of setup and follows the run
      // variant's panic policy (print and recover, or rethrow).
      final future = factory();
      unawaited(
        future.then<void>(
          (_) => _onCancellationTriggered(),
          onError: (Object error, StackTrace stackTrace) {
            _handleCancellationError(error, stackTrace);
          },
        ),
      );
    }

    if (timeout != null) {
      _cancelTimeoutTimer = Timer(timeout, _onCancellationTriggered);
    }
  }

  void _onCancellationTriggered() {
    if (!_cancelSourcesListening || !_running) return;
    _cancelled = true;
    _quit();
  }

  void _handleCancellationError(Object error, StackTrace stackTrace) {
    if (!_cancelSourcesListening || !_running) return;
    if (_config.catchPanics) {
      _panic ??= error;
      _panicStackTrace ??= stackTrace;
      _quit();
    } else {
      _cancellationError ??= error;
      _cancellationStackTrace ??= stackTrace;
      _runFailed = true;
      _quit();
    }
  }

  /// Applies the [ProgramConfig.catchPanics] policy to a fault thrown by
  /// model `update`/`view`, filters, or interceptors.
  ///
  /// Returns `true` when the fault was captured as a panic and the program
  /// was asked to quit (terminal restoration happens in cleanup). Returns
  /// `false` when panics are not caught, so the caller rethrows.
  bool _capturePanic(Object error, StackTrace stackTrace) {
    if (!_config.catchPanics) return false;
    _panic ??= error;
    _panicStackTrace ??= stackTrace;
    _quit();
    return true;
  }

  /// Prints a formatted panic message to stderr.
  void _printPanic(Object error, StackTrace? stackTrace) {
    // ANSI color codes
    const reset = Ansi.reset;
    final red = Ansi.fg16(1);
    final yellow = Ansi.fg16(3);
    final cyan = Ansi.fg16(6);
    const dim = Ansi.dim;
    const bold = Ansi.bold;

    // Check if stderr supports ANSI
    final useColor = _supportsAnsiColors();

    String colored(String text, String color) {
      return useColor ? '$color$text$reset' : text;
    }

    platform.stderrWriteln('');
    platform.stderrWriteln(colored('  PANIC  ', '$bold$red'));
    platform.stderrWriteln('');

    // Exception type and message
    final errorType = error.runtimeType.toString();
    final errorMessage = error.toString();

    platform.stderrWriteln(colored('  $errorType', '$bold$yellow'));
    platform.stderrWriteln('');

    // Exception message lines
    final messageLines = errorMessage.split('\n');
    for (final line in messageLines) {
      platform.stderrWriteln('  ${colored(line, yellow)}');
    }

    // Stack trace
    if (stackTrace != null) {
      platform.stderrWriteln('');
      platform.stderrWriteln(colored('  Stack trace:', dim));
      platform.stderrWriteln('');

      final lines = stackTrace.toString().split('\n');
      var frameCount = 0;

      for (final line in lines) {
        if (line.trim().isEmpty) continue;
        if (frameCount >= _config.maxStackFrames) {
          platform.stderrWriteln(colored('  ... and more frames', dim));
          break;
        }

        // Parse and format stack frame
        // Format: #0      functionName (package:path/file.dart:line:col)
        final match = RegExp(r'#(\d+)\s+(\S+)\s+\((.+)\)').firstMatch(line);
        if (match != null) {
          final number = match.group(1)!.padLeft(2);
          final member = match.group(2)!;
          final location = match.group(3)!;

          platform.stderrWriteln(
            '  ${colored(number, dim)}  ${colored(member, cyan)}',
          );
          platform.stderrWriteln('      ${colored(location, dim)}');
          frameCount++;
        } else {
          // Fallback for non-standard format
          platform.stderrWriteln('  ${colored(line.trim(), dim)}');
          frameCount++;
        }
      }
    }

    platform.stderrWriteln('');
  }

  /// Checks if the terminal supports ANSI color codes.
  bool _supportsAnsiColors() {
    // Check NO_COLOR environment variable (https://no-color.org/)
    if (platform.environment.containsKey('NO_COLOR')) {
      return false;
    }
    return platform.stderrSupportsAnsi;
  }

  /// Sets up the terminal and renderer.
  Future<void> _setup() async {
    final binding = _binding = _host.bind(_config);
    _terminal =
        binding.terminal ??
        platform.createDefaultTerminal(
          inputTTY: binding.inputTTY,
          output: _config.output,
        );

    _wasRaw = _terminal!.isRawMode;
    if (_customRenderer != null && binding.renderer != null) {
      throw ArgumentError(
        'Provide a renderer through the host or the launcher, not both.',
      );
    }
    // Enable raw mode for character-by-character input
    _terminal!.enableRawMode();
    if (TuiTrace.enabled) {
      _trace(
        'setup terminal=${_terminal.runtimeType} raw=${_terminal?.isRawMode}',
      );
      _trace(
        'setup options altScreen=${_config.altScreen} '
        'mouse=${_config.mouseMode} '
        'fps=${_config.fps} '
        'uvRenderer=${_config.useUltravioletRenderer} '
        'uvInput=${_config.useUltravioletInputDecoder} '
        'disableRenderer=${_config.disableRenderer} '
        'replay=${_config.replay != null} '
        'blockInputWhileReplay=${_config.blockInputWhileReplay}',
      );
    }

    // Set startup title if provided
    if (_config.startupTitle != null) {
      _terminal!.write(Ansi.setTitle(_config.startupTitle!));
      _appliedWindowTitle = _config.startupTitle;
    }

    // Set up renderer based on options
    final effectiveMode = _config.screenMode;
    final rendererOptions = TuiRendererOptions(
      fps: _config.fps,
      altScreen:
          effectiveMode == ScreenMode.fullScreen && !_config.disableRenderer,
      hideCursor: _config.hideCursor && !_config.disableRenderer,
      ansiCompress: _config.ansiCompress,
      screenMode: effectiveMode,
      inlineHeight: _config.inlineHeight,
      uiAnchor: _config.uiAnchor,
      fixedViewport: _config.fixedViewport,
    );

    // Install backend/signal listeners before enabling any terminal
    // modes: a SIGTERM/SIGHUP arriving after mouse/alt-screen setup but
    // before handlers exist would kill the VM mid-frame and leave the
    // terminal garbled. Early shutdown requests are latched in
    // _handleBackendShutdown and honored by _initialize.
    _setupBackendLifecycleListeners();
    if (_config.signalHandlers) {
      _setupSignalHandlers(
        handleInterrupt: _backendShutdownSubscription == null,
        handleResize: _backendResizeSubscription == null,
      );
    }

    _setupRenderer(rendererOptions);

    // Enable mouse tracking if requested
    _applyMouseMode();
    if (TuiTrace.enabled) {
      _trace('setup mouse mode=${_config.mouseMode}');
    }

    // Enable bracketed paste if requested
    if (_config.bracketedPaste) {
      _setDesiredBracketedPaste(true);
    }

    // Start listening for input
    _startInputListener();

    // Bind DevTools bridge if an interceptor supports it.
    for (final interceptor in _config.interceptors) {
      if (interceptor case final ArtisanalDevTools dt) {
        dt.bindOptions(_config);
      }
    }
  }

  void _createRenderer(TuiRendererOptions options) {
    if (_config.disableRenderer) {
      _renderer = SimpleTuiRenderer(terminal: _terminal!, options: options);
    } else if (_config.useUltravioletRenderer ||
        options.screenMode == ScreenMode.fixed) {
      _renderer = UltravioletTuiRenderer(
        terminal: _terminal!,
        options: options,
      );
    } else if (options.screenMode == ScreenMode.fullScreen) {
      _renderer = FullScreenTuiRenderer(terminal: _terminal!, options: options);
    } else {
      _renderer = InlineTuiRenderer(terminal: _terminal!, options: options);
    }
    _renderer!.initialize();
  }

  /// Sets up the renderer, respecting a custom renderer if one was provided.
  void _setupRenderer(TuiRendererOptions options) {
    final custom = _binding?.renderer ?? _customRenderer;
    if (custom != null) {
      _renderer = custom;
      _renderer!.initialize();
    } else {
      _createRenderer(options);
    }
    // The resolved program FPS is the target rate for whatever renderer the
    // program actually renders with, including custom/browser renderers.
    final metrics = _renderer!.metrics;
    if (metrics != null) {
      metrics.targetFps = _config.fps.toDouble();
    }
  }

  /// Initializes the model and renders initial view.
  Future<void> _initialize() async {
    _replayDepth = 0;
    _model = _initialModel;

    // Suppress renders during initialization to avoid visual flash of pre-init state
    _initializing = true;

    // Send initial window size (model receives this before init runs)
    final size = _terminal!.size;
    _lastWindowSizeWidth = size.width;
    _lastWindowSizeHeight = size.height;
    _processMessage(WindowSizeMsg(size.width, size.height));

    // Send initial color profile (model receives this before init runs)
    _processMessage(ColorProfileMsg(_terminal!.colorProfile));

    // Kick off the init command before first render, but do not block the
    // first paint on long-running or delayed side effects such as timers,
    // process launches, or network work. This keeps startup responsive while
    // still allowing immediately-resolved init messages to land in the same
    // initialization turn.
    final initCmd = _model!.init();
    if (initCmd != null) {
      _drainingInitMessages = true;
      try {
        unawaited(_executeCommand(initCmd));
        await Future<void>.microtask(() {});
        _drainMessageQueue();
      } finally {
        _drainingInitMessages = false;
      }
    }

    if (_quitAfterInitialRender) {
      _startupProbes = null;
      _startupProbeContext = null;
      _initializing = false;
      _render();
      _initialRenderComplete = true;
      _quitAfterInitialRender = false;
      _quit();
      return;
    }

    await _runPreRenderStartupProbesIfNeeded();
    _drainMessageQueue();
    if (!_running || _backendShutdownRequested) {
      _startupProbes = null;
      _startupProbeContext = null;
      return;
    }
    _startupProbes?.drain(_processMessage);
    _drainMessageQueue();
    if (!_running || _backendShutdownRequested) {
      _startupProbes = null;
      _startupProbeContext = null;
      return;
    }
    final skipPostRenderStartupProbes = _startupProbes?.wasAborted ?? false;
    _startupProbes = null;
    _startupProbeContext = null;

    // Initialization complete - render the initialized state immediately so the
    // user sees content without waiting for startup probes.
    _initializing = false;
    final renderGenerationBeforeInitialRender = _renderGeneration;
    _render();
    if (_renderGeneration != renderGenerationBeforeInitialRender) {
      _initialRenderComplete = true;
      _drainDeferredUntilAfterInitialRender();
    }
    if (!_running || _backendShutdownRequested) {
      _startupProbes = null;
      _startupProbeContext = null;
      return;
    }

    if (skipPostRenderStartupProbes) {
      _syncModelOptionalTimers();
      await _startAgentTransportIfEnabled();
      _notifyInterceptorsOnStart();
      _startReplay();
      if (await _shouldInitializeHotReload()) {
        await initializeHotReload();
      }
      return;
    }

    // Run startup probes (e.g. emoji width detection) AFTER the first frame is
    // painted.  The probe uses cursor save/restore on the already-active alt
    // screen so the user never sees a blank flash.
    //
    // Always force a full re-render after probes complete: the emoji width
    // probe clears the last terminal line (where status bars, etc. live) to
    // avoid visual artifacts during probing.  Even if the emoji presentation
    // width didn't change, the terminal display was disturbed and must be
    // repainted.
    await _runPostRenderStartupProbesIfNeeded();
    _drainMessageQueue();
    if (!_running || _backendShutdownRequested) {
      _startupProbes = null;
      _startupProbeContext = null;
      return;
    }
    _startupProbes?.drain(_processMessage);
    _drainMessageQueue();
    if (!_running || _backendShutdownRequested) {
      _startupProbes = null;
      _startupProbeContext = null;
      return;
    }
    if (_startupProbes case final probes? when !probes.wasAborted) {
      _forceRender();
    }
    _startupProbes = null;
    _startupProbeContext = null;

    // Start optional runtime timers (metrics + frame ticks) based on current
    // model capabilities/flags.
    _syncModelOptionalTimers();

    // Start the optional loopback agent transport after the first stable
    // frame so snapshot reads see an initialized model.
    await _startAgentTransportIfEnabled();

    // Start automation hooks after the first stable frame is rendered.
    _notifyInterceptorsOnStart();
    _startReplay();

    // Initialize hot reload after the model and first render are ready.
    // This must happen after _model is set (otherwise _processMessage
    // silently drops status messages because _model == null).
    if (await _shouldInitializeHotReload()) {
      await initializeHotReload();
    }
  }

  void _notifyInterceptorsOnStart() {
    for (final interceptor in _config.interceptors) {
      interceptor.onStart(send);
    }
  }

  void _startReplay() {
    final replay = _config.replay;
    if (replay == null || _replaySubscription != null) return;
    _startReplayStream(replay.toStream(), parser: 'replay');
  }

  void _startReplayStream(Stream<Msg> stream, {required String parser}) {
    unawaited(_cancelReplayStream());
    _replayDepth += 1;
    if (TuiTrace.enabled) {
      _trace(
        'replay stream start parser=$parser '
        'blockInputWhileReplay=${_config.blockInputWhileReplay}',
        tag: TraceTag.input,
      );
    }
    late final StreamSubscription<Msg> subscription;
    subscription = stream.listen(
      (msg) {
        if (!_running) return;
        _traceInputBatch(
          parser: parser,
          flush: false,
          messages: <Msg>[msg],
          dropped: 0,
        );
        _runWithReplayDepth(() => send(msg));
      },
      onError: (error, stackTrace) {
        if (_replaySubscription == subscription) {
          _replaySubscription = null;
        }
        _replayDepth = 0;
        if (TuiTrace.enabled) {
          _trace(
            'replay stream error parser=$parser: $error',
            tag: TraceTag.input,
          );
        }
      },
      onDone: () {
        if (_replaySubscription == subscription) {
          _replaySubscription = null;
        }
        _replayDepth = 0;
        if (TuiTrace.enabled) {
          _trace('replay stream done parser=$parser', tag: TraceTag.input);
        }
      },
    );
    _replaySubscription = subscription;
  }

  Future<void> _cancelReplayStream() async {
    final subscription = _replaySubscription;
    if (subscription == null) return;
    _replaySubscription = null;
    _replayDepth = 0;
    // Do not await: cancelling an async* generator suspended in a delay
    // only completes once the generator resumes, which must not block
    // program exit.
    subscription.cancel().ignore();
  }

  /// Starts a periodic timer to send render metrics to the model.
  void _startMetricsTimer() {
    if (_metricsTimer != null) return;
    if (_config.metricsInterval <= Duration.zero) return;
    if (_model case RenderMetricsModel(:final wantsRenderMetrics)
        when !wantsRenderMetrics) {
      return;
    }

    _metricsTimer = Timer.periodic(_config.metricsInterval, (_) {
      if (_terminalReleased) return;
      final metrics = _renderer?.metrics;
      if (metrics != null) {
        send(RenderMetricsMsg(metrics));
      }
    });
  }

  /// Effective frame-tick demand for the current model/config.
  ///
  bool get _effectiveFrameTickDemand => switch (_model) {
    FrameTickModel(:final wantsFrameTicks) => wantsFrameTicks,
    _ => false,
  };

  /// Starts the automatic frame tick timer.
  ///
  /// Sends [FrameTickMsg] at regular intervals based on
  /// [ProgramConfig.fps] when [_effectiveFrameTickDemand] is true.
  void _startFrameTickTimer() {
    if (_frameTickTimer != null) return;
    if (!_effectiveFrameTickDemand) return;

    // Calculate interval from fps
    final intervalMs = (Duration.millisecondsPerSecond / _config.fps).round();
    final interval = Duration(milliseconds: intervalMs);

    // Initialize frame tick state
    _frameNumber = 0;
    _lastFrameTime = _now();

    _frameTickTimer = Timer.periodic(interval, (_) {
      if (!_running || _terminalReleased) return;

      final now = _now();
      final delta = _lastFrameTime != null
          ? now.difference(_lastFrameTime!)
          : interval;

      _frameNumber++;
      _lastFrameTime = now;

      send(FrameTickMsg(time: now, frameNumber: _frameNumber, delta: delta));
    });
  }

  void _stopMetricsTimer() {
    try {
      _metricsTimer?.cancel();
    } catch (_) {}
    _metricsTimer = null;
  }

  void _stopFrameTickTimer() {
    try {
      _frameTickTimer?.cancel();
    } catch (_) {}
    _frameTickTimer = null;
  }

  void _stopResizeCoalesceTimer() {
    try {
      _resizeCoalesceTimer?.cancel();
    } catch (_) {}
    _resizeCoalesceTimer = null;
    _pendingResizeWidth = null;
    _pendingResizeHeight = null;
  }

  void _syncModelOptionalTimers() {
    // Render metrics timer.
    if (_config.metricsInterval <= Duration.zero) {
      _stopMetricsTimer();
    } else {
      final wantsMetrics = switch (_model) {
        RenderMetricsModel(:final wantsRenderMetrics) => wantsRenderMetrics,
        _ => true,
      };
      if (wantsMetrics) {
        _startMetricsTimer();
      } else {
        _stopMetricsTimer();
      }
    }

    // Frame tick timer.
    if (_effectiveFrameTickDemand) {
      _startFrameTickTimer();
    } else {
      _stopFrameTickTimer();
    }
  }

  void _setupBackendLifecycleListeners() {
    // A split host puts the backend behind SplitTerminal.control (which
    // may itself be split); unwrap to find the BackendTerminal, if any.
    var terminal = _terminal;
    while (terminal is SplitTerminal) {
      terminal = terminal.control;
    }
    if (terminal is! BackendTerminal) return;

    final resizeStream = terminal.resizeStream;
    if (resizeStream != null) {
      _backendResizeSubscription = resizeStream.listen((size) {
        _sendWindowSizeIfChanged(size.width, size.height, coalesce: true);
      });
    }

    final shutdownStream = terminal.shutdownStream;
    if (shutdownStream != null) {
      _backendShutdownSubscription = shutdownStream.listen((_) {
        _handleBackendShutdown();
      });
    }
  }

  void _handleBackendShutdown() {
    if (_backendShutdownRequested) return;
    _backendShutdownRequested = true;
    if (!_running) {
      // Shutdown arrived during setup, before the model exists. The
      // request stays latched: _initialize aborts before first render
      // and run() proceeds straight to terminal cleanup/restore.
      return;
    }

    if (_config.sendInterrupt) {
      send(const InterruptMsg());
    } else {
      send(const KeyMsg(Key(KeyType.runes, runes: [0x63], ctrl: true)));
    }

    scheduleMicrotask(() {
      if (!_running) return;
      quit();
      // quit() sends a QuitMsg through the normal pipeline, where a
      // MessageFilter (e.g. prevent-quit guards for unsaved changes)
      // can swallow it — after send() drains synchronously, _running
      // is still true in that case. A forced shutdown (SIGTERM/
      // SIGHUP/backend disconnect) must nevertheless terminate and
      // restore terminal modes, so escalate to the unfilterable
      // kill() path (same teardown, no final render, wasKilled=true).
      // _quitAfterInitialRender means the quit was accepted during
      // init-message draining and will complete gracefully.
      if (_running && !_quitAfterInitialRender) {
        kill();
      }
    });
  }

  /// Sets up signal handlers for graceful shutdown and resize.
  void _setupSignalHandlers({
    required bool handleInterrupt,
    required bool handleResize,
  }) {
    if (handleInterrupt) {
      _sigintSubscription = platform.watchSigint(() {
        if (_config.sendInterrupt) {
          send(const InterruptMsg());
        } else {
          send(const KeyMsg(Key(KeyType.runes, runes: [0x63], ctrl: true)));
        }
      });
      // SIGTERM (kill/monitors/timeout) and SIGHUP (terminal close,
      // pane kill) take the backend-shutdown path: the model first
      // receives an InterruptMsg, then the program quits on the next
      // microtask if the model does not, so the normal cleanup restores
      // terminal modes instead of the VM dying mid-frame.
      _sigtermSubscription = platform.watchSigterm(_handleBackendShutdown);
      _sighupSubscription = platform.watchSighup(_handleBackendShutdown);
    }

    // SIGTERM/SIGHUP (e.g. `kill`, IDE stop, terminal close) must take
    // the graceful quit path so teardown flushes mode-disable
    // sequences (mouse reporting, bracketed paste, alt screen)
    // instead of leaking them into the shell. Without a watcher the
    // default action terminates the process instantly. When
    // [handleInterrupt] is false a backend shutdown stream only forwards
    // its own SIGINT, never SIGTERM/SIGHUP, so watch them here. When it
    // is true the block above already installed both watches; installing
    // again would overwrite the subscription fields and leak the first
    // watches — a leaked signal watch keeps the event loop (and thus
    // the process) alive forever after quit.
    if (!handleInterrupt) {
      // Route through the backend-shutdown path (interrupt, then forced
      // quit escalating to kill()) rather than a plain filterable quit():
      // a prevent-quit MessageFilter must not swallow SIGTERM/SIGHUP.
      _sigtermSubscription = platform.watchSigterm(_handleBackendShutdown);
      _sighupSubscription = platform.watchSighup(_handleBackendShutdown);
    }

    if (handleResize) {
      _sigwinchSubscription = platform.watchSigwinch(() {
        final size = _terminal!.size;
        _sendWindowSizeIfChanged(size.width, size.height, coalesce: true);
      });
    }
  }

  bool _sendWindowSizeIfChanged(
    int width,
    int height, {
    bool coalesce = false,
    bool drain = true,
  }) {
    final sameAsLast =
        _lastWindowSizeWidth == width && _lastWindowSizeHeight == height;
    final sameAsPending =
        _pendingResizeWidth == width && _pendingResizeHeight == height;
    if (sameAsLast || sameAsPending) {
      return false;
    }
    if (coalesce) {
      final next = _resizeCoalescer.next(_resizeCoalescerState, _now());
      _resizeCoalescerState = next;
      if (next.delay > Duration.zero) {
        _pendingResizeWidth = width;
        _pendingResizeHeight = height;
        _resizeCoalesceTimer?.cancel();
        _resizeCoalesceTimer = Timer(next.delay, () {
          final pendingWidth = _pendingResizeWidth;
          final pendingHeight = _pendingResizeHeight;
          _pendingResizeWidth = null;
          _pendingResizeHeight = null;
          if (pendingWidth == null || pendingHeight == null) return;
          _dispatchWindowSize(pendingWidth, pendingHeight);
        });
        return false;
      }
    }
    return _dispatchWindowSize(width, height, drain: drain);
  }

  bool _dispatchWindowSize(int width, int height, {bool drain = true}) {
    _lastWindowSizeWidth = width;
    _lastWindowSizeHeight = height;
    if (drain) {
      send(WindowSizeMsg(width, height));
      return true;
    }
    return _enqueueMessage(WindowSizeMsg(width, height));
  }

  /// Starts listening for terminal input.
  void _startInputListener() {
    // `.noInput()` never subscribes to any input source.
    if (_config.inputDisabled) return;
    // Use custom input stream if provided, otherwise use terminal input
    final inputStream =
        _config.input ??
        ((_binding?.inputTTY == true && _terminal is! SplitTerminal)
            ? _openTtyInput()
            : null) ??
        _terminal!.input;
    _inputSubscription = inputStream.listen(
      _handleInput,
      onError: (error) {
        // Avoid direct stdout writes while a TUI is running (UV renderer will
        // desync). Best-effort: surface the issue via the program pipeline.
        scheduleMicrotask(() {
          if (!_running) return;
          send(PrintLineMsg('Input error: $error'));
        });
      },
      onDone: () {
        if (TuiTrace.enabled) {
          _trace('input stream closed');
        }
        // EOF on the input stream (e.g. piped stdin closing) must end the
        // program instead of leaving it running with no input source.
        if (_running && !_cleanedUp) quit();
      },
    );
  }

  Stream<List<int>>? _openTtyInput() => platform.ttyOpenRead();

  void _trace(String message, {TraceTag tag = TraceTag.general}) {
    if (!TuiTrace.enabled) return;
    TuiTrace.log(message, tag: tag);
  }

  String _traceMsgSummary(Msg msg) {
    return switch (msg) {
      KeyMsg(:final key) => 'KeyMsg(${key.toString()})',
      MouseMsg(:final action, :final button, :final x, :final y) =>
        'MouseMsg($action $button @ $x,$y)',
      WindowSizeMsg(:final width, :final height) =>
        'WindowSizeMsg($width,$height)',
      UvEventMsg(:final event) => _traceUvEventSummary(event),
      _ => msg.runtimeType.toString(),
    };
  }

  Map<String, Object?> _traceMsgPayload(Msg msg) {
    return switch (msg) {
      KeyMsg(:final key) => <String, Object?>{
        'kind': 'key',
        'keyType': key.type.name,
        if (key.runes.isNotEmpty) 'runes': key.runes,
        if (key.ctrl) 'ctrl': true,
        if (key.alt) 'alt': true,
        if (key.shift) 'shift': true,
        if (key.meta) 'meta': true,
        if (key.hyper) 'hyper': true,
        if (key.superKey) 'superKey': true,
        if (key.isRelease) 'isRelease': true,
        if (key.isRepeat) 'isRepeat': true,
      },
      MouseMsg(:final action, :final button, :final x, :final y) =>
        <String, Object?>{
          'kind': 'mouse',
          'action': action.name,
          'button': button.name,
          'x': x,
          'y': y,
          if (msg.ctrl) 'ctrl': true,
          if (msg.alt) 'alt': true,
          if (msg.shift) 'shift': true,
        },
      WindowSizeMsg(:final width, :final height) => <String, Object?>{
        'kind': 'window_size',
        'width': width,
        'height': height,
      },
      PasteMsg(:final content) => <String, Object?>{
        'kind': 'paste',
        'length': content.length,
      },
      UvEventMsg(:final event) => <String, Object?>{
        'kind': 'uv_event',
        'eventType': event.runtimeType.toString(),
        if (event is uvev.UnknownOscEvent) 'osc': event.value,
        if (event is uvev.ForegroundColorEvent) 'osc': '10',
        if (event is uvev.BackgroundColorEvent) 'osc': '11',
        if (event is uvev.CursorColorEvent) 'osc': '12',
        if (event is uvev.ColorPaletteEvent) 'osc': '4',
        if (event is uvev.WindowOpEvent) 'osc': '7/11',
        if (event is uvev.ClipboardEvent) 'osc': '52',
        if (event is uvev.DarkColorSchemeEvent ||
            event is uvev.LightColorSchemeEvent)
          'osc': '997',
      },
      _ => <String, Object?>{
        'kind': 'other',
        'runtimeType': msg.runtimeType.toString(),
      },
    };
  }

  String _traceUvEventSummary(Object event) {
    return switch (event) {
      uvev.ForegroundColorEvent(:final color) =>
        'UvEventMsg(ForegroundColorEvent ${color == null ? '(null)' : color.toString()})',
      uvev.BackgroundColorEvent(:final color) =>
        'UvEventMsg(BackgroundColorEvent ${color == null ? '(null)' : color.toString()})',
      uvev.CursorColorEvent(:final color) =>
        'UvEventMsg(CursorColorEvent ${color == null ? '(null)' : color.toString()})',
      uvev.ColorPaletteEvent(:final index, :final color) =>
        'UvEventMsg(ColorPaletteEvent $index ${color == null ? '(null)' : color.toString()})',
      uvev.DarkColorSchemeEvent() =>
        'UvEventMsg(DarkColorSchemeEvent osc=997;1)',
      uvev.LightColorSchemeEvent() =>
        'UvEventMsg(LightColorSchemeEvent osc=997;2)',
      uvev.UnknownOscEvent(:final value) =>
        'UvEventMsg(UnknownOscEvent osc=${_shortenForTrace(value)})',
      uvev.WindowOpEvent(:final op, :final args) =>
        'UvEventMsg(WindowOpEvent osc=$op args=$args)',
      uvev.ClipboardEvent(:final selection, :final content) =>
        'UvEventMsg(ClipboardEvent osc=52 sel=$selection len=${content.length})',
      _ => 'UvEventMsg(${event.runtimeType})',
    };
  }

  String _shortenForTrace(String value) {
    final oneLine = value.replaceAll('\n', r'\n');
    return oneLine.length <= 64 ? oneLine : '${oneLine.substring(0, 61)}...';
  }

  void _traceInputBatch({
    required String parser,
    required bool flush,
    required List<Msg> messages,
    required int dropped,
  }) {
    if (!TuiTrace.enabled) return;
    TuiTrace.event(
      TraceEventType.inputBatch,
      tag: TraceTag.input,
      fields: <String, Object?>{
        'parser': parser,
        'flush': flush,
        if (dropped > 0) 'dropped': dropped,
        'messages': messages
            .map<Map<String, Object?>>(_traceMsgPayload)
            .toList(growable: false),
      },
    );
  }

  String _traceBytes(List<int> bytes, {int limit = 32}) {
    final take = bytes.length > limit ? limit : bytes.length;
    final parts = <String>[];
    for (var i = 0; i < take; i++) {
      final b = bytes[i];
      parts.add(b.toRadixString(16).padLeft(2, '0'));
    }
    final suffix = bytes.length > limit ? EllipsisChars.horizontal : '';
    return '${parts.join(' ')}$suffix';
  }

  /// Handles raw input bytes from the terminal.
  void _handleInput(List<int> bytes) {
    if (TuiTrace.enabled) {
      final pendingInput = _config.useUltravioletInputDecoder
          ? _uvInputParser.hasPending
          : _keyParser.hasPending;
      _trace(
        'input bytes=${bytes.length} pending=$pendingInput '
        'hex=${_traceBytes(bytes)} raw=${_terminal?.isRawMode ?? false}',
        tag: TraceTag.input,
      );
    }

    if (_config.blockInputWhileReplay && _isReplayActive) {
      if (TuiTrace.enabled) {
        _trace(
          'input dropped while replay active bytes=${bytes.length}',
          tag: TraceTag.input,
        );
      }
      return;
    }

    if (_config.useUltravioletInputDecoder) {
      _inputTimeoutTimer?.cancel();

      final msgs = _collapseLikelyRunePaste(
        _uvInputParser.parseAll(bytes, expired: false),
      );
      final coalesced = _coalesceInputMsgs(msgs);
      final dropped = msgs.length - coalesced.length;
      _traceInputBatch(
        parser: 'uv',
        flush: false,
        messages: coalesced,
        dropped: dropped,
      );
      if (TuiTrace.enabled) {
        final summary = coalesced.isEmpty
            ? '(none)'
            : coalesced.map(_traceMsgSummary).join(', ');
        _trace(
          'parsed uv: $summary${dropped > 0 ? ' (dropped $dropped)' : ''}',
          tag: TraceTag.input,
        );
      }
      _dispatchParsedInputBatch(coalesced);

      if (_uvInputParser.hasPending) {
        _inputTimeoutTimer = Timer(_config.inputTimeout, () {
          if (!_running) return;
          final flushed = _collapseLikelyRunePaste(
            _uvInputParser.parseAll(const [], expired: true),
          );
          final coalesced = _coalesceInputMsgs(flushed);
          final dropped = flushed.length - coalesced.length;
          _traceInputBatch(
            parser: 'uv',
            flush: true,
            messages: coalesced,
            dropped: dropped,
          );
          if (TuiTrace.enabled) {
            final summary = coalesced.isEmpty
                ? '(none)'
                : coalesced.map(_traceMsgSummary).join(', ');
            _trace(
              'parsed uv flush: $summary'
              '${dropped > 0 ? ' (dropped $dropped)' : ''}',
              tag: TraceTag.input,
            );
          }
          _dispatchParsedInputBatch(coalesced);
        });
      }
      return;
    }

    // Parse bytes into keys and other messages (mouse, focus, paste)
    _inputTimeoutTimer?.cancel();
    final results = _keyParser.parseAll(bytes);
    _dispatchLegacyResults(results, flush: false);
    if (_keyParser.hasPending) {
      _inputTimeoutTimer = Timer(_config.inputTimeout, () {
        if (!_running) return;
        _dispatchLegacyResults(_keyParser.flush(), flush: true);
      });
    }
  }

  void _dispatchLegacyResults(
    List<ParseResult> results, {
    required bool flush,
  }) {
    final collapsedPaste = _collapseLikelyRunePasteFromResults(results);
    if (collapsedPaste != null) {
      _traceInputBatch(
        parser: 'key',
        flush: flush,
        messages: <Msg>[collapsedPaste],
        dropped: results.length - 1,
      );
      if (TuiTrace.enabled) {
        _trace(
          'collapsed key parse into ${_traceMsgSummary(collapsedPaste)}',
          tag: TraceTag.input,
        );
      }
      _dispatchParsedInputBatch(<Msg>[collapsedPaste]);
      return;
    }
    if (TuiTrace.enabled && results.isNotEmpty) {
      final summaries = <String>[];
      for (final result in results) {
        if (result is KeyResult) {
          summaries.add('KeyMsg(${result.key})');
        } else if (result is MsgResult) {
          summaries.add(_traceMsgSummary(result.msg));
        }
      }
      if (summaries.isNotEmpty) {
        _trace(
          '${flush ? 'parsed key flush' : 'parsed key'}: '
          '${summaries.join(', ')}',
          tag: TraceTag.input,
        );
      }
    }

    final parsedMessages = <Msg>[];
    for (final result in results) {
      switch (result) {
        case KeyResult(:final key):
          parsedMessages.add(KeyMsg(key));
        case MsgResult(:final msg):
          parsedMessages.add(msg);
      }
    }
    _traceInputBatch(
      parser: 'key',
      flush: flush,
      messages: parsedMessages,
      dropped: 0,
    );

    _dispatchParsedInputBatch(parsedMessages);
  }

  void _dispatchParsedInputBatch(List<Msg> messages) {
    if (messages.isEmpty) return;
    var queuedAny = false;
    for (final msg in messages) {
      queuedAny = _dispatchParsedInputMsg(msg, drain: false) || queuedAny;
    }
    if (queuedAny) {
      _drainMessageQueue();
    }
  }

  bool _dispatchParsedInputMsg(Msg msg, {bool drain = true}) {
    if (msg case WindowSizeMsg(:final width, :final height)) {
      return _sendWindowSizeIfChanged(width, height, drain: drain);
    }
    if (drain) {
      send(msg);
      return true;
    }
    return _enqueueMessage(msg);
  }

  List<Msg> _coalesceInputMsgs(List<Msg> msgs) {
    if (msgs.isEmpty) return msgs;
    final hasKey = msgs.any((m) => m is KeyMsg);
    if (hasKey) {
      return msgs.where((m) => m is! MouseMsg).toList(growable: false);
    }

    final lastByAction = <MouseAction, (int index, MouseMsg msg)>{};
    for (var i = 0; i < msgs.length; i++) {
      final msg = msgs[i];
      if (msg is! MouseMsg) continue;
      lastByAction[msg.action] = (i, msg);
    }

    if (lastByAction.isEmpty) return msgs;

    final keep = <int>{};
    for (final entry in lastByAction.values) {
      keep.add(entry.$1);
    }

    final result = <Msg>[];
    for (var i = 0; i < msgs.length; i++) {
      final msg = msgs[i];
      if (msg is MouseMsg) {
        if (keep.contains(i)) result.add(msg);
      } else {
        result.add(msg);
      }
    }

    return result;
  }

  static const int _pasteCollapseMinMsgs = 64;
  static const int _pasteCollapseMinRunes = 96;

  List<int>? _pasteTextRunesFromKey(Key key) {
    if (key.hasModifier || key.isRelease) return null;
    if (key.type == KeyType.runes) return key.runes;
    if (key.isEnterLike) return const <int>[0x0A];
    if (key.isTab) return const <int>[0x09];
    if (key.isSpaceLike) return const <int>[0x20];
    return null;
  }

  List<Msg> _collapseLikelyRunePaste(List<Msg> msgs) {
    if (msgs.length < _pasteCollapseMinMsgs) return msgs;

    final runes = <int>[];
    for (final msg in msgs) {
      if (msg case KeyMsg(:final key)) {
        final textRunes = _pasteTextRunesFromKey(key);
        if (textRunes == null) {
          if (TuiTrace.enabled) {
            _trace(
              'paste-collapse skipped(uv) non-text-key/modifier '
              'msgs=${msgs.length}',
            );
          }
          return msgs;
        }
        runes.addAll(textRunes);
      } else {
        if (TuiTrace.enabled) {
          _trace('paste-collapse skipped(uv) non-key msgs=${msgs.length}');
        }
        return msgs;
      }
    }

    if (runes.length < _pasteCollapseMinRunes) {
      if (TuiTrace.enabled) {
        _trace(
          'paste-collapse skipped(uv) runes=${runes.length} '
          'threshold=$_pasteCollapseMinRunes msgs=${msgs.length}',
        );
      }
      return msgs;
    }
    final collapsed = PasteTextMsg(String.fromCharCodes(runes));
    if (TuiTrace.enabled) {
      _trace(
        'collapsed ${msgs.length} key msgs into ${collapsed.content.length} chars',
      );
    }
    return <Msg>[collapsed];
  }

  PasteTextMsg? _collapseLikelyRunePasteFromResults(List<Object> results) {
    if (results.length < _pasteCollapseMinMsgs) return null;

    final runes = <int>[];
    for (final result in results) {
      if (result case KeyResult(:final key)) {
        final textRunes = _pasteTextRunesFromKey(key);
        if (textRunes == null) {
          if (TuiTrace.enabled) {
            _trace(
              'paste-collapse skipped(key) non-text-key/modifier '
              'results=${results.length}',
            );
          }
          return null;
        }
        runes.addAll(textRunes);
      } else {
        if (TuiTrace.enabled) {
          _trace(
            'paste-collapse skipped(key) non-key results=${results.length}',
          );
        }
        return null;
      }
    }

    if (runes.length < _pasteCollapseMinRunes) {
      if (TuiTrace.enabled) {
        _trace(
          'paste-collapse skipped(key) runes=${runes.length} '
          'threshold=$_pasteCollapseMinRunes results=${results.length}',
        );
      }
      return null;
    }
    if (TuiTrace.enabled) {
      _trace(
        'collapsed key results=${results.length} into chars=${runes.length}',
      );
    }
    return PasteTextMsg(String.fromCharCodes(runes));
  }

  Future<void> _runPreRenderStartupProbesIfNeeded() async {
    if (_config.disableRenderer) return;
    if (!_config.useUltravioletRenderer) return;
    if (!_config.useUltravioletInputDecoder) return;
    final term = _terminal;
    if (term == null) return;
    if (!_shouldRunStartupProbes(term)) return;

    final ctx = StartupProbeContext(terminal: term);
    _startupProbeContext = ctx;

    final runner = StartupProbeRunner([BackgroundColorProbe()]);
    _startupProbes = runner;
    await runner.runAll(ctx);
  }

  Future<void> _runPostRenderStartupProbesIfNeeded() async {
    if (_config.disableRenderer) return;
    if (!_config.useUltravioletRenderer) return;
    if (!_config.useUltravioletInputDecoder) return;
    if (_config.screenMode != ScreenMode.fullScreen &&
        _config.startupProbes != true) {
      return;
    }
    final term = _terminal;
    if (term == null) return;
    if (!_shouldRunStartupProbes(term)) return;

    final programStatusProbe = ProgramStatusProbe();
    final probes = <StartupProbe>[programStatusProbe, UvCapabilityProbe()];

    // Avoid messing with normal terminal output in inline mode. Users can
    // always override via UV_EMOJI_WIDTH/EMOJI_WIDTH if needed.
    if (_config.screenMode == ScreenMode.fullScreen) {
      final override =
          platform.environment['UV_EMOJI_WIDTH'] ??
          platform.environment['EMOJI_WIDTH'];
      final shapingOverride = platform.environment['UV_EMOJI_CLUSTER_SHAPING'];
      var probeShaping = true;
      if (shapingOverride != null) {
        final v = shapingOverride.trim().toLowerCase();
        if (v == '0' || v == 'false' || v == 'no') {
          uni_width.setEmojiClusterShaping(false);
          probeShaping = false;
        } else if (v == '1' || v == 'true' || v == 'yes') {
          uni_width.setEmojiClusterShaping(true);
          probeShaping = false;
        }
      } else if (platform.environment.containsKey('VTE_VERSION')) {
        // VTE (GNOME Terminal and relatives) does not shape emoji
        // clusters; codepoints advance independently.
        uni_width.setEmojiClusterShaping(false);
        probeShaping = false;
      }
      if (override != null) {
        final v = int.tryParse(override.trim());
        if (v != null) uni_width.setEmojiPresentationWidth(v);
      } else {
        probes.add(EmojiWidthProbe(probeShaping: probeShaping));
      }
    }

    final ctx = StartupProbeContext(terminal: term);
    _startupProbeContext = ctx;

    // Run non-visual capability probing after the first frame so it cannot
    // delay paint. Emoji-width probing remains opt-in to fullscreen mode.
    final runner = StartupProbeRunner(probes);
    _startupProbes = runner;
    await runner.runAll(ctx);
    if (programStatusProbe.support case final support?) {
      _programStatusSupport = support;
    } else if (programStatusProbe.wasUnsupported) {
      _programStatusSupport = null;
    }
  }

  bool _shouldRunStartupProbes(TuiTerminal term) {
    // `.noInput()` suppresses every query that needs a reply, since no input
    // subscription exists to receive it.
    if (_config.inputDisabled) return false;
    if (!term.supportsAnsi || !term.isTerminal) return false;
    final explicit = _config.startupProbes;
    // A callback-backed display sink cannot answer terminal queries. Avoid
    // sending startup probes into the capture stream unless the caller has
    // explicitly opted into that behavior.
    if (_config.output != null && explicit != true) return false;
    if (explicit != null) return explicit;
    return platform.canProbeTerminal(term);
  }

  /// Sends a message to the program.
  ///
  /// Interceptors observe and may transform or drop the message before it is
  /// queued; filters run later in declaration order before [Model.update].
  ///
  /// The message will be processed through [Model.update] and
  /// the view will be re-rendered.
  ///
  /// This can be called from outside the program to inject messages.
  /// Messages are queued and processed sequentially to prevent race
  /// conditions and ensure consistent state updates.
  bool _enqueueMessage(Msg msg) {
    if (!_running) return false;
    final now = _now();

    if ((_startupProbes?.hasActiveProbe ?? false) &&
        isCriticalStartupProbeMsg(msg)) {
      _startupProbes?.abort();
    }

    for (final interceptor in _config.interceptors) {
      final intercepted = interceptor.onSend(msg);
      if (intercepted == null) {
        if (TuiTrace.enabled) {
          _trace(
            'interceptor dropped ${msg.runtimeType}',
            tag: TraceTag.dispatch,
          );
        }
        return false;
      }
      msg = intercepted;
    }

    if (_macroRecording && !_isReplayActive && _isMacroRecordable(msg)) {
      final delay = _lastMacroEventAt == null
          ? Duration.zero
          : now.difference(_lastMacroEventAt!);
      _lastMacroEventAt = now;
      _macroSteps.add(ProgramReplayStep(after: delay, msg: msg));
    }

    if (_isInteractiveInputMsg(msg)) {
      _lastInteractiveInputAt = now;
    } else if (_shouldDropForRecentInteractiveInput(msg, now)) {
      if (TuiTrace.captureDispatchEnabled) {
        _trace(
          'recent-input drop ${msg.runtimeType} '
          'age_us=${now.difference(_lastInteractiveInputAt!).inMicroseconds}',
          tag: TraceTag.queue,
        );
      }
      return false;
    }

    // Coalesce: when a key arrives, drop all pending mouse messages and any
    // low-priority updates that opt into yielding to fresher input. When a
    // motion/wheel arrives, drop prior events of the same action. Keep only
    // the newest frame tick in the queue.
    // Use _coalesceQueue to avoid O(n) removeWhere on each send.
    if (msg is KeyMsg) {
      final dropped = _coalesceQueue(
        (m) => m is! MouseMsg && !m.dropWhenInputQueued,
      );
      if (TuiTrace.captureDispatchEnabled && dropped > 0) {
        _trace('queue coalesce key dropped=$dropped', tag: TraceTag.queue);
      }
    } else if (msg is FrameTickMsg) {
      final dropped = _coalesceQueue((m) => m is! FrameTickMsg);
      if (TuiTrace.captureDispatchEnabled && dropped > 0) {
        _trace(
          'queue coalesce frameTick dropped=$dropped',
          tag: TraceTag.queue,
        );
      }
    } else if (msg is MouseMsg &&
        msg.action == MouseAction.motion &&
        msg.button == MouseButton.none) {
      final dropped = _coalesceQueue(
        (m) => m is! MouseMsg || m.action != MouseAction.motion,
      );
      if (TuiTrace.captureDispatchEnabled && dropped > 0) {
        _trace(
          'queue coalesce mouse-motion dropped=$dropped',
          tag: TraceTag.queue,
        );
      }
    } else if (msg is MouseMsg && msg.action == MouseAction.wheel) {
      final dropped = _coalesceQueue(
        (m) => m is! MouseMsg || m.action != MouseAction.wheel,
      );
      if (TuiTrace.captureDispatchEnabled && dropped > 0) {
        _trace(
          'queue coalesce mouse-wheel dropped=$dropped',
          tag: TraceTag.queue,
        );
      }
    }
    if (TuiTrace.captureDispatchEnabled && msg is KeyMsg) {
      final now = _now();
      final dtMs = _lastQueuedKeyAt == null
          ? -1
          : now.difference(_lastQueuedKeyAt!).inMicroseconds / 1000.0;
      _lastQueuedKeyAt = now;
      TuiTrace.log(
        'queue before key len=${_messageQueue.length} '
        'msg=${_traceMsgSummary(msg)} '
        'input_dt_ms=${dtMs < 0 ? 'n/a' : dtMs.toStringAsFixed(2)}',
        tag: TraceTag.queue,
      );
    }
    _messageQueue.add(msg);
    if (TuiTrace.captureDispatchEnabled && msg is KeyMsg) {
      TuiTrace.log(
        'queue after key len=${_messageQueue.length}',
        tag: TraceTag.queue,
      );
    }
    return true;
  }

  void send(Msg msg) {
    if (!_enqueueMessage(msg)) return;
    _drainMessageQueue();
  }

  /// Enqueues a runtime-owned agent message on the same FIFO message queue as
  /// terminal input, bypassing user filters/interceptors so protocol control
  /// messages cannot be dropped. Internal agent messages never reach
  /// `model.update`; see [AgentRuntime.handleMessage].
  void _enqueueAgentInternalMessage(Msg msg) {
    if (!_running) return;
    _messageQueue.add(msg);
    _drainMessageQueue();
  }

  /// Starts the optional loopback agent transport after the first frame is
  /// ready. Never prevents TUI startup on failure.
  Future<void> _startAgentTransportIfEnabled() async {
    final agentOptions = _config.agent;
    final runtime = _agentRuntime;
    if (agentOptions == null || !agentOptions.enabled || runtime == null) {
      return;
    }
    if (!agentOptions.transport.enabled) return;
    if (!isAgentTransportSupported) {
      // Browser/stub platforms expose no socket transport; Program stays usable
      // through the in-process runtime.
      return;
    }
    final server = AgentTransportServer(
      runtime: runtime,
      appName: agentOptions.name,
      transport: agentOptions.transport,
    );
    try {
      await server.start();
      _agentTransport = server;
    } catch (error) {
      _agentTransportError = error;
    }
  }

  /// Whether user-input macro recording is active.
  bool get isMacroRecording => _macroRecording;

  /// Whether macro replay is currently in-flight.
  bool get isMacroPlaying => _replaySubscription != null;

  bool get _isReplayActive => _replayDepth > 0;

  void _runWithReplayDepth(void Function() action) {
    _replayDepth++;
    try {
      action();
    } finally {
      _replayDepth -= 1;
      if (_replayDepth < 0) {
        _replayDepth = 0;
      }
    }
  }

  /// Starts recording user-input messages into a macro.
  void startMacroRecording() {
    if (_macroRecording) {
      throw StateError('Macro recording is already active.');
    }
    if (isMacroPlaying) {
      throw StateError(
        'Cannot start macro recording while macro playback is active.',
      );
    }
    _macroRecording = true;
    _macroSteps.clear();
    _lastMacroEventAt = null;
  }

  /// Stops recording and returns the captured macro.
  ProgramMacro stopMacroRecording() {
    if (!_macroRecording) {
      throw StateError('Macro recording is not active.');
    }
    _macroRecording = false;
    _lastMacroEventAt = null;
    return ProgramMacro(
      List<ProgramReplayStep>.from(_macroSteps, growable: false),
    );
  }

  /// Plays back a previously recorded [macro].
  StreamSubscription<Msg> playMacro(ProgramMacro macro, {bool loop = false}) {
    final stream = macro.toReplay(loop: loop).toStream();
    return _startMacroReplay(stream);
  }

  /// Stops the currently running replay/macro playback stream, if any.
  Future<void> stopMacroPlayback() async {
    await _cancelReplayStream();
  }

  StreamSubscription<Msg> _startMacroReplay(Stream<Msg> stream) {
    _startReplayStream(stream, parser: 'macro');
    return _replaySubscription!;
  }

  bool _isMacroRecordable(Msg msg) =>
      msg is KeyMsg ||
      msg is PasteTextMsg ||
      msg is MouseMsg ||
      msg is FocusMsg ||
      msg is UvEventMsg;

  bool _isInteractiveInputMsg(Msg msg) =>
      msg is KeyMsg ||
      msg is PasteTextMsg ||
      msg is MouseMsg ||
      msg is FocusMsg ||
      msg is UvEventMsg;

  bool _shouldDropForRecentInteractiveInput(Msg msg, DateTime now) {
    if (!msg.dropWhenInputQueued) return false;
    final lastInteractiveInputAt = _lastInteractiveInputAt;
    if (lastInteractiveInputAt == null) return false;
    final age = now.difference(lastInteractiveInputAt);
    return age >= Duration.zero && age <= _recentInputBackpressureWindow;
  }

  /// Removes messages from the queue that don't pass [keep].
  ///
  /// Rebuilds the queue in-place, retaining only matching messages.
  /// O(n) but only called when coalescing is needed.
  int _coalesceQueue(bool Function(Msg) keep) {
    if (_messageQueue.isEmpty) return 0;
    var dropped = 0;
    final len = _messageQueue.length;
    for (var i = 0; i < len; i++) {
      final m = _messageQueue.removeFirst();
      if (keep(m)) {
        _messageQueue.add(m);
      } else {
        dropped++;
      }
    }
    return dropped;
  }

  /// Drains the message queue, processing messages sequentially.
  ///
  /// This prevents reentrant message processing - if a message handler
  /// calls [send], the new message is queued and processed after the
  /// current message completes.
  void _drainMessageQueue() {
    // When output capture is active, ensure we drain inside the program
    // zone so that print() calls from model code are intercepted even
    // when the drain was triggered by an external send() call.
    final zone = _programZone;
    if (zone != null && !identical(Zone.current, zone)) {
      zone.run(_drainMessageQueueInner);
    } else {
      _drainMessageQueueInner();
    }
  }

  void _drainMessageQueueInner() {
    if (_processingMessage) return;
    _processingMessage = true;
    try {
      while (_messageQueue.isNotEmpty && _running) {
        final msg = _messageQueue.removeFirst();
        final deferRender =
            msg is KeyMsg &&
            _messageQueue.isNotEmpty &&
            _messageQueue.first is KeyMsg;
        _processMessage(msg, deferRender: deferRender);
      }
    } finally {
      _processingMessage = false;
    }
    // Flush any coalesced render requests that accumulated during the
    // drain loop.  This keeps rendering synchronous from the callers'
    // perspective (e.g. _setup, _schedulePostRestoreRender) while still
    // collapsing redundant per-message renders into one.
    _flushRender();
  }

  /// Processes a message through the model.
  void _processMessage(Msg msg, {bool deferRender = false}) {
    if (_model == null) return;
    final agentRuntime = _agentRuntime;
    if (agentRuntime != null) {
      bool handled;
      try {
        handled = agentRuntime.handleMessage(msg);
      } catch (e, st) {
        if (_capturePanic(e, st)) return;
        rethrow;
      }
      if (handled) return;
    }
    if (msg is ProgramStatusSupportMsg) {
      _programStatusSupport = msg.support;
    }

    final devTools = _programDevTools;
    if (msg is SetDevToolsVisibleMsg || msg is RequestDevToolsStateMsg) {
      if (msg is SetDevToolsVisibleMsg &&
          (devTools?.setVisible(msg.visible) ?? false)) {
        scheduleRender();
      }
      send(
        DevToolsStateMsg(
          isCommandResponse: true,
          available: devTools != null,
          visible: devTools?.visible ?? false,
        ),
      );
      return;
    }
    final wasVisible = devTools?.visible;
    bool consumed;
    try {
      consumed = devTools?.handle(msg) ?? false;
    } catch (e, st) {
      if (_capturePanic(e, st)) return;
      rethrow;
    }
    if (devTools != null && wasVisible != devTools.visible) {
      send(DevToolsStateMsg(available: true, visible: devTools.visible));
    }
    if (consumed) {
      scheduleRender();
      return;
    }

    final interceptors = _config.interceptors;
    final processSw = interceptors.isEmpty && _diagnostics == null
        ? null
        : (Stopwatch()..start());

    if (TuiTrace.captureDispatchEnabled && msg is KeyMsg) {
      final now = _now();
      final dtMs = _lastProcessedKeyAt == null
          ? -1
          : now.difference(_lastProcessedKeyAt!).inMicroseconds / 1000.0;
      _lastProcessedKeyAt = now;
      TuiTrace.log(
        'key process_start queue_len=${_messageQueue.length} '
        'process_dt_ms=${dtMs < 0 ? 'n/a' : dtMs.toStringAsFixed(2)}',
        tag: TraceTag.queue,
      );
    }

    final span = TuiTrace.captureDispatchEnabled
        ? TuiTrace.begin(
            'msg#${++_traceMsgId}',
            tag: TraceTag.dispatch,
            extra: msg.runtimeType.toString(),
          )
        : TraceSpan.noop;

    try {
      if (msg case WindowSizeMsg(:final width, :final height)) {
        TuiTrace.event(
          TraceEventType.windowSize,
          tag: TraceTag.input,
          fields: <String, Object?>{'width': width, 'height': height},
        );
      }

      final probes = _startupProbes;
      final probeCtx = _startupProbeContext;
      if (probes != null && probeCtx != null) {
        if (probes.intercept(msg, probeCtx)) return;
      }

      // Handle View-specific mouse interception
      if (msg is MouseMsg && _lastView?.onMouse != null) {
        final cmd = _lastView!.onMouse!(msg);
        if (cmd != null) {
          _executeCommand(cmd);
        }
      }

      // Apply message filters in declaration order; each transformed message
      // passes to the next filter and any null result drops the message.
      for (final filter in _config.filters) {
        final filteredMsg = filter(_model!, msg);
        if (filteredMsg == null) {
          // Message was filtered out
          return;
        }
        msg = filteredMsg;
      }

      // Handle quit message
      if (msg is QuitMsg) {
        if (_drainingInitMessages) {
          _quitAfterInitialRender = true;
          return;
        }
        _quit();
        return;
      }

      // Handle repaint message
      if (msg is RepaintMsg) {
        _forceRender();
        return;
      }

      // Handle batch message - flatten nested batches to avoid stack overflow
      if (msg is BatchMsg) {
        // Use a queue to process messages iteratively instead of recursively
        final queue = <Msg>[...msg.messages];
        while (queue.isNotEmpty) {
          // A QuitMsg earlier in the batch stops the program; never deliver
          // the remaining messages to update() after quit.
          if (!_running) break;
          final m = queue.removeAt(0);
          if (m is BatchMsg) {
            // Flatten nested batch by adding its messages to the front of the queue
            queue.insertAll(0, m.messages);
          } else {
            _processMessage(m);
          }
        }
        return;
      }

      // Handle sequence message - execute commands one at a time, forwarding
      // each result via send() as it completes before starting the next.
      if (msg is SequenceMsg) {
        _executeSequence(msg);
        return;
      }

      // Handle internal control messages
      if (_handleControlMessage(msg)) {
        return;
      }

      // Auto-handle captured output when model opts in via
      // CapturedOutputModel.  The message is consumed here so it
      // never reaches model.update().
      if (msg is CapturedOutputMsg) {
        if (_model case CapturedOutputModel(:final outputLog)) {
          final updated = (_model! as CapturedOutputModel).withOutputLog(
            outputLog.addMessage(msg),
          );
          if (updated is! M) {
            throw StateError(
              'CapturedOutputModel.withOutputLog() returned '
              '${updated.runtimeType}, expected $M.',
            );
          }
          _model = updated;
          // Update DevTools snapshot.
          for (final interceptor in _config.interceptors) {
            if (interceptor case final ArtisanalDevTools dt) {
              dt.updateModelSnapshot(updated);
            }
          }
          scheduleRender();
          if (processSw != null) {
            processSw.stop();
            for (final interceptor in interceptors) {
              interceptor.onProcessed(msg, processSw.elapsed);
            }
          }
          span.end();
          return;
        }
      }

      // Update model
      final (newModel, cmd) = _model!.update(msg);
      if (newModel is! M) {
        throw StateError(
          'Model.update() returned ${newModel.runtimeType}, expected $M. '
          'Ensure your update() method returns the same model type.',
        );
      }
      _model = newModel;

      // Update DevTools model snapshot for state inspection.
      for (final interceptor in _config.interceptors) {
        if (interceptor case final ArtisanalDevTools dt) {
          dt.updateModelSnapshot(newModel);
        }
      }

      // The model may have toggled optional runtime feeds (frame ticks /
      // render metrics). Keep timers in sync with current model flags.
      _syncModelOptionalTimers();

      // Re-render. Keep bookkeeping classification with the pending request,
      // not on the renderer: this request may be deferred or skipped.
      final startupProbeActive = _startupProbes?.hasActiveProbe ?? false;
      if (deferRender || startupProbeActive || _backendShutdownRequested) {
        if (TuiTrace.captureDispatchEnabled && msg is KeyMsg) {
          TuiTrace.log(
            startupProbeActive
                ? 'render deferred while startup probe active; '
                      'queue_len=${_messageQueue.length}'
                : _backendShutdownRequested
                ? 'render deferred while backend shutdown is pending; '
                      'queue_len=${_messageQueue.length}'
                : 'render deferred for queued key; '
                      'queue_len=${_messageQueue.length}',
            tag: TraceTag.render,
          );
        }
      } else if (msg is RenderMetricsMsg &&
          _model is MetricsRenderQuery &&
          !(_model as MetricsRenderQuery).needsRenderAfterMetrics &&
          !(_programDevTools?.visible ?? false)) {
        // Metrics holders/diagnostics are updated, but nothing visible
        // consumes them: skip the repaint. Manual overlays and the
        // devtools overlay report dirty/visible above and still render.
      } else {
        _scheduleRender(
          metricsOnly: msg is RenderMetricsMsg,
          coalesceable: _renderMayCoalesce(msg),
        );
      }

      // Execute command
      if (cmd != null) {
        final cmdSpan = TuiTrace.begin(
          'cmd',
          tag: TraceTag.cmd,
          extra: cmd.runtimeType.toString(),
        );
        _executeCommand(cmd);
        cmdSpan.end();
      }
    } catch (e, st) {
      // update()/view()/filter faults must not escape the message loop
      // leaving the terminal unrestored: capture as a panic under the
      // catchPanics policy, otherwise rethrow to the send() caller.
      if (!_capturePanic(e, st)) rethrow;
    } finally {
      span.end();
      if (processSw != null) {
        processSw.stop();
        _diagnostics?.recordMessage(msg, processSw.elapsed);
        _programDevTools?.diagnosticsChanged();
        for (final interceptor in interceptors) {
          try {
            interceptor.onProcessed(msg, processSw.elapsed);
          } catch (e, st) {
            if (!_capturePanic(e, st)) rethrow;
          }
        }
      }
    }
  }

  /// Handles internal control messages.
  /// Returns true if the message was handled internally.
  bool _handleControlMessage(Msg msg) {
    switch (msg) {
      case SetWindowTitleMsg(:final title):
        _applyWindowTitle(title);
        return true;

      case ClearScreenMsg():
        if (_terminalReleased) return true;
        _terminal?.clearScreen();
        scheduleRender();
        return true;

      case EnterAltScreenMsg():
        if (_config.altScreen) {
          _terminal?.enterAltScreen();
        } else {
          _commandAltScreenEnabled = true;
          _applyDynamicAltScreen();
        }
        return true;

      case ExitAltScreenMsg():
        if (_config.altScreen) {
          _terminal?.exitAltScreen();
        } else {
          _commandAltScreenEnabled = false;
          _applyDynamicAltScreen();
        }
        return true;

      case ShowCursorMsg():
        if (_terminalReleased) return true;
        _setDesiredCursorVisibilityOverride(true);
        return true;

      case HideCursorMsg():
        if (_terminalReleased) return true;
        _setDesiredCursorVisibilityOverride(false);
        return true;

      case EnableMouseCellMotionMsg():
        _setDesiredMouseMode(MouseMode.cellMotion);
        return true;

      case EnableMouseAllMotionMsg():
        _setDesiredMouseMode(MouseMode.allMotion);
        return true;

      case DisableMouseMsg():
        _setDesiredMouseMode(MouseMode.none);
        return true;

      case EnableBracketedPasteMsg():
        _setDesiredBracketedPaste(true);
        return true;

      case DisableBracketedPasteMsg():
        _setDesiredBracketedPaste(false);
        return true;

      case EnableReportFocusMsg():
        _setDesiredFocusReporting(true);
        return true;

      case DisableReportFocusMsg():
        _setDesiredFocusReporting(false);
        return true;

      case RequestWindowSizeMsg():
        final size = _terminal?.size ?? (width: 80, height: 24);
        _lastWindowSizeWidth = size.width;
        _lastWindowSizeHeight = size.height;
        TuiTrace.event(
          TraceEventType.windowSize,
          tag: TraceTag.input,
          fields: <String, Object?>{'width': size.width, 'height': size.height},
        );
        _processMessage(WindowSizeMsg(size.width, size.height));
        return true;

      case PrintLineMsg(:final text):
        if (_terminalReleased) return true;
        // Print above the program.
        //
        // With the UV renderer this is implemented as a renderer-owned "print
        // line buffer" and is safe in both inline and fullscreen modes.
        //
        // For non-UV renderers we only support inline mode: fullscreen mode
        // has no stable "scrollback" concept to print into without changing
        // the view contract.
        final r = _renderer;
        if (r is UltravioletTuiRenderer) {
          r.printLine(text);
          final view = _model?.view() ?? '';
          final content = view is View ? view.content : view.toString();
          r.renderImmediate(content);
        } else if (!_config.altScreen) {
          _renderer?.clear();
          _terminal?.writeln(text);
          scheduleRender();
        }
        return true;

      case WriteRawMsg(:final data):
        if (_terminalReleased) return true;
        final terminal = _terminal;
        if (terminal == null) return true;
        if ((!terminal.isTerminal || !terminal.supportsAnsi) &&
            _isTerminalReportRequest(data)) {
          return true;
        }
        terminal.write(data);
        unawaited(terminal.flush());
        return true;

      case SuspendMsg():
        _suspend();
        return true;

      case ExecProcessMsg(
        :final executable,
        :final arguments,
        :final onComplete,
        :final workingDirectory,
        :final environment,
        :final releaseTerminal,
      ):
        _executeExternalProcess(
          executable,
          arguments,
          onComplete,
          workingDirectory: workingDirectory,
          environment: environment,
          releaseTerminal: releaseTerminal,
        );
        return true;

      case RepaintRequestMsg(:final force):
        if (_terminalReleased) return true;
        if (force) {
          _forceRender();
        } else {
          scheduleRender();
        }
        return true;

      default:
        return false;
    }
  }

  /// Executes an external process asynchronously.
  ///
  /// Unless [releaseTerminal] is false, releases the terminal before starting
  /// and restores it afterward. Background helpers leave the runtime active.
  /// The [onComplete] callback receives the process result.
  Future<void> _executeExternalProcess(
    String executable,
    List<String> arguments,
    Msg Function(ExecResult result) onComplete, {
    String? workingDirectory,
    Map<String, String>? environment,
    bool releaseTerminal = true,
  }) async {
    final releaseGeneration = releaseTerminal
        ? ++_terminalReleaseGeneration
        : _terminalReleaseGeneration;
    if (releaseTerminal) await _releaseTerminal();

    ExecResult result;
    try {
      if (releaseTerminal) {
        // Interactive child (editor, pager): inherit the real stdio so it
        // can read stdin and write to the terminal. Output is not
        // captured, so the result carries empty stdout/stderr.
        final exitCode = await platform.runProcessInherited(
          executable,
          arguments,
          workingDirectory: workingDirectory,
          environment: environment,
        );
        result = ExecResult(exitCode: exitCode, stdout: '', stderr: '');
      } else {
        final r = await platform.runProcess(
          executable,
          arguments,
          workingDirectory: workingDirectory,
          environment: environment,
        );
        if (r != null) {
          result = ExecResult(
            exitCode: r.exitCode,
            stdout: r.stdout,
            stderr: r.stderr,
          );
        } else {
          result = const ExecResult(exitCode: -1, stdout: '', stderr: '');
        }
      }
    } catch (_) {
      result = const ExecResult(exitCode: -1, stdout: '', stderr: '');
    }

    if (!releaseTerminal) {
      if (_running) send(onComplete(result));
      return;
    }
    if (!_canRestoreReleasedTerminal(releaseGeneration)) return;
    _restoreTerminal();
    final restoreSizeChanged = _dispatchRestoreSizeIfChanged();
    var restoredInitialFrame = false;
    if (!_initialRenderComplete) {
      if (!restoreSizeChanged) {
        _renderAfterTerminalRestore(skipSizeDispatch: true);
      }
      if (_renderGeneration != 0) {
        _initialRenderComplete = true;
        restoredInitialFrame = true;
        _drainDeferredUntilAfterInitialRender();
      }
    }

    if (!_initialRenderComplete) {
      _deferredUntilAfterInitialRender.add(onComplete(result));
    } else {
      final msg = onComplete(result);
      if (msg is QuitMsg) {
        if (!restoreSizeChanged && !restoredInitialFrame) {
          _renderAfterTerminalRestore(skipSizeDispatch: true);
        }
        send(msg);
      } else {
        final renderGenerationBeforeCompletion = _renderGeneration;
        send(msg);
        if (!restoreSizeChanged &&
            _running &&
            _renderGeneration == renderGenerationBeforeCompletion) {
          _renderAfterTerminalRestore(skipSizeDispatch: true);
        }
      }
    }
  }

  bool _canRestoreReleasedTerminal(int releaseGeneration) =>
      _running && _terminalReleaseGeneration == releaseGeneration;

  /// Releases the terminal for external process execution.
  Future<void> _releaseTerminal() async {
    _terminalReleased = true;
    _releasedWindowTitle = null;
    final rendererHandledCursor = _rendererHandlesCursorLifecycle();

    // Stop input listening temporarily.
    _inputTimeoutTimer?.cancel();
    _inputTimeoutTimer = null;
    _stopMetricsTimer();
    _stopFrameTickTimer();
    _stopResizeCoalesceTimer();
    _keyParser.clear();
    _uvInputParser.clear();

    try {
      await _inputSubscription?.cancel();
    } catch (_) {
      // Input subscription may already be closed during shutdown.
    }
    _inputSubscription = null;

    // Dispose renderer (restores cursor, exits alt screen if needed)
    if (_ownsRenderer) _renderer?.dispose();

    _resetProgressBarIfOverridden();
    _resetTerminalColorOverrides();
    _resetCursorStyleOverride();
    _appliedWindowTitle = null;

    _disableAppliedTerminalModes();
    _appliedCursorVisibilityOverride = null;

    // Restore terminal to normal mode
    _terminal?.disableRawMode();
    if (!rendererHandledCursor) {
      _terminal?.showCursor();
    }
  }

  /// Restores the terminal after external process execution.
  void _restoreTerminal() {
    _terminalReleased = false;

    // Re-enable raw mode
    _terminal?.enableRawMode();

    final effectiveMode = _config.screenMode;
    final rendererOptions = TuiRendererOptions(
      fps: _config.fps,
      altScreen:
          effectiveMode == ScreenMode.fullScreen && !_config.disableRenderer,
      hideCursor: _config.hideCursor && !_config.disableRenderer,
      ansiCompress: _config.ansiCompress,
      screenMode: effectiveMode,
      inlineHeight: _config.inlineHeight,
      uiAnchor: _config.uiAnchor,
      fixedViewport: _config.fixedViewport,
    );
    _setupRenderer(rendererOptions);
    _appliedCursorVisibilityOverride = null;
    _applyWindowTitle(_restoreWindowTitle());
    _releasedWindowTitle = null;

    _restoreDesiredTerminalModes();
    _applyDesiredCursorVisibilityOverride();
    _applyDynamicAltScreen();

    // Restart input listening.
    if (_inputSubscription == null) {
      _startInputListener();
    }

    _syncModelOptionalTimers();
  }

  void _schedulePostRestoreRender({bool skipSizeDispatch = false}) {
    unawaited(
      Future<void>.delayed(Duration.zero, () {
        if (!_running) return;
        if (_processingMessage) {
          _schedulePostRestoreRender(skipSizeDispatch: skipSizeDispatch);
          return;
        }
        final renderGenerationBeforeDrain = _renderGeneration;
        _drainMessageQueue();
        if (_backendShutdownRequested) return;
        if (_renderGeneration != renderGenerationBeforeDrain) return;
        _renderAfterTerminalRestore(skipSizeDispatch: skipSizeDispatch);
      }),
    );
  }

  void _drainDeferredUntilAfterInitialRender() {
    if (_deferredUntilAfterInitialRender.isEmpty) return;
    final pending = List<Msg>.from(_deferredUntilAfterInitialRender);
    _deferredUntilAfterInitialRender.clear();
    for (final msg in pending) {
      _enqueueMessage(msg);
    }
    _drainMessageQueue();
  }

  bool _dispatchRestoreSizeIfChanged() {
    if (!_running || _backendShutdownRequested) return false;

    final size = _terminal?.size;
    if (size != null &&
        (_lastWindowSizeWidth != size.width ||
            _lastWindowSizeHeight != size.height)) {
      _sendWindowSizeIfChanged(size.width, size.height);
      return true;
    }

    return false;
  }

  void _renderAfterTerminalRestore({bool skipSizeDispatch = false}) {
    if (!_running || _backendShutdownRequested) return;

    // Force metadata reapplication even when the model returns the same cached
    // view object after restoring the terminal.
    _lastRenderedView = null;

    if (!skipSizeDispatch && _dispatchRestoreSizeIfChanged()) {
      return;
    }

    _render();
  }

  void _applyMouseMode() {
    _setDesiredMouseMode(_config.mouseMode);
  }

  void _setDesiredMouseMode(MouseMode mode) {
    _desiredMouseMode = mode;
    _applyDesiredMouseMode();
  }

  void _applyDesiredMouseMode() {
    final terminal = _terminal;
    if (terminal == null) return;
    if (_terminalReleased) return;
    if (_appliedMouseMode == _desiredMouseMode) return;
    if (_appliedMouseMode != MouseMode.none) {
      terminal.disableMouse();
      _appliedMouseMode = MouseMode.none;
    }
    switch (_desiredMouseMode) {
      case MouseMode.none:
        return;
      case MouseMode.cellMotion:
        terminal.enableMouseCellMotion();
        break;
      case MouseMode.allMotion:
        terminal.enableMouseAllMotion();
        break;
    }
    _appliedMouseMode = _desiredMouseMode;
  }

  void _setDesiredBracketedPaste(bool enabled) {
    _desiredBracketedPaste = enabled;
    _applyDesiredBracketedPaste();
  }

  void _applyDesiredBracketedPaste() {
    final terminal = _terminal;
    if (terminal == null) return;
    if (_terminalReleased) return;
    if (_appliedBracketedPaste == _desiredBracketedPaste) return;
    if (_desiredBracketedPaste) {
      terminal.enableBracketedPaste();
    } else {
      terminal.disableBracketedPaste();
    }
    _appliedBracketedPaste = _desiredBracketedPaste;
  }

  void _setDesiredFocusReporting(bool enabled) {
    _desiredFocusReporting = enabled;
    _applyDesiredFocusReporting();
  }

  void _applyDesiredFocusReporting() {
    final terminal = _terminal;
    if (terminal == null) return;
    if (_terminalReleased) return;
    if (_appliedFocusReporting == _desiredFocusReporting) return;
    if (_desiredFocusReporting) {
      terminal.enableFocusReporting();
    } else {
      terminal.disableFocusReporting();
    }
    _appliedFocusReporting = _desiredFocusReporting;
  }

  void _setDesiredKeyboardEnhancementFlags(int flags) {
    _desiredKeyboardEnhancementFlags = flags;
    _applyDesiredKeyboardEnhancements();
  }

  void _applyDesiredKeyboardEnhancements() {
    final terminal = _terminal;
    if (terminal == null) return;
    if (_terminalReleased) return;
    if (_appliedKeyboardEnhancementFlags == _desiredKeyboardEnhancementFlags) {
      return;
    }
    if (_appliedKeyboardEnhancementFlags != 0) {
      terminal.write(Ansi.resetKittyKeyboard);
      _appliedKeyboardEnhancementFlags = 0;
    }
    if (_desiredKeyboardEnhancementFlags != 0) {
      terminal.write(
        Ansi.kittyKeyboard(_desiredKeyboardEnhancementFlags, mode: 1),
      );
      terminal.write(Ansi.requestKittyKeyboard);
      _appliedKeyboardEnhancementFlags = _desiredKeyboardEnhancementFlags;
    }
  }

  void _restoreDesiredTerminalModes() {
    _applyDesiredFocusReporting();
    _applyDesiredBracketedPaste();
    _applyDesiredMouseMode();
    _applyDesiredKeyboardEnhancements();
  }

  String? _restoreWindowTitle() =>
      _releasedWindowTitle ?? _lastView?.windowTitle ?? _config.startupTitle;

  void _applyWindowTitle(String? title) {
    if (title == null) return;
    if (_terminalReleased) {
      _releasedWindowTitle = title;
      return;
    }
    if (_appliedWindowTitle == title) return;
    _terminal?.setTitle(title);
    _appliedWindowTitle = title;
  }

  void _resetProgressBarIfOverridden() {
    if (_progressBarOverridden) {
      _terminal?.setProgressBar(TerminalProgressBarState.none.index, 0);
      _progressBarOverridden = false;
    }
  }

  void _resetTerminalColorOverrides() {
    if (_bgColorOverridden) {
      _terminal?.write(Ansi.resetBackgroundColor);
      _bgColorOverridden = false;
    }
    if (_fgColorOverridden) {
      _terminal?.write(Ansi.resetForegroundColor);
      _fgColorOverridden = false;
    }
    _resetCursorColorOverride();
  }

  void _resetCursorColorOverride() {
    if (_cursorColorOverridden) {
      _terminal?.write(Ansi.resetCursorColor);
      _cursorColorOverridden = false;
    }
  }

  void _resetCursorStyleOverride() {
    if (_cursorStyleOverridden) {
      _terminal?.write(Ansi.cursorStyle(CursorShape.block.encode(blink: true)));
      _cursorStyleOverridden = false;
    }
  }

  bool _rendererHandlesCursorLifecycle() {
    if (_config.disableRenderer || !_config.hideCursor) return false;
    final renderer = _renderer;
    return renderer is FullScreenTuiRenderer ||
        renderer is UltravioletTuiRenderer;
  }

  void _setDesiredCursorVisibilityOverride(bool? visible) {
    _desiredCursorVisibilityOverride = visible;
    _applyDesiredCursorVisibilityOverride();
  }

  void _applyDesiredCursorVisibilityOverride() {
    final terminal = _terminal;
    if (terminal == null) return;
    if (_terminalReleased) return;
    final target = _desiredCursorVisibilityOverride;
    if (target == null) {
      _appliedCursorVisibilityOverride = null;
      return;
    }
    if (_appliedCursorVisibilityOverride == target) return;
    if (target) {
      terminal.showCursor();
    } else {
      terminal.hideCursor();
    }
    _appliedCursorVisibilityOverride = target;
  }

  void _applyDynamicAltScreen() {
    if (_config.altScreen) return;
    if (_terminalReleased) return;
    final target = _viewAltScreenOverride ?? _commandAltScreenEnabled;
    if (_appliedDynamicAltScreen == target) return;
    if (target) {
      _terminal?.enterAltScreen();
    } else {
      _terminal?.exitAltScreen();
    }
    _appliedDynamicAltScreen = target;
  }

  void _resetViewScopedTerminalMetadata() {
    _applyWindowTitle(_config.startupTitle);
    _viewAltScreenOverride = null;
    _applyDynamicAltScreen();
    _setDesiredFocusReporting(false);
    _setDesiredBracketedPaste(_config.bracketedPaste);
    _applyMouseMode();
    _setDesiredKeyboardEnhancementFlags(0);
    _resetProgressBarIfOverridden();
    _resetTerminalColorOverrides();
    _resetCursorStyleOverride();
  }

  void _disableAppliedTerminalModes() {
    final terminal = _terminal;
    if (terminal == null) return;
    if (_appliedDynamicAltScreen) {
      terminal.exitAltScreen();
      _appliedDynamicAltScreen = false;
    }
    if (_appliedFocusReporting) {
      terminal.disableFocusReporting();
      _appliedFocusReporting = false;
    }
    if (_appliedBracketedPaste) {
      terminal.disableBracketedPaste();
      _appliedBracketedPaste = false;
    }
    if (_appliedMouseMode != MouseMode.none) {
      terminal.disableMouse();
      _appliedMouseMode = MouseMode.none;
    }
    if (_appliedKeyboardEnhancementFlags != 0) {
      terminal.write(Ansi.resetKittyKeyboard);
      _appliedKeyboardEnhancementFlags = 0;
    }
  }

  /// Suspends the program temporarily.
  void _suspend() {
    final restoringDuringInitialization = _initializing;
    final restoreDynamicAltScreen = _appliedDynamicAltScreen;
    _terminalReleased = true;
    _releasedWindowTitle = null;
    final rendererHandledCursor = _rendererHandlesCursorLifecycle();

    // Save terminal state
    if (_ownsRenderer) _renderer?.dispose();

    // Stop input listening and timers temporarily.
    _inputTimeoutTimer?.cancel();
    _inputTimeoutTimer = null;
    _stopMetricsTimer();
    _stopFrameTickTimer();
    _stopResizeCoalesceTimer();
    _keyParser.clear();
    _uvInputParser.clear();
    unawaited(_inputSubscription?.cancel());
    _inputSubscription = null;

    // Restore terminal
    _disableAppliedTerminalModes();
    _terminal?.disableRawMode();
    _appliedCursorVisibilityOverride = null;
    if (!rendererHandledCursor) {
      _terminal?.showCursor();
    }

    _resetProgressBarIfOverridden();
    _resetTerminalColorOverrides();
    _resetCursorStyleOverride();
    _appliedWindowTitle = null;

    // Send SIGTSTP to suspend (Unix only) unless the caller explicitly wants
    // the release/restore lifecycle without suspending the parent process.
    if (_config.sendSuspendSignal) {
      platform.killProcess(platform.processId);
    }

    // When resumed, restore terminal state
    _terminalReleased = false;
    _terminal?.enableRawMode();
    if (!_config.altScreen && restoreDynamicAltScreen) {
      _terminal?.enterAltScreen();
      _appliedDynamicAltScreen = true;
    }

    final effectiveMode = _config.screenMode;
    final rendererOptions = TuiRendererOptions(
      fps: _config.fps,
      altScreen:
          effectiveMode == ScreenMode.fullScreen && !_config.disableRenderer,
      hideCursor: _config.hideCursor && !_config.disableRenderer,
      ansiCompress: _config.ansiCompress,
      screenMode: effectiveMode,
      inlineHeight: _config.inlineHeight,
      uiAnchor: _config.uiAnchor,
      fixedViewport: _config.fixedViewport,
    );
    _setupRenderer(rendererOptions);
    _appliedCursorVisibilityOverride = null;
    _applyWindowTitle(_restoreWindowTitle());
    _releasedWindowTitle = null;

    _restoreDesiredTerminalModes();
    _applyDesiredCursorVisibilityOverride();
    _applyDynamicAltScreen();

    // Restart input.
    _startInputListener();

    // Restart optional runtime timers.
    _syncModelOptionalTimers();

    // Force resume to repaint even when the model returns the same cached view.
    _lastRenderedView = null;

    // Send resume message
    _processMessage(const ResumeMsg(), deferRender: true);
    if (!restoringDuringInitialization && !_backendShutdownRequested) {
      _schedulePostRestoreRender();
    }
  }

  /// Renders the current view.
  void _render({bool metricsOnly = false}) {
    try {
      _renderBody(metricsOnly: metricsOnly);
    } catch (e, st) {
      // view() runs on microtasks/timers outside _runWithPanicRecovery's
      // try; apply the catchPanics policy here so a view fault restores
      // the terminal instead of escaping uncaught.
      if (!_capturePanic(e, st)) rethrow;
    }
  }

  void _renderBody({bool metricsOnly = false}) {
    if (_model == null || _renderer == null) return;
    if (_terminalReleased) return;
    // Skip rendering during initialization phase to avoid visual flash
    if (_initializing) return;

    final termSize = _terminal?.size;
    if (termSize != null &&
        (_lastWindowSizeWidth != termSize.width ||
            _lastWindowSizeHeight != termSize.height)) {
      // Keep the model's layout constraints and the renderer's viewport on the
      // same terminal-size snapshot. During an interactive shrink SIGWINCH can
      // advance again before a coalesced WindowSizeMsg reaches the model. If we
      // build now, a line composed for the old width can wrap in the new grid
      // and insert apparently blank rows.
      _lastRenderedView = null;
      _sendWindowSizeIfChanged(termSize.width, termSize.height);
      return;
    }
    final sizeChangedSinceLastRender =
        termSize != null &&
        (termSize.width != _lastRenderWidth ||
            termSize.height != _lastRenderHeight);

    final renderId = TuiTrace.enabled ? ++_traceRenderId : null;
    final Stopwatch? viewSw = renderId == null ? null : Stopwatch();
    viewSw?.start();
    final view = _model!.view();
    final sizeAfterView = _terminal?.size;
    if (termSize != null &&
        sizeAfterView != null &&
        (sizeAfterView.width != termSize.width ||
            sizeAfterView.height != termSize.height)) {
      TuiTrace.event(
        'render.size_changed_during_view',
        tag: TraceTag.render,
        fields: <String, Object?>{
          'frameWidth': termSize.width,
          'frameHeight': termSize.height,
          'terminalWidth': sizeAfterView.width,
          'terminalHeight': sizeAfterView.height,
        },
      );
      // Discard this stale-width view before it reaches UV. Updating the model
      // with the latest dimensions schedules a replacement frame.
      _lastRenderedView = null;
      _sendWindowSizeIfChanged(sizeAfterView.width, sizeAfterView.height);
      return;
    }
    final degradationLevel = _renderBudgetController.level;
    var effectiveView = _applyRenderDegradation(view, degradationLevel);
    final devToolsRevision = _programDevTools?.revision ?? -1;
    effectiveView = _programDevTools?.compose(effectiveView) ?? effectiveView;
    viewSw?.stop();
    if (renderId != null && viewSw != null) {
      _trace(
        'render#$renderId view ${view.runtimeType} ${viewSw.elapsedMicroseconds}us',
      );
    }

    // Identity-based skip: if the model returned the exact same object
    // (e.g. WidgetApp returning its _cachedView when !_dirty), skip the
    // entire renderer pipeline.  This avoids ANSI parsing, buffer drawing,
    // and diffing for no-op frames (e.g. RenderMetricsMsg with overlay off).
    if (!sizeChangedSinceLastRender &&
        identical(view, _lastRenderedView) &&
        devToolsRevision == _lastRenderedDevToolsRevision &&
        degradationLevel == _lastRenderedDegradationLevel) {
      if (renderId != null) {
        _trace('render#$renderId skip (identical view)', tag: TraceTag.render);
      }
      return;
    }
    _lastRenderedView = view;
    _lastRenderedDevToolsRevision = devToolsRevision;
    _lastRenderedDegradationLevel = degradationLevel;
    if (termSize != null) {
      _lastRenderWidth = termSize.width;
      _lastRenderHeight = termSize.height;
    }

    if (effectiveView is View) {
      _lastView = effectiveView;
      _applyViewMetadata(effectiveView);
    } else {
      _resetViewScopedTerminalMetadata();
      _lastView = null;
    }

    final shouldCaptureNativeFrames =
        _config.interceptors.any(
          (interceptor) => interceptor.wantsNativeFrames,
        ) ||
        TuiEvidence.captureFramesEnabled;
    switch (_renderer) {
      case NativeFrameInspectableRenderer inspector:
        inspector.setNativeFrameCaptureEnabled(shouldCaptureNativeFrames);
      case _:
        break;
    }

    final frameMetrics = _renderer!.metrics;
    frameMetrics?.metricsOnlyFrame = metricsOnly;
    try {
      final renderSw = Stopwatch()..start();
      _renderer!.render(effectiveView);
      _renderGeneration += 1;
      renderSw.stop();
      final nativeFrame = shouldCaptureNativeFrames
          ? switch (_renderer) {
              NativeFrameInspectableRenderer inspector =>
                inspector.captureNativeFrame(),
              _ => null,
            }
          : null;
      final nativeDelta = shouldCaptureNativeFrames
          ? switch (_renderer) {
              NativeFrameInspectableRenderer inspector =>
                inspector.captureNativeDelta(),
              _ => null,
            }
          : null;
      final nativeCellDelta = shouldCaptureNativeFrames
          ? switch (_renderer) {
              NativeFrameInspectableRenderer inspector =>
                inspector.captureNativeCellDelta(),
              _ => null,
            }
          : null;
      final nativeSpanDelta = nativeCellDelta?.spanDeltas;
      TuiEvidence.logRenderFrame(
        view: effectiveView,
        renderGeneration: _renderGeneration,
        degradationLevel: degradationLevel.name,
        renderDurationUs: renderSw.elapsedMicroseconds,
        width: _lastRenderWidth,
        height: _lastRenderHeight,
        nativeSpanDelta: nativeSpanDelta,
      );
      _notifyInterceptorsRendered(
        renderGeneration: _renderGeneration,
        view: effectiveView,
        degradationLevel: degradationLevel,
        renderDuration: renderSw.elapsed,
        nativeFrame: nativeFrame,
        nativeDelta: nativeDelta,
        nativeCellDelta: nativeCellDelta,
        nativeSpanDelta: nativeSpanDelta,
      );
      final changed = _renderBudgetController.recordFrame(renderSw.elapsed);
      if (changed) {
        send(RenderBudgetMsg(_renderBudgetController.state));
        _scheduleDegradationRepaint();
      }
      if (renderId != null) {
        _trace('render#$renderId paint ${renderSw.elapsedMicroseconds}us');
      }
      // Emit per-frame Layout operation counters before flushing.
      Layout.emitFrameCounters();
      // Ensure the underlying sink paints promptly. Some terminals (and Dart IO
      // implementations) may buffer output until an explicit flush, and the UV
      // renderer in particular emits bytes through an intermediate writer.
      unawaited(_renderer!.flush());
    } finally {
      // endFrame normally resets this, but renderer admission/limiting can
      // return without a frame. Never let that suppress the next real render.
      frameMetrics?.metricsOnlyFrame = false;
    }
  }

  /// Schedules a render to occur at the end of the current microtask turn.
  ///
  /// Multiple calls to this method before the microtask executes are
  /// coalesced into a single [_render] call.  This avoids redundant renders
  /// when several state-changing messages are processed in one
  /// [_drainMessageQueue] loop or when a burst of events (resize, timer,
  /// resume) fire on the same event-loop tick.
  ///
  /// For startup paths and explicit repaint requests that must render
  /// synchronously, call [_render] or [_forceRender] directly instead.
  void scheduleRender() => _scheduleRender();

  /// Frame budget for coalescing flood renders: one coalesceable
  /// render per configured fps interval.
  Duration get _frameBudget => Duration(
    milliseconds:
        (Duration.millisecondsPerSecond / (_config.fps <= 0 ? 60 : _config.fps))
            .round(),
  );

  /// Whether a render triggered by [msg] may wait out the frame budget.
  ///
  /// Mouse motion and render-metrics refreshes arrive in floods that
  /// do not need a paint per message. Everything else (keys, clicks,
  /// stream/command results) renders immediately so input echo and
  /// click feedback never wait on the budget.
  bool _renderMayCoalesce(Msg msg) =>
      msg is RenderMetricsMsg ||
      (msg is MouseMsg && msg.action == MouseAction.motion);

  void _scheduleRender({bool metricsOnly = false, bool coalesceable = false}) {
    if (_needsRender) {
      // Any real update in a coalesced batch makes this a real frame,
      // irrespective of whether the metrics refresh arrived first or last.
      _scheduledRenderIsMetricsOnly &= metricsOnly;
      if (!coalesceable && _coalesceRenderTimer != null) {
        // An immediate request upgrades a budget-deferred coalesced
        // render: cancel the deferral and paint on the normal path.
        _coalesceRenderTimer!.cancel();
        _coalesceRenderTimer = null;
        scheduleMicrotask(_flushRender);
      }
      return;
    }
    _needsRender = true;
    _scheduledRenderIsMetricsOnly = metricsOnly;
    if (coalesceable && _lastRenderElapsed != null) {
      final remaining =
          _frameBudget - (_renderClock.elapsed - _lastRenderElapsed!);
      if (remaining > Duration.zero) {
        _coalesceRenderTimer?.cancel();
        _coalesceRenderTimer = Timer(remaining, () {
          _coalesceRenderTimer = null;
          _flushRender();
        });
        return;
      }
    }
    scheduleMicrotask(_flushRender);
  }

  /// Executes the pending render scheduled by [scheduleRender].
  ///
  /// Clears [_needsRender] before calling [_render] so that a new
  /// [scheduleRender] during the render itself (e.g. from a command
  /// callback) schedules a fresh microtask rather than being swallowed.
  /// While a coalesce deferral timer is active this is a no-op; the
  /// timer clears itself before flushing at budget expiry.
  void _flushRender() {
    if (!_needsRender) return;
    if (_coalesceRenderTimer != null) return;
    final metricsOnly = _scheduledRenderIsMetricsOnly;
    _needsRender = false;
    _scheduledRenderIsMetricsOnly = false;
    if (_model == null || _renderer == null) return;
    if (!_running || _backendShutdownRequested) return;
    _lastRenderElapsed = _renderClock.elapsed;
    _render(metricsOnly: metricsOnly);
  }

  /// Applies metadata from a [View] object to the terminal state.
  void _applyViewMetadata(View view) {
    if (view.windowTitle != null) {
      _applyWindowTitle(view.windowTitle!);
    } else {
      _applyWindowTitle(_config.startupTitle);
    }

    if (view.backgroundColor != null) {
      // OSC 11
      _terminal?.write(Ansi.setBackgroundColor(view.backgroundColor!.toHex()));
      _bgColorOverridden = true;
    } else if (_bgColorOverridden) {
      _terminal?.write(Ansi.resetBackgroundColor);
      _bgColorOverridden = false;
    }

    if (view.foregroundColor != null) {
      // OSC 10
      _terminal?.write(Ansi.setForegroundColor(view.foregroundColor!.toHex()));
      _fgColorOverridden = true;
    } else if (_fgColorOverridden) {
      _terminal?.write(Ansi.resetForegroundColor);
      _fgColorOverridden = false;
    }

    if (view.progressBar != null) {
      _terminal?.setProgressBar(
        view.progressBar!.state.index,
        view.progressBar!.value,
      );
      _progressBarOverridden =
          view.progressBar!.state != TerminalProgressBarState.none;
    } else {
      _resetProgressBarIfOverridden();
    }

    _viewAltScreenOverride = view.altScreen;
    _applyDynamicAltScreen();

    _setDesiredFocusReporting(view.reportFocus ?? false);

    _setDesiredBracketedPaste(view.bracketedPaste ?? _config.bracketedPaste);

    if (view.mouseMode != null) {
      if (TuiTrace.enabled) {
        _trace('view mouseMode=${view.mouseMode}');
      }
      _setDesiredMouseMode(view.mouseMode!);
    } else {
      _applyMouseMode();
    }

    var keyboardEnhancementFlags = 0;
    if (view.keyboardEnhancements != null) {
      keyboardEnhancementFlags = Ansi.kittyDisambiguateEscapeCodes;
      if (view.keyboardEnhancements!.reportEventTypes) {
        keyboardEnhancementFlags |= Ansi.kittyReportEventTypes;
      }
    }
    _setDesiredKeyboardEnhancementFlags(keyboardEnhancementFlags);

    if (view.cursor != null) {
      // Move cursor to position
      _terminal?.moveCursor(
        view.cursor!.position.y + 1,
        view.cursor!.position.x + 1,
      );
      // Set shape and blink
      final code = view.cursor!.shape.encode(blink: view.cursor!.blink);
      _terminal?.write(Ansi.cursorStyle(code));
      _cursorStyleOverridden = code != CursorShape.block.encode(blink: true);
      // Set color if provided
      if (view.cursor!.color != null) {
        _terminal?.write(
          Ansi.setCursorColor((view.cursor!.color! as Color).toHex()),
        );
        _cursorColorOverridden = true;
      } else {
        _resetCursorColorOverride();
      }
    } else {
      _resetCursorColorOverride();
      _resetCursorStyleOverride();
    }
  }

  void _notifyInterceptorsRendered({
    required int renderGeneration,
    required Object view,
    required DegradationLevel degradationLevel,
    required Duration renderDuration,
    TerminalNativeFrame? nativeFrame,
    TerminalNativeDeltaFrame? nativeDelta,
    TerminalNativeCellDeltaFrame? nativeCellDelta,
    List<TerminalNativeSpanDelta>? nativeSpanDelta,
  }) {
    for (final interceptor in _config.interceptors) {
      interceptor.onRendered(
        renderGeneration: renderGeneration,
        view: view,
        degradationLevel: degradationLevel,
        renderDuration: renderDuration,
        width: _lastRenderWidth,
        height: _lastRenderHeight,
        nativeFrame: nativeFrame,
        nativeDelta: nativeDelta,
        nativeCellDelta: nativeCellDelta,
        nativeSpanDelta: nativeSpanDelta,
      );
    }
  }

  /// Forces a re-render, bypassing the skip-if-unchanged optimization.
  void _forceRender() {
    try {
      _forceRenderBody();
    } catch (e, st) {
      if (!_capturePanic(e, st)) rethrow;
    }
  }

  void _forceRenderBody() {
    if (_model == null || _renderer == null) return;
    if (_terminalReleased) return;

    // Cancel any pending coalesced render – we are about to render
    // synchronously so the scheduled microtask would be redundant.
    _needsRender = false;
    _scheduledRenderIsMetricsOnly = false;
    _coalesceRenderTimer?.cancel();
    _coalesceRenderTimer = null;
    _lastRenderElapsed = _renderClock.elapsed;
    _renderer!.metrics?.metricsOnlyFrame = false;

    // Clear the renderer's cached view to force a full redraw without
    // performing immediate terminal I/O. Calling clear() here can delete
    // retained terminal-image placements before the replacement frame is ready.
    _renderer!.invalidate();
    final view = _model!.view();
    final degradationLevel = _renderBudgetController.level;
    var effectiveView = _applyRenderDegradation(view, degradationLevel);
    effectiveView = _programDevTools?.compose(effectiveView) ?? effectiveView;
    _lastRenderedDevToolsRevision = _programDevTools?.revision ?? -1;

    if (effectiveView is View) {
      _lastView = effectiveView;
      _applyViewMetadata(effectiveView);
    } else {
      _resetViewScopedTerminalMetadata();
      _lastView = null;
    }

    final shouldCaptureNativeFrames =
        _config.interceptors.any(
          (interceptor) => interceptor.wantsNativeFrames,
        ) ||
        TuiEvidence.captureFramesEnabled;
    switch (_renderer) {
      case NativeFrameInspectableRenderer inspector:
        inspector.setNativeFrameCaptureEnabled(shouldCaptureNativeFrames);
      case _:
        break;
    }

    _renderer!.render(effectiveView);
    _renderGeneration += 1;
    final nativeFrame = shouldCaptureNativeFrames
        ? switch (_renderer) {
            NativeFrameInspectableRenderer inspector =>
              inspector.captureNativeFrame(),
            _ => null,
          }
        : null;
    final nativeDelta = shouldCaptureNativeFrames
        ? switch (_renderer) {
            NativeFrameInspectableRenderer inspector =>
              inspector.captureNativeDelta(),
            _ => null,
          }
        : null;
    final nativeCellDelta = shouldCaptureNativeFrames
        ? switch (_renderer) {
            NativeFrameInspectableRenderer inspector =>
              inspector.captureNativeCellDelta(),
            _ => null,
          }
        : null;
    final nativeSpanDelta = nativeCellDelta?.spanDeltas;
    _notifyInterceptorsRendered(
      renderGeneration: _renderGeneration,
      view: effectiveView,
      degradationLevel: degradationLevel,
      renderDuration: Duration.zero,
      nativeFrame: nativeFrame,
      nativeDelta: nativeDelta,
      nativeCellDelta: nativeCellDelta,
      nativeSpanDelta: nativeSpanDelta,
    );
    _lastRenderedView = view;
    _lastRenderedDegradationLevel = degradationLevel;
    final termSize = _terminal?.size;
    if (termSize != null) {
      _lastRenderWidth = termSize.width;
      _lastRenderHeight = termSize.height;
    }
    unawaited(_renderer!.flush());
  }

  Object _applyRenderDegradation(Object view, DegradationLevel level) {
    if (view is! View) return view;
    return view.degraded(level);
  }

  void _scheduleDegradationRepaint() {
    if (_degradationRepaintScheduled || !_running || _terminalReleased) return;
    _degradationRepaintScheduled = true;
    scheduleMicrotask(() {
      _degradationRepaintScheduled = false;
      if (!_running || _terminalReleased) return;
      send(const RepaintMsg());
    });
  }

  /// Executes a command.
  Future<void> _executeCommand(Cmd cmd) async {
    // Handle parallel command - execute each command through proper dispatch.
    // Awaiting completion lets sequence steps that embed a batch wait for
    // every sub-command (each still delivers its own message via send()).
    if (cmd is ParallelCmd) {
      await Future.wait(cmd.commands.map(_executeCommand));
      return;
    }

    // Handle special command types
    if (cmd is StreamCmd) {
      _streamCommands.add(cmd);
      cmd.start(send);
      return;
    }

    if (cmd is EveryCmd) {
      _everyCommands.add(cmd);
      cmd.start(send);
      return;
    }

    // Track delayed timers so cleanup can cancel them (see DelayedCmd).
    if (cmd is DelayedCmd) {
      _delayedCommands.add(cmd);
    }

    // Execute regular command
    try {
      final msg = await cmd.execute();
      if (msg != null) {
        // Command completion should flow through send() so the queue/ordering
        // invariants hold and interceptor hooks observe all messages.
        send(msg);
      }
    } catch (e, st) {
      // If panic catching is enabled, store and quit
      // Otherwise, rethrow
      if (_config.catchPanics) {
        _panic = e;
        _panicStackTrace = st;
        _quit();
      } else {
        rethrow;
      }
    }
  }

  /// Executes a [SequenceMsg] by running each command one at a time and
  /// forwarding each result via [send] as it completes.
  ///
  /// Every step goes through [_executeCommand], so batch, stream, every,
  /// tick, and exec steps get their normal dispatch and panic policy
  /// instead of a raw `execute()` call. Long-lived steps semantics: a
  /// [StreamCmd]/[EveryCmd] step is started and the sequence moves on
  /// without awaiting its lifetime (it keeps delivering messages for the
  /// rest of the program); a batch step starts all sub-commands together
  /// and the sequence waits for every one to finish delivering. The first
  /// failing step stops the sequence.
  void _executeSequence(SequenceMsg msg) {
    // Run asynchronously to avoid blocking the message loop.
    unawaited(
      Future<void>(() async {
        for (final cmd in msg.commands) {
          if (!_running) return;
          try {
            await _executeCommand(cmd);
          } catch (e, st) {
            // _executeCommand only rethrows when catchPanics is disabled.
            // Route through the cancellation slot so run() still cleans
            // up and rethrows instead of stranding the program.
            _cancellationError ??= e;
            _cancellationStackTrace ??= st;
            _runFailed = true;
            _quit();
            return;
          }
        }
      }),
    );
  }

  /// Triggers program quit.
  void _quit() {
    if (!_running) return;
    // Flush a budget-deferred coalesced frame so the final view is
    // not lost when quit lands inside the coalesce window.
    _coalesceRenderTimer?.cancel();
    _coalesceRenderTimer = null;
    if (_needsRender) _flushRender();
    _running = false; // Stop accepting new messages immediately
    _startupProbes?.abort();
    _deferredUntilAfterInitialRender.clear();
    _messageQueue.clear(); // Clear any pending messages
    final completer = _runCompleter;
    if (completer == null || completer.isCompleted) return;
    completer.complete();
  }

  /// Requests the program to quit.
  ///
  /// This is equivalent to the model returning [Cmd.quit()].
  void quit() {
    send(const QuitMsg());
  }

  /// Returns `true` if the hot reload system should be initialized.
  ///
  /// When [ProgramConfig.hotReload] is explicitly `true`, always returns
  /// `true` (the mixin will handle the "unavailable" case internally).
  /// When explicitly `false`, always returns `false`.
  /// When `null` (auto-detect), probes the VM service and only returns
  /// `true` if a service URI is actually available.  This avoids emitting
  /// spurious `HotReloadStatusMsg` messages in environments without a VM
  /// service (tests, AOT builds, etc.).
  Future<bool> _shouldInitializeHotReload() async {
    final opt = _config.hotReload;
    if (opt == false) return false;
    if (opt == true) return true;

    return canInitializeHotReload();
  }

  /// Reassembles the application after a hot reload.
  ///
  /// This method is called by the hot reload mechanism after successful
  /// code compilation. It forces a re-render by clearing cached view state,
  /// allowing the model to rebuild its view with the updated code.
  ///
  /// For [WidgetApp] models, this triggers a full element tree rebuild.
  /// For raw TEA models, this re-executes `model.view()` to pick up
  /// any changes to the view code.
  ///
  /// Subclasses or hosts that wrap [Program] can override this method
  /// to provide custom reassembly behavior (e.g., preserving additional
  /// state across reloads).
  @override
  Future<void> performReassemble() async {
    dev.log(
      'performReassemble: start '
      '(model=${_model.runtimeType}, '
      'isReassemblable=${_model is ReassemblableModel}, '
      'renderer=${_renderer.runtimeType}, '
      'terminalReleased=$_terminalReleased, '
      'needsRender=$_needsRender)',
      name: 'HotReload',
    );

    // Invalidate Program-level view caches so that the identity-based
    // skip in _render() does not suppress the next frame.
    _lastView = null;
    _lastRenderedView = null;
    _lastRenderWidth = null;
    _lastRenderHeight = null;

    // Let the model invalidate its own caches (e.g., WidgetApp marks its
    // element tree dirty so that build() methods are re-executed).
    if (_model case ReassemblableModel reassemblable) {
      dev.log(
        'performReassemble: calling model.reassemble()',
        name: 'HotReload',
      );
      reassemblable.reassemble();
    }

    if (_renderer != null && !_terminalReleased) {
      // Invalidate the renderer's diff state so the next render produces
      // a full redraw. Unlike clear(), invalidate() does NOT perform any
      // terminal I/O (no flush, no screen erase), so it avoids the
      // _stdoutFlushInFlight race that caused previous approaches to leave
      // the screen stale until a keypress.
      _renderer!.invalidate();
      dev.log(
        'performReassemble: invalidated renderer, calling scheduleRender()',
        name: 'HotReload',
      );

      // Schedule a render through the normal pipeline: scheduleRender()
      // sets _needsRender and queues a microtask that calls _flushRender()
      // → _render() → UV render() → _flushInternal() + terminal.flush().
      // This is the exact same path used for keypress-triggered renders,
      // which are known to update the screen reliably.
      scheduleRender();
    } else {
      dev.log(
        'performReassemble: skipped render '
        '(renderer=${_renderer == null ? "null" : "present"}, '
        'terminalReleased=$_terminalReleased)',
        name: 'HotReload',
      );
    }
    dev.log('performReassemble: done', name: 'HotReload');
  }

  /// Dispatches a [HotReloadStatusMsg] through the normal message queue
  /// so that the model can react to hot reload state changes.
  @override
  void onHotReloadStatus(HotReloadStatus status, {String? detail}) {
    if (_running) {
      send(HotReloadStatusMsg(status, detail: detail));
    }
  }

  /// Whether the program was killed (vs graceful quit).
  bool _killed = false;

  /// Returns true if the program was terminated via [kill] rather than [quit].
  ///
  /// This can be used to differentiate between graceful shutdown and
  /// immediate termination after the program exits.
  bool get wasKilled => _killed;

  /// Immediately terminates the program without a final render.
  ///
  /// Unlike [quit], which sends a [QuitMsg] through the normal message
  /// processing pipeline, [kill] immediately stops the program and
  /// skips the final render.
  ///
  /// Use this when you need to terminate immediately, such as:
  /// - Handling a fatal error
  /// - Responding to an external shutdown signal
  /// - Timeout scenarios
  void kill() {
    if (!_running) return;
    _killed = true;
    _running = false; // Stop accepting new messages immediately
    _startupProbes?.abort();
    _messageQueue.clear(); // Clear any pending messages
    final completer = _runCompleter;
    if (completer == null || completer.isCompleted) return;
    completer.complete();
  }

  /// Returns a [Future] that completes when the program exits.
  ///
  /// This is useful when you need to wait for the program to finish
  /// from outside code, such as in tests or when embedding the TUI
  /// in a larger application.
  ///
  /// ```dart
  /// final program = Program(MyModel());
  ///
  /// // Start the program
  /// final runFuture = program.run();
  ///
  /// // Later, wait for it to complete
  /// await program.wait();
  /// ```
  Future<void> wait() async {
    if (!_running) return;
    await _runCompleter?.future;
  }

  /// Prints a line of text above the TUI output.
  ///
  /// This only works in inline mode (non-alt-screen). In fullscreen
  /// mode, this method does nothing.
  ///
  /// The text is printed immediately and persists across re-renders.
  ///
  /// ```dart
  /// program.println('Loading complete!');
  /// ```
  void println(String text) {
    if (!_running || _config.altScreen || _appliedDynamicAltScreen) return;
    send(PrintLineMsg(text));
  }

  /// Prints formatted text above the TUI output.
  ///
  /// This only works in inline mode (non-alt-screen). In fullscreen
  /// mode, this method does nothing.
  ///
  /// ```dart
  /// program.printf('Loaded %d items', [items.length]);
  /// ```
  void printf(String format, List<Object?> args) {
    if (!_running || _config.altScreen || _appliedDynamicAltScreen) return;

    // Simple printf-style formatting
    var result = format;
    for (final arg in args) {
      result = result.replaceFirst(
        RegExp(r'%[sdifxXobeEgGaAcsp%]'),
        arg.toString(),
      );
    }
    println(result);
  }

  /// Forces a repaint of the current view.
  ///
  /// This bypasses the skip-if-unchanged optimization and forces
  /// a full re-render of the current view.
  ///
  /// Useful when:
  /// - External factors have changed the terminal state
  /// - The view needs to be refreshed due to resize
  /// - Recovering from display corruption
  void forceRepaint() {
    if (!_running) return;
    _forceRender();
  }

  void _emitAutoProgramStatus() {
    if (!_config.autoProgramStatus) return;
    final terminal = _terminal;
    if (terminal == null || !terminal.supportsAnsi || !terminal.isTerminal) {
      return;
    }
    final state = _panic != null || _runFailed || _killed
        ? ProgramStatusState.error
        : _cancelled
        ? ProgramStatusState.idle
        : ProgramStatusState.done;
    final app = _config.programStatusApp;
    ProgramStatus build(String? app) => ProgramStatus(state: state, app: app);
    ProgramStatus status;
    try {
      status = build(app);
    } on ArgumentError {
      status = build(null);
    }
    terminal.write(status.toOsc());
  }

  /// Cleans up resources and restores terminal state.
  ///
  /// This method is designed to be robust and always restore the terminal,
  /// even if some cleanup operations fail. It is idempotent - calling it
  /// multiple times is safe and has no additional effect.
  ///
  /// Any errors that occur during cleanup are collected in [cleanupErrors]
  /// for debugging purposes, but do not prevent other cleanup operations
  /// from running.
  Future<void> _cleanup() async {
    // Guard against double cleanup
    if (_cleanedUp) return;
    _cleanedUp = true;

    // Helper to run cleanup operations and collect errors
    void trySync(void Function() operation) {
      try {
        operation();
      } catch (e) {
        _cleanupErrors.add(e);
      }
    }

    // Every awaited cleanup step is bounded: a stuck flush, subscription
    // cancel, or transport stop must record a timeout and let teardown
    // proceed instead of blocking exit indefinitely.
    const cleanupStepTimeout = Duration(seconds: 2);

    Future<void> tryAsync(Future<void> Function() operation) async {
      try {
        await operation().timeout(cleanupStepTimeout);
      } catch (e) {
        _cleanupErrors.add(e);
      }
    }

    // Snapshot final model before clearing references
    _finalModel = _model;

    // Stop accepting agent requests before tearing down model/terminal state;
    // deleting the rendezvous file lets bridges fail cleanly with app-not-running.
    await tryAsync(() async => _agentTransport?.stop());
    _agentTransport = null;
    trySync(() => _agentRuntime?.close());
    _agentRuntime = null;

    trySync(() => _inputTimeoutTimer?.cancel());
    _inputTimeoutTimer = null;
    trySync(() => _metricsTimer?.cancel());
    _metricsTimer = null;
    trySync(() => _frameTickTimer?.cancel());
    _frameTickTimer = null;
    trySync(() => _resizeCoalesceTimer?.cancel());
    _resizeCoalesceTimer = null;
    trySync(() => _coalesceRenderTimer?.cancel());
    _coalesceRenderTimer = null;
    _pendingResizeWidth = null;
    _pendingResizeHeight = null;
    _frameNumber = 0;
    _lastFrameTime = null;

    // Cancel input subscription
    await tryAsync(() async => _inputSubscription?.cancel());
    _inputSubscription = null;
    await tryAsync(() async => _cancelReplayStream());
    _cancelSourcesListening = false;
    trySync(() => _cancelTimeoutTimer?.cancel());
    _cancelTimeoutTimer = null;

    // Cancel signal subscriptions
    await tryAsync(() async => _sigintSubscription?.cancel());
    _sigintSubscription = null;
    await tryAsync(() async => _sigtermSubscription?.cancel());
    _sigtermSubscription = null;
    await tryAsync(() async => _sighupSubscription?.cancel());
    _sighupSubscription = null;

    await tryAsync(() async => _sigwinchSubscription?.cancel());
    _sigwinchSubscription = null;

    await tryAsync(() async => _backendResizeSubscription?.cancel());
    _backendResizeSubscription = null;

    await tryAsync(() async => _backendShutdownSubscription?.cancel());
    _backendShutdownSubscription = null;

    // Stop stream commands
    for (final cmd in _streamCommands) {
      await tryAsync(() async => cmd.cancel());
    }
    _streamCommands.clear();

    // Stop repeating commands
    for (final cmd in _everyCommands) {
      trySync(() => cmd.stop());
    }
    _everyCommands.clear();

    // Cancel pending one-shot timers so they cannot keep the process
    // alive after run() returns.
    for (final cmd in _delayedCommands) {
      trySync(cmd.cancel);
    }
    _delayedCommands.clear();

    // Clear key parser buffer
    trySync(() => _keyParser.clear());
    trySync(() => _uvInputParser.clear());
    _startupProbes = null;
    _startupProbeContext = null;

    // Dispose renderer (this should restore cursor/alt screen)
    if (_ownsRenderer) {
      trySync(() => (_renderer ?? _binding?.renderer)?.dispose());
    }
    _renderer = null;

    trySync(() {
      _resetProgressBarIfOverridden();
      _resetCursorStyleOverride();
      _resetTerminalColorOverrides();
    });

    // Restore terminal state (belt and suspenders approach)
    // Even if renderer.dispose() failed, try to restore these
    trySync(() {
      _disableAppliedTerminalModes();
    });

    trySync(_emitAutoProgramStatus);

    // Flush all buffered escape sequences (alt-screen exit, cursor restore,
    // mouse disable) to stdout before disposing the terminal. Without this,
    // the sequences remain in the terminal's write buffer and are lost when
    // the process exits, leaving the terminal in a broken state (e.g. mouse
    // tracking still enabled, still in alt screen).
    await tryAsync(() async => _terminal?.flush());

    trySync(() => TuiTrace.close());
    for (final interceptor in _config.interceptors) {
      trySync(interceptor.onStop);
    }

    // Stop hot reload and wait for its watcher/VM connection to close.
    await tryAsync(stopHotReload);
    await tryAsync(() async => _devToolsMetricsSubscription?.cancel());
    _devToolsMetricsSubscription = null;

    // Final terminal cleanup
    final binding = _binding;
    if (binding?.terminal == null || binding!.ownsTerminal) {
      trySync(() => _terminal?.dispose());
    } else if (!_wasRaw) {
      trySync(() => _terminal?.disableRawMode());
    }
    if (binding?.onClose case final close?) {
      await tryAsync(() async => close());
    }
    _binding = null;
    _terminal = null;
    _model = null;
    _programZone = null;

    // A caller-owned terminal (ownsTerminal: false) keeps its stdin
    // usable for the embedding app; only shut shared stdin down for
    // bindings this program owned (or when there was no binding).
    final ownsStdin = binding == null || binding.ownsTerminal;
    if (ownsStdin &&
        _config.shutdownSharedStdinOnExit &&
        isSharedStdinStreamStarted) {
      await tryAsync(() async => shutdownSharedStdinStream());
    }
  }
}

/// Runs a TUI program with the given model.
///
/// Convenience function for simple programs:
///
/// ```dart
/// void main() async {
///   final finalModel = await runProgram(MyModel());
/// }
/// ```
///
/// Returns the final model after exit, including models replaced by
/// [Model.update]. When exit happens before a final snapshot exists (for
/// example a caught startup panic), the initial [model] is returned.
///
/// Package launchers may supply a pre-resolved [config] instead of [options].
Future<M> runProgram<M extends Model>(
  M model, {
  List<ProgramOption> options = const [],
  ProgramConfig? config,
  ProgramHost? host,
  TuiTerminal? terminal,
  TuiRenderer? renderer,
}) async {
  final program = Program<M>(
    model,
    options: options,
    config: config,
    host: host,
    terminal: terminal,
    renderer: renderer,
  );
  return program.run();
}

bool _isTerminalReportRequest(String data) {
  if (data.isEmpty) return false;

  final modeReportMatch = RegExp(r'^\x1b\[\??\d+(?:;\d+)*\$p');
  var remaining = data;
  var matchedAny = false;
  while (remaining.isNotEmpty) {
    if (remaining.startsWith(Ansi.requestForegroundColor)) {
      remaining = remaining.substring(Ansi.requestForegroundColor.length);
      matchedAny = true;
      continue;
    }
    if (remaining.startsWith(Ansi.requestBackgroundColor)) {
      remaining = remaining.substring(Ansi.requestBackgroundColor.length);
      matchedAny = true;
      continue;
    }
    if (remaining.startsWith(Ansi.requestCursorColor)) {
      remaining = remaining.substring(Ansi.requestCursorColor.length);
      matchedAny = true;
      continue;
    }
    if (remaining.startsWith(Ansi.requestColorScheme)) {
      remaining = remaining.substring(Ansi.requestColorScheme.length);
      matchedAny = true;
      continue;
    }
    if (remaining.startsWith(Ansi.requestModifyOtherKeys)) {
      remaining = remaining.substring(Ansi.requestModifyOtherKeys.length);
      matchedAny = true;
      continue;
    }
    if (remaining.startsWith(Ansi.requestProgramStatusSupport)) {
      remaining = remaining.substring(Ansi.requestProgramStatusSupport.length);
      matchedAny = true;
      continue;
    }
    if (remaining.startsWith('${Ansi.osc}4;')) {
      final belLen = _consumePaletteColorRequest(
        remaining,
        terminator: Ansi.bel,
      );
      final stLen = _consumePaletteColorRequest(remaining, terminator: Ansi.st);
      final consumed = belLen > 0 ? belLen : stLen;
      if (consumed > 0) {
        remaining = remaining.substring(consumed);
        matchedAny = true;
        continue;
      }
    }
    if (remaining.startsWith(Ansi.requestPrimaryDeviceAttributes)) {
      remaining = remaining.substring(
        Ansi.requestPrimaryDeviceAttributes.length,
      );
      matchedAny = true;
      continue;
    }
    if (remaining.startsWith(Ansi.requestSecondaryDeviceAttributes)) {
      remaining = remaining.substring(
        Ansi.requestSecondaryDeviceAttributes.length,
      );
      matchedAny = true;
      continue;
    }
    if (remaining.startsWith(Ansi.requestTertiaryDeviceAttributes)) {
      remaining = remaining.substring(
        Ansi.requestTertiaryDeviceAttributes.length,
      );
      matchedAny = true;
      continue;
    }
    if (remaining.startsWith(Ansi.requestTerminalVersion)) {
      remaining = remaining.substring(Ansi.requestTerminalVersion.length);
      matchedAny = true;
      continue;
    }
    if (remaining.startsWith('${Ansi.dcs}+q')) {
      final consumed = _consumeXtGetTcapRequest(remaining);
      if (consumed > 0) {
        remaining = remaining.substring(consumed);
        matchedAny = true;
        continue;
      }
    }
    if (remaining.startsWith(Ansi.requestCursorPosition)) {
      remaining = remaining.substring(Ansi.requestCursorPosition.length);
      matchedAny = true;
      continue;
    }
    if (remaining.startsWith(Ansi.requestKittyKeyboard)) {
      remaining = remaining.substring(Ansi.requestKittyKeyboard.length);
      matchedAny = true;
      continue;
    }
    if (remaining.startsWith(Ansi.requestWindowSize)) {
      remaining = remaining.substring(Ansi.requestWindowSize.length);
      matchedAny = true;
      continue;
    }
    if (remaining.startsWith(Ansi.requestWindowPixelSize)) {
      remaining = remaining.substring(Ansi.requestWindowPixelSize.length);
      matchedAny = true;
      continue;
    }
    if (remaining.startsWith(Ansi.requestCellSize)) {
      remaining = remaining.substring(Ansi.requestCellSize.length);
      matchedAny = true;
      continue;
    }
    final modeReport = modeReportMatch.matchAsPrefix(remaining);
    if (modeReport != null) {
      remaining = remaining.substring(modeReport.group(0)!.length);
      matchedAny = true;
      continue;
    }
    if (remaining.startsWith('${Ansi.osc}52;')) {
      final belLen = _consumeClipboardReadRequest(
        remaining,
        terminator: Ansi.bel,
      );
      final stLen = _consumeClipboardReadRequest(
        remaining,
        terminator: Ansi.st,
      );
      final consumed = belLen > 0 ? belLen : stLen;
      if (consumed > 0) {
        remaining = remaining.substring(consumed);
        matchedAny = true;
        continue;
      }
    }
    return false;
  }

  return matchedAny;
}

int _consumePaletteColorRequest(String text, {required String terminator}) {
  final end = text.indexOf(terminator);
  if (end <= 0) return 0;
  final payload = text.substring(0, end);
  final parts = payload.split(';');
  if (parts.length != 3 || parts[0] != '${Ansi.osc}4' || parts[2] != '?') {
    return 0;
  }
  if (int.tryParse(parts[1]) == null) return 0;
  return end + terminator.length;
}

int _consumeXtGetTcapRequest(String text) {
  final prefix = '${Ansi.dcs}+q';
  if (!text.startsWith(prefix)) return 0;
  final end = text.indexOf(Ansi.st, prefix.length);
  if (end < 0) return 0;
  final payload = text.substring(prefix.length, end);
  if (payload.isEmpty) return 0;
  final parts = payload.split(';');
  final hexPart = RegExp(r'^[0-9a-fA-F]+$');
  if (parts.any(
    (part) => part.isEmpty || part.length.isOdd || !hexPart.hasMatch(part),
  )) {
    return 0;
  }
  return end + Ansi.st.length;
}

int _consumeClipboardReadRequest(String text, {required String terminator}) {
  if (!text.startsWith('${Ansi.osc}52;')) return 0;
  final end = text.indexOf(terminator);
  if (end <= 0) return 0;
  final payload = text.substring(0, end);
  final parts = payload.split(';');
  if (parts.length != 3 || parts[0] != '${Ansi.osc}52' || parts[2] != '?') {
    return 0;
  }
  if (parts[1].isEmpty) return 0;
  return end + terminator.length;
}
