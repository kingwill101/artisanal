# Browser-hosted TEA demo (no server, no PTY)

`counter.dart` runs entirely in the browser: a TEA `Model` hosted by
`runBrowserProgram` (`package:artisanal/web.dart`), rendered by
`CanvasTerminalRenderer` (`package:ultraviolet/web.dart`) into an HTML canvas.
The static build needs only a file server for HTML/MJS/WASM; there is no Dart
server process and no PTY.

## Build

From this directory:

```sh
./tool/build.sh
```

This runs `dart compile wasm counter.dart -o build/web/counter.wasm` and copies
`web/index.html` into `build/web/`. Compile output also includes
`counter.mjs` (the JS loader/glue) and `counter.support.js`.

For a smaller production artifact add `-O4 --no-source-maps` (for example
`./tool/build.sh -O4 --no-source-maps`).

## Run

Serve `build/web/` as static files with an `application/wasm` MIME type for
`.wasm` and `text/javascript` for `.mjs`. The bundled dependency-free server
handles both:

```sh
node tool/serve.mjs build/web 8080
# open http://127.0.0.1:8080/
```

Keys: `↑`/`k`/`+` increment, `↓`/`j`/`-` decrement, `r` reset, `q` quit.
The canvas tracks the browser viewport and shows its current cell size.

## Verify headlessly

With Chrome/Chromium installed:

```sh
node tool/verify_headless.mjs
```

It starts a static server, launches headless Chrome over the DevTools protocol,
and checks first paint, keyboard input round-trips, resize, `q` teardown, and
absence of console errors. Set `CHROME_BIN` if Chrome is not in a standard
location.

## Notes

- The `dart2wasm` path relies on browser conditional imports using
  `dart.library.js_interop` in `artisanal`/`ultraviolet` (and
  `artisanal_widgets`' `runWidgetApp`), fixed during this spike; see
  `browser_demos_spike.md` at the repo root.
- `CounterModel` implements `FrameTickModel` with `wantsFrameTicks == false`
  so an idle demo does not run the default 60 Hz tick/render loop.
- This is a prototype for the docs live-example work; the full gap analysis,
  Worker investigation, deferred-loading experiment, and recommended
  architecture are in [`browser_demos_spike.md`](../../../../browser_demos_spike.md).
