# Agent / MCP features (ported from Vercel tui-sdk) — proof & access analysis

Date: verified against HEAD `299bcaee` on Linux (Dart 3.14.4). Companion to
`tui_catalog.md` (the original feature catalog).

## Verdict

The port is **real and working end-to-end**, including across two OS
processes (app + MCP bridge over stdio). What is missing is not
implementation but *documentation and discoverability*: there is no docs
page, no sidebar entry, and the launch wiring (`ProgramConfig.agent`
+ `AgentMcpCommand`) is only discoverable from source/tests/examples.

## What exists

| Piece | Location | Purpose |
| --- | --- | --- |
| DTOs + ack schemas | `src/tui/agent/agent_dto.dart` (499 LOC) | `AgentSnapshot/Component/Item/Step/Result/Change`, JSON-safe, Draft-7 JSON Schema export |
| Registry | `agent_registry.dart` | Explicit refs, revisioned snapshots, ref/label resolution, `hidden`/`secret` redaction at snapshot boundary |
| Semantics adapter | `agent_semantics.dart` | App registers components + named action handlers; handlers dispatch ordinary TEA msgs through `Program.send` |
| Runtime | `agent_runtime.dart` | Program-attached dispatcher serialized through the TEA message queue; batch refusal semantics, unknown-outcome timeouts |
| Policy | `agent_policy.dart` | `AgentAllow` pre-dispatch gate; snapshots always readable (redacted), `act` deny-by-default |
| Protocol | `agent_protocol.dart`, `agent_request.dart` | Wire types for app↔bridge calls |
| Loopback transport | `agent_transport*.dart` | TCP server in the app process + client; bearer token auth |
| Rendezvous | `agent_rendezvous.dart` | Per-user private dir (0700/0600), JSON record: protocol, pid, port, host, token, name, nonce, startedAt; stale-pid rejection |
| MCP bridge | `agent_mcp.dart`, `agent_mcp_bridge*.dart` | MCP stdio server (`initialize`, `tools/list`, `tools/call`); tools: `snapshot` (readOnly), `act` (destructive) with ack schemas + annotations |
| CLI command | `src/runner/agent_mcp_command.dart` | `AgentMcpCommand` (`mcp` subcommand, `--rendezvous-dir`, `--app-name`), exported from `package:artisanal/args.dart` |
| Opt-in point | `ProgramConfig.agent(AgentOptions(...))` | `ProgramOption` in `package:artisanal/tui.dart` surface; `AgentOptions` = name/allow/semantics/transport/actTimeout |
| Entrypoint | `package:artisanal/agent.dart` | Focused barrel for the whole surface (DTOs, registry, policy, runtime, transport, MCP) |
| Demos | `example/tui/agent_demo.dart`, `agent_chat_demo.dart`, `agent_counter_demo.dart` | Autonomous planner loop; scripted chat with tool-approval UX; minimal counter 
registered as agent component. All three are in `website/scripts/examples.json` |
| Website docs MCP | `website/tool/docs_mcp_server.dart` (+ smoke) | A *separate* MCP server exposing this site's docs as MCP resources/tools for AI assistants — not the app agent surface |

Web/wasm: transport and bridge have explicit unsupported stubs
(`agent_transport_stub.dart`, `agent_mcp_bridge_stub.dart`,
`agent_mcp_command_stub.dart` via conditional imports) — native only today.

## Proof (executed 2027-01-01, this machine)

1. **Unit/integration suites: 80/80 pass** — `agent_test`, `agent_policy_test`,
   `agent_program_test`, `agent_mcp_bridge_test`, `agent_transport_test`,
   `agent_demo_test`, `agent_chat_demo_test`, `agent_example_test`.
   The example test simulates a full agent session driving the running
   counter app through the MCP bridge in-process.
2. **Two-process E2E (real subprocesses, stdio JSON-RPC):**
   - App: `agent_counter_demo` main (agent name `artisanal-agent-counter`,
     allow = counter semantic/builtin actions only).
   - Bridge: `CommandRunner` + `AgentMcpCommand` (`mcp` subcommand).
   - `initialize` → `serverInfo artisanal-agent-mcp 0.7.0` + instructions.
   - `tools/list` → `snapshot` (readOnlyHint) + `act` (destructiveHint) with schemas.
   - `tools/call snapshot` → revision 1, `counter` state `{count: 0}`, `screenText "Counter: 0"`.
   - `tools/call act {steps:[{ref:counter, action:increment}]}` →
     `ok:true`, change recorded (`source: agent`), revision 2, `count: 1`.
   - `tools/call snapshot` → `count: 1` persisted. Policy, transport,
     rendezvous discovery, and TEA dispatch all exercised for real.
3. **Docs MCP smoke:** `dart run tool/docs_mcp_smoke.dart` →
   `11 responses, 3 tools, 35 doc resources`, exit 0.

## How to access / use it (the missing docs page, in one page)

**A. Make your app agent-addressable** (in-process, no bridge):

```dart
import 'package:artisanal/agent.dart';
import 'package:artisanal/tui.dart';

final semantics = AgentSemantics();
// register components + handlers (see agent_counter_demo._installSemantics)
await runProgram(model, options: [
  .agent(AgentOptions(
    name: 'my-app',
    semantics: semantics,
    allow: (ctx) => ctx.componentRef == 'counter', // deny-by-default otherwise
  )),
]);
```

