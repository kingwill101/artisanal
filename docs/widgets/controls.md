# Buttons, choices and settings

Use a button to **do something** and a selection control to **remember a
choice**. For the latter, keep the accepted value in the parent. The control
proposes a change, `setState` records it, and the next build gives the same
value to the control and its preview.

## Trigger an action

Give `Button` a string `label` or a widget `child`. Set `onPressed` to run
the action; a null callback or `enabled: false` disables it. Choose a
`ButtonSize` for the available space and a `ButtonVariant` for emphasis.
For example, reserve `ButtonVariant.danger` for a destructive action.

| Widget | When to use it |
| --- | --- |
| `ElevatedButton`, `FilledButton` | Both use the primary variant in the terminal. Pass `child: Text('Save')` for the main action. |
| `FilledButton.tonal` | Give a secondary action a filled background without competing with Save. |
| `OutlinedButton` | Keep an alternative like Preview visible with a border but no fill. |
| `TextButton` | Use the borderless ghost variant for a quiet action like Cancel. |
| `IconButton` | Supply an `icon` widget instead of a label in a compact toolbar. Keep the meaning clear with a nearby hint. |
| `ActionButton` | In a prompt footer, drive `isSelected` from the highlighted choice, `isDisabled` from availability and `onTap` from the action. |

Compare the same actions at different sizes and look for the difference
between a disabled button and a focused one.

<ExampleEmbed category="widgets" slug="buttons" />

## Represent tags and filters

Use `Chip(label: Text('urgent'))` for a tag. Add an `avatar` for context
or `onDeleted` to let the user remove it from the parent collection.
Choose a more specific chip when the label itself is interactive:

- `ActionChip` runs `onPressed` once, for example to apply a suggested search.
- `ChoiceChip` represents one of several alternatives. Store one ID and
  derive each chip's `selected` from it. Ignore a `false` proposal in
  `onSelected` if exactly one choice must stay selected.
- `FilterChip` represents an independent condition. Keep one boolean per
  filter or a set of selected IDs. `showCheckmark` controls the selection mark.
- `InputChip` represents an entered token such as a recipient. Use `onDeleted`
  to remove it and `onSelected` to select it for editing. If you want a press
  action instead, supply `onPressed` without `onSelected`.

Click **Failed only** to hide successful builds, then click **Reset**
to bring them back. Both controls update the same boolean. Returning `null`
means the callback has no further command to run.

```dart run widget=buildDemo id=controls_queue_filter
import 'package:artisanal_widgets/app.dart';
import 'package:artisanal_widgets/widgets.dart';

class QueueFilter extends StatefulWidget {
  @override
  State<QueueFilter> createState() => _QueueFilterState();
}

class _QueueFilterState extends State<QueueFilter> {
  bool failedOnly = false;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      FilterChip(
        label: Text('Failed only'),
        autofocus: true,
        selected: failedOnly,
        onSelected: (next) {
          setState(() => failedOnly = next);
          return null;
        },
      ),
      Button(
        label: 'Reset',
        variant: ButtonVariant.outline,
        onPressed: () {
          setState(() => failedOnly = false);
          return null;
        },
      ),
      if (!failedOnly) Text('Build: passed'),
      Text('Deploy: failed'),
    ],
  );
}

ArtisanalApp buildDemo() => ArtisanalApp(home: QueueFilter());

Future<void> main() async {
  await runWidgetApp(buildDemo());
}
```

## Choose one option or several

`Checkbox` and `Switch` both take a boolean `value`, an optional widget
`label` and `onChanged`. Use checkboxes to collect independent choices
before an action, such as files to export. Use a switch for a setting that
takes effect immediately, such as live refresh.

For mutually exclusive choices, give each `Radio<T>` a different `value`
and the same `groupValue`. Store the value delivered to `onChanged` as the
new group value. The parent enforces exclusivity, not the row layout.

Use `CheckboxListTile`, `SwitchListTile` or `RadioListTile<T>` when the
whole row should activate the control. Replace `label` with `title`, add a
`subtitle` to explain consequences, and use `controlAffinity` to put the
control before or after the text. The tile's `selected` highlight is
separate from the control's value.

Toggle several checkboxes, then change a radio choice. Notice which
previous selections survive.

<ExampleEmbed category="widgets" slug="inputs" />

## Set a number or interval

