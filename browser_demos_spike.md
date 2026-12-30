# Browser Demos Spike: static, serverless TEA demos

**Status:** spike complete (2026-12); scoped main-thread host and Worker host
implemented in follow-ups (see §5). Interactive prototype lives in
[`pkgs/artisanal/example/web_demos/`](pkgs/artisanal/example/web_demos/).

**Environment used for all measurements:** Dart SDK `3.14.0-164.0.dev` on
macOS arm64 (Apple Silicon), Node `v26.15.1`, headless Google Chrome
`159.0.8154.113`. Firefox/Safari were not exercised.

## TL;DR

- A real Artisanal TEA `Model` runs entirely client-side from static files
  (`dart compile wasm` + `runBrowserProgram` + `CanvasTerminalRenderer`), with
  no PTY, no Dart server, and no streaming backend.
- The existing `pkgs/ultraviolet/example/web_canvas` example also compiles and
  runs as-is with `dart2wasm` (`pkgs/ultraviolet/web/index.html` already hosts
  it).
- **The main blocker was not rendering — it was Dart conditional imports.** All
  browser/stub selections in `artisanal` and `ultraviolet` gated on
  `dart.library.html`, which is `false` under `dart2wasm` (`true` only under
  `dart2js`). Wasm builds therefore compiled the `dart:io` implementations and
  failed at startup (`Unsupported operation: StdIOUtils._getStdioInputStream`).
  Fixed as a minimal, mechanical unblocker across 15 files (25 lines), switching
  those conditions to `dart.library.js_interop` (including the
  `artisanal_widgets` browser `runWidgetApp` export).
- **Main-thread vs Worker verdict:** `runBrowserProgram` is main-thread only
  today (it fails in a Worker when it touches `document`), but the underlying
  pieces are Worker-capable: dart2wasm + `package:web` load in a module Worker,
  `OffscreenCanvas` 2D works (including `measureText`), and the existing
  `CanvasTerminalRenderer` paints through an Offscreen 2D context once cast
  (`CanvasTerminalRenderer`'s parameter type is the only blocker; extension
  types are erased). `WebTerminalBackend` is DOM-free. A Worker host needs a new
  thin host/DOM-bridge layer (input/resize postMessage + transferred canvas),
  not a new renderer. For the first docs-site iteration we recommend a scoped
  main-thread host + deferred demo loading; add the Worker host as phase 2.
- **Code splitting that works today:** `dart compile wasm --enable-deferred-loading`
  with one shared dispatcher entry + deferred per-demo libraries. Measured base
  module `385,002 B` raw / `130,863 B` gzip plus per-demo chunks of `438 B` and
  `618 B` for two toy demos (vs. `340,534 B` per standalone demo entry).
  Lazy per-demo loading via `loadDeferredModules` verified in headless Chrome.

---

## 1. What ran

### 1.1 Existing `web_canvas` example (unmodified)

```sh
mkdir -p /tmp/web-canvas && cp pkgs/ultraviolet/web/index.html /tmp/web-canvas/
dart compile wasm pkgs/ultraviolet/example/web_canvas/main.dart \
  -o /tmp/web-canvas/web_canvas.wasm
# serve /tmp/web-canvas with application/wasm + text/javascript MIME
```

- Compiles with no changes. The committed host page
  `pkgs/ultraviolet/web/index.html` already expects `./web_canvas.mjs` and
  `./web_canvas.wasm` in the same directory; we verified it by serving a copy
  of that page alongside the compiled files.
- Outputs: `web_canvas.wasm` **62,909 B** raw (**24,466 B** gzip),
  `web_canvas.mjs` 7,929 B, `web_canvas.support.js` 386 B (plus an 87,418 B map
  with default `--source-maps`).
- Headless Chrome check: canvas `800x480`, **37,175** non-black pixels, no
  exceptions. This is the bare `ultraviolet` renderer path.

### 1.2 TEA counter demo (`pkgs/artisanal/example/web_demos/`)

Prototype entrypoint `counter.dart` (public `package:artisanal/tui.dart` +
`package:artisanal/web.dart` only): counter state, raw keys, ANSI colors,
resize display, `q` quit, and `FrameTickModel(wantsFrameTicks: false)` to avoid
an idle 60 Hz loop.

Build and verify commands (run from `pkgs/artisanal/example/web_demos/`):

```sh
./tool/build.sh                                  # dart compile wasm counter.dart -o build/web/counter.wasm
node tool/serve.mjs build/web 8080              # static server: .wasm -> application/wasm, .mjs -> text/javascript
node tool/verify_headless.mjs                    # headless Chrome CDP checks
```

Artifacts (default `dart compile wasm`, i.e. `-O1` + source maps):

