/// Stable chart widget entrypoint for terminal UIs.
///
/// Import this library when you want the supported chart widget surface
/// without reaching for the broader experimental compatibility entrypoint.
///
/// ```dart
/// import 'package:artisanal_widgets/charting.dart' as w;
/// ```
///
///
/// {@category Charts}
library;

export 'widgets.dart';
export 'src/widgets/charting/chart_models.dart';
export 'src/widgets/charting/chart_renderers.dart';

export 'package:artisanal/charting.dart'
    show ChartLegendEntry, ChartRamp, ChartPainter, BrailleCanvas;
