# Agents

Let an AI agent inspect and operate your app while it runs. Registered
components appear in a redacted snapshot; agent steps dispatch ordinary
messages through your normal `update` loop, subject to an allow policy.

Watch a script drive an app through that surface. It will:

1. Snapshot a counter-and-list app and print the registered components.
2. Increment the counter, add a list item, then clear the list — each time
   printing the new state.
3. Send one step the allow policy refuses. That step reports an error and
   changes nothing.

<ExampleEmbed category="tui" slug="driven" />

Now drive the registered counter yourself: press `+` and `-` and watch
`Counter:` change (each change also bumps `Commits:`, reported back through
a `Cmd.message`). Press `q` to quit.

<ExampleEmbed category="tui" slug="agent-counter" />

The full source of both demos is in the embed's Source view. The steps
below are everything the counter does to register itself; they are short
because the registry does the plumbing.

## Register a component

1. **Own an `AgentSemantics` and register the component with its state and
   action handlers.** A handler only dispatches a message; state still
   changes exclusively in `update`:

```dart
final registration = AgentComponentRegistration(
  ref: 'counter',
  kind: 'counter',
  label: 'Counter',
  state: <String, Object?>{'count': count},
  actions: const <String>['increment', 'decrement'],
  actionHandlers: <String, AgentActionHandler>{
    'increment': (args) {
      semantics.dispatch(IncrementCountMsg(_intArg(args, 'by', 1)));
      return const AgentChange(ref: 'counter', action: 'increment');
    },
    'decrement': (args) {
      semantics.dispatch(DecrementCountMsg(_intArg(args, 'by', 1)));
      return const AgentChange(ref: 'counter', action: 'decrement');
    },
  },
);
semantics.registry.register(registration); // or .update(...) on later passes
semantics.screenText = 'Counter: $count';
```

2. **Re-register whenever the state the snapshot shows changes.** The demo
   calls its sync method from the factory and from every count transition,
   so `snapshot().components.single.state` always reads the current count.
   It also wires the built-ins: `semantics.onFocus = (ref) => ref ==
   'counter'` and an `onPress` that dispatches the same increment message
   as the `+` key.

3. **Hand the adapter and an allow policy to the program.** Snapshot reads
   are allowed by default; every `act` step is denied unless `allow`
   approves it. The callback receives an `AgentPolicyContext` (dispatch
   kind, component ref/kind, action, args; secret values excluded):

```dart
await runProgram(
  model,
  options: [
    .agent(
      AgentOptions(
        name: 'counter',
        semantics: model.semantics,
        allow: (context) =>
            context.componentRef == 'counter' &&
            (context.kind == AgentRequestKind.semantic ||
                context.kind == AgentRequestKind.builtin),
        transport: const AgentTransportOptions(enabled: false),
      ),
    ),
  ],
);
```

## Snapshot and act

A running `Program` exposes `program.agentRuntime`. `snapshot()` returns an
`AgentSnapshot` (`revision`, `components`, `screenText`, `focusedRef`);
each `AgentComponent` carries `ref`, `kind`, `label`, `state`, and
`actions`. `act(AgentActRequest)` runs steps and returns an `AgentResult`
(`ok`, `error`, `changes`):

```dart
final runtime = program.agentRuntime!;
final before = await runtime.snapshot();
for (final c in before.components) {
  print('${c.ref} (${c.kind}): ${c.state}, actions: ${c.actions}');
}

final result = await runtime.act(
  AgentActRequest(
    steps: [
      AgentStep(ref: 'counter', action: 'increment', args: {'by': 2}),
    ],
  ),
);
print('ok: ${result.ok}, changes: ${result.changes.length}');
```

Each step names a `ref`, an `action`, and JSON-safe `args`. Execution stops
at the first refusal or failure and reports it in `result.error`; steps
that already ran are not rolled back, because commands are irreversible.
Each applied step also appears in `result.changes` as an `AgentChange`
(`ref`, `action`, `source`).

## Connect an external agent

By default the surface also opens a native loopback transport: TCP on
`127.0.0.1` with an ephemeral port, a private rendezvous file, and a per-run
bearer token. External clients send the same `snapshot`/`act` requests as
JSON lines; when the app is not running, connecting simply fails — there is
no separate server command. Disable the socket with
`AgentTransportOptions(enabled: false)` when you only drive the runtime
in-process, for example in tests (as the excerpt above does).

From the repo root:

```sh
dart run pkgs/artisanal/example/tui/agent_counter_demo.dart  # press + / -, q quits
dart run pkgs/artisanal/example/tui/driven_demo.dart         # scripted driver, prints each cycle
dart run pkgs/artisanal/example/tui/agent_demo.dart          # planner loop over the same runtime
```
