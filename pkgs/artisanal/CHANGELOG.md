# Changelog

## 1.0.0 - 2027-01-02

- Startup emoji probe now also measures multi-codepoint cluster shaping
  (ZWJ sequence advance) and sets ultraviolet's `emojiClusterShaping`;
  `VTE_VERSION` in the environment fast-paths GNOME/VTE terminals to
  non-shaping, and `UV_EMOJI_CLUSTER_SHAPING` overrides. VS16/ZWJ/modifier
  emoji now stay aligned in both GNOME Terminal and shaping terminals.
- Breaking: `TerminalBackend` gained a required `isDisposed` getter —
  external implementers must add it. `ProgramHost.backend`/`bridge`
  bindings are single-use (only `stdio` is reusable): binding a
  disposed backend/bridge now throws `StateError` instead of silently
  producing a dead session. `TerminalBridge.dispose()` now also
  disposes its terminal; shared stdin is no longer shut down when the
  binding does not own the terminal.
- Fixed TUI programs hanging on exit: `_setupSignalHandlers` installed
  SIGTERM/SIGHUP watches twice on the stdio path, overwriting the
  subscription fields and leaking the first watches. A leaked signal
  watch keeps the event loop alive after `Cmd.quit()`, so apps needed
  `^C` to exit. Watches are now installed exactly once.

- Added composed motion primitives to the core motion system:
  `DelayedMotion`, `SequenceMotion`, `ParallelMotion`, and `PingPongMotion`.
  Additive; the widget framework's timeline builds on them.

- Plain (non-TTY) `Console` prompts now write their questions and options
  to stderr instead of stdout, so piped or redirected stdout stays
  machine-readable. Validation errors already went to stderr.

- `Ansi.visibleLength`/`stripAnsi` (and `Layout`/`Style` width helpers built
  on them) now treat BEL as a terminator for DCS/SOS/PM/APC spans, 7-bit and
  8-bit, measuring them exactly like their ST-terminated forms; Kitty `c=`
  and Sixel display widths are preserved under BEL termination. Unterminated
  spans and bare BEL characters are unchanged.

- `Ansi` has a single implementation in Ultraviolet; artisanal's `Ansi`
  delegates (`ansiPattern`, `stripAnsi`, `visibleLength`, `cut`,
  `truncateLeft`, `wrap`, `consumeEscapeSequence`) and keeps only its
  additional builders. Ultraviolet CSI spans now end at the first final
  byte, so private-mode CSI is consumed by measurement/stripping exactly
  like the former artisanal scanner; output is otherwise unchanged.

## 1.0.0-dev.1 - 2027-01-02

- `Ansi` gained additive builders backed by Ultraviolet for OSC 4/10/11/12
  colors, OSC 52 clipboard, device/window/mode queries, DCS/OSC/SGR helpers,
  mouse reports, cursor style, and kitty keyboard push/pop; remaining hardcoded
  ANSI literals in style, markdown, TUI, terminal, and link code now use them.
- Internal cleanup: hardcoded ANSI sequences, status glyphs, box-drawing characters, progress/block glyph tables, FPS timing literals, and tab-width defaults now reference the existing canonical constants (`Ansi`, `UvAnsi`, `StatusChars`, `BlockShades`, `LineChars`, `DotChars`, `Arrows`, `EllipsisChars`, `PanelBoxChars`); rendered output is unchanged.
- `ComponentBoxChars` presets now source `PanelBoxChars` and are `static final`
  instead of `static const` (const-eval cannot read `PanelBoxChars` fields);
  the preset values are unchanged. Default output themes/help colors reuse
  matching `Colors` constants, and alert/styled-block/task status labels share
  one internal label table with byte-identical output.
- Embedded consoles can set the width and height of `ConsoleBackendTerminal` to match their display.
- Animated task redraws now home the cursor before erasing (full-width frames previously staircased), and prints made from inside a running `console.task` (e.g. `console.text` progress notes) suspend the frame, print on their own line, and redraw — see `Console.suspendInlineAnimation`. `ConsoleDefaults.runWithBackend` also accepts an ambient `terminalWidth` that new consoles inherit for formatting output to an embedder's pane.
- `Console.task`/`taskGroup` and `InlineAnimation.spin`/`progress` now run as nested inline `createModel` programs (renderer-diffed frames) instead of hand-rolled timer/cursor rendering; visible output is unchanged, plain fallbacks and both synchronous `progressIterate` generators remain hand-rolled. `InlineTuiRenderer` no longer drops changed frames inside its frame-rate window and no longer erases the final glyph of full-width lines (pending-wrap `EL` bug).
- Nested and concurrent inline animations on one terminal now serialize through a per-terminal session stack (only the top program paints; parents suspend and repaint underneath), and both synchronous `progressIterate` generators render through `InlineTuiRenderer` directly. Spinner/phase ticking in the animated programs is driven by `MotionTicker` phase motions routed via `createModel(motions:)`.

- Browser hosting supports a selectable terminal backend: `BrowserRunOptions.backend` with `BrowserTerminalBackend.canvas` (default) or `BrowserTerminalBackend.dom`, exported from `package:artisanal/web.dart`. DOM mode renders a selectable `DomTerminalRenderer` grid underneath a transparent canvas overlay (preserving the existing focus/keyboard/mouse binding) and disposes the grid with the host; `BrowserProgramHandle.canvas` still returns the canvas. Worker hosting remains canvas-only. `BrowserTerminalSession` now takes a `TerminalRenderer renderer` and a `web.Element outputElement`, and `WebUltravioletRenderer` takes `renderer` instead of `canvasRenderer`.
- Fluid now simulates four ink jets on a pressure grid. The previous braille animation remains available as Particle flow.
- `ConsoleBackend` gains `supportsAnsi` (default false) and
  `readSecretLine()` (default delegates to `readLine()`); `Console.secret`'s
  plain path reads through the secret seam so embedders can mask echoes.
  `ConsoleBackendTerminal` now delegates `supportsAnsi` to the backend,
  treats ANSI support as its terminal-ness for redraw purposes, and emits
  real cursor/erase sequences (previously recorded-and-dropped by the
  `StringTerminal` base), so inline animations redraw in place through
  capable backends (browser canvas sessions, collecting terminal
  backends) instead of emitting plain status lines.
- `InlineAnimation` completion paths home the cursor (`cursorToColumn(1)`)
  before clearing the line, so done/success/error messages start at column
  1 instead of mid-line at the previous frame's end column.
- Web/WASM `notify` now uses the browser Notification API (permission
  requested when default, `silent` honored, false on denied/unavailable)
  via a conditional-import helper; native behavior unchanged.

- Browser/WASM notifications now use the Web Notifications API for
  `Console.notify`, `DesktopNotifications`, and the default `ConsoleBackend`:
  permission is requested when `default`, `silent` maps to
  `NotificationOptions.silent`, denied or unavailable contexts report `false`,
  and granted notifications return `true`. Native notification commands are
  unchanged.

- Added `ConsoleBackend.readSecretLine()` (defaulting to `readLine()`) and
  routed `Console.secret`'s plain line-mode fallback through it so embedders
  can mask or suppress secret answers in captured output without changing
  existing backends.

- Web `TerminalRenderer` now detects a truecolor canvas inside a browser
  host session (`startBrowserProgram`) instead of always reporting ascii:
  profile detection consults the active `BrowserTerminalSession` (via a
  conditional-import support shim in `src/renderer/`), invalidates the cached
  profile on session entry, and derives dark-background from the canvas
  computed background. `Console` and style output in browser embeds keep
  their ANSI colors instead of degrading to plain text. Outside a host the
  previous ascii/no-op behavior is unchanged.

- **Breaking** — Only models implementing `FrameTickModel` receive periodic
  ticks while `wantsFrameTicks` is true. Removed the launcher flag and
  browser worker wire field. Set FPS, mouse and paste via typed program
  options. Browser options now describe only the canvas and focus.
- Prompts take an ordered option list. Inline prompts share the console input
  stream, data tables add mouse support and text areas retain UV editing.

- **Breaking** — Host factories now bind a finalized `ProgramConfig` at run
  time. Move host policy from `ProgramHostBinding.options` to
  `ProgramHost.custom(..., defaults: [...])`. Bindings accept a renderer,
  independent ownership flags and asynchronous `onClose` cleanup.
- Inline printing respects an explicit screen mode even when the legacy
  `altScreen` flag disagrees.

- Browser launchers accept `browserOptions` for DOM settings. Browser and
  socket sessions resolve host defaults, package defaults and caller options
  in that order. The worker receives a serialized config. Non-transferable
  options such as filters and custom streams throw `UnsupportedError` before
  worker startup.
- Package launchers can pass a resolved `config` instead of an option list.

- **Breaking** — Replace `ProgramOptions` and `legacyOptions` with an ordered
  list such as `options: [.fullScreen(), .fps(30)]`. Both `Program.run()` and
  `runProgram` return the final model, falling back to the initial model
  when no snapshot exists. Replace `runProgramWithResult` with `runProgram`.
  Replace `runProgramDebug` with `runProgram` and append `.catchPanics(false)`.
- Compose settings with `ProgramOption.group` and extensions on `ProgramBuilder`.
  Filters and interceptors run in declaration order and stop forwarding
  messages on null. Cancellation factories register once per run after
  terminal setup and before initialization. Errors follow the panic policy.
- Use `.noInput()` to skip input and probes that require replies,
  `.input(stream)` for a custom stream, or `.terminalInput()` to restore the
  terminal source. Select TTY input with `ProgramHost.stdio(inputTTY: true)`.

- Debug overlays and `RenderMetricsMsg` now report windowed delivered FPS
  (`RenderMetrics.deliveredFps`) against the configured target rate
  (`RenderMetrics.targetFps`) instead of the old gap-average `averageFps`.
  The overlay FPS decays to zero at idle rather than switching to an idle
  label, frame-time stats include p95, and `RenderMetricsMsg.toString()`
  formats delivered FPS.

- Added `createModel<S>({initialState, update, view, init,
  wantsFrameTicks, wantsRenderMetrics, onReassemble, motions})` to
  `package:artisanal/tui.dart`: build a `Model` from closures over a state
  value instead of declaring a model class. `initialState` is a factory;
  `update` returns the next state (fresh value for the immutable style, or
  the mutated same instance for the delegating style). The optional
  `motions` callback exposes the state's `MotionTicker`s so `MotionTickMsg`s
  are routed to the matching ticker (matched by `MotionTicker.id`) and
  advance/settle without hand-wiring in `update`; `wantsFrameTicks` covers
  the program-wide `FrameTickMsg` stream for manual delta animation.

- Shared trace event decoding across native and browser builds so the Trace example can replay events on the web.

- Added `ConsoleDefaults.runWithBackend` and `runWithWriter` to isolate
  console and styled output across concurrent asynchronous tasks.

- Web/WASM `StdioTerminal` is now a real canvas-backed terminal when used inside
  `startBrowserProgram` (and `runBrowserProgram`). Each `StdioTerminal()`
  attaches to the active browser host's canvas: ANSI output feeds the
  Ultraviolet terminal screen interpreter and paints through
  `CanvasTerminalRenderer`, while focus-gated keyboard/mouse/paste bytes from
  the host binding return as terminal input. `dispose()` detaches the instance
  normally and a later prompt can reuse the same terminal; mouse reports are
  only delivered to terminals that enabled mouse tracking. Outside a browser
  host the terminal remains a safe non-interactive stub (writes discarded, EOF
  input, ASCII).
- The web default `Console` backend (`ConsoleDefaults.backend`) now routes
  writes and `promptTerminal` through the active browser host session when one
  exists, so `Console().components.textArea` and other prompt components render
  and accept input on the canvas without embedders installing a backend.
  Outside a browser host the previous no-op/EOF behavior is unchanged.
- No changes to `ConsoleBackend`'s line-oriented surface or native terminal
  behavior. Breaking: none.

- `TerminalRenderer` now compiles and runs on web/WASM with the native API
  (`forceProfile`, `forceDarkBackground`, `forceNoAnsi`, `forceIsTty`,
  `write`/`writeln`, `colorProfile`, `hasDarkBackground`, `output`). Browser
  writes route raw output through the currently installed
  `ConsoleDefaults.backend` (`writeRaw`; the default web backend discards
  writes), and auto-detection reports `ColorProfile.ascii` because there is no
  TTY. Native behavior is unchanged (still writes to `stdout`/the given
  `IOSink`). `defaultRenderer` on web/WASM now returns a `TerminalRenderer`
  (previously `NullRenderer`); its default color profile and discarded default
  output are unchanged.
