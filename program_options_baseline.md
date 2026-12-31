# Program options baseline (v1 stage 1)

**Status** — Baseline audit for the v1 program-options migration described in
[program_options_v1.md](program_options_v1.md). This document records the
current implementation before the resolver lands. It changes no behaviour.

Line numbers are from the `artisanal` worktree at the time of the audit.
Companion characterization tests live in
`pkgs/artisanal/test/tui/program_options_characterization_test.dart` (with the
browser-only probe in `program_options_browser_probe*.dart`).

**File abbreviations**

- `program.dart` = `pkgs/artisanal/lib/src/tui/program.dart`
- `renderer.dart` = `pkgs/artisanal/lib/src/tui/renderer.dart`
- `devtools.dart` = `pkgs/artisanal/lib/src/tui/devtools.dart`
- `program_devtools.dart` = `pkgs/artisanal/lib/src/tui/program_devtools.dart`
- `run_program_web.dart` = `pkgs/artisanal/lib/src/web/run_program_web.dart`
- `browser_worker.dart` = `pkgs/artisanal/lib/src/web/browser_worker.dart`
- `browser_worker_client.dart` = `pkgs/artisanal/lib/src/web/browser_worker_client.dart`
- `transport.dart` = `pkgs/artisanal_widgets/lib/src/widgets/app/transport.dart`
- `run_app_io.dart` = `pkgs/artisanal_widgets/lib/src/widgets/app/run_app_io.dart`
- `run_app_web.dart` = `pkgs/artisanal_widgets/lib/src/widgets/app/run_app_web.dart`
- `widget_app.dart` = `pkgs/artisanal_widgets/lib/src/widgets/app/widget_app.dart`
- `prompt.dart` = `pkgs/artisanal/lib/src/tui/bubbles/prompt.dart`
- `examples_registry.dart` = `website/lib/server/examples_registry.dart`
- `generate_native_demos.dart` = `website/tool/generate_native_demos.dart`
- `live_demo_platform_web.dart` = `website/lib/components/live_demo_platform_web.dart`
- `live_demo.dart` = `website/lib/components/live_demo.dart`
- `demo_stage.dart` = `website/lib/components/demo_stage.dart`
- `example_embed.dart` = `website/lib/components/example_embed.dart`
- `examples_index.dart` = `website/lib/components/examples_index.dart`
- `live_demos.dart` = `website/lib/server/live_demos.dart`

## 1. `ProgramOptions` constructor inventory

`ProgramOptions` is declared at `program.dart:288-988`. Its const constructor
is at `program.dart:296-344`. Mechanical extraction of `this.<field>` tokens in
that constructor yields **43 parameters**. The table below has **43 rows**;
each row's default matches the constructor initializer, and each row lists
every runtime read of the field found in `pkgs/artisanal/lib` (including reads
through `TuiRendererOptions` forwarding, debug/DevTools summaries and browser
mapping). Declaration-only mentions and `copyWith` round-trips are excluded
from the read lists and noted separately where relevant.

