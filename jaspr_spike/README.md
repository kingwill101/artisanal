# jaspr_spike — Jaspr docs-site spike

Isolated proof that a Jaspr static site can replace the Docusaurus +
`website/scripts/*.mjs` pipeline while keeping the real sources as the single
truth. Everything lives in this new `jaspr_spike/` directory; no existing
repository files were changed (upstream design clone was temporary and has
been deleted). The spike is intentionally uncommitted for the parent to inspect
or merge.

## Quick start

```sh
cd jaspr_spike
dart pub get                 # path deps: ../pkgs/artisanal + local ultraviolet override
jaspr build                  # -> build/jaspr/
node tool/serve.mjs 8080     # http://127.0.0.1:8080
node tool/verify_site.mjs    # headless Chrome checks (17 assertions)
dart analyze lib             # clean
```

Useful URLs after serving:

| URL | What |
|---|---|
| `/` | Homepage modeled on vercel-labs/tui (hero, sections, two live demos) |
| `/docs/concepts/architecture` | Proof A — real `docs/concepts/architecture.md`; all 36 published docs are also generated under `/docs/...` |
| `/proof/counter` | Proof B — `@client` live counter from artisanal |
| `/proof/snippet` | Proof C — partial real source + full logs program live |
| `/docs/examples/tui/logs` | Proof D — registry-generated logs example + live embed |
| `/docs/examples` | Generated gallery from `examples.json` |
| `/llms.txt` | Generated in Dart from the same loaders (258 links) |
| `/_redirects` | Real `website/static/_redirects` copied through `web/` |

## Scaffold method + versions

- `jaspr_cli 0.23.5` was already installed (`dart pub global list`); scaffold:
  `jaspr create jaspr_spike -t docs -m static` (templates: docs, static mode).
- `dart pub get` in `jaspr_spike/` resolves:
  `jaspr 0.23.5`, `jaspr_content 0.5.4`, `jaspr_router 0.9.0`,
  `jaspr_builder 0.23.5`, `build_runner 2.15.1`, `build_web_compilers 4.8.5`,
  `web 1.1.1`, `path 1.9.1`, path deps `artisanal 0.7.0` and (override)
  `ultraviolet 0.7.0`. Versions are pinned in `pubspec.lock` inside this
  directory.
- Environment: Dart `3.14.0-164.0.dev` (macOS arm64), Node `v26.15.1`, headless
  Chrome `159.0.8154.113`.
- `build.yaml` sets `unsafe-allow-unsupported-modules: true` for
  `build_web_compilers:entrypoint`. Reason: `package:artisanal/tui.dart`
  exports `program_host_io.dart` (imports `dart:io`); `dart compile js` handles
  it, but `build_web_compilers`' static scan rejects the client entry without
  this opt-in. This is a finding to fix upstream (conditional barrel/entry).
- `lib/repo_examples/counter_model.dart` and `logs_demo.dart` are symlinks to
  the real example files (`../../pkgs/artisanal/example/...`), because package
  imports cannot leave `lib/`. If symlinks aren't preserved, recreate with:
  ```sh
  ln -s ../../../pkgs/artisanal/example/web_demos/counter_model.dart lib/repo_examples/counter_model.dart
  ln -s ../../../pkgs/artisanal/example/tui/logs_demo.dart lib/repo_examples/logs_demo.dart
  ```
  `analysis_options.yaml` excludes `lib/repo_examples/**` from linting.

## Proofs + evidence

### Proof A — docs page (real file, DocsLayout)

- `lib/server/repo_docs.dart` walks the real `docs/` directory (37 files, minus
  `workspace_architecture.md` to mirror Docusaurus `exclude`), derives
  frontmatter `title` from the leading H1 and `description` from the first
  paragraph, strips the leading H1, and creates a `MemoryPage` per file at the
  same route shape (`/docs/...`, with `docs_index.md` at `/docs/docs_index`).
- `DocsLayout` + `Sidebar` via `lib/main.server.dart`; sidebar groups mirror
  the IA categories (`Getting Started`, `Concepts`, `Behaviors`, `Components`,
  `Guides`, `Reference`, `Examples`, plus `Spike proofs`) and take item labels
  from each doc's H1.
- `LinkRewriteExtension` rewrites relative `.md` links (140 in docs) to clean
  routes; `HeadingAnchorsExtension` + `TableOfContentsExtension` produce
  anchors and the TOC.
- Verified in headless Chrome: title `How Artisanal fits together | Artisanal`,
  one H1, description, 7+ sidebar groups, sidebar link, 21-entry TOC, rewritten
  `/docs/guides/tui` link, table and code block present.

### Proof B — live counter client component

- `lib/components/live_demo.dart`: `@client LiveDemo` (primitive props
  `demoId`, `frameTick`, `mouse`, `height`, `label` serialized by jaspr_builder
  into hydration markers). Its child `_DemoSurface` renders a sized container,
  starts the host after the first frame, and calls `DemoHandle.stop()` in
  `State.dispose()`.
- `lib/components/live_demo_host_web.dart` imports real `startBrowserProgram`
  from `package:artisanal/web.dart` and the real `CounterModel` / `LogDemoModel`
  via `lib/repo_examples/`, passing the container element to
  `BrowserRunOptions(container: ...)`.
