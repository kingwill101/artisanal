# Components


Artisanal has two component families, and choosing between them is the
first decision: **bubbles** are string-rendered models for the TEA loop
(`package:artisanal/bubbles.dart`), and **widgets** are element-tree
components for the widget framework
(`package:artisanal_widgets/widgets.dart`). Both run on the same `Program`
runtime; see [How Artisanal fits together](architecture.md).

```dart run main id=bubbles_demo
import 'package:artisanal/bubbles.dart';

void main() {
  final input = TextInputModel(prompt: '> ', placeholder: 'Name');
  final spinner = SpinnerModel(spinner: Spinners.dot);
  print(input.view());
  print(spinner.view());
}
```

## Bubbles

A bubble is a `Model` (usually a `ViewComponent`) that renders a `String`.
You own one, forward messages to it in `update`, and read its state out:

| Bubble            | What it does                                                                 |
| ----------------- | ---------------------------------------------------------------------------- |
| `TextInputModel`  | One line of text, placeholder, echo modes (normal/password/none)             |
| `ListModel`       | Picks one item; arrows, paging, typeahead filter (`showFilter`)              |
| `SelectModel<T>` / `MultiSelectModel<T>` | Pick one or several values from `items`                          |
| `ConfirmModel`    | Yes/no prompt with a default                                                 |
| `SpinnerModel`    | Animated spinner; presets in `Spinners` (`dot`, `line`, `pulse`, `globe`, …) |
| `ViewportModel`   | Scrollable window over lines, with `stickToEnd` follow-tail                  |
| `PaginatorModel`  | Page dots or arabic page numbers                                             |
| `FilePickerModel` | Directory browser with allowed extensions                                    |
| `TableModel`      | Rows and columns with a help view                                            |
| `FormModel`       | Labeled fields (text, textarea, select, confirm steps) with validation       |
| `WizardModel`     | A sequence of prompt steps; answers land in `wizard.answers`                 |
| `HelpModel`       | Renders a `KeyMap`'s short or full help — see [Keybindings](keybindings.md)  |

There are no `Root`/`Content`/`Item` parts and no rect-taking draw calls:
a bubble receives no rect because it renders a string, and its size comes
from constructor parameters such as `width:`/`height:` and from the area
your model places the string in. Placement is layout — `FrameView` targets
or widget rows/columns — not a component prop.

## Widgets

A widget is a `StatelessWidget`/`StatefulWidget` (or a raw `Widget`) in an
element tree, laid out under parent constraints and painted cell by cell:

| Widget             | What it does                                                            |
| ------------------ | ----------------------------------------------------------------------- |
| `TextField` / `TextArea` / `TextEditor` / `CodeEditor` | Text editing surfaces with controllers, history, and mouse selection |
| `Checkbox`, `Radio<T>`, `Switch`, `Slider` | Settings controls; `onChanged` returns a `Cmd?`             |
| `Select<T>`, `DropdownButton<T>` | One choice from a list, opened below the field              |
| `Tabs`             | A tab strip; `index` + `onChanged` selects the open tab                 |
| `DataTable`        | Aligned rows and columns                                                |
| `TreeView<T>`      | Nested nodes; Right expands, Left collapses                             |
| `Dialog`, `DialogAlert`, `DialogConfirm` | A box over everything else; focus and keys stay inside      |
| `ScrollArea`, `Scrollbar` | Content taller than its view, with wheel scrolling           |
| `ListView` family, `GridView` | Scrollable item lists                                        |

The [widget guide](../guides/widgets.md) is the reference for these;
[Customizing](../guides/customizing.md) covers changing how each one looks.

## The state contract, honestly

Upstream components share one contract — a controlled prop, an uncontrolled
default, and an `onValueChange(value, details)` callback whose `details`
can cancel the change. Artisanal components do **not** share that contract,
and pretending otherwise would invent API. Instead:

- **Bubbles are state objects you forward to.** `update(msg)` returns
  `(nextBubble, Cmd?)`; you keep the new bubble and read `value`,
  `selectedItem`, or `answers` off it. There is no controlled/uncontrolled
  duality and no change-capable details object — filtering a list by a
  query is your `update` calling the bubble's own filter input, and
  cancelling a change is simply not storing the new bubble.
- **Widgets are controlled by construction.** `Checkbox(value:,
  onChanged:)` and `Slider(value:, onChanged:)` take the current value as a
  prop and report the requested next value through a `ValueCmdCallback`
  (`Cmd? Function(value)`); your `State` stores it with `setState`. If you
  do not store it, the next build shows the old value — the same consequence
  as a controlled prop, without a default-value twin. A `disabled`/
  `enabled: false` control takes no keys or clicks and Tab skips it.

Multiple selection exists where the model owns it: `MultiSelectModel`
returns the checked set, and a widget list keeps its checked values in your
`State`. There is no `selectedValues`/`onSelectedValuesChange` pair and no
Shift-range selection contract to reuse.

## Focus

Widgets participate in a `FocusController` (scoped by `FocusScope`): a
focusable control registers a `focusId`, Tab order follows registration,
and `enabled: false` removes a control from it. The first focusable drawn
in a scope is the natural landing spot, so draw the field that should own
the keyboard before a scroll view beside it — the same trap as upstream,
with the same escape hatch (keep the scroll view out of focus so the wheel
still scrolls it while keys stay on the field). TEA models have no focus
registry; routing is whichever child `update` forwards to, and `KeymapHub`
surfaces layer named actions over that routing.

## Theme and per-instance styles

Widget themes are `Theme` objects with semantic roles (`primary`,
`success`, `error`, `muted`, surface and editor tokens, text styles); set
one app-wide with `ArtisanalApp(theme:, darkTheme:)` and override per
instance by styling the widget (`style:`, `color:`, container decoration)
or by wrapping it. Bubbles have no theme prop — they render strings, so
their look is the `Style` you apply around the result or a custom delegate
(see [Customizing](../guides/customizing.md)). There is no glyphs or
spacing table shared across components; `Slider`'s track characters are
the notable exception.