| # | Field | Type | Default | Runtime reads (file:line) |
| --- | --- | --- | --- | --- |
| 1 | `altScreen` | `bool` | `true` | `program.dart:377` (effectiveScreenMode getter; consumers at `1803`, `2824`, `2837`, `3688`, `4053`), `1785` (setup trace), `3421` & `3430` (Enter/ExitAltScreenMsg static branch), `3504` (PrintLineMsg non-UV fallback), `3954` (`_applyDynamicAltScreen`), `4048` (`_suspend` dynamic restore), `4722` (`println`), `4735` (`printf`); `devtools.dart:455` (`getOptions`); effective-mode result forwarded at `1807`, `3692`, `4057` |
| 2 | `screenMode` | `ScreenMode?` | `null` | `program.dart:376` (`effectiveScreenMode`), consumer sites `1803`, `2824`, `2837`, `3688`, `4053`; assert `342`; forwarded as resolved mode at `1810`, `3695`, `4060`; `devtools.dart:456` (`effectiveScreenMode.name`). Note `program.dart:1855`/`1860` read `TuiRendererOptions.screenMode`, not this field. |
| 3 | `inlineHeight` | `int` | `4` | Forwarded at `program.dart:1811`, `3696`, `4061`; read in renderer geometry `renderer.dart:842`, `917` |
| 4 | `uiAnchor` | `UiAnchor` | `UiAnchor.bottom` | Forwarded at `program.dart:1812`, `3697`, `4062`; read `renderer.dart:845`, `869`, `903`, `944`, `1121`, `1198`, `1415`, `1572`, `1734`, `1748` |
| 5 | `fixedViewport` | `FixedViewport?` | `null` | Assert `program.dart:342`; forwarded at `1813`, `3698`, `4063`; read `renderer.dart:830-831` (plus `TuiRendererOptions` assert `renderer.dart:136`) |
| 6 | `mouse` | `bool` | `false` | `program.dart:3774` (`_effectiveMouseMode`; called from `1786`, `1834`, `3778`, `3972`, `4350`); `devtools.dart:457`; browser mapping `run_program_web.dart:323`, `browser_worker.dart:182`; host binding/worker config `run_program_web.dart:167`, `browser_worker_client.dart:55`, `205`, `browser_worker.dart:125` |
| 7 | `mouseMode` | `MouseMode` | `MouseMode.none` | `program.dart:3773` (`_effectiveMouseMode`, called from `1786`, `1834`, `3778`, `3972`, `4350`); `devtools.dart:458`. View-level override `program.dart:4344-4348` reads `View.mouseMode`, not this field. |
| 8 | `fps` | `int` | `60` | `program.dart:1377` (render-budget frame budget `1000 ~/ fps`), `1787` (setup trace), `1805` (`TuiRendererOptions.fps`), `1880` (`metrics.targetFps`), `2114` (frame-tick interval `(1000 / fps).round()`), `3690` (restore), `4055` (suspend restore); renderer reads via `TuiRendererOptions.fps`: `renderer.dart:180` (`frameTime`, used for rate limiting at `292`, `547`, `1230`), `215`, `510`, `1105` (`targetFps`); `devtools.dart:459`; browser mapping `run_program_web.dart:220`, `322`, `browser_worker.dart:123`, `152`, `180`, `browser_worker_client.dart:203` |
| 9 | `frameTick` | `bool` | `true` | `program.dart:2107` (`_startFrameTickTimer` early return), `2176` (`_syncModelOptionalTimers` stop/start decision); `devtools.dart:460`; browser mapping `run_program_web.dart:321`, `browser_worker.dart:181`, `browser_worker_client.dart:204` |
| 10 | `hideCursor` | `bool` | `true` | `program.dart:1808`, `3693`, `4058` (`TuiRendererOptions.hideCursor = hideCursor && !disableRenderer`), `3924` (`_rendererHandlesCursorLifecycle`); read via renderer options `renderer.dart:253-254`, `486-487`, `600`, `1052-1053`, `1623`, `1752`; `devtools.dart:461` |
| 11 | `bracketedPaste` | `bool` | `false` | `program.dart:1838-1839` (setup enable), `3971` (view-scoped reset), `4342` (view override fallback); `devtools.dart:462`; browser mapping `run_program_web.dart:324`, `browser_worker.dart:183`, `browser_worker_client.dart:206` |
| 12 | `inputTimeout` | `Duration` | `const Duration(milliseconds: 50)` | `program.dart:2550` (UV parser flush timer), `2584` (legacy `KeyParser` flush timer) |
| 13 | `catchPanics` | `bool` | `true` | `program.dart:1626` (`_runInner` recovery selection), `4521` (`_executeCommand` error path); `devtools.dart:463`; forced false by `runProgramDebug` at `4993` |
| 14 | `maxStackFrames` | `int` | `10` | `program.dart:1733` (`_printPanic` frame truncation) |
| 15 | `filter` | `MessageFilter?` | `null` | `program.dart:3263-3264` (`_processMessage` filter) |
| 16 | `interceptor` | `ProgramInterceptor?` | `null` | `program.dart:1256` (DevTools detection), `1266-1268` (`attachDiagnostics`), `1846-1848` (`bindOptions`), `1965` & `2011` (`onStart`), `2892-2898` (`onSend`), `3213-3214` (timing), `3332-3338` (captured-output snapshot / `onProcessed`), `3356-3358` (model snapshot), `3401` (`onProcessed`), `4181` & `4417` (`wantsNativeFrames`), `4228` & `4450` (`onRendered`), `4905` (`onStop`); `devtools.dart:523-525` stores bound options for `getOptions` |
| 17 | `replay` | `ProgramReplay?` | `null` | `program.dart:1791` (trace), `2023-2025` (`_startReplay`; called from `1966`, `2012`) |
| 18 | `blockInputWhileReplay` | `bool` | `false` | `program.dart:1792` (trace), `2034` (trace), `2514` (`_handleInput` drop guard) |
| 19 | `signalHandlers` | `bool` | `true` | `program.dart:1822-1827` (`_setupSignalHandlers`) |
| 20 | `sendInterrupt` | `bool` | `true` | `program.dart:2220` (`_handleBackendShutdown`), `2251` (SIGINT handler) |
| 21 | `sendSuspendSignal` | `bool` | `true` | `program.dart:4041` (`_suspend`) |
| 22 | `startupTitle` | `String?` | `null` | `program.dart:1797-1799` (OSC 0 write at setup), `3877` (`_restoreWindowTitle`), `3967` (`_resetViewScopedTerminalMetadata`), `4305` (`_applyViewMetadata` fallback) |
| 23 | `input` | `Stream<List<int>>?` | `null` | `program.dart:2338` (`_startInputListener` custom-stream precedence over TTY/terminal input) |
| 24 | `output` | `void Function(String)?` | `null` | `program.dart:1775` (`platform.createDefaultTerminal(output:)`), `2870` (`_shouldRunStartupProbes` callback gate) |
| 25 | `disableRenderer` | `bool` | `false` | `program.dart:1852-1853` (`SimpleTuiRenderer`), `1790` (trace), `1807-1808`, `3692-3693`, `4057-4058` (renderer options), `2805` & `2821` (probes skip), `3924` (cursor lifecycle) |
| 26 | `ansiCompress` | `bool` | `false` | Forwarded at `program.dart:1809`, `3694`, `4059`; read `renderer.dart:311`, `581`, `1403`, `1882` |
| 27 | `useUltravioletRenderer` | `bool` | `true` | `program.dart:1788` (trace), `1854-1855` (renderer selection; fixed mode forces UV), `2806` & `2822` (probes skip); `devtools.dart:466` |
| 28 | `useUltravioletInputDecoder` | `bool` | `true` | `program.dart:1789` (trace), `2504` (trace pending parser), `2524` (decoder branch), `2807` & `2823` (probes skip); `devtools.dart:467`; forced true by browser translation `run_program_web.dart:325` and `browser_worker.dart:184` |
| 29 | `startupProbes` | `bool?` | `null` | `program.dart:2824-2825` (post-render inline gate), `2866-2871` (`_shouldRunStartupProbes` explicit override / `output` / `platform.canProbeTerminal`); pre-render probe path `2804-2817` uses `_shouldRunStartupProbes` without the inline gate |
| 30 | `autoProgramStatus` | `bool` | `false` | `program.dart:4763` (`_emitAutoProgramStatus`, called during cleanup `4895`) |
| 31 | `programStatusApp` | `String?` | `null` | `program.dart:4773` (`_emitAutoProgramStatus`; invalid value falls back to null at `4776-4780`) |
| 32 | `hotReload` | `bool?` | `null` | `program.dart:4574-4578` (`_shouldInitializeHotReload`, called from `1967`, `2017`); `devtools.dart:464` |
| 33 | `diagnostics` | `ProgramDiagnosticsOptions?` | `null` | `program.dart:1254-1268` (`_resolved` constructs `ProgramDiagnostics` with `options?.maxMessages ?? 500` and `ProgramDevToolsController` when not product; `1266-1268` attaches DevTools interceptor), `1605` (`captureOutput` OR) |
| 34 | `captureOutput` | `bool` | `false` | `program.dart:1604-1617` (`runZoned` print interception) |
| 35 | `cancelSignal` | `Future<void>?` | `null` | `program.dart:1680-1685` (`_setupCancelListener`; sets `_cancelled` and `_quit()`; cancellation throws `ProgramCancelledError` at `1655`, `1673`) |
| 36 | `environment` | `List<String>?` | `null` | **No runtime reads.** Only declaration `program.dart:618`, `copyWith` `750`, clearing pass-through `974`. Dead config (see below). |
| 37 | `inputTTY` | `bool` | `false` | `program.dart:1774` (`createDefaultTerminal`), `2339` (`_startInputListener` selects `_openTtyInput()` unless `SplitTerminal`); host rewrites at `1072`, `1086`, `1100`, `1116` |
| 38 | `movementCapsOverride` | `({bool useTabs, bool useBackspace})?` | `null` | **No runtime reads.** Only declaration `program.dart:636`, `copyWith` `752`, clearing pass-through `905`, `918`, `976-978`. Dead config at the `ProgramOptions` level; `TuiRendererOptions` has a separate field (`renderer.dart:776`, `787`, read at `1109`) that `Program` never populates. |
| 39 | `shutdownSharedStdinOnExit` | `bool` | `true` | `program.dart:4918-4920` (`_cleanup` shuts down shared stdin) |
| 40 | `metricsInterval` | `Duration` | `const Duration(seconds: 1)` | `program.dart:2086` (`_startMetricsTimer` skip if `<= zero`), `2092` (`Timer.periodic`), `2161` (`_syncModelOptionalTimers`); start at `2169`, stop at `2162`, `2171`, `3650`, `4018` |
| 41 | `renderBudget` | `RenderBudgetOptions` | `const RenderBudgetOptions()` | `program.dart:1376` (lazy `RenderBudgetController(options:)`); derived budget `options.frameBudget ?? 1000 ~/ fps` in `degradation.dart:89-90`; `devtools.dart:468` stringifies it in `getOptions` |
| 42 | `nowProvider` | `DateTime Function()` | `_defaultNowProvider` (`DateTime.now()`, `program.dart:346`) | `program.dart:1467` (`_now()`); `_now()` call sites `2119`, `2124` (frame ticks), `2304` (resize coalescer), `2885`, `2972`, `3219` (queue/input timing) |
| 43 | `agent` | `AgentOptions?` | `null` | `program.dart:1270-1286` (`AgentRuntime` construction when enabled), `3012-3017` (`_startAgentTransportIfEnabled`) |