| File | Raw | Gzip |
|---|---:|---:|
| `counter.wasm` | 340,534 B | 115,573 B |
| `counter.mjs` | 11,255 B | 3,323 B |
| `counter.support.js` | 386 B | — |
| `counter.wasm.map` | 452,735 B | (omit with `--no-source-maps`) |
| `index.html` | 2,044 B | 1,080 B |

Compile comparison for the same entrypoint:

| Target | Command flags | Raw | Gzip | Notes |
|---|---|---:|---:|---|
| dart2wasm | default (`-O1`, maps on) | 340,534 B | 115,573 B | used by demo; full stack runs |
| dart2wasm | `-O4 --no-source-maps` | 298,384 B | 102,188 B | ~12% smaller; build ~5.2 s |
| dart2js | `-O2` | 500,838 B | 133,673 B | works, no conditional-import blocker |
| dart2js | `-O4` | 474,223 B | 126,577 B | works, larger than wasm |

Startup behaviour (localhost, headless Chrome, single runs, warm cache; timings
are from `performance.now()` in the page and are noisy at this scale):

- wasm: first non-black canvas paint **~23–56 ms** after script start; module
  `import` ~4–5 ms, `compileStreaming` + `instantiate` ~4–12 ms total.
- dart2js: first paint **~34–75 ms**; script load is a single ~500 KB file
  (`<script src>`), no `application/wasm` MIME requirement.
- First-frame gap: `runBrowserProgram` appends the canvas before its first
  render, leaving a blank canvas for roughly one to two frames (measured
  ~8–25 ms on the pre-`FrameTickModel` variant with a `MutationObserver`). The
  prototype hides this behind a loading overlay removed after two rAFs. There
  is no core this-frame-painted callback yet.

Headless verification (`tool/verify_headless.mjs`) passes:

1. first frame painted and loading overlay removed;
2. `ArrowUp`, `k`, `ArrowDown`, `j` produce expected state-dependent repaint
   hashes (round-trips back to the previous frame hash);
3. viewport resize to `500x420` resizes the canvas and updates the view
   (verified visually and in the harness); input still works after resize;
4. `q` quits (`Cmd.quit()`) and detaches DOM listeners (later keys do not
   repaint);
5. no console errors or uncaught exceptions.

Visually inspected headless screenshots confirmed the rendered text, ANSI
colors, count changes (`Count: 3` after three keys), `view: 100x36` at
`900x613`, and `view: 55x24` after the `500x420` resize.

**Not verified:** Firefox/Safari (WasmGC + js-string builtin support varies by
version; Firefox 162 was installed but not automated), a real non-headless
display, touch input, IME, clipboard, or screen readers.

### 1.3 The wasm blocker and minimal fix

With the original tree, `dart compile wasm` succeeded but the counter threw:

```
Unsupported operation: StdIOUtils._getStdioInputStream
```

Root cause, confirmed with a probe compiled both ways:

| Compiler | `dart.library.io` | `dart.library.js_interop` | `dart.library.html` |
|---|---|---|---|
| `dart compile js` | false | true | **true** |
| `dart compile wasm` | false | true | **false** |

The codebase gated every browser variant on `dart.library.html`, so under wasm
it selected `platform_io.dart`, `cmd_impl.dart`, `hot_reload_mixin_impl.dart`,
`backend_io_impl.dart`, etc. → `dart:io` calls that are unsupported on wasm.

Fix (applied): replace `if (dart.library.html)` with
`if (dart.library.js_interop)` in:

- `pkgs/artisanal/lib/artisanal.dart` (4)
- `pkgs/artisanal/lib/src/platform/platform.dart`
- `pkgs/artisanal/lib/src/renderer/renderer.dart` (2)
- `pkgs/artisanal/lib/src/runner/runner.dart`
- `pkgs/artisanal/lib/src/style/writer.dart`
- `pkgs/artisanal/lib/src/terminal/terminal.dart` (7)
- `pkgs/artisanal/lib/src/tui/bubbles/components/link.dart`
- `pkgs/artisanal/lib/src/tui/bubbles/filepicker.dart`
- `pkgs/artisanal/lib/src/tui/cmd.dart`
- `pkgs/artisanal/lib/src/tui/evidence.dart`
- `pkgs/artisanal/lib/src/tui/hot_reload_mixin.dart`
- `pkgs/artisanal/lib/src/tui/replay_protocol.dart`
- `pkgs/artisanal/lib/src/tui/trace.dart`
- `pkgs/ultraviolet/lib/src/uv/stdin_stream.dart`
- `pkgs/artisanal_widgets/lib/src/widgets/app/run_app.dart`

No public API changes. `dart2js` and VM selections are unchanged (VM has
`js_interop == false`; dart2js has both true). After the fix the wasm and
dart2js counter produced identical pixel hashes in headless Chrome.

