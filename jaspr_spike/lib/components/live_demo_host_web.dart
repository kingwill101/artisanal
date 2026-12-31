import 'dart:js_interop';

import 'package:artisanal/tui.dart' show Model;
import 'package:artisanal/web.dart';
import 'package:web/web.dart' as web;

// CounterModel and LogDemoModel live in the repository's example tree, not in
// the package lib/. Importing them by relative path keeps the spike pointed at
// the real files rather than a hand-maintained copy.
import 'package:jaspr_spike/repo_examples/counter_model.dart' show CounterModel;
import 'package:jaspr_spike/repo_examples/logs_demo.dart' show LogDemoModel;

/// Handle over artisanal's [BrowserProgramHandle].
class DemoHandle {
  DemoHandle(this._handle);

  final BrowserProgramHandle _handle;

  void stop() => _handle.stop();
}

/// Starts one of the demos compiled into the spike client bundle.
///
/// This is the entire replacement for the site's `.mjs` deferred-wasm
/// dispatcher: the container element is sized by artisanal's ResizeObserver,
/// keyboard input is scoped to the focused canvas, and `stop()` tears the host
/// down.
DemoHandle? startLiveDemo({
  required String demoId,
  required String containerId,
  required bool frameTick,
  required bool mouse,
}) {
  final container = web.document.getElementById(containerId);
  if (container == null) {
    web.console.error('LiveDemo container "$containerId" was not found.'.toJS);
    return null;
  }

  final Model? model = switch (demoId) {
    'counter' => const CounterModel(),
    'logs' => LogDemoModel(),
    _ => null,
  };
  if (model == null) {
    web.console.error('No browser model compiled for demo "$demoId".'.toJS);
    return null;
  }

  final handle = startBrowserProgram(
    model,
    options: BrowserRunOptions(
      container: container,
      frameTick: frameTick,
      mouse: mouse,
    ),
  );
  return DemoHandle(handle);
}