- Headless checks (`/proof/counter`): canvas is `606×280` matching its 280px
  container; unfocused `ArrowUp` does not repaint; clicking focuses the canvas
  (`data-artisanal-focused=true`, active element) and `ArrowUp` changes pixels;
  resizing the wrapper to 480px resizes the canvas via `ResizeObserver`; **Stop**
  unmounts the host (canvas removed, idle state shown) and **Run** starts a
  fresh ready canvas. Homepage loads two live demos simultaneously.

### Proof C — partial snippet + full run

- `content/proof/snippet.md`:
  `<RunSnippet src="pkgs/artisanal/example/tui/logs_demo.dart" lines="1-15" demo="logs" frameTick="true" ... />`.
- `lib/components/run_snippet.dart` is server-rendered: reads the real source
  file from the repo at build time, validates/selects the 1-based line range,
  renders the partial slice with a native `<details>` "Show full source (1196
  lines)" disclosure, and embeds `LiveDemo` for the full program.
- Headless check compares the rendered partial slice byte-for-byte with the
  first 15 lines of the real file, confirms the full source is in `<details>`,
  and confirms the logs demo paints, repaints under frame ticks (`frameTick:
  true`), and tears down its canvas when `q` quits the program.

### Proof D — data-driven example route

- `lib/server/examples_registry.dart` reads the real
  `website/scripts/examples.json`; `lib/main.server.dart`
  `buildExamplePages()` creates one `MemoryPage` per entry plus a gallery page.
- Routes match the current site URL shape:
  `/docs/examples/<category>/<slug>` and `/docs/examples`. This is necessary:
  the registry has **222 entries but only 217 unique slugs** (`selection`,
  `file-picker`, `git-diff`, `hot_reload_test`, `layout` repeat across
  categories). All 222 distinct routes are built and the 5 duplicate pairs are
  verified to render different source pages.
- `/docs/examples/tui/logs` shows registry title/description in the docs header,
  category/browser/order pills, the run command, source path, full source read
  from `entrySource` (`pkgs/artisanal/example/tui/logs_demo.dart`), and the live
  `LogDemoModel` embed with `frameTick: true`.
- Entries whose model isn't compiled in this spike render the real source with
  an honest note (verified on `/docs/examples/widgets/buttons`).
- Bonus: `/llms.txt` is generated from the same Dart loaders (45,593 B, 258
  links) and the real `_redirects` (2,727 B) is emitted to the output root.

## Build + verification evidence

- **Clean build** (`rm -rf build .dart_tool/build`): exit 0 in **52.9s**
  (web assets 45.3s; static rendering ~4s; 263 routes); warm rebuild **18.6s**.
- Output: **263 routes** / **262** `index.html` pages (222 examples + gallery,
  36 docs, 3 proofs, home), plus `/llms.txt` and `/_redirects`; 558 files,
  **22.9 MB**.
- Client bundles (dart2js, Jaspr default `-O2`):
  - base `main.client.dart.js`: 189,413 B raw / 58,169 B gzip (every page)
  - six deferred component parts: 958–7,540 B raw / 581–2,733 B gzip
  - deferred `LiveDemo` chunk `main.client.dart.js_7.part.js`: 503,658 B raw /
    139,142 B gzip (artisanal browser runtime + Ultraviolet + both models)
- `node tool/verify_site.mjs`: **17/17 checks passed**, zero console errors,
  zero uncaught exceptions (rerun the command above to reproduce).
- Asset curl checks against `node tool/serve.mjs`: 200 for `/`,
  `/docs/concepts/architecture`, `/proof/counter`, `/proof/snippet`,
  `/docs/examples`, `/docs/examples/tui/logs`, `/llms.txt`, `/_redirects`,
  `/main.client.dart.js`, `/main.client.dart.js_7.part.js`, `/favicon.ico`.

## Known limitations (honest scope)

- Only two browser models are compiled (`counter`, `logs`). 157 other
  `browser.supported: true` entries show source + an honest note; 88 of the 159
  browser demos are `kind: widgets` and need a widget-app browser bootstrap
  that was not attempted.
- No syntax highlighting or mermaid rendering (plain `<pre><code>`); no GIF
  display (177 GIFs, 16.9 MB, remain in the repo); no search; no MCP server;
  no page raw-markdown endpoints; no 404 page.
- `jaspr serve` was not exercised; only `jaspr build` + static serving.
  `--experimental-wasm` was not tried (default dart2js used).
- `lib/repo_examples` relies on symlinks to real example files; non-symlink
  platforms need the two copies/commands above.
- Build output contains internal files (`.build.manifest`, `.dart_tool/`,
  `packages/jaspr_spike/*.json`) that must be excluded from a real deploy, and
  client part filenames are not content-hashed.
- Fonts fall back to the system stack (Geist not bundled); upstream navbar
  menus, mobile TOC sheet, page actions, and full footer directory are not
  ported.
- No changes were made to `website/`, `docs/`, `pkgs/`, or any existing file.
  `jaspr_spike/build/` and `.dart_tool/` are ignored by the directory's
  `.gitignore`.

## Design + migration docs

- [`DESIGN.md`](DESIGN.md) — extracted vercel-labs/tui / geistdocs layout,
  tokens, component inventory, and Jaspr mapping.
- [`MIGRATION.md`](MIGRATION.md) — piece-by-piece replacement map with effort,
  risk, evidence, and the viable-with-gaps verdict.
