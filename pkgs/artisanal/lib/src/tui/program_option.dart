/// Typed, ordered program configuration for the TUI runtime (v1 preview).
///
/// A [ProgramOption] is one synchronous operation on a fresh
/// [ProgramBuilder]. [ProgramConfig.resolve] applies core defaults, host
/// defaults, package defaults and caller options in that order and snapshots
/// the result into an immutable [ProgramConfig].
///
/// ```dart
/// final config = ProgramConfig.resolve(
///   options: [
///     .fullScreen(),
///     .mouseAllMotion(),
///     .frameTicks(),
///     .fps(30),
///   ],
/// );
/// ```
///
/// Program creation routes through [ProgramConfig]: the runtime stores the
/// resolved snapshot and consumes it directly. The legacy [ProgramOptions]
/// shape is translated once at launch into the same snapshot.
///
/// {@category TUI}
library;

import 'dart:async';

import 'package:meta/meta.dart';

import 'agent/agent_options.dart';
import 'degradation.dart';
import 'msg.dart' show InterruptMsg, MouseMode, Msg;
import 'program.dart';
import 'program_devtools.dart';
import 'terminal_native_frame.dart';

DateTime _defaultNowProvider() => DateTime.now();

/// One synchronous configuration operation on a [ProgramBuilder].
///
/// Options are declarative, reusable values. Use the built-in static factories
/// (for example [ProgramOption.fps], [ProgramOption.fullScreen]) or
/// [ProgramOption.configure] for package extensions. A [ProgramOption] does
/// not own runtime resources; factories for timers, streams and stateful hooks
/// should create a fresh instance per session.
///
/// {@category TUI}
final class ProgramOption {
  /// Creates an option that applies [apply] to a [ProgramBuilder].
  const ProgramOption(this.apply);

  /// The synchronous mutation performed when the option is applied.
  final void Function(ProgramBuilder) apply;

  /// Applies [body] directly to the builder.
  ///
  /// This is the extension escape hatch for packages and applications.
  static ProgramOption configure(void Function(ProgramBuilder) body) =>
      ProgramOption(body);

  /// Applies [options] in order at the position where this option appears.
  ///
  /// The iterable is snapshotted when the group is created, so mutating the
  /// original list later has no effect. Groups may be reused across sessions
  /// and nested inside other groups.
  static ProgramOption group(Iterable<ProgramOption> options) {
    final entries = List<ProgramOption>.unmodifiable(options);
    return ProgramOption((builder) => builder.apply(entries));
  }

  // Screen mode. Each selection replaces the whole dependent screen group.

  /// Selects the alternate screen buffer (full-screen mode).
  ///
  /// Resets [ProgramConfig.inlineHeight], [ProgramConfig.uiAnchor] and
  /// [ProgramConfig.fixedViewport] to their defaults.
  static ProgramOption fullScreen() =>
      ProgramOption((builder) => builder._selectFullScreen());

  /// Selects inline mode with a fixed [height] in rows.
  ///
  /// Resets the other screen-dependent fields: [ProgramConfig.fixedViewport]
  /// becomes `null`, and omitted arguments use the core defaults (`height: 4`,
  /// `anchor: UiAnchor.bottom`).
  static ProgramOption inline({
    int height = 4,
    UiAnchor anchor = UiAnchor.bottom,
  }) => ProgramOption(
    (builder) => builder._selectInline(height: height, anchor: anchor),
  );

  /// Selects a fixed rectangle on the primary screen.
  ///
  /// Resets [ProgramConfig.inlineHeight] and [ProgramConfig.uiAnchor] to
  /// their defaults so inline geometry cannot leak into fixed mode.
  static ProgramOption fixed(FixedViewport viewport) =>
      ProgramOption((builder) => builder._selectFixed(viewport));

  // Cursor, title, probes and program status.

  /// Hides the cursor while the program runs (core default).
  static ProgramOption hideCursor() =>
      ProgramOption((builder) => builder._hideCursor = true);

  /// Shows the cursor while the program runs.
  static ProgramOption showCursor() =>
      ProgramOption((builder) => builder._hideCursor = false);

  /// Sets the startup window title.
  static ProgramOption title(String title) =>
      ProgramOption((builder) => builder._startupTitle = title);

  /// Clears any startup window title override.
  static ProgramOption clearTitle() =>
      ProgramOption((builder) => builder._startupTitle = null);

  /// Controls startup probing.
  ///
  /// Passing `null` restores the terminal-driven automatic behavior. Calling
  /// with no arguments enables probes.
  static ProgramOption startupProbes([bool? enabled = true]) =>
      ProgramOption((builder) => builder._startupProbes = enabled);

  /// Clears any explicit startup-probe override (automatic behavior).
  static ProgramOption clearStartupProbes() =>
      ProgramOption((builder) => builder._startupProbes = null);

  /// Configures OSC 7501 automatic lifecycle reporting.
  ///
  /// [app] is the optional stable application id included in reports. Passing
  /// `enabled: false` (or clearing) also clears the app id. Calling with no
  /// arguments enables reporting and clears any previous app id.
  static ProgramOption autoProgramStatus({bool enabled = true, String? app}) =>
      ProgramOption((builder) {
        builder
          .._autoProgramStatus = enabled
          .._programStatusApp = enabled ? app : null;
      });

