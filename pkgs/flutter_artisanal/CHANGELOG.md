# Changelog

## Unreleased

### Changed

- Cascade constraints to the coordinated 0.7.0 release set:
  `artisanal` ^0.7.0, `artisanal_widgets` ^0.5.0, and
  `ultraviolet` ^0.7.0. No code changes since 0.2.1; this package
  remains `publish_to: none` and is not published to pub.dev.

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
