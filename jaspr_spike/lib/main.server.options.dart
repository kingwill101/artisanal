// dart format off
// ignore_for_file: type=lint

// GENERATED FILE, DO NOT MODIFY
// Generated with jaspr_builder

import 'package:jaspr/server.dart';
import 'package:jaspr_content/components/callout.dart' as _callout;
import 'package:jaspr_content/components/sidebar_toggle_button.dart'
    as _sidebar_toggle_button;
import 'package:jaspr_content/components/theme_toggle.dart' as _theme_toggle;
import 'package:jaspr_spike/components/live_demo.dart' as _live_demo;

/// Default [ServerOptions] for use with your Jaspr project.
///
/// Use this to initialize Jaspr **before** calling [runApp].
///
/// Example:
/// ```dart
/// import 'main.server.options.dart';
///
/// void main() {
///   Jaspr.initializeApp(
///     options: defaultServerOptions,
///   );
///
///   runApp(...);
/// }
/// ```
ServerOptions get defaultServerOptions => ServerOptions(
  clientId: 'main.client.dart.js',
  clients: {
    _sidebar_toggle_button.SidebarToggleButton:
        ClientTarget<_sidebar_toggle_button.SidebarToggleButton>(
          'jaspr_content:sidebar_toggle_button',
        ),
    _theme_toggle.ThemeToggle: ClientTarget<_theme_toggle.ThemeToggle>(
      'jaspr_content:theme_toggle',
    ),
    _live_demo.LiveDemo: ClientTarget<_live_demo.LiveDemo>(
      'live_demo',
      params: __live_demoLiveDemo,
    ),
  },
  styles: () => [
    ..._callout.Callout.styles,
    ..._theme_toggle.ThemeToggleState.styles,
  ],
);

Map<String, Object?> __live_demoLiveDemo(_live_demo.LiveDemo c) => {
  'demoId': c.demoId,
  'frameTick': c.frameTick,
  'mouse': c.mouse,
  'height': c.height,
  'label': c.label,
};