  /// Disables automatic lifecycle reporting and clears the app id.
  static ProgramOption clearAutoProgramStatus() => ProgramOption((builder) {
    builder
      .._autoProgramStatus = false
      .._programStatusApp = null;
  });

  // Mouse, paste and input timeout.

  /// Enables mouse tracking for button press/motion while pressed.
  static ProgramOption mouseCellMotion() =>
      ProgramOption((builder) => builder._mouseMode = MouseMode.cellMotion);

  /// Enables mouse tracking for all motion, including passive hover.
  static ProgramOption mouseAllMotion() =>
      ProgramOption((builder) => builder._mouseMode = MouseMode.allMotion);

  /// Disables mouse tracking (core default).
  static ProgramOption noMouse() =>
      ProgramOption((builder) => builder._mouseMode = MouseMode.none);

  /// Enables or disables bracketed paste mode.
  static ProgramOption bracketedPaste([bool enabled = true]) =>
      ProgramOption((builder) => builder._bracketedPaste = enabled);

  /// Sets the timeout for flushing incomplete escape sequences.
  static ProgramOption inputTimeout(Duration timeout) =>
      ProgramOption((builder) => builder._inputTimeout = timeout);

  // Input source and output.

  /// Selects a custom input stream.
  ///
  /// Passing `null` clears the custom override and falls back to terminal
  /// input, equivalent to [terminalInput]. Use [noInput] to prevent the
  /// program from subscribing to any input.
  static ProgramOption input(Stream<List<int>>? stream) =>
      ProgramOption((builder) {
        builder
          .._input = stream
          .._inputDisabled = false;
      });

  /// Clears any custom input stream and reads from the host terminal.
  static ProgramOption terminalInput() => ProgramOption((builder) {
    builder
      .._input = null
      .._inputDisabled = false;
  });

  /// Prevents the program from subscribing to any input source.
  static ProgramOption noInput() => ProgramOption((builder) {
    builder
      .._input = null
      .._inputDisabled = true;
  });

  /// Sets the output writer callback.
  ///
  /// Preserves the current `void Function(String)` callback contract. Passing
  /// `null` clears the override, equivalent to [clearOutput].
  static ProgramOption output(void Function(String)? writer) =>
      ProgramOption((builder) => builder._output = writer);

  /// Clears any custom output callback.
  static ProgramOption clearOutput() =>
      ProgramOption((builder) => builder._output = null);

  /// Enables or disables zone-scoped `print()` capture.
  static ProgramOption captureOutput([bool enabled = true]) =>
      ProgramOption((builder) => builder._captureOutput = enabled);

  // Frame pacing, ticking and renderer behavior.

  /// Sets the maximum render frame rate (validated in the range 1-120).
  static ProgramOption fps(int value) =>
      ProgramOption((builder) => builder._fps = value);

  /// Enables or disables the global frame-tick timer.
  ///
  /// The optional argument is transitional: ticking becomes demand-driven in
  /// v1 and the boolean is removed then. `.frameTicks()` remains the spelling
  /// for requesting ticking.
  static ProgramOption frameTicks([bool enabled = true]) =>
      ProgramOption((builder) => builder._frameTick = enabled);

  /// Sets budget-aware render degradation options.
  static ProgramOption renderBudget(RenderBudgetOptions options) =>
      ProgramOption((builder) => builder._renderBudget = options);

  /// Enables or disables redundant ANSI sequence compression.
  static ProgramOption ansiCompression([bool enabled = true]) =>
      ProgramOption((builder) => builder._ansiCompress = enabled);

  /// Disables rendering (simple renderer).
  ///
  /// Pass `false` to re-enable rendering when an inherited default disabled
  /// it.
  static ProgramOption noRenderer([bool disabled = true]) =>
      ProgramOption((builder) => builder._disableRenderer = disabled);

  // Errors, stack depth and signals.

  /// Enables or disables panic catching and terminal restoration.
  static ProgramOption catchPanics(bool enabled) =>
      ProgramOption((builder) => builder._catchPanics = enabled);

  /// Sets the maximum number of stack frames printed on panic.
  static ProgramOption maxStackFrames(int frames) =>
      ProgramOption((builder) => builder._maxStackFrames = frames);

  /// Enables or disables installing signal handlers (SIGINT/SIGWINCH, etc.).
  static ProgramOption signalHandlers([bool enabled = true]) =>
      ProgramOption((builder) => builder._signalHandlers = enabled);

  /// Enables or disables delivering [InterruptMsg] on SIGINT.
  static ProgramOption sendInterrupt([bool enabled = true]) =>
      ProgramOption((builder) => builder._sendInterrupt = enabled);

  /// Enables or disables sending SIGTSTP when handling [SuspendMsg].
  static ProgramOption sendSuspendSignal([bool enabled = true]) =>
      ProgramOption((builder) => builder._sendSuspendSignal = enabled);

  // Cancellation sources.

