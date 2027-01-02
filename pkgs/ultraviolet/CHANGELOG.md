# Changelog

## 1.0.0 - 2027-01-02

- Fixed VS16 emoji corruption in the cell-diff renderer: wide cells
  containing U+FE0F were re-emitted with a backspace + space into their
  trailing cell, erasing the glyph on shaping terminals and overwriting
  its origin on non-shaping ones. VS16 cells now diff like any wide cell.
  Added `emojiClusterShaping` (default true): shaping terminals
  (Kitty/Ghostty/foot) advance emoji clusters by `emojiPresentationWidth`;
  non-shaping terminals (VTE/GNOME Terminal, measured advances ❤️=1,
  👍🏽=4, ZWJ family=6, keycap=1, flag=2) advance per codepoint. Set it
  (or let the startup probe measure it) to match the terminal.

- Unified the shared stdin wrapper into this package (artisanal's copy
  now delegates; `defaultInput` uses the shared stream on POSIX).
  `Terminal.stop()` now shuts input down (`shutdownInput`), the
  Windows CONIN$ reader resets its singleton on close so a later
  `Terminal` can start fresh, `CancelReader`/`TerminalReader` are
  restartable after cancel/close, `SizeNotifier.start()` is guarded
  against double-start, and raw mode saves/restores the prior echo and
  line-mode values with IXON disabled while active. Note Dart `stdin`
  is single-subscription for the process lifetime: after `stop()`, a
  second default `Terminal` in the same process still cannot re-listen
  on POSIX (clear `StateError` from the shared stream).

- `Ansi.visibleLength` (and `Ansi.stripAnsi`/`Ansi.cut`, which share
  `ansiPattern`) now terminates DCS/SOS/PM/APC spans at BEL as well as ST,
  for both 7-bit (`ESC P/X/^/_`) and 8-bit (`0x90/0x98/0x9E/0x9F`)
  introducers. BEL-terminated spans measure exactly like their
  ST-terminated forms, including Kitty graphics (`c=` columns) and Sixel
  (1 cell) display widths. Previously such spans counted as visible text.
  Unterminated spans and bare BEL outside a control string are unchanged.
  `Ansi.consumeEscapeSequence`, the `StyledString` scanner, and the
  terminal-graphics parser accept BEL terminators the same way, so
  BEL-ended device strings parse atomically instead of leaking payload
  bytes as visible cells.

- Added `padToSize(content, width, height)`, exported from `core.dart` and
  `ultraviolet.dart`: pads each kept line to a visible width and truncates
  only extra lines (a wider line is never truncated). Measurement ignores
  ANSI spans including private-mode CSI and BEL-terminated control strings
  (Kitty/Sixel display widths preserved); bare control characters in an
  ESC-free ASCII line count one cell each.

- Added styled-string composition helpers `canComposeStyledStringDirectly`,
  `needsCanvasComposition`, and `drawStyledString`, exported from
  `core.dart`, `ultraviolet.dart`, and `uv.dart`. Widgets layout/scrollbar
  painting delegates to them; the `paint(): String` contract is unchanged.

- `Ansi.ansiPattern` CSI branches now end at the first final byte, so
  private-mode CSI (for example `ESC[?25h`) is consumed by
  `stripAnsi`/`visibleLength`/`cut` instead of surviving as visible text.
  `stripAnsi` fast-paths strings containing neither ESC nor C1 bytes.

## 1.0.0-dev.1 - 2027-01-02

- Added canonical ANSI builders for OSC 8 ST hyperlinks, OSC 4/10/11/12 color
  queries and setters/resets, OSC 52 clipboard, window and mode reports, DCS/APC
  sequences, mouse reports, kitty keyboard push/pop queries, and SGR underline
  styles/colors; production code now uses these instead of literal escapes.
