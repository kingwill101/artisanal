/// VM/stub browser-session color support: no browser host is ever active.
///
/// The web variant lives in `browser_color_support_web.dart` and is selected
/// by `browser_color_support_platform.dart` when `dart.library.js_interop`
/// is available.
library;

/// Whether a browser canvas host session is active in the current zone.
bool get hasActiveBrowserSession => false;

/// Whether the active browser session's canvas background is dark.
bool get browserSessionDarkBackground => true;