  /// Registers a cancellation factory.
  ///
  /// The runtime invokes each factory once per run; the first completion wins
  /// and cancels the program. Detaching a listener cannot cancel an arbitrary
  /// Dart future, so factories should release their own resources when the
  /// session ends.
  static ProgramOption cancelOn(Future<void> Function() factory) =>
      ProgramOption((builder) => builder._cancellations.add(factory));

  /// Cancels the program if it is still running after [duration].
  ///
  /// Last assignment wins. Use [clearCancellations] or [clearTimeout] to
  /// remove an inherited timeout.
  static ProgramOption timeout(Duration duration) =>
      ProgramOption((builder) => builder._timeout = duration);

  /// Clears all registered cancellation factories and any timeout.
  static ProgramOption clearCancellations() => ProgramOption((builder) {
    builder
      .._cancellations.clear()
      .._timeout = null;
  });

  /// Clears the configured timeout without removing cancellation factories.
  static ProgramOption clearTimeout() =>
      ProgramOption((builder) => builder._timeout = null);

  // Message pipeline.

  /// Appends a message filter.
  ///
  /// Filters run in declaration order; each receives the transformed message
  /// from the previous filter and returning `null` drops the message.
  static ProgramOption filter(MessageFilter filter) =>
      ProgramOption((builder) => builder._filters.add(filter));

  /// Clears all inherited and previously declared message filters.
  static ProgramOption clearFilters() =>
      ProgramOption((builder) => builder._filters.clear());

  /// Appends a program interceptor.
  ///
  /// Interceptors keep the existing lifecycle stages and are notified in
  /// declaration order.
  static ProgramOption intercept(ProgramInterceptor interceptor) =>
      ProgramOption((builder) => builder._interceptors.add(interceptor));

  /// Clears all inherited and previously declared interceptors.
  static ProgramOption clearInterceptors() =>
      ProgramOption((builder) => builder._interceptors.clear());

  /// Sets the replay source.
  static ProgramOption replay(ProgramReplay replay) =>
      ProgramOption((builder) => builder._replay = replay);

  /// Clears any replay source.
  static ProgramOption clearReplay() =>
      ProgramOption((builder) => builder._replay = null);

  /// Enables or disables ignoring terminal input while replay is active.
  static ProgramOption blockReplayInput(bool enabled) =>
      ProgramOption((builder) => builder._blockInputWhileReplay = enabled);

  // Providers, diagnostics, environment and agent.

  /// Sets the logical wall-clock provider used for frame ticks and timing.
  static ProgramOption nowProvider(DateTime Function() nowProvider) =>
      ProgramOption((builder) => builder._nowProvider = nowProvider);

  /// Sets the interval at which render metrics are reported to the model.
  static ProgramOption metricsInterval(Duration interval) =>
      ProgramOption((builder) => builder._metricsInterval = interval);

  /// Enables the unified runtime diagnostics subsystem.
  static ProgramOption diagnostics(ProgramDiagnosticsOptions options) =>
      ProgramOption((builder) => builder._diagnostics = options);

  /// Clears the diagnostics configuration.
  static ProgramOption clearDiagnostics() =>
      ProgramOption((builder) => builder._diagnostics = null);

  /// Enables or disables hot reload auto-detection.
  ///
  /// Use [clearHotReload] to return to automatic detection.
  static ProgramOption hotReload(bool enabled) =>
      ProgramOption((builder) => builder._hotReload = enabled);

  /// Clears any explicit hot-reload override (automatic detection).
  static ProgramOption clearHotReload() =>
      ProgramOption((builder) => builder._hotReload = null);

  /// Configures the opt-in agent surface.
  static ProgramOption agent(AgentOptions options) =>
      ProgramOption((builder) => builder._agent = options);

  /// Clears the opt-in agent surface.
  static ProgramOption clearAgent() =>
      ProgramOption((builder) => builder._agent = null);

  /// Sets terminal environment variable entries for the session.
  ///
  /// The list is snapshotted when this option is constructed. Passing `null`
  /// clears the override, equivalent to [clearEnvironment].
  static ProgramOption environment(List<String>? environment) {
    final snapshot = environment == null
        ? null
        : List<String>.unmodifiable(environment);
    return ProgramOption((builder) => builder._environment = snapshot);
  }

  /// Clears any environment override.
  static ProgramOption clearEnvironment() =>
      ProgramOption((builder) => builder._environment = null);
}

/// Temporary accumulator used while resolving [ProgramOption] lists.
///
/// The builder is created fresh for every [ProgramConfig.resolve] call, is
/// passed to option factories in order and is sealed once resolution finishes.
/// Setting-specific mutation stays private to this library; packages extend it
/// by calling [apply] from `ProgramOption.configure` callbacks.
///
/// {@category TUI}
final class ProgramBuilder {
  ProgramBuilder._();

  static const int _maxApplyDepth = 100;

  bool _sealed = false;
  int _applyDepth = 0;

  ScreenMode _screenMode = ScreenMode.fullScreen;
  int _inlineHeight = 4;
  UiAnchor _uiAnchor = UiAnchor.bottom;
  FixedViewport? _fixedViewport;

  MouseMode _mouseMode = MouseMode.none;

