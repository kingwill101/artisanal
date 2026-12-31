/// VM/stub implementation: browser APIs are not available on this target.
library;

/// Returns the `BrowserRunOptions` defaults, or `null` when the browser
/// runner cannot be compiled on this platform.
Map<String, Object?>? browserRunOptionsDefaults() => null;