- `Command` and `CommandRunner` (and their `package:artisanal/args.dart`
  exports) now compile and run on web/WASM instead of using a minimal stub. All
  helpers work: `Command.io`, option/argument helpers, namespaces, usage
  formatting, error blocks, and explicit `out`/`err`/`outRaw`/`errRaw`/
  `readLine`/`setExitCode` callbacks. Default `CommandRunner` I/O routes through
  the `ConsoleDefaults.backend` captured at construction and standalone
  `Command` fallbacks route through the active backend (native stdio by
  default, embedder-installed backend on web/WASM), keeping native default
  output byte-identical. `CommandRunner.detectExecutableName()` returns
  `'artisanal'` on web/WASM (no script path), and shell completion is a no-op
  with `ShellCompleter` throwing `UnsupportedError` on web/WASM.
- `sharedStdinStream` on web/WASM is now a non-null empty
  `Stream<List<int>>` matching the native type, and
  `shutdownSharedStdinStream()` returns `Future<void>`. This aligns the
  web/stub API so documented snippets can call `sharedStdinStream.listen(...)`
  verbatim.
- `Console` now compiles and runs on web/WASM. Implicit I/O routes through a
  new embedder-installable `ConsoleBackend` seam: set
  `ConsoleDefaults.backend` before creating consoles to capture
  `out`/`err`/raw output, supply `readLine` answers, report `inputIsTerminal`,
  or provide a `promptTerminal` (each `Console` captures the active backend at
  construction).
  The base `ConsoleBackend` is a no-op/EOF backend (`readLine` returns `null`,
  `notify` returns `false`) used on web/WASM; native platforms keep a stdio
  backend whose behavior matches the previous defaults. Explicit `out`, `err`,
  `outRaw`, `errRaw`, `readLine`, and secret callbacks work on every platform.
- Breaking: removed the `io.Stdin? stdin` and `io.Stdout? stdout` parameters
  and backing fields from `Console`. Pass callbacks or install a
  `ConsoleDefaults.backend` instead. `Console.promptTerminal` is now typed as
  `Terminal` (native still returns `StdioTerminal`; web/WASM returns a
  plain-output `ConsoleBackendTerminal` forwarding raw writes to the backend).
- `DesktopNotifications` is platform-split: on web/WASM `send` returns `false`
  without spawning commands, matching the documented best-effort fallback.
- `Console.notify` delegates to `ConsoleDefaults.backend.notify`, which
  returns `false` on web/WASM and keeps the previous native implementation.

## 0.7.0

- Added `typeaheadEnabled` (default `true`) to `ListNavigationBehavior`
  constructor and `updateOptions`. When `false`, unmodified printable keys
  bubble untouched with no `ListSource` label/keyword scan and no typeahead
  timeout state, and disabling clears any active prefix; re-enabling restores
  scanning. Horizontal mode never runs typeahead, so the option has no effect
  there. `million_demo` runs with typeahead disabled and forwards all keys
  through the behavior (printable keys bubble to host `g`/`j`/`k`/`q`
  bindings, so no row is generated for printable input); `finder_demo` also
  disables typeahead so printable keys route to query editing.
- Added `RangeBehavior` and `RangeChangedMsg` to
  `package:artisanal/behaviors.dart` (also re-exported through
  `runtime.dart`/`tui.dart`): shared bounded numeric range mechanics with
  min/max clamping, `step`/`divisions` snapping (absolute step vs snap
  interval documented on `snapInterval`), effective arrow and page increments,
  format callback, keyboard handling (arrows, Home/End, PageUp/PageDown),
  pointer fraction/track-extent mapping without layout ownership, and an
  F1-style `controlled` mode where user actions propose through `onChanged` or
  `Emit(RangeChangedMsg)` when no callback exists; programmatic `setValue` is
  silent in both modes.
- Added `DualRangeBehavior`, `DualRangeChangedMsg`, and `RangeThumb` to
  `package:artisanal/behaviors.dart` (also re-exported through
  `runtime.dart`/`tui.dart`): dual-thumb mechanics compose two `RangeBehavior`
  instances and own the host rules a single-value behavior cannot express —
  active-thumb state, nearest-thumb pointer picking (midpoint ties select
  start), locked drag thumbs, cross-thumb clamping after snapping, midpoint-
  collapse normalization for crossed input (preserved `RangeSlider` quirk),
  `s`/`e` selection keys, and arrows/Home/End applied to the active thumb
  (no-op navigation keys bubble; PageUp/PageDown are not mapped). Controlled
  proposals emit both values through `onChanged` or `Emit(DualRangeChangedMsg)`
  when no callback is supplied; programmatic `setValues` is silent in both
  modes. No TEA dual-slider model is added; hosts can embed the behavior.
- `SliderModel` now delegates bounded range mechanics, formatting, thumb/pointer
  mapping, and keyboard handling to `RangeBehavior` while preserving its public
  surface and `SliderChangedMsg` proposal contract. PageUp/PageDown paging is
  additive.
- Fixed legacy `KeyParser` streaming of chunk-split input: a lone ESC is
  buffered instead of emitting Escape immediately (so ESC followed by a
  later chunk parses as Alt+key/CSI/SS3/UTF-8), X10 mouse frames wait for
  their 3 payload bytes, and partial CSI/SS3/UTF-8 prefixes stay pending.
  Added `KeyParser.hasPending` and `KeyParser.flush()` (pending lone ESC
  becomes Escape; unterminated bracketed paste flushes best-effort) and
  wired `ProgramOptions.inputTimeout` to flush the legacy parser path just
  like the UV decoder path.
- Controlled/uncontrolled contract on F1 components (additive): `TextInputModel`
  and `TextAreaModel` gain `defaultValue`, `controlled`, and `onChanged` (with
  `TextChangedMsg` as the controlled no-callback proposal); `ListModel` gains
  `initialIndex`, `controlled`, and `onChanged` highlight proposals;
  `SelectModel` gains `controlled`, `onChanged`, and `setCursor`; and
  `MultiSelectModel` gains `controlled`, `onChanged`, `setSelectedIndices`, and
  `setCursor`. `FormModel` gains `controlled` and `onChanged`, delegating
  reject/commit mechanics to its hosted `TextInputModel`s and emitting
  `FormFieldChangedMsg` when controlled without a callback. Programmatic sync
  paths (`select`, `setCursor`, `setSelectedIndices`, `setValue`/`setText`)
  never emit proposals.