### Overlapping and parallel fields

#### `altScreen` vs `screenMode` (+ `inlineHeight`, `uiAnchor`, `fixedViewport`)

- **The declared precedence** lives in `ProgramOptions.effectiveScreenMode`
  (`program.dart:374-378`): if `screenMode != null`, return it; otherwise
  `altScreen ? fullScreen : inline`. Constructor asserts
  `screenMode != ScreenMode.fixed || fixedViewport != null`
  (`program.dart:341-344`) but only in debug builds.
- **Where `effectiveScreenMode` wins:** renderer-option construction in
  `_setup` (`program.dart:1803`), `_restoreTerminal` (`3688`) and `_suspend`
  (`4053`) — the resolved mode drives `TuiRendererOptions.screenMode`,
  `altScreen`, inline geometry and renderer selection (`1854-1863`); startup
  probe gates at `2824` and `2837` also use it. In the renderer,
  `TuiRendererOptions.isInline/isBounded` (`renderer.dart:172-177`) and
  `_viewportGeometry` (`renderer.dart:827-849`) consume `screenMode`,
  `fixedViewport`, `inlineHeight`, `uiAnchor`. `inlineAuto` currently reuses
  `inlineHeight` (`program.dart:241-245` doc, `renderer.dart:842`).
- **Where raw `_options.altScreen` still wins (precedence leak):**
  `EnterAltScreenMsg`/`ExitAltScreenMsg` (`program.dart:3421`, `3430`),
  `PrintLineMsg` non-UV fallback (`3504`), `_applyDynamicAltScreen`
  (`3953-3954`), `_suspend` dynamic alt-screen restore (`4048`), and
  `Program.println`/`printf` gating (`4722`, `4735`). The setup trace also
  logs the raw `altScreen` rather than the resolved mode (`1785`).
  Consequences to preserve or deliberately fix in stage 3:
  - `ProgramOptions(screenMode: ScreenMode.inline)` with the default
    `altScreen: true` renders inline (no renderer alt-screen entry) but
    `PrintLineMsg` on a non-UV renderer is silently dropped, `println` no-ops,
    `View(altScreen: ...)` overrides are ignored by `_applyDynamicAltScreen`,
    and `EnterAltScreenMsg` takes the static-alt-screen branch without tracking
    `_appliedDynamicAltScreen`.
  - `ProgramOptions(altScreen: false, screenMode: ScreenMode.fullScreen)`
    renders full-screen but `PrintLineMsg` takes the inline fallback and
    `println`/view overrides behave as if inline.
  - The characterization test pins both directions via
    `_PrintThenQuitModel`.
- **`fixedViewport` release behaviour:** when `screenMode: fixed` and
  `fixedViewport == null`, debug asserts fail only; in release,
  `_viewportGeometry` falls back to the inline geometry (`renderer.dart:830-848`),
  while `_createRenderer` forces the UV renderer for fixed mode (`1854-1855`).

#### `mouse` vs `mouseMode`

- Decided in `Program._effectiveMouseMode` (`program.dart:3772-3775`):
  `mouseMode` wins when it is anything other than `MouseMode.none`; otherwise
  `mouse == true` selects `MouseMode.cellMotion`; otherwise `none`.
  - `mouse: true, mouseMode: MouseMode.none` (the default `mouseMode`) still
    enables cell motion; there is no way to express “`mouseMode` explicitly
    none suppresses `mouse: true`”. The field doc at `program.dart:385`
    overstates `mouseMode` precedence when its value is `none`.
  - `mouse: false, mouseMode: allMotion` enables all-motion tracking.
  - A rendered `View.mouseMode` overrides both through
    `program.dart:4344-4348`.
- Read sites: `program.dart:3773-3774` (effective mode), `1786` and `1834`
  (traces in setup), `devtools.dart:457-458` (both reported separately).

#### `fps` reads

| Purpose | Site |
| --- | --- |
| Render budget frame budget | `program.dart:1377` — lazy `RenderBudgetController` gets `Duration(milliseconds: 1000 ~/ fps)` unless `renderBudget.frameBudget` overrides (`degradation.dart:89-90`) |
| Frame-tick interval | `program.dart:2114` — `(1000 / fps).round()` ms per `FrameTickMsg` |
| Renderer pacing / throttling | forwarded via `TuiRendererOptions.fps` at `program.dart:1805`, `3690`, `4055`; `renderer.dart:180` (`frameTime = 1000 ~/ fps`) used at `renderer.dart:292`, `547`, `1230` |
| Metrics target rate | `program.dart:1880` (`metrics.targetFps`); renderer constructors `renderer.dart:215`, `510`, `1105` |
| Debug/trace dumps | `program.dart:1787` setup trace; `devtools.dart:459` `getOptions` |
| Browser translation | `run_program_web.dart:220`, `322`; `browser_worker.dart:123`, `152`, `180`; `browser_worker_client.dart:203` |

Validation note: `ProgramOptions.fps` is asserted in 1–120 at construction
(`program.dart:340`) only in non-product builds. The field comment at
`program.dart:404` says the value “is clamped to the range 1-120”, which is
false — release builds accept out-of-range values and will fail later at
`1000 ~/ fps` or timer interval computation.

#### `frameTick` reads and timer lifecycle

- Direct reads: `program.dart:2107` in `_startFrameTickTimer()` and
  `program.dart:2176` in `_syncModelOptionalTimers()`. No other runtime read.
- Timer start: `_startFrameTickTimer` (`2105-2134`), gated by
  `_options.frameTick` (`2107`) and `FrameTickModel.wantsFrameTicks`
  (`2108-2110`); it is called from `_syncModelOptionalTimers` (`2184`),
  which runs after the first render (`1963`, `2004`), after each model
  update (`3362`), on terminal restore (`3714`) and after suspend (`4078`).
- Timer stop/cancel: `_stopFrameTickTimer` (`2143-2148`) called from
  `_syncModelOptionalTimers` (`2177`, `2186`), `_releaseTerminal` (`3651`),
  `_suspend` (`4019`); cleanup cancels directly (`4829-4830`).
