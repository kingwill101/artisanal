// Native widget demo entries (pilot).
//
// Mirrors the generated `createBrowserWidgetApp` wrappers written by
// `website/scripts/build-live-demos.mjs` for widgets entries in
// website/scripts/examples.json: the root widget class comes straight from
// each entry's `entrySource`, and is wrapped in `WidgetApp(root.<entrySymbol>())`
// exactly like the wasm dispatcher does.
//
// The two entry libraries are symlinked into this directory (same basename
// layout as entrySource) because Dart only resolves package imports under a
// package's `lib/`, while the registry sources live under `pkgs/.../example/`.
// A full-conversion generator should copy/generate these entry wrappers into
// website/lib instead of symlinking.
import 'package:artisanal_widgets/app.dart' show WidgetApp;

import 'widgets_pilot_buttons_main.dart' as buttons_root;
import 'widgets_pilot_implicitly_animated_main.dart' as implicitly_animated_root;

/// Builds the [WidgetApp] for a pilot demo id, or null for an unknown id.
WidgetApp? createWidgetsPilotApp(String demoId) {
  return switch (demoId) {
    'buttons' => WidgetApp(buttons_root.ButtonShowcase()),
    'implicitly_animated' => WidgetApp(
      implicitly_animated_root.ImplicitlyAnimatedDemo(),
    ),
    _ => null,
  };
}
