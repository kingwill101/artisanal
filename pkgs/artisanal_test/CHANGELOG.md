# Changelog

## Unreleased

- The virtual terminal screen interpreter now lives in `ultraviolet`
  (`TerminalScreenDriver` and supporting screen types). The `Pty*` screen names
  remain available as type aliases; `toString`/diagnostic style names use the
  Ultraviolet `TerminalScreenStyle` name. No PTY harness API changed.

## 0.1.0-dev.3

- Add thin input wrappers on `PtySession`: `press(Key)` and
  `pressKeystroke(String)` delegate to ultraviolet's `EventEncoder` and
  `tryParseKey`; `clickAt(x, y, {button, release})` and `wheelAt(x, y, {delta})`
  delegate to ultraviolet's SGR (1006) mouse encoder using zero-based screen
  coordinates. All go through `sendBytes` and appear in traces as ordinary
  input events. Encodings, including mode assumptions, are documented on
  `EventEncoder` in `ultraviolet`; no terminal mode is negotiated.
- Add `hasStyle` and `hasCell` matchers, and extend `cellAt` with field-level
  style expectations (`foreground`, `background`, `underlineColor`,
  `underline`, and boolean attributes) that accept exact values or matchers.
- Add `waitForCell(x, y, matcher)` using the same subscription-first pattern as
  `waitForScreenText`, returning `PtyCellMatch` and timeout diagnostics with
  the expected matcher and actual cell; add optional `detail` to
  `PtyTimeoutException` and `waitingFor` to `PtyOutputClosedException`.
- Add opt-in, width-bounded side-by-side diff formatting to `matchesScreen`
  (`sideBySide: true`, `diffWidth`); the default unified diff remains ANSI-free.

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
