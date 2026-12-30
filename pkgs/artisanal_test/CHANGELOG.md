# Changelog

## 0.1.0-dev.2

- Add an internal virtual screen driver that consumes raw PTY output chunks
  with parser, UTF-8, and wrap state preserved across chunk boundaries. It
  models the renderer subset: cursor movement/addressing, erase, SGR styles,
  CR/LF and deferred autowrap, wide cells, scroll regions, alternate screen,
  and resize. Unsupported or malformed sequences are diagnosed in snapshot
  diagnostics and never rendered as text.
- Add immutable, detached `PtyScreenSnapshot` views (`text`, `cellAt`,
  `findText`) and wire them into `PtySession` (`screen`, `screenText`,
  `cellAt`, `findText`, `waitForScreenText`) and `PtyTrace.screenSnapshot()`
  replay.
- Add `hasText`, `findsText`, `cellAt`, and `matchesScreen` package:test
  matchers with excerpts, changed-cell coordinates, unified-diff output, and
  bounded escaped raw-output tails.
- Add optional current-screen snapshots to `PtyTimeoutException` and
  `PtyOutputClosedException` for screen waits.
- Depend on `ultraviolet` unicode width utilities so emulated cell widths match
  the renderer, and on `matcher` for public matcher types.

## 0.1.0-dev.1

- Add a backend-neutral PTY process contract.
- Add byte-accurate input/output and resize event capture.
- Add cumulative output waits that match across stream chunk boundaries.
- Add replayable, environment-redacted JSONL traces.