### 1.4 Widget examples in wasm (one more conditional)

`artisanal_widgets/lib/src/widgets/app/run_app.dart` also used
`if (dart.library.html)`. Under wasm that fell through to `run_app_stub.dart`
(`UnsupportedError`), so browser-wrapped widget demos could not run. Switched to
`dart.library.js_interop` (15th file above). A temporary wrapper around the
existing buttons showcase (`runWidgetApp(WidgetApp(ButtonShowcase()))`)
compiled with `dart compile wasm` to **521,934 B** raw / **182,278 B** gzip and
rendered correctly in headless Chrome (screenshot inspected; 550,800 non-black
pixels). Note that the existing example's own `main()` calls `runProgram`
directly, which cannot be used in a browser; docs builds need generated
wrapper entries (or examples split into widget + host entrypoints).

---

## 2. Gap analysis vs a docs-site `<LiveExample>` system

### 2.1 Lifecycle: start / stop / restart / switch / multiple per page

What exists today in `BrowserRunOptions` / `runBrowserProgram`:

- `runBrowserProgram` returns `Future<void>` on the Dart side (it resolves when
  the program quits), but dart2wasm's JS glue `invokeMain()` returns
  `undefined` — the JS host cannot observe completion. There is no handle,
  `stop()`, `dispose()`, or `onQuit` callback.
- The only stop paths are the model issuing `Cmd.quit()` (e.g. `q`) or a
  `beforeunload` event (calls `backend.requestShutdown()`). Host page cannot
  stop a demo off-screen, pause rendering, or switch demos without removing the
  wasm instance/iframe.
- Listeners do detach on normal quit: verified `q` stops repaints and a
  subsequent `ArrowUp` is ignored.
- **Restart gotchas (verified):** calling `invokeMain()` again on the same
  `InstantiatedApp` works and starts a fresh counter, but `runBrowserProgram`
  appends a second canvas (our entrypoint has no `canvasId`/container target)
  and Dart top-level statics in the wasm instance persist across calls. A fresh
  `await compiledApp.instantiate()` also works (compiled module is reusable,
  each instance has its own memory) and adds a new canvas. Neither gives the
  host a completion signal or a way to remove old canvases/listeners fail-safe.
- **Multiple demos per page (verified):** two instances in one page both create
  full-window `900x613` canvases stacked in the document (`scrollHeight: 1226`),
  both receive every keydown; `ArrowUp` changed both canvases identically, `r`
  reset both, `q` quit both. There is no focus/input routing and no layout
  containment. `BrowserRunOptions.canvasId` exists, but sizing still uses
  `window.innerWidth/innerHeight` and listeners are document/window-wide.
- **Idle CPU:** `ProgramOptions.frameTick` defaults to `true` at 60 Hz and
  `runBrowserProgram` exposes no way to change it. A model that does not opt
  out receives `FrameTickMsg` ~60×/s and the runtime schedules and renders
  `view()` each tick; the canvas renderer repaints the whole cell grid on each
  flush.
  The probe model counted ~60 input-independent updates/s before filtering
  `FrameTickMsg`. The prototype counter works around this with
  `FrameTickModel.wantsFrameTicks == false`; docs demos should not all need
  that boilerplate.

### 2.2 Focus, key capture, and page scrolling

Verified in headless Chrome with a probe model and an event observer:

- `runBrowserProgram` registers `keydown` on `document` and calls
  `event.preventDefault()` for **every** key unrelated to focus. Observed
  `defaultPrevented == true` for `a`, `Tab`, etc. Arrow keys/PageUp/PageDown
  cannot scroll the page; `Tab` cannot move focus out of a demo; browser
  shortcuts are blocked.
- The canvas has a `wheel` listener that always `preventDefault()`s and emits a
  mouse-wheel `MouseMsg` even when the model never enabled mouse mode (`ProgramOptions.mouse`
  default false). Observed `defaultPrevented == true` for wheel over the canvas.
  This traps page scroll whenever the cursor is over a demo.
- No focusable container, no focus ring/activation overlay, no "click to
  interact" state, no Escape-to-release, and no focus/blur handling. A docs
  `<LiveExample>` needs all of these.

### 2.3 Input fidelity (verified by probe model screenshots)

