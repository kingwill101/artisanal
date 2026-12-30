# Changelog

## Unreleased

- Add the native `pty2` backend (`Pty2Backend.spawn`) for
  `PtyHarness`, with a subprocess integration test.
- Preserve split multibyte writes across stream chunk boundaries
  and freeze captured event bytes so recorded traces cannot mutate
  after the fact.
- Harden session/backend async lifecycles around close and cancel.

## 0.1.0-dev.1

- Add a backend-neutral PTY process contract.
- Add byte-accurate input/output and resize event capture.
- Add cumulative output waits that match across stream chunk boundaries.
- Add replayable, environment-redacted JSONL traces.
