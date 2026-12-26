# Program Status Protocol (OSC 7501)

OSC 7501 lets a program tell a terminal what it is doing: `idle`, `working`,
`done`, `blocked`, or `error`, with an optional hierarchical `id`, progress,
app identity, title, and message. Terminals keep a set of records and decide
how to show them; programs only report state.

The protocol is defined by the [Program Status Protocol
specification](https://www.superlogical.com/rex/docs/build/program-status)
(rev 0.4) and [Mitchell Hashimoto's overview](https://mitchellh.com/writing/program-status-osc7501).

## Scope decision

This implementation covers both sides of the wire in `artisanal` core without
choosing a presentation or modifying an emulator package:

- **Emit (program side)**: a validated `ProgramStatus` value type that encodes
  reports, `ProgramStatusSupport` helpers for feature detection, and emitters
  on `Console`, `Terminal`, and the TEA `Cmd` surface.
- **Receive (terminal side)**: `ProgramStatusStore` parses reports and
  maintains per-terminal records, with `ProgramStatusRecord` snapshots and
  feature-detection reply encoding.

Both live in `lib/src/terminal/program_status.dart` next to the existing
`Ansi` and `Terminal` abstractions. Keeping them together shares the protocol
grammar, limits, state/kind tables, control-character rule, and text codec
between the strict emitter and the lenient parser instead of duplicating
validation. Sequence boundary scanning and feature-reply extraction reuse the
existing ANSI parser (`Ansi.consumeEscapeSequence`) from `ultraviolet`; no new
ANSI scanner is introduced.

`artisanal_pty`'s `VirtualTerminal` is a thin adapter over that store: it
forwards parsed OSC sequences to `ProgramStatusStore.applyOsc`, writes the
returned feature reply back through `takePendingResponses()`, and applies the
lifecycle hooks. No protocol grammar, limit, or record logic lives in the PTY
package.

## Program side (`package:artisanal/terminal.dart`)

```dart
import 'package:artisanal/terminal.dart';

final status = ProgramStatus(
  state: ProgramStatusState.blocked,
  id: 'eu-west',
  kind: ProgramStatusKind.permission,
  app: 'deploy',
  msg: 'Approve deploy to eu-west (production)?',
);

terminal.setProgramStatus(status); // writes OSC 7501 through Terminal.write
terminal.clearProgramStatus(id: 'eu-west');
```

`ProgramStatus` validates eagerly and throws `ArgumentError` for values that
would violate the protocol: id/app grammar, progress/kind state restrictions,
title/msg control characters, and decoded/encoded size limits. `toOsc()`
encodes the canonical key order `state`, `id`, `kind`, `progress`, `app`,
`title`, `msg` terminated by ST (`ESC \\`). `ProgramStatus.clear({id})`
addresses the root (all records) or a subtree.

Other emission paths use the same encoder:

- `Console.setProgramStatus(status)` and `Console.clearProgramStatus({id})`
  write raw terminal control sequences like `setTerminalTitle`.
- `ProgramStatusTerminalExtension` adds `Terminal.setProgramStatus` and
  `Terminal.clearProgramStatus`.
- TUI commands: `Cmd.programStatusChange(status)`,
  `Cmd.clearProgramStatus({id})`, `Cmd.requestProgramStatusSupport()`, and the
  `ProgramStatusChangeCmd` / `ClearProgramStatusCmd` command classes. They
  produce `WriteRawMsg`, so the runtime flushes them through the existing
  terminal writer path.

### Feature detection

Terminals that support the protocol reply to `OSC 7501 ; ? ST`:

```dart
terminal.write(ProgramStatusSupport.query);
final support = ProgramStatusSupport.parseReply(terminalResponse);
if (support != null && support.supportsState(ProgramStatusState.working)) {
  // ...
}
```

`ProgramStatusSupport.parseReply` accepts a full reply sequence or its bare
`?` body, ignores unknown pairs/tokens, and applies the spec defaults when
`states` or `kinds` are absent. `ProgramStatusSupport.all.toOsc()` encodes the
full rev 0.4 reply. Detection is optional; reports can be sent blind.

## Terminal side (`ProgramStatusStore`)

A terminal emulator feeds complete OSC 7501 sequences to a store:

```dart
final store = ProgramStatusStore();
final featureReply = store.applyOsc(sequence); // non-null for OSC 7501 ; ? ST
final record = store.recordFor('eu-west');
print(record?.state);
print(record?.effectiveApp);
```

- `ProgramStatusStore.applyOsc` validates the complete sequence using the
  existing ANSI parser and applies reports. It returns the feature-detection
  reply sequence for `OSC 7501 ; ? ST` (or `null` for reports). Hosts whose
  parser already extracted the OSC body and byte length can call
  `applyReportBody(body, sequenceByteLength: length)` directly.
- `applyReportBody` enforces every spec limit before touching records:
  sequence 4096 bytes, key 16, msg 2732/2048, title 256/192, app 32, id 128/32
  per segment/8 levels, and uses 256-record LRU eviction. A limit violation,
  invalid base64/UTF-8, or decoded control character discards the whole report.
  malformed pairs are skipped, unknown keys are ignored, repeated keys are
  last-wins, and unrecognized/missing states or invalid ids ignore the report
  without falling back to the root record. Every pair is validated before a
  repeated key is replaced so an earlier violation cannot be masked. Base64
  decoding uses `base64.normalize` so optional padding and strict validation
  share the SDK codec.
- Records replace completely on each report. `state=clear` removes the
  addressed record and descendants; root clear removes every record.
  Missing `app` inherits from the nearest ancestor, exposed as
  `ProgramStatusRecord.effectiveApp` while `ProgramStatusRecord.app` keeps the
  explicit value. `records` returns snapshots sorted by id with the root first.
- Lifecycle hooks are explicit store operations for emulator hosts: `clear()`
  removes every record for RIS (`ESC c`); DECSTR (`CSI ! p`) and alternate
  screen switches should leave the store untouched; `dropTransient()` removes
  `working` and `blocked` records for process exit and shell prompts (OSC 133
  `A`), keeping `done`, `error`, and `idle`. `applyOsc` recognizes OSC 133 `A`
  directly and drops transient records.
- `VirtualTerminal` exposes the store as `programStatus`, routes all OSC
  sequences through `applyOsc`, answers feature-detection queries via
  `takePendingResponses()`, clears records on RIS (`ESC c`), and exposes
  `dropTransientProgramStatuses()`. `PseudoTerminalView` calls that method when
  its child PTY exits.

## Limits and security

| Check | Behavior |
|---|---|
| Sequence > 4096 bytes | Discard whole report |
| Key > 16 bytes | Discard whole report |
| `msg` > 2732 encoded / > 2048 decoded | Discard whole report |
| `title` > 256 encoded / > 192 decoded | Discard whole report |
| `app` > 32 bytes | Discard whole report; invalid characters are treated as absent |
| `id` > 128 bytes, segment > 32, > 8 levels, bad grammar | Ignore report; never fall back to root |
| Invalid base64/UTF-8 or control character in title/msg | Discard whole report |
| Missing/unrecognized `state` | Ignore report |
| > 256 records | Evict least-recently-updated record |
| Malformed pair / unknown key / repeated key | Skip / ignore / last wins |

Records are untrusted input from the program. Titles and messages are kept as
plain decoded strings, never interpreted as markup; the UI layer that shows
them should disarm bidi/invisible formatting and label the source terminal,
and should rate-limit external effects such as notifications as the spec
requires. The feature reply contains no report data.

## Tests

- `pkgs/artisanal/test/terminal/program_status_test.dart`: wire goldens, base64
  padding/UTF-8, id/app/control/limit validation, feature query/reply codec,
  `terminal.dart` extension.
- `pkgs/artisanal/test/terminal/program_status_store_test.dart`: parser,
  limits, record replacement/clear/app inheritance/LRU, feature-reply
  `applyOsc`, lifecycle (`clear`/`dropTransient`), and emit → parse
  integration.
- `pkgs/artisanal/test/io/console_new_methods_test.dart`: `Console` emission.
- `pkgs/artisanal/test/tui/program_status_cmd_test.dart`: command classes,
  `Cmd` helpers, and end-to-end `Program` emission through `StringTerminal`.
- `pkgs/artisanal_pty/test/program_status_test.dart`: `VirtualTerminal`
  integration (records, feature replies, split sequences, lifecycle, RIS).
- `pkgs/artisanal_pty/test/pseudo_terminal_view_test.dart`: PTY feature query
  reply wiring.

## Out of scope / follow-ups

- **OSC 9;4 mapping**: not implemented. A terminal may map OSC 9;4 progress to
  the root record and must stop doing so after the first OSC 7501 report until
  RIS.
- **Presentation**: no status bar, notifications, rate limiting, or UI model is
  added; hosts read `ProgramStatusStore` records.
- **Program-side automatic lifecycle**: programs decide when to report
  `done`/`error` before exit; the runtime does not guess status from process
  exit or shell integration.
- **Full shell integration**: only the `dropTransient()` hook is provided; the
  runtime does not interpret OSC 133 markers itself.
- **Automatic feature detection race**: helpers encode the query and decode
  replies, but the runtime does not automatically pair the query with DA1 or
  wait for replies.
