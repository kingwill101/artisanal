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

import 'package:artisanal/tui.dart';
import 'package:artisanal/web.dart';

@JS('globalThis')
external JSObject get _globalThis;

/// A small counting demo: raw key input changes state, the TEA runtime
/// redraws the canvas, and resize events update the viewport dimensions.
///
/// No [FrameTickModel] workaround is needed: the scoped browser host defaults
/// to `frameTick: false`, so an idle demo does not keep a 60 Hz timer (and
/// full canvas repaint) running. Interactive demos can opt back in with
/// `BrowserRunOptions(frameTick: true)`.
class CounterModel implements Model {
  const CounterModel({this.count = 0, this.cols = 80, this.rows = 24});

  final int count;
  final int cols;
  final int rows;

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    return switch (msg) {
      KeyMsg(key: Key(type: KeyType.up)) ||
      KeyMsg(key: Key(type: KeyType.runes, runes: [0x2b])) ||
      KeyMsg(key: Key(type: KeyType.runes, runes: [0x6b])) => (
        CounterModel(count: count + 1, cols: cols, rows: rows),
        null,
      ),
      KeyMsg(key: Key(type: KeyType.down)) ||
      KeyMsg(key: Key(type: KeyType.runes, runes: [0x2d])) ||
      KeyMsg(key: Key(type: KeyType.runes, runes: [0x6a])) => (
        CounterModel(count: count - 1, cols: cols, rows: rows),
        null,
      ),
      KeyMsg(key: Key(type: KeyType.runes, runes: [0x72])) => (
        CounterModel(count: 0, cols: cols, rows: rows),
        null,
      ),
      KeyMsg(key: Key(type: KeyType.runes, runes: [0x71])) => (
        this,
        Cmd.quit(),
      ),
      WindowSizeMsg(:final width, :final height) => (
        CounterModel(count: count, cols: width, rows: height),
        null,
      ),
      _ => (this, null),
    };
  }

  @override
  String view() => '''
\x1b[1;36mArtisanal browser counter\x1b[0m
view: ${cols}x$rows

\x1b[1;32mCount: $count\x1b[0m

[↑ / k / +] increment   [↓ / j / -] decrement   [r] reset   [q] quit
''';
}

BrowserProgramHandle? _handle;

void _start() {
  _handle?.stop();
  _handle = startBrowserProgram(
    const CounterModel(),
    options: const BrowserRunOptions(containerId: 'demo'),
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
        options: const BrowserRunOptions(containerId: 'demo'),
      ),
    );
    return;
  }
  _start();
  _installBridge();
}
