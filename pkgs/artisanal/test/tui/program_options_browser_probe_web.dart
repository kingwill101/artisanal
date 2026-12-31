/// Browser implementation: reads the real [BrowserRunOptions] defaults.
library;

import 'package:artisanal/web.dart' show BrowserRunOptions;

/// Returns every [BrowserRunOptions] field under its constructor name.
Map<String, Object?>? browserRunOptionsDefaults() {
  const options = BrowserRunOptions();
  return <String, Object?>{
    'fontSize': options.fontSize,
    'fontFamily': options.fontFamily,
    'canvasId': options.canvasId,
    'containerId': options.containerId,
    'container': options.container,
    'appendToBody': options.appendToBody,
    'frameTick': options.frameTick,
    'fps': options.fps,
    'mouse': options.mouse,
    'bracketedPaste': options.bracketedPaste,
    'autofocus': options.autofocus,
    'captureTab': options.captureTab,
  };
}