- Prompts now have a plain line-mode fallback when `Console.interactive` is
  true but stdin or stdout is not a terminal (piped input, redirected output,
  CI). `ask`, `confirm`, `choice`, `secret`, `number`, `selectChoice`,
  `multiSelectChoice`, `search`, `multiSearch`, `dataTable`, and `suggest`
  render plain-text questions/options and read lines instead of entering raw
  mode or waiting for single-character TUI events. Detection reuses the
  existing `supportsInteractiveConsole` / Terminal capability probes plus
  `Stdin.hasTerminal`. Invalid line-mode input re-prompts up to the prompt's
  retry bound (matching `ask`'s `attempts` semantics), `choice` now re-prompts
  on invalid indices, and EOF semantics are documented on `Console` and
  `ConsolePrompts`: valid defaults/fallbacks are returned where available,
  nullable selection/search/table/suggest prompts return `null`, multi prompts
  return `[]`, and other prompts abort with the existing cancellation
  `StateError`.
- Non-TTY tasks, spinners, and progress operations now emit plain periodic
  status lines without ANSI cursor control instead of relying on cursor-driven
  animation. TTY spinner/progress rendering is unchanged; explicit
  non-interactive console output retains its existing concise fallback.
- Added `NumberInputModel.validateInput`, shared with line-mode `Console.number`
  prompts so interactive and piped numeric input report the same errors.
- `supportsInteractiveConsole` now also requires `Terminal.isTerminal`, so a
  non-terminal output with nominal ANSI support does not select cursor-driven
  output.
- Added `StringTerminal`-backed tests covering line-mode prompts (invalid then
  valid input, retry bounds, EOF) and plain spinner/progress status output.
- Added `CollectionBehavior<T>` (plus `CollectionRow<T>`, `CollectionRowKind`,
  and `CollectionGroupOf`/`CollectionHeaderOf`/`CollectionSeparatorAfter`) to
  `package:artisanal/behaviors.dart` (also re-exported from
  `runtime.dart`/`tui.dart`): group/separator-aware row projection over a
  `ListSource<T>` with section headers, non-selectable/non-highlightable
  separator rows, disabled item rows, drawable `rows` (`kind`/`text`/`item`
  refs), key lookup (`rowForKey`/`rowIndexForKey`), and bidirectional
  item/navigation-index to row-index mapping (`rowIndexForItemIndex`,
  `itemIndexForRowIndex`). `CollectionBehavior` implements `ListSource<T>`
  itself so `ListNavigationBehavior` and `SelectionBehavior` share the same
  item index space while headers/separators stay out of navigation.
- Added `SelectionBehavior<T>` (plus `SelectionMode`, `SelectionChangedMsg<T>`,
  `SelectionActiveIndex`) to `package:artisanal/behaviors.dart`: single/multiple
  selection state over a `ListSource<T>` with source-ordered `selectedKeys`,
  toggle/select/deselect/range-extend-from-anchor/select-all/clear, disabled
  item skipping, `maxSelected` caps, and a `controlled` mode where the host
  owns the committed selection and syncs via `setSelectedKeys`. Proposals are
  delivered through `onSelectionChanged` callbacks and `Emit` effects from
  Space/Shift+Space handling (active item resolved through `activeIndex`, e.g.
  wired to `ListNavigationBehavior.highlightIndex`).
- Added `ScrollBehavior.ensureVisible(index, {itemExtent = 1})` for minimal
  reveal-offset calculation (scrolls just enough to show the item, clamps to
  `[0, maxOffset]`, aligns tall items to their leading edge, and leaves
  already-visible items untouched).
- `Layout.truncate` now uses ultraviolet grapheme-cluster width semantics
  (`stringWidth`) instead of first-code-point width plus a local VS16 special
  case, so flags, ZWJ sequences, keycaps, skin-tone modifiers, combining
  marks, variation selectors and `ambiguousWidth`/`emojiPresentationWidth`
  configuration are measured consistently. It keeps its ANSI-aware contract:
  7/8-bit CSI, OSC, DCS/SOS/PM/APC, charset and simple two-byte escape
  sequences pass through without consuming width or being split. Negative
  widths and widths smaller than the ellipsis return empty (matching
  ultraviolet `truncateText`). `Layout` width caches now invalidate when
  `ambiguousWidth` changes. `Border` edge measurement uses the same ultraviolet
  cluster-width helper instead of its local rune table.
- Added `IncrementalFilter<T>` to `package:artisanal/behaviors.dart` (also
  re-exported from `runtime.dart`/`tui.dart`): pull-based, deterministic
  budgeted filtering over items fed in append-only batches (`addAll`,
  `setQuery`, `step(budget)` with explicit work units and no wall clock) for
  large sources. Emits visible matches via `count`/`at(index)`/`findMatch`
  highlight ranges (`TextHighlightRange`), exposes `scanned`/`done`/`workUnits`,
  reuses previously matched candidates when a query extends the previous prefix
  (prefix-monotone matcher contract; `reuseOnExtension` opt-out), and supports
  labels/keywords with `ListSource` accessors. Pluggable `FilterMatcher`
  function type with a case-policy substring default. Implements `FrameAware`
  as a thin dt-budget adapter over `step()` (`itemsPerSecond`, integer
  microsecond accounting, default 2000 items/s) plus `DisposableBehavior`.
- `ListModel`'s default filter path now delegates scanning and query-extension
  reuse to `IncrementalFilter` (drained synchronously to preserve the existing
  synchronous `ViewComponent` contract and TextInput filter UI) while reusing
  the existing `FilterFunc`/`defaultFilter` matching semantics and ranking;
  custom `FilterFunc` filters keep the legacy batch path. Bubbles list filter
  public API, highlighting, and existing filter behavior are preserved.
- Added the E5 pointer behavior cluster to `package:artisanal/behaviors.dart`
  (also re-exported from `runtime.dart`/`tui.dart`): `PointerCaptureBehavior`
  with lazy `capture`/`release`/`cancel` lifecycle over
  `BehaviorContext.capturePointer`/`releasePointer`, configurable
  Escape/blur cancellation, replace/cancel reasons, and graceful no-op when a
  host throws `UnsupportedError` for capture; `DragBehavior` built on capture
  with button filtering, Manhattan move threshold, immutable `DragSample`
  values (absolute position + per-step deltas), start/move/end callbacks, and
  Escape/blur/dispose cancellation; `PressBehavior` for Enter/Space and left
  click activation (plus programmatic press, disabled controls, optional
  Space-selects-option `onSelect`) that bubbles when not activated; and
  `ResizeBehavior` for drag/arrow-key resizing along `FrameAxis` with
  min/max bounds, keyboard step, reverse direction, clamped
  resize/update callbacks, and cancel-restore. `ViewportScrollPane` now
  delegates its scrollbar drag state to `DragBehavior` as the Bubbles proof
  integration, exercising degraded hit-tested drag on hosts without pointer
  capture.
- Added the F3 text-family Bubbles pieces (exported from `bubbles.dart` /
  `tui.dart`): `FormModel` with named text/textarea fields hosted by existing
  `TextInputModel`s, Tab/Shift-Tab focus cycling (skipping disabled/read-only
  fields), synchronous validation on submit (`Validators`/Acanthis-compatible
  `(String) -> String?` validators), first-invalid focus with per-field error
  display and post-submit re-validation while correcting, `FormSubmittedMsg`
  values map, and distinct `FormCancelledMsg` on Escape.
- Added `TextMark` + `TextInputModel.marks`/`setMarks`/`clearMarks` for styled
  grapheme-offset ranges over editable text (commands/mentions). Marks are
  render-only (no cursor/selection/width changes); precedence is base text <
  marks in list order < selection highlight < cursor. Also corrected
  `TextInputModel` multiline rendering/cursor offsets to use global document
  grapheme indices across logical lines.
- Added `ListNavigationAxis.horizontal` to `ListNavigationBehavior`: left/right
  move through enabled items with the existing `wrap` option and disabled
  skipping, Home/End jump, Enter proposes activation, and vertical/printable
  keys bubble to the host. Existing vertical navigation remains the default.
- Added `ScrollBehavior` in `behaviors/` for shared scroll offset clamping,
  bounded wheel steps, metrics updates, and opt-in `stickToEnd` follow-tail
  mechanics. `ViewportModel` now delegates its vertical offset/wheel/percent
  math to it and gains `stickToEnd`/`setStickToEnd`; `TextModel.copyWith`
  forwards the new option.
- Added minimal TEA controls: `TabsModel` (+ `TabItem`, `TabSelectedMsg`) on
  `ListNavigationBehavior` horizontal mode, and `SliderModel`
  (+ `SliderChangedMsg`) with local clamp/snap/step/format and click-to-set
  mechanics (kept local until a shared RangeBehavior lands).
- Added the `artisanal` CLI executable (`bin/artisanal.dart`, exposed via
  `executables`) with four commands: `doctor [--json] [--strict]` (Dart SDK,
  optional Flutter, terminal TTY/size/ANSI, and pubspec/workspace diagnostics
  with stable JSON and exit codes), `init [--name N] [--template tea|widgets]
  [--directory PATH]` (minimal runnable starters, workspace-aware
  `resolution: workspace` + path deps, overwrite refusal before writing),
  `check [--package NAME] [--all]` (dart/flutter analyze+test orchestration
  with streamed output, preserved exit codes, and missing-Flutter guidance),
  and `examples list [--json]` / `examples run <id> [-- args...]` (validated
  package registry of 84 runnable examples with unknown-id suggestions).
  Added `Command.writeOut`/`writeErr`/`setExitCode` and
  `CommandRunner.setExitCode` helpers on the existing runner.
- Extended the `artisanal` CLI with CLI phase 3/4: bare `artisanal examples`
  now opens an interactive picker on a TTY (reusing `ListModel` with its
  default `IncrementalFilter` search path), exiting the picker `Program`
  cleanly before running a child with inherited stdio and re-entering with
  the same query/selection/status; child non-zero exit codes appear in the
  picker status. q/Esc quit the picker, Ctrl+C during a child belongs to the
  child, and non-TTY/`--no-interaction` keeps the existing plain list output.
  Added `artisanal run <target> [-- args...]` and
  `artisanal build <target> [--output PATH] [--target exe|wasm|js]` as thin
  argv-array wrappers over `dart run` and `dart compile` (no shell strings,
  `--` forwarding, child exit-code passthrough, verbose exact-command output
  to stderr, registered example ids or `.dart` file targets). `build` defaults
  to `exe`; without `--output` it uses `dart compile` defaults (`<entry>.exe`
  next to the source for exe, `out.js` in the working directory for js,
  `<entry>.wasm` plus its `.mjs` loader next to the source for wasm).
- Added the E4 popup behavior cluster to `package:artisanal/behaviors.dart`
  (also re-exported from `runtime.dart`/`tui.dart`): `PositionBehavior` +
  `PopupRect`/`PopupPlacement` for anchor placement (alignment, offset,
  fit, flip, clamp); `DismissBehavior` for Escape/outside-press dismissal with
  `DismissReason`, refusal/close callbacks, and open-only layer registration;
  `FocusTrapBehavior` for initial focus, Tab/Shift-Tab containment, and
  restore/direct focus on close; `PopupBehavior` composing them with
  `open`/`close`/`toggle`/`place` and transactional open/close boundaries.
- Added the pure-Dart host layer stack `LayerHost` with `LayerEntry` metadata
  (`id`, `scope`, `focusOwner`, `dismissible`, `keysFirst`, `onDismiss`,
  `bounds`) and topmost-first key routing (`keysFirst` before/after app) plus
  inner-first outside-press targeting. `BehaviorContext` now exposes
  `layerHost` and focus services (`currentFocus`, `requestFocus`,
  `restoreFocus`); hosts without them return `null`/throw `UnsupportedError`.
- Added `PopupModel` (a minimal Bubbles `ViewComponent` hosting `PopupBehavior`
  and `LayerHost`, with placement, Escape/outside dismissal, focus restore,
  and anchored overlay rendering) as the popup proof integration;
  `PopupOpenMsg`/`PopupCloseMsg`/`PopupToggleMsg` drive open state.
- Added deterministic game simulation helpers exported from `runtime.dart`
  and `tui.dart`: `Camera` (`follow` with map clamping), `FixedStep`
  (fixed-rate accumulator with catch-up cap, `alpha` interpolation, and
  explicit `advance(Duration)` returning `(steps, alpha)`), `Body` with
  `moveBody` (X-then-Y axis collision, half-cell sub-steps, `Hit` flags),
  `overlaps`, `touches`, and `lerp`. Added the `game_room_demo` example.
- Added a Worker-hosted browser demo path: `runBrowserProgramInWorker(model)`
  runs a TEA model inside a dedicated module Worker against a transferred
  `OffscreenCanvas` (same `Program`/`WebTerminalBackend`/
  `WebUltravioletRenderer` stack, no DOM access). `startBrowserWorkerProgram(
  workerScriptUrl, options:)` builds on the scoped `BrowserProgramHandle` API
  from the main thread: container/`ResizeObserver` sizing, focus-scoped input
  via the shared browser input encoder, `artisanal-ready` first-frame signal,
  and `stop()` terminating the Worker and removing the canvas. The main-thread
  host and the Worker bridge now share their DOM element resolution, sizing,
  focus-gated input, mouse/paste encoding, ResizeObserver, and teardown wiring
  via an internal `browser_host_binding.dart` (public API unchanged).

- Added headless `TextEditingBehavior` (exported from `behaviors.dart` and
  re-exported from `runtime.dart`/`tui.dart`) for single/multi-line editing
  mechanics: grapheme insert/delete, character and word navigation/deletion
  matching `TextInputKeyMap` chords and textinput's whitespace-delimited word
  boundaries, logical-line home/end and multiline up/down (visual-line
  movement stays host/editor-owned), shift selection extension, select-all,
  line kills, and Enter policy (`TextSubmittedMsg` proposal in single-line
  mode vs newline insertion when `multiline` is true). Text edits are proposed
  through `Emit(TextChangedMsg)` with the full grapheme-indexed editing state;
  hosts sync external state with `setGraphemes`/`setSelection`. The behavior
  reuses editor-core pure grapheme command/navigation helpers while owning its
  own buffer instead of a `TextDocument`.
- `TextInputModel` now delegates key-driven character/word movement, selection
  extension, grapheme insertion/deletion, and line kills to
  `TextEditingBehavior` while keeping its document, undo history, wrapping,
  suggestions, validation, paste, mouse, and rendering behavior. `Ctrl+U` and
  `Ctrl+K` now kill to the start/end of the logical line (matching upstream
  Bubbles `deleteBeforeCursor`/`deleteAfterCursor` semantics) instead of
  deleting a single grapheme.
- Added `InputHistoryBehavior` (also exported from `behaviors.dart`):
  previous/next history navigation with draft capture and restore, host text
  drift detection when a recalled entry is edited, `InputHistoryChangedMsg`
  proposals, and entry management (`record`, `replaceEntries`, `clear`,
  optional `maxEntries`).

- Scoped keymap support on the existing TUI key infrastructure: `ShortcutBinding`
  accepts a `when` predicate, `ShortcutSurface` scopes can be enabled/disabled
  (`KeymapHub.setScopeEnabled`/`enableScope`/`disableScope`) without unmounting,
  and `KeymapHub.handle(key, {scope})` dispatches innermost-first returning the
  first matching action id (or `null`), skipping disabled scopes and false
  predicates. `KeymapHub.help()` lists active described bindings (innermost
  first, shadow-aware) and `KeymapHub.drawHelp(width:)` renders a clipped
  single-line Bubbles-style hint. Shortcut matching now normalizes modifier
  order, named-key aliases, and ASCII letter case/shift through the existing
  `keyMatches`/`KeyBinding` path, with `parseShortcutKey`/`tryParseShortcutKey`
  exposed for validation and canonical `Key` comparison. `UvTuiInputParser`
  keeps Shift on text-less rune keys so `ctrl+shift+<letter>` chords match.
- Added a scoped browser host API: `startBrowserProgram(model, options:)`
  returns a `BrowserProgramHandle` (`ready`, `exited`, `stop()`, `focus()`,
  `blur()`, `isFocused`, `canvas`), and `runBrowserProgram` remains as a
  compatibility wrapper awaiting `exited`. `BrowserRunOptions` gains
  `container`/`containerId` for container-sized canvases via `ResizeObserver`
  (element content box, not `window.inner*`), `frameTick` (default `false`, so
  idle demos no longer run a 60 Hz loop), `fps`, `mouse` (default `false`, no
  wheel scroll trap), `bracketedPaste`, `autofocus`, and `captureTab`.
  Hosting is focus-scoped: key/mouse/paste listeners live on the canvas and
  only capture while focused, with click-to-focus, no document/window key
  `preventDefault`, a `ready` future plus `data-artisanal-ready` attribute and
  bubbling `artisanal-ready` DOM event on first paint, and canvas teardown on
  stop/exit. Added a browser input encoder covering modifiers, special keys,
  astral characters, and bracketed paste. Ctrl/Cmd+V passes through
  unencoded so the browser fires the DOM `paste` event (real keyboard
  paste on a canvas is not blocked by keydown handling). Browser hosts now
  translate DOM keyboard and mouse/wheel events into ultraviolet
  `Key`/`MouseEvent` values and delegate byte production to `EventEncoder`,
  replacing the separate browser CSI-u/SGR tables. Modified printable keys
  and modified F1-F4 follow the encoder's canonical sequences (fixing modified
  F3's `CSI R` ambiguity); Ctrl/Cmd+V pass-through and Meta+Arrow encoding are
  unchanged.

- TUI text measurement now uses ultraviolet's Unicode grapheme-cluster widths:
  `runeutil.stringWidth`/`truncate`, `text_layout`, `text_view`, `textinput`
  (cursor x, wrapping, padding, horizontal scroll), and `textarea`'s terminal
  cursor. Flags, ZWJ emoji, keycaps, skin-tone modifiers, variation selectors,
  and combining sequences are measured as single clusters (for example flags
  are 2 columns rather than 1); ASCII behavior is unchanged.

- Agent phase 2/3 first cut (`package:artisanal/agent.dart`, also re-exported
  from `package:artisanal/tui.dart`):
  - Policy: `AgentAllow` is checked synchronously before each step dispatches
    with a redacted `AgentPolicyContext` (semantic target metadata, focused ref,
    args, key/text fallback payload; never secret state or labels). Snapshot
    reads are always allowed and redacted; `act` is denied by default unless the
    app opts in. A refusal mid-batch stops execution, reports completed changes
    and a fresh snapshot, and never claims model rollback (TEA `Cmd` effects are
    irreversible).
  - Program wiring: opt-in `ProgramOptions.agent` (`AgentOptions` with
    `enabled`, `name`, `allow`, `semantics`, `transport`, `actTimeout`) plus
    `withAgent`/`withoutAgent`/`copyWith`. Default `null` is inert. Actions and
    snapshot reads route through the serialized TEA message queue via internal
    `AgentActionMsg` handled by `Program`; `model.update` remains the sole
    transition boundary and returned `Cmd`s run normally. Semantic actions run
    first, optional adapter built-ins (`focus`/`press`/`type`) next, and
    explicit `key`/`text` fallback steps dispatch ordinary
    `KeyMsg`/`PasteTextMsg` messages only when requested. Concurrent act
    batches serialize; timeouts report unknown outcome and are never replayed.
    `Program.agentRuntime` exposes the same runtime for in-process/headless use.
  - Semantic adapter: `AgentSemanticsAdapter`/`AgentSemantics`; components
    register snapshot data plus named handlers (`AgentActionHandler`,
    `(args) -> AgentChange?`) on `AgentComponentRegistration.actionHandlers`,
    with `AgentSemantics.dispatch` bound to `Program.send`. Example counter app
    (`example/tui/agent_counter_demo.dart`) registers itself end-to-end.
    Widget/bubble auto-registration is deferred.
  - Transport: native-only loopback TCP (`127.0.0.1:0`) server with per-run
    random bearer token (constant-time compare), private per-user rendezvous
    file (pid/nonce/protocol, 0700 dir/0600 file best effort on POSIX), bounded
    one-JSON-object-per-line framing, structured errors for malformed input,
    and rendezvous cleanup on shutdown. Browser builds get an explicit
    unsupported stub.
  - MCP bridge: `runAgentMcpBridge(...)` (and ready-to-register
    `AgentMcpCommand` exported from `package:artisanal/args.dart`) implements
    stdio JSON-RPC `initialize`, `ping`, `tools/list` (`snapshot` read-only and
    `act` destructive with schemas from ack `toJsonSchema()`), and `tools/call`.
    Stdout is JSON-RPC only (no ANSI); diagnostics stay on stderr; missing app
    is a clean JSON-RPC error (`app-not-running`).

- Added the phase-1 Agent semantic surface (`package:artisanal/agent.dart`,
  also re-exported from `package:artisanal/tui.dart`): immutable JSON-safe
  `AgentSnapshot`, `AgentComponent`, `AgentItem`, `AgentStep`, `AgentResult`,
  and `AgentChange` DTOs; `AgentRegistry` with explicit stable refs, revisioned
  semantic snapshots, ref/label resolution with ambiguity and stale-ref
  errors, and snapshot-boundary redaction (`hidden` omission, `secret` state
  stripping with opt-in `labelSafe`). Wire shapes are validated/encoded with
  `ack` schemas (including Draft-7 JSON Schema export and field-aware schema
  error mapping). Phase-1 covers DTOs, registry, resolution, and redaction;
  policy, Program wiring, transport, and MCP bridge are described above.

- Add the headless behavior contract (`DispatchResult`, `BehaviorEffect`,
  `BehaviorContext`, and narrow `KeyHandling`/`PointerHandling`/
  `MessageHandling`/`LayoutAware`/`FrameAware`/`DisposableBehavior`
  interfaces) exported from `runtime.dart`, `tui.dart`, and the new
  `package:artisanal/behaviors.dart` entrypoint. `ListSource<T>` +
  `ListSourceAdapter<T>` provide read-only list projections, and
  `ListNavigationBehavior<T>` implements arrow/home/end/page navigation,
  wrap, disabled-row skipping, stable-key highlight tracking, deterministic
  typeahead over labels/keywords with injected timeout ticks, and activation
  proposals via `Emit(ListActivatedMsg<T>)` effects.
- `ListModel` now delegates browsing navigation and activation proposal to
  `ListNavigationBehavior<ListItem>` while keeping filtering, pagination,
  spinner, help, and its existing public API. Add optional `onActivate`
  callback; when omitted, activation returns a
  `Cmd.message(ListActivatedMsg<ListItem>)` proposal.

- Added a Worker-hosted browser demo path: `runBrowserProgramInWorker(model)`
  runs a TEA model inside a dedicated module Worker against a transferred
  `OffscreenCanvas` (same `Program`/`WebTerminalBackend`/
  `WebUltravioletRenderer` stack, no DOM access). `startBrowserWorkerProgram(
  workerScriptUrl, options:)` builds on the scoped `BrowserProgramHandle` API
  from the main thread: container/`ResizeObserver` sizing, focus-scoped input
  via the shared browser input encoder, `artisanal-ready` first-frame signal,
  and `stop()` terminating the Worker and removing the canvas.
- Extended `ListNavigationBehavior` delegation to the rest of the list family:
  `SelectModel` and `MultiSelectModel` route keymap navigation, paging, and
  select activation through the behavior while preserving pagination,
  cancellation, and their existing `SelectionMadeMsg` /
  `MultiSelectionMadeMsg` contracts; `SelectModel` gains `setItems` with stable
  item-key highlight preservation across reorders. `TableModel` delegates cursor
  movement and paging keys (keeping focus gating, viewport scrolling, and
  row-identity highlight across row reorders). `TreeModel` delegates
  visible-row navigation and activation over a flattened visible-row source
  keyed by tree IDs, with disabled-row skipping from `selectable` and host-owned
  expansion/selection restoration, viewport scrolling, and
  `TreeItemActivatedMsg` unchanged.

- Browser conditional imports now gate on `dart.library.js_interop` instead
  of `dart.library.html`, so `dart compile wasm` selects the web/stub
  implementations and `runBrowserProgram` works under `dart2wasm`.

- Added shared clock-free motion primitives to the TUI runtime (`runtime.dart`
  and `tui.dart`): `Motion`, `SpringMotion`, `TransitionMotion`, and cubic
  easings (`linear`, `easeIn`, `easeOut`, `easeInOut`). `SpringMotion` reuses
  the harmonica integrator via stiffness/damping/mass conversion with 4 ms
  sub-stepping, a 64 ms catch-up clamp, and settle precision. The progress
  bubble now advances through `SpringMotion` instead of its private `_Spring`
  wrapper.

- Added `MotionTicker` and `MotionTickMsg` for driving a core `Motion` from
  immediate-mode TEA models with generation-tagged `Cmd.tick` frames that stop
  once the simulation settles. The `frame_view_demo` example now springs toward
  arrow-key targets and goes idle at rest. The `cellbuffer` example uses
  `SpringMotion` instead of a local spring class.

- Extended `FrameLayout` constraints (`FrameLength`, `FramePercentage`, and
  `FrameFill.bounded`) with `min`/`max` limits and combined `grow` shares,
  backed by Ultraviolet's `splitRect` allocator. Overflow now shrinks later
  parts from the end instead of clipping allocations by kind.
- `Layout.visibleLength` short-circuits ASCII strings up to 4
  code units before the width cache (cheaper than a hash-map
  probe at cell/grapheme sizes, ~2-3x faster per call, and
  trivial ASCII results no longer evict cache entries kept
  for expensive non-ASCII measurements). Longer strings keep
  cache-first behavior.

- Document source indexes are denser across raw, line-text,
  parsed-line, and piece-table sources: line starts/lengths
  use typed 32-bit lists (64-bit fallback for ≥2 GiB texts),
  line ends are derived from starts instead of stored, and
  source slices share the parent line-length index through a
  window instead of copying sublists per leaf. At 18M lines,
  construction peak RSS drops ~500 MB (~25%) and build time
  ~25%, with line-access hot paths unchanged or faster.

- `TextAreaModel.replaceTextRange` applies a grapheme range
  replacement as one undoable edit without materializing the
  whole text. Multi-selection insert/delete, selected-line
  indent/delete/duplicate/move, snippet choice/mirror sync, and
  search replace-all now use descending local range edits
  instead of flattening the entire document into a grapheme
  list per operation.

- Very large documents (50k+ lines) no longer materialize every
  visual line up front: `TextView` builds a lazy visual-line
  list whose row count comes from fold arithmetic (unwrapped)
  or a width-only prefix pass (soft-wrapped), materializing
  individual segments on access. Cursor/viewport resolution uses
  direct index arithmetic instead of scanning preceding lines.
  At 618MB/18M lines: open ~6s, first frame ~0.3s (was minutes).
- Undo snapshots capture persistent document storage by
  reference (`TextDocument.captureStorage`/`restoreStorage`)
  instead of joining the whole text per edit; restoring is O(1).
- Document edits reuse full leaves and compact fragmented partial leaves
  in groups of at most 512 lines. This removes the whole-document piece
  rebuild at 100,000 lines.
- Large documents now copy only the path to a locally edited leaf and
  split overflowing branches. Unfolded, soft-wrapped views above 50,000
  lines reuse row counts for unchanged branches at the same wrap width.
  Edits across leaves and bulk replacements retain the general builder.
- Raw text sources cache grapheme offsets in sparse 256-line pages.
  The first partial-line edit no longer allocates a cache slot for every
  line in the document.
- Alternate-screen text on ANSI terminals outside Windows can scroll by
  one verified row. Inline, fixed and direct frame views retain cell diffs.
- `TextAreaModel` also gained
  a non-consuming `lastDocumentChange` peek, O(1) `isDirty`
  (storage identity + revision; manually retyping identical
  content stays dirty until saved, undoing to the saved state
  reads clean), and `view()` no longer joins the text to check
  emptiness.
- `textPatternDiagnostics` fast-paths ASCII documents/patterns
  with native string search instead of per-line grapheme lists
  (122s → ~5s at 618MB; non-ASCII keeps the exact grapheme path).

- Document construction fast-paths pure-ASCII text: `fromText`
  scans code units instead of grapheme-segmenting the whole
  buffer (minutes saved on multi-MB files; non-ASCII/CR content
  keeps the grapheme-accurate path). Visual-line display width
  measurement likewise fast-paths printable ASCII.

- `TextView` viewport builds now slice the cached visual-line list
  instead of materializing a `TextViewLine` for every document line
  on every frame (200k-line documents: ~94ms → ~14ms per scroll
  tick). `buildLines` also only consults `lineLength` for the
  cursor line. Virtual-line providers keep the full-build path.

- Keep block widths in their own cache so large frames cannot evict
  individual line measurements from the line cache. Both width caches now refresh when
  the terminal emoji presentation width changes.

- Horizontal placement measures each line once and skips splitting
  single-line text. Plain space padding now uses string repetition.

- `Ansi.stripAnsi` fast-paths strings containing neither ESC nor
  C1 control bytes, skipping the regex in render-hot measurement
  loops. Output is unchanged for all inputs.


- `Program` now handles SIGTERM and SIGHUP (in addition to SIGINT) with
  graceful shutdown: the model receives an `InterruptMsg`, then the program
  quits and restores terminal modes (mouse, focus reporting, bracketed
  paste, kitty keyboard flags, cursor, alternate screen) instead of dying
  mid-frame when a monitor/`kill` terminates it. Signal handlers are
  installed before terminal modes are enabled, and early signals during
  startup are latched and honored at init. The forced shutdown escalates
  past `QuitMsg` filters (to `kill()`) so termination and terminal
  restore are guaranteed even for prevent-quit filters. SIGKILL cannot
  be caught; see
  `docs/terminal.md` for the prompt-hook recovery pattern.

- `FilePickerModel.setWidth` now actually truncates rows
  (previously a no-op); `WindowSizeMsg` also carries the width,
  and the file-size style width matches its 8-cell field so
  sizes no longer wrap mid-row. `SelectModel`/`MultiSelectModel`
  gained `setWidth` budgets (title, items, hint, and help
  ellipsize to fit). Sequence-diagram fitting shrinks
  participant and message label budgets independently, so
  messages keep whole words in narrower budgets.

- List filter highlighting no longer applies match indices to the
  generated truncation ellipsis, and heatmap x-labels are placed
  from fractional column centers so adjacent labels cannot
  overwrite each other at widths where cells divide evenly.

- Core bubbles narrow-width fixes: the list `DefaultItemDelegate`
  truncates items to the list width (and the status line clips to
  width), table cells pad by display width so wide characters
  align and the header clips to the table width, and the progress
  percentage format unescapes `%%` (was rendering a literal
  double percent).

- Heatmaps reserve the x-label row in the plotted area and draw
  one label per column centered on its cells (truncated to cell
  width), instead of running labels together across the full width
  on top of the data.


- Fixed `Style.hyperlink` emitting a separate OSC 8 open/close pair around
  every glyph when combined with underline/strikethrough grapheme styling,
  which left labels unclickable in some terminals. Hyperlinks now emit one
  OSC 8 pair around each rendered line. `LinkComponent.isSupported` no
  longer falls back to generic ANSI support; it now reports only terminals
  known to honor OSC 8 (see `LinkComponent.supportsOsc8`).

- Added OSC 7501 Program Status Protocol support: validated `ProgramStatus`
  reports and feature-detection `ProgramStatusSupport` helpers;
  `ProgramStatusStore` parsing, hierarchy/clear, limits, OSC 133 `A` and
  OSC 9;4 mapping (suppressed after reports until RIS); `Console`/`Terminal`/TUI
  emitters; startup feature probing with `Program.programStatusSupport` and
  `ProgramStatusSupportMsg`; opt-in automatic lifecycle reports
  (`ProgramOptions.autoProgramStatus`/`withAutoProgramStatus`);
  `ProgramStatusPresentation` and rate-limited `ProgramStatusNotifier`; and the
  `program_status_demo` example. See `docs/program_status.md`.

- Bound desktop-notification subprocesses, discard their output and resolve
  executable paths without spawning `which`. Treat notification text as data
  rather than command options or interpolated AppleScript. Add
  `Console.notify(silent: true)` for independent notification/audio preferences;
  providers without silent delivery are excluded when requested.

- Add `Cmd.setDevToolsVisible` and `Cmd.requestDevToolsState`, with runtime-owned
  `DevToolsStateMsg` capability/visibility responses and shortcut notifications.
  Overlay visibility changes preserve diagnostics and do not enable capture.

- Added terminal math rendering via `katex_dart`: inline Unicode
  linearization, display cell-buffer layout, and Markdown delimiters
  `\(…\)`, `\[…\]`, and `$$…$$`. Single `$` remains literal.
- Display math covers fractions, roots, stretchy delimiters, sums/products/
  integrals with limits, matrices, accents, and boxed expressions. Unclosed
  math in Markdown renders as `…`.
- Compact Unicode scripts (`x²`, `b²`) stay on one row; `$…$` is math unless
  it looks like currency (`$5`).
- Math is part of the shared markdown document (`createMarkdownDocument` /
  `parseMarkdownNodes`). `markdownToAnsi`, `MarkdownText`, and the legacy
  ANSI/Glamour renderers all pick it up without calling `renderMath`.
- Exported `ModelBehaviorContext` from `package:artisanal/behaviors.dart` (also
  re-exported from `runtime.dart`/`tui.dart`) as the shared minimal
  `BehaviorContext` for immediate-mode TEA hosts that render after every update
  and do not provide pointer capture, behavior layers, or a focus registry. It
  records `emit`/`run` effects in `effects`, tracks `requestRepaint` in
  `repaintRequested`, and keeps missing capabilities explicit (`layerHost` is
  `null`; pointer/layer/focus methods throw `UnsupportedError`). The logs,
  million-row, finder, and agent-chat demos now use it instead of private
  `BehaviorContext` duplicates; host-specific internal contexts (`ListModel`,
  `PopupModel`, `TextInputModel`, widget component contexts) remain internal.

## 0.6.2

- Require Dart SDK 3.13.0 or newer.
- Keep diagnostics keyboard-passive by default, with explicit
  `ProgramDiagnosticsOptions.keyboardNavigation` opt-in for panel navigation.
- Support pointer tab selection, title-bar dragging, and message/output wheel
  scrolling without taking application keyboard focus. Honor the initial
  corner and preserve dragged placement across toggles, tabs, and resizing.
- Scope metrics-only accounting to actual render requests so skipped refreshes
  cannot suppress subsequent application frames. Show idle/pending FPS states
  explicitly in the diagnostics overlay.

### Added

- Added the reusable interactive `TreeModel`, `TreeItem`, and projected
  `TreeRow` Bubble primitives with stable-ID expansion/selection state,
  keyboard and mouse navigation, viewport scrolling, branch connectors, and a
  standalone string renderer for non-widget TUI applications. Trees also own
  renderer-independent horizontal panning state with `H`/`L` and shifted-arrow
  bindings.

### Fixed

- Keep one trace file handle open for the active session, flush it on close,
  and prevent teardown events from reopening a second trace file.
- Scan ANSI controls directly when measuring styled text, avoiding regular
  expression replacement work on render-time width cache misses.
- Preserve preloaded image caches in nested quote renders, handle nonpositive
  quote widths consistently, and scan opaque HTML closing tags without copying
  the remaining source for each element.
- Release transient renderer output and native-frame conversion cells on
  disposal and error paths.
- Corrected sequence diagram bounds and width fitting, preserving complete
  participant/message labels through wrapping. Added actor symbols, directional
  and bidirectional arrows, persistent activations, nested fragment regions,
  validated branch contexts, and colored group/rect backgrounds.
- Preserve Unicode grapheme widths in chart labels and report unsupported or
  malformed Mermaid syntax instead of silently omitting diagram content.
- Decode Markdown block-handler text once, so embedded-language handlers receive
  real operators such as Mermaid arrows rather than HTML-escaped tokens.
- Keep list continuation indentation independent of wrapping width and recognize
  task checkboxes consistently in tight and loose list paragraphs.
- Bounded nested GitHub disclosure segmentation and retained disclosures past
  the interactive depth limit as literal source.
- Preserved source order when fenced Markdown code appears inside list items,
  keeping the preceding prose before the code and the following item after its
  closing border while retaining code line widths and list indentation.
- Isolated Markdown code-block backgrounds and attributes at physical
  newlines, so code styling does not bleed into following rows or surrounding
  content.
- Fixed debug-overlay clipping through OSC 8 hyperlinks and wide graphemes by
  reusing UV's exact-cell ANSI clipping and isolating pen state on both sides
  of the opaque panel.
- Kept GitHub disclosure extraction out of HTML comments and literal code.
  Preserved Markdown indentation and hard breaks during display normalization,
  and avoided a range error when a disclosure begins at the first character.
- Kept raw HTML containers scoped across Markdown block boundaries, including
  nested blockquotes and open/closed details. Preserved inline HTML whitespace,
  literal code, and pre-parsed Markdown nodes through HTML normalization.
- Constrained Markdown tables to the available width with ANSI-aware header
  and cell wrapping, correct alignment, and quote/list indentation. Extremely
  narrow tables use stacked labeled fields instead of clipping their contents.
- Fixed nested blockquotes losing following list-item content when void or
  custom elements declined child traversal. Quote containers now apply spaced
  nesting prefixes to every child row and deduct their prefix width before
  wrapping.
- Fixed text decoration foreground styles being overwritten by the editor's
  base text color during rendering, restoring visible editable syntax
  highlighting and keeping configured decoration styles immutable.
- Indexed text-decoration ranges by document offset and line decorations by
  row, so viewport rendering only examines intersecting decorations instead of
  scanning every document decoration for every visible line.

## 0.6.1

### Added

- Added `DiffReviewBlocks`, a sparse code/thread display sequence with indexed
  source-row and thread lookup, and `DiffLayout.anchorsAtRow` for hit testing.
- Added `DiffReviewModel` and semantic TEA messages for source-key selection,
  range navigation, side switching, thread expansion, and revision-scoped
  updates. `DiffReviewDocument` indexes both source sides independently of
  presentation; thread placement explicitly distinguishes attached, unmapped,
  and outdated anchors without nearest-line fallback.
- Added `GitDiffModel.layout`, an immutable `DiffLayout` snapshot with exact
  source-key lookup. Rendering now emits source anchors in the same pass as
  terminal rows, and viewport-only updates reuse the snapshot.

### Fixed

- `Cmd.openUrl` now runs the browser launcher without releasing the terminal,
  keeping the alternate screen, input, and rendering active. `Cmd.exec` also
  supports `releaseTerminal: false` for non-interactive background helpers.
- Corrected split-view anchors after context lines that wrap differently in
  the left and right panels.

## 0.6.0

### Added

- Added shared command-palette items, scored matches, deterministic matching,
  viewport windows, stable item IDs/payloads, editor command state, and a
  scrolling TEA modal overlay (`CommandPaletteOverlay` +
  `CommandPaletteComponent`). Widget and string-view hosts now share one
  matcher, selection, and visible window.
- Added FFI-free editor seams `text_language.dart` (`EditorLanguageAdapter` +
  `EditorLanguageRegistry`) and `syntax_tree.dart` (`EditorSyntaxNode` /
  `EditorSyntaxTree` / `SyntaxTreeProvider` DTOs) so Tree-sitter, LSP, or
  custom language backends can plug in from their own packages without the
  core bundling native dependencies.
- Added `code_extensions.dart` as the opt-in home for builtin language
  behavior; the minimal `editor_core.dart` barrel now exports only the
  versatile core.
- Added `codeShouldIncreaseIndentForAdapter` alongside the legacy
  string-based indent helper.
- Added prompt-composer helpers: tracked paste placeholders
  (`text_placeholders.dart`), prompt normalization + external-editor
  resolution (`prompt_content.dart`), and IDE selection ingestion
  (`editor_selection.dart`), with a `prompt-composer` TUI example wiring all
  four together (`TextAreaModel` + `Cmd.openEditor` + placeholders +
  selection context).
- Disabled kernel XOFF flow control (`stty -ixon`, state saved/restored)
  while stdio raw mode owns the terminal, so `Ctrl+S`/`Ctrl+Q` reach TUI
  apps as keys instead of freezing output.
- Fixed shared `pgup`/`pgdown` key-binding aliases and prevented unmodified
  special-key aliases from accidentally matching modified key events.
- Added an editor-core boundary test (no `dart:io`/`dart:ffi`, no builtin
  imports from core, builtins excluded from the minimal barrel).
- Added advanced editing capabilities: bracket matching
  (`text_brackets.dart`), regex find/replace with sessions
  (`text_search.dart`), multi-selection sets (`text_selection_set.dart`),
  atomic workspace edits with preview (`workspace_edits.dart`), snippets
  with tabstop sessions (`text_snippets.dart`), and indent folding
  (`text_folding.dart`).
- Added portable editor commands and keymaps, completion and code-action
  provider contracts, asynchronous syntax sessions, configurable work budgets,
  and document snapshot persistence/recovery.
- Added reusable UTF-8 byte/grapheme coordinate conversion and a
  generation-safe `AsyncSyntaxTreeSession` for optional native or isolate-based
  structural parser adapters.
- Added an optional `tree_sitter_language_pack` example package demonstrating
  native runtime ownership, asynchronous parsing, syntax-tree DTO conversion,
  UTF-8 byte-to-grapheme span mapping, and live syntax decorations in an
  editable `TextAreaModel` without adding FFI to editor core.
- Expanded `TextAreaModel` with command dispatch, undo/redo, dirty revisions,
  search and diagnostics navigation, completion acceptance, clipboard
  transactions, and multi-cursor character, word, line, vertical, selection
  extension, indent/outdent, and line move/duplicate/delete operations.
- Enforced editor work budgets in search (truncated matches), decoration
  layers, completion lists, and synchronous syntax scheduling.
- Added `EditorRangeResolver`, `mapSelectionRanges`, and `mapSelectionEnds` so
  motions and edits share selection-set transforms; routed textarea keys
  through named commands (including argument-taking insert and undoable
  transpose/word-case transforms), exposed line and selection transforms to
  command palettes, added typed selection wrapping and Markdown line-transform
  commands, added portable indent/cleanup/sort command options, and made
  `TextView` skip folded lines without stranding cursors in hidden bodies.
- Preserved each selection range's anchor and active edge independently, so
  repeated backward extension, anchor crossing, edit mapping, and primary
  cursor placement behave consistently for one or many selections.
- Added fold-aware preferred-column vertical motion and retained a separate
  column affinity for every active textarea cursor, restoring columns after
  short lines and resetting the affinity after horizontal movement. Soft-wrap
  mode follows projected visual rows and retains terminal-cell columns;
  Home/End use visual-row boundaries while logical-line commands remain
  separately dispatchable, and Page Up/Page Down move or extend selections by
  viewport-sized visual-row pages. Shift+Ctrl+Home/End extends selections to
  document boundaries through stable commands.
- Added `MemoryEditorDocumentStore` plus a file-backed example store for
  save/recovery workflows.
- Added a full-screen alternate-buffer `advanced-editor` example with find
  and replace, completion and code-action overlays, syntax sessions,
  persistence/recovery, folding, snippets, and matching brackets.
- Added inline media: typed chip elements (`text_inline_elements.dart`)
  plus the attachment lifecycle (`media_attachments.dart`: preview
  pipeline, viewer state, capability-gated affordances), pasted/dropped
  path recognition (`media_paths.dart`, via `package:path`), a
  `cursorOffset` getter on `TextAreaModel` for overlay hit-testing, and a
  full-screen `media-composer` example wiring the chip → cursor preview →
  modal viewer workflow (mime types via `package:mime`).
- Chip elements track edits by position diff, never marker text: pasted
  marker-looking text cannot hijack elements, typing inside a chip
  destroys it, chips refuse nesting, and prompts cap at ten images.
- Added a TEA-native modal popup (`renderModal` + `ModalChrome`, with box
  chrome from the Style-driven `PanelComponent` and splicing via
  ultraviolet's `cutAnsiByCells` slicer) and exported the image renderer
  (`ImageProtocol`, `detectImageProtocol`, `renderImageToAnsi`) from the
  markdown barrel; the `media-composer` viewer paints halfblock pixels
  or terminal-native Kitty/iTerm2/Sixel images inside the modal, with a
  manual protocol cycle (`ctrl+p`) and `esc`/`q` viewer close.
- Added `FrameView`, `FrameArea`, and `FrameRenderable` for immediate-mode TEA
  views that position Artisanal styled strings without exposing renderer cells.
- Added pure horizontal and vertical `FrameLayout` splitting with fixed,
  percentage, weighted-fill, gap, and inset constraints.
- Added `FrameArea.inset` and `FrameArea.centered` geometry helpers for pane
  content and overlays.
- Added a responsive, core-only positioned-frame dashboard example covering
  nested layouts, selection state, narrow stacking, and overlays.
- Documented when TEA applications should return `String`, `View`, or
  `FrameView`, including positioned layout and styling guidance.
- Covered structured frame rendering through `Program` and both supported core
  runtime entrypoints.
- Added an opt-in, program-owned developer tools overlay for raw TUI and widget
  applications. It supports a configurable `KeyBinding`, recent messages,
  captured output, render metrics, hot-reload statuses, and a shared custom
  metrics registry.
- Added focused `charting.dart`, `git_diff.dart`, `layout.dart`,
  `markdown.dart`, `runtime.dart`, `scoring.dart`, and `text_editing.dart`
  entrypoints so reusable packages can import only the features they need.

### Changed

- Moved builtin language data out of core logic: `CodeLanguageProfile` now
  implements `EditorLanguageAdapter`, and the colon-indent rule lives on the
  Python/YAML adapters instead of a hardcoded branch in `code_edit_policy.dart`.
  `resolveCodeLanguageProfile` keeps its signature as a registry-backed shim.
- Split `editing.dart` / `viewing.dart` barrels into core-only exports;
  `package:artisanal/editor_core.dart` and `package:artisanal/artisanal.dart`
  re-export `code_extensions.dart` for backwards compatibility.
- Kept terminal graphics commands outside DEC synchronized-update frames so
  Kitty placements render correctly in Ghostty.
- Simplified CLI GUI helpers behind shared presentation, prompt, and operation
  services. `Console` and `Console.components` now use the same capability,
  styling, spinner, progress, task, workflow, countdown, and prompt
  implementations instead of delegating to each other or maintaining parallel
  lifecycle code.
- Implemented the `FrameLayout` facade with Ultraviolet rectangles, fixed and
  percentage constraints, and stable largest-remainder allocation rather than
  maintaining duplicate layout primitives.
- Reserved the actual wrapped height of persistent log lines before painting a
  structured frame.
- Simplified and hardened hot-reload initialization: concurrent starts now
  share one attempt, shutdown waits for watcher disposal, reassembly completes
  before success is reported, and initialization no longer mutates the
  process working directory. Entrypoints outside `bin`, `lib`, and `test` are
  watched directly, including editor saves that replace the original file.
- Delegated Kitty, iTerm2, and Sixel image protocol encoding to Ultraviolet,
  removing three duplicated renderer implementations while preserving the
  public terminal API.
- Routed Ultraviolet integration through package-owned public entrypoints and
  removed duplicated one-line renderer, Unicode, and color-profile forwarding
  libraries.
- Added a narrow, platform-safe `runtime.dart` entrypoint for reusable and
  browser-capable consumers of the core TEA runtime.
- Kept Markdown text rendering browser-compatible while retaining native image
  downloading and SVG rasterization on `dart:io` platforms.
- Reduced the published package archive by excluding repository-hosted demo
  media.
- Generalized the browser runner as `runBrowserProgram(Model)` and the shared
  network-host lifecycle as `TerminalHostServer`.
- Added elapsed timestamps and the documented script, capture, and tag metadata
  to trace output. Reconfiguration now resets paths, headers, and tag filters;
  test-controlled events use the injected clock, and `clear: true` replaces
  existing output. Invalid structured fields and filesystem failures no longer
  allow optional tracing to terminate the running application, and invalid
  tag-only allow-lists now fail closed instead of enabling every category.
  Multiline log content is encoded as one record and cannot forge structured
  events consumed by replay tooling.
- Changed DevTools message instrumentation to use independently paired
  asynchronous timeline tasks, preserving valid timelines when several
  messages are queued together. Dropped messages and shutdown now also clear
  pending-message accounting.

### Fixed

- `Console.spin` now honors custom completion messages, and generated spinner
  results use the task's completed elapsed time rather than a near-zero
  precomputed duration.
- Non-interactive tasks, spinners, and progress operations now avoid terminal
  allocation, cursor control sequences, and unterminated output when
  `clearOnDone` is enabled.
- Non-interactive number prompts now validate configured defaults, and
  multi-select prompts consistently ignore invalid default indices.
- Retained the optional `InlineAnimation.renderConfig` constructor parameter
  for backwards compatibility while deriving animation behavior from the
  terminal.
- Non-interactive task groups now report unrun operations as skipped after a
  failure, matching the interactive task-group result.
- Generated Zsh completion wrappers now forward the actual cursor position
  instead of treating every completion request as if the cursor were at the
  start of the command line.
- Preserved underline colors when copying `Style` and kept a standalone
  `TextStyle.decorationStyle` from enabling an otherwise unspecified underline.
- Kept `TextStyle` underline and line-through decorations continuous across
  interior spaces while preserving `Style`'s explicit whitespace controls.
- Preserved ANSI styling and hyperlinks across `Layout.wrap()` continuation
  lines and hard-wrapped overlong text to its requested cell width.

### Removed

- Removed the unused out-of-process remote plugin protocol, process host,
  manifest and schema APIs, examples, and CI precompiler.
- Removed the unused Forge2D dependency, physics helpers, documentation, and
  physics demo page.
- Removed the unused `chalkdart` dependency, unreachable web bootstrap code,
  obsolete color-profile forwarding files, and the abandoned duplicate
  documentation site.
- Removed the dependency on `artisanal_widgets`, including the widget runner
  APIs and the `widgets.dart` / `testing.dart` re-export entrypoints. Widget
  applications now import those APIs from `package:artisanal_widgets`.

## 0.5.0

### Added

- Added immutable, value-equal `TextStyle` declarations with Flutter-shaped
  `FontWeight`, `FontStyle`, and `TextDecoration` values, `copyWith()`,
  parent/child `merge()`, and `Style` composition through `applyTo()` and
  `toStyle()`.
- Added `ComponentTheme` presets and semantic style bundles for built-in
  console prompts and display components, configurable through `Console`.
- Added the standalone `example/widget_catalog.dart` CLI for browsing every
  built-in Bubble/display component and rendering preset showcases.
- Added the public `widgetCatalogEntries` registry and `filterWidgetCatalog()`
  helper for application-owned catalogs, command palettes, and help screens.
- Added category-aware keyboard search to the widget catalog, plus VHS tapes
  and golden snapshots covering the preset showcase.
- Added `ScreenMode.fixed` and `FixedViewport` for rendering into an arbitrary
  primary-screen rectangle without clearing surrounding terminal content.
- Added world-coordinate canvas shapes (`CanvasLine`,
  `CanvasRectangle`, `CanvasCircle`, and `CanvasPoints`) backed by the existing
  braille chart canvas.
- Added an `uv-effects` TUI example showing the low-level
  `Canvas` -> `BufferRenderSink` -> terminal effects pipeline.

### Changed

- Routed fixed viewports through the UV renderer with clipped row and column
  addressing, viewport-scoped clears, and preservation of surrounding primary
  screen content.
- Reset fullscreen UV diff state whenever terminal geometry changes so a frame
  is never compared against cells from the previous width.

### Fixed

- Invalidate cached remote-plugin kernel snapshots when the active Dart SDK
  changes, avoiding invalid SDK hash failures after SDK upgrades.
- Fixed horizontal downsizing artifacts by forcing a clean repaint after the
  screen buffer shrinks and disabling geometry-sensitive scroll operations
  during resize.
- Kept inline and fixed-viewport cleanup bounded to the rows and columns owned
  by the application.

## 0.4.0

### Added

- Added `option()`, `hasOption()`, `argument()`, `arguments`, and
  `argumentCount` convenience methods to `Command` (Laravel/Artisan-style).
  Instead of raw `argResults!['name']`, commands can now write
  `option('name') as String?`, `argument(0)`, etc.
- Added `CommandRunner.detectExecutableName()` static method that
  auto-detects the binary name from `Platform.script`. Compiled binaries
  show their filename (`artisan`), while `dart run` invocations show
  `dart run path/to/script.dart` in usage help.
- Added `getNamespaces()` and `allCommandsInNamespace()` to `CommandRunner`
  for programmatic namespace inspection (matching Symfony Console's
  `Application::getNamespaces()` and `Application::all($namespace)`).
- Added namespace-aware error recovery: typing a namespace prefix (e.g.,
  `db` where `db:migrate`, `db:seed` exist) shows subcommands instead of
  a "command not found" error. Exits with code 1, matching Symfony.
- Added Symfony-style error blocks: `UsageException` output is now rendered
  as a styled `<error>` block (white-on-red in ANSI mode) written to stderr,
  matching Laravel Artisan's `formatBlock($message, 'error', large: true)`.
- Added `_extractAllNamespaces()` for extracting parent namespace parts from
  nested command names like `cache:user:list`.
- Added `example/args/` directory with a comprehensive, self-documented demo
  covering all 14 args improvements (namespaces, subcommands, verbosity,
  non-interactive mode, shell completion, error blocks, help themes, etc.).

### Changed

- `CommandRunner.run()` now attempts namespace discovery before falling back
  to `_printUsageError`. If the missing command matches a namespace prefix,
  subcommands are listed instead.
- `_printUsageError()` now writes styled error blocks to stderr instead of
  plain text to stdout.
- `_handleMissingCommandAsNamespace()` now exits with code 1 instead of the
  default `usageExitCode` (64), matching Symfony Console behavior.
- Removed `_error()` method; replaced by `_styleErrorBlock()` which applies
  proper white-on-red `<error>` styling.
- Updated library-level documentation in `args.dart` to include a complete
  GreetCommand example using the new argument/option helpers.

## 0.3.1

### Added

- Added automatic shell tab-completion for `CommandRunner` via `ShellCompleter`,
  covering top-level commands, subcommands, option flags, and allowed values.
  Enabled by default; opt out with `enableShellCompletion: false`.
- Added `ShellCompleter.generate(executableName)` and `generateAll(names)` for
  producing bash/zsh/tcsh completion scripts that can be sourced from shell rc files.
- Added `unknownCommandFallback` to `CommandRunner` for shim-style CLIs that
  delegate unknown commands while keeping built-in completion automatic.
- Added `completion: ^1.0.2` dependency.
- Added a scrollback-preserving inline TUI guide plus richer inline examples
  and trace inspection tooling for bottom-pinned command dashboards.
- Added inline renderer regression coverage for native scrollback, resizing,
  log insertion, cleanup, and non-alt-screen behavior.

### Changed

- Reduced UV-backed TUI render overhead by reading the terminal size once per
  render pass.
- Updated workspace dependency constraints for the current `ultraviolet` and
  `artisanal_widgets` releases.

### Fixed

- Fixed bottom-anchored inline rendering so `Cmd.println` output is inserted
  above the pinned UI without clearing scrollback or pushing the panel down.
- Fixed inline resize handling so renderer clears stay scoped to the inline
  viewport instead of erasing prior terminal history.

## 0.3.0

### Added

- Added `NumberInputModel` bubble for numeric input prompts with min/max validation and configurable step.
- Added `SuggestModel` bubble for auto-complete suggestion prompts with fuzzy filtering.
- Added `Console.clearScreen()` to clear the terminal screen.
- Added `Console.setTerminalTitle(String)` to set the terminal window title.
- Added `Console.notify(String)` to send a desktop notification.
- Added `Console.grid(List<List<String>>)` to render a formatted grid/table to the console.
- Added `Console.number(...)` interactive prompt for reading a numeric value from the user.
- Added `Console.suggest(...)` interactive prompt for auto-complete suggestion input.

### Fixed

- Fixed terminal corruption on Ctrl+C by enabling `signalHandlers: true` and `sendInterrupt: true` in `promptProgramOptions`, `dataTablePromptOptions`, and `textareaPromptOptions` so SIGINT is caught before killing the process and the terminal is properly restored.
- Fixed `InterruptMsg` handling in all 14 `_*PromptModel` wrapper models so Ctrl+C during any prompt gracefully restores the terminal.
- Fixed `_AnticipatePromptModel` so an `InterruptMsg` arriving before `init()` completes (via `_initDone` guard) exits cleanly instead of hanging.
- Fixed `runSpinnerTask` to call `future.ignore()` so a rejected future before the `await` does not produce an unhandled error.

- Added `example/tui/remote_plugin_generic_service_host_demo.dart` plus a
  matching guest plugin demo, showing how to register a custom schema-backed
  `host.ping` generic service and call it from an out-of-process plugin.
- Fixed init-time exec restore ordering so the first visible frame is only marked complete after a real paint, preserving the initial restored frame before exec-completion updates run.
- Wired the `remote_plugin_workspace` example through the new remote-surface input router, including click-to-focus behavior and a `--snapshot-click=` test mode for deterministic example coverage.
- Extended the `remote_plugin_workspace` example to route keyboard input into the focused plugin surface, including a `--snapshot-key=` path so the example regression can assert focused-plugin key handling deterministically.
- Extended the `remote_plugin_workspace` example to route mouse-motion events into hovered plugin surfaces, including a `--snapshot-motion=` path so the example regression can assert hover-style remote input deterministically.
- Bound the `remote_plugin_workspace` host example to the remote clipboard service and taught the activity plugin to surface the returned clipboard text on `c`, so the workspace demo now exercises a real host-owned RPC end to end.
- Added generic `plugin.service.request` / `host.service.response` protocol messages plus a guest-side `RemotePluginGuestServices.call(...)` helper, so future host-owned RPCs can share one versioned envelope instead of growing one bespoke message pair per service.
- Added `RemotePluginGenericHostService` plus `RemotePluginHostConnection.bindGenericService(...)`, so hosts can dispatch the new generic service envelope by `service + method` without hand-writing message loops for each plugin connection.
- Added optional request/result schema validation to `RemotePluginGenericHostService.register(...)`, so host-owned generic RPCs can reject malformed JSON payloads before they reach service handlers.
- Bound the built-in generic clipboard, URL-open, notification, and file-picker helpers to explicit request/result schemas too, so the shared service path now validates those host-owned capabilities consistently instead of only custom generic handlers.
- Added optional request/result schema validation to `RemotePluginGuestServices.call(...)` too, and taught the built-in guest clipboard/URL-open/notification/file-picker helpers to use it on their generic-service branches, so plugins now validate shared-RPC payloads on both sides of the boundary.
- Added optional `RemotePluginServiceDescriptor` discovery payloads to `host.hello` and taught the built-in guest service helpers to consult them, so plugins can discover the exact `service.method` pairs and JSON schemas a host exposes instead of relying on the coarse `services` capability alone.
- Added `RemotePluginGenericServiceCatalog` plus `bindGenericServiceCatalog(...)`, so hosts can register generic service handlers once, reuse the derived discovery descriptors in `host.hello`, and then bind the same catalog to a plugin connection without duplicating setup.
- Added `RemotePluginHostConnection.startProcess(..., genericServices: ...)`, so hosts can pass one generic service catalog that is automatically advertised in `host.hello`, bound on connect, and disposed with the connection.
- Updated the standalone remote-plugin host demos to use `RemotePluginHostConnection.startProcess(...)` directly, so the public example path now matches the bundled host-side connection API instead of the older manual process/session/controller wiring.
- Added `RemotePluginHostConnection.startManifest(...)` and updated the manifest-backed workspace example to use it, so manifest-discovered plugin hosts no longer need to resolve entrypoints and working directories by hand.
- Added direct host-connection coverage for `RemotePluginHostConnection.startManifest(...)`, including manifest-relative entrypoint resolution plus auto-bound generic service startup.
- Unified the built-in generic clipboard, URL, notification, and file-picker registrations behind one shared implementation path, so service catalogs, bound generic host services, and descriptor generation stay in sync.
- Added `loadRemotePluginManifest(...)` and `RemotePluginHostConnection.startManifestFile(...)`, so hosts can validate and launch one manifest-backed plugin file directly without first loading a full manifest directory.
- Added a `remote_plugin_schema_dump` example and documented the schema-backed remote-plugin startup path, so plugin authors can dump `RemotePluginProtocolSchemas`, `RemotePluginManifestSchemas`, and built-in generic service descriptors without reading the source tree.
- Added `registerBuiltIns(...)` to the generic remote-plugin service catalog and bound generic host service, so hosts can wire the built-in clipboard/URL/notification/file-picker services without repeating four separate registrations.
- Added `RemotePluginGenericServiceCatalog.builtIns(...)`, so hosts can construct a ready-to-bind built-in generic service catalog in one expression instead of creating an empty catalog first.
- Updated the `remote_plugin_workspace` host and host-connection coverage to reuse one generic service catalog across multiple plugin connections, so the example path now dogfoods the intended register-once/bind-many service model.
- Added `RemotePluginWorkspace` as a reusable manifest-backed multi-plugin host helper, so library users can launch a shared remote-plugin workspace with one call instead of rebuilding manifest loading, connection maps, shared surfaces, router wiring, and focus helpers in app code.
- Migrated clipboard onto the generic remote-plugin service path too, so guest clipboard helpers now use `plugin.service.request` / `host.service.response` whenever a host advertises `services`, while the older typed clipboard messages remain available for backward compatibility.
- Migrated URL-opening onto the generic remote-plugin service path too, so guest URL helpers now use `plugin.service.request` / `host.service.response` whenever a host advertises `services`, while the older typed URL-open messages remain available for backward compatibility.
- Migrated notifications onto the generic remote-plugin service path too, so guest notification helpers now use `plugin.service.request` / `host.service.response` whenever a host advertises `services`, while the older typed notification messages remain available for backward compatibility.
- Migrated file-picker requests onto the generic remote-plugin service path too, so guest picker helpers now use `plugin.service.request` / `host.service.response` whenever a host advertises `services`, while the older typed file-picker messages remain available for backward compatibility.
- Updated the `remote_plugin_workspace` example host to advertise `services` and bind its clipboard capability through the generic host-service registry, so the flagship multi-plugin demo now dogfoods the shared RPC path too.
- Extended the `remote_plugin_workspace` activity plugin to call the host URL-open and notification services too, so the flagship multi-plugin demo now visibly exercises three shared host-owned RPCs instead of only clipboard.
- Extended the `remote_plugin_workspace` activity plugin to call the host file-picker service too, so the flagship multi-plugin demo now visibly exercises all four built-in shared host-owned RPCs.
- Added `RemotePluginSurfaceInputRouter` so hosts can turn resolved remote surface placements into focus, blur, mouse, and key routing without rebuilding per-surface dispatch logic by hand.
- Added `RemotePluginSurfaceInputRouter.sendTuiMouse(...)` so host apps can forward runtime `MouseMsg` events into remote plugin surfaces without rewriting button/action translation by hand.
- Added resolved placement and hit-test helpers for remote plugin surfaces, so hosts can map global coordinates into the topmost plugin panel or popup using the same placement logic as UV composition.
- Added manifest-backed remote plugin discovery helpers plus workspace example manifests, so hosts can validate and load plugin process specs from `*.plugin.json` files instead of hardcoding entrypoints in app code.
- Added typed remote plugin file-picker request/response messages plus reusable host and guest helpers, so plugins can ask hosts to select files or directories without inventing custom service glue.
- Added `RemotePluginGuestServices` so guest plugins can call clipboard, URL-open, and notification host services with awaitable helpers instead of hand-rolling request ids and response matching.
- Added typed remote plugin notification request/response messages plus a reusable host-side notification responder, so plugins can ask hosts to surface success/info/warning/error notices without inventing custom protocol messages.
- Added typed remote plugin URL-open request/response messages plus a reusable host-side URL opener, so plugins can start delegating external link launches back to the host without custom transport glue.
- Added typed remote plugin clipboard request/response messages plus a reusable host-side clipboard responder, so out-of-process plugins can start using host-owned services without inventing ad hoc JSON on top of the surface transport.
- Added a `remote_plugin_workspace` example directory with a full host app plus multiple guest plugins, including a snapshot mode for regression testing and local experimentation.
- Added `RemotePluginHostConnection.startProcess(...)` so plugin hosts can launch a process, complete the handshake, and bind surface state through one host-side entrypoint instead of manually wiring process, session, and controller objects.
- Added a popup-oriented remote plugin host/guest example pair that exercises anchored child surfaces and UV composition on top of the new remote plugin controller and layer builder.
- Added `buildRemotePluginSurfaceLayers(...)` plus `RemotePluginSurfacePlacement` so hosts can turn stored remote plugin surfaces into positioned UV layers and compose anchored child surfaces without rebuilding placement logic by hand.
- Added `RemotePluginSurfaceDrawable` so remote plugin surface state can be rendered directly through the existing UV `Drawable`/`Canvas` stack instead of requiring hosts to reimplement cell translation by hand.
- Added `RemotePluginSurfaceController` so plugin hosts can bind a `RemotePluginSession` directly to host-side surface state updates instead of wiring lifecycle and frame routing by hand.
- Added a runnable remote-surface host/guest example pair that launches a plugin process, completes the hello handshake, applies plugin frames into host surface state, and prints the resulting rendered panel.
- Added `RemotePluginGuestSession` plus a stdio binding helper so plugin processes can complete the host/plugin hello handshake and speak the remote-surface protocol without rebuilding channel setup by hand.
- Added `RemotePluginSurfaceStore` so hosts can apply remote-surface open/resize/frame/close messages into concrete per-surface cell state before later compositing.
- Added `RemotePluginSession` and pre-listener channel buffering so host/plugin hello handshakes can complete reliably even when plugins emit `plugin.hello` immediately on startup.
- Added stable `package:artisanal/plugins.dart` with a typed remote-surface plugin protocol, JSON schema definitions, and message validation helpers for future out-of-process plugin hosts.
- Added newline-delimited JSON transport helpers for the remote-surface plugin protocol so plugin hosts can speak the wire format over stdio or sockets without rebuilding framing logic.
- Added `RemotePluginJsonChannel` so plugin hosts can bind typed remote-surface messages directly to line or byte streams instead of managing framing and validation manually.
- Added `RemotePluginProcess.start(...)` so plugin hosts can launch stdio-based plugin executables and interact with them as typed remote-surface message streams.
- Added `withoutStartupTitle()`, `withoutStartupProbeOverride()`, `withoutInput()`, `withoutOutput()`, `withoutCancelSignal()`, and `withoutMovementCapsOverride()` helpers so `ProgramOptions` can clear nullable overrides without rebuilding options manually.
- Added `ColorPaletteMsg` and `Cmd.requestColorPalette()` so OSC 4 palette replies are exposed through the TUI runtime instead of staying UV-internal.
- Added `CursorPositionMsg` and `Cmd.requestCursorPositionReport()` so cursor-position reports are exposed through the TUI runtime instead of staying UV-internal.
- Added `Cmd.requestPrimaryDeviceAttributesReport()` so DA1 capability queries have an explicit TUI command helper instead of requiring raw escape writes.
- Added `Cmd.requestKeyboardEnhancementsReport()` so kitty keyboard support queries have an explicit TUI command helper instead of requiring raw escape writes.
- Added `Cmd.requestSecondaryDeviceAttributesReport()` so DA2 capability queries have an explicit TUI command helper instead of requiring raw escape writes.
- Added `Cmd.requestTertiaryDeviceAttributesReport()` so DA3 capability queries have an explicit TUI command helper instead of requiring raw escape writes.
- Added `Cmd.requestTerminalVersionReport()` and `Cmd.requestTermcapStrings()` so XTVERSION and XTGETTCAP queries have explicit TUI command helpers instead of requiring raw escape writes.
- Added `Cmd.requestColorSchemeReport()` so terminal light/dark scheme queries have an explicit TUI command helper instead of requiring raw escape writes.
- Added `Cmd.requestModifyOtherKeysReport()` so xterm ModifyOtherKeys status queries have an explicit TUI command helper instead of requiring raw escape writes.
- Added `ModifyOtherKeysMsg` plus device-attribute report messages so UV capability/startup reports no longer fall back to raw UV events in the TUI runtime.
- Added `ModeReportMsg`, `ColorSchemeMsg`, and `Cmd.requestModeReport()` so UV mode-status replies and light/dark color-scheme reports are exposed through the TUI runtime instead of falling back to raw UV events.
- Added `WindowPixelSizeMsg`, `CellSizeMsg`, and matching `Cmd` request helpers so UV pixel-size and cell-size reports are exposed through the TUI runtime instead of staying UV-internal.
- Added `ProgramOptions.startupProbes` / `withStartupProbes(...)` so custom terminals can explicitly opt into or out of UV startup probing.
- Added `ProgramOptions.sendSuspendSignal` / `withoutSuspendSignal()` so `SuspendMsg` can exercise the full terminal release/restore lifecycle without sending `SIGTSTP`.
- Added stable `package:artisanal/runtime.dart` and `package:artisanal/hosts.dart` entrypoints for the focused TEA runtime and host/backend surfaces.
- Added stable `package:artisanal/app.dart`, `package:artisanal/editors.dart`, `package:artisanal/selection.dart`, and `package:artisanal/testing.dart` re-exports for the supported widget modules.
- Added `blendColor()` to the public style blending helpers so callers can interpolate a single color pair without building a gradient first.
- Added adaptive light-theme defaults to the built-in browser host page and made it emit live color-scheme reports when the browser theme changes while the hosted session is still using the page defaults.
- Made the built-in browser host page retint its toolbar and status badges from the hosted terminal theme, so browser-backed sessions no longer keep dark page chrome after a light-theme switch.
- Made the built-in browser host page switch its default ANSI palette with the hosted light/dark theme too, so `OSC 4` queries and palette resets stay consistent with browser-backed theme changes until the session overrides them.
- Preloaded light/dark CSS variables for the built-in browser host page so browser-backed sessions paint with the correct page theme before the host script finishes applying runtime state.

### Changed

- Reoriented remote plugin surface lifecycle messages to the `plugin.surface.*` wire family so the protocol matches the current model where plugins announce the surfaces they want hosts to render.
- Clarified the widget import guidance so `package:artisanal/...` widget entrypoints are documented as umbrella convenience re-exports, while `artisanal_widgets` remains the primary widget package for widget-first apps.
- Clarified the `ProgramOptions.mouse` and `mouseMode` docs so passive hover behavior explicitly points callers to `MouseMode.allMotion` instead of the `mouse: true` cell-motion default.
- Improved editor text-document offset mapping with cached line starts, and added triple-click whole-line selection across the shared text input surfaces.
- Prevented late external-process completion from restoring the terminal or delivering completion messages after the program has already quit, been killed, or lost its backend host session.
- Made direct `Program.kill()` abort active startup probes immediately, so kill behaves like quit/backend shutdown during pre-render and emoji probing.
- Deferred renders and stateful terminal control writes while `Program` temporarily releases the terminal for exec/suspend, then reapplied deferred titles and inline alt-screen/mode state on restore.
- Paused frame-tick and metrics timers while `Program` temporarily releases the terminal for exec/suspend, then resumed them cleanly on restore so background timers do not run against a released terminal.
- Reapplied `startupTitle` when restoring the terminal after exec/suspend when no view-scoped title override is active.
- `package:artisanal/widgets.dart` now re-exports the stabilized `package:artisanal_widgets/widgets.dart` surface instead of the broader experimental compatibility entrypoint.
- Made `Program` treat view-scoped terminal metadata declaratively, resetting colors, progress bars, focus reporting, bracketed paste, mouse mode, and kitty keyboard enhancements when later frames stop requesting them.
- Made `Program` reset view-scoped window titles and cursor styling declaratively, falling back to `startupTitle` when later frames drop a title override and restoring the default cursor shape when cursor metadata clears.
- Moved UV capability probing behind the first frame so pre-render startup probing only blocks on theme detection, not DA2/kitty capability replies.
- Updated the basic runtime-only TUI examples to import the stable `package:artisanal/runtime.dart` surface instead of the broader compatibility barrel.
- Updated more core runtime-only TUI examples to import the stable `package:artisanal/runtime.dart` surface instead of the broader compatibility barrel.
- Updated the widget gallery, kitchen sink, zone, mouse, cellbuffer, and UV input examples to opt into `MouseMode.allMotion` so passive hover and free pointer motion work without a button press.

### Fixed

- Buffered early non-surface `RemotePluginSurfaceController` traffic until the first host listener attaches, so startup clipboard/URL/notification/file-picker requests are not dropped before host service binders subscribe.
- Buffered post-handshake host/plugin session traffic until the first listener so eager surface frames are not dropped when callers attach `messages` just after `connect(...)`.
- Fixed `ProgramOptions.withoutFilter()` so it preserves `mouseMode` instead of silently resetting it to `MouseMode.none`.
- Taught the default browser host page to answer terminal color-scheme, foreground/background/cursor color, DA1, and XTVERSION queries and to forward browser focus changes and bracketed paste while those modes are enabled, so hosted browser sessions can participate in startup probing and runtime input delivery without leaking those control sequences into visible output.
- Taught the default browser host page to answer cursor-position and window/cell size queries, including the extended cursor-position reply used by the emoji-width probe, so hosted browser sessions can participate in more of the runtime report and startup-probe surface without timing out on those requests.
- Taught the default browser host page to answer DA2 and kitty-keyboard capability queries so the post-render UV startup capability probe can complete on browser-backed sessions instead of always timing out.
- Taught the default browser host page to answer DA3 capability queries, so browser-backed sessions can participate in tertiary device-attribute reporting too.
- Taught the default browser host page to answer XTGETTCAP requests for `RGB` and `TN`, so browser-backed sessions can participate in termcap-style capability discovery without requiring custom page glue.
- Taught the default browser host page to intercept OSC 52 clipboard reads and writes, mapping them onto the browser clipboard when available and replying with empty clipboard payloads when browser clipboard access is unavailable.
- Taught the default browser host page to answer private mode report queries for focus reporting and bracketed paste, so `Cmd.requestModeReport(1004/2004)` can complete against hosted browser sessions.
- Taught the default browser host page to answer xterm ModifyOtherKeys status queries and track later ModifyOtherKeys writes, so hosted browser sessions can report that state too.
- Taught the default browser host page to track mouse mode enable/disable writes and answer mode report queries for 1000/1002/1003/1006, so mouse-mode status requests work against hosted browser sessions too.
- Taught the default browser host page to consume OSC 0/2 title updates and mirror them into the browser tab title and toolbar heading, so hosted sessions reflect runtime window-title changes instead of dropping them.
- Taught the default browser host page to apply OSC 10/11/12 color changes and OSC 110/111/112 resets to the browser-hosted terminal theme, so hosted sessions can follow runtime foreground/background/cursor color updates after startup.
- Made browser-host color-scheme and OSC color queries reflect the current hosted theme state after OSC 10/11/12 and 110/111/112 mutations, not just the startup defaults.
- Made the default browser host page refit and resend terminal size when the terminal element itself resizes or browser font metrics finish loading, not just on `window.resize`.
- Taught the default browser host page to answer `OSC 4 ; index ; ?` palette queries and track palette mutations/resets, so browser-backed sessions can participate in palette reporting too.
- Reset cursor color overrides during terminal restore/cleanup paths and hardened startup background probing so the first rendered frame can reflect the probed terminal background.
- Hardened the pre-render theme probe so the first rendered frame can also follow an explicit terminal light/dark color-scheme reply when OSC 11 background color is unavailable.
- Treated `SuspendMsg` as a critical startup-probe lifecycle message so suspend aborts pre-render and emoji probes immediately instead of waiting on their timeouts.
- Treated `ExecProcessMsg` as a critical startup-probe lifecycle message so exec release aborts active startup probes immediately instead of waiting on their timeouts.
- Added end-to-end runtime coverage for foreground and cursor color requests through the `Program` message path.
- Fixed inline-mode dynamic alt-screen handling so command-driven and view-driven alt-screen toggles reset cleanly on later frames, suspend/restore, and shutdown, and so inline printing is suppressed while the alternate screen is active.
- Hardened `Program` resize dispatch so passive backend/SIGWINCH resize notifications are deduplicated while explicit `Cmd.windowSize()` requests still flow through filters and interceptors.
- Hardened `Program` resize dispatch so repeated passive UV window-size reports are deduplicated before reaching the model.
- Added end-to-end `Program` coverage for passive resize bursts so distinct backend and UV window-size updates still flow while duplicate sizes collapse.
- Added end-to-end `Program` coverage for focus and bracketed-paste delivery across both the UV decoder path and the legacy key parser path.
- Added end-to-end `Program` coverage for live mouse press, wheel, and `View.onMouse` command delivery across both parser paths.
- Added end-to-end `Program` coverage for UV mouse motion delivery plus parser-driven standard and in-band resize reports.
- Fixed first-frame rendering on injected custom terminals by skipping automatic UV startup probes unless the terminal explicitly opts in.
- Fixed delayed `init()` commands such as `Cmd.tick(...)` so they no longer block the first render.
- Fixed exec/suspend restore so `Program` emits the current terminal size when dimensions changed while the terminal was released, even if no resize signal or backend resize event arrived during that window.
- Fixed terminal restore helpers so an immediate shutdown during resume no longer dispatches stale resize updates or repaints after shutdown has already started.
- Fixed exec/suspend restore so a view-scoped window title is reapplied directly instead of briefly falling back to `startupTitle` first.
- Fixed forced startup probes so they skip `supportsAnsi: false` and `isTerminal: false` backends instead of writing DA/color/cursor queries directly through the terminal object.
- Added UV-to-TUI adapter parity coverage for focus, paste, mouse, and resize report translation.
- Added end-to-end `Program` and UV-to-TUI adapter coverage for mode-status replies and light/dark color-scheme reports.
- Added end-to-end `Program` and UV-to-TUI adapter coverage for ModifyOtherKeys and primary/secondary/tertiary device-attribute reports.
- Added end-to-end `Program` and UV-to-TUI adapter coverage for cursor-position reports.
- Added end-to-end `Program` coverage for terminal-version and XTGETTCAP capability reports.
- Added end-to-end `Program` coverage for kitty keyboard enhancement reports.
- Added end-to-end `Program` coverage for secondary device-attribute reports.
- Added end-to-end `Program` coverage for tertiary device-attribute reports.
- Added end-to-end `Program` coverage for clipboard read replies.
- Added direct `Program` coverage for startup `ColorProfileMsg` delivery.
- Added pre-render `Program` startup coverage for UV DA2 and kitty keyboard capability replies.
- Added direct `Program` coverage for init-triggered suspend and exec lifecycles across both fullscreen renderer backends.
- Added direct `Program` coverage for view-scoped alt-screen restoration across exec and suspend lifecycles.
- Added direct `Program` suspend lifecycle coverage for identical view-scoped metadata reapplication, including colors, cursor styling, progress bars, and input modes.
- Added direct `Program` suspend lifecycle coverage for explicit show/hide cursor overrides so release/restore keeps command-driven cursor visibility stable.
- Suppressed xterm pixel-size and cell-size report queries on non-terminal hosts alongside the existing terminal-report guards.
- Suppressed xterm mode-status report queries on non-terminal hosts alongside the existing terminal-report guards.
- Suppressed cursor-position report queries on non-terminal hosts alongside the existing terminal-report guards.
- Suppressed kitty keyboard enhancement report queries on non-terminal hosts alongside the existing terminal-report guards.
- Suppressed terminal color-scheme report queries on non-terminal hosts alongside the existing terminal-report guards.
- Suppressed DA2 capability queries on non-terminal hosts alongside the existing terminal-report guards.
- Suppressed DA3 capability queries on non-terminal hosts alongside the existing terminal-report guards.
- Suppressed XTVERSION and XTGETTCAP report queries on non-terminal hosts alongside the existing terminal-report guards.
- Suppressed batched OSC color, palette, and clipboard report queries on non-terminal hosts instead of only handling clipboard reads as a trailing special case.
- Suppressed the same terminal report queries on `supportsAnsi: false` hosts so socket/embedded clients that disable ANSI output do not receive DA, OSC color, clipboard, or window-report probes.
- Made `SocketTerminalHostServer.close(force: true)` wait for in-flight session cleanup after tearing down active client sockets, matching the browser host lifecycle contract.
- Fixed `SuspendMsg` terminal release so fullscreen suspend/restore no longer double-exits alt screen, and added direct suspend lifecycle coverage for metadata, fullscreen state, and startup-title restore.
- Fixed `SuspendMsg` restore so immediate resume commands such as `Cmd.quit()` are drained before the forced repaint, avoiding stale post-resume frames when the model exits during resume handling.
- Fixed `ExecProcess` restore so immediate completion messages such as `QuitMsg` are drained before the forced repaint, avoiding stale post-exec frames when the model exits during completion handling.
- Fixed restore scheduling so `ExecProcess`/`SuspendMsg` do not force a second post-restore repaint when immediate queued messages already rendered the first restored frame.
- Fixed restore-time backend shutdown races so immediate embedded host shutdown requests can cancel suspend repaints before a stale frame is drawn.

## 0.2.0+1

- documentation + assets

## 0.2.0

### Added

- New charting module (`package:artisanal/charting.dart`) with sparkline, histogram, heatmap, line, pie/donut, and ribbon renderers.
- Console tag parser support for style-tagged output (for example `<red>...</red>`).
- Structured TUI tracing and replay hooks for improved debugging and deterministic replay workflows.

### Changed

- Migrated widget-system implementation to `artisanal_widgets`; `package:artisanal/widgets.dart` now re-exports the widgets package.
- Split and aligned low-level UV rendering APIs with the standalone `ultraviolet` package.
- Reworked terminal image protocol handling for iTerm2, Kitty, and Sixel paths.

### Breaking

- Widget APIs are now sourced from the separate `artisanal_widgets` package; consumers should include `artisanal_widgets` in dependency resolution for hosted usage.

### Fixed

- Eliminated scroll flicker with synchronized terminal output.
- Corrected Unicode/emoji width handling and grapheme-safe truncation behavior (including variation-selector edge cases).
- Fixed style/renderer edge cases including hex color parsing and related rendering correctness issues.
- Improved input/trace runtime stability in TUI flows (including replay/capture and stream handling paths).

## 0.1.2

- **Fixed**: CI deadlocks when reading `stdin` multiple times by introducing `SharedInputStream`.
- **Fixed**: Resolved UV renderer regressions and TUI input normalization issues.
- **Improved**: Guarded `startupProbes` against `disableRenderer` configuration.

## 0.1.1

- **Updated**: Synced release with ORMed dev+7.

## 0.1.0

- **Release**: Promote Artisanal to a stable 0.1.0 release.
- **Changed**: Console labeled logs no longer append an extra blank line.

## 0.1.0-dev+5

- export args classes

## 0.1.0-dev+4

- **Improved**: Aligned with core ormed releases for advanced ORM features.
- **Updated**: Dependencies bumped to latest stable versions.

## 0.1.0-dev+3

- Synchronized release.

## 0.1.0-dev+2

- Synchronized release with ormed_cli rebranding.

## 0.1.0-dev+1

- Internal version bump to align with ORMed release.

## 0.1.0-dev

- Initial release.
