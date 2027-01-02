# Components

When several controls share a screen, decide which state they share and
which control gets the next key. In this deployment browser, the project,
environment and filter all determine which rows appear in the table.

1. Click **Preview**. Branch names replace `main` in the table.
2. Click the filter below the tabs and type `fix`. Only matching deployments remain.
3. Click the first result and press **Enter**. Press **↓**:
   the selection moves to **Redeploy** inside the dialog. **Esc** closes it.

<ExampleEmbed category="tui" slug="components" />

The demo draws all five controls in one model and resets after eight idle
seconds. To reuse controls in your own app, choose **bubbles** if your
model assembles the screen as text, or **widgets** if you want a tree of
controls that handles layout and focus.

## Bubbles

An interactive bubble handles messages and renders its part of the screen
as a string. Here the parent handles **Enter** and delegates editing to
`TextInputModel`. Type a name, press **Enter**, then edit the name again.
The greeting keeps the last submitted value until you press **Enter** again.

```dart run model=NameModel id=bubbles_demo
import 'package:artisanal/bubbles.dart' show TextInputModel;
import 'package:artisanal/tui.dart';

class NameModel implements Model {
  var input = TextInputModel(prompt: 'Name: ', placeholder: 'Ada');
  String greeting = '';

  @override
  Cmd? init() => input.focus();

  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg is KeyMsg) {
      if (msg.key.isRelease) return (this, null);
      if (msg.key.type == KeyType.escape) return (this, Cmd.quit());
      if (msg.key.type == KeyType.enter) {
        greeting = input.value.isEmpty ? 'Enter a name.' : 'Hello, ${input.value}!';
        return (this, null);
      }
    }
    final (next, cmd) = input.update(msg);
    input = next;
    return (this, cmd);
  }

  @override
  String view() => '${input.view()}\n$greeting\nEnter submits · Esc quits\n';
}

Future<void> main() async {
  await runProgram(NameModel(), options: [.bracketedPaste()]);
}
```

Keep the command from `focus()` and `update()` as well as the updated
input. The field uses commands for work such as blinking the cursor.

| Task | Bubble |
| --- | --- |
| Edit one or many lines | `TextInputModel`, `TextAreaModel` |
| Pick one or several values | `SelectModel<T>`, `MultiSelectModel<T>` |
| Browse records | `ListModel`, `TableModel`, `TreeModel` |
| Show progress or scroll output | `SpinnerModel`, `ProgressModel`, `ViewportModel` |
| Collect and validate answers | `FormModel`, `WizardModel` |
| Display shortcuts | `HelpModel` with a [key map](keybindings.md) |

## Widgets

Use `package:artisanal_widgets/widgets.dart` to build a screen from
`Row`, `Column` and other layout widgets. For example, put a `TextField`
above a `DataTable` and rebuild the table from the filtered rows.
The [widget guide](../guides/widgets.md) covers controllers, callbacks
and layout.

## The state contract

Keep shared state in the parent. In the deployment browser, changing the
filter clears the selected row because that deployment may no longer be
visible. The table only needs the matching rows and the current selection.

- With a bubble, read the updated model's `value` or `selectedRow` after
  forwarding a message.
- With a widget such as `Checkbox` or `Slider`, pass the current `value`
  and store the new value in `setState` inside `onChanged`. The next
  build reads that value.

## Focus

In a model, route keys to the open dialog first, then to the active pane.
In the demo, **q** types a letter in the filter but quits in the project
list. In a widget tree, `FocusScope` and `FocusController` manage the
active control. See [Input](input.md#focus) for keyboard traversal.

## Theme and per-instance styles

Set `theme` and `darkTheme` on `ArtisanalApp` for app-wide widget colors.
For a bubble, use its own styles to distinguish states such as a selected
row, or apply a `Style` to the entire `view()` string to add a border.
See [Customizing](../guides/customizing.md) for examples.
