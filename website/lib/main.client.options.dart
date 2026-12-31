// dart format off
// ignore_for_file: type=lint

// GENERATED FILE, DO NOT MODIFY
// Generated with jaspr_builder

import 'package:jaspr/client.dart';

import 'package:artisanal_docs/components/hero_demo_browser_client.dart'
    deferred as _hero_demo_browser_client;
import 'package:artisanal_docs/components/hero_demo_browser_tab.dart'
    as _hero_demo_browser_tab;
import 'package:artisanal_docs/components/live_demo.dart'
    deferred as _live_demo;
import 'package:artisanal_docs/components/search_box.dart'
    deferred as _search_box;
import 'package:artisanal_docs/components/search_page.dart'
    deferred as _search_page;
import 'package:artisanal_docs/components/widgets_pilot_demo.dart'
    deferred as _widgets_pilot_demo;
import 'package:jaspr_content/components/sidebar_toggle_button.dart'
    deferred as _sidebar_toggle_button;
import 'package:jaspr_content/components/theme_toggle.dart'
    deferred as _theme_toggle;

/// Default [ClientOptions] for use with your Jaspr project.
///
/// Use this to initialize Jaspr **before** calling [runApp].
///
/// Example:
/// ```dart
/// import 'main.client.options.dart';
///
/// void main() {
///   Jaspr.initializeApp(
///     options: defaultClientOptions,
///   );
///
///   runApp(...);
/// }
/// ```
ClientOptions get defaultClientOptions => ClientOptions(
  clients: {
    'hero_demo_browser_client': ClientLoader(
      (p) => _hero_demo_browser_client.HeroDemoBrowserClient(
        tabs: (p['tabs'] as List<Object?>)
            .map(
              (i) => _hero_demo_browser_tab.HeroDemoTab.fromRaw(
                i as Map<String, dynamic>,
              ),
            )
            .toList(),
        height: p['height'] as int,
      ),
      loader: _hero_demo_browser_client.loadLibrary,
    ),
    'live_demo': ClientLoader(
      (p) => _live_demo.LiveDemo(
        demoId: p['demoId'] as String,
        title: p['title'] as String,
        caption: p['caption'] as String,
        height: p['height'] as int,
        frameTick: p['frameTick'] as bool,
        mouse: p['mouse'] as bool,
      ),
      loader: _live_demo.loadLibrary,
    ),
    'search_box': ClientLoader(
      (p) => _search_box.SearchBox(),
      loader: _search_box.loadLibrary,
    ),
    'search_page': ClientLoader(
      (p) => _search_page.SearchPage(),
      loader: _search_page.loadLibrary,
    ),
    'widgets_pilot_demo': ClientLoader(
      (p) => _widgets_pilot_demo.WidgetsPilotDemo(),
      loader: _widgets_pilot_demo.loadLibrary,
    ),
    'jaspr_content:sidebar_toggle_button': ClientLoader(
      (p) => _sidebar_toggle_button.SidebarToggleButton(),
      loader: _sidebar_toggle_button.loadLibrary,
    ),
    'jaspr_content:theme_toggle': ClientLoader(
      (p) => _theme_toggle.ThemeToggle(),
      loader: _theme_toggle.loadLibrary,
    ),
  },
);
