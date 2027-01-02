# Chart widgets

Use a chart when the shape of the data matters. Keep the number next to
it when the exact value matters too. Import `charting.dart` for the chart
widgets and the regular layout widgets they sit inside.

## Compare two trends

Both queues peak at the same time. Which one needs attention? The two
`SparklineChart` widgets use the same bounds, so the height of a bar
means the same thing in both rows.

```dart run widget=buildDemo id=queues
import 'package:artisanal_widgets/app.dart';
import 'package:artisanal_widgets/charting.dart';

ArtisanalApp buildDemo() {
  Widget queue(String name, List<double> samples) => Row(children: [
    SizedBox(width: 8, child: Text(name)),
    SparklineChart(
      values: samples, width: 8, height: 1, minValue: 0, maxValue: 40,
    ),
    Text('  ${samples.last.toInt()}'),
  ]);
  return ArtisanalApp(home: Column(children: [
    queue('Images', [4, 9, 15, 22, 40, 37, 32, 29]),
    queue('Mail', [2, 3, 6, 7, 12, 9, 6, 3]),
  ]));
}

Future<void> main() async => runWidgetApp(buildDemo());
```

For a longer history, press **2** in the showcase to see the line chart.
Press **r** to replace its readings. Then press **3** to compare categories
or **4** to look for clusters.

<ExampleEmbed category="widgets" slug="charting" />

## Choose a chart

| Question | Widget | How to supply the data |
| --- | --- | --- |
| When did latency spike? | `LineChart` | Pass ordered samples as `values`. Use `series` for several lines. |
| Which queue has the most jobs? | `BarChart` | Pair `values` with `xLabels`. For several series, group bars to compare or stack them to show totals. |
| Which hours are busiest? | `HeatmapChart` | Pass a grid of values from 0 to 1. Use one scale across the grid so colors stay comparable. |
| What fraction of jobs failed? | `PieChart` | Supply one value per slice. Use counts for mutually exclusive outcomes. |
| How has the mix changed? | `RibbonChart` | Supply a series per category. Set `normalizeTotals: false` when total volume matters as well as share. |

Give a chart a bounded area. For example, a one-row sparkline can sit
beside a label, while a line chart can take the remaining height in
`Expanded`. For live readings, give `ChartBuilder` a `ChartModel` and
assign a new list to `model.values` when a batch arrives. The builder
receives the updated model.

## Trace a request

When order matters more than magnitude, draw the messages instead.
`SequenceDiagramChart` reads Mermaid sequence syntax. Follow the solid
arrows to the worker, then the dashed replies back to the client.

```dart run widget=buildDemo id=request
import 'package:artisanal_widgets/app.dart';
import 'package:artisanal_widgets/charting.dart';

ArtisanalApp buildDemo() => ArtisanalApp(
  home: SequenceDiagramChart(mermaid: '''
sequenceDiagram
  Client->>Queue: Submit job
  Queue->>Worker: Run
  Worker-->>Queue: Done
  Queue-->>Client: Result
'''),
);

Future<void> main() async => runWidgetApp(buildDemo());
```

For a visualization the built-ins cannot express, pass a `ChartPainter`
to `CustomChart` and draw into its cell canvas. See the
[charting guide](../components/charting.md) for lower-level drawing tools.