Snapshot reads are always allowed but redacted (`hidden` omitted, `secret`
stripped). `act` requires explicit allow.

**B. Expose a running app to any MCP client** (the Vercel-style flow):

1. App runs with `.agent(...)` as above — it binds a loopback TCP port and
   writes its rendezvous file (token-protected) to the per-user agent dir.
2. Register the bridge in your CLI:

```dart
import 'package:artisanal/args.dart';
final runner = CommandRunner('my-app', 'My app')..addCommand(AgentMcpCommand());
await runner.run(args); // `my-app mcp [--rendezvous-dir DIR] [--app-name NAME]`
```

3. Point any MCP client (assistant config, inspector, test script) at that
   command over stdio; tools are `snapshot` and `act`
   (`act` arguments: `{"steps": [{"ref": "counter", "action": "increment"}]}`).
   The bridge discovers the rendezvous per call, so it can start before or
   after the app, and attaches by `--app-name` when several apps run.

**C. In-process only** (no transport): `AgentRegistry` + `AgentRuntime`
directly — used by the demos (`agent_demo` planner drives tools through
`AgentRuntime.act` Cmds with a preflight policy; `agent_chat_demo` adds
the approval-prompt UX).

## Core-runtime deep dive (scout-verified, tests 47/47 in agent/policy/program)

- Access needs **two imports**: `agent.dart` alone is insufficient —
  `Model`/`Program` come from `tui.dart`. Wiring: model owns
  `AgentSemantics`, `Program(model, options: [.agent(AgentOptions(name:,
semantics: model.semantics, allow: …))])`, then
  `program.agentRuntime!.snapshot()` / `.act(AgentActRequest(steps: …))`.
- **Registration sync is fully manual**: the model must re-register its
  `AgentComponentRegistration` on every update that changes exposed state;
  handlers must only `semantics.dispatch(Msg)` (never mutate). No widget
  auto-registration (upstream `createAgent(app)`/`agentTools` absent —
  deferred G3 in tui_catalog §2.8). This is the biggest ergonomics gap.
- Policy tests run on a fake microtask queue; the "timeout never replayed"
  test is near-trivial with a no-op enqueue. Real-Program coverage is in
  `agent_program_test` (9 tests, transport disabled): snapshot
  no-mutation, handler→update→Cmd execution, mid-batch refusal,
  key/text fallbacks, press builtin, concurrent serialization.
- No streaming/cancellation/async handlers (`AgentActionHandler` is sync;
  act timeout does not cancel the enqueued run — outcome unknown, never
  replayed, by design).
- Stale Phase-1 doc comments contradict shipped code
  (`agent_registry.dart:122,260`, `agent_dto.dart:113` claim actions/policy
  don't exist yet) — cleanup fodder.
- Error surface is inconsistent: exceptions (`AgentRuntimeUnavailable`,
  `AgentUnknownOutcome`, transport) vs bare-String `AgentResult.error`
  with no machine code in-process (wire protocol has codes).
- MCP `serverVersion` is hardcoded `0.7.0` (`agent_mcp.dart:78`) vs
  package version 0.6.0. `screenText` is manual-only (never scraped from
  the rendered buffer, never masked). Dual validation stacks (ack +
  Acanthis) coexist.
- Intent divergences are mostly recorded decisions in `tui_catalog.md`:
  loopback TCP + bearer rendezvous instead of upstream Unix socket (G4),
  no FocusTransaction — preflight-only policy (G2). Dart *extends*
  upstream with explicit policy-checked key/text fallbacks.

## Gaps (prioritized)

1. **No user documentation.** No page under `docs/` mentions
   `artisanal/agent.dart` or `AgentRegistry`; nothing in the sidebar
   (`website/lib/server/repo_docs.dart` has no agent entry). The counter
   demo's source is effectively the only manual. → Needs a docs page
   (components or guides) with the A/B flows above.
2. **No live site demos?** The three demos are in `examples.json`
   (`agent`, `agent-chat`, `agent-counter`) with tests, but agent
   semantics need a running program — worth verifying they render as
   live demos rather than static source on the site.
3. **Policy UX is callback-or-nothing.** `AgentAllow` is a bool function;
   the chat demo hand-rolls approval prompts on top. No built-in
   interactive approver for CLI apps using the bridge.
4. **Web/wasm unsupported** (explicit stubs) — fine today, but worth a
   documented statement since `ProgramConfig.agent` compiles everywhere.
5. **No streaming/partial results** in `act` batches: refusal stops a
   batch mid-way *without rollback* (documented in the tool description
   itself) — callers must handle partial application.
6. **Two different "MCP" surfaces share a name**: the app agent bridge
   (`mcp` command) vs the website docs server (`docs_mcp_server.dart`).
   Naming/docs should disambiguate (`app agent bridge` vs `docs MCP`).
7. Rendezvous token hygiene is good (0700/0600, redacted `toString`,
   pid-staleness, per-run nonce) but there is no revocation/expiry beyond
   process death — acceptable for loopback, worth one line in docs.

## Not verified here

- Real third-party MCP client (e.g. inspector/assistant) handshake beyond
  hand-written JSON-RPC — protocol surface used is standard
  (`initialize`/`tools/list`/`tools/call`, protocolVersion negotiation
  echoes client's), low risk.
- Windows behavior (POSIX perms paths guarded; CI covers ubuntu/windows
  for the package suites).
