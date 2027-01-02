/// Testing utilities for TUI widgets.
///
/// Provides [WidgetTester] for mounting widgets, sending input events,
/// and asserting on rendered output — similar to Flutter's widget testing.
///
/// ```dart
/// import 'package:artisanal_widgets/widgets.dart';
/// import 'package:artisanal_widgets/testing.dart';
///
/// void main() {
///   testWidgets('counter increments on tap', (tester) {
///     tester.pumpWidget(MyCounterWidget());
///     expect(tester.find.text('count: 0'), isTrue);
///
///     tester.tap(tester.find.textLocation('my-button'));
///     tester.pump();
///     expect(tester.find.text('count: 1'), isTrue);
///   });
/// }
/// ```
library;

export 'manual_clock.dart';
export 'flicker_analyzer.dart';
export 'harness_artifacts.dart';
export 'widget_gauntlet.dart';
export 'widget_fuzzer.dart';
export 'widget_storm.dart';
export 'widget_tester.dart';