  int _fps = 60;
  bool _frameTick = true;
  bool _hideCursor = true;
  bool _bracketedPaste = false;
  Duration _inputTimeout = const Duration(milliseconds: 50);
  bool _catchPanics = true;
  int _maxStackFrames = 10;

  final List<MessageFilter> _filters = [];
  final List<ProgramInterceptor> _interceptors = [];
  ProgramReplay? _replay;
  bool _blockInputWhileReplay = false;

  bool _signalHandlers = true;
  bool _sendInterrupt = true;
  bool _sendSuspendSignal = true;

  String? _startupTitle;
  Stream<List<int>>? _input;
  bool _inputDisabled = false;
  void Function(String)? _output;
  bool _disableRenderer = false;
  bool _ansiCompress = false;
  bool _useUltravioletRenderer = true;
  bool _useUltravioletInputDecoder = true;
  bool? _startupProbes;
  bool _autoProgramStatus = false;
  String? _programStatusApp;
  bool? _hotReload;
  ProgramDiagnosticsOptions? _diagnostics;
  bool _captureOutput = false;

  final List<Future<void> Function()> _cancellations = [];
  Duration? _timeout;

  List<String>? _environment;
  bool _inputTTY = false;
  ({bool useTabs, bool useBackspace})? _movementCapsOverride;
  bool _shutdownSharedStdinOnExit = true;
  Duration _metricsInterval = const Duration(seconds: 1);
  RenderBudgetOptions _renderBudget = const RenderBudgetOptions();
  DateTime Function() _nowProvider = _defaultNowProvider;
  AgentOptions? _agent;

  /// Applies [options] in order to this builder.
  ///
  /// Groups and [ProgramOption.configure] callbacks expand at their declared
  /// position. Throws [StateError] after the builder has been sealed or when
  /// nested application exceeds the recursion guard.
  void apply(Iterable<ProgramOption> options) {
    if (_sealed) {
      throw StateError('Cannot apply ProgramOptions to a sealed builder.');
    }
    if (_applyDepth >= _maxApplyDepth) {
      throw StateError(
        'ProgramOption nesting exceeded the maximum depth of '
        '$_maxApplyDepth.',
      );
    }
    final entries = List<ProgramOption>.of(options);
    _applyDepth++;
    try {
      for (final option in entries) {
        option.apply(this);
      }
    } finally {
      _applyDepth--;
    }
  }

  void _seal() {
    _sealed = true;
  }

  void _selectFullScreen() {
    _screenMode = ScreenMode.fullScreen;
    _inlineHeight = 4;
    _uiAnchor = UiAnchor.bottom;
    _fixedViewport = null;
  }

  void _selectInline({required int height, required UiAnchor anchor}) {
    _screenMode = ScreenMode.inline;
    _inlineHeight = height;
    _uiAnchor = anchor;
    _fixedViewport = null;
  }

  void _selectFixed(FixedViewport viewport) {
    _screenMode = ScreenMode.fixed;
    _inlineHeight = 4;
    _uiAnchor = UiAnchor.bottom;
    _fixedViewport = viewport;
  }
}

/// Validated, immutable settings for one program session.
///
/// Created by [ProgramConfig.resolve] from core defaults, host defaults,
/// package defaults and caller options. Collections are frozen snapshots;
/// mutating a list used to build an option or a config has no effect.
///
/// {@category TUI}
final class ProgramConfig {
  ProgramConfig._({
    required this.screenMode,
    required this.inlineHeight,
    required this.uiAnchor,
    required this.fixedViewport,
    required this.mouseMode,
    required this.fps,
    required this.frameTick,
    required this.hideCursor,
    required this.bracketedPaste,
    required this.inputTimeout,
    required this.catchPanics,
    required this.maxStackFrames,
    required this.filters,
    required this.interceptors,
    required this.replay,
    required this.blockInputWhileReplay,
    required this.signalHandlers,
    required this.sendInterrupt,
    required this.sendSuspendSignal,
    required this.startupTitle,
    required this.input,
    required this.inputDisabled,
    required this.output,
    required this.disableRenderer,
    required this.ansiCompress,
    required this.useUltravioletRenderer,
    required this.useUltravioletInputDecoder,
    required this.startupProbes,
    required this.autoProgramStatus,
    required this.programStatusApp,
    required this.hotReload,
    required this.diagnostics,
    required this.captureOutput,
    required this.cancellations,
    required this.timeout,
    required this.environment,
    required this.inputTTY,
    required this.movementCapsOverride,
    required this.shutdownSharedStdinOnExit,
    required this.metricsInterval,
    required this.renderBudget,
    required this.nowProvider,
    required this.agent,
  });

  /// Resolves options into one validated configuration snapshot.
  ///
  /// Core defaults are the accumulator's initial state. Host defaults are
  /// applied first, then package defaults, then caller [options]. Later
  /// operations win; explicit clear operations and appends are sequential, so
  /// a clear in a default layer removes inherited entries while later appends
  /// are retained.
  static ProgramConfig resolve({
    List<ProgramOption> hostDefaults = const [],
    List<ProgramOption> packageDefaults = const [],
    List<ProgramOption> options = const [],
  }) {
    final builder = ProgramBuilder._();
    builder
      ..apply(hostDefaults)
      ..apply(packageDefaults)
      ..apply(options);
    builder._seal();
    final config = ProgramConfig._fromBuilder(builder);
    config._validate();
    return config;
  }

