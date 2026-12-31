# TUI 1.0 Sprint Index — vercel-labs/tui mining

LIVE working list. Every agent working this sprint updates this file:
check items off, set Status, link your thread/PR. Do not create parallel
todo lists.

Documentation policy (settled): `docs/` is USER-FACING documentation only —
keep it straightforward, no scratchpad/planning/decision prose there. This
index lives at repo root for that reason. Design decisions and rationale go
in inline code comments at the relevant code, not in user docs. Worker
branches that touched `docs/` for sprint purposes get those hunks dropped
at merge time; genuine user-facing API docs stay minimal.

Source of truth for research: thread synthesis of 7 scout reports
(concepts, behaviors, components, API/CLI, examples/dashboard,
agent/MCP, browser runtime) over the local clone in
`third_party/vercel-tui/` (gitignored, shallow @ `908ff8e`).

Related proposal — [Artisanal v1 program configuration and hosting plan](program_options_v1.md).

## Decisions settled (do not relitigate)

- [x] **No immediate-mode replacement.** TEA remains the runtime. We already
  have `FrameView`/`FrameArea`/`FrameRenderable` inside TEA
  (`pkgs/artisanal/lib/src/tui/view.dart`); immediate-mode primitives are
  enriched there only where genuinely needed.
- [x] **Ports land in Bubbles + `artisanal_widgets` first.** Primitives go
  to `ultraviolet` when they are renderer/cell/unicode/draw level.
  Placement follows layer, not package loyalty.
- [x] **Motion core lives in `artisanal`**, reused across the board;
  widgets prove it first, then Bubbles adopt.
- [x] **Browser demos must run with no server** (no PTY/app server;
  static artifacts only).
- [x] **Catalog before implementation dispatch** — research complete.
- [x] **Improve, don't replace.** Where a platform already exists
  (`artisanal_test`, `ultraviolet`, widgets, harmonics/animation,
  `FrameView`), ported ideas land as additions/improvements to it —
  never as a parallel replacement. Heavy DX focus throughout:
  every item should leave the daily developer experience better.

> Upstream `artisanal` advanced 144 commits past our base `aded006d`
> (global text selection, widget polish, editor perf series) — MERGED
> into this branch; conflicts were text_layout (kept cluster width +
> upstream lazy lines), text_view tests (union), changelogs (union).

## Status legend

`not-started` · `ready` (parallel-safe, no deps) · `in-progress` ·
`blocked: <item>` · `done`

---

## A. Catalog & decisions — `done` (persist = todo)