- Internal cleanup: hardcoded ANSI/OSC sequences and 1-second/one-second-micros literals now reference the existing canonical constants (`Ansi`, `UvAnsi`, `_oneSecondMicros`); emitted output is unchanged.
- `DomTerminalRenderer` now extends `TerminalRenderer` (with `width()`, `height()`, `resize()`, and no-op `flush()` in addition to its existing `render()`/`dispose()`), so the selectable DOM grid can be plugged into renderer-agnostic browser hosts alongside `CanvasTerminalRenderer`.
- Added `renderHtml` for portable terminal snapshots and `DomTerminalRenderer` for selectable browser output with incremental span updates.
- Added `ditherRgb555` for ordered dithering of shader pixels to 32 levels per channel.
- Reworked `RenderMetrics` FPS reporting around a fixed ring buffer of
  presented-frame timestamps (`endFrame`, including skipped frames and
  excluding `metricsOnlyFrame` cycles). Added `deliveredFps` (frames presented
  in the trailing one second, decaying naturally to 0 at idle),
  `p50FrameTime`/`p95FrameTime`/`p99FrameTime` (nearest-rank percentiles over
  retained inter-frame gaps, excluding suspension gaps of one second or more),
  an injectable `monotonicMicros` clock for deterministic sampling, and the
  host-configured `targetFps` field. `currentFps` is redefined to return
  `deliveredFps`, and `summary()`/`toString()` now report delivered FPS and
  target FPS when set. `averageFps` is deprecated in favour of `deliveredFps`
  or `p95FrameTime` and keeps its legacy implementation, including its
  idle-timeout behavior; `isIdle` remains diagnostic only and no longer zeros
  the delivered rate.
- Promoted the terminal screen interpreter from `artisanal_test` into
  Ultraviolet as `TerminalScreenDriver` plus `TerminalScreenSnapshot`,
  `TerminalScreenCell`, `TerminalScreenStyle`, colors, and match types exported
  from `package:ultraviolet/terminal.dart` (and `ultraviolet.dart`/`uv.dart`).
  `TerminalScreenSnapshot.copyToBuffer` maps cells and styles into a UV
  `Buffer` for `CanvasTerminalRenderer`.

## 0.7.0

- Added `EventEncoder` (exported from `input.dart`, `ultraviolet.dart`, and
  `uv.dart`) as the inverse companion to `EventDecoder`: `encodeKey`,
  `encodeKeyEvent`, and `encodeMouse` emit canonical xterm/SS3/tilde sequences,
  C0 control bytes, ESC prefixes, and UTF-8 text, falling back to Kitty CSI-u
  only when key modifiers or `shiftedCode`/`baseCode` fields require it, and
  SGR (1006) mouse reports with zero-based coordinates. Unsupported key/mouse
  shapes throw `ArgumentError` instead of being mangled.
- Added `tryParseKey` in `key.dart` to build a `Key` from the same syntax and
  aliases as `Key.matchString`, built on the existing shared parser and
  `_stringKeyType` table.
- Replaced the curated width tables with generated span tables from a
  pinned Unicode 17.0.0 snapshot (`tool/data/unicode_17.0.0_properties.txt`,
  regenerated by `tool/generate_unicode_tables.dart`): East Asian Width
  W/F, ambiguous (EAW=A), zero-width/combining (Mn/Me/Cf plus Hangul Jamo
  V/T), Emoji, Emoji_Presentation and Extended_Pictographic. Corrections
  include supplementary combining marks as zero-width, wider CJK/Tangut/kana
  coverage, exact emoji-presentation widths (text-default emoji such as
  U+1F321 are width 1 until VS16; enclosed alphanumerics U+1F170/U+1F171/
  U+1F17E/U+1F17F follow EAW=A/VS16 instead of being wide by default), and
  authoritative Extended_Pictographic spans for VS16/ZWJ clusters.
  Extended_Pictographic spans are sourced from the bundled Unicode 16.0.0
  `emoji_data.txt` (its reserved ranges already cover the Unicode 17 emoji
  additions); all other properties are Unicode 17.0.0. Cluster/selector
  logic in `width.dart` is unchanged.

