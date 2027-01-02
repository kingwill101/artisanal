# Feedback and status

Put feedback next to the thing it describes. A badge can identify an
offline service, an alert can explain what stopped working, and a status
line can keep the rest of the screen usable while a retry runs.

## Label a state

Use `Badge('Draft')` for a short label or count next to an item. Adjust
`paddingLeft` and `paddingRight` independently when aligning several
labels. Keep the meaning in the text so it survives a change of theme.

Use `ConnectionBadge` for a service. Give it a `label`, a `ConnectionStatus`
and optional `detail` such as the last successful sync time. The status
drives the color of the marker. Distinguish `offline` (unreachable) from
`disabled` (intentionally off) and `unknown` (not checked yet). Use
`degraded` when the service still works with limitations.

## Explain a problem or confirm an action

Use `AlertBox` for a message that should stay visible until the situation
changes. Give it a `title`, a `message` or custom `child`, and optional
`actions` such as Retry. Choose an `AlertVariant` of `info`, `success`,
`warning`, `error` or `neutral` to match the outcome.

`Toast` uses the same content and variants with a rounded border. Use it
for a brief confirmation. It doesn't schedule its own removal or insert
itself into an overlay. The parent decides where it appears and when to
remove it.

Press **Enter** to simulate a reconnect. The badge and message change
together. Press **Enter** again to dismiss the confirmation without
disconnecting.

```dart run widget=buildDemo id=feedback_reconnect
import 'package:artisanal_widgets/app.dart';
import 'package:artisanal_widgets/widgets.dart';

class SyncPanel extends StatefulWidget {
  @override
  State<SyncPanel> createState() => _SyncPanelState();
}

class _SyncPanelState extends State<SyncPanel> {
  bool online = false;
  bool confirmed = false;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      ConnectionBadge(
        label: 'Cloud storage',
        status: online ? ConnectionStatus.connected : ConnectionStatus.offline,
        detail: online ? 'Connected' : 'Offline',
      ),
      Button(
        autofocus: true,
        label: online ? 'Dismiss' : 'Reconnect',
        enabled: !confirmed,
        onPressed: () {
          setState(() {
            if (online) {
              confirmed = true;
            } else {
              online = true;
            }
          });
          return null;
        },
      ),
      if (!online)
        AlertBox(
          variant: AlertVariant.warning,
          message: 'Changes are saved locally. Reconnect to sync.',
        )
      else if (!confirmed)
        Toast(variant: AlertVariant.success, message: 'Sync resumed.'),
    ],
  );
}

ArtisanalApp buildDemo() => ArtisanalApp(home: SyncPanel());

Future<void> main() async {
  await runWidgetApp(buildDemo());
}
```

## Add a hint on hover

Wrap the relevant widget in `Tooltip(message: '…', child: …)`. By default
the message appears on pointer entry and disappears on exit. Set `position`
to `TooltipPosition.below` when the target is near the top of a panel.
With an `Overlay` ancestor the hint floats above the layout; otherwise it
takes space inline.

For keyboard users, drive `show` from focus or a help toggle. Leave
essential instructions visible outside the tooltip, especially in
terminals without mouse reporting.

## Show work in progress

If the total is known, divide completed work by the total and pass a
fraction from `0.0` to `1.0`. If the total is unknown, show activity
without inventing a percentage.

| Widget | What to pass | What the user sees |
| --- | --- | --- |
| `ProgressIndicator` | Required `value`, optional `progressStyle`, `showLabel` and `labelFormat` | A customizable bar, useful when the exact percentage or count matters. |
| `LinearProgressIndicator` | A fraction, or omit `value` while waiting | A filled track or a moving chunk for indeterminate work. |
| `CircularProgressIndicator` | A fraction, or omit `value` | A compact circle filled in quarter steps, or a spinning arc. |
| `SpinnerIndicator` | Optional `frames` and `interval`; set `active: false` to pause | An animation for ongoing work, with no implied completion estimate. |

Press **Enter** to finish one file at a time. The count, circle and bar
all use the same completed-file count. Once the batch finishes, the button
starts a new batch.

```dart run widget=buildDemo id=feedback_batch_progress
import 'package:artisanal_widgets/app.dart';
import 'package:artisanal_widgets/widgets.dart';

class Batch extends StatefulWidget {
  @override
  State<Batch> createState() => _BatchState();
}

class _BatchState extends State<Batch> {
  static const total = 4;
  int done = 0;

  @override
  Widget build(BuildContext context) {
    final fraction = done / total;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(gap: 1, children: [
          CircularProgressIndicator(value: fraction),
          Text('$done of $total files copied'),
        ]),
        ProgressIndicator(value: fraction, width: 20, showLabel: true),
        Button(
          autofocus: true,
          label: done == total ? 'New batch' : 'Copy next file',
          onPressed: () {
            setState(() => done = done == total ? 0 : done + 1);
            return null;
          },
        ),
      ],
    );
  }
}

ArtisanalApp buildDemo() => ArtisanalApp(home: Batch());

Future<void> main() async {
  await runWidgetApp(buildDemo());
}
```

Use **+** and **-** to change the bars below. Watch how the spinners
continue independently of the measured progress.

<ExampleEmbed category="widgets" slug="progress-spinner" />

For a workflow with named stages, use `StepIndicator` instead of dividing
by the number of stages. A long upload and a quick validation rarely take
equal time. Give each `StepItem` a `label`, optional `description` and
`StepStatus` of `pending`, `active`, `completed`, `error` or `skipped`.
This lets users see which stage failed and which never ran.

## Summarize a measurement

Use `MetricDisplay` for a single reading rather than completion toward a
goal. For example, `MetricDisplay(label: 'Latency', value: '82', unit: 'ms',
trend: MetricTrend.down)` shows both the current measurement and its
direction. Format the value as a string and compare samples in the parent.
Use `MetricTrend.flat` for no change and omit `trend` when there is no
previous sample. A rising value isn't always good: latency and throughput
have opposite interpretations.

Use **+** and **-** to adjust CPU usage and **[** and **]** to adjust
memory. Watch the trend markers change as each value crosses a threshold.

<ExampleEmbed category="widgets" slug="metric_display" />

## Build a footer or status panel

Choose the container by the shape of the information:

- **`StatusBar`** lays out a row of widgets. Put shortcut hints in `items`,
  a mode badge in `leading` and a short summary in `trailing`. Use `gap`
  or `separator` to keep adjacent hints legible.
- **`StatusLine`** divides the line into `left`, `center` and `right`
  lists of typed `StatusItem`s. Try `StatusItem.text('INSERT')` on the
  left, `StatusItem.progress(3, 8)` in the center and
  `StatusItem.keyHint('Esc', 'Cancel')` on the right. A hint displays a
  binding; it doesn't register one. Use `StatusItem.widget` for a custom
  widget or `StatusItem.spinner(frameIndex)` if you already track frames.
- **`StatusSection`** groups several rows under a `title` in a sidebar.
  Pass connection badges as `items` and an `emptyLabel` for an empty list.
  Supply `onToggle` and rebuild with the opposite `expanded` value to
  make the header collapsible. Without a callback the section is static.
- **`ProgramStatusBar`** summarizes OSC 7501 program status records. Pass
  exactly one of `store` (a `ProgramStatusStore` read on each build) or
  `presentation` (a `ProgramStatusPresentation` snapshot). Rebuild when
  records change. An empty set renders nothing; narrow panes prioritize
  the state and percentage over descriptive text.

Compare the left, center and right regions below. Try a narrower terminal
to see how much room remains for the middle items.

<ExampleEmbed category="widgets" slug="status_line" />
