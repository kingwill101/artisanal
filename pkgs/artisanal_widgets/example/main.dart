//
// Demonstrates widgets, layout, theming, and hit-test-driven mouse events.
//
// Run with: dart run example/main.dart

import 'package:artisanal/tui.dart' as runtime;
import 'package:artisanal_widgets/widgets.dart' as tui;

import '_app_widget.dart';

// Wrap the showcase in an Overlay so floating widgets like Tooltip and
// PopupMenuButton can paint above the gallery without reflowing its layout.
tui.Widget _galleryRoot() => tui.Overlay(
  initialEntries: [
    tui.OverlayEntry(builder: (_) => tui.Navigator(home: AppWidget())),
  ],
);

void main() async {
  final app = tui.WidgetApp(_galleryRoot());
  await runtime.runProgram(
    app,
    options: [.fullScreen(), .mouseAllMotion(), .startupProbes(false)],
  );
}
