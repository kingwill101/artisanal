// Hosted entirely in the browser with the scoped `startBrowserProgram` host +
// a canvas renderer. Compile with `dart compile wasm` (see tool/build.sh).
//
// Uses the public `artisanal/tui.dart` + `artisanal/web.dart` entrypoints —
// no PTY, no server process, no streaming backend.
//
// `?legacy=1` starts the compatibility `runBrowserProgram` wrapper instead of
// the scoped handle, for verifying the old API still works.
import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:artisanal/web.dart';

import 'counter_model.dart';

@JS('globalThis')
external JSObject get _globalThis;

BrowserProgramHandle? _handle;

void _start() {
  _handle?.stop();
  _handle = startBrowserProgram(
    const CounterModel(),
    browserOptions: const BrowserRunOptions(containerId: 'demo'),
  );
}

/// Publishes a small JS command surface for the host page and headless tests.
/// Dart's `invokeMain()` does not return the Dart handle, so page code drives
/// the demo through these functions (the same bridge pattern docs hosts use).
void _installBridge() {
  final bridge = JSObject()
    ..setProperty('start'.toJS, (() {
      _start();
    }).toJS)
    ..setProperty('stop'.toJS, (() {
      _handle?.stop();
    }).toJS)
    ..setProperty('focus'.toJS, (() {
      _handle?.focus();
    }).toJS)
    ..setProperty('blur'.toJS, (() {
      _handle?.blur();
    }).toJS)
    ..setProperty(
      'isFocused'.toJS,
      (() => (_handle?.isFocused ?? false).toJS).toJS,
    )
    ..setProperty('isReady'.toJS, (() => (_handle?.isReady ?? false).toJS).toJS)
    ..setProperty(
      'ready'.toJS,
      (() => (_handle?.ready ?? Future<void>.value()).toJS).toJS,
    )
    ..setProperty(
      'exited'.toJS,
      (() => (_handle?.exited ?? Future<void>.value()).toJS).toJS,
    );
  _globalThis.setProperty('counterDemo'.toJS, bridge);
}

void main() {
  if (Uri.base.queryParameters['legacy'] == '1') {
    unawaited(
      runBrowserProgram(
        const CounterModel(),
        browserOptions: const BrowserRunOptions(containerId: 'demo'),
      ),
    );
    return;
  }
  _start();
  _installBridge();
}
