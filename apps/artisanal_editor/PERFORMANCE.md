# Editor performance roadmap

Local edits reuse unchanged branches and their soft-wrap counts.
The remaining work includes cross-leaf edits, initial loading, syntax
and pane rendering. Keep the full layout pass as a correctness reference.

## Generate files for interactive testing

From `apps/artisanal_editor`, run the generator without arguments for the
18-million-line fixture, or pass one or more line counts.

```sh
dart run fixtures/generate.dart
dart run fixtures/generate.dart 99999 100000 100001 1000000
dart run bin/artisanal_editor.dart edit fixtures/generated/document-18000000.txt
```

The default file needs 593,999,999 bytes of disk space. It matches the
synthetic scaling probe. The original 618 MB workload had different
content. The generator writes bounded batches and refuses to overwrite
existing files. Git ignores `fixtures/generated/`. The in-memory benchmark
still runs without generating any files.

## Evidence at 01cb28bc

From `apps/artisanal_editor`, run both size orders in separate processes.

```sh
dart run tool/document_scaling.dart
dart run tool/document_scaling.dart 1000000 250000 100001 100000 99999
dart run tool/editor_scroll_profile.dart --columns 239 --rows 68 --rounds 10 --steps 40
```

The first two commands emit JSON Lines with timings in microseconds. Each
process warms up with 100,001 lines. Each fixture has 32 ASCII characters
per line, LF separators and no final newline. At each of the first,
middle and last lines the probe inserts and removes one character three
times. It checks the edited line, document length and visual row counts.
The table shows the median of 18 edits per size in the descending run on
macOS arm64. Visual row counts are timed separately after each edit at
120 columns. All rows fit. File I/O, widget dispatch and paint are excluded.

| Lines | Storage edit | Unwrapped count | Wrapped count | Repeat wrapped count |
| ---: | ---: | ---: | ---: | ---: |
| 99,999 | 45.86 ms | 11 µs | 2.53 ms | 4 µs |
| 100,000 | 47.40 ms | 9.5 µs | 2.49 ms | 3 µs |
| 100,001 | 0.093 ms | 1 µs | 2.52 ms | 0 µs |
| 250,000 | 0.187 ms | 1 µs | 6.68 ms | 0 µs |
| 1,000,000 | 0.991 ms | 4.5 µs | 33.08 ms | 2.5 µs |

Zero means below timer resolution. The ascending run measured 50.69 ms
and 0.196 ms at 100,000 and 100,001 lines. A temporary copy with the
collapse limit reduced to 256 measured 0.103 ms at 100,000 lines.

## 1. Preserve unchanged storage branches

[Storage](../../pkgs/artisanal/lib/src/tui/editor_core/text_document.dart)
previously treated more than four normalized segments as fragmentation.
A freshly loaded 100,000-line document already has 391 leaves. Rebuilding
their pieces on every edit imposed a whole-document pass. The new builder
keeps full leaves and repacks fragmented runs of partial leaves in groups
of at most 512 lines. Single-leaf documents retain their previous path.

Local compaction alone brought the 100,000-line median down to 0.145 ms.
That version still walked every leaf to rebuild the tree. Above 8,192
lines the builder now descends to the edited leaf and reuses its siblings.
A nonempty replacement backed by one leaf can split the old leaf into a
prefix, replacement and suffix. Overflowing branches split in half on
the way to the root, preserving a maximum of 32 children per branch.
Cross-leaf changes, whole-line deletions with no replacement and bulk
inserts use the general builder. Extending path copying to those cases
requires joining the surviving boundary branches without increasing depth.

## 2. Reuse soft-wrap counts

[TextView](../../pkgs/artisanal/lib/src/tui/editor_core/text_view.dart)
keeps one wrap width per view. Above 50,000 lines, with wrapping enabled
and no collapsed ranges, the row index stores relative row counts in
leaf arrays and sums them at branch boundaries. Immutable segment identity
lets unchanged subtrees move without recounting. Weak keys let entries
expire with their storage snapshots. Width changes rebuild the index.
Collapsed folds retain the flat projection. Initial wrapped layout still
visits every line and unwrapped views still use fold arithmetic.

The following paired runs used the descending command with 1,000,000,
250,000 and 100,000 lines. The baseline includes local compaction. Each
cell is the median of 18 measurements in microseconds. The wrap columns
measure the first row-count query after each edit.

