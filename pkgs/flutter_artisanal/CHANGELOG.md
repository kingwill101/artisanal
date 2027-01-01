# Changelog

## Unreleased

- `InputEncoder` now derives special-key and SGR mouse byte sequences from the
  shared `Ansi` builders; emitted bytes are unchanged.

- `TuiController` binds its renderer and program to the same backend
  terminal so a session no longer creates a second wrapper.

- `TuiController`, `WidgetAppBinding`, `ArtisanalAppBinding` and
  `runFlutterProgram` now take the v1 `List<ProgramOption>` options instead of
  the removed `ProgramOptions` shape. Default settings are unchanged: the
  controller adds its send-bridge interceptor, widget bindings layer over the
  widget package defaults, and `ArtisanalAppBinding` still infers the startup
  title with caller `.title()` precedence. `runFlutterProgram` keeps
  `hotReload: false` as a default before caller options. Re-exported
  `defaultWidgetProgramOptionList` and `defaultWidgetProgramLayer` from
  `artisanal_widgets`.

## 0.2.1

### Changed

- Require Dart SDK 3.13.0 or newer.
- Reuse Ultraviolet's shared `UvPaintPolicy` in Flutter terminal painting, keeping
  palette and terminal-attribute resolution aligned with native and canvas
  renderers while retaining platform-specific font pixels.
- Updated the supported Artisanal workspace releases to `artisanal` 0.5.x,
  `artisanal_widgets` 0.3.x, and `ultraviolet` 0.5.x.
- Re-export widget runners from `artisanal_widgets` and the generic host
  lifecycle from `artisanal` after the packages were decoupled.

## 0.2.0

### Changed

- Refactored library exports to use targeted `show` directives instead of
  broad `hide` lists, surfacing only stable public types (`WidgetApp`,
  `ArtisanalApp`, `ReloadController`, `ReloadHost`, `Transport`, etc.).
- Added re-exports from `artisanal_widgets/widgets.dart` for `ImageAutoMode`,
  `Theme`, and `ThemeMode`.
- Consolidated widget app controller imports.

## 0.1.0

* Initial release.
