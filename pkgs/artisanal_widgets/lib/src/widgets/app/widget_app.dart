/// WidgetApp integrates widgets with the TUI program loop.
library;

export '../selection/selection.dart'
    show GlobalSelectionScope, TextSelectionMode;

import 'dart:async';
import 'dart:collection';
import 'dart:developer' as dev;

import 'package:artisanal/runtime.dart'
    show
        BackgroundColorMsg,
        CapabilityMsg,
        CellSizeMsg,
        Cmd,
        ColorProfileMsg,
        ColorSchemeMsg,
        DegradationLevel,
        EveryCmd,
        KeyboardEnhancementsMsg,
        RenderBudgetMsg,
        FrameTickModel,
        FrameTickMsg,
        HitTestMouseMsg,
        InterruptMsg,
        KeyMsg,
        Model,
        ModeReportMsg,
        MouseAction,
        MouseButton,
        MouseMsg,
        Msg,
        ParallelCmd,
        PrimaryDeviceAttributesMsg,
        ReassemblableModel,
        RenderMetrics,
        RenderMetricsModel,
        RenderMetricsMsg,
        TerminalVersionMsg,
        TraceTag,
        StreamCmd,
        TuiTrace,
        View,
        WindowPixelSizeMsg,
        WindowSizeMsg,
        ProgramDiagnosticsMetrics;
import 'package:artisanal/uv.dart'
    show
        PrimaryDeviceAttributesEvent,
        TerminalCapabilities,
        TerminalVersionEvent;
import 'package:artisanal/style.dart'
    show AdaptiveColor, Color, Colors, CompleteAdaptiveColor, Style;
import 'package:artisanal/terminal.dart' show KeyType;

import '../core/element.dart'
    show
        BuildOwner,
        Element,
        ElementTree,
        HitTestElementEntry,
        RenderObjectElement,
        StatefulElement;
import '../core/framework.dart'
    show BuildContext, State, StatefulWidget, StatelessWidget;
import '../focus/focus.dart' show FocusScope;
import '../layout/geometry.dart' show BoxConstraints, Size;
import '../layout/column.dart' show Column;
import '../layout/expanded.dart' show Expanded;
import '../layout/gesture_detector.dart' show GestureDetector;
import '../layout/image.dart' show ImageAutoMode, withImageAutoConfiguration;
import '../layout/text.dart' show Text;
import '../input/input_widgets.dart'
    show TextArea, TextField, blurFocusedTextInput, hasFocusedTextInput;
import '../rendering/render_layout.dart' show RenderText;
import '../scroll/scroll_widgets.dart'
    show RenderScrollbar, SingleChildScrollView, VirtualListView;
import '../selection/selection.dart'
    show
        GlobalSelectionScope,
        RenderSelectableText,
        SelectionController,
        TextSelectionMode,
        applyGlobalSelectionHighlighting,
        resolveSelectionHighlightStyleForTree,
        selectionAreaShadowsElement,
        selectionPointHitsText,
        syncGlobalSelectionParticipants;
import '../core/key.dart';
import '../core/mouse_input_claim.dart' show MouseInputClaimant;
import '../media/media_query.dart' show MediaQuery, MediaQueryData;
import '../core/widget.dart';
import '../components/button.dart' show Button;
import '../components/component_style.dart' show CmdCallback;
import '../components/debug_overlay.dart' show DebugOverlay, PerformanceOverlay;
import '../theme/theme.dart' show isDarkBackgroundFromHex;
import 'performance.dart';
import 'render_metrics_provider.dart';

const int _widgetRenderTraceThresholdUs = 5000;

enum _GlobalPressDecision { consumed, cleared, notHandled }