  static ProgramConfig _fromBuilder(ProgramBuilder builder) => ProgramConfig._(
    screenMode: builder._screenMode,
    inlineHeight: builder._inlineHeight,
    uiAnchor: builder._uiAnchor,
    fixedViewport: builder._fixedViewport,
    mouseMode: builder._mouseMode,
    fps: builder._fps,
    frameTick: builder._frameTick,
    hideCursor: builder._hideCursor,
    bracketedPaste: builder._bracketedPaste,
    inputTimeout: builder._inputTimeout,
    catchPanics: builder._catchPanics,
    maxStackFrames: builder._maxStackFrames,
    filters: List<MessageFilter>.unmodifiable(builder._filters),
    interceptors: List<ProgramInterceptor>.unmodifiable(builder._interceptors),
    replay: builder._replay,
    blockInputWhileReplay: builder._blockInputWhileReplay,
    signalHandlers: builder._signalHandlers,
    sendInterrupt: builder._sendInterrupt,
    sendSuspendSignal: builder._sendSuspendSignal,
    startupTitle: builder._startupTitle,
    input: builder._input,
    inputDisabled: builder._inputDisabled,
    output: builder._output,
    disableRenderer: builder._disableRenderer,
    ansiCompress: builder._ansiCompress,
    useUltravioletRenderer: builder._useUltravioletRenderer,
    useUltravioletInputDecoder: builder._useUltravioletInputDecoder,
    startupProbes: builder._startupProbes,
    autoProgramStatus: builder._autoProgramStatus,
    programStatusApp: builder._programStatusApp,
    hotReload: builder._hotReload,
    diagnostics: builder._diagnostics,
    captureOutput: builder._captureOutput,
    cancellations: List<Future<void> Function()>.unmodifiable(
      builder._cancellations,
    ),
    timeout: builder._timeout,
    environment: builder._environment == null
        ? null
        : List<String>.unmodifiable(builder._environment!),
    inputTTY: builder._inputTTY,
    movementCapsOverride: builder._movementCapsOverride,
    shutdownSharedStdinOnExit: builder._shutdownSharedStdinOnExit,
    metricsInterval: builder._metricsInterval,
    renderBudget: builder._renderBudget,
    nowProvider: builder._nowProvider,
    agent: builder._agent,
  );

  /// Effective screen mode (resolves the legacy `altScreen` flag).
  final ScreenMode screenMode;

  /// Compatibility view of [screenMode] for the legacy `altScreen` field.
  bool get altScreen => screenMode == ScreenMode.fullScreen;

  /// Inline UI height in rows.
  final int inlineHeight;

  /// Anchor edge for the inline UI region.
  final UiAnchor uiAnchor;

  /// Fixed screen rectangle when [screenMode] is [ScreenMode.fixed].
  final FixedViewport? fixedViewport;

  /// Effective mouse tracking mode (resolves the legacy `mouse` flag).
  final MouseMode mouseMode;

  /// Compatibility view of [mouseMode] for the legacy `mouse` field.
  bool get mouse => mouseMode != MouseMode.none;

  /// Maximum frames per second for rendering (1-120).
  final int fps;

  /// Whether automatic frame ticks are enabled.
  ///
  /// Transitional field mirroring the current runtime; v1 replaces it with
  /// demand-driven ticking.
  final bool frameTick;

  /// Whether the cursor is hidden while running.
  final bool hideCursor;

  /// Whether bracketed paste mode is enabled.
  final bool bracketedPaste;

  /// Timeout for flushing incomplete escape sequences.
  final Duration inputTimeout;

  /// Whether panics are caught and terminal state restored.
  final bool catchPanics;

  /// Maximum stack frames printed on panic.
  final int maxStackFrames;

  /// Ordered message filters (unmodifiable).
  final List<MessageFilter> filters;

  /// Ordered program interceptors (unmodifiable).
  final List<ProgramInterceptor> interceptors;

  /// Optional replay source.
  final ProgramReplay? replay;

  /// Whether terminal input is ignored while replay is active.
  final bool blockInputWhileReplay;

  /// Whether signal handlers are installed.
  final bool signalHandlers;

  /// Whether Ctrl+C/SIGINT produces an InterruptMsg.
  final bool sendInterrupt;

  /// Whether SuspendMsg sends SIGTSTP.
  final bool sendSuspendSignal;

  /// Optional startup window title.
  final String? startupTitle;

  /// Optional custom input stream.
  final Stream<List<int>>? input;

  /// Whether the program must not subscribe to any input source.
  final bool inputDisabled;

  /// Optional custom output writer callback.
  final void Function(String)? output;

  /// Whether rendering is disabled.
  final bool disableRenderer;

  /// Whether ANSI compression is enabled.
  final bool ansiCompress;

  /// Whether the Ultraviolet-inspired renderer is selected.
  ///
  /// Mirrored for host bindings and lossless migration; the renderer choice
  /// remains a host concern until parity tests justify retiring it.
  final bool useUltravioletRenderer;