- Added character-grid game painters exported from `core.dart`,
  `rendering.dart`, `ultraviolet.dart`, and `uv.dart`: `Sprite` with
  `Paint` palette entries and `drawSprite` (transparent spaces, wide glyphs
  omitted, rect/screen clipping, rounded fractional positions) plus `Tilemap`
  with `Tile` definitions and `drawTilemap` (camera-offset visible region,
  tile queries/mutation/search, solid and outside-map rules).

- Fixed grapheme width regressions: regional-indicator pairs measure as one
  flag cluster (pairing handled in `stringWidth`), single regional indicators
  and enclosed-alphanumeric emoji-presentation code points (🆎 🆑-🆚 etc.) are
  wide, and VS16 widens bases carrying the Unicode Emoji property (e.g.
  ✓️) while letters stay narrow. `wrapAnsiPreserving`/`wrapText` now preserve
  trailing spaces on unwrapped final lines (trimming applies at wrap breaks
  only), restoring verbatim fenced-code rendering in markdown.

- `CanvasTerminalRenderer` now accepts either a DOM `CanvasRenderingContext2D`
  or an `OffscreenCanvasRenderingContext2D` (as a `JSObject` context), enabling
  worker hosts that paint through transferred `OffscreenCanvas` contexts
  without a cast.

- Gate the web stdin-stream conditional import on `dart.library.js_interop`
  instead of `dart.library.html` so `dart2wasm` builds select the web/stub
  implementation too.
- Added `splitRect`, `SplitSize`, and `SplitDirection` for multi-part rectangle
  allocation with cells, percentages, grow shares, min/max limits, and gaps;
  `Rectangle.split` is the extension-method entry point. Grow rounding uses
  deterministic largest-remainder allocation and overflowing parts shrink from
  the end.
- Improved Unicode text handling: grapheme clusters (ZWJ emoji, flags, keycaps,
  combining marks, skin tones, variation selectors) now measure and wrap
  atomically; added configurable East Asian ambiguous width
  (`ambiguousWidth`/`setAmbiguousWidth`, default 1); added `wrapText`,
  `wrapTextLines`, and `truncateText`; `wrapAnsiPreserving` now breaks at CJK
  opportunities and tabs while keeping NBSP/narrow-NBSP/word-joiner attachments.
- Added drawing painters exported from `core.dart`, `rendering.dart`,
  `ultraviolet.dart`, and `uv.dart`: `PixelCanvas` (`blocks` half-block and
  `braille` modes with pixel drawing helpers and `Screen`/`Buffer` blitting),
  `drawSparklineRow`, `drawMeter`, multi-series `drawBrailleChart` (`BrailleChartSeries`,
  `ChartValueFormatter`), and `drawShader` (per-pixel half-block shader with
  optional palette quantization and Bayer ordered dithering).
- `Cell.dispose` no longer recomputes packed content it just
  cleared (redundant `_updatePackedContent()` call removed;
  the dispose hot path in scrolling/painting profiles).

- Recover from an interrupted CSI sequence without treating the next
  mouse report's coordinates as typed text.

- Added `UvTerminalRenderer.setExactScrollOnly` to restrict enabled
  scrolling to verified single-row fullscreen shifts. It rotates existing
  rows and diffs the exposed row. The default matcher is unchanged.

- Line rendering writes ASCII directly and counts pending spaces without
  a temporary buffer. Repeated hyperlinks skip redundant comparisons.
  Dirty tracking now builds a mask per 32-bit word
  without iterating over individual bits.

- Styled string bounds reuse widths for repeated ANSI lines. The cache
  retains at most 256 KiB of UTF-16 keys and clears when the emoji
  presentation width changes.

- `mayContainTerminalGraphics` is now a single-pass code-unit scan
  instead of up to three native string searches per measurement;
  it was the top self-time hotspot (11%) when profiling editor
  scrolling. Semantics unchanged.
- `_visibleStringWidth` no longer re-expands tabs per line;
  `styledStringBounds` already expands tabs before splitting.