/// Runs a widget tree using an element hierarchy.
///
class WidgetApp
    implements Model, FrameTickModel, RenderMetricsModel, ReassemblableModel {
  WidgetApp(
    this.root, {
    this.backgroundColor,
    this.backgroundColorBuilder,
    this._imageAutoMode = ImageAutoMode.environment,
    TerminalCapabilities? initialImageCapabilities,
    int? initialImageCellPixelWidth,
    int? initialImageCellPixelHeight,
    this.useHitTesting = true,
    this.handleFrameTick = false,
    bool disableAnimations = false,
    bool initialHasDarkBackground = true,
    this.enableRenderMetrics = true,
    this.enableRenderMetricsInjection = true,
    TextSelectionMode textSelectionMode = TextSelectionMode.scopedOnly,
    this.copySelectionOnRelease = false,
    this.nowProvider,
    bool debugRebuilds = false,
  }) : _textSelectionMode = textSelectionMode,
       _disableAnimations = disableAnimations,
       _hasDarkBackground = initialHasDarkBackground,
       _globalSelectionController =
           textSelectionMode == TextSelectionMode.global
           ? SelectionController(nowProvider: nowProvider)
           : null,
       _mediaQueryData = MediaQueryData(
         size: Size.zero,
         disableAnimations: disableAnimations,
         hasDarkBackground: initialHasDarkBackground,
       ),
       _sessionImageCapabilities =
           initialImageCapabilities ?? TerminalCapabilities(),
       _sessionImageCellPixelWidth = initialImageCellPixelWidth,
       _sessionImageCellPixelHeight = initialImageCellPixelHeight,
       _metricsHolder = RenderMetricsHolder() {
    _tree = ElementTree(
      _MediaQueryHost(
        key: _mediaQueryKey,
        data: _mediaQueryData,
        metricsHolder: _metricsHolder,
        selectionController: _globalSelectionController,
        selectionMode: textSelectionMode,
        child: root,
      ),
      owner: BuildOwner(debugRebuilds: debugRebuilds),
    );
    _globalSelectionController?.addListener(_handleGlobalSelectionChanged);
  }

  Widget root;

  Widget? _savedRootBeforeError;
  bool _fatalRenderFailure = false;

  /// Optional terminal background color.
  ///
  /// When set, [view] returns a [View] object with this color as the
  /// terminal-level background (OSC 11). This fills the entire terminal
  /// window — including any cells that the widget tree does not explicitly
  /// paint — eliminating edge gaps around the UI.
  final Color? backgroundColor;

  /// Optional callback to resolve terminal background color at render time.
  ///
  /// Receives the app's current dark-background state. This is useful when
  /// the app theme can change dynamically (for example via an in-app theme
  /// picker). If provided, this value takes precedence over
  /// [backgroundColor] and is applied to the returned [View] each frame.
  final Color? Function(bool hasDarkBackground)? backgroundColorBuilder;

  ImageAutoMode get imageAutoMode => _imageAutoMode;
  ImageAutoMode _imageAutoMode;

  set imageAutoMode(ImageAutoMode value) {
    if (_imageAutoMode == value) return;
    _imageAutoMode = value;
    _cachedView = null;
    _cachedViewObject = null;
    _dirty = true;
  }

  /// When `true` (the default), mouse events are dispatched via render-tree
  /// hit-testing instead of zone scanning. Set to `false` to fall back to
  /// zone-based dispatch.
  final bool useHitTesting;

  final bool handleFrameTick;

  bool _disableAnimations;

  /// Whether decorative animations are disabled app-wide.
  ///
  /// Defaults to `false`. When `true`, one-shot animations complete
  /// immediately at their target and repeating animations freeze at their
  /// current frame; see `MediaQueryData.disableAnimations`. Subtrees can
  /// further restrict motion with `MotionScope`, but cannot re-enable motion
  /// an ancestor disabled. Changing this at runtime rebuilds the media
  /// scope so live animations pick up the new policy.
  bool get disableAnimations => _disableAnimations;

  set disableAnimations(bool value) {
    if (_disableAnimations == value) return;
    _disableAnimations = value;
    _mediaQueryData = _mediaQueryData.copyWith(disableAnimations: value);
    _updateHostTree();
    _dirty = true;
    _cachedView = null;
    _cachedViewObject = null;
  }

  bool _hasDarkBackground;

  /// Whether the terminal background is dark.
  ///
  /// Brightness is app-instance state: it starts from
  /// `initialHasDarkBackground` and is updated by terminal background and
  /// color-scheme reports. It flows to widgets through [MediaQueryData]
  /// and [ThemeScope]; changing it rebuilds the media scope.
  bool get hasDarkBackground => _hasDarkBackground;

  set hasDarkBackground(bool value) {
    if (_hasDarkBackground == value) return;
    _hasDarkBackground = value;
    _mediaQueryData = _mediaQueryData.copyWith(hasDarkBackground: value);
    _updateHostTree();
    _dirty = true;
    _cachedView = null;
    _cachedViewObject = null;
  }

  /// Whether to opt into the TUI runtime's [RenderMetricsMsg] stream.
  /// When `true` (the default), the runtime starts a periodic timer that
  /// sends real renderer metrics (FPS, frame times, render durations).
  final bool enableRenderMetrics;

  /// Whether to listen to [RenderMetricsInjector] updates.
  ///
  /// When `true` (the default), custom metrics can be injected globally from
  /// anywhere via [RenderMetricsInjector.instance].
  final bool enableRenderMetricsInjection;

  TextSelectionMode _textSelectionMode;

  /// How text selection is wired up for this app.
  ///
  /// Defaults to [TextSelectionMode.scopedOnly], preserving the existing
  /// widget-scoped selection surfaces. Set to [TextSelectionMode.global] to
  /// enable app-wide cell drag selection across all text renderables.
  ///
  /// Changing this at runtime clears any active global selection and
  /// rebuilds the selection scope for the tree.
  TextSelectionMode get textSelectionMode => _textSelectionMode;

  set textSelectionMode(TextSelectionMode mode) {
    if (_textSelectionMode == mode) return;
    _textSelectionMode = mode;
    final previous = _globalSelectionController;
    if (mode == TextSelectionMode.global) {
      final controller = SelectionController(nowProvider: nowProvider);
      _globalSelectionController = controller;
      controller.addListener(_handleGlobalSelectionChanged);
    } else if (previous != null) {
      _globalSelectionController = null;
      previous.removeListener(_handleGlobalSelectionChanged);
      _globalSelectionParticipants.clear();
      if (_globalDragActive) {
        _globalDragActive = false;
        _globalCancelledReleasePending = true;
      }
      previous.clearSelection();
    }
    _updateHostTree();
    _dirty = true;
    _selectionOverlayDirty = true;
    _cachedView = null;
    _cachedViewObject = null;
  }

  /// Whether a global drag release copies the selected text to the clipboard.
  ///
  /// Defaults to `false`; apps opt into OpenTUI-style copy-on-release.
  final bool copySelectionOnRelease;

  /// Optional logical clock used for multi-click selection timing.
  final DateTime Function()? nowProvider;

  SelectionController? _globalSelectionController;
  final Set<Object> _globalSelectionParticipants = <Object>{};
  bool _globalDragActive = false;
  bool _globalCancelledReleasePending = false;
  bool _selectionOverlayDirty = false;

  /// The app-owned [SelectionController] in global selection mode, or `null`.
  SelectionController? get globalSelectionController =>
      _globalSelectionController;

  /// The text selected by the app-wide global selection, or `''`.
  String get globalSelectedText =>
      _globalSelectionController?.getSelectedRegisteredText() ?? '';

  /// Clears the app-wide global selection.
  void clearGlobalSelection() {
    _globalSelectionController?.clearSelection();
  }

  late final ElementTree _tree;
  bool _disposed = false;
  static const Key _mediaQueryKey = ValueKey<String>('_media_query_host');
  MediaQueryData _mediaQueryData;
  String? _cachedView;

  /// The last object returned by [view()] — either a [String] or a [View].
  /// Cached so that [Program._render()] can use `identical()` to skip the
  /// renderer pipeline when nothing changed.
  Object? _cachedViewObject;
  Color? _cachedBackgroundColor;
  DegradationLevel _degradationLevel = DegradationLevel.full;
  bool _dirty = true;

  /// Mutable holder written to by WidgetApp, read by [RenderMetricsProvider].
  final RenderMetricsHolder _metricsHolder;
  final TerminalCapabilities _sessionImageCapabilities;
  int? _sessionImageCellPixelWidth;
  int? _sessionImageCellPixelHeight;
  int? _windowPixelWidth;
  int? _windowPixelHeight;
  int? _windowCellWidth;
  int? _windowCellHeight;

  /// Latest runtime-level render metrics received from [RenderMetricsMsg].
  RenderMetrics? _latestRenderMetrics;
  final Set<StatefulElement> _lastMouseMotionTargets = <StatefulElement>{};

  final Stopwatch _latencyClock = Stopwatch()..start();
  final ListQueue<int> _pendingKeyTimestampsUs = ListQueue<int>();
  final List<int> _keyRenderLatencyUs = <int>[];
  static const int _maxPendingKeySamples = 512;
  static const int _maxKeyRenderSamples = 240;

  /// Releases the mounted widget tree and all resources owned by this app.
  ///
  /// [WidgetApp] owns its element tree, even though the [Program] runtime
  /// deliberately has no knowledge of widget lifecycle. This method is safe
  /// to call more than once, which lets app-specific runners and test
  /// harnesses use the same teardown path.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _globalSelectionController?.removeListener(_handleGlobalSelectionChanged);
    _globalSelectionParticipants.clear();
    _globalDragActive = false;
    _tree.unmount();
    _cachedView = null;
    _cachedViewObject = null;
    _cachedBackgroundColor = null;
    _savedRootBeforeError = null;
    _lastMouseMotionTargets.clear();
    _latestRenderMetrics = null;
    _dirty = false;
  }

  @override
  bool get wantsFrameTicks => handleFrameTick;

  @override
  bool get wantsRenderMetrics => enableRenderMetrics;

  /// The most recent [RenderMetrics] from the TUI runtime, or `null` if
  /// none has been received yet.
  RenderMetrics? get latestRenderMetrics => _latestRenderMetrics;

  /// Returns a combined snapshot of runtime and widget-level performance data.
  PerformanceMetricsSnapshot get performanceSnapshot {
    return _tree.owner.performanceSnapshot(_latestRenderMetrics);
  }

  /// Registers a callback that fires after each widget frame with timing data.
  void addFrameTimingCallback(WidgetFrameTimingCallback callback) {
    _tree.owner.addFrameTimingCallback(callback);
  }

  /// Removes a previously registered frame timing callback.
  void removeFrameTimingCallback(WidgetFrameTimingCallback callback) {
    _tree.owner.removeFrameTimingCallback(callback);
  }

  @override
  Cmd? init() {
    final cmds = <Cmd>[
      Cmd.requestBackgroundColorReport(),
      Cmd.requestWindowPixelSizeReport(),
      Cmd.requestCellSizeReport(),
    ];
    if (_imageAutoMode == ImageAutoMode.sessionCapabilities) {
      cmds.add(Cmd.requestPrimaryDeviceAttributesReport());
      cmds.add(Cmd.requestTerminalVersionReport());
    }

    if (enableRenderMetricsInjection) {
      cmds.add(
        Cmd.listen<RenderMetricsInjection>(
          RenderMetricsInjector.instance.stream,
          onData: (injection) => _RenderMetricsInjectionMsg(injection),
        ),
      );
    }

    // Layout-aware and lazy children can mount after update() has returned.
    // Forward their pending initialization through the normal command loop.
    final mountSignals = StreamController<void>();
    void notifyMount() => mountSignals.add(null);
    mountSignals.onListen = () {
      _tree.owner.onMountInitDuringFrame = notifyMount;
    };
    mountSignals.onCancel = () {
      if (identical(_tree.owner.onMountInitDuringFrame, notifyMount)) {
        _tree.owner.onMountInitDuringFrame = null;
      }
      unawaited(mountSignals.close());
    };
    cmds.add(
      Cmd.listen<void>(
        mountSignals.stream,
        onData: (_) => const _MountInitReadyMsg(),
      ),
    );

    final deferredCommandSignals = StreamController<void>();
    void notifyDeferredCommand() => deferredCommandSignals.add(null);
    deferredCommandSignals.onListen = () {
      _tree.owner.setDeferredCommandCallback(notifyDeferredCommand);
    };
    deferredCommandSignals.onCancel = () {
      _tree.owner.setDeferredCommandCallback(null);
      unawaited(deferredCommandSignals.close());
    };
    cmds.add(
      Cmd.listen<void>(
        deferredCommandSignals.stream,
        onData: (_) => const _DeferredCommandReadyMsg(),
      ),
    );

    final buildSignals = StreamController<void>();
    var buildSignalPending = false;
    void notifyBuild() {
      if (buildSignalPending) return;
      buildSignalPending = true;
      buildSignals.add(null);
    }

    buildSignals.onListen = () {
      _tree.owner.onBuildScheduled = notifyBuild;
      if (_tree.hasDirty) notifyBuild();
    };
    buildSignals.onCancel = () {
      _tree.owner.onBuildScheduled = null;
      unawaited(buildSignals.close());
    };
    cmds.add(
      Cmd.listen<void>(
        buildSignals.stream,
        onData: (_) {
          buildSignalPending = false;
          return const _BuildReadyMsg();
        },
      ),
    );

    final initCmd = _tree.collectHandleInit();
    if (initCmd != null) cmds.add(initCmd);
    return ParallelCmd(cmds);
  }

  Cmd? _coalesceCommands(List<Cmd> cmds) {
    if (cmds.isEmpty) return null;
    if (cmds.length == 1) return cmds.first;
    final hasRuntimeManaged = cmds.any(
      (cmd) => cmd is ParallelCmd || cmd is EveryCmd || cmd is StreamCmd,
    );
    return hasRuntimeManaged ? ParallelCmd(cmds) : Cmd.batch(cmds);
  }

  bool _updateSessionImageCapabilities(Msg msg) {
    return switch (msg) {
      PrimaryDeviceAttributesMsg(:final attrs) =>
        _sessionImageCapabilities.updateFromEvent(
          PrimaryDeviceAttributesEvent(attrs),
        ),
      TerminalVersionMsg(:final version) =>
        _sessionImageCapabilities.updateFromEvent(
          TerminalVersionEvent(version),
        ),
      _ => false,
    };
  }

  bool _updateSessionImageCellPixels(Msg msg) {
    return switch (msg) {
      CellSizeMsg(:final width, :final height) => _setSessionImageCellPixels(
        width,
        height,
      ),
      WindowPixelSizeMsg(:final width, :final height) => _updateWindowPixelSize(
        width,
        height,
      ),
      WindowSizeMsg(:final width, :final height) => _updateWindowCellSize(
        width,
        height,
      ),
      _ => false,
    };
  }

  bool _updateWindowPixelSize(int width, int height) {
    _windowPixelWidth = width > 0 ? width : null;
    _windowPixelHeight = height > 0 ? height : null;
    return _deriveSessionImageCellPixelsFromWindowMetrics();
  }

  bool _updateWindowCellSize(int width, int height) {
    _windowCellWidth = width > 0 ? width : null;
    _windowCellHeight = height > 0 ? height : null;
    return _deriveSessionImageCellPixelsFromWindowMetrics();
  }

  bool _deriveSessionImageCellPixelsFromWindowMetrics() {
    final pixelWidth = _windowPixelWidth;
    final pixelHeight = _windowPixelHeight;
    final cellWidth = _windowCellWidth;
    final cellHeight = _windowCellHeight;
    if (pixelWidth == null ||
        pixelHeight == null ||
        cellWidth == null ||
        cellHeight == null ||
        cellWidth <= 0 ||
        cellHeight <= 0) {
      return false;
    }

    final derivedWidth = (pixelWidth / cellWidth).round();
    final derivedHeight = (pixelHeight / cellHeight).round();
    return _setSessionImageCellPixels(derivedWidth, derivedHeight);
  }

  bool _setSessionImageCellPixels(int width, int height) {
    if (width <= 0 || height <= 0) return false;
    if (_sessionImageCellPixelWidth == width &&
        _sessionImageCellPixelHeight == height) {
      return false;
    }
    _sessionImageCellPixelWidth = width;
    _sessionImageCellPixelHeight = height;
    return true;
  }

  @override
  (Model, Cmd?) update(Msg msg) {
    final cmds = <Cmd>[];

    if (TuiTrace.captureDispatchEnabled) {
      TuiTrace.log('widget_app.update start ${msg.runtimeType}');
    }

    if (_fatalRenderFailure) {
      if (msg is InterruptMsg ||
          (msg is KeyMsg &&
              msg.key.type == KeyType.runes &&
              msg.key.runes.length == 1 &&
              msg.key.runes.single == 0x03)) {
        return (this, Cmd.quit());
      }
      return (this, null);
    }

    if (msg is KeyMsg) {
      _recordKeyTimestamp();
    }

    try {
      if (msg is _BuildReadyMsg) {
        _dirty = _dirty || _tree.hasDirty || _tree.hasPaintDirty;
        return (this, null);
      }
      if (msg is _MountInitReadyMsg) {
        return (this, _tree.owner.drainMountInitCmds());
      }
      if (msg is _DeferredCommandReadyMsg) {
        return (this, _tree.owner.drainDeferredCommands());
      }
      if (msg is FrameTickMsg) {
        if (!handleFrameTick) {
          return (this, null);
        }
      }

      if (msg is _RenderMetricsInjectionMsg) {
        _applyRenderMetricsInjection(msg.injection);
        return (this, null);
      }

      // Store runtime render metrics but avoid forcing full-tree rebuilds for
      // WidgetApp's built-in overlay. We compose that overlay outside the tree
      // from a cached base view (split-dashboard style).
      if (msg is RenderMetricsMsg) {
        _applyRenderMetricsInjection(
          RenderMetricsInjection(metrics: msg.metrics),
        );
        return (this, null);
      }

      if (msg is RenderBudgetMsg) {
        _degradationLevel = msg.state.level;
        _tree.setDegradationLevel(_degradationLevel);
        _dirty = true;
        return (this, null);
      }

      if (msg is WindowSizeMsg) {
        _updateWindowCellSize(msg.width, msg.height);
        _tree.setRootConstraints(
          BoxConstraints.tight(
            Size(msg.width.toDouble(), msg.height.toDouble()),
          ),
        );
        _mediaQueryData = _mediaQueryData.copyWith(
          size: Size(msg.width.toDouble(), msg.height.toDouble()),
        );
        _tree.update(
          _MediaQueryHost(
            key: _mediaQueryKey,
            data: _mediaQueryData,
            metricsHolder: _metricsHolder,
            selectionController: _globalSelectionController,
            selectionMode: textSelectionMode,
            child: _currentRoot(),
          ),
        );
        _dirty = true;
        return (this, _coalesceCommands(cmds));
      }

      if (msg is ColorProfileMsg) {
        // Color profile updates affect renderer strategy outside the widget tree.
        // Skipping dispatch avoids an O(N) widget-tree traversal during startup.
        return (this, _coalesceCommands(cmds));
      }

      if (msg is ColorSchemeMsg) {
        if (msg.dark != _hasDarkBackground) {
          hasDarkBackground = msg.dark;
          _markElementTreeDirty(_tree.root);
        }
        return (this, _coalesceCommands(cmds));
      }

      if (msg is ModeReportMsg) {
        return (this, _coalesceCommands(cmds));
      }

      if (msg is CapabilityMsg) {
        return (this, _coalesceCommands(cmds));
      }

      if (msg is KeyboardEnhancementsMsg) {
        return (this, _coalesceCommands(cmds));
      }

      if (msg is MouseMsg) {
        if (msg.action != MouseAction.motion) {
          _lastMouseMotionTargets.removeWhere(
            (element) => !element.state.mounted,
          );
        }
        if (msg.action == MouseAction.press &&
            msg.button == MouseButton.left &&
            _globalCancelledReleasePending) {
          _globalCancelledReleasePending = false;
        }
        if (_globalCancelledReleasePending &&
            msg.action == MouseAction.release &&
            msg.button == MouseButton.left) {
          // A global drag was cancelled before the button came up. Consume
          // that release so it cannot activate a control that never got the
          // matching press.
          _globalCancelledReleasePending = false;
          root = _currentRoot();
          _dirty = _dirty || _tree.hasDirty || _tree.hasPaintDirty;
          return (this, _coalesceCommands(cmds));
        }
        final isWheel =
            msg.action == MouseAction.wheel ||
            msg.button == MouseButton.wheelUp ||
            msg.button == MouseButton.wheelDown ||
            msg.button == MouseButton.wheelLeft ||
            msg.button == MouseButton.wheelRight;
        if (_globalDragActive && isWheel) {
          // Do not let a wheel scroll leave screen-space selection endpoints
          // pointing at different content; cancel the drag and let the wheel
          // dispatch normally.
          _globalDragActive = false;
          _globalCancelledReleasePending = true;
          _globalSelectionController?.clearSelection();
        } else if (_globalDragActive &&
            (msg.action == MouseAction.motion ||
                msg.action == MouseAction.release ||
                msg.action == MouseAction.press)) {
          final cmd = _handleGlobalSelectionDrag(msg);
          if (cmd != null) cmds.add(cmd);
          root = _currentRoot();
          _dirty = _dirty || _tree.hasDirty || _tree.hasPaintDirty;
          if (TuiTrace.captureDispatchEnabled) {
            TuiTrace.log(
              'widget_app.update end (global selection) dirty=$_dirty',
            );
          }
          return (this, _coalesceCommands(cmds));
        }
        // --- Mouse capture: active drag/press owner gets the event first ---
        final capture = _tree.mouseCapture;
        if (capture != null) {
          final Stopwatch? dispatchSw = TuiTrace.enabled ? Stopwatch() : null;
          dispatchSw?.start();
          final cmd = _tree.dispatchTo(capture, msg);
          dispatchSw?.stop();
          if (TuiTrace.captureDispatchEnabled) {
            TuiTrace.log(
              'widget_app.capture_dispatch ${capture.widget.runtimeType} '
              'dt=${dispatchSw?.elapsedMicroseconds ?? -1}us',
            );
          }
          if (cmd != null) cmds.add(cmd);

          root = _currentRoot();
          _dirty = _dirty || _tree.hasDirty || _tree.hasPaintDirty;
          if (TuiTrace.captureDispatchEnabled) {
            TuiTrace.log('widget_app.update end (capture) dirty=$_dirty');
          }
          return (this, _coalesceCommands(cmds));
        }

        // --- Render-tree hit-testing (default for widget apps) ---
        if (useHitTesting) {
          final Stopwatch? hitSw = TuiTrace.enabled ? Stopwatch() : null;
          hitSw?.start();
          final hits = _tree.hitTestAt(msg.x.toDouble(), msg.y.toDouble());
          hitSw?.stop();
          if (TuiTrace.captureDispatchEnabled) {
            TuiTrace.log(
              'widget_app.hitTest count=${hits.length} '
              'mouse=(${msg.x},${msg.y}) '
              'dt=${hitSw?.elapsedMicroseconds ?? -1}us',
            );
          }
          if (_globalSelectionController != null &&
              msg.action == MouseAction.press &&
              msg.button == MouseButton.left) {
            final decision = _handleGlobalSelectionPress(msg, hits);
            if (decision == _GlobalPressDecision.consumed) {
              root = _currentRoot();
              _dirty = _dirty || _tree.hasDirty || _tree.hasPaintDirty;
              if (TuiTrace.captureDispatchEnabled) {
                TuiTrace.log(
                  'widget_app.update end (global selection press) '
                  'dirty=$_dirty',
                );
              }
              return (this, _coalesceCommands(cmds));
            }
          }
          if (hits.isNotEmpty) {
            // Dispatch a HitTestMouseMsg starting from the deepest hit element,
            // bubbling UP to ancestors.  This ensures StatefulWidgets like
            // GestureDetector (which have no render object of their own)
            // receive the event when their child's render object is hit.
            //
            // Track which StatefulElements have already been visited so that
            // when multiple hit entries (child render objects) bubble up to
            // the same GestureDetector, it only processes the event once.
            final visited = <Element>{};
            for (final hit in hits) {
              final hitMsg = HitTestMouseMsg(
                event: msg,
                localX: hit.localX,
                localY: hit.localY,
              );
              final cmd = _tree.dispatchBubbleUp(
                hit.element,
                hitMsg,
                visited: visited,
              );
              if (cmd != null) {
                cmds.add(cmd);
                break;
              }
            }
            final currentMotionTargets = msg.action == MouseAction.motion
                ? visited.whereType<StatefulElement>().toSet()
                : const <StatefulElement>{};
            // Capture dirty state BEFORE broadcasting the raw MouseMsg.
            // The hit-test dispatch above may have triggered setState() calls
            // (e.g., onWheel, onEnter) that marked elements dirty.  If we
            // broadcast the raw MouseMsg first, _tree.dispatch() rebuilds
            // those dirty elements, clearing hasDirty/hasPaintDirty before we
            // can propagate it to `_dirty`.
            root = _currentRoot();
            _dirty = _dirty || _tree.hasDirty || _tree.hasPaintDirty;

            // Broadcast raw mouse only when needed for out-of-hit housekeeping
            // (hover-exit and selection-finalize outside bounds). Avoid doing
            // this for wheel/press to prevent whole-tree traversals during
            // scroll bursts.
            final isWheelLike =
                msg.action == MouseAction.wheel ||
                msg.button == MouseButton.wheelUp ||
                msg.button == MouseButton.wheelDown ||
                msg.button == MouseButton.wheelLeft ||
                msg.button == MouseButton.wheelRight;
            // Press events are already delivered through hit-test bubbling.
            // Re-broadcasting press globally can let unrelated widgets react to
            // the same click (and potentially steal mouse capture), which breaks
            // controls like draggable scroll thumbs.
            final shouldBroadcastRawMouse =
                !isWheelLike && msg.action != MouseAction.press;
            if (msg.action == MouseAction.motion) {
              final rawMotionTargets = <StatefulElement>{
                ...currentMotionTargets.where(
                  (element) => element.state.mounted,
                ),
                ..._lastMouseMotionTargets.where(
                  (element) =>
                      element.state.mounted &&
                      !currentMotionTargets.contains(element),
                ),
              };
              if (rawMotionTargets.isNotEmpty) {
                final motionCmd = _tree.dispatchToStatefulElements(
                  rawMotionTargets,
                  msg,
                );
                if (motionCmd != null) cmds.add(motionCmd);
              }
              _lastMouseMotionTargets
                ..clear()
                ..addAll(
                  currentMotionTargets.where(
                    (element) => element.state.mounted,
                  ),
                );
            } else if (shouldBroadcastRawMouse) {
              final broadcastCmd = _tree.dispatch(msg);
              if (broadcastCmd != null) cmds.add(broadcastCmd);
            }

            // Pick up any additional dirty flags from the broadcast.
            root = _currentRoot();
            _dirty = _dirty || _tree.hasDirty || _tree.hasPaintDirty;
            if (TuiTrace.captureDispatchEnabled) {
              TuiTrace.log('widget_app.update end (hitTest) dirty=$_dirty');
            }
            return (this, _coalesceCommands(cmds));
          }
          if (msg.action == MouseAction.motion &&
              _lastMouseMotionTargets.isNotEmpty) {
            final exitedTargets = _lastMouseMotionTargets
                .where((element) => element.state.mounted)
                .toSet();
            if (exitedTargets.isNotEmpty) {
              final exitCmd = _tree.dispatchToStatefulElements(
                exitedTargets,
                msg,
              );
              if (exitCmd != null) cmds.add(exitCmd);
            }
            _lastMouseMotionTargets.clear();
            root = _currentRoot();
            _dirty = _dirty || _tree.hasDirty || _tree.hasPaintDirty;
            if (TuiTrace.captureDispatchEnabled) {
              TuiTrace.log('widget_app.update end (hitTest) dirty=$_dirty');
            }
            return (this, _coalesceCommands(cmds));
          }
        }
      }

      // Capture dirty state before dispatch — external setState() calls
      // (e.g., from OverlayEntry.markNeedsBuild) mark elements dirty between
      // frames.  dispatch() rebuilds them, clearing hasDirty, so we must
      // record the flag beforehand to ensure view() invalidates the cache.
      final hadDirtyBeforeDispatch = _tree.hasDirty || _tree.hasPaintDirty;

      final Stopwatch? dispatchSw = TuiTrace.enabled ? Stopwatch() : null;
      dispatchSw?.start();
      var cmd = _tree.dispatch(msg);
      dispatchSw?.stop();
      if (TuiTrace.captureDispatchEnabled) {
        TuiTrace.log(
          'widget_app.dispatch ${msg.runtimeType} '
          'dt=${dispatchSw?.elapsedMicroseconds ?? -1}us',
        );
      }
      final globalSelection = _globalSelectionController;
      if (cmd == null &&
          msg is KeyMsg &&
          msg.key.ctrl &&
          msg.key.char == 'c' &&
          globalSelection != null &&
          !hasFocusedTextInput(_tree.root)) {
        final selected = globalSelection.getSelectedRegisteredText();
        if (selected.isNotEmpty) {
          cmd = Cmd.setClipboard(selected);
        }
      }
      if (cmd != null) cmds.add(cmd);

      final imageCapabilitiesChanged =
          _imageAutoMode == ImageAutoMode.sessionCapabilities &&
          _updateSessionImageCapabilities(msg);
      final imageCellPixelsChanged = _updateSessionImageCellPixels(msg);

      root = _currentRoot();
      if (msg is BackgroundColorMsg) {
        // WidgetApp is the only writer of brightness state. Applying it here
        // flows through MediaQueryData/ThemeScope and rebuilds the full tree
        // so widgets that read theme in build() update immediately without
        // waiting for an unrelated resize or input event.
        final dark = isDarkBackgroundFromHex(msg.hex);
        if (dark != null && dark != _hasDarkBackground) {
          hasDarkBackground = dark;
        }
        _markElementTreeDirty(_tree.root);
        _dirty = true;
      } else if (msg is WindowSizeMsg) {
        _dirty = true;
      } else {
        _dirty =
            _dirty ||
            imageCapabilitiesChanged ||
            imageCellPixelsChanged ||
            hadDirtyBeforeDispatch ||
            _tree.hasDirty ||
            _tree.hasPaintDirty;
      }
    } catch (error, stackTrace) {
      _showErrorScreen(error, stackTrace);
      return (this, null);
    }

    if (TuiTrace.captureDispatchEnabled) {
      TuiTrace.log('widget_app.update end dirty=$_dirty');
    }

    return (this, _coalesceCommands(cmds));
  }

  void _showErrorScreen(Object error, StackTrace stackTrace) {
    _savedRootBeforeError ??= _currentRoot();
    _cachedView = null;
    _cachedViewObject = null;
    _tree.update(
      _MediaQueryHost(
        key: _mediaQueryKey,
        data: _mediaQueryData,
        metricsHolder: _metricsHolder,
        selectionController: _globalSelectionController,
        selectionMode: textSelectionMode,
        child: _ErrorScreen(
          error: error.toString(),
          stackTrace: stackTrace.toString(),
          onDismiss: _clearError,
        ),
      ),
    );
    _dirty = true;
  }

  Cmd? _clearError() {
    _fatalRenderFailure = false;
    _cachedView = null;
    _cachedViewObject = null;
    if (_savedRootBeforeError != null) {
      _tree.update(
        _MediaQueryHost(
          key: _mediaQueryKey,
          data: _mediaQueryData,
          metricsHolder: _metricsHolder,
          selectionController: _globalSelectionController,
          selectionMode: textSelectionMode,
          child: _savedRootBeforeError!,
        ),
      );
      _savedRootBeforeError = null;
    }
    _dirty = true;
    return null;
  }

  String _renderWithErrorBoundary() {
    try {
      return _renderTree();
    } catch (error, stackTrace) {
      try {
        // Always replace the details, including while the error screen is
        // already visible. A second exception must not be silently dropped.
        _showErrorScreen(error, stackTrace);
      } catch (errorScreenUpdateError, errorScreenUpdateStack) {
        return _fatalRenderFallback(
          error,
          stackTrace,
          secondaryError: errorScreenUpdateError,
          secondaryStackTrace: errorScreenUpdateStack,
        );
      }

      try {
        return _renderTree();
      } catch (secondaryError, secondaryStackTrace) {
        return _fatalRenderFallback(
          error,
          stackTrace,
          secondaryError: secondaryError,
          secondaryStackTrace: secondaryStackTrace,
        );
      }
    }
  }

  String _renderTree() {
    return withImageAutoConfiguration(
      mode: imageAutoMode,
      capabilities: _sessionImageCapabilities,
      cellPixelWidth: _sessionImageCellPixelWidth,
      cellPixelHeight: _sessionImageCellPixelHeight,
      callback: _tree.render,
    );
  }

  String _fatalRenderFallback(
    Object error,
    StackTrace stackTrace, {
    Object? secondaryError,
    StackTrace? secondaryStackTrace,
  }) {
    _fatalRenderFailure = true;
    final secondary = secondaryError == null
        ? ''
        : '\n\nError screen also failed\n$secondaryError'
              '\n$secondaryStackTrace';
    return 'Fatal render failure (restart required)\n'
        'Press Ctrl+C to exit.\n'
        'Unhandled exception\n$error\n$stackTrace$secondary';
  }

  @override
  Object view() {
    if (_disposed) return '';
    final globalSelection = _globalSelectionController;
    if (globalSelection != null) {
      _syncGlobalSelectionParticipants(globalSelection);
    }
    final preRenderBackgroundColor = _resolveTerminalBackgroundColor(
      backgroundColorBuilder?.call(_hasDarkBackground) ?? backgroundColor,
    );
    final backgroundChanged =
        preRenderBackgroundColor != _cachedBackgroundColor;

    final canReuseCachedBase =
        !_dirty &&
        !_tree.hasDirty &&
        !_tree.hasPaintDirty &&
        _cachedView != null;

    if (!_dirty &&
        !_tree.hasDirty &&
        !backgroundChanged &&
        !_selectionOverlayDirty &&
        _cachedViewObject != null &&
        !_tree.hasPaintDirty) {
      if (TuiTrace.captureDispatchEnabled) {
        TuiTrace.log('widget_view cache hit');
      }
      return _cachedViewObject!;
    }

    late String baseContent;
    if (canReuseCachedBase) {
      baseContent = _cachedView!;
    } else {
      final Stopwatch? sw = TuiTrace.enabled ? Stopwatch() : null;
      sw?.start();
      baseContent = _renderWithErrorBoundary();
      sw?.stop();
      if (sw != null &&
          sw.elapsedMicroseconds >= _widgetRenderTraceThresholdUs) {
        TuiTrace.log(
          'widget_view render ${sw.elapsedMicroseconds}us',
          tag: TraceTag.render,
        );
      }

      _cachedView = baseContent;
      // A fatal fallback is deliberately cached: there is no widget tree left
      // capable of handling Dismiss/Copy, and retrying each frame would spin.
      // The normal (structured) error screen remains dismissible and is
      // cached only after it renders successfully.
      _dirty = false;
      if (globalSelection != null) {
        // Lazy render objects may only be mounted during the render pass.
        _syncGlobalSelectionParticipants(globalSelection);
      }
    }

    _recordAndPublishKeyRenderLatency();

    var content = baseContent;
    if (globalSelection != null &&
        globalSelection.hasSelection &&
        baseContent.isNotEmpty) {
      content = applyGlobalSelectionHighlighting(
        baseContent.split('\n'),
        globalSelection,
        highlightStyle: resolveSelectionHighlightStyleForTree(_tree.root),
      ).join('\n');
    }
    _selectionOverlayDirty = false;

    final resolvedBackgroundColor = _resolveTerminalBackgroundColor(
      backgroundColorBuilder?.call(_hasDarkBackground) ?? backgroundColor,
    );
    _cachedBackgroundColor = resolvedBackgroundColor;
    if (resolvedBackgroundColor != null) {
      final viewObj = View(
        content: content,
        backgroundColor: resolvedBackgroundColor,
      );
      _cachedViewObject = viewObj;
      return viewObj;
    }
    _cachedViewObject = content;
    return content;
  }

  void _syncGlobalSelectionParticipants(SelectionController controller) {
    syncGlobalSelectionParticipants(
      controller: controller,
      root: _tree.root,
      managedOwners: _globalSelectionParticipants,
    );
    if (_globalDragActive && !controller.selecting) {
      _globalDragActive = false;
      _globalCancelledReleasePending = true;
    }
  }

  void _handleGlobalSelectionChanged() {
    if (_disposed) return;
    _selectionOverlayDirty = true;
    _cachedViewObject = null;
  }

  Cmd? _handleGlobalSelectionDrag(MouseMsg msg) {
    final ctrl = _globalSelectionController;
    if (ctrl == null) return null;
    if (msg.action == MouseAction.motion) {
      final target = ctrl.snapToParticipantRow((
        x: msg.x.toInt(),
        y: msg.y.toInt(),
      ));
      if (target != null) {
        ctrl.updateGlobalDragSelection(target);
      }
      return null;
    }
    if (msg.action == MouseAction.release &&
        (msg.button == MouseButton.left || msg.button == MouseButton.none)) {
      final target = ctrl.snapToParticipantRow((
        x: msg.x.toInt(),
        y: msg.y.toInt(),
      ));
      if (target != null) {
        ctrl.updateGlobalDragSelection(target);
      }
      _globalDragActive = false;
      ctrl.finishGlobalDragSelection();
      if (copySelectionOnRelease) {
        final text = ctrl.getSelectedRegisteredText();
        if (text.isNotEmpty) {
          return Cmd.setClipboard(text);
        }
      }
    }
    return null;
  }

  _GlobalPressDecision _handleGlobalSelectionPress(
    MouseMsg event,
    List<HitTestElementEntry> hits,
  ) {
    final ctrl = _globalSelectionController;
    if (ctrl == null) return _GlobalPressDecision.notHandled;
    if (event.button != MouseButton.left || event.action != MouseAction.press) {
      return _GlobalPressDecision.notHandled;
    }

    if (hits.isNotEmpty) {
      final deepest = hits.first;
      final hitMsg = HitTestMouseMsg(
        event: event,
        localX: deepest.localX,
        localY: deepest.localY,
      );
      final ro = deepest.element.renderObject;
      if (ro != null &&
          (ro is RenderText ||
              (ro is RenderSelectableText &&
                  ro.participatesInGlobalSelection)) &&
          ctrl.hasParticipant(ro) &&
          selectionPointHitsText(ro, deepest.localX, deepest.localY) &&
          !_elementHasInteractiveClaim(deepest.element, hitMsg)) {
        blurFocusedTextInput(_tree.root);
        final point =
            ctrl.snapToParticipantRow((
              x: event.x.toInt(),
              y: event.y.toInt(),
            )) ??
            (x: event.x.toInt(), y: event.y.toInt());
        if (event.ctrl && ctrl.selectionStart != null) {
          ctrl.beginGlobalDragSelection(point, extend: true);
        } else {
          final clickCount = ctrl.registerClick(point);
          if (clickCount == 2 && ctrl.selectGlobalWordAt(point)) {
            return _GlobalPressDecision.consumed;
          }
          if (clickCount >= 3 && ctrl.selectGlobalLineAt(point)) {
            return _GlobalPressDecision.consumed;
          }
          ctrl.beginGlobalDragSelection(point);
        }
        _globalDragActive = true;
        return _GlobalPressDecision.consumed;
      }
      if (_elementHasInteractiveClaim(deepest.element, hitMsg)) {
        return _GlobalPressDecision.notHandled;
      }
    }

    // A press that hits neither selectable text nor an interactive element
    // clears the global selection. Other surfaces keep their own clearing.
    if (ctrl.hasSelection) {
      ctrl.clearSelection();
    }
    return _GlobalPressDecision.cleared;
  }

  bool _elementHasInteractiveClaim(Element element, HitTestMouseMsg msg) {
    final event = msg.event;
    if (selectionAreaShadowsElement(element)) return true;
    Element? current = element;
    while (current != null) {
      final widget = current.widget;
      if (widget is GestureDetector &&
          widget.enabled &&
          _gestureClaimsPointer(widget)) {
        return true;
      }
      if (current is StatefulElement) {
        final state = current.state;
        if (state is MouseInputClaimant) {
          if ((state as MouseInputClaimant).claimsMouseInput(msg)) {
            return true;
          }
        }
      }
      if (widget is TextField || widget is TextArea) {
        return true;
      }
      if (current is RenderObjectElement) {
        final ro = current.renderObject;
        if (ro is RenderSelectableText && !ro.participatesInGlobalSelection) {
          return true;
        }
        if (ro is RenderScrollbar &&
            ro.isPointOnTrack(event.x.toDouble(), event.y.toDouble())) {
          return true;
        }
      }
      if ((widget is SingleChildScrollView && widget.enableSelection) ||
          (widget is SingleChildScrollView && widget.enableSelection) ||
          (widget is VirtualListView && widget.enableSelection)) {
        return true;
      }
      current = current.parent;
    }
    return false;
  }

  bool _gestureClaimsPointer(GestureDetector gesture) {
    return gesture.onTap != null ||
        gesture.onTapDown != null ||
        gesture.onTapUp != null ||
        gesture.onDoubleTap != null ||
        gesture.onLongPress != null ||
        gesture.onLongPressStart != null ||
        gesture.onLongPressEnd != null ||
        gesture.onDragStart != null ||
        gesture.onDragUpdate != null ||
        gesture.onDragEnd != null;
  }

  /// Invalidates all cached state so the next [view] call fully rebuilds
  /// the element tree.
  ///
  /// Called by [Program.performReassemble] after a hot reload so that
  /// updated `build()` methods in widgets are re-executed.
  @override
  void reassemble() {
    dev.log(
      'WidgetApp.reassemble: marking widget tree for rebuild',
      name: 'HotReload',
    );
    _cachedView = null;
    _cachedViewObject = null;
    _dirty = true;
    _markElementTreeDirty(_tree.root);
  }

  void _markElementTreeDirty(Element element) {
    element.markNeedsBuild();
    for (final child in element.children) {
      _markElementTreeDirty(child);
    }
  }

  Color? _resolveTerminalBackgroundColor(Color? color) {
    if (color == null) return null;
    if (color is AdaptiveColor) {
      return _hasDarkBackground ? color.dark : color.light;
    }
    if (color is CompleteAdaptiveColor) {
      return _hasDarkBackground ? color.dark : color.light;
    }
    return color;
  }

  /// Performs a hit-test at the given terminal coordinates against the
  /// render tree.  Returns the list of hit elements, deepest first.
  ///
  /// This is primarily used by [WidgetTester] for testing.
  List<HitTestElementEntry> hitTestAt(double x, double y) {
    return _tree.hitTestAt(x, y);
  }

  /// Whether the tree has pending build work (test assertions).
  bool debugHasPendingBuilds() => _tree.hasDirty;

  /// Returns all mounted elements in depth-first order.
  ///
  /// Intended for test/debug tooling.
  List<Element> debugElements() {
    final out = <Element>[];
    void visit(Element e) {
      out.add(e);
      for (final child in e.children) {
        visit(child);
      }
    }

    visit(_tree.root);
    return out;
  }

  /// Returns mounted elements that satisfy [predicate].
  ///
  /// Intended for test/debug tooling.
  List<Element> debugElementsWhere(bool Function(Element element) predicate) {
    return debugElements().where(predicate).toList(growable: false);
  }

  void _recordKeyTimestamp() {
    _pendingKeyTimestampsUs.addLast(_latencyClock.elapsedMicroseconds);
    while (_pendingKeyTimestampsUs.length > _maxPendingKeySamples) {
      _pendingKeyTimestampsUs.removeFirst();
    }
  }

  void _recordAndPublishKeyRenderLatency() {
    if (_pendingKeyTimestampsUs.isEmpty) return;

    final renderedAtUs = _latencyClock.elapsedMicroseconds;
    while (_pendingKeyTimestampsUs.isNotEmpty) {
      final startedAtUs = _pendingKeyTimestampsUs.removeFirst();
      final latencyUs = renderedAtUs - startedAtUs;
      if (latencyUs >= 0) {
        _keyRenderLatencyUs.add(latencyUs);
      }
    }

    if (_keyRenderLatencyUs.isEmpty) return;

    final overflow = _keyRenderLatencyUs.length - _maxKeyRenderSamples;
    if (overflow > 0) {
      _keyRenderLatencyUs.removeRange(0, overflow);
    }

    final p50Us = _percentileMicros(_keyRenderLatencyUs, 0.50);
    final p95Us = _percentileMicros(_keyRenderLatencyUs, 0.95);
    final changed = _metricsHolder.applyInjection(
      RenderMetricsInjection(
        upsertEntries: <String, String>{
          'Key->Render p50': '${(p50Us / 1000.0).toStringAsFixed(2)}ms',
          'Key->Render p95': '${(p95Us / 1000.0).toStringAsFixed(2)}ms',
          'Key->Render n': '${_keyRenderLatencyUs.length}',
        },
      ),
    );
    if (!changed) return;

    ProgramDiagnosticsMetrics.setMetrics(_metricsHolder.customMetrics);
  }

  int _percentileMicros(List<int> samplesUs, double percentile) {
    if (samplesUs.isEmpty) return 0;

    final clamped = percentile < 0
        ? 0.0
        : percentile > 1
        ? 1.0
        : percentile;
    final sorted = List<int>.from(samplesUs)..sort();
    final index = ((sorted.length - 1) * clamped).round();
    return sorted[index];
  }

  void _applyRenderMetricsInjection(RenderMetricsInjection injection) {
    final changed = _metricsHolder.applyInjection(injection);
    if (!changed) return;

    _latestRenderMetrics = _metricsHolder.metrics;
    ProgramDiagnosticsMetrics.setMetrics(_metricsHolder.customMetrics);

    // Manual overlays rendered inside the widget tree read the holder at
    // build time; rebuild only those overlay elements for the new snapshot.
    if (_markOverlayElementsDirty(_tree.root)) {
      _dirty = true;
    }
  }

  /// Marks manual debug overlays dirty so they re-read the metrics holder.
  ///
  /// Ordinary app widgets stay untouched: a [RenderMetricsMsg] alone should
  /// not dirty a tree that does not display metrics.
  bool _markOverlayElementsDirty(Element element) {
    var found = false;
    final widget = element.widget;
    if (widget is DebugOverlay || widget is PerformanceOverlay) {
      element.markNeedsBuild();
      found = true;
    }
    for (final child in element.children) {
      if (_markOverlayElementsDirty(child)) found = true;
    }
    return found;
  }

  /// Replaces the root widget in place, preserving element and
  /// [State] identity where widget types and keys match (the
  /// same update semantics Flutter's `testWidgets` pumpWidget
  /// relies on). The next frame re-renders with the new root.
  void updateRoot(Widget newRoot) {
    root = newRoot;
    final hostElement = _tree.root;
    final current = hostElement.widget;
    if (current is _MediaQueryHost) {
      hostElement.update(
        _MediaQueryHost(
          key: _mediaQueryKey,
          data: current.data,
          metricsHolder: current.metricsHolder,
          selectionController: current.selectionController,
          selectionMode: current.selectionMode,
          child: newRoot,
        ),
      );
    } else {
      hostElement.update(newRoot);
    }
    _dirty = true;
    _cachedView = null;
    _cachedViewObject = null;
  }

  Widget _currentRoot() {
    final widget = _tree.root.widget;
    if (widget is _MediaQueryHost) {
      return widget.child;
    }
    return widget;
  }

  void _updateHostTree() {
    if (_disposed) return;
    _tree.update(
      _MediaQueryHost(
        key: _mediaQueryKey,
        data: _mediaQueryData,
        metricsHolder: _metricsHolder,
        selectionController: _globalSelectionController,
        selectionMode: _textSelectionMode,
        child: _currentRoot(),
      ),
    );
  }
}

