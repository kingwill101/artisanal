# Input and key bindings

Bind more than one key to the same action and show shortcuts only when they work.

Click the counter and press **↑** or **k** to add one. Press **↓** or **j**
to subtract. At zero, the counter disables both shortcuts for subtraction.

<ExampleEmbed embedded="true" category="tui" slug="bindings" />

## Bind keys to actions

Open **Source** to see how the counter handles input in `update`. Each
`KeyBinding.withHelp` takes a list of accepted keys, a short label and a
description. The label is for display. Changing it alone won’t change the keys.

- Use `binding.matches(msg)` for a `KeyMsg`. Check `msg.key.isRelease` first
  if an action should only run on a press or repeat.
- Set `binding.enabled = false` to stop matching without losing the assigned
  keys. Filter the help line by the same flag.
- Return `Cmd.quit()` to exit. In a text editor, let the focused field handle
  printable keys first so typing a word containing **q** won’t close the app.

## Inspect an input event

Focus the preview and try **Enter**, **Tab**, an arrow and a letter.
Compare the key name with the modifiers. A browser or terminal may reserve
a shortcut before the app receives it.

<ExampleEmbed category="tui" slug="uv-input" />

| Action | Binding strings |
| --- | --- |
| Move up | `'up'`, `'k'` |
| Accept | `'enter'` |
| Cancel | `'esc'` |
| Toggle | `'space'` |
| Quit | `'q'`, `'ctrl+c'` |

## Pointer input and paste

Use `.mouseCellMotion()` for dragging or `.mouseAllMotion()` when hovering
should also change the view. In [Fluid](/docs/examples/tui/fluid), moving
the pointer stirs the ink without holding a button. Each `MouseMsg` reports
a column and row starting at zero. Subtract the header height before mapping
the row into the drawing area.

Enable `.bracketedPaste()` when users can paste text. On terminals that
support it, handle the pasted text as a unit so pasted letters don’t trigger
single-key shortcuts.

See [the update loop](../guides/tui.md) for how input and commands fit together.
