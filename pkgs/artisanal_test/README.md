# artisanal_test

`artisanal_test` is the PTY-scenario layer for Artisanal. It provides the
process-independent parts of an end-to-end terminal test harness:

- a small raw-byte PTY backend contract;
- deterministic input, output, resize, and exit events;
- output waits that work across arbitrary stream chunk boundaries;
- replayable JSON Lines traces; and
- environment-safe diagnostics.

The package deliberately does not choose a native PTY implementation yet. A
backend can wrap `portable_pty`, ConPTY, a remote PTY service, or a deterministic
fake without changing scenario code.

## Basic use

```dart
import 'dart:typed_data';

import 'package:artisanal_test/artisanal_test.dart';

Future<void> counterScenario(PtyBackendFactory spawnPty) async {
  final harness = PtyHarness(backendFactory: spawnPty);
  final session = await harness.spawn(
    PtySpawnRequest(
      executable: 'dart',
      arguments: const ['run', 'example/counter.dart'],
      columns: 80,
      rows: 24,
      environment: const {'TERM': 'xterm-256color'},
    ),
  );

  await session.waitForText('Count: 0');
  await session.sendText('j');
  await session.waitForText('Count: 1');
  await session.resize(columns: 40, rows: 12);

  final trace = await session.close();
  print(trace.toJsonLines());
}
```

A backend owns the actual subprocess and exposes raw terminal output:

```dart
abstract interface class PtyBackend {
  Stream<Uint8List> get output;
  Future<int> get exitCode;

  Future<void> write(Uint8List bytes);
  Future<void> resize({required int columns, required int rows});
  Future<void> kill();
  Future<void> close();
}
```

## Input helpers

`PtySession` wraps ultraviolet's input encoder for common test inputs; every
helper writes through `sendBytes`, so the recorded trace contains the exact
encoded bytes as an ordinary input event.

```dart
import 'package:ultraviolet/input.dart'
    show Key, KeyMod, MouseButton;

await session.press(const Key(code: 0x63, mod: KeyMod.ctrl)); // ctrl+c
await session.pressKeystroke('shift+tab'); // parsed by ultraviolet tryParseKey
await session.clickAt(4, 2); // left press at 0-based cell
await session.clickAt(4, 2, release: true);
await session.wheelAt(8, 4, delta: -1); // one wheel-down notch
```

`press` and `pressKeystroke` use `EventEncoder`/`tryParseKey` from
`ultraviolet`; `clickAt` and `wheelAt` use its SGR (1006) mouse encoder.
Coordinates are zero-based like `cellAt`, with `+1` added on the wire.
Encoding tables, the Kitty CSI-u fallback rules for key shapes legacy bytes
cannot preserve, and rejected shapes are documented on `EventEncoder`; the
helpers do not negotiate terminal modes, so live children must already have
requested mouse reporting/SGR coordinates (or keyboard enhancement) for those
bytes to reach their decoders.

## Assertion strategy

Use captured bytes for protocol-level assertions and diagnostics. For ordinary
TUI rendering tests, feed those bytes into an independent virtual-terminal
model and compare the resulting cells. Different ANSI byte sequences can
produce the same correct screen, so byte-for-byte snapshots should not be the
default renderer assertion.

## Trace format

`PtyTrace.toJsonLines()` writes one metadata record followed by ordered event
records. Binary data is base64-encoded. The spawn environment is intentionally
excluded so API keys, tokens, and other secrets cannot leak into CI artifacts.

```json
{"type":"trace","schemaVersion":1,"spawn":{"executable":"dart","arguments":["run","example/counter.dart"],"columns":80,"rows":24}}
{"type":"output","elapsedMicros":1210,"bytes":"Q291bnQ6IDA="}
{"type":"input","elapsedMicros":8041,"bytes":"ag=="}
{"type":"resize","elapsedMicros":9102,"columns":40,"rows":12}
```

## Backends

`Pty2Backend.spawn` is the native adapter, backed by `package:pty2` (the same
stack `artisanal_pty` uses for embedded terminals) and usable directly as a
`PtyHarness` factory. Because pty2 exposes decoded text rather than raw
master-side bytes, output chunks are re-encoded as UTF-8 and writes go
through an incremental UTF-8 decoder; see the adapter's doc comment for
the fidelity caveats. A `portable_pty` adapter remains possible
behind the same `PtyBackend` contract — its synchronous blocking read API
needs an asynchronous read pump before it can accept writes and resize
commands while output is idle.

## Screen model

`PtySession` feeds every captured output chunk and resize into an internal
virtual screen driver. Use `session.screen` (or `screenText`, `cellAt`,
`findText`, `waitForScreenText`, and `waitForCell`) for assertions against the
current screen; `outputText` and `waitForText` remain the cumulative raw-output
view. Traces can be replayed deterministically with `trace.screenSnapshot()`,
and the `hasText`, `findsText`, `cellAt`, `hasCell`, `hasStyle`, and
`matchesScreen` matchers produce plain-text diagnostics with excerpts,
changed-cell coordinates, unified diffs, and bounded escaped raw-output tails.
`waitForCell(x, y, matcher)` accepts cell matchers such as
`hasCell(char: 'A', foreground: PtyBasicColor(1), bold: true)` and reports the
expected matcher plus actual cell on timeout. `matchesScreen` keeps the
ANSI-free unified diff by default and offers an opt-in, width-bounded
side-by-side formatter via `sideBySide: true` and `diffWidth`.