| Lines | Edit before | Edit after | Wrap before | Wrap after |
| ---: | ---: | ---: | ---: | ---: |
| 100,000 | 446.5 | 36 | 6,138 | 6 |
| 250,000 | 545.5 | 40 | 11,444 | 8 |
| 1,000,000 | 3,189.5 | 60.5 | 63,643 | 14 |

In a separate CPU profile before the grapheme cache change, 500 alternating
inserts and deletes at scattered locations in 250,000 lines, each followed
by a wrapped count, took 9.76 s before subtree reuse and 36 ms after it.
Segment lookup and line length accounted for 41% and 26% of baseline
self samples. Samples fell from 6,813 to 27, too few to rank the remaining
costs reliably.

### First edit on 18 million lines

Run `dart run tool/document_scaling.dart 18000000` for a synthetic
593,999,999-byte LF document. The raw source used to allocate a list of
18 million nullable entries on its first grapheme lookup. The first edit
took 54.86 and 72.58 ms after path copying. Allocating offset cache pages
of up to 256 lines on demand brought those times to 0.43 and 0.30 ms in
two new runs. Both measured a median edit of 30 µs. Median post-edit
wrapped counts were 10–10.5 µs. Document construction still took 3.08–4.29 s
and the first wrapped count took 0.94–1.02 s. These timings exclude
workspace I/O, widget dispatch and painting. The
[regression tests](../../pkgs/artisanal/test/tui/editor_core/incremental_rows_test.dart)
also count visited lines through a root split and undo, compare scattered
edits with a flat reference and verify wrapped Unicode viewport positions.

## 3. Reduce open time and peak memory

[EditorWorkspace.open](lib/src/workspace/editor_workspace.dart) reads a
complete string through [the repository](lib/src/workspace/editor_file_repository.dart).
Measure read/decode, source indexing, leaf construction and first paint
separately, including peak RSS. In `_TextDocumentSource.fromText` a single
non-ASCII code unit or CR restarts segmentation across the entire source.
`_TextDocumentSourceSlice` also copies line lengths.

First try shared immutable index ranges and dense, overflow-checked
offset arrays. Compare LF, CRLF, mixed Unicode, a late emoji and a giant
single line. Preserve existing grapheme and newline semantics. Then
evaluate progressive indexing behind a separate loading state. Keep
exact synchronous document queries on completed snapshots. Define how
jump, edit, save and cancellation work before exposing partial data.
A worker isolate can improve responsiveness while increasing peak memory.

## 4. Restore useful syntax on large files

Start with the [built-in provider](../../pkgs/artisanal_widgets/lib/src/widgets/components/code_editor.dart).
Reuse its line-range reads and decoration patches. Limit work by rows
and bytes, with overscan and lexer-state checkpoints for multiline
constructs. Invalidate forward from edits until lexical state converges.
Discard results for stale revisions and leave uncertain spans plain.
Compare visible output with full highlighting after jumps and edits
inside multiline strings and comments. Keep the [Tree-sitter](lib/src/syntax/tree_sitter_highlighter.dart)
full-parse guard until that provider supports bounded input with context.

Audit LSP lifecycle separately. The workspace now guards every
full-text send above 8 million graphemes through
`EditorBuffer.canSyncLanguageDocument` — didOpen (open/rename/
save-as), didChange, didSave, inlay refresh — and applies
workspace edits to large open buffers as local range edits.
Disk saves stream from a document snapshot in bounded line
chunks (`EditorFileRepository.writeDocument`) instead of
joining the whole text: at 594 MB a save measured 3.07 s before
and 1.59 s after (disk flush bound), with byte-identical
output. Still to test above and below the limit, including
crossing it in both directions. Ensure a server cannot apply
stale results after sync stops. Keep disk saves exact.

## 5. Improve scrolling without stale geometry

- **Layout.** Count layout calls and changed constraints per render type.
  Follow the existing [RenderDelegateBox](../../pkgs/artisanal_widgets/lib/src/widgets/rendering/render_object.dart)
  precedent on one leaf. Compare layout-affecting setters, constraints,
  child changes and inherited metrics. Keep unknown types on full layout.
  Compare geometry, hit targets and output against forced layout before
  widening reuse. Earlier element-only invalidation broke 73 tests.
