# Browser-hosted TEA demo (no server, no PTY)

`counter.dart` runs entirely in the browser: a TEA `Model` hosted by the scoped
`startBrowserProgram` host (`package:artisanal/web.dart`), rendered by
`CanvasTerminalRenderer` (`package:ultraviolet/web.dart`) into an HTML canvas
inside the `#demo` container. The page sizes the canvas from that container
via `ResizeObserver` (not the window), and keys are captured only while the
canvas is focused (click to focus). `?legacy=1` starts the compatibility
`runBrowserProgram` wrapper instead. The static build needs only a file server
for HTML/MJS/WASM; there is no Dart server process and no PTY.

## Build

From this directory:

```sh
./tool/build.sh
```

This runs `dart compile wasm counter.dart -o build/web/counter.wasm` and copies
`web/index.html` into `build/web/`. Compile output also includes
`counter.mjs` (the JS loader/glue) and `counter.support.js`.

It also builds the Worker demo: `counter_worker_host.dart` (main-thread bridge
entrypoint) and `counter_worker.dart` (Worker-side program entrypoint) into
`build/web/counter_worker_host.wasm` / `counter_worker.wasm`, plus the module
Worker bootstrap `web/counter_worker_boot.js` and `web/worker.html`.

For a smaller production artifact add `-O4 --no-source-maps` (for example
`./tool/build.sh -O4 --no-source-maps`).

## Run

Serve `build/web/` as static files with an `application/wasm` MIME type for
`.wasm` and `text/javascript` for `.mjs`. The bundled dependency-free server
handles both:

```sh
node tool/serve.mjs build/web 8080
# main-thread demo: http://127.0.0.1:8080/
# Worker demo:      http://127.0.0.1:8080/worker.html
```

## Worker demo

`counter_worker.dart` calls `runBrowserProgramInWorker(const CounterModel())`
inside a dedicated module Worker (`web/counter_worker_boot.js`). The Worker
loads the same `Program`, `WebTerminalBackend`, and `WebUltravioletRenderer`
stack and paints into an `OffscreenCanvas` transferred from the page; it never
touches `document` or `window`.

`counter_worker_host.dart` is the main-thread entrypoint. It calls
`startBrowserWorkerProgram('./counter_worker_boot.js', options:
BrowserRunOptions(containerId: 'demo'))`, which returns the same
`BrowserProgramHandle` surface as `startBrowserProgram`, including the
`artisanal-ready` event/attribute and focus-scoped input. The main-thread bridge
forwards encoded key/paste/mouse bytes and container resize messages over
`postMessage`; `stop()` terminates the Worker immediately and removes the
canvas, so `start()` can mount a fresh Worker/canvas in the same container.
Both the main-thread host and the Worker bridge use the internal
`browser_host_binding.dart` for element resolution, sizing, focus-gated input,
mouse/paste encoding, resize observation, and teardown. `worker.html?mouse=1`
sets `BrowserRunOptions(mouse: true)` for the headless mouse-mode check.

Keys: `↑`/`k`/`+` increment, `↓`/`j`/`-` decrement, `r` reset, `q` quit.
Click the canvas to focus it before sending keys; the canvas shows its current
cell size and follows the container when it is resized.

## Verify headlessly

With Chrome/Chromium installed:

```sh
node tool/verify_headless.mjs
```

It starts a static server, launches headless Chrome over the DevTools protocol,
and checks the first-frame ready signal, container-based sizing, focus-scoped
keyboard input (unfocused page keys are not prevented; click-to-focus and
`focus()`/`blur()` gate capture), wheel/paste handling, container resize,
`stop()`/`start()` lifecycle and restart freshness, `q` teardown, the legacy
`runBrowserProgram` wrapper, and absence of console errors. Set `CHROME_BIN`
if Chrome is not in a standard location.

The Worker demo has its own check (because the canvas context lives in the
Worker, repaint assertions compare deterministic screenshots instead of
`getImageData`):

```sh
node tool/verify_worker_headless.mjs
```

It verifies the Worker first-frame ready signal/attribute, container sizing,
unfocused key passthrough, click-to-focus, focused input round-trips, paste/wheel
rules, ResizeObserver-driven resize into the Worker, `stop()` terminating the
Worker and detaching listeners, `start()` restarting with fresh state, `q` exit
handling, `mouse: true` click/drag/wheel forwarding and focus-gated wheel
capture (`worker.html?mouse=1`), devicePixelRatio=2 emulation sizing/repaint,
and absence of console errors/exceptions. Real keyboard paste (`Ctrl/Cmd+V`
passed through to a DOM `paste` event on the focused canvas) was verified
separately in headless Chrome with CDP `paste` commands; see
`browser_demos_spike.md` §5.

## Notes

- The `dart2wasm` path relies on browser conditional imports using
  `dart.library.js_interop` in `artisanal`/`ultraviolet` (and
  `artisanal_widgets`' `runWidgetApp`), fixed during this spike; see
  `browser_demos_spike.md` at the repo root.
- The scoped host defaults to `frameTick: false`, so `CounterModel` needs no
  `FrameTickModel` opt-out to avoid an idle 60 Hz tick/render loop.
- The host dispatches a bubbling `artisanal-ready` DOM event (and sets
  `data-artisanal-ready="true"` on the canvas) after the first painted frame;
  the page removes its loading overlay from that event instead of rAF heuristics.
- The Worker demo requires a module Worker and a static server that serves
  `.mjs` as JavaScript and `.wasm` as `application/wasm`. `tool/serve.mjs` does
  both. The Worker-side module is `counter_worker.mjs` + `counter_worker.wasm`;
  `counter_worker_host.mjs` + `counter_worker_host.wasm` is the main-thread
  bridge (same wasm host API as the main-thread demo).
- This is a prototype for the docs live-example work; the full gap analysis,
  Worker investigation, deferred-loading experiment, and recommended
  architecture are in [`browser_demos_spike.md`](../../../../browser_demos_spike.md).