| Input | Delivered to model | Gap |
|---|---|---|
| `a` | `Key(a)` | works |
| `ArrowUp` | `Key(Up)` | works |
| `Ctrl+C` (real CDP event with ctrlKey) | `Key(c)` — no `ctrl` | modifiers ignored for printable keys; no 0x03 control byte |
| `Meta+V` (Cmd+V) | `Key(v)` — no `meta` | inserts literal `v`; never pastes |
| `Shift+ArrowUp` | `Key(Up)` — no `shift` | special keys hardcode unmodified CSI sequences |
| Synthetic `ClipboardEvent('paste')` | no message (`pastes: 0`) | no paste listener / bracketed-paste encoding; `PasteMsg` unreachable |
| Wheel over canvas | `MouseMsg(wheelDown)` even without mouse mode | scroll trap; mouse mode not consulted |
| Resize `500x420` | `view: 55x24`, canvas backing `500x420` | works, but `ResizeObserver`/container sizing missing |

Additional source-level gaps in `run_program_web.dart`:

- Printable keys are gated on `ke.key.length == 1` and encoded via `codeUnits`;
  astral characters (emoji) have length 2 and are silently dropped; no
  `KeyboardEvent.isComposing`/composition handling, dead keys, or AltGr.
- Modifiers are not read at all (`ctrlKey`, `altKey`, `metaKey`, `shiftKey`,
  `getModifierState`) except left/right/middle mouse buttons.
- `event.repeat`/release not encoded; no key-up; `keydown` only.
- Only a fixed special-key set is mapped (`Enter`, `Backspace`, `Escape`, `Tab`,
  arrows, `Delete`, `Home/End/PageUp/PageDown`); F-keys / Insert are missing.
- `preventDefault` happens before checking whether the key is consumed, so
  the host has no per-key pass-through policy.

### 2.4 Worker isolation

Empirical results from headless Chrome:

1. **Dart2wasm + `package:web` in a module Worker works.** A Worker program
   compiled with `dart compile wasm` posted messages from `main()`, created
   `web.OffscreenCanvas(64, 64)`, got an `OffscreenCanvasRenderingContext2D`,
   drew a red background + white glyph, measured text and read pixels back:
   `measureText(M).width=8.43 red=4039 white=13`.
2. **`CanvasTerminalRenderer` works on an Offscreen context at runtime.**
   Passing the context directly is a compile error:
   `The argument type 'OffscreenCanvasRenderingContext2D' can't be assigned to
   the parameter type 'CanvasRenderingContext2D'`. Casting the Offscreen
   context to `web.CanvasRenderingContext2D` compiles (extension types are
   erased) and rendering in a Worker produced `white=69` pixels for a test
   buffer. So the renderer logic needs no rewrite; its parameter type should
   be widened (or accept an adapter) in `ultraviolet`.
3. **Existing `runBrowserProgram` cannot run in a Worker.** Loading/compiling/
   instantiating the counter wasm inside a Worker succeeds, `invokeMain()` runs,
   then fails with `Null check operator used on a null value` when
   `runBrowserProgram` touches `web.document` (no `window`/`document` in a
   Worker). `WebTerminalBackend` itself is DOM-free and uses Dart streams;
   `WebUltravioletRenderer` only bridges the screen buffer to the canvas
   renderer; TEA `Program` uses ordinary timers/microtasks.
4. **Worker host requirements:** main thread keeps `<canvas>` DOM element and
   does `canvas.transferControlToOffscreen()` → worker; worker runs
   `Program` + `WebTerminalBackend` + `WebUltravioletRenderer` +
   `CanvasTerminalRenderer` on the transferred OffscreenCanvas; main thread
   listens for key/pointer/resize on the focused canvas and posts encoded
   input bytes + dimensions; worker never touches `document`/`window`. This is
   a moderate new host layer in `artisanal`, not a renderer rewrite.
5. **Fonts in Worker:** system monospace measured fine. Web fonts would need
   `FontFace` loaded in the worker (worker global has `fonts` in Chrome); not
   tested here. Canvas `measureText` matches system font metrics in Chrome.

### 2.5 Code splitting and bundle size

- **Separate wasm entry per demo:** works but each entry embeds its own Dart
  runtime + `artisanal` stack. Toy counter: 340,534 B raw / 115,573 B gzip
  (bare UV example: 62,909 B / 24,466 B; wrapped buttons widget demo:
  521,934 B / 182,278 B; minimal Dart hello wasm: 1,876 B).
  N demo entries multiply ~100 KB gzip each even if they share code. A docs
  page with many demos must not eagerly load separate entries.