class _MediaQueryHost extends StatelessWidget {
  _MediaQueryHost({
    super.key,
    required this.data,
    required this.metricsHolder,
    required this.selectionMode,
    this.selectionController,
    required this.child,
  });

  final MediaQueryData data;
  final RenderMetricsHolder metricsHolder;
  final SelectionController? selectionController;
  final TextSelectionMode selectionMode;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return MediaQuery(
      data: data,
      child: RenderMetricsProvider(
        holder: metricsHolder,
        child: GlobalSelectionScope(
          controller: selectionController,
          mode: selectionMode,
          child: FocusScope(child: child),
        ),
      ),
    );
  }
}

class _ErrorScreen extends StatefulWidget {
  _ErrorScreen({
    required this.error,
    required this.stackTrace,
    required this._onDismiss,
  });

  final String error;
  final String stackTrace;
  final CmdCallback _onDismiss;

  @override
  State<_ErrorScreen> createState() => _ErrorScreenState();
}

class _ErrorScreenState extends State<_ErrorScreen> {
  @override
  Widget build(BuildContext context) {
    final errorStyle = Style()
      ..foreground(Colors.red)
      ..bold(true);
    final detailStyle = Style()..foreground(Colors.red);

    return Column(
      children: [
        Text('Unhandled exception', style: errorStyle),
        Text(widget.error, style: detailStyle),
        Expanded(
          child: SingleChildScrollView(
            child: Text(widget.stackTrace, style: detailStyle),
          ),
        ),
        Button(
          label: 'Copy',
          onPressed: () =>
              Cmd.setClipboard('${widget.error}\n${widget.stackTrace}'),
        ),
        Button(label: 'Dismiss', onPressed: widget._onDismiss),
      ],
    );
  }

  @override
  Cmd? handleIntercept(Msg msg) {
    if (msg is KeyMsg) {
      final key = msg.key;
      if (key.type == KeyType.escape) {
        widget._onDismiss();
        return Cmd.none();
      }
    }
    return null;
  }
}

final class _RenderMetricsInjectionMsg extends Msg {
  const _RenderMetricsInjectionMsg(this.injection);

  final RenderMetricsInjection injection;
}

final class _MountInitReadyMsg extends Msg {
  const _MountInitReadyMsg();
}

final class _DeferredCommandReadyMsg extends Msg {
  const _DeferredCommandReadyMsg();
}

final class _BuildReadyMsg extends Msg {
  const _BuildReadyMsg();
}