  /// Whether the Ultraviolet input decoder is selected.
  ///
  /// Mirrored for host bindings and lossless migration.
  final bool useUltravioletInputDecoder;

  /// Explicit startup-probe override; `null` means terminal-driven auto.
  final bool? startupProbes;

  /// Whether automatic OSC 7501 lifecycle reporting is enabled.
  final bool autoProgramStatus;

  /// Optional stable app id for automatic lifecycle reports.
  final String? programStatusApp;

  /// Explicit hot-reload override; `null` means automatic detection.
  final bool? hotReload;

  /// Optional diagnostics subsystem configuration.
  final ProgramDiagnosticsOptions? diagnostics;

  /// Whether `print()` capture inside the program zone is enabled.
  final bool captureOutput;

  /// Ordered cancellation factories (unmodifiable).
  final List<Future<void> Function()> cancellations;

  /// Optional timeout cancellation source.
  final Duration? timeout;

  /// Optional terminal environment override (unmodifiable snapshot).
  final List<String>? environment;

  /// Whether the host should prefer the controlling TTY.
  ///
  /// Mirrored for host bindings; TTY selection belongs to the host.
  final bool inputTTY;

  /// Optional terminal movement capability override.
  ///
  /// Mirrored for host bindings and lossless migration.
  final ({bool useTabs, bool useBackspace})? movementCapsOverride;

  /// Whether the host should shut down the shared stdin broadcast on exit.
  ///
  /// Mirrored for host bindings; shared stdin ownership belongs to the host.
  final bool shutdownSharedStdinOnExit;

  /// Interval at which render metrics are reported; `Duration.zero` disables
  /// them.
  final Duration metricsInterval;

  /// Budget-aware render degradation configuration.
  final RenderBudgetOptions renderBudget;

  /// Logical wall-clock provider used for ticks and input timing.
  final DateTime Function() nowProvider;

  /// Optional opt-in agent surface configuration.
  final AgentOptions? agent;

  void _validate() {
    if (fps < 1 || fps > 120) {
      throw ArgumentError.value(fps, 'fps', 'Must be between 1 and 120');
    }
    if (inlineHeight < 1) {
      throw ArgumentError.value(
        inlineHeight,
        'inlineHeight',
        'Must be at least 1',
      );
    }
    final viewport = fixedViewport;
    if (screenMode == ScreenMode.fixed && viewport == null) {
      throw ArgumentError.value(
        null,
        'fixedViewport',
        'Required when screenMode is ScreenMode.fixed',
      );
    }
    if (viewport != null) {
      if (viewport.x < 0) {
        throw ArgumentError.value(
          viewport.x,
          'fixedViewport.x',
          'Must be at least 0',
        );
      }
      if (viewport.y < 0) {
        throw ArgumentError.value(
          viewport.y,
          'fixedViewport.y',
          'Must be at least 0',
        );
      }
      if (viewport.width < 1) {
        throw ArgumentError.value(
          viewport.width,
          'fixedViewport.width',
          'Must be at least 1',
        );
      }
      if (viewport.height < 1) {
        throw ArgumentError.value(
          viewport.height,
          'fixedViewport.height',
          'Must be at least 1',
        );
      }
    }
    _validateNonNegativeDuration(inputTimeout, 'inputTimeout');
    _validateNonNegativeDuration(metricsInterval, 'metricsInterval');
    final timeoutValue = timeout;
    if (timeoutValue != null) {
      _validateNonNegativeDuration(timeoutValue, 'timeout');
    }
    final budget = renderBudget;
    if (budget.overBudgetFrames < 1) {
      throw ArgumentError.value(
        budget.overBudgetFrames,
        'renderBudget.overBudgetFrames',
        'Must be at least 1',
      );
    }
    if (budget.recoveryFrames < 1) {
      throw ArgumentError.value(
        budget.recoveryFrames,
        'renderBudget.recoveryFrames',
        'Must be at least 1',
      );
    }
    final frameBudget = budget.frameBudget;
    if (frameBudget != null) {
      _validateNonNegativeDuration(frameBudget, 'renderBudget.frameBudget');
    }
  }

  static void _validateNonNegativeDuration(Duration value, String name) {
    if (value.isNegative) {
      throw ArgumentError.value(value, name, 'Must not be negative: $value');
    }
  }