- Demand gating: models implementing `FrameTickModel` with
  `wantsFrameTicks == false` suppress the timer even when `frameTick: true`
  (`2108-2110`, `2179-2182`). Contrary to the v1 plan text (“no model in the
  repo implements it”), `WidgetApp` implements it (`widget_app.dart:331`,
  `wantsFrameTicks => handleFrameTick`, default false), as does
  `createModel` (`model.dart:455`). Raw example TEA models generally do not.
- Browser defaults pass `frameTick: false` explicitly through
  `BrowserRunOptions` defaults (`run_program_web.dart:34`, `321`), so browser
  demos opt in via registry `browser.frameTick`.

#### Dead config and copy/clearing sentinels

- **Dead fields (`ProgramOptions` level):**
  - `environment` — declared `program.dart:618`, copied at `750`, passed
    through clearing at `974`, but never read by `Program` or passed to
    `createDefaultTerminal` (`1773-1776`), `ExecProcessMsg` (uses its own
    `environment` at `3532`, `3540`, `3583`), or `TuiRendererOptions` (the UV
    renderer reads the platform environment at `renderer.dart:1070`). Its
    doc says “environment variables to use for terminal setup” (`617`).
  - `movementCapsOverride` — declared `program.dart:636`, copied at `752`,
    passed through clearing at `905`, `918`, `976-978`, but never forwarded
    into `TuiRendererOptions` (`1804-1814`, `3689-3699`, `4054-4064`).
    `TuiRendererOptions.movementCapsOverride` (`renderer.dart:776`, `787`)
    is read at `renderer.dart:1109`, but `Program` leaves it null, so the
    renderer always calls `terminal.optimizeMovements()`.
- **`copyWith` cannot clear any nullable field.** `program.dart:666-760` uses
  `field ?? this.field` for all 16 nullable fields (`screenMode`,
  `fixedViewport`, `filter`, `interceptor`, `replay`, `startupTitle`, `input`,
  `output`, `startupProbes`, `programStatusApp`, `hotReload`, `diagnostics`,
  `cancelSignal`, `environment`, `movementCapsOverride`, `agent`). Passing
  `null` is indistinguishable from omitting the argument.
- **Clearing sentinel:** `_copyClearingNullable` (`program.dart:907-987`)
  uses the private `_retainValue = Object()` sentinel (`program.dart:289`) to
  distinguish “clear” from “retain” for 12 fields: `filter`, `interceptor`,
  `replay`, `startupTitle`, `input`, `output`, `startupProbes`,
  `autoProgramStatus`, `programStatusApp`, `cancelSignal`,
  `movementCapsOverride`, `agent`. The public helpers that route through it:
  `withoutFilter` (`783`), `withoutStartupTitle` (`803`),
  `withoutStartupProbeOverride` (`820`), `withAutoProgramStatus` (`827`),
  `withoutAutoProgramStatus` (`831`), `withoutInput` (`838`),
  `withoutOutput` (`845`), `withoutAgent` (`866`), `withoutReplay` (`893`),
  `withoutInterceptor` (`896`), `withoutCancelSignal` (`900`),
  `withoutMovementCapsOverride` (`904`). The remaining helpers call
  `copyWith` directly.
- **Bug preserved in the baseline:** `_copyClearingNullable`'s constructor
  call (`program.dart:921-986`) **omits `captureOutput`, `hotReload` and
  `diagnostics`**. Every clearing helper listed above therefore silently
  resets `captureOutput` to `false`, `hotReload` to `null` (auto) and
  `diagnostics` to `null`, even though those fields were set on the source
  options and are preserved by `copyWith`-based helpers. Example:
  `ProgramOptions(captureOutput: true, hotReload: true,
  diagnostics: ...).withoutInput()` loses all three. The characterization
  test pins this.
- **Nullable fields with no clearing path at all:** `screenMode`,
  `fixedViewport`, `hotReload`, `diagnostics`, `environment` (neither
  `copyWith` nor a `without*` helper can reset them; treat as explicit v1
  reset operations).

#### Other doc/comment mismatches found during the audit (not edited)

- `fps` comment claims clamping (`program.dart:404`); only a debug assert
  exists (`340`).
- `environment` comment claims terminal-setup use (`617`); no reads.
- `movementCapsOverride` comment claims UV renderer use (`629-636`); not
  forwarded.
- `altScreen` comment says it is ignored when `screenMode` is set (`350-352`);
  raw reads at `3421`, `3430`, `3504`, `3954`, `4048`, `4722`, `4735` still
  use it.
- `mouse` comment says `mouseMode` takes precedence when set (`385-394`);
  because the default `mouseMode` is `none`, `mouse: true` still applies when
  `mouseMode` is `none`.
- `startupProbes` comment says inline modes skip auto-probing unless true
  (`571-573`); the post-render probes do (`2824-2825`), but the pre-render
  `BackgroundColorProbe` path (`2804-2817`) only checks
  `_shouldRunStartupProbes` and can run in inline mode when
  `platform.canProbeTerminal(term)` is true (e.g. native `BackendTerminal`).

## 2. Launcher variants

All four entry points eventually run `Program<M>.run()`, which returns
`Future<void>`. `Program` has one public constructor and one private
`_resolved` constructor used by `runProgramDebug`.

| Entry point | Signature | Return | Host resolution / panic policy |
| --- | --- | --- | --- |
| `Program<M>` (`program.dart:1235-1245`, target of `runProgram`/`runProgramWithResult`) | `Program(M initialModel, {ProgramOptions options = const ProgramOptions(), ProgramHost? host, TuiTerminal? terminal, TuiRenderer? renderer})` | Constructor; `run()` is `Future<void>` (`1578`) | Calls `_resolveProgramHost` (`1243`, `1131-1148`); asserts `host` and `terminal` are not both supplied (`1136-1139`). Options come straight from the binding; `options.catchPanics` (default true) selects `_runWithPanicRecovery` (`1626-1630`) vs `_runWithoutPanicRecovery` (`1660-1676`). |
| `runProgram<M>` (`program.dart:4933-4948`) | `Future<void> runProgram<M extends Model>(M model, {ProgramOptions options = const ProgramOptions(), ProgramHost? host, TuiTerminal? terminal, TuiRenderer? renderer})` | `Future<void>` | Constructs `Program<M>` and awaits `run()`. Panic policy comes from resolved `options.catchPanics` / host rewrites; no extra override. Return value (final model) is discarded. |
| `runProgramWithResult<M>` (`program.dart:4951-4967`) | `Future<M> runProgramWithResult<M extends Model>(M model, {ProgramOptions options = const ProgramOptions(), ProgramHost? host, TuiTerminal? terminal, TuiRenderer? renderer})` | `Future<M>` | Same as `runProgram`, then returns `program.finalModel ?? model` (`4966`). `finalModel` is captured in `_cleanup` (`4816`) before `_model` is cleared (`4915`). **Caught panics resolve normally**, so a caught failure returns the final/initial model rather than throwing; `ProgramCancelledError` still throws. |
| `runProgramDebug<M>` (`program.dart:4979-4998`) | `Future<void> runProgramDebug<M extends Model>(M model, {ProgramOptions? options, ProgramHost? host, TuiTerminal? terminal})` | `Future<void>` | No `renderer` parameter. Treats `options ?? const ProgramOptions()` (`4986`), calls `_resolveProgramHost` itself (`4985-4989`), then builds a new `ProgramHostBinding` with `resolved.options.withoutCatchPanics()` (`4992-4995`) and calls `Program._resolved`. Effective `catchPanics` is always `false`, applied **after** host resolution, even if caller or custom host set `catchPanics: true`. Host resolver is called once and sees pre-preset options. |

