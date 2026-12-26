# Program Status Protocol (OSC 7501)

OSC 7501 lets a program report what it is doing (`idle`, `working`, `done`,
`blocked`, `error`) with optional hierarchical `id`, `kind`, `progress`, `app`,
`title`, and `msg`. Terminals keep records; hosts decide presentation. See the
[specification](https://www.superlogical.com/rex/docs/build/program-status)
(rev 0.4) and [Mitchell Hashimoto's overview](https://mitchellh.com/writing/program-status-osc7501).

## Scope

Both protocol sides live in `artisanal` core (`ProgramStatus`,
`ProgramStatusSupport`, `ProgramStatusStore`), sharing grammar, limits, and
text validation and reusing `ultraviolet` ANSI scanning. `artisanal_pty`'s
`VirtualTerminal` is a thin adapter; `artisanal_widgets` adds
`ProgramStatusBar`. Presentation stays data-only.

## Emit (`package:artisanal/terminal.dart`)

```dart
import 'package:artisanal/terminal.dart';

final status = ProgramStatus(
  state: ProgramStatusState.blocked,
  id: 'eu-west',
  kind: ProgramStatusKind.permission,
  app: 'deploy',
  msg: 'Approve deploy to eu-west (production)?',
);

terminal.setProgramStatus(status);
terminal.clearProgramStatus(id: 'eu-west');
```

`ProgramStatus` validates grammar, progress/kind rules, control characters,
and size limits; `toOsc()` encodes the canonical sequence.
`Console.setProgramStatus`/`clearProgramStatus` and TEA
`Cmd.programStatusChange`/`clearProgramStatus` use the same encoder.
`Cmd.requestProgramStatusSupport()` sends the optional feature query:

```dart
terminal.write(ProgramStatusSupport.query);
final support = ProgramStatusSupport.parseReply(reply);
if (support?.supportsState(ProgramStatusState.working) ?? false) {
  // ...
}
```

With startup probes enabled, `Program` sends the query followed by DA1
(DA1-first means unsupported), exposes `programStatusSupport`, and delivers
`ProgramStatusSupportMsg`. `ProgramOptions(autoProgramStatus: true,
programStatusApp: ...)` or `withAutoProgramStatus()` opts into lifecycle
reports: `done` on normal exit, `idle` on cancellation, `error` on failure.

## Receive (`ProgramStatusStore`)

```dart
final store = ProgramStatusStore();
final reply = store.applyOsc(sequence); // non-null for OSC 7501 ; ? ST
final record = store.recordFor('eu-west');
print(record?.state);
print(record?.effectiveApp);
```

`applyOsc` handles OSC 7501 reports/queries, OSC 133 `A` transient drops, and
OSC 9;4 progress mapping (ignored after any OSC 7501 report until RIS). Reports
replace records completely; `clear` removes the addressed subtree or all
records; `app` inherits from the nearest ancestor. Limits and malformed-input
rules follow the spec, including whole-report discard on violations. `clear()`
models RIS; `dropTransient()` models process exit or shell prompt.

`VirtualTerminal` exposes `programStatus`, routes OSC 7501/133 `A`/9;4 to the
store, returns feature replies via `takePendingResponses()`, clears on RIS,
keeps records across DECSTR and screen switches, and exposes
`dropTransientProgramStatuses()` (called on PTY exit).

## Presentation and notifications

`store.presentation` returns `ProgramStatusPresentation`, a data-only summary
with precedence `blocked > working > error > done > idle`, all records, and the
primary record's explicit progress. `ProgramStatusBar` renders a compact
summary.

`ProgramStatusNotifier(now:, minimumInterval:, sender:)` notifies transitions
into `blocked`/`done`/`error` through `Console.notify` by default, deduped per
`(id, state)`, rate-limited on a shared window, and silent for unchanged
records. Reports are untrusted input: titles/messages stay plain text, and
hosts should disarm bidi/invisible formatting, label the source terminal, and
keep external effects rate-limited.

- Example: `dart run pkgs/artisanal/example/program_status_demo.dart` (or `--self-check` for a headless run); Ghostty (libghostty) and Rex are known consumers of OSC 7501.

## Follow-ups

- Host UI beyond `ProgramStatusPresentation`, `ProgramStatusBar`, and desktop notifications.
- Automatic working reports while running and automatic feature detection outside startup probes.