  /// TEMPORARY migration bridge for Stage 3.
  ///
  /// Translates this resolved snapshot back into the legacy
  /// [ProgramOptions] shape so the runtime can be routed through the resolver
  /// before it consumes [ProgramConfig] directly. Do not use in new code;
  /// this method disappears with [ProgramOptions] in the v1 cleanup.
  ///
  /// Multiple filters and interceptors are composed into single legacy
  /// values. `.noInput()` is approximated with an empty input stream because
  /// legacy [ProgramOptions] has no explicit no-input flag. Cancellation is
  /// owned by the runtime ([ProgramConfig.cancellations] and
  /// [ProgramConfig.timeout]); this bridge never invokes factories and leaves
  /// `cancelSignal` unset.
  @internal
  ProgramOptions toProgramOptions() {
    return ProgramOptions(
      altScreen: altScreen,
      screenMode: screenMode,
      inlineHeight: inlineHeight,
      uiAnchor: uiAnchor,
      fixedViewport: fixedViewport,
      mouse: mouse,
      mouseMode: mouseMode,
      fps: fps,
      frameTick: frameTick,
      hideCursor: hideCursor,
      bracketedPaste: bracketedPaste,
      inputTimeout: inputTimeout,
      catchPanics: catchPanics,
      maxStackFrames: maxStackFrames,
      filter: _legacyFilter(),
      interceptor: _legacyInterceptor(),
      replay: replay,
      blockInputWhileReplay: blockInputWhileReplay,
      signalHandlers: signalHandlers,
      sendInterrupt: sendInterrupt,
      sendSuspendSignal: sendSuspendSignal,
      startupTitle: startupTitle,
      input: inputDisabled ? const Stream<List<int>>.empty() : input,
      output: output,
      disableRenderer: disableRenderer,
      ansiCompress: ansiCompress,
      useUltravioletRenderer: useUltravioletRenderer,
      useUltravioletInputDecoder: useUltravioletInputDecoder,
      startupProbes: startupProbes,
      autoProgramStatus: autoProgramStatus,
      programStatusApp: programStatusApp,
      hotReload: hotReload,
      diagnostics: diagnostics,
      captureOutput: captureOutput,
      cancelSignal: null,
      environment: environment,
      inputTTY: inputTTY,
      movementCapsOverride: movementCapsOverride,
      shutdownSharedStdinOnExit: shutdownSharedStdinOnExit,
      metricsInterval: metricsInterval,
      renderBudget: renderBudget,
      nowProvider: nowProvider,
      agent: agent,
    );
  }

  MessageFilter? _legacyFilter() {
    final chain = filters;
    if (chain.isEmpty) return null;
    if (chain.length == 1) return chain.first;
    return (model, msg) {
      Msg? current = msg;
      for (final filter in chain) {
        current = filter(model, current!);
        if (current == null) return null;
      }
      return current;
    };
  }

  ProgramInterceptor? _legacyInterceptor() {
    final chain = interceptors;
    if (chain.isEmpty) return null;
    if (chain.length == 1) return chain.first;
    return _LegacyCompositeInterceptor(chain);
  }
}

/// TEMPORARY migration bridge for Stage 3.
///
/// Translates the legacy [ProgramOptions] shape into the same [ProgramConfig]
/// the runtime reads, so both launch paths converge on one resolved snapshot.
/// Filters and interceptors become one-element chains; `cancelSignal` becomes
/// a cancellation factory invoked once by the runtime at its registration
/// point (errors follow the program panic policy).
///
/// When [base] and [hostInput] are supplied (resolver path through a legacy
/// host binding), fields that the legacy host options cannot represent are
/// carried over from [base] unless the host changed the corresponding legacy
/// field: multiple filters/interceptors, cancellation factories/timeout and
/// the explicit no-input state.
@internal
ProgramConfig programConfigFromLegacyOptions(
  ProgramOptions options, {
  ProgramConfig? base,
  ProgramOptions? hostInput,
}) {
  final retainCollections = base != null && hostInput != null;
  final builder = ProgramBuilder._();
  builder
    .._screenMode = options.effectiveScreenMode
    .._inlineHeight = options.inlineHeight
    .._uiAnchor = options.uiAnchor
    .._fixedViewport = options.fixedViewport
    .._mouseMode = _effectiveLegacyMouseMode(options)
    .._fps = options.fps
    .._frameTick = options.frameTick
    .._hideCursor = options.hideCursor
    .._bracketedPaste = options.bracketedPaste
    .._inputTimeout = options.inputTimeout
    .._catchPanics = options.catchPanics
    .._maxStackFrames = options.maxStackFrames
    .._replay = options.replay
    .._blockInputWhileReplay = options.blockInputWhileReplay
    .._signalHandlers = options.signalHandlers
    .._sendInterrupt = options.sendInterrupt
    .._sendSuspendSignal = options.sendSuspendSignal
    .._startupTitle = options.startupTitle
    .._output = options.output
    .._disableRenderer = options.disableRenderer
    .._ansiCompress = options.ansiCompress
    .._useUltravioletRenderer = options.useUltravioletRenderer
    .._useUltravioletInputDecoder = options.useUltravioletInputDecoder
    .._startupProbes = options.startupProbes
    .._autoProgramStatus = options.autoProgramStatus
    .._programStatusApp = options.programStatusApp
    .._hotReload = options.hotReload
    .._diagnostics = options.diagnostics
    .._captureOutput = options.captureOutput
    .._environment = options.environment == null
        ? null
        : List<String>.unmodifiable(options.environment!)
    .._inputTTY = options.inputTTY
    .._movementCapsOverride = options.movementCapsOverride
    .._shutdownSharedStdinOnExit = options.shutdownSharedStdinOnExit
    .._metricsInterval = options.metricsInterval
    .._renderBudget = options.renderBudget
    .._nowProvider = options.nowProvider
    .._agent = options.agent;

  if (retainCollections && identical(options.filter, hostInput.filter)) {
    builder._filters.addAll(base.filters);
  } else if (options.filter case final filter?) {
    builder._filters.add(filter);
  }

  if (retainCollections &&
      identical(options.interceptor, hostInput.interceptor)) {
    builder._interceptors.addAll(base.interceptors);
  } else if (options.interceptor case final interceptor?) {
    builder._interceptors.add(interceptor);
  }

  if (retainCollections) {
    builder._cancellations.addAll(base.cancellations);
    builder._timeout = base.timeout;
  }
  if (options.cancelSignal case final signal?) {
    builder._cancellations.add(() => signal);
  }

  if (retainCollections && identical(options.input, hostInput.input)) {
    builder
      .._input = base.input
      .._inputDisabled = base.inputDisabled;
  } else {
    // Legacy options without a custom stream fall back to terminal input.
    builder
      .._input = options.input
      .._inputDisabled = false;
  }

  final config = ProgramConfig._fromBuilder(builder);
  config._validate();
  return config;
}

