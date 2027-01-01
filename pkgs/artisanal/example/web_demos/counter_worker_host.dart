// Main-thread entrypoint that mounts the Worker-hosted counter demo.
//
// Mirrors counter.dart's JS bridge (`window.counterDemo`) so the host page and
// headless verification can start/stop/focus/inspect the Worker demo through
// the same surface.
import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:artisanal/web.dart';

@JS('globalThis')
external JSObject get _globalThis;

BrowserProgramHandle? _handle;

/// `?mouse=1` enables the Worker mouse-mode path for headless verification
/// without changing the default keyboard-first demo. Read the query string via
/// JS interop instead of `Uri.base` so the tiny host entry does not pull the
/// URI parser into its wasm bundle.
bool _mouseEnabled() {
  final location = _globalThis.getProperty('location'.toJS) as JSObject;
  final search = (location.getProperty('search'.toJS) as JSString).toDart;
  return search.contains('mouse=1');
}

void _start() {
  _handle?.stop();
  _handle = startBrowserWorkerProgram(
    './counter_worker_boot.js',
    browserOptions: const BrowserRunOptions(containerId: 'demo'),
    options: [if (_mouseEnabled()) .mouseCellMotion()],
  );
}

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
  _start();
  _installBridge();
}
