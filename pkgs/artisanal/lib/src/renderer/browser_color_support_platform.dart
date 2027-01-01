/// Selects the browser-session color support for the current platform.
library;

export 'browser_color_support.dart'
    if (dart.library.js_interop) 'browser_color_support_web.dart';