MouseMode _effectiveLegacyMouseMode(ProgramOptions options) {
  if (options.mouseMode != MouseMode.none) return options.mouseMode;
  return options.mouse ? MouseMode.cellMotion : MouseMode.none;
}

/// TEMPORARY migration helper for Stage 3.
///
/// Returns a copy of [config] with [catchPanics] replaced. Used by the debug
/// launcher to apply its forced `catchPanics: false` preset after host
/// resolution without losing the rest of the resolved snapshot.
@internal
ProgramConfig programConfigWithCatchPanics(
  ProgramConfig config,
  bool catchPanics,
) {
  return ProgramConfig._(
    screenMode: config.screenMode,
    inlineHeight: config.inlineHeight,
    uiAnchor: config.uiAnchor,
    fixedViewport: config.fixedViewport,
    mouseMode: config.mouseMode,
    fps: config.fps,
    frameTick: config.frameTick,
    hideCursor: config.hideCursor,
    bracketedPaste: config.bracketedPaste,
    inputTimeout: config.inputTimeout,
    catchPanics: catchPanics,
    maxStackFrames: config.maxStackFrames,
    filters: config.filters,
    interceptors: config.interceptors,
    replay: config.replay,
    blockInputWhileReplay: config.blockInputWhileReplay,
    signalHandlers: config.signalHandlers,
    sendInterrupt: config.sendInterrupt,
    sendSuspendSignal: config.sendSuspendSignal,
    startupTitle: config.startupTitle,
    input: config.input,
    inputDisabled: config.inputDisabled,
    output: config.output,
    disableRenderer: config.disableRenderer,
    ansiCompress: config.ansiCompress,
    useUltravioletRenderer: config.useUltravioletRenderer,
    useUltravioletInputDecoder: config.useUltravioletInputDecoder,
    startupProbes: config.startupProbes,
    autoProgramStatus: config.autoProgramStatus,
    programStatusApp: config.programStatusApp,
    hotReload: config.hotReload,
    diagnostics: config.diagnostics,
    captureOutput: config.captureOutput,
    cancellations: config.cancellations,
    timeout: config.timeout,
    environment: config.environment,
    inputTTY: config.inputTTY,
    movementCapsOverride: config.movementCapsOverride,
    shutdownSharedStdinOnExit: config.shutdownSharedStdinOnExit,
    metricsInterval: config.metricsInterval,
    renderBudget: config.renderBudget,
    nowProvider: config.nowProvider,
    agent: config.agent,
  );
}

/// Temporary adapter composing multiple interceptors for [toProgramOptions].
final class _LegacyCompositeInterceptor extends ProgramInterceptor {
  _LegacyCompositeInterceptor(this._interceptors);

  final List<ProgramInterceptor> _interceptors;

  @override
  bool get wantsNativeFrames =>
      _interceptors.any((interceptor) => interceptor.wantsNativeFrames);

  @override
  void onStart(void Function(Msg msg) send) {
    for (final interceptor in _interceptors) {
      interceptor.onStart(send);
    }
  }

  @override
  Msg? onSend(Msg msg) {
    Msg? current = msg;
    for (final interceptor in _interceptors) {
      current = interceptor.onSend(current!);
      if (current == null) return null;
    }
    return current;
  }

  @override
  void onProcessed(Msg msg, Duration elapsed) {
    for (final interceptor in _interceptors) {
      interceptor.onProcessed(msg, elapsed);
    }
  }

  @override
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
  }) {
    for (final interceptor in _interceptors) {
      final wantsFrames = interceptor.wantsNativeFrames;
      interceptor.onRendered(
        renderGeneration: renderGeneration,
        view: view,
        degradationLevel: degradationLevel,
        renderDuration: renderDuration,
        width: width,
        height: height,
        nativeFrame: wantsFrames ? nativeFrame : null,
        nativeDelta: wantsFrames ? nativeDelta : null,
        nativeCellDelta: wantsFrames ? nativeCellDelta : null,
        nativeSpanDelta: wantsFrames ? nativeSpanDelta : null,
      );
    }
  }

  @override
  void onStop() {
    for (final interceptor in _interceptors) {
      interceptor.onStop();
    }
  }
}
