# MIGRATION.md — replacing the Docusaurus + custom `.mjs` pipeline with Jaspr

**Verdict: viable-with-gaps.** A static Jaspr site builds and serves the real
docs, all 222 example routes, live TEA models in the browser from the same
source files, partial-source snippets, and `/llms.txt`. The gaps are concrete
and mostly bounded; the biggest risk is scaling live browser demos from the
spike's 2 compiled models to all **159** browser demos (including **88
widget** demos that need a widget-app bootstrap, not just `startBrowserProgram`).
The spike is honest evidence at 2-demo scale, not a proof of the 159-demo
bundle/build budget.

Environment used: Dart `3.14.0-164.0.dev` (macOS arm64), Node `v26.15.1`,
Chrome `159.0.8154.113`, `jaspr_cli 0.23.5`, package versions pinned in
`jaspr_spike/pubspec.lock` (`jaspr 0.23.5`, `jaspr_content 0.5.4`,
`jaspr_router 0.9.0`, `jaspr_builder 0.23.5`, `build_runner 2.15.1`,
`build_web_compilers 4.8.5`).

## Evidence baseline (from this spike)

- Clean build (`rm -rf build .dart_tool/build && jaspr build`): **52.9s**
  total (web assets 45.3s, static rendering ~4s); warm rebuild **18.6s**.
- Output: `build/jaspr/` — **263 routes** (home, 36 docs, 222 example entries
  + gallery, 3 proof pages, `/llms.txt`), **262** HTML pages, 558 files,
  **22.9 MB** (mostly inline source code for 222 example pages).
- JS: base `main.client.dart.js` **189,413 B raw / 58,169 B gzip** (loaded on
  every page), six small deferred part files (581–2,733 B gzip each), and one
  deferred `LiveDemo` chunk **503,658 B raw / 139,142 B gzip** containing the
  artisanal browser runtime, Ultraviolet, `CounterModel`, and
  `LogDemoModel` (loaded only on pages with a live embed).
- Headless Chrome verification (`node tool/verify_site.mjs`): **17/17 checks**
  across homepage, Proofs A–D, duplicate-slug examples, `/llms.txt`,
  `_redirects`, 200-status assets, no console errors/exceptions.

## Piece-by-piece map

