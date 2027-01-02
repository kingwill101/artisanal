# Let an agent drive your app


Give `Program` an `agent` option and an AI agent can use the app while it
runs in the terminal, through the same `snapshot` and `act` calls a script
would make:

```dart run model=FilesModel id=files_agent
import 'package:artisanal/tui.dart';

class FilesModel implements Model {
  const FilesModel();

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    return switch (msg) {
      KeyMsg(key: Key(type: KeyType.runes, runes: [0x71])) => (this, Cmd.quit()),
      _ => (this, null),
    };
  }

  @override
  String view() => 'Files\n';
}

Future<void> main() async {
  final program = Program(
    const FilesModel(),
    options: [
      .agent(
        AgentOptions(
          name: 'files',
          allow: (context) => context.componentRef != 'dialog',
          transport: const AgentTransportOptions(enabled: false),
        ),
      ),
    ],
  );
  await program.run();
}
```

That snippet compiles but does not register any components, so the snapshot
is empty. A real app registers its components with an `AgentSemantics`
adapter, as the [driven demo](../../pkgs/artisanal/example/tui/driven_demo.dart)
does: the adapter decides which components appear in the snapshot, and which
named actions each one accepts.

## Snapshot and act

Once the surface is configured, `program.agentRuntime` is the in-process
handle. `snapshot()` lists every registered component with its state and
actions, plus the screen as text. `act(...)` runs steps through those
actions — or through explicit key/text fallback steps — and returns the
result:

```dart
final runtime = program.agentRuntime!;
final before = await runtime.snapshot();
final result = await runtime.act(
  AgentActRequest(
    steps: [AgentStep(ref: 'list', action: 'clear')],
  ),
);
print('${before.components.length} components, ${result.outcome}');
```

Each step names a component `ref`, an `action`, and optional JSON-safe
`args`. Execution stops at the first refusal or failure; steps that already
ran are not rolled back, because TEA commands are irreversible.

## Decide what an agent may do

Snapshot reads are allowed by default. Every `act` step is denied unless the
`allow` callback in `AgentOptions` returns `true` for it. The callback
receives an `AgentPolicyContext`: the dispatch kind (`semantic`, `builtin`,
key fallback, or text fallback), the component ref and kind, the action
name, and the step's arguments. Secret values are never included, and the
context's `toString()` omits argument values so logs cannot leak them.

```dart
bool allowStep(AgentPolicyContext context) {
  if (context.kind != AgentRequestKind.semantic) return false;
  return switch (context.action) {
    'increment' || 'decrement' => context.componentRef == 'counter',
    'add' || 'clear' => context.componentRef == 'list',
    _ => false,
  };
}
```

This is the same shape the driven demo uses: its script includes one step
the policy refuses, and the refusal surfaces in the `act` result instead of
the driver bypassing the policy.

## Over the wire

By default the agent surface also opens a native loopback transport: it
binds `127.0.0.1` on an ephemeral port, writes a private rendezvous file,
and requires a per-run bearer token. External MCP-style clients connect
there and send the same `snapshot` and `act` requests as JSON lines. When
the app is not running, a client call simply fails to connect — there is no
separate server command to start, unlike the upstream `files mcp` subcommand
pattern. Disable the socket with
`AgentTransportOptions(enabled: false)` when you only drive the runtime
in-process, for example in tests.

Snapshots are redacted by the registry: values a component marks sensitive
never appear, so an agent sees the shape of the app without its secrets. The
app's own screen is unchanged.

## Try it

- [driven_demo.dart](../../pkgs/artisanal/example/tui/driven_demo.dart) — a
  deterministic script drives a counter and list through `snapshot`/`act`,
  including one refused step.
- [agent_demo.dart](../../pkgs/artisanal/example/tui/agent_demo.dart) — an
  autonomous planner loop whose tool calls go through the same runtime and
  policy.
- [agent_chat_demo.dart](../../pkgs/artisanal/example/tui/agent_chat_demo.dart)
  — the chat front-end for the same surface, with per-call approval prompts.