**Debug panic-policy mechanism verified:** `runProgramDebug` does not use the
public `Program` constructor (which would resolve the host again). It resolves
the host first, then forces `withoutCatchPanics()` on the resolved binding at
`program.dart:4993`; `withoutCatchPanics()` is `copyWith(catchPanics: false)`
(`765`). `_runWithoutPanicRecovery` (`1660-1676`) sets `_runFailed = true` and
rethrows setup/init/loop exceptions while still restoring the terminal in
`finally`; command errors rethrow at `4525-4527` when `catchPanics` is false.
The characterization test pins both the host resolver's pre-preset view and the
forced throw. With `catchPanics: true`, `_runWithPanicRecovery` (`1634-1657`)
stores `_panic`, restores the terminal, prints the panic via
`platform.stderrWriteln` (`1689-1760`), and returns normally.

`runProgramDebug`'s lack of `renderer:` is a functional difference from
`runProgram`/`runProgramWithResult` (the v1 plan's single `ProgramOption` list
would move custom renderer binding to the host).

## 3. Host translation layers

### Browser: `BrowserRunOptions` → `ProgramOptions`

`BrowserRunOptions` (`run_program_web.dart:26-104`) is browser-only and cannot
be compiled on the VM (`dart:js_interop`/`package:web`). Defaults are read by
the web characterization probe and asserted under Chrome.

| Source (`BrowserRunOptions`) | Default | Target (`ProgramOptions` at `run_program_web.dart:320-326`) | When caller is silent |
| --- | --- | --- | --- |
| `frameTick` (`77`) | `false` | `frameTick` | `ProgramOptions.frameTick = false` (differs from core default `true`) |
| `fps` (`80`) | `60` | `fps` | `60` |
| `mouse` (`87`) | `false` | `mouse` | `false`; `mouseMode` stays `none` (so effective mouse is none) |
| `bracketedPaste` (`94`) | `true` | `bracketedPaste` | `true` (differs from core default `false`) |
| — (forced) | — | `useUltravioletInputDecoder: true` | Always true; caller cannot turn it off through `BrowserRunOptions` |
| All other `ProgramOptions` fields | — | Constructor defaults | Including `altScreen: true`, `mouseMode: none`, `hideCursor: true`, `startupProbes: null`, `diagnostics: null`, `captureOutput: false`, `signalHandlers: true`, `shutdownSharedStdinOnExit: true` |
| `fontSize` (`43`) / `fontFamily` (`46`) | `14` / `'monospace'` | `CanvasTerminalRenderer` (`run_program_web.dart:179-183`) | Renderer-only; not a `ProgramOptions` field |
| `canvasId` / `containerId` / `container` (`53-65`) | `null` | `BrowserHostBinding` elements (`160-171`) | Host DOM only |
| `appendToBody` (`69`) | `true` | `BrowserHostBinding.appendToBody` (`166`) | Host DOM only |
| `autofocus` / `captureTab` (`97`, `103`) | `false` / `false` | `BrowserHostBinding` (`169-170`) | Host DOM only |

Additional browser translation facts:

- The custom `WebUltravioletRenderer` is constructed with
  `TuiRendererOptions(fps: _options.fps, altScreen: false, hideCursor: true)`
  (`run_program_web.dart:217-226`), ignoring the `ProgramOptions` default
  `altScreen: true` / `effectiveScreenMode == fullScreen` that the program
  itself still believes it has. Because `_setupRenderer` prefers the custom
  renderer (`program.dart:1869-1875`), the `TuiRendererOptions` built at
  `program.dart:1804-1814` is discarded; `Program` still applies raw
  `_options.altScreen` logic (e.g. `println` no-ops).
- Browser worker host duplicates the same defaults in
  `browser_worker_client.dart:196-207` (sends `fps`, `frameTick`, `mouse`,
  `bracketedPaste`, font fields) and `browser_worker.dart:121-126`
  (`fontSize ?? 14`, `fontFamily ?? 'monospace'`, `fps ?? 60`,
  `frameTick ?? false`, `mouse ?? false`, `bracketedPaste ?? true`), then
  constructs `ProgramOptions` at `browser_worker.dart:179-185` with
  `useUltravioletInputDecoder: true` and renderer at `149-158` with
  `altScreen: false`, `hideCursor: true`.
- `runBrowserProgram` is a compatibility wrapper awaiting
  `startBrowserProgram(...).exited` (`run_program_web.dart:195-200`).
- `BrowserRunOptions.mouse`/`bracketedPaste` also configure DOM input
  gating in `BrowserHostBinding` (`run_program_web.dart:160-171`,
  `browser_host_binding.dart:164-165`), so they are both host DOM flags and
  runtime `ProgramOptions`.

### Widgets: defaults and title inference