| Piece | Today | Jaspr replacement | Effort / risk | Notes & evidence |
|---|---|---|---|---|
| **Hand-written docs (36 published of 37 `.md`)** | Docusaurus docs plugin reading `docs/`; Docusaurus MDX; `_redirects` IA | `RouteLoader`/`MemoryLoader` reading `docs/` directly; `MarkdownParser`; `DocsLayout`; `HeadingAnchorsExtension` + `TableOfContentsExtension` + custom `LinkRewriteExtension`; frontmatter derived from H1/first paragraph | **S / low** | Spike renders all 36 (`workspace_architecture.md` excluded like Docusaurus `exclude`). Verified title/description, table, code block, 21-item TOC, 7 sidebar groups, `.md` link rewrite (e.g. `../guides/tui.md` → `/docs/guides/tui`). 140 relative `.md` links exist in docs; linker rewrite handles them. Gaps: 15 mermaid fences render as plain code; no Shiki/highlight; docs use no `<Tabs>` today, but MDX syntax isn't supported; no breadcrumbs/page actions/canonical metadata; docs default dark mode should be confirmed. |
| **`sync-examples.mjs` (222 generated pages)** | Node script writes `docs/examples/<category>/<slug>.md`, copies 177 GIFs (16.9 MB) into `website/static/gifs/`, writes `<Tabs>` Preview/Code + `<LiveExample>` | `MemoryLoader` pages generated in Dart from the real `website/scripts/examples.json`; `ExampleEmbed` renders metadata, run command, full source read from `entrySource`, and `<LiveDemo>` where compiled; `ExamplesIndex` gallery | **M / low–medium** | Proven all **222 entries** become distinct routes at `/docs/examples/<category>/<slug>` (matching the current site URL shape). Important data finding: **5 slugs repeat across categories** (`selection`, `file-picker`, `git-diff`, `hot_reload_test`, `layout`); unqualified `/examples/<slug>` collapses 222 entries to 217 — category qualification is required, and the spike verifies distinct content for all 5. GIFs: only an indicator pill today; need copy 177 GIFs into `web/gifs/` (or asset manifest) and render them; `<Tabs>` replaced by custom layout (no MDX tabs needed). Source pages make output large (22.9 MB) and build ~+20s; consider lazy source rendering/summary if deploy size matters. |
| **`build-live-demos.mjs` dispatcher (159 browser demos: 88 widgets, 3 core, 68 tui; 116 `frameTick`, 0 `mouse`; registry totals 96/19/107 entries)** | Generates one deferred Dart entry + wasm dispatcher; `dart compile wasm --enable-deferred-loading -O4`; manifest with deferred chunks | Option A: per-demo `@client` Jaspr components (or generated wrappers) calling `startBrowserProgram`; Option B (recommended first): keep the proven wasm dispatcher wrapped by a thin Jaspr client component / typed registry, and drop the Node generation scripts | **L / high (A), M / medium (B)** | Spike proves Option A mechanics on 2 TEA models: `@client` constructor params serialize into hydration markers; props `frameTick`/`mouse` forward to `BrowserRunOptions`; deferred chunk loading works; focus-gated keys, container sizing via `ResizeObserver`, Stop/Run dispose+remount, and `q` teardown all verified. However: (1) our single LiveDemo chunk is already 139 KB gzip and includes both models; scale to 159 components likely multiplies chunks/build time, not yet measured; (2) existing wasm dispatcher baseline is 385 KB raw/131 KB gzip base + tiny per-demo chunks (from `browser_demos_spike.md`), so the JS-client path is comparable in base and larger in our spike; (3) **widget demos (88 of 159)** need `artisanal_widgets` browser bootstrapping (`runWidgetApp` etc.), not proven; (4) the registry's `entrySymbol`/`modelFactory` convention needs a Dart codegen step (spike switches on `demoId` directly); (5) **`package:artisanal/tui.dart` exports `program_host_io.dart` (dart:io) unconditionally**, so `build_web_compilers` rejects the client entry unless `build.yaml` sets `unsafe-allow-unsupported-modules: true` (our workaround; `dart compile js` alone succeeds). Fix the barrel/entrypoint upstream or keep the flag. (6) Deferred output names (`main.client.dart.js_7.part.js`) are not content-hashed; replace manifest cache-busting with hashed copies/build-id query. `mouse` flag is wired but untested; registry currently has 0 `mouse:true` entries and 116 `frameTick:true`. |
| **Snippet parity checker (`70` ```dart full fences)** | `check-snippets.mjs` walks docs, extracts fences, runs one `dart analyze --format=machine` on temp files | Reuse the docs loader + a Dart CLI/build step; `MarkdownParser(documentBuilder: ...)` can add a custom fence `BlockSyntax` retaining info-string metadata, or a `PageExtension` can inspect code nodes; `SnippetView` already fails the build on missing sources/bad ranges | **S / low** | Count in repo: **70** `dart full` fences across hand docs, matching the prompt. Keep the temp analyze harness; no Node needed. Building the check as a `tool/check_snippets.dart` run in CI is simplest; a build_runner validator is optional. |
| **`llms.txt`** | `generate-llms-txt.mjs` + `docs-index.mjs` catalog | `/llms.txt` MemoryPage with `keepSuffix: true` + `rawOutputPattern`; content built in Dart from the same `RepoDocs` + `ExamplesRegistry` loaders | **S / low** | Implemented and verified: `build/jaspr/llms.txt` is served 200, 45,593 B, **258 links** (36 docs + 222 examples). Matches the llmstxt.org shape. Delta: category sort/description derivation is spike-local; a real migration should centralise catalog ordering/exclusions in the Dart loaders (the same object also feeds MCP). |
| **`docs-mcp-server.mjs`** | Node stdio JSON-RPC server reading `docs/**/*.md` + `docs-index.mjs`; shared catalog with llms.txt | (a) Standalone Dart CLI (`tool/docs_mcp_server.dart`) reusing `loadRepoDocs()` + `ExamplesRegistry` — preserves stdio transport, removes Node; (b) Jaspr **server mode** (`jaspr.mode: server`) can host an `/mcp` Shelf route around `ContentApp` since `jaspr/server.dart` exports `Handler`, `Request`, `Response`; static mode cannot | **M / medium** | No built-in MCP support in Jaspr/jaspr_content. (a) is low-risk and reuses the spike loaders; (b) is viable only if deployment changes from static Cloudflare Pages to a Dart server/container or if a worker can proxy MCP separately (Cloudflare Pages static cannot run Dart server AOT). Search/read/list tools stay the same shape. |
| **Local search** | `@easyops-cn/docusaurus-search-local` (hashed `search-index.json`, docs only, ignores `docs/examples/`) | **No built-in search in jaspr_content** (verified 0.5.4). Build a JSON index at build time from the docs loader + a custom `@client` search dialog (keyboard shortcut, lazy index fetch) | **M / medium** | Must reproduce existing scope exclusions (skip 178 generated example pages so Dart source doesn't crowd results), hashed cache-busting, and keyboard/ARIA behavior. Independent of page rendering; no framework hook to plug into. |
| **Redirects (`_redirects`, 62 lines)** | Cloudflare `_redirects` in `website/static` (uppercase legacy + flat→category IA + old URLs) | Keep `_redirects` as a static asset in Jaspr's `web/` directory; static host applies it; route shape matches (`/docs/<docs_index route>`, `/docs/examples/<category>/<slug>`) | **S / low** | Copied the real 2,727 B `website/static/_redirects` into `jaspr_spike/web/_redirects`; verified it appears at `build/jaspr/_redirects` and serves 200. Local `serve.mjs` does not apply redirects (Cloudflare-only). Need to confirm every redirect target exists after route changes (spike mirrors `/docs/docs_index`, category folders, and `/docs/examples`; gallery/old targets match). |
| **Wrangler static deploy** | `wrangler.jsonc` serves `./build` (Docusaurus output), `auto-trailing-slash`, `not_found_handling: 404-page`; npm build chain runs 4 scripts | `jaspr build`; change wrangler `assets.directory` to the Jaspr output (or copy `jaspr_spike/build/jaspr` to `website/build`); remove npm script chain | **S–M / low–medium** | Output shape: `path/index.html` per route (matches `auto-trailing-slash`), root assets, `llms.txt`, `_redirects`, `main.client.dart.js` + part files. **Must exclude internal build artifacts** that Jaspr leaves in the output: `.build.manifest`, `.dart_tool/package_config.json`, `packages/jaspr_spike/*.json` (styles/clients/module bundles); add a post-build clean step or publish copy filter. **No `404.html`** is generated, while current wrangler config uses `404-page`; add a 404 page or adjust handling. |
| **Syntax highlighting/code parity** | Docusaurus Prism (dart/bash/json/yaml) + `CodeBlock` styling; mermaid fences | jaspr_content `CodeBlock` exists (syntax_highlight_lite; docs template loads Dart grammar only) or custom highlighter | **S–M / low–medium** | Spike renders plain `<pre><code>`; docs pages have many Dart/Bash/JSON fences plus 15 mermaid blocks (render as code). If visual parity matters, register grammars/themes or keep a build-time highlighter; plasm/mermaid diagrams are not rendered natively (same as current site? current site uses Docusaurus mermaid? check before dropping). |
| **Design/theme/UI parity** | Geistdocs + Fumadocs (navbar, footer, docs sidebar/TOC, home sections, live showcase) | `PageLayoutBase`/`DocsLayout`, `ContentTheme`, CSS tokens, client components; see DESIGN.md | **M / low–medium** | Homepage + DocsLayout + tokens are close; missing upstream navbar menus, mobile TOC sheet, page actions (copy/ask AI), full footer directory, Geist font bundling, and Showcase tabs/source overlay. All are incremental components. |

## Surprises / findings worth carrying forward

1. **Workspace path deps**: depending on `../pkgs/artisanal` from a package outside
   the root workspace does not inherit workspace overrides; `artisanal`'s
   `ultraviolet ^0.7.0` resolves to hosted unless the spike declares
   `dependency_overrides: ultraviolet: {path: ../pkgs/ultraviolet}`. With that,
   pub resolves cleanly (lock pinned in spike).
2. **Example models live outside package `lib/`** (`pkgs/artisanal/example/...`).
   Dart package imports cannot escape `lib/`, so the spike adds two symlinks
   under `lib/repo_examples/` (`counter_model.dart`, `logs_demo.dart`). A merged
   implementation should expose curated example models through an entrypoint or
   generate wrappers during build instead of relying on symlinks (Windows
   portability).
3. **`dart:io` barrel blocks build_web_compilers**: direct `dart compile js`
   compiles a web entry importing `CounterModel` (595 KB JS), but `jaspr build`
   fails to emit client assets until `build.yaml` opts into
   `unsafe-allow-unsupported-modules: true`, because `package:artisanal/tui.dart`
   exports `program_host_io.dart`. Prefer making the barrel conditional on web
   or adding a browser-only model entrypoint; keep the flag only as fallback.
4. **5 duplicate example slugs across categories** — category-qualified routes
   are mandatory (`/docs/examples/widgets/selection` vs
   `/docs/examples/tui/selection`). The spike preserves the existing site URL
   shape and verifies distinct pages.
5. **Docs `titleBase` / html head** works via jaspr_content; static output has
   no `404.html`, internal build metadata files, and non-content-hashed client
   part names — plan deploy cleanup/cache-busting.
6. `jaspr_content`'s `Tabs` component exists (`<Tabs><TabItem label value>`),
   but the Markdown HTML-block parser does not parse Markdown inside raw HTML
   blocks; Docusaurus `<Tabs>` bodies with markdown/code would need an MDX-aware
   preprocessing step if those pages are ported later. Current generated
   examples avoid this because the spike replaces their `<Tabs>` layout with
   `ExampleEmbed`.

## Suggested sequencing

1. **Docs + examples static site** (loaders, DocsLayout, ExampleEmbed,
   ExamplesIndex, link rewrite, llms.txt, redirects, deploy cleanup) — low
   risk; remove `sync-examples.mjs`, `generate-llms-txt.mjs`, Docusaurus.
2. **Snippet checker + MCP as Dart CLI** — small, removes remaining Node
   scripts; share one catalog implementation.
3. **Live demos**: first keep the proven wasm dispatcher behind a thin Jaspr
   client wrapper while proving deployment/output; then run a bounded second
   spike on 5–10 demos (including one widget demo) to measure deferred chunk
   sizes/build time before committing to pure Dart client components for all
   159.
4. **Search + visual parity extras** (fonts, page actions, syntax highlight,
   mobile TOC) — independent increments.