- **Deferred-loading dispatcher (verified working):** compile one entry with
  `dart compile wasm --enable-deferred-loading`. Experiment: `main.dart`
  statically imports the artisanal runtime and `package:web`; two demo
  libraries (`counter_lib.dart`, `probe_lib.dart`) import it via
  `deferred as`; main reads `window.location.search`, awaits `loadLibrary()`,
  then calls `runBrowserProgram`.

  | File | Raw | Gzip |
  |---|---:|---:|
  | `dispatch.wasm` (runtime + dispatcher) | 385,002 B | 130,863 B |
  | `dispatch_module1.wasm` (probe demo) | 438 B | 359 B |
  | `dispatch_module2.wasm` (counter demo) | 618 B | 456 B |
  | `dispatch_module3.wasm` | 116 B | 151 B |

  Built with `dart compile wasm --enable-deferred-loading main.dart -o
  out/dispatch.wasm` (default `-O1`, maps on). The host calls
  `instantiate({}, {loadDeferredModules: async (names, loadModule) => {
  for (const name of names) await loadModule(name, await fetch('./' + name)); }})`;
  it loaded only `dispatch_module2.wasm` for `?demo=counter` and only
  `dispatch_module1.wasm` for `?probe`; both ran and responded to keys in
  headless Chrome. Base is ~45 KB raw (~15 KB gzip) larger than a single
  standalone entry (deferred codegen overhead) but amortizes across all demos.
  The callback receives wasm filenames; configure `loadDeferredId` only if
  using load IDs.
- **Recommendation:** build a single dispatcher wasm entry (or one per docs
  section) with the artisanal runtime in the base module and one deferred
  library per demo. Lazy-load a demo's chunk on first visibility/interaction.
  Keep `dart2js` as a build fallback only if a target browser lacks WasmGC;
  wasm path should be primary now that conditional imports are fixed.
- `--source-maps` maps are large (~450 KB per module); omit them in docs
  production builds (`--no-source-maps`) and use `-O4` (measured ~12% smaller).

---

## 3. Recommended architecture for docs-site live demos

### 3.1 Recommended shape

1. **Demo registry:** extend `website/scripts/examples.json` (or add
   `website/scripts/live_demos.json`) with entries mapping a slug to the real
   example Dart file + model entrypoint and display metadata. Keep demo source
   in package `example/` folders like the current GIF sync does, so docs never
   drift from code that runs.
2. **Generated dispatcher:** `website/scripts/build-live-demos.mjs` (run from
   `prestart`/`prebuild` like `sync:examples`) generates a dispatcher Dart file
   with `deferred` imports for each registered demo and runs
   `dart compile wasm --enable-deferred-loading -O4 --no-source-maps` into
   `website/static/live-demos/`. Artifacts: base `demos.wasm` + `demos.mjs` +
   generated `demos_moduleN.wasm` chunks. Hosting must send
   `application/wasm` for `.wasm` and `text/javascript` for `.mjs`.