- Added optional clipped `Buffer.draw` so out-of-bounds destinations write the
  overlapping cells instead of no-opping. The default remains all-or-nothing.
- Added `skipEmpty` to `Buffer.draw` so space cells can be skipped when
  composing fragments.
- Added `trimTrailing` to `Line.render`, `Buffer.render`, and `Canvas.render`.
  Trailing empty cells stay omitted by default.
- Added `drawHorizontal`, `drawVertical`, and `drawStroke` for generic
  cell-buffer strokes with a caller-supplied glyph and style.

## 0.6.0

- Require Dart SDK 3.13.0 or newer.
- Skip terminal-graphics parsing when measuring ordinary styled text bounds.
- Expose `RenderMetrics.isIdle` for diagnostic displays without changing the
  numeric FPS behavior for idle applications.
- Compare canonical cell style identifiers while rendering buffer lines,
  avoiding repeated style hashing and equality checks.
- Skip building the tile-density map when packed dirty bits already show that
  a frame is too dense for sparse tile traversal.
- Allocate cell finalizer detach tokens lazily, avoiding two auxiliary objects
  for cells without pooled graphemes or hyperlinks.
- Reuse dirty-line metadata for touches already covered by a dirty span,
  avoiding redundant allocations while preserving per-cell dirty bits.
- Added `clipAnsiByCells` for exact-column overlay composition. Partial wide
  glyphs and graphics payloads become styled spaces without snapping or moving
  neighboring layers; existing whole-grapheme slicing behavior is unchanged.
- Added the native-only `raster.dart` software UV renderer. It accepts
  caller-supplied TrueType `glyf` fonts and produces `package:image` pixels;
  no system font discovery or browser/Flutter engine is used. Blink is
  deterministic (visible), unsupported glyphs and font variants are
  diagnostics and fail in strict mode.
- Added `UvPaintPolicy`, shared by native raster, web canvas, and Flutter
  painting, so terminal defaults, palettes, reverse/faint/conceal, and
  underline colors resolve consistently across non-ANSI backends.
- Expanded hyperlink registry identities to 20-bit slots and 32-bit generations,
  preventing frequent slot reuse from hitting the former 8-bit generation
  limit. Arithmetic encoding preserves exact identities on native and web
  targets; exhausted generations retire safely rather than aliasing stale IDs.
- Release hyperlink URLs and parameters when the last cell reference is
  released, retaining only identity bookkeeping in reusable registry slots.
- Added explicit disposal for owned lines, buffers, canvases, and renderer
  frame state. Resizing and compositing now release discarded cells promptly.
  `setCellOwned` consumes its input on every path, including rejected or
  unchanged writes; callers must not read a cell after transferring ownership.

## 0.5.1

### Changed

- Made the raw Kitty, iTerm2, and Sixel image encoders available from the
  public rendering entrypoints so protocol encoding has one package-owned
  implementation. Raw Kitty encoding preserves normal cursor movement by
  default, while retained drawables suppress it explicitly.
- Added focused, browser-safe `core.dart`, `input.dart`, `rendering.dart`,
  `terminal.dart`, and `unicode.dart` entrypoints for consumers that do not
  need the full package surface.
- Added `uv.dart` as the complete low-level UV surface used by compatibility
  consumers.
- Removed the unused direct `meta` dependency and excluded generated DevTools
  profiler sessions from the published package archive.

### Fixed

- Taught the ANSI cell slicer device-control strings (Kitty APC, Sixel
  DCS, plus PM/SOS, 7-bit and C1 forms): payloads tokenize whole with
  display widths matching `Ansi.visibleLength` (Kitty transmit/put
  occupies `c` columns, Sixel one), so cuts never split base64/sixel
  data into visible-text garbage. Partially covered images are excluded
  whole rather than fragmented.
- Exported `truncateLeftAnsiByCells` alongside `cutAnsiByCells`.
- Kept the main `ultraviolet.dart` entrypoint browser-compatible by loading
  the Windows native console reader only on `dart:io` platforms.
