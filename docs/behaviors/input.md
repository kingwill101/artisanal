# Input and key bindings

Click the counter, then press **↑** or **k**. Both keys add one. Once the
count is positive, **↓** and **j** appear in the help line. Subtract until
you reach zero and try pressing **j** again.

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

<ExampleEmbed embedded="true" category="tui" slug="uv-input" />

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