3. **Host component:** add `website/src/components/LiveExample.tsx` to the
   Docusaurus site. It renders a card with a loading placeholder (hides blank
   canvas until first-frame ready) and a focus affordance ("Click to
   interact" / focus ring). It loads `demos.mjs` once lazily, instantiates the
   base module with `loadDeferredModules`, and never starts a demo until the
   card is visible (IntersectionObserver). Off-screen demos are stopped/paused;
   re-entering restarts them. Multiple cards on a page each get their own
   mount/worker and never share global listeners.
4. **Runtime hosting:**
   - **Phase 1 (recommended first):** main-thread host refactor in
     `artisanal/web.dart` (scoped container/canvas, focus-gated input, lifecycle
     handle, first-frame event, configurable frame tick). Single dispatcher
     wasm runs in the page; each demo mounts into its own container. Works with
     today's `CanvasTerminalRenderer`.
   - **Phase 2 (isolation/robustness):** Worker-per-mounted-demo host. Each
     `<LiveExample>` transfers its canvas via `transferControlToOffscreen()` to
     a module Worker that runs the same dispatcher wasm (base + lazy chunk) and
     the TEA runtime, touches only OffscreenCanvas + postMessage, and can be
     terminated instantly off-screen or on error. Main thread only owns focus,
     keyboard/paste/resize, and a tiny input encoder. This gives true isolation
     (a runaway demo cannot block the docs page; clean terminate/restart; no
     shared statics), at the cost of one wasm instance per active demo and a
     new worker host API. Deferred chunks keep per-worker network cost tiny; the
     base wasm is shared in the HTTP cache. This is the target architecture.
   - Iframe per demo is a viable stopgap that gets document/window scoping and
     terminate-by-removal today with zero core changes, but it still suffers
     from global `preventDefault` (Tab/wheel traps), full-page sizing, and
     duplicates the base wasm per frame. Prefer the scoped host over iframes.

### 3.2 Required core changes (follow-up, not in this spike)

`ultraviolet`:

- Widen `CanvasTerminalRenderer`'s context parameter to accept both
  `CanvasRenderingContext2D` and `OffscreenCanvasRenderingContext2D` (or a small
  adapter/interface; both expose the same methods used). Verified runtime
  compatibility already works via cast; making it typed removes the cast and
  enables the Worker host. Small.

`artisanal/web.dart` / `src/web/`:

- **Host handle + lifecycle:** replace/augment `runBrowserProgram` with a
  `startBrowserProgram` returning a handle (`stop()/dispose()`, `ready` /
  first-frame future, `exited` future, `focus()`, `resize()`), or extend
  `BrowserRunOptions` with an `onReady`/`onExit` + stop handle while keeping the
  current future API compatible. Accept an explicit container/canvas element
  and size from its bounding box (`ResizeObserver`), not `window.inner*`.
- **Focus-scoped input:** attach key/pointer/wheel listeners to a focusable
  demo container/canvas (tabindex, click-to-focus, focus ring). Only
  `preventDefault()` keys the demo actually consumes while focused; never trap
  `Tab` by default; release on Escape/blur; only capture wheel when the demo
  opts into mouse/wheel mode. Add `autofocus` option.
- **Input fidelity:** encode modifiers for printable and special keys (Ctrl
  letters → 0x01–0x1A, Alt prefix, Shift arrows CSI 1;2A etc., Meta), support
  `paste` (bracketed paste bytes or direct `PasteMsg`), IME/composition events,
  `repeat`, `keyup` where requested, astral `key` code points, and the full
  special-key table. Reuse this encoder from the Worker host on the main thread.
- **Frame loop control:** expose `frameTick`/`fps` (or pass `ProgramOptions`)
  through `BrowserRunOptions`; default browser host to no frame tick unless the
  demo opts in. Provide a pause/suspend mechanism for off-screen demos.
- **Promised first frame:** emit a ready event/callback after the first painted
  frame so hosts can remove loading placeholders without rAF heuristics.
- **Worker host (phase 2):** e.g. `runBrowserProgramInWorker` or a `BrowserHost`
  abstraction that runs Program + backend + renderer in a Worker and a small
  main-thread DOM bridge (transferred OffscreenCanvas, input/resize messages,
  focus). Expose a stable JS entry (`artisanalDemos.start(id, canvas)`) so the
  docs component doesn't depend on dart2wasm's `invokeMain()` shape; optionally
  generate the deferred dispatcher as part of this API.
- **Unified demo bootstrap:** avoid one `main()` per demo with no options;
  a dispatcher entry or JS-facing class can accept options (canvas/container,
  demo id, autofocus) and return lifecycle handles. This also solves restart
  cleanly (new wasm instance or fresh Program) without leaking old canvases.

### 3.3 Effort estimate (rough, one engineer)

| Task | Effort |
|---|---|
| Core conditional imports (`dart.library.js_interop`) | **Done** (~0.5 h) |
| Demo registry + deferred dispatcher build script | 0.5–1 day |
| `CanvasTerminalRenderer` Offscreen context typing | 1–2 h |
| Scoped host + lifecycle handle + first-frame ready + frameTick option | 1–2 days |
| Input fidelity (modifiers, paste, IME, special keys) + focus rules | 1–2 days |
| `LiveExample` Docusaurus component + visibility lazy start/stop + focus UI | 1 day |
| Worker host + OffscreenCanvas transfer + message protocol | 2–4 days |
| Firefox/Safari testing + wasm fallback strategy | 0.5–1 day |

---

## 4. Files changed / verification

**Core unblocker (no public API change):** 15 files switching
`dart.library.html` → `dart.library.js_interop` (listed in §1.3), plus doc
notes in `AGENTS.md` / `pkgs/artisanal/AGENTS.md` and changelog bullets in
`pkgs/artisanal/CHANGELOG.md`, `pkgs/ultraviolet/CHANGELOG.md`, and
`pkgs/artisanal_widgets/CHANGELOG.md`.

**Prototype (new):** `pkgs/artisanal/example/web_demos/` — `counter.dart`,
`web/index.html`, `tool/build.sh`, `tool/serve.mjs`, `tool/verify_headless.mjs`,
`README.md`.

**Checks run:**

- `dart analyze pkgs/ultraviolet pkgs/artisanal pkgs/artisanal/example/web_demos`
  and `dart analyze pkgs/artisanal_widgets` — no issues.
- `dart test pkgs/ultraviolet -r compact` — 484 tests passed.
- `dart test pkgs/artisanal_widgets -r compact` — 3,464 tests passed.
- `dart test pkgs/artisanal -r compact` — 4,210 passed, 1 flaky failure in
  `test/io/desktop_notifications_test.dart` (`isolated native commands stalled
  command is killed and returns false within deadline`) under full parallel
  load; that test passes standalone (`dart test
  pkgs/artisanal/test/io/desktop_notifications_test.dart`). Unrelated to these
  changes.
- `node pkgs/artisanal/example/web_demos/tool/verify_headless.mjs` — passed all
  checks (after `tool/build.sh`).

## 5. Follow-up implementation: scoped host + Worker host

The recommended main-thread scoped host landed as B4 (`startBrowserProgram`,
`BrowserProgramHandle`, `BrowserRunOptions` with container sizing, focus-scoped
input, `frameTick: false` default, `artisanal-ready`, and `input_encoder.dart`),
and `CanvasTerminalRenderer` now accepts DOM and Offscreen 2D contexts via a
`JSObject` view (B5). The Worker phase is built on that API:

- **Worker side** — `pkgs/artisanal/lib/src/web/browser_worker.dart` exports
  `runBrowserProgramInWorker(Model)`: a DOM-free host that runs `Program` +
  `WebTerminalBackend` + `WebUltravioletRenderer` on a transferred
  `OffscreenCanvas`. It uses the B5 `CanvasTerminalRenderer(context)` directly
  and `WebUltravioletRenderer.onPainted` to emit a `ready` message after the
  first frame. It never touches `document`/`window`.
- **Main-thread bridge** — `pkgs/artisanal/lib/src/web/browser_worker_client.dart`
  exports `startBrowserWorkerProgram(workerScriptUrl, options:)`, returning the
  same `BrowserProgramHandle` surface as B4. The canvas is transferred with
  `transferControlToOffscreen()`; input bytes (base64 JSON), resize messages,
  and pointer metrics travel over `postMessage`. `stop()` terminates the Worker
  immediately and removes the canvas, so restart in the same container is
  clean. Before transferring, the Worker posts a `worker-ready` handshake; the
  bridge waits for it before sending init/canvas so messages cannot race module
  evaluation / top-level-await wasm loading.
- **Shared host binding** — `pkgs/artisanal/lib/src/web/browser_host_binding.dart`
  is the single internal owner of DOM element resolution, content-box
  measurement, canvas mounting, focus tracking/`data-artisanal-focused`, the
  focus-gated key/paste/mouse/wheel listeners and encoder calls,
  `ResizeObserver`, `beforeunload`, and teardown for both hosts. The main-thread
  host (`run_program_web.dart`) and Worker bridge (`browser_worker_client.dart`)
  keep only their transport/layout policy (backend/renderer vs `postMessage`
  protocol) and the public `BrowserProgramHandle`/`BrowserRunOptions` API is
  unchanged. This removes the previously duplicated sizing/focus/input wiring.
- **Protocol** — JSON strings (fast, debuggable): `worker-ready`,
  `init` config (`width`, `height`, `devicePixelRatio`, font, `fps`,
  `frameTick`, `mouse`, `bracketedPaste`), transferred canvas (separate message),
  `input` (`{type, bytes: base64}`), `resize`, `metrics` (cell size + grid for
  mouse conversion), `ready`, `exit`, `error`.
- **Example** — `pkgs/artisanal/example/web_demos/`: `counter_model.dart` shared
  by `counter.dart` (main-thread) and `counter_worker.dart` (Worker entry),
  `counter_worker_host.dart` (main-thread bridge + `window.counterDemo` bridge),
  `web/counter_worker_boot.js` (module Worker bootstrap), `web/worker.html`.
  `tool/build.sh` emits `counter_worker_host.wasm`, `counter_worker.wasm`, and
  the bootstrap; `tool/verify_worker_headless.mjs` verifies the Worker demo.

### 5.1 Measured artifacts (counter demo, Dart `3.14.0-164.0.dev`, macOS arm64)

| File | Default (-O1 + maps) raw | gzip | `-O4 --no-source-maps` raw | gzip |
|---|---:|---:|---:|---:|
| `counter_worker.wasm` (Worker) | 353,218 B | 121,708 B | 310,927 B | 108,161 B |
| `counter_worker_host.wasm` (main bridge) | 123,089 B | 38,906 B | 107,308 B | 33,886 B |
| `counter.wasm` (B4 main-thread host) | 387,651 B | 132,407 B | 342,005 B | 118,089 B |
| `counter_worker.mjs` / `counter_worker_host.mjs` | 10,058 / 12,640 B | 3,182 / 3,416 B (O4) | — | — |
| `counter_worker_boot.js` | 416 B | 291 B | — | — |

The shared binding adds ~1.6 KB gzip to the Worker bridge (O4: 33,886 B vs
32,130 B before the refactor). Avoid `Uri.base` in a minimal host entry: the
`?mouse=1` verification hook first used `Uri.base.queryParameters` and pulled
~35 KB raw / ~12 KB gzip of URI parsing into `counter_worker_host.wasm`; reading
`location.search` via the existing JS interop keeps it small.

Per-demo Worker isolation therefore costs one Worker module instance (~108 KB
gzip at O4) plus the main-thread bridge wasm (~34 KB gzip at O4) if the bridge
is compiled from Dart; a JS-side bridge in the docs host would remove the latter
and let one main-thread dispatch module host many Worker demos.

### 5.2 Verification

- `node pkgs/artisanal/example/web_demos/tool/verify_worker_headless.mjs`
  (headless Chrome 159) passes: Worker first frame ready signal/attribute and
  `ready` future, container-based canvas sizing, unfocused key passthrough,
  click-to-focus/`blur()`/`focus()` gating, focused key rounds (ArrowUp/k/
  ArrowDown/j) verified via deterministic screenshot hashes (the 2D context lives
  in the Worker, so main-thread `getImageData` is unavailable), wheel not
  captured by default, focused paste intercepted, `ResizeObserver` container
  resize propagated into the Worker viewport and repainted, `stop()` terminating
  the Worker + removing the canvas + resolving `exited`, `start()` restarting
  fresh, `q` exit handling, mouse mode (`worker.html?mouse=1`), DPR=2, and zero
  console errors/exceptions.
- **Worker mouse mode** (`?mouse=1` → `BrowserRunOptions(mouse: true)`): CDP
  real mouse click/drag plus a CDP wheel event each change the model view
  (screenshot hashes change); a focused synthetic wheel is `preventDefault`ed
  and forwarded, while a blurred wheel is left un-prevented. This exercises the
  Worker mouse path from DOM event through `postMessage` to `MouseMsg` and the
  repainted canvas.
- **DPR>1** (`Emulation.setDeviceMetricsOverride` width 900, height 700,
  `deviceScaleFactor: 2`, before navigation): `window.devicePixelRatio === 2`,
  the Worker sizes the canvas CSS box from the container (`718×418`, not the
  window), CDP screenshots are `1800×1400`, and focused ArrowUp/ArrowDown
  repaint round-trips stay deterministic. (The OffscreenCanvas backing size is
  inside the Worker and not directly readable from the main thread; this
  verifies the DPR-2 config enters the Worker and renders correctly.)
- **Real keyboard paste path** — verified after temporarily applying upstream
  commit `0bc5134d`'s Ctrl/Cmd+V pass-through in `input_encoder.dart` (this
  follow-up commit itself does not contain the encoder fix; it is based on
  `58f0999d`). Headless Chrome 159, both main-thread `/` and Worker
  `/worker.html`: `Page.bringToFront` + focus emulation, then
  `navigator.clipboard.writeText('clipboard-hello')` succeeded on the focused
  canvas. CDP `Input.dispatchKeyEvent` rawKeyDown `Ctrl+V` (modifiers 2) with
  `commands: ['paste']` (and `Meta+V`, modifiers 4), followed by keyUp:
  - the keydown reached the focused `CANVAS` with `defaultPrevented === false`
    (encoder returned null → binding did not `preventDefault`);
  - a DOM `paste` event fired with target `CANVAS` and `clipboardData` text
    `clipboard-hello`;
  - the binding's canvas `paste` listener saw `defaultPrevented === true`,
    proving it intercepted and forwarded the paste;
  - identical results on the main-thread host and the Worker bridge.
  Synthetic `ClipboardEvent('paste', ...)` with `DataTransfer` text remains
  intercepted as well. A CDP rawKeyDown without `commands: ['paste']` produces
  no `paste` event (CDP does not execute the browser paste command for a bare
  synthetic key); Chrome's real Ctrl/Cmd+V path is what `commands: ['paste']`
  models.