| Layer | Behaviour | Evidence |
| --- | --- | --- |
| `defaultWidgetProgramOptions` | `altScreen: true`, `mouseMode: MouseMode.allMotion`, `startupProbes: false`, `diagnostics: ProgramDiagnosticsOptions(captureOutput: false)`; every other field takes core `ProgramOptions` defaults (`fps: 60`, `frameTick: true`, `hideCursor: true`, `catchPanics: true`, etc.). Note `ProgramDiagnosticsOptions.captureOutput` defaults to `true` in the class (`program_devtools.dart:19`); widget defaults explicitly override it to `false`. | `transport.dart:18-23` |
| `runWidgetApp` IO, `ArtisanalApp` | Resolves `(options ?? defaultWidgetProgramOptions).copyWith(startupTitle: options?.startupTitle ?? app.title)`: caller `startupTitle` wins, else `ArtisanalApp.title`, else retained/null. Also `ArtisanalApp.view()` publishes the same `title` as `View.windowTitle` (`artisanal_app.dart:183-205`), so after the first render `_applyViewMetadata` (`program.dart:4302-4306`) uses the View title and falls back to `_options.startupTitle` when absent. Calls `app.dispose()` in `finally`. | `run_app_io.dart:47-80`, specifically `54-56`; `artisanal_app.dart:119-120`, `182-209` |
| `runWidgetApp` IO, other `WidgetApp` | `options ?? defaultWidgetProgramOptions`; no title inference; `app.dispose()` in `finally`. | `run_app_io.dart:69-79` |
| `serveWidgetApp` IO | `resolvedOptions = options ?? defaultWidgetProgramOptions`; no `ArtisanalApp.title` injection (only `View.windowTitle` after rendering). Passes same options to `BrowserTerminalHostServer.serveProgram` and `SocketTerminalHostServer.serveProgram`. | `run_app_io.dart:94-141`, `113`, `116-139` |
| `runWidgetApp` web | Delegates to `runBrowserProgram(app, options: BrowserRunOptions)` with **browser defaults** (`frameTick: false`, `bracketedPaste: true`, `mouse: false`, `fps: 60`), not `defaultWidgetProgramOptions`; only `app.dispose()` after. Widget defaults (`mouseMode: allMotion`, `startupProbes: false`, diagnostics) are not applied on web. | `run_app_web.dart:8-17` |
| `runWidgetApp`/`serveWidgetApp` stub | Throws `UnsupportedError`. | `run_app_stub.dart:4-32` |
| Widget test harness | `WidgetTester` builds `ProgramOptions(altScreen: …, hideCursor: false, mouse: true, disableRenderer: !enableRenderer, useUltravioletRenderer: enableRenderer, startupProbes: false, signalHandlers: false, catchPanics: false, interceptor: …, diagnostics: ProgramDiagnosticsOptions(...))`. | `pkgs/artisanal_widgets/lib/src/widgets/testing/widget_tester.dart:648-678` |
| Flutter app shell (adjacent consumer) | `WidgetAppBinding` uses `options ?? defaultWidgetProgramOptions`; `ArtisanalAppBinding` repeats the same title rule `base.copyWith(startupTitle: options?.startupTitle ?? app.title)`. | `pkgs/flutter_artisanal/lib/src/widget_app_controller.dart:45-49`, `83-89` |

Widget title flow at runtime: `_setup` writes raw OSC 0 only when `startupTitle
!= null` (`program.dart:1797-1800`), while `_applyViewMetadata` applies
`View.windowTitle` or falls back to `startupTitle` (`4302-4306`, `3877`,
`3967`). On web widget runs there is no `startupTitle` injection (BrowserRunOptions
has no title field), though `View.windowTitle` still carries `ArtisanalApp.title`
into view metadata.

### Every `options.copyWith(...)` / options rewrite in `pkgs/artisanal/lib`

Grep across `pkgs/artisanal/lib/src` found these `ProgramOptions` rewrites
(all other `copyWith` hits are for other types such as styles, views,
dialogs, markdown options, and `AgentOptions`):

| Site | Rewrite | Notes |
| --- | --- | --- |
| `program.dart:1072` (`_StdioProgramHost.resolve`) | `inputTTY: inputTTY || options.inputTTY` | Host `inputTTY` flag is ORed with caller `inputTTY`; default `ProgramHost.stdio()` preserves caller value. |
| `program.dart:1086` (`_TerminalProgramHost.resolve`) | `inputTTY: false` | Explicit terminal owns its input source. |
| `program.dart:1100` (`_BackendProgramHost.resolve`) | `inputTTY: false` | Backend terminal owns its input source; also covers bridge/json/websocket/socket hosts via `ProgramHost.backend`. |
| `program.dart:1116` (`_SplitProgramHost.resolve`) | `inputTTY: false` | Split terminal provides control/input path. |
| `program.dart:4993` (`runProgramDebug`) | `resolved.options.withoutCatchPanics()` → `copyWith(catchPanics: false)` | Applied after host resolution; see launcher table. |
| `devtools.dart:523-525` (`ArtisanalDevTools.bindOptions`) | none (stores the reference) | Called from `program.dart:1846-1848`; `ext.artisanal.getOptions` at `devtools.dart:448-471` reads 13 fields (`altScreen`, `effectiveScreenMode.name`, `mouse`, `mouseMode.name`, `fps`, `frameTick`, `hideCursor`, `bracketedPaste`, `catchPanics`, `hotReload`, `captureOutput`, `useUltravioletRenderer`, `useUltravioletInputDecoder`, `renderBudget.toString()`). |
| Hot reload | none | Only `hotReload` read at `program.dart:4574`; no options rewrite. |

No other file under `pkgs/artisanal/lib` mutates `ProgramOptions` after
construction. Note that `Program` also accepts view-level metadata overrides
(`View.altScreen`, `View.bracketedPaste`, `View.mouseMode`, `View.windowTitle`)
through `_applyViewMetadata` (`program.dart:4301-4360`), which is separate
from `ProgramOptions` mutation.

### Other preset/default construction sites inside `pkgs/artisanal/lib`

| Site | Options constructed | Notes |
| --- | --- | --- |
| `pkgs/artisanal/lib/src/tui/bubbles/prompt.dart:33-44` `promptProgramOptions` | `altScreen: false`, `hideCursor: false`, `fps: 20`, `mouse: false`, `bracketedPaste: false`, `signalHandlers: true`, `sendInterrupt: true`, `useUltravioletRenderer: false`, `useUltravioletInputDecoder: false`, `shutdownSharedStdinOnExit: false` | Shared prompt preset; `frameTick` remains core `true`. Used as fallback in prompt helpers `86`, `103`, … |
| `prompt.dart:50-61` `dataTablePromptOptions` | Same as above with `mouse: true` | Note `mouseMode` remains `none`, so effective mode is cell motion via `_effectiveMouseMode`. |
| `prompt.dart:63-74` `textareaPromptOptions` | `altScreen: true`, `hideCursor: true`, `fps: 60`, `mouse: false`, `bracketedPaste: true`, `signalHandlers: true`, `sendInterrupt: true`, `useUltravioletRenderer: true`, `useUltravioletInputDecoder: true`, `shutdownSharedStdinOnExit: false` | |
| `pkgs/artisanal/lib/src/io/uv_console.dart:59-68` `_optionsWithAnchor` | `screenMode: ScreenMode.inline`, `inlineHeight: 3`, `uiAnchor: anchor`, `fps: 20`, `hideCursor: true`, `startupProbes: false` | Used for `UVConsole.spin` via `runProgram(model, options: _optionsWithAnchor(anchor))` at `103`. |
| `pkgs/artisanal/lib/src/terminal/browser_host.dart:88-92` | `const ProgramOptions(altScreen: false, frameTick: false, signalHandlers: false)` | Default for `BrowserTerminalHostServer.serveProgram`; caller `options` passed through to `runProgram` with `webSocketHost(socket)` at `102-106`. |
| `pkgs/artisanal/lib/src/terminal/socket_host.dart:66-70` | `const ProgramOptions(altScreen: false, frameTick: false, signalHandlers: false)` | Default for `SocketTerminalHostServer.serveProgram`; passed with `socketHost(socket, ...)` at `78-88`. |
| `pkgs/artisanal/lib/src/cli/examples_picker.dart:176-177` | bare `runProgram<Model>(model)` | Interactive picker uses all core defaults. |

