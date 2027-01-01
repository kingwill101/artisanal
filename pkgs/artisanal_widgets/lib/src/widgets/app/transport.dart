import 'package:artisanal/runtime.dart'
    show MouseMode, ProgramDiagnosticsOptions, ProgramOption, ProgramOptions;

/// Transport selection for [serveWidgetApp].
enum Transport {
  /// Serve via browser websocket.
  browser,

  /// Serve via raw TCP socket.
  socket,
}

/// Package-default [ProgramOption]s for widget apps.
///
/// Enables alt-screen, passive hover mouse reporting, disables startup probes
/// so interactive widget UIs do not defer early repaints behind terminal
/// capability probing, and keeps print capture out of diagnostics unless the
/// caller opts in.
final List<ProgramOption> defaultWidgetProgramOptionList =
    List<ProgramOption>.unmodifiable(<ProgramOption>[
      ProgramOption.fullScreen(),
      ProgramOption.mouseAllMotion(),
      ProgramOption.startupProbes(false),
      ProgramOption.diagnostics(
        ProgramDiagnosticsOptions(captureOutput: false),
      ),
    ]);

/// Builds the package-defaults layer for widget apps.
///
/// An inferred [title] is added before caller options, so a caller `.title()`
/// wins over the application title.
List<ProgramOption> defaultWidgetProgramLayer({String? title}) =>
    <ProgramOption>[
      ...defaultWidgetProgramOptionList,
      if (title != null) ProgramOption.title(title),
    ];

/// Legacy [ProgramOptions] shape for widget apps.
///
/// Kept as the compatibility mirror of [defaultWidgetProgramOptionList] for
/// existing `legacyOptions:` callers until [ProgramOptions] is removed.
final ProgramOptions defaultWidgetProgramOptions = ProgramOptions(
  altScreen: true,
  mouseMode: MouseMode.allMotion,
  startupProbes: false,
  diagnostics: ProgramDiagnosticsOptions(captureOutput: false),
);