- [x] A1. Research all tui docs/src/examples (7 scouts) — synthesis in thread
- [x] A2. Persist catalog as a repo doc (this file's companion) — done, merged (`research/tui_catalog.md` @ upstream 908ff8e: 100 features have/partial/absent = 47/44/9, 45 examples catalogued)
- [x] A3. Behavior contract decision record (see E1) — done, merged (`research/behavior_contract.md`, code-cited)

## B. Browser demos (no server) — docs-site critical path

Owner: browser-prototype worker — delta://thread/ksQQRvnNxsGnRsCQBFs7IlNvtJLOAX24oZIBxBBQvgOYtP9M4ohvAS3HMsjG (in flight, B1).

- [x] B1. Spike: PROVEN — `web_canvas` unmodified + TEA counter demo run
  fully client-side via `dart2wasm` (340KB raw/116KB gzip per standalone
  entry; deferred-loading dispatcher measured 385KB base + ~0.5KB/demo
  chunks); headless-Chrome verified keys/resize/quit, no console errors;
  wrapped widget example also compiles+renders (522KB/182KB gzip)
- [x] B2. Findings: `browser_demos_spike.md` (repo root) — build commands,
  sizes, blockers; key fix: browser conditionals gated on
  `dart.library.html` break under wasm (`html=false`), replaced with
  `dart.library.js_interop` in 15 files merged
- [x] B3. Verdict: MAIN-THREAD first (scoped host + deferred chunks);
  Worker-per-demo feasible as phase 2 (OffscreenCanvas works, renderer
  needs only a context-type widening; DOM-free backend split required)
- [x] B4. Scoped host in `artisanal/web.dart`: start/stop/ready/exited/
  focus handle, container sizing, focus-scoped listeners, input encoder
  (modifiers/paste/IME), idle frame-tick opt-out — done, merged (wave-2 scoped-host worker finished + headless-verified before halt landed; spike worker redirected to Worker-phase only)
- [x] B5. `ultraviolet`: `CanvasTerminalRenderer` accepts DOM + Offscreen 2D contexts (JSObject view) — done, merged with B4
- [x] B7. Worker phase: `runBrowserProgramInWorker` + `startBrowserWorkerProgram` bridge (same handle surface), counter worker demo — done, merged + headless-verified (Ctrl/Cmd+V paste pass-through fix included)
- [x] B6. Docs demo pipeline: registry in `website/scripts/`, generated
  dispatcher entry w/ deferred imports, `dart compile wasm -O4
  done, merged (registry browser fields, deferred wasm dispatcher, LiveExample; counter+widgets demos headless-verified; site build blockers fixed)

Existing proven pieces: `CanvasTerminalRenderer`
(`pkgs/ultraviolet/lib/src/web/`), `runBrowserProgram`
(`pkgs/artisanal/lib/src/web/`), `ultraviolet/example/web_canvas`.

## C. Motion unification (`artisanal` core, widgets first)

- [x] C1. Audit: harmonica `Spring`, `progress.dart` private `_Spring`,
  widgets animation stack (`AnimationController`/Curves/Tween/Timeline),
  example-local copies — done (motion worker; example copies deferred to C6)
- [x] C2. Core in `artisanal`: `SpringMotion`/`TransitionMotion` +
  `Motion` interface + 4 easings in `lib/src/tui/motion.dart`, reusing the
  harmonica integrator (ω=√(k/m), ζ=c/2√(km)), 4ms sub-step / 64ms clamp,
  settle precision — done, merged
- [x] C3. Widgets: `animateWith` + `ImplicitlyAnimatedWidget(motion:)` simulation factory — done in worker (merged)
- [x] C4. Prove in widgets: tui `motion`/`glide` ports — done, merged (widgets + FrameView proofs)
- [x] C5. Bubbles/`FrameView`: progress migrated (wave 1) + `MotionTicker`/`MotionTickMsg` tick adapter w/ demo proof — done in worker (merged)
- [x] C6. Example duplicates deleted: cellbuffer on `SpringMotion`; views bounce kept local w/ equivalence comment (standalone TEA example can't import widgets)

## D. Primitives in `ultraviolet` (parallel-safe)

- [x] D1. `split` geometry allocator — merged: `splitRect`/`SplitSize`/`SplitDirection` in
  `ultraviolet` (`src/uv/layout.dart`), `FrameLayout.split` delegates to
  it, `FrameConstraint` gained grow/min/max; `FrameArea` unchanged;
  504 ultraviolet tests passed in worker
- [x] D2. Draw painters — done, merged:
  `PixelCanvas` (blocks/braille, `Drawable`), `drawSparklineRow`,
  `drawMeter`, `drawBrailleChart`, `drawShader` (Bayer dither) in
  `ultraviolet/src/uv/`; collision-safe names vs artisanal charting;
  dashboard example; 536 UV tests pass in worker
- [x] D3. Unicode audit + fixes — merged:
  zero-width/format coverage, VS15/VS16 + ZWJ cluster widths, configurable
  ambiguous width, wrong `1F100-1F1FF` wide range removed, plain
  `wrapText`/`truncateText` added with CJK/NBSP/no-break rules (500 UV
  tests pass). Follow-ups: full Unicode-17 table generation (needs pinned
  UCD data + generator), migrate `artisanal` consumers (`runeutil`,
  textinput, editor) from first-code-point width to cluster width — done
  in worker (merged; `line_span_diff` needed no change). DEBT from
  wave-1 unicode, discovered at migration: (a) `width_edge_cases_test`
  -3 — enclosed-alphanumerics emoji (U+1F100..1F1FF e.g. 🆎) now width 1,
  expected 2: pictographic coverage regression, fix curated set;
  (b) `markdown/list_fenced_code_order_test` -36 — triage wrap-behaviour
  changes vs test expectations. Deferred consumers (`layout.dart` truncate, `border.dart` width) + full table generation — done, merged (Unicode 17 generated tables, `tool/generate_unicode_tables.dart` --check green; consumers migrated to cluster widths, 424 layout/style/unicode tests pass)
- [x] D4. Input parity audit: key reader split-escape/paste/mouse modes — done, merged (legacy KeyParser buffers split escapes + flush via inputTimeout, X10 frame fix, every-split-point parity tests; remaining legacy-vs-UV gaps documented in code)
- [x] D5. Keymap: scopes, `when` predicates, help rendering (home TBD:
  `ultraviolet` input vs `artisanal`) — done, merged (KeyCombo DELETED — delegates to keyMatches; scopes/when/help on KeymapHub)

## E. Behaviors layer (Bubbles first, widgets reuse)

- [x] E1. **Decision:** Dart behavior contract — design done (behavior-
  contract scout): typed stateful behaviors in `artisanal` with narrow
  capabilities (`KeyHandling`/`PointerHandling`/`MessageHandling`,
  `DispatchResult` Handled/Bubble), per-dispatch `BehaviorContext`
  capability object (never global), explicit host ordering (innermost
  first), behaviour owns mechanics only, host owns value/selection;
  effects via `Emit(Msg)`/`Run(Cmd)`, behaviours never launch Cmds.
  Immediate next: ListNavigationBehavior vertical slice (Bubbles +
  widgets proofs) before E2/E3 expand. Open Q (pre-E4): layer stack
  app-global vs subtree-scoped (default app-level + scope IDs).
- [x] E2. List engine: `ListSource<T>` + adapter done in worker (merged); collection adapters done, merged (`CollectionBehavior` ListSource projection; tree-collection delegated via F2)
- [x] E3. List-navigation + typeahead done in worker (merged, both runtimes proven: Bubbles `ListModel` delegation + widgets `NavigationList`); selection + scroll-reveal done, merged (`SelectionBehavior` controlled/uncontrolled + `ScrollBehavior.ensureVisible`)
- [x] E4. Popup stack: dismiss + focus-trap + position; layers — done, merged (`LayerHost` + Position/Dismiss/FocusTrap/Popup behaviors, `PopupModel` proof; widget dialog adapter deferred)
- [x] E5. Pointer: capture, drag, press, resize — done, merged (ViewportScrollPane proof; widget pointer adapter + RangeBehavior deferred)
- [x] E6. Text: text-editing core, input-history, range, grid-navigation — done, merged (TextEditing + InputHistory behaviors; textarea/visual-line movement deferred)
- [x] E7. Incremental filter (`createFilter` parity: budgeted scan,
  done, merged (IncrementalFilter + ListModel delegation, 200k-scale deterministic tests)

## F. Components (Bubbles + widgets)

- [x] F1. Controlled/`defaultValue`/change-callback contract translated to
  TEA bubbles and widget props — done, merged (additive controlled+onChanged+defaultValue/initialIndex on List/Select/MultiSelect/TextInput/TextArea/Form + NavigationList defaultValue; other widgets deferred with reasons)
- [x] F2. List family on E2/E3: listbox, select, radio, checkbox,
  table, tree — done, merged (Select/MultiSelect/Table/Tree delegate; widgets deferred with reasons)
- [x] F3. Text family: input, textarea, form (validate→focus-first-invalid),
  text marks, text selection — done, merged (TextEditing/InputHistory behaviors + TextMarks; widgets Form deferred)
- [x] F4. Controls: button, switch, slider, tabs, dialog, scroll-area — `in-progress` (controls delegation worker)
- [x] F5. Parts/custom-body adaptation for widgets (interaction kept,
  drawing replaced) — done, merged (NavigationList itemBuilder proof: NavigationListItemSpec + defaultItemBuilder delegation, behavior-owned interaction; generalization deferred)

## G. Agent / MCP subsystem

- [x] G1. Snapshot/act DTOs: stable refs/labels, state/items/actions/focus,
  screen text; `secret` redaction + `hidden` omission — design done
  (agent-design scout report; Phase-1 impl done in worker, merged — ack-backed DTO schemas/codecs + JSON-Schema export, registry semantics ours, structured ack error flattening w/ JSON-Pointer paths)
- [x] G2. `allow()` policy + focus-transaction design — design done:
  preflight policy only, NO general model rollback claimed (TEA models
  mutable/Cmd effects irreversible); widget-focus restore unsafe until
  proven callback-safe
- [x] G0. ack (pub.dev `ack` 1.7.1, schema validation/codecs) exploration — done:
  wins on JSON-Schema fidelity (formats preserved) + bidirectional codecs;
  nested error DX worse than acanthis (generic top-level message vs
  structured field-path errors); acanthis already covers validation +
  schema export and is publicly re-exported via `Validators`. Verdict:
  core validation stays acanthis; REVISED by user: ack IS adopted for the
  agent layer (G1 pivot — schema-first codecs/validation/JSON-Schema
  export instead of hand-rolled DTO parsing).
- [x] G3. Stdio MCP bridge (`initialize/ping/tools/list/tools/call`,
  `snapshot`+`act`) — `done`, merged (`ProgramOptions.agent`, loopback token transport, MCP bridge; widget auto-registration deferred)
- [x] G4. **Decision:** Windows transport — loopback TCP on all native
  platforms, ephemeral port + per-run bearer token in private rendezvous
  file (design recommendation; Unix sockets optional later, named pipes
  rejected: no portable dart:io API)
- [x] G5. Tests: semantic API w/o PTY, refusal/rollback, ambiguity — done, merged (67 agent tests green)

## H. Prompts & CLI DX

- [x] H1. Prompts: non-TTY line-mode parity, spinner/progress gaps — done, merged (line-mode fallbacks sharing validators/parsers, documented EOF semantics, plain non-TTY spinner/progress lines; 172 tests)
- [x] H2. `doctor` (toolchain/terminal/project report) — `design done` (scout: executable at pkgs/artisanal/bin/artisanal.dart on CommandRunner; doctor→init→check→examples→run/build phases)
  done, merged (CLI v1)
- [x] H4. `check` (analyze/wrapper separation) — done, merged (CLI v1)
- [x] H5. Example launcher/gallery in terminal (previews optional) — done, merged (ListModel picker reusing IncrementalFilter, suspend/re-enter around child; previews deferred)
  (richer version `blocked: B4`)
- [x] H6. `run`/`build` thin wrapper over `dart run`/`dart compile` — done, merged (argv wrappers, -- forwarding, exit passthrough)

## I. Testing platform improvements (`artisanal_test` — improve, don't replace)

Existing: `PtyHarness`/`PtySession` with backend-pluggable PTY sessions,
byte/event capture, output waits, replayable JSONL traces.

- [x] I1. Gap audit vs `createTestApp` — design done (testing scout):
  major gap is a virtual-screen model (`outputText` is raw ANSI history,
  not current screen); deterministic clock does NOT belong in the PTY
  backend (cannot step a child process's timers — live PTY waits stay
  wall-clock; manual-clock seam, if ever, belongs at runtime scheduling)
- [x] I2. First slice inside `artisanal_test`: narrow screen driver — done in worker (merged): full VT subset driver, `PtyScreenSnapshot`/`cellAt`/`findText`, trace replay, matchers w/ diffs, `waitForScreenText`; 84 tests pass
  (cursor/erase/SGR/wrap/scroll subset, parser state across chunks),
  immutable `PtyScreenSnapshot` (`text`/`cellAt`/`findText`),
  `PtyTrace.screenSnapshot()` replay, `hasText`/`findsText`/`cellAt`
  matchers with diff diagnostics, `waitForScreenText` — `in-progress` (screen-driver worker)
  (parser logic placement: API in `artisanal_test`; move parser to
  `ultraviolet` only if it becomes a reusable ANSI->screen capability)
- [x] I3. Polish: screen-diff formatting, `press`/`clickAt`/`wheelAt`
  SGR helpers, `waitForCell`/style matchers; enhance existing PTY tests
  where screen assertions are strictly stronger — done, merged — revised after reuse audit: uv `EventEncoder` inverting decoder tables + thin press/clickAt/wheelAt wrappers, no new key vocabulary; waitForCell/hasStyle/side-by-side diff

## J. Game helpers (lower priority)

- [x] J1. Sprite/tilemap/camera/fixed-step (`draw*` in `ultraviolet`,
  simulation in `artisanal`) — done, merged (uv painters + artisanal sim + game_room proof)
  (ember-lite follow-up also merged)

## K. Documentation site (worker; gated on B)

- [x] K1. Stack spike recommendation: stay Docusaurus vs Next/fumadocs —
  `done` (recommendation: STAY on Docusaurus and extend — live demos via registry+deferred dispatcher, snippet-parity CI, dartdoc link-out, llms.txt; build gated on B6)
- [x] K2. IA + migrate `docs/*.md` to concepts/behaviors/components/
  guides/reference — done, merged (33 files moved, 57 redirects incl. legacy uppercase, links/llms/search/MCP verified; docs_index + workspace_architecture unmoved)
  guides/reference/examples — `blocked: K1`
- [x] K3. Live demo embedding (per B4 host) — done, merged for seeded demos via B6 LiveExample (K6 gallery remains)
- [x] K4. Snippet parity: shown code = executed code, typechecked in CI — done, merged (`dart full` marker on 70 programs/17 docs, check:snippets in CI-ready script, 6 docs bugs fixed; K2 IA deferred)
- [x] K5. dartdoc integration, search, `llms.txt`, docs MCP endpoint — done, merged (llms.txt + build:api-docs first slice; local search plugin w/ hashed index excluding generated example pages; docs MCP stdio server + smoke; hosted Cloudflare HTTP endpoint + Algolia deferred)
- [x] K6. Example gallery with source view — done, merged (generated gallery index w/ runtime badges + source refs; GitHub blob links activate when config declares editUrl)

## L. Example ports (proofs, 45 total — track per wave)

- [x] L1. Wave 1 (behaviors/components): `components`, `table`, `picker`,
  `selection`, `layout`, `prompt(s)`, `deploy` — done, merged (audit: components/picker already substantial; selection/layout/prompts/deploy created, table extended w/ OSC52 copy)
- [x] L2. Wave 2 (scale): `logs`, `million`, `finder` — done, merged (logs 50k streaming, million formula-lazy 1M rows, finder fuzzy palette — all headless-tested)
- [x] L3. Wave 3 (primitives/motion): `dashboard`, `graph`, `motion`,
  `glide`, `unicode`, `image`, `shader`, `events`, `keys`, `rendering`,
  `markdown`, `chat`, `hello` — done, merged (dashboard/events/graph/shader/unicode built waves 7-8; motion/glide via C4, chat via agent-chat, image/rendering/markdown/hello pre-existing demos)
- [x] L4. Wave 4 (graphics/games): `earth`, `globe`, `regions`, `radar`,
  `ridgeline`, `fluid`, `ink`, `fireworks`, `koi`, `ember`, `shooter`,
  `maze`, `runner`, `disk`, `rollout`, `trace` — done, merged (all built waves 7-9 on PixelCanvas/J1 helpers; ember + uv maze pre-existing)
- [x] L5. Wave 5 (agent): `agent`, `driven`, `agent-chat`, `assistant` — done, merged (agent-chat approvals, driven external snapshot/act, autonomous agent planner, assistant scripted retrieval — all on real AgentRuntime)
- [x] L6. Wave 6 (desktop/selection leftovers): `desktop` — done, merged (widgets desktop window-manager example; selection done via SelectionBehavior/grouped NavigationList)

---

## Parallel lanes RIGHT NOW

| Lane | Items | Why safe |
|---|---|---|
| Browser spike (running) | B1–B3 | Worker dispatched; no deps |
| Motion audit → core design | C1, C2 design | Independent of B/E |
| `ultraviolet` audits/primitives | D1–D4 | Leaf-level, no contract deps |
| Behavior contract decision | E1 (+A3) | Gates E/F/L1 but nothing else |
| Agent design | G1, G2, G4 | DTO/policy/transport research |
| DX quick wins | H1–H4, I1 design | Independent |
| Docs-site stack research | K1 | Research only until B3 lands |

## Decision gates (human)

1. E1 behavior contract shape — gates E/F/L1/L2
2. G4 Windows agent transport — gates G3 impl
3. D5 keymap home package — gates D5 impl
4. B3 browser architecture (main-thread vs Worker) — gates B4/K3
5. K1 docs stack — gates K2+
