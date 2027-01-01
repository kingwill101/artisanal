# Artisanal v1 program configuration and hosting plan

**Status** — Stages 1–6 committed through `0a19506e`. Stage 7 API cleanup landed in `4a81e0c9`. The production site rebuilt with 33 docs pages, 229 example pages and 237 demos after the documentation consolidation. All 21 Chrome checks passed. Release validation on Ubuntu and Windows remains open.

## Migration record

- **Stage 3** — Browser, worker and widget launchers layer typed defaults. Models declaring `FrameTickModel` control their timer. The transitional fallback was removed during the website migration.
- **Stage 4** — `ProgramHost.bind(ProgramConfig)` receives a finalized snapshot when a run begins. Custom host defaults precede package and caller options. Explicit configs are complete inputs. Built-in hosts select TTY input in their binding. Browser, worker and Flutter use terminal/renderer bindings. The runtime and DevTools read the same config. Inline printing now follows the resolved screen mode.
- **Verification** — The focused VM suite passed 368 tests with one browser-only skip, including cleanup after startup failure and reuse of borrowed resources. See the [host guide](docs/guides/tui.md#program-hosts) for the new contract.
- **Stage 5** — Prompts, widget testing, first-party examples and applications use typed options. All 70 complete documentation snippets compiled. Prompt tests passed 16/16, widget launcher and tester tests 35/35 and Flutter tests 38/38. The workspace analyzer was clean at this checkpoint.
- **Stage 6** — Removed mouse and frame tick hints from the Jaspr registry, metadata, generated client flags and markup. Deferred factories now return the application and an option list. Examples can expose `programOptions()` for native and browser use. The widget adapter uses the package defaults. Browser-only settings describe the DOM host.
- **Site verification** — The production build generated 36 docs pages, 229 example pages and 237 native demos. All 21 Chrome checks passed, including shared source and preview windows, streaming logs, keyboard interaction, prompt reuse and widget input. Chrome reported no console errors or uncaught exceptions. The build emitted 208 deferred parts. Workspace analysis and separate analysis of site components, server code and tools passed. A comparative startup benchmark remains open.
- **Stage 7** — Removed the deprecated options class, migration adapters, widget compatibility preset and redundant launchers. Both launch paths now return the final model. The [migration table](docs/guides/tui.md#program-options) covers replacements. Across separate runs, 543 core tests passed (512 in the broader migration suite, 29 in the characterization file and two signal tests). One browser-only case was skipped on the VM. The signal fixture allows up to two minutes for cold startup and still requires teardown within ten seconds. Widget launcher, tester and entrypoint tests passed 39/39. The broader widget run passed 61/61. Flutter tests passed 38/38. Workspace analysis passed.

**Decision** — Use one ordered list of typed `ProgramOption` values for every launcher. Core options support Dart dot shorthand. Packages can supply ordinary option values, factories, groups and extensions on a setup-only builder. Keep host selection separate. Resolve the options once per session and give the runtime an immutable snapshot.

## What using Artisanal should feel like

A counter needs no configuration.

```dart
final counter = await runProgram(Counter());
```

An application can share a preset across a terminal, an embedded host and the documentation site.

```dart
final dashboardDefaults = ProgramOption.group([
  .fullScreen(),
  .mouseAllMotion(),
  .fps(30),
]);

Future<Dashboard> launchDashboard({
  ProgramHost? host,
  bool debug = false,
}) {
  return runProgram(
    Dashboard(),
    host: host,
    options: [
      dashboardDefaults,
      if (debug) .captureOutput(),
      .title('System Monitor'),
    ],
  );
}
```

Use a group when the preset should behave like one option. Use a typed list and a spread when the caller needs to insert, omit or reorder entries. A standalone list needs the `<ProgramOption>` context for dot shorthand.

```dart
final controls = <ProgramOption>[.mouseAllMotion(), .bracketedPaste()];

await runProgram(Editor(), options: [
  ...controls,
  .inline(height: 8),
  for (final hook in hooks) .intercept(hook),
]);
```

## Why change the current implementation?

[program.dart](pkgs/artisanal/lib/src/tui/program.dart) already keeps most settings out of `runProgram`. The maintenance cost comes from repeating the same decisions in the options constructor, copying and nullable clearing logic, convenience methods, host resolution and launcher variants. Multiple fields also describe the same choice, including `altScreen` and `screenMode`, or `mouse` and `mouseMode`.

The [browser runner](pkgs/artisanal/lib/src/web/run_program_web.dart) translates FPS, ticking, mouse and paste settings back into core options. The [widget runner](pkgs/artisanal_widgets/lib/src/widgets/app/run_app_io.dart) supplies its own title and [defaults](pkgs/artisanal_widgets/lib/src/widgets/app/transport.dart). The website then repeats some of the application's requirements in its registry.

V1 should make a new option a local change to the capability that implements it. Adding an application preset should require zero framework changes.

## Public contract

| Type | Responsibility |
| --- | --- |
| `ProgramOption` | One synchronous operation. Owns the public vocabulary of built-in settings. |
| `ProgramBuilder` | Temporary accumulator. Exposes ordered application of options and supports extensions. |
| `ProgramConfig` | Validated, read-only settings for one program. Hosts can inspect them. |
| `ProgramHost` | Binds a session to platform resources and capabilities. |
| `Program<M>` | Owns the running model, event loop, messages, rendering schedule and shutdown. |
| `runProgram<M>` | Creates a program, runs it and returns its final model. |

Target launcher and manual equivalent, shown separately.

```dart
Future<M> runProgram<M extends Model>(
  M model, {
  List<ProgramOption> options = const [],
  ProgramHost? host,
}) => Program<M>(model, options: options, host: host).run();
```

```dart
final program = Program(Dashboard(), options: [dashboardDefaults]);
final result = await program.run();
```

Keep a single setup argument. Remove the old public `ProgramOptions` constructor, `copyWith`, clearing sentinels, parallel fluent helpers, `runProgramWithResult` and `runProgramDebug` after migrating consumers. No permanent compatibility layer or dynamically typed overload.

On normal completion return the final model, including replacements. Preserve the current initial-model fallback if no final snapshot exists. Preserve `ProgramCancelledError` for external cancellation and the existing panic policy. A debug preset must preserve the old debug runner's effective panic setting. Do not turn errors into successful results. Widget runners may keep their existing disposal and return contracts.

## Option implementation

Use one Dart library for the option factories and private builder state. Split it into parts only where useful. This sketch shows the mechanics for one field.

```dart
final class ProgramOption {
  const ProgramOption(this.apply);

  final void Function(ProgramBuilder) apply;

  static ProgramOption fps(int value) =>
      ProgramOption((builder) => builder._fps = value);

  static ProgramOption configure(void Function(ProgramBuilder) body) =>
      ProgramOption(body);

  static ProgramOption group(Iterable<ProgramOption> options) {
    final entries = List<ProgramOption>.unmodifiable(options);
    return ProgramOption((builder) => builder.apply(entries));
  }
}

final class ProgramBuilder {
  ProgramBuilder._();

  int _fps = 60;

  void apply(Iterable<ProgramOption> options) {
    for (final option in options) {
      option.apply(this);
    }
  }
}
```

Keep setting-specific mutation private. Avoid duplicating every factory as a builder method. Build from a fresh accumulator for every session. Snapshot input lists at construction and group lists at group creation. Freeze collections in the result, reject use of an expired builder, and guard recursive group application. No program, terminal or partially initialized runtime is exposed to callbacks.

Options must finish synchronously. Register factories for timers, streams and stateful hooks that need fresh instances. Start them in the session lifecycle. A frozen list does not make a captured stream or interceptor reusable.

### Package and application extensions

Most packages need only a group. A package with parameterized behaviour can export a function or a namespaced factory. An extension provides the callback style when that reads better.

```dart
extension DashboardSetup on ProgramBuilder {
  void dashboard({int fps = 30}) {
    apply([dashboardDefaults, .fps(fps)]);
  }
}

ProgramOption monitoring({int fps = 30}) =>
    ProgramOption((opt) => opt.dashboard(fps: fps));

await runProgram(Dashboard(), options: [
  .configure((opt) => opt.dashboard(fps: 45)),
  .title('System Monitor'),
]);
```

Calling `monitoring(fps: 45)` in the options list is equivalent to the callback above. An extension on the builder cannot introduce a new static factory on `ProgramOption`. Use `WidgetOptions.defaults` or a package function for cross-package discovery. Keep dot shorthand for factories the contextual type actually exposes.

New runtime capabilities require a typed integration point such as a renderer, host or interceptor. Avoid an untyped options map or core imports of widgets, Flutter, test or capture packages.

## Resolution and precedence

1. Start with core defaults. Preserve the current native defaults initially, including fullscreen, 60 FPS and enabled frame ticks.
2. Apply host defaults, then package defaults and inferred application values such as a widget title. Preserve the current browser defaults for ticking and paste when the application is silent.
3. Apply caller options left to right. Expand groups and callbacks in place. Explicit clearing must survive later default resolution.
4. Validate the final combination in release builds before opening resources. Report the offending setting and value. Check FPS in 1–120, viewport dimensions and origin, durations, and incompatible host requirements.
5. Bind the host once. Enforce platform constraints explicitly. Report unsupported required features before starting the loop. Keep optional terminal capability fallbacks in the existing platform layer.
6. Initialize the session, run the model and release owned resources on every exit path, including partial startup and cancellation.

A package launcher supplies its defaults before the caller list. A host must not silently overwrite user settings during binding. An explicit policy such as a documentation sandbox restriction should be identifiable and tested separately from ordinary defaults.

| Operation | Rule |
| --- | --- |
| FPS, title, flags, agent, replay, output | Last assignment wins. Define an explicit clear operation for optional overrides. |
| Screen, mouse, input source | Last choice replaces the whole mode and its dependent fields. Inline height cannot leak into fixed mode. |
| Filters | Run in declaration order at the current filter stage. Pass each transformed message forward. Stop on null. |
| Interceptors | Preserve the existing lifecycle stages. Chain `onSend` in order, stop on null, notify observers in order. Capture native frames once only if requested. |
| Cancellation | First completion wins. Register each factory once per run, detach listeners at shutdown and handle errors through the program error policy. |
| Group or callback | Expand exactly where declared. Repeated entries are intentional. |

Supply explicit reset operations for additive collections so a caller can remove inherited middleware or cancellation sources. Test reset followed by append. Document that detaching a listener cannot cancel an arbitrary Dart future.

## Migration map

Proposed spellings below are the API review baseline. Audit every current constructor field and its default against actual runtime reads before deleting the old configuration.

| Existing concern | V1 direction |
| --- | --- |
| `altScreen`, `screenMode`, `inlineHeight`, `uiAnchor`, `fixedViewport` | `.fullScreen()`, `.inline(height:, anchor:)`, `.fixed(viewport)` |
| Cursor, startup title, probes and status | `.hideCursor()`, `.showCursor()`, `.title(...)`, `.startupProbes(...)`, `.autoProgramStatus(...)` and explicit resets |
| `mouse`, `mouseMode`, paste, timeout | `.mouseCellMotion()`, `.mouseAllMotion()`, `.noMouse()`, `.bracketedPaste(...)`, `.inputTimeout(...)` |
| Custom input, TTY and stdin ownership | `.input(stream)`, `.terminalInput()`, `.noInput()`. TTY selection and shared stdin ownership belong to the host. |
| Output and capture | `.output(writer)` preserves the current callback contract. `.captureOutput()` uses scoped output routing. Keep browser builds free of native sink types. |
| Frame rate, ticking, budget, compression and renderer disabling | `FrameTickModel.wantsFrameTicks`, `.fps(...)`, `.renderBudget(...)`, `.ansiCompression(...)`, `.noRenderer()` |
| Renderer and decoder selection, environment, movement capabilities | Preserve existing implementations through host bindings until parity tests justify retirement. Keep diff and rendering internals in Ultraviolet. |
| Panic handling, stack depth, signals, interrupt and suspend | Typed flags and a debug preset. Verify signal handling on supported platforms. |
| `cancelSignal` | `.cancelOn(factory)` and `.timeout(duration)`. Preserve existing cancellation timing for migrated callers. |
| Filter, interceptor, replay, replay input blocking | `.filter(...)`, `.intercept(...)`, `.replay(...)`, `.blockReplayInput(...)` |
| Clock, metrics, diagnostics, hot reload and agent | Typed options for the existing providers. Use a fresh provider per session where stateful. |
| `terminal:`, `renderer:` | Existing terminal host for terminal-only cases. Extend the binding for custom renderer and ownership. |

**Input migration hazard.** Today `withoutInput()` clears the custom override and falls back to terminal input. Migrate that behaviour to `.terminalInput()`. Use `.noInput()` only when the program should never subscribe to input. Check cancellation and shutdown without stdin, including in a background isolate.

**Return type migration hazard.** Audit expression-bodied `Future<void>` launchers, callbacks, tear-offs and host handles. Await and discard the result explicitly where a wrapper promises void. Test model replacement with the declared generic type.

## Hosts and workspace boundaries

Extend the existing `ProgramHost` and `ProgramHostBinding`. Retain stdio, terminal, backend, bridge, split and custom factories. Migrate custom resolvers to the resolved config contract. Provide a binding for embedded terminal and renderer pairs. Specify ownership independently for borrowed resources and resources created by the host.

- **Artisanal** owns configuration, runtime integration, middleware and program completion. Keep public exports in the existing barrels.
- **Browser** owns canvas, container, font, focus, keyboard capture, resize and DOM cleanup. Preserve the session handle's focus, stop and exit behaviour. Remove duplicated runtime fields from browser options after migration.
- **Widgets** owns widget defaults, title inference, image policy and disposal. Preserve all-motion mouse tracking, disabled startup probes and current diagnostics settings. Migrate native, web, stub and served sessions together.
- **Flutter** keeps its input bridge, rendering and app shell. Verify that borrowed resources survive session shutdown.
- **Testing and capture** supply deterministic clocks, sizes, backends and presets through their own packages. PTY orchestration stays in `artisanal_test`. No dependency from core back to a consumer.

## Frame scheduling and FPS metrics

The current FPS signal cannot be carried into v1 unchanged; it measures the wrong thing, and fixing it is part of this migration rather than a cosmetic follow-up.

### What is wrong today

`RenderMetrics` in ultraviolet (`lib/src/uv/renderer/uv_renderer.dart`) records inter-frame *gaps* into a 60-sample circular buffer, but only when a frame actually renders. Frames render only when a message arrives, so without tick demand an idle program records nothing, and after a hard-coded two-second `_idleTimeout` both `currentFps` and `averageFps` report literal `0.0` regardless of capability. The debug overlay's own refreshes are excluded via `metricsOnlyFrame`, so the displayed number is effectively "time since last input-driven render". Three further defects compound this:

- The first frame after an idle stretch records a multi-second gap as a frame time, poisoning the average for a full sample window.
- Renders are coalesced to the `1000 ~/ fps` budget, so measured FPS can never exceed the configured target: requested rate and delivered rate are conflated into one number.
- The former global `frameTick` metronome (default on) existed only because `FrameTickModel.wantsFrameTicks` demand gating went unused — previously many animated models omitted it — while demand-driven ticking (`Cmd.tick` chains and `MotionTicker`, which stops scheduling when its motion settles) already exists. The boolean therefore opted programs *into* a permanent timer instead of letting demand decide.

### Target design

1. **Ticking is demand-driven.** The public `frameTick` boolean has been removed. The program frame timer runs only when the model demands ticks (`FrameTickModel.wantsFrameTicks`, dynamically evaluated); `MotionTicker`/`Cmd.tick` chains remain the preferred animation mechanism and need no global timer. `fps` sets the render budget and the interval for requested ticks.
2. **System-tracked frame timestamps.** The renderer records a monotonic timestamp for every presented frame — including skipped/coalesced frames — in a fixed ring buffer. Sampling is always on and is the renderer's job, independent of what triggered the frame. No allocations in the hot path (existing O(1) circular-buffer discipline).
3. **Delivered FPS is a wall-clock windowed count:** frames presented in the trailing one second. It decays naturally to the true delivered rate (0 at idle, honestly) with no idle cliff and no gap poisoning. Gaps of one second or more are treated as suspension (reset the window), never as frame times — the same guard browser FPS counters use for hidden tabs.
4. **Distribution under the headline number.** Retain frame-time samples for p50/p95/p99 and jitter, excluding suspension gaps. Averages alone hide hitches; percentiles are the diagnostic.
5. **Separate the three numbers the debug UI conflates:** target FPS (from resolved config), delivered FPS (windowed count), and render cost (microseconds, already tracked correctly). The debug overlay reads a pure snapshot; it must not need a special metrics-only render for the numbers to exist. Overlay-triggered renders stay excluded from the delivered count so the 1s metrics tick cannot manufacture a 1fps floor.

### Work item W-FPS-1 (subagent guidance)

Owner files: `pkgs/ultraviolet/lib/src/uv/renderer/uv_renderer.dart` (`RenderMetrics`), its tests, plus the metrics plumbing/display reads in `pkgs/artisanal/lib/src/tui/program.dart` and `devtools.dart`. No website changes in this item.

1. Add a monotonic presented-frame timestamp ring buffer to `RenderMetrics`, recorded in `endFrame` (including skipped frames; `metricsOnlyFrame` exclusion preserved for the delivered count). Keep the existing O(1) no-allocation discipline.
2. Implement `deliveredFps` as the trailing-one-second count over that buffer (suspension gaps ≥ 1s reset the window), frame-time percentiles (p50/p95/p99) over retained non-suspension samples, and keep average/last render-cost statistics.
3. Redefine or deprecate `currentFps`/`averageFps` semantics explicitly (this is a breaking v1 change; document in the ultraviolet CHANGELOG). `isIdle` may be retained as a diagnostic only — it must not zero the delivered rate; the windowed count already decays.
4. Thread the target rate from resolved program config into the metrics snapshot so the debug UI can show target vs delivered side by side. Remove any debug-UI dependency on a metrics-triggered render to obtain fresh numbers.
5. Tests must be deterministic without sleeps: introduce a minimal clock seam in `RenderMetrics` (injectable monotonic-microseconds function, defaulting to the internal `Stopwatch`) used only for sampling timestamps. Required cases: steady 60fps delivery reads ~60; idle decays to 0 within the window; a 5s suspension followed by resumed frames does not poison percentiles; skipped frames count as presented but are also reported separately; metrics-only frames never inflate delivered FPS; concurrent sessions do not share buffers.
6. Acceptance: `dart test pkgs/ultraviolet` and `dart test pkgs/artisanal` green; `flutter analyze` clean; a headless program with `frameTick` demand off shows delivered 0 at idle and the true rate under `MotionTicker` animation in the debug overlay snapshot, with no input required.

## Jaspr and examples

Export the model factory and shared program options from the real example when both hosts can use them.

```dart
Dashboard createModel() => Dashboard();

List<ProgramOption> programOptions() => [.fullScreen(), .fps(30)];

Future<void> main() async {
  await runProgram(createModel(), options: programOptions());
}
```

Have the deferred Dart adapter import those declarations and pass them to the browser runner. Instantiate a fresh model per mount. Never execute example code at generation time to discover configuration. Keep browser-only mount choices, sizing, route metadata and scripted answers in the website. Keep the existing snippet host for ordinary console and terminal entry points.

Remove duplicated mouse and tick metadata only after every affected example has a tested source of runtime configuration. Preserve lazy loading, shared Preview/Source state, offscreen disposal and the absence of generated `.mjs` assets. Do not require every example to adopt a new application class.

## Delivery sequence and release gates

| Stage | Work | Evidence required to proceed |
| --- | --- | --- |
| 1. Baseline | Inventory constructor calls, defaults, host resolvers, launcher wrappers, generated templates, examples, snippets and docs. Record current behaviour before changing it. | Characterization tests for native, browser, widget, debug and custom host setup. |
| 2. Resolver | Implement typed options, groups, package extension fixture, immutable config, validation and reset semantics. | Unit tests for precedence, list mutation, invalid combinations, callback order and reuse across concurrent sessions. |
| 3. Runtime | Route manual and convenience launches through one resolver. Implement filter/interceptor chains, input modes, cancellation and final-model return. Land W-FPS-1 (windowed delivered FPS, percentiles, target-vs-delivered snapshot) and prefer model demand over the transitional fallback. | Tests for dropped and transformed messages, frame demand, replay, cancellation races and errors, normal quit, panic and cleanup. Debug overlay shows truthful delivered FPS at idle and under tick-only animation with no input. |
| 4. Hosts | Migrate existing factories and browser binding. Add explicit ownership and lifecycle tests. | Exactly one bind and shutdown per session, including failed startup. Borrowed resources remain usable. Native, JS and WASM builds compile. |
| 5. Consumers | Migrate widgets, Flutter, capture, PTY consumers, apps, CLI scaffolding, examples and benchmarks. | Workspace analysis and package suites pass. Compile generated starter applications and exercise served sessions. |
| 6. Site | Migrate the Dart generator, registry, runnable fences, example imports and shared presets. | Production build and Chrome verification pass for gallery, guides, source switching and interactive snippets. Compare deferred loading and startup with baseline. |
| 7. Release | Remove the frame tick fallback, old APIs and temporary migration adapters. Update package changelogs, public API docs, migration guide, READMEs and version constraints together. | Search for stale symbols, review public exports and validate a clean checkout on the supported CI matrix. |

Keep any transitional translation internal to the migration branch. Ship one public setup path. Keep this plan separate from the [sprint status index](tui_sprint_index.md).

### Verification commands

Run from the workspace root with the workspace Flutter and Dart SDKs.

```sh
flutter pub get
flutter analyze
dart test pkgs/artisanal -r compact
dart test pkgs/ultraviolet -r compact
dart test pkgs/artisanal_pty -r compact
dart test pkgs/artisanal_test/test -r compact
flutter test pkgs/artisanal_widgets -r compact
```

Run affected Flutter and capture suites from their package directories. Repeat the platform matrix on Ubuntu and Windows, using serial execution on Windows where required. Exercise real terminal restoration and split input/output in addition to fake-host tests.

```sh
cd website
dart pub get
dart run tool/doc_snippets_smoke.dart
dart run tool/check_snippets.dart
dart run tool/build.dart
node tool/verify_site.mjs
```

### Decisions to confirm during implementation

- Ticking: decided — demand-driven only (see "Frame scheduling and FPS metrics"). Still to evaluate with measurements: default tick interval for models that do demand ticks, and idle-CPU/input-latency effects on animated widgets.
- Confirm the precise cancellation registration point against startup and first-frame tests. Document timeout start time and error propagation.
- Check whether any custom host relies on rewriting caller options during binding. Move such behaviour into explicit defaults or documented constraints.
- Benchmark resolution and startup before considering cached presets. Never cache a live session, a mutable builder or a single-subscription input stream across runs.
