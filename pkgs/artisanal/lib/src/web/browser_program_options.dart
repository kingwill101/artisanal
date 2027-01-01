/// Browser host defaults and Worker wire helpers for program configuration.
///
/// Kept free of `dart:js_interop`/`package:web` imports so VM tests can pin
/// the `BrowserRunOptions` → [ProgramOption] translation.
library;

import '../tui/degradation.dart' show DegradationLevel, RenderBudgetOptions;
import '../tui/msg.dart' show MouseMode;
import '../tui/program.dart' show FixedViewport, ScreenMode, UiAnchor;
import '../tui/program_option.dart' show ProgramConfig, ProgramOption;

/// Host-defaults layer derived from the browser convenience fields.
///
/// Mirrors the legacy translation in `_BrowserProgramHost._run`: browser
/// hosts default to ticking off, 60 FPS, mouse off and bracketed paste on.
/// `useUltravioletInputDecoder: true` is already the core default and has no
/// public option override.
List<ProgramOption> browserHostDefaults({
  required bool frameTick,
  required int fps,
  required bool mouse,
  required bool bracketedPaste,
}) => <ProgramOption>[
  ProgramOption.frameTicks(frameTick),
  ProgramOption.fps(fps),
  mouse ? ProgramOption.mouseCellMotion() : ProgramOption.noMouse(),
  ProgramOption.bracketedPaste(bracketedPaste),
];

/// Resolves the browser host-defaults layer with optional application
/// package defaults and caller options.
///
/// Precedence matches [ProgramConfig.resolve]: browser host defaults first,
/// then [packageDefaults], then caller [options].
ProgramConfig resolveBrowserProgramConfig({
  required bool frameTick,
  required int fps,
  required bool mouse,
  required bool bracketedPaste,
  List<ProgramOption> packageDefaults = const [],
  List<ProgramOption> options = const [],
}) => ProgramConfig.resolve(
  hostDefaults: browserHostDefaults(
    frameTick: frameTick,
    fps: fps,
    mouse: mouse,
    bracketedPaste: bracketedPaste,
  ),
  packageDefaults: packageDefaults,
  options: options,
);

/// Encodes a resolved [ProgramConfig] for the browser Worker init message.
///
/// The Worker cannot receive closures, streams, or stream-backed options. This
/// encoder forwards every scalar/list option and rejects configurations that
/// rely on runtime hooks the Worker bridge cannot transfer.
Map<String, Object?> encodeBrowserWorkerProgramConfig(ProgramConfig config) {
  final defaultNowProvider = ProgramConfig.resolve().nowProvider;
  if (config.filters.isNotEmpty ||
      config.interceptors.isNotEmpty ||
      config.replay != null ||
      config.input != null ||
      config.output != null ||
      config.diagnostics != null ||
      config.cancellations.isNotEmpty ||
      config.agent != null ||
      config.nowProvider != defaultNowProvider) {
    throw UnsupportedError(
      'The browser Worker host cannot forward ProgramOptions that use '
      'filters, interceptors, replay, custom input/output, diagnostics, '
      'cancellation factories, agent, or nowProvider. Use the main-thread '
      'browser host for those options.',
    );
  }
  if (!config.useUltravioletRenderer ||
      !config.useUltravioletInputDecoder ||
      config.inputTTY ||
      config.movementCapsOverride != null ||
      !config.shutdownSharedStdinOnExit) {
    throw UnsupportedError(
      'The browser Worker host cannot forward this renderer, TTY, or stdin '
      'ownership configuration.',
    );
  }
  if (config.screenMode == ScreenMode.inlineAuto) {
    throw UnsupportedError(
      'The browser Worker host cannot forward ScreenMode.inlineAuto.',
    );
  }

  final viewport = config.fixedViewport;
  final renderBudget = config.renderBudget;
  return <String, Object?>{
    'screenMode': config.screenMode.name,
    'inlineHeight': config.inlineHeight,
    'uiAnchor': config.uiAnchor.name,
    'fixedViewport': viewport == null
        ? null
        : <String, Object?>{
            'x': viewport.x,
            'y': viewport.y,
            'width': viewport.width,
            'height': viewport.height,
          },
    'mouseMode': config.mouseMode.name,
    'fps': config.fps,
    'frameTick': config.frameTick,
    'hideCursor': config.hideCursor,
    'bracketedPaste': config.bracketedPaste,
    'inputTimeoutMicros': config.inputTimeout.inMicroseconds,
    'catchPanics': config.catchPanics,
    'maxStackFrames': config.maxStackFrames,
    'blockInputWhileReplay': config.blockInputWhileReplay,
    'signalHandlers': config.signalHandlers,
    'sendInterrupt': config.sendInterrupt,
    'sendSuspendSignal': config.sendSuspendSignal,
    'startupTitle': config.startupTitle,
    'inputDisabled': config.inputDisabled,
    'disableRenderer': config.disableRenderer,
    'ansiCompress': config.ansiCompress,
    'startupProbes': config.startupProbes,
    'autoProgramStatus': config.autoProgramStatus,
    'programStatusApp': config.programStatusApp,
    'hotReload': config.hotReload,
    'captureOutput': config.captureOutput,
    'timeoutMicros': config.timeout?.inMicroseconds,
    'environment': config.environment,
    'metricsIntervalMicros': config.metricsInterval.inMicroseconds,
    'renderBudget': <String, Object?>{
      'enabled': renderBudget.enabled,
      'frameBudgetMicros': renderBudget.frameBudget?.inMicroseconds,
      'overBudgetFrames': renderBudget.overBudgetFrames,
      'recoveryFrames': renderBudget.recoveryFrames,
      'maxLevel': renderBudget.maxLevel.name,
    },
  };
}