- Preserved SGR attributes, underline variants and colors (including explicit
  color-space slots), and complete grapheme widths across ANSI-aware wrapped
  lines; oversized graphemes now make progress at narrower wrap widths.
- Prevented style-cache fingerprint collisions from leaking underline and
  other decorations into later text with the same foreground color.
- Prevented malformed OSC 8 hyperlinks containing control characters from
  crashing cell-buffer rendering; unsafe links are now discarded.

## 0.5.0

### Added

- Added per-cell diff policies for always-redrawn cells, externally owned
  skipped cells, and content with an explicitly forced terminal width.

### Changed

- Added row-level routing for cells that require explicit diff semantics while
  preserving the tile-based fast path for ordinary dirty rows.

### Performance

- Reused dirty-span and dirty-tracking storage, consolidated renderer Sixel
  and stale-cell scans, cached attribute-rich SGR transitions, and removed
  per-frame renderer metrics timing allocations.
- Replaced CSI parameter substring/split parsing with direct byte parsing and
  a compact flattened parameter representation.
- Added repeatable JIT/AOT benchmarks with named DevTools CPU/memory regions.
- Added DevTools-backed allocation bytes and instances per operation to the
  benchmark JSON report.
- Retained exact truecolor style-transition pairs to eliminate repeated SGR
  construction during dense styled rendering.
- Combined adjacent truecolor foreground/background changes into one SGR
  emission for dense RGB rendering.

### Fixed

- Fixed wide-cell trailing cleanup in the line-oriented diff traversal,
  including styled wide-glyph shrink handling.
- Prevented cursor movement optimizations from overwriting cells marked as
  externally owned or crossing the trailing region of a wide glyph.

## 0.4.0

### Performance

- **Renderer hot path**: added per-buffer sixel display cache to avoid
  re-scanning every cell for terminal graphics on every frame. Added
  ASCII-only fast-path to `mayContainTerminalGraphics` for short cell
  content (≤3 chars). Combined improvement: **23.9% → 5.4% self time**
  (4.4× reduction on this hotspot). Overall renderer throughput up
  **2.1×** for full-buffer writes.
- **styleToSgr / styleDiff**: replaced `List<String>` + `join()` with
  `StringBuffer` to eliminate intermediate list allocations. Added
  64-entry LRU cache keyed by `style.packedKey` for repeated style
  emission.
- **Event decoder**: replaced `buf.sublist()` allocations with index-based
  access via `parseUtf8At()` and `decodeOneRuneAt()`. Optimized `_to7Bit`
  with pre-allocated output list. Event throughput improved **33-57%**
  across all input types.
- **Alpha compositing** (`sourceOver`): replaced `(x + 127) ~/ 255` with
  `(x + 127) * 257 >> 16` to eliminate slow integer division.
  `sourceOver` throughput improved **+61%**.
- **Float32x4 SIMD color ops**: added `batchTransformRgba()` that processes
  4 RGBA pixels in parallel using SoA (Structure of Arrays) Float32x4
  layout with pre-splatted matrix coefficients. Single-pixel path
  `_transformRgbaF64` uses shuffle-based horizontal sum for dot products.
  Color matrix ops improved **+37%**, `rgbToHsl` **+100%**.
- `consumeEscapeSequence` converted from linear if/else cascade to
  switch-on-int (Dart VM jump table dispatch).
- String width cache refactored into `_cachedStringWidth` / `_cacheStringWidth`
  helpers with same eviction strategy (no regression).

### Added

- Comprehensive benchmark suite (`benchmark/`) with 6 focused benchmarks
  stress-testing renderer diff, string width, style ops, event decoder,
  color ops, and full-stack end-to-end scenarios.
- Profiler baseline and optimized session artifacts in `benchmark/profiles/`.

### Changed

- All optimizations are internal refactors with zero public API changes.

## 0.3.0

### Added