### Website: registry fields duplicating program requirements

`website/scripts/examples.json` currently has 229 entries, 176 of them
`browser.supported: true`. Browser registry keys and counts:

| Registry field (`browser.*`) | Count / lines | Consumption |
| --- | --- | --- |
| `frameTick` | 45 entries declare it, 35 `true` / 10 `false` (e.g. `examples.json:1771`, `1827`, `1845`, `2534`, `3616`) | Parsed into `ExampleEntry.frameTick` (`examples_registry.dart:48`); collected into generated `nativeDemoFlags` / `nativeWidgetFlags` (`generate_native_demos.dart:576`, `827-828`); `live_demo_platform_web.dart:174`, `208` passes `flags?.frameTick ?? false` to `BrowserRunOptions.frameTick`; `LiveDemo`/`DemoStage` also exposes `data-frame-tick` (`demo_stage.dart:165`). For docs/console snippets the generator infers `frameTick` by source scan (`facts.frameTick || facts.names.contains('FrameTickMsg')`, `generate_native_demos.dart:170`). |
| `mouse` | 17 entries declare `true` (e.g. `examples.json:1846`, `2159`, `3503`) | Parsed into `ExampleEntry.mouse` (`examples_registry.dart:49`); passed through `ExampleEmbed` (`example_embed.dart:43`) / `ExamplesIndex` (`examples_index.dart:115`) → `LiveDemo.mouse` (`live_demo.dart:21`, `40-41`) → `DemoStage.mouse` (`demo_stage.dart:14`, `22-23`), where it only sets `data-mouse` (`demo_stage.dart:166`) and triggers session restart on change (`56-60`). **It does not reach the runtime**: `live_demo_platform_web.dart:171` and `:205` hardcode `mouse: true` in `BrowserRunOptions` for every TEA and widgets demo. The `LiveDemo` comment claiming “native client path bakes frameTick/mouse behavior into BrowserRunOptions” (`live_demo.dart:38-39`) is only true for `frameTick`. |
| `height` | 1 entry (`uv-tui-demo`, `height: 560`, `examples.json:1772`) | Parsed as `ExampleEntry.browserHeight` (`examples_registry.dart:50`); used for CSS stage height via `ExampleEmbed` (`example_embed.dart:41`) and `DemoStage` (`demo_stage.dart:172`), and recorded in `live_demo_meta.json`/`LiveDemoMeta` (`generate_native_demos.dart:577`, `860-861`; `live_demos.dart:30-47`). It is not passed to `BrowserRunOptions`; canvas grid size is derived from the measured container in `live_demo_platform_web.dart:388-406`. |
| Other duplicated runtime-ish fields | `port` (45), `answers` (2), `kind`, `entryId`, `entrySource`, `entrySymbol`, `modelFactory` | `entryId`/`kind` select registry and demo runner; `answers` scripts console snippets; `port` renders the corresponding TUI catalog example (`ExampleEntry.port`, `examples_registry.dart:72`). None of these are `ProgramOptions` fields except the three above plus derived `frameTick`. |

Live demo construction (`live_demo_platform_web.dart:164-175` TEA and
`:198-209` widgets) hardcodes `fontSize: 14`, `fontFamily: 'monospace'`,
`autofocus: false`, `mouse: true`, `fps: 60`, `bracketedPaste: true` and
supplies only `frameTick` from the registry flags. `live_demo_platform_web.dart:141-144`
chooses the native TEA vs widgets registry by demo id.

## 4. Defaults summary

### Native bare `runProgram(model)` (layer-1 baseline)

`runProgram(model)` with no `options`/`host` creates `Program` with
`ProgramOptions()` defaults (`program.dart:296-344`) and `host == null`:

- **Screen/layout:** `effectiveScreenMode == ScreenMode.fullScreen`
  (`altScreen: true`, `screenMode: null`), `inlineHeight: 4`,
  `uiAnchor: bottom`, `fixedViewport: null`.
- **Input:** custom `input: null` → terminal input (`2338-2342`); `inputTTY:
  false` → default `StdioTerminal` via `platform.createDefaultTerminal`
  (`1773-1776`); `inputTimeout: 50ms`; `bracketedPaste: false`; `mouse:
  false`, `mouseMode: none` (no mouse tracking); `sendInterrupt: true`
  (SIGINT → `InterruptMsg`); `signalHandlers: true` (SIGINT/SIGWINCH +
  SIGTERM/SIGHUP watchers installed at `2245-2288`; backend/terminal
  lifecycle listeners always installed at `1821`).
- **Output/rendering:** `output: null` (terminal stdout), `disableRenderer:
  false`, `useUltravioletRenderer: true` (UV renderer), `ansiCompress:
  false`, `hideCursor: true`, `fps: 60`, `renderBudget:
  const RenderBudgetOptions()` (disabled; frame budget derived `1000 ~/
  60` = 16 ms), `metricsInterval: 1s`, `nowProvider: DateTime.now`.
  `_createRenderer` picks `UltravioletTuiRenderer` for fullScreen
  (`1854-1859`), which enters the alt screen and hides the cursor.
- **Ticking:** `frameTick: true` → 60-fps timer (`(1000/60).round()` = 17 ms
  interval) unless the model implements `FrameTickModel` with
  `wantsFrameTicks == false`; `metricsInterval: 1s` timer starts unless a
  `RenderMetricsModel` opts out or interval is `<= Duration.zero`.
- **Lifecycle/errors:** `catchPanics: true`, `maxStackFrames: 10`; caught
  panics restore the terminal, print to stderr and return normally (so
  `runProgramWithResult` still returns a model); `ProgramCancelledError` is
  thrown for `cancelSignal`; `hotReload: null` (auto-detect VM service);
  `shutdownSharedStdinOnExit: true`; `autoProgramStatus: false`;
  `programStatusApp: null`; `diagnostics: null`; `captureOutput: false`
  (unless diagnostics enables it); `agent: null` (inert); `filter: null`,
  `interceptor: null`, `replay: null`, `blockInputWhileReplay: false`;
  `startupTitle: null`.
- **Startup probes:** `startupProbes: null` → auto:
  `_shouldRunStartupProbes` (`2864-2873`) returns false if terminal is
  non-ANSI/non-terminal, or if `output != null` unless probe explicitly
  `true`, else `platform.canProbeTerminal(term)` (true for `StdioTerminal`,
  `SplitTerminal`, `TtyTerminal`, `BackendTerminal` on native/platform_io;
  false on web/stub). Pre-render `BackgroundColorProbe` runs when auto is
  allowed; post-render probes run only in fullscreen mode unless
  `startupProbes == true` (`2824-2825`), with 120 ms per-probe timeouts.