/// Decodes a Worker init payload produced by [encodeBrowserWorkerProgramConfig]
/// into an ordered option list.
///
/// The decoded list reproduces the resolved configuration when applied to a
/// fresh [ProgramConfig.resolve] call.
List<ProgramOption> decodeBrowserWorkerProgramConfig(
  Map<String, Object?> data,
) {
  final options = <ProgramOption>[];
  final screenMode = ScreenMode.values.byName(data['screenMode']! as String);
  switch (screenMode) {
    case ScreenMode.fullScreen:
      options.add(ProgramOption.fullScreen());
    case ScreenMode.inline:
      options.add(
        ProgramOption.inline(
          height: data['inlineHeight']! as int,
          anchor: UiAnchor.values.byName(data['uiAnchor']! as String),
        ),
      );
    case ScreenMode.fixed:
      final viewport = _asMap(data['fixedViewport'])!;
      options.add(
        ProgramOption.fixed(
          FixedViewport(
            x: viewport['x']! as int,
            y: viewport['y']! as int,
            width: viewport['width']! as int,
            height: viewport['height']! as int,
          ),
        ),
      );
    case ScreenMode.inlineAuto:
      throw UnsupportedError(
        'The browser Worker host cannot decode ScreenMode.inlineAuto.',
      );
  }

  options.add(switch (MouseMode.values.byName(data['mouseMode']! as String)) {
    MouseMode.none => ProgramOption.noMouse(),
    MouseMode.cellMotion => ProgramOption.mouseCellMotion(),
    MouseMode.allMotion => ProgramOption.mouseAllMotion(),
  });
  options
    ..add(ProgramOption.fps(data['fps']! as int))
    ..add(ProgramOption.frameTicks(data['frameTick']! as bool))
    ..add(
      (data['hideCursor']! as bool)
          ? ProgramOption.hideCursor()
          : ProgramOption.showCursor(),
    )
    ..add(ProgramOption.bracketedPaste(data['bracketedPaste']! as bool))
    ..add(
      ProgramOption.inputTimeout(
        Duration(microseconds: data['inputTimeoutMicros']! as int),
      ),
    )
    ..add(ProgramOption.catchPanics(data['catchPanics']! as bool))
    ..add(ProgramOption.maxStackFrames(data['maxStackFrames']! as int))
    ..add(
      ProgramOption.blockReplayInput(data['blockInputWhileReplay']! as bool),
    )
    ..add(ProgramOption.signalHandlers(data['signalHandlers']! as bool))
    ..add(ProgramOption.sendInterrupt(data['sendInterrupt']! as bool))
    ..add(ProgramOption.sendSuspendSignal(data['sendSuspendSignal']! as bool));

  final startupTitle = data['startupTitle'] as String?;
  options.add(
    startupTitle == null
        ? ProgramOption.clearTitle()
        : ProgramOption.title(startupTitle),
  );
  options.add(
    (data['inputDisabled']! as bool)
        ? ProgramOption.noInput()
        : ProgramOption.terminalInput(),
  );
  options.add(ProgramOption.noRenderer(data['disableRenderer']! as bool));
  options.add(ProgramOption.ansiCompression(data['ansiCompress']! as bool));

  final startupProbes = data['startupProbes'] as bool?;
  options.add(
    startupProbes == null
        ? ProgramOption.clearStartupProbes()
        : ProgramOption.startupProbes(startupProbes),
  );

  if (data['autoProgramStatus']! as bool) {
    options.add(
      ProgramOption.autoProgramStatus(app: data['programStatusApp'] as String?),
    );
  } else {
    options.add(ProgramOption.clearAutoProgramStatus());
  }

  final hotReload = data['hotReload'] as bool?;
  options.add(
    hotReload == null
        ? ProgramOption.clearHotReload()
        : ProgramOption.hotReload(hotReload),
  );
  options.add(ProgramOption.captureOutput(data['captureOutput']! as bool));

  final timeoutMicros = data['timeoutMicros'] as int?;
  options.add(
    timeoutMicros == null
        ? ProgramOption.clearTimeout()
        : ProgramOption.timeout(Duration(microseconds: timeoutMicros)),
  );

  final environment = data['environment'];
  options.add(
    environment == null
        ? ProgramOption.clearEnvironment()
        : ProgramOption.environment((environment as List).cast<String>()),
  );
  options.add(
    ProgramOption.metricsInterval(
      Duration(microseconds: data['metricsIntervalMicros']! as int),
    ),
  );

  final budget = _asMap(data['renderBudget'])!;
  options.add(
    ProgramOption.renderBudget(
      RenderBudgetOptions(
        enabled: budget['enabled']! as bool,
        frameBudget: switch (budget['frameBudgetMicros'] as int?) {
          null => null,
          final micros => Duration(microseconds: micros),
        },
        overBudgetFrames: budget['overBudgetFrames']! as int,
        recoveryFrames: budget['recoveryFrames']! as int,
        maxLevel: DegradationLevel.values.byName(budget['maxLevel']! as String),
      ),
    ),
  );
  return options;
}

Map<String, Object?>? _asMap(Object? value) {
  if (value == null) return null;
  return (value as Map).cast<String, Object?>();
}