- New `terminal_graphics.dart` module exposes shared helpers for Kitty APC
  and Sixel DCS protocols: `TerminalGraphicsControl`, `TerminalGraphicsFrame`,
  `TerminalGraphicsProtocol`, `parseTerminalGraphicsControls`,
  `mayContainTerminalGraphics`, `containsRetainedTerminalGraphics`,
  `containsSixelDisplay`, `suppressOverflowingTerminalGraphics`,
  `deleteAllRetainedGraphics`, and `deleteRetainedGraphic`.
- `OwnedCellScreen` interface with `setCellOwned` allows callers to transfer
  ownership of freshly created cells without an extra clone.
- `Buffer.create` and `ScreenBuffer` accept `tracksDirty: false` for offscreen
  composition buffers that do not need per-frame dirty-tracking bookkeeping.
- `Canvas` now opts out of dirty tracking in its internal `ScreenBuffer`.
- `KittyImage.encode` / `encodePng` accept `suppressCursorMovement` (default
  `true`), emitting `C=1` so retained-mode renderers control cursor state.
- `KittyImageDrawable` accepts `clearBeforeDraw: true` to emit a Kitty
  delete-placement sequence before drawing, preventing stale placements after
  a resize or move.
- `SixelImageDrawable` accepts `allowUpscale: false` to cap the Sixel raster
  at its native resolution instead of stretching to fill the cell area.
- `SixelImage.encode` prefixes a raster-attributes header to declare a 1:1
  pixel aspect ratio and encoded dimensions for correct rendering in foot and
  similar terminals.
- `clampRgbChannel` in `color_utils.dart` clamps a color component to [0, 255].
- Added `CanvasTerminalRenderer` for browser/wasm rendering on an HTML canvas.
- Added a web canvas example and demo page for exercising UV rendering outside
  native terminals.

### Changed

- `UvTerminalRenderer` defers retained-graphics cells (Kitty `C=1`) and Sixel
  display payloads to end-of-frame to avoid cursor-position conflicts with
  normal cell output. Retained cells are repositioned via cursor-movement
  sequences; Sixel payloads use absolute cursor positioning.
- `UvTerminalRenderer` wraps graphics payloads in a tmux DCS passthrough when
  `TMUX` is set or `TERM` starts with `tmux`, allowing Kitty and Sixel
  sequences to pass through a tmux multiplexer.
- `UvTerminalRenderer` calls `erase()` before rendering any frame that
  contains a Sixel display to prevent stale data from bleeding through.
