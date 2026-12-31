// dart format off
// ignore_for_file: type=lint

// GENERATED FILE, DO NOT MODIFY
// Generated with jaspr_builder

import 'package:jaspr/server.dart';
import 'package:artisanal_docs/components/hero_demo_browser_client.dart'
    as _hero_demo_browser_client;
import 'package:artisanal_docs/components/live_demo.dart' as _live_demo;
import 'package:artisanal_docs/components/search_box.dart' as _search_box;
import 'package:artisanal_docs/components/search_page.dart' as _search_page;
import 'package:artisanal_docs/components/widgets_pilot_demo.dart'
    as _widgets_pilot_demo;
import 'package:jaspr_content/components/callout.dart' as _callout;
import 'package:jaspr_content/components/sidebar_toggle_button.dart'
    as _sidebar_toggle_button;
import 'package:jaspr_content/components/theme_toggle.dart' as _theme_toggle;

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
    _hero_demo_browser_client.HeroDemoBrowserClient:
        ClientTarget<_hero_demo_browser_client.HeroDemoBrowserClient>(
          'hero_demo_browser_client',
          params: __hero_demo_browser_clientHeroDemoBrowserClient,
        ),
    _live_demo.LiveDemo: ClientTarget<_live_demo.LiveDemo>(
      'live_demo',
      params: __live_demoLiveDemo,
    ),
    _search_box.SearchBox: ClientTarget<_search_box.SearchBox>('search_box'),
    _search_page.SearchPage: ClientTarget<_search_page.SearchPage>(
      'search_page',
    ),
    _widgets_pilot_demo.WidgetsPilotDemo:
        ClientTarget<_widgets_pilot_demo.WidgetsPilotDemo>(
          'widgets_pilot_demo',
        ),
    _sidebar_toggle_button.SidebarToggleButton:
        ClientTarget<_sidebar_toggle_button.SidebarToggleButton>(
          'jaspr_content:sidebar_toggle_button',
        ),
    _theme_toggle.ThemeToggle: ClientTarget<_theme_toggle.ThemeToggle>(
      'jaspr_content:theme_toggle',
    ),
  },
  styles: () => [
    ..._callout.Callout.styles,
    ..._theme_toggle.ThemeToggleState.styles,
  ],
);

Map<String, Object?> __hero_demo_browser_clientHeroDemoBrowserClient(
  _hero_demo_browser_client.HeroDemoBrowserClient c,
) => {'tabs': c.tabs.map((i) => i.toRaw()).toList(), 'height': c.height};
Map<String, Object?> __live_demoLiveDemo(_live_demo.LiveDemo c) => {
  'demoId': c.demoId,
  'title': c.title,
  'caption': c.caption,
  'height': c.height,
  'frameTick': c.frameTick,
  'mouse': c.mouse,
};