- `node pkgs/artisanal/example/web_demos/tool/verify_headless.mjs` (B4 main
  host checks including legacy wrapper) passes after the shared-binding
  refactor, the Worker demo build, and the counter's optional mouse-event
  display.
- `dart analyze` and the package test suites: see final report.

### 5.3 Limits / notes

- Headless Chrome only (Firefox/Safari unverified).
- Worker mouse mode is verified through the example's `?mouse=1` hook; the
  default remains `mouse: false` as in B4.
- DPR>1 is verified on initial load with CDP emulation. A DPR change without a
  container resize (e.g. browser zoom) keeps the previous backing scale until
  the next resize/restart, matching B4's existing `ResizeObserver`-driven
  behavior.
- Real keyboard paste was verified against upstream `0bc5134d`; the default
  committed verification scripts still use synthetic paste so they pass on the
  `58f0999d` base as well as after merge with the encoder pass-through.
- `stop()` is an immediate Worker terminate (no graceful final flush); final
  frame may be dropped, as expected for a terminated Worker.
- Browser-reserved shortcuts, IME composition commits, and non-editable-canvas
  clipboard edge cases remain known gaps. IME `compositionend` forwarding was
  not added (it would need document-level composition listeners rather than
  canvas-scoped wiring); `blurOnEscape` was dropped as API sprawl.

---