Use `Slider` for one `double`, such as a volume level. Set `min`, `max`
and `divisions` to define the scale: 10 divisions from 0 to 100 give
11 positions, 10 units apart. `width` sets the track length in cells,
not the number of steps. Use `format` to show units.

Use `RangeSlider` when both bounds matter. Store the `RangeValues` pair
from `onChanged` together so the preview always uses the same interval
as the track.

Press **s** for the start or **e** for the end, then use the arrow keys
or drag a thumb. Try moving the start past the end.

```dart run widget=buildDemo id=controls_price_range
import 'package:artisanal_widgets/app.dart';
import 'package:artisanal_widgets/widgets.dart';

class PriceRange extends StatefulWidget {
  @override
  State<PriceRange> createState() => _PriceRangeState();
}

class _PriceRangeState extends State<PriceRange> {
  RangeValues prices = const RangeValues(20, 60);

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('Price: ${prices.start.round()} to ${prices.end.round()} USD'),
      RangeSlider(
        autofocus: true,
        values: prices,
        min: 0,
        max: 100,
        divisions: 10,
        onChanged: (next) {
          setState(() => prices = next);
          return null;
        },
      ),
      Text('s: start   e: end   arrows: adjust'),
    ],
  );
}

ArtisanalApp buildDemo() => ArtisanalApp(home: PriceRange());

Future<void> main() async {
  await runWidgetApp(buildDemo());
}
```

## Cycle through values or open a menu

`Select<T>` fits a short list into one button. Supply `options` such as
`SelectOption(label: 'Daily', value: 24)` and store the `onChanged` value.
Activation cycles through enabled options; the arrows move in either
direction. A null value displays the first enabled option by default.
Set `selectFirstWhenNull: false` to display a `placeholder` instead.

`DropdownButton<T>` uses the same cycling behavior, **not a popup**.
Use it when you have `DropdownMenuItem<T>` entries and want a `hint`
for a null selection or a `disabledHint` when unavailable. Each item
has a `value` and a `child`. The button displays the item's explicit
`label`, otherwise the text of a `Text` child, otherwise the value as
a string. Supply `label` for a complex child.

Choose `PopupMenuButton<T>` when people need to see all the commands
before choosing. Give it `items` of type `PopupMenuItem<T>`, use
`CheckedPopupMenuItem<T>` to mark an active setting and separate groups
with `PopupMenuDivider<T>`. Handle the chosen value in `onSelected` and
use `onCanceled` for dismissal without a choice.

Put the button inside an `Overlay` so the menu floats over the content
instead of moving it. Click **File**, use the arrow keys to highlight
**Save**, then press **Enter**. Reopen the menu and press **Esc** to see
how cancellation differs from selection.

```dart run widget=buildDemo id=controls_file_menu
import 'package:artisanal_widgets/app.dart';
import 'package:artisanal_widgets/widgets.dart';

class FileMenu extends StatefulWidget {
  @override
  State<FileMenu> createState() => _FileMenuState();
}

class _FileMenuState extends State<FileMenu> {
  String status = 'Choose a command';

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      PopupMenuButton<String>(
        child: Text('File'),
        items: [
          PopupMenuItem(value: 'open', child: Text('Open')),
          PopupMenuItem(value: 'save', child: Text('Save')),
        ],
        onSelected: (command) {
          setState(() => status = 'Selected: $command');
          return null;
        },
        onCanceled: () {
          setState(() => status = 'Menu canceled');
          return null;
        },
      ),
      Text(status),
    ],
  );
}

ArtisanalApp buildDemo() => ArtisanalApp(
  home: Overlay(initialEntries: [OverlayEntry(builder: (_) => FileMenu())]),
);

Future<void> main() async {
  await runWidgetApp(buildDemo());
}
```

## Edit a searchable settings list

Use `SettingsList<T>` instead of building a long column of controls when
people need to search settings and adjust them in place. Give each
`SettingsListItem<T>` a stable `id`, a readable `label` and the current
display `value`. Add `searchTerms` for synonyms and a `disabledReason`
when a setting is unavailable.

For a setting like tab width, handle `onAdjust(id, direction)` and use `canDecrease`
and `canIncrease` to stop at the bounds. For a command like Restore
defaults, set `activation: SettingsListActivation.action` and handle
`onActivate`. Use `SettingsListActivation.none` for informational rows.
The host saves the change and rebuilds the items with the accepted value.
Return `SettingsListResult.rejected('…')` with a reason if saving fails;
the list does not apply changes optimistically.