- `StyledString.draw` now treats Kitty APC (`ESC _ G ... ESC \`) and Sixel
  DCS (`ESC P q ... ESC \`) control strings as terminal-graphics payload cells
  with the correct display-column width derived from the `c=` parameter.
- `Ansi.visibleLength` now accounts for Kitty (`c=`) and Sixel (1 cell)
  display width instead of stripping them to zero.
- `Ansi.expandTabs` and CRLF normalization use early-exit fast paths when the
  input contains no tab or CR characters.
- Truecolor SGR parameters are now clamped to [0, 255] across `style_ops`,
  `styled_string`, `ansi_slice`, `wrap`, and `terminal_renderer` to prevent
  invalid CSI sequences from oversized or 16-bit color components.
- `emojiPresentationWidth` is now a settable property; updates also clear the
  unicode string-width cache to keep cached values consistent.
- Unicode string widths are cached (up to 2048 entries, strings up to 4096
  chars) to reduce repeated grapheme-cluster traversal on the same strings.
- `Rectangle.isEmpty` now checks precomputed edges directly in hot render
  paths.
- Split terminal, stdin, and window-size helpers across IO, web, and stub
  implementations so UV can be used from browser targets.
- Extracted the common terminal renderer abstraction from `UvTerminalRenderer`
  for reuse by native and canvas-backed renderers.

### Performance

- Optimized packed cell construction for styled text and printable ASCII cells.
- Cached repeated style ids and ASCII scalar strings so Markdown-heavy render
  paths avoid repeated packed-style encoding and `String.fromCharCode` churn.
- Reduced offscreen composition overhead by using non-dirty-tracked buffers and
  updating line cells in place.

### Fixed

- `Cell._setStyle` short-circuits immediately for the zero style, skipping a
  redundant packed-key encode.
- `_LinkRegistry.intern` caches the last interned link to avoid a map lookup
  on repeated calls with the same `Link` value.
- `_containsControl` now iterates code units instead of runes.
- `_widthBits` widened from 3 to 16 to support large terminal-graphics cell
  widths (e.g. an 80-column Kitty image) without overflow in pooled ids.
- `Buffer.setCell` skips compositing when the new cell is fully opaque.
- `Buffer.fillArea` clips to the buffer bounds before iterating, preventing
  out-of-bounds dirty touches.
- `Buffer.replaceWithClone` copies in-place via `copyFrom` and updates the
  render hash incrementally.
- `Ansi.requestPrimaryDeviceAttributes` corrected from `ESC[?c` to `ESC[c`.
- Fixed web canvas background inheritance so selected rows, dominant
  backgrounds, default-background rows, and non-background cells bridge
  consistently during canvas rendering.

## 0.2.0

### Changed

- `Terminal` startup capability probing now queries DA2 as well as DA1, kitty keyboard, colors, and kitty graphics.
- `Terminal` startup capability probing now queries DA3 and terminal-version reports alongside the existing DA1/DA2, kitty keyboard, color, and kitty-graphics probes.
- `Terminal` startup capability probing now queries the terminal light/dark color-scheme report alongside the existing device, keyboard, graphics, and color probes.
- `TerminalCapabilities` now tracks exact kitty keyboard enhancement flags plus foreground, background, cursor, and palette color reports with idempotent updates.
- `TerminalCapabilities` now tracks `ModifyOtherKeys` mode reports and terminal dark/light color-scheme state instead of treating those reports as transient decode-only events.
- `Terminal` startup capability probing now queries foreground and cursor colors in addition to the existing background, keyboard, device-attribute, and kitty-graphics probes.
- `TerminalCapabilities` now infers Kitty and iTerm2 image-protocol support from terminal-version replies in addition to the existing environment and device-attribute hints.

### Fixed

- `Terminal` is now explicitly single-use after `stop()`, repeated mode toggles are idempotent, and changing kitty keyboard enhancement flags now resets the old mode before applying the new one.
- Added lifecycle coverage for kitty keyboard enhancement enable/disable behavior and shutdown cleanup in `Terminal`.
- Fixed capability state tracking so primary device attribute changes are detected even when Sixel support does not change, and repeated identical color/capability reports no longer churn state.
- `TerminalCapabilities` now stores and de-duplicates secondary device attributes instead of discarding DA2 reports after decode.
- `TerminalCapabilities` now stores and de-duplicates DA3 tertiary attributes and terminal-version reports instead of discarding them after decode.
- Added direct `Terminal` coverage for focus/blur events, bracketed paste events, and startup foreground/cursor color capability updates.
- Added direct `Terminal` coverage for mouse click, release, motion, and wheel events plus standard and in-band resize report handling.
- Added direct `Terminal` coverage for cursor-position, ModifyOtherKeys, and primary/secondary/tertiary device-attribute reports, including capability-state updates from DA1.
- Added direct `Terminal` coverage for clipboard, terminal-version, XTGETTCAP, background-color, and palette report handling.
- Fixed `UvTerminalRenderer` leading-blank overwrite fallback so it only emits blanks for truly blank old-line regions instead of using spaces to move across existing content.

## 0.1.1+1
- fix documentation + missing assets
## 0.1.1

### Fixed

- Updated package screenshots/readme media setup for pub.dev rendering.
- Added `pubspec.yaml` screenshot metadata (`assets/layout.png`) for package page preview.

## 0.1.0

### Added

- Initial release of `ultraviolet`.
- Core terminal rendering primitives: cells, buffers, styles, ANSI handling, and terminal renderer.
- Layout/rendering helpers and example suite for advanced terminal graphics.

### Fixed

- Synchronized-output skipped-frame behavior in `UvTerminalRenderer` dirty-line handling.