- **Dead/ignored native fields:** `environment` and `movementCapsOverride`
  have no runtime effect (see §1).

### Effective browser defaults (layer-2 baseline)

`startBrowserProgram`/`runBrowserProgram` with default `BrowserRunOptions()`
produces:

- **BrowserRunOptions:** `fontSize: 14`, `fontFamily: 'monospace'`,
  `canvasId/containerId/container: null`, `appendToBody: true`,
  `frameTick: false`, `fps: 60`, `mouse: false`, `bracketedPaste: true`,
  `autofocus: false`, `captureTab: false` (`run_program_web.dart:27-40`).
- **Runtime `ProgramOptions` built in `_run` (`run_program_web.dart:320-326`):**
  `frameTick: false`, `fps: 60`, `mouse: false`, `bracketedPaste: true`,
  `useUltravioletInputDecoder: true`, plus all core `ProgramOptions` defaults
  for other fields (including `altScreen: true` / effective fullScreen,
  `mouseMode: none`, `hideCursor: true`, `startupProbes: null`,
  `signalHandlers: true`, `catchPanics: true`, `shutdownSharedStdinOnExit:
  true`, `diagnostics: null`, `captureOutput: false`). On web,
  `platform.canProbeTerminal` is false and platform signal hooks are no-ops;
  default stdin shutdown is not triggered because the browser backend does
  not start the shared stdin stream.
- **Renderer:** custom `WebUltravioletRenderer` with
  `TuiRendererOptions(fps: 60, altScreen: false, hideCursor: true)
  (run_program_web.dart:219-223)` — renderer is inline (no alt screen)
  despite `ProgramOptions.altScreen == true`. DOM binding receives
  `mouse: false`, `bracketedPaste: true`, `captureTab: false`,
  `autofocus: false`, `appendToBody: true` (`160-171`).
- **Website live demos override further:** `live_demo_platform_web.dart:166-175`
  and `:200-209` always pass `mouse: true`, `fps: 60`,
  `bracketedPaste: true`, `fontSize: 14`, `fontFamily: 'monospace'`,
  `autofocus: false`, and `frameTick` from the generated registry flags
  (default `false`); `height` and `browser.mouse` in `examples.json` do not
  affect runtime options.

## 5. Stage-1 audit findings / top surprises

1. **Clearing helpers drop three unrelated fields.** Every helper backed by
   `_copyClearingNullable` (`withoutFilter`, `withoutInput`, `withoutOutput`,
   `withoutStartupTitle`, `withoutStartupProbeOverride`, `with/without
   AutoProgramStatus`, `withoutReplay`, `withoutInterceptor`,
   `withoutCancelSignal`, `withoutMovementCapsOverride`, `withoutAgent`)
   resets `captureOutput` to `false`, `hotReload` to `null`, and `diagnostics`
   to `null` because `program.dart:921-986` omits those three constructor
   arguments. `copyWith`-based helpers preserve them. Stage 2 must either
   preserve this behaviour for parity or explicitly fix it (the v1 plan
   removes these helpers and requires explicit resets).
2. **`screenMode` precedence is only half-wired.** `effectiveScreenMode`
   controls renderer setup, but seven runtime sites still read raw
   `_options.altScreen` (`program.dart:3421`, `3430`, `3504`, `3954`, `4048`,
   `4722`, `4735`). `ProgramOptions(screenMode: ScreenMode.inline)` therefore
   gets inline rendering with fullscreen-style `println` suppression and dead
   view alt-screen overrides; the inverse (`altScreen: false, screenMode:
   fullScreen`) leaks inline print behaviour into fullscreen. This is pinned
   by the characterization test.
3. **`mouse`/`mouseMode` cannot express “explicit none”.** Because
   `mouseMode` defaults to `MouseMode.none`, `_effectiveMouseMode` checks
   `mouseMode != none` and otherwise falls back to `mouse == true ?
   cellMotion : none`. `mouse: true, mouseMode: MouseMode.none` still enables
   cell motion, and `mouse` vs `mouseMode` precedence is decided only in that
   method (`program.dart:3772-3775`); DevTools reports both raw values.

Additional findings worth carrying into stages 2–4:

- **Dead config:** `environment` and `movementCapsOverride` have zero runtime
  reads; `movementCapsOverride` is shadowed by an unused `TuiRendererOptions`
  field of the same name.
- **`print`/`runProgramDebug` caveat:** `runProgramWithResult` returns the
  initial/final model after a caught panic instead of surfacing the error;
  `runProgramDebug` correctly forces `catchPanics: false` after host
  resolution (`program.dart:4993`), but lacks the `renderer:` argument that
  `runProgram`/`runProgramWithResult` accept.
- **Browser host vs Program screen belief:** browser `ProgramOptions` keeps
  the default `altScreen: true` while the injected renderer is constructed
  with `altScreen: false`, so Program-level alt-screen/println paths disagree
  with the renderer already in the browser (`run_program_web.dart:217-226`,
  `320-326`).
- **Website registry drift:** `live_demo_platform_web.dart:171,205` hardcodes
  `mouse: true` and always sets `bracketedPaste: true`/`fps: 60`; the
  registry's `browser.mouse` only produces a `data-mouse` attribute, and
  `browser.height` only sizes the CSS stage. `browser.frameTick` is the only
  registry field that reaches the runtime (`generate_native_demos.dart:576`,
  `live_demo_platform_web.dart:174,208`).
- **Widget web path bypasses widget defaults:** `run_app_web.dart:8-17` uses
  `BrowserRunOptions` defaults rather than `defaultWidgetProgramOptions`, so
  `mouseMode: allMotion`, `startupProbes: false` and `diagnostics` differ
  between native and browser widget runs.

## 6. Verification evidence

- Constructor/table cross-check: mechanical Python scan of
  `pkgs/artisanal/lib/src/tui/program.dart:296-344` produced 43 `this.<field>`
  entries; the table above has 43 rows. Read sites were extracted from the
  same file and cross-checked across `pkgs/artisanal/lib` (see scripts notes
  in the audit transcript; no generated files were added).
- `dart analyze` on the characterization test files: clean.
- `dart test pkgs/artisanal/test/tui/program_options_characterization_test.dart`
  (VM): 29 passed, 1 skipped (browser-only probe).
- `dart test -p chrome pkgs/artisanal/test/tui/program_options_characterization_test.dart`:
  30 passed (browser probe constructs real `BrowserRunOptions` defaults and
  asserts the mapping fields).
- Existing baseline tests referenced: `pkgs/artisanal/test/tui/program_test.dart`
  (`ProgramOptions` defaults/copyWith and `runProgramDebug` host-resolution
  test at `763-783`), `program_runtime_parity_test.dart:224-301` (mouse modes,
  disable renderer, cancel signal).
