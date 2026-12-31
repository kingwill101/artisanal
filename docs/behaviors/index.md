# Behaviors

These pages cover cross-cutting runtime and terminal behaviors that apply
across apps: motion, color adaptation, inline screen mode, and session replay.

- [Add animation](animation.md) — drive animations from the TEA message loop
  and respect reduced-motion preferences.
- [Adapt colors to the terminal](colorprofile.md) — detect color capability
  and downsample ANSI output for the current terminal.
- [Share the terminal screen](inline_tui.md) — render an inline TUI on the
  primary screen alongside normal shell output and scrollback.
- [Record and replay sessions](replay.md) — turn terminal event streams into
  repeatable sessions for debugging, demos, and performance checks.

For task-oriented walkthroughs, start with the [docs home](../docs_index.md) or
browse the guides in the sidebar.