- **Renderer.** [Artisanal](../../pkgs/artisanal/lib/src/tui/renderer.dart)
  now requests [verified one-row shifts](../../pkgs/ultraviolet/lib/src/uv/renderer/uv_renderer.dart)
  for alternate-screen text. A resize clears the old geometry. In an
  eight-row terminal probe a forward shift fell from 113 to 28 bytes and
  a reverse shift from 113 to 30. Bounded panes cannot safely translate
  terminal-wide scrolling by offsetting cursor coordinates. The editor's
  persistent chrome also prevents whole-screen shifts. Enabling even the
  general matcher produced identical output sizes (685,364 bytes) in a
  short wheel run (two rounds, 12 steps per direction). Investigate row
  reuse before canvas serialization for split panes.

### Renderer measurements

A synthetic 239×68 test alternated two prebuilt buffers offset by one
row. Each row contained a numbered prefix and 160 repeated ASCII letters.
All rows were marked dirty. After 100 warmup frames, each trial timed
500 renders and flushes into a string sink. The median of three trial
means fell from 1.199 to 0.425 ms, with average output dropping from
11,431 to 172.5 bytes per frame. This excludes parsing and widget work.

| Editor wheel (800 events) | Mean | p50 | p95 | p99 |
| --- | ---: | ---: | ---: | ---: |
| Baseline | 20.08 ms | 16.73 ms | 34.83 ms | 46.91 ms |
| Local compaction and verified shifts | 17.59 ms | 14.87 ms | 31.42 ms | 58.95 ms |

The CPU profiles recorded 14,560 and 13,603 samples. Neither sampled
the exact-shift routine. The leading self-time entries varied from
`maxLineWidth` (5.99%) to `Line.filled` (5.65%). The higher p99 and
unchanged wheel output size preclude attributing a scrolling improvement
to the new matcher in this workload.

## End-to-end freeze regression (594 MB fixture)

A real editor session on the 18M-line fixture froze after `G`:
memory reached ~21 GB (28.5 GB swap on a 16 GB machine) and a
138 s stall was recorded. Root cause was idle work, not the
document operations the scaling probe measures: 400 ms after
cursor movement, reference highlighting flattened the whole
document into a grapheme list even when no language service
returned references. Fixes, all range-local:

- Idle highlighting/hover resolve the word at a reference
  location from its logical line only, and respect the existing
  8M-grapheme language-sync limit
  (`EditorBuffer.canSyncLanguageDocument`).
- Every `flattenWithNewlines()` call in `editor_app.dart` and in
  `TextAreaModel` was audited and replaced: put/paste (inline
  and linewise), put-replace-selection, trim/align/rotate
  selections, `:tssub` node substitution, select-next-occurrence,
  regex selection/split (scope-local UTF-16 mapping; whole-
  document scope uses a per-line prefix), surround, all text
  objects, multi-selection insert/delete, indent/outdent/delete/
  duplicate/move selected lines, snippet choice/mirror sync,
  and search replace-all. These now apply descending local
  range edits via the new `TextAreaModel.replaceTextRange`
  (one undoable edit, no whole-text materialization).
- Bounded degradations on very large documents: bracket/tag
  objects search a ±2000-line window around the cursor, and
  sentence objects scan at most 400k graphemes around the
  cursor. Pairs/sentences outside those bounds are not found;
  all other operations are exact.
- Remaining whole-document materializations are explicit
  whole-document commands only (e.g. sort-lines style ops that
  read every line via `controller.text` splits). They join one
  string instead of hundreds of millions of grapheme objects.

Verified with a real PTY session against a cloned fixture
(open, `j`/`G`/`gg` navigation, typing, mouse wheel reports,
word yank, quit with discard): normal exit 0, clean terminal
restore sequences, peak RSS ~1.8–2.5 GB. The regression test
`test/ui/large_document_idle_test.dart` covers the idle path
through the debounce interval; future large-document tests
must exercise real editor interactions and wait through
debounce intervals, not just document-level edits.

Terminal cleanup: SIGTERM/SIGHUP/SIGINT take the graceful
quit path (mode-disable sequences flushed). SIGKILL cannot be
caught by any application, so a force-killed editor can leave
the terminal in alternate-screen/mouse mode; recovery is a
terminal reset (`reset`, or the shell's own reset on the next
prompt), not something in-process code can perform.

## Decision gates

Run the document probe and the editor benchmark independently. Alternate
baseline and candidate, report median and tail latency, and record peak
memory and work counts. Measure the large-file path through workspace open
and first frame separately. Keep timing thresholds out of unit tests.
For each runtime change run the relevant editor-core tests plus the full
Ultraviolet, Flutter widget and editor suites. Include the real adapter
tests when CodeLLDB is available. Keep each experiment independently
revertible.
