import 'dart:async';
import 'dart:js_interop';

import 'package:artisanal/web.dart' show BrowserProgramHandle, BrowserRunOptions, startBrowserProgram;
import 'package:artisanal_widgets/app.dart' show WidgetApp;
import 'package:web/web.dart' as web;

import 'widgets_pilot_entries.dart';
import 'widgets_pilot_host_types.dart';

/// Minimal native host for the widgets pilot.
///
/// Mirrors the dispatcher's `_startWidgets` path in
/// `website/scripts/build-live-demos.mjs`: the same `BrowserRunOptions`
/// (14px monospace, mouse on, frameTick off, no autofocus) and the same
/// `WidgetApp` disposal when the program exits. It does NOT reuse the
/// `live-demo-platform` JS API because that bridge only starts wasm dispatcher
/// modules by demo id.
WidgetsPilotHandle startWidgetsPilotHost({
  required String demoId,
  required String containerId,
  required WidgetsPilotHooks hooks,
}) => _WidgetsPilotHost(demoId, containerId, hooks);

String _errorMessage(Object error) {
  if (error is String) return error;
  final text = error.toString();
  if (text.startsWith('Exception: ')) {
    return text.substring('Exception: '.length);
  }
  return text;
}

class _WidgetsPilotHost implements WidgetsPilotHandle {
  _WidgetsPilotHost(this.demoId, this.containerId, this.hooks) {
    _host = web.document.getElementById(containerId);
    if (_host != null) {
      _onFocusIn = ((web.Event _) {
        if (!_disposed) hooks.onFocusChange(true);
      }).toJS;
      _onFocusOut = ((web.Event _) {
        if (!_disposed) hooks.onFocusChange(false);
      }).toJS;
      _host!.addEventListener('focusin', _onFocusIn);
      _host!.addEventListener('focusout', _onFocusOut);
    }
    unawaited(_start());
  }

  final String demoId;
  final String containerId;
  final WidgetsPilotHooks hooks;

  web.Element? _host;
  JSFunction? _onFocusIn;
  JSFunction? _onFocusOut;
  BrowserProgramHandle? _handle;
  WidgetApp? _app;
  bool _disposed = false;

  Future<void> _start() async {
    try {
      final app = createWidgetsPilotApp(demoId);
      if (app == null) {
        if (!_disposed) hooks.onError('Unknown widgets pilot demo: $demoId');
        return;
      }
      _app = app;
      if (_disposed) {
        app.dispose();
        _app = null;
        return;
      }
      final handle = startBrowserProgram(
        app,
        options: BrowserRunOptions(
          containerId: containerId,
          fontSize: 14,
          fontFamily: 'monospace',
          autofocus: false,
          mouse: true,
          frameTick: false,
        ),
      );
      _handle = handle;
      unawaited(
        handle.exited.then<void>(
          (_) => _disposeApp(),
          onError: (Object _) => _disposeApp(),
        ),
      );
      if (handle.isReady) {
        if (!_disposed) hooks.onReady();
        return;
      }
      try {
        await handle.ready;
        if (_disposed) return;
        if (handle.isReady) {
          hooks.onReady();
        } else {
          hooks.onError('Pilot demo exited before painting a frame.');
        }
      } catch (error) {
        if (!_disposed) hooks.onError(_errorMessage(error));
      }
    } catch (error) {
      _disposeApp();
      if (!_disposed) hooks.onError(_errorMessage(error));
    }
  }

  void _disposeApp() {
    final app = _app;
    _app = null;
    app?.dispose();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    final host = _host;
    if (host != null) {
      final onFocusIn = _onFocusIn;
      if (onFocusIn != null) host.removeEventListener('focusin', onFocusIn);
      final onFocusOut = _onFocusOut;
      if (onFocusOut != null) host.removeEventListener('focusout', onFocusOut);
    }
    final handle = _handle;
    _handle = null;
    handle?.stop();
    if (handle == null) _disposeApp();
  }
}
