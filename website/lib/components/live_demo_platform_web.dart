import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:artisanal/web.dart' show BrowserProgramHandle, BrowserRunOptions, startBrowserProgram;
import 'package:web/web.dart' as web;

import 'live_demo_types.dart';
import 'snippet_host.dart';
import 'native_demos.g.dart' as native_demos;
import 'native_widgets.g.dart' as native_widgets;

/// Clears the cached deferred-library loads for both native registries so a
/// Retry can fetch failed chunks again.
///
/// [basePath] is retained for call-site compatibility; demos load their
/// deferred JS parts from the site bundle rather than `/live-demos/`.
void clearLiveDemoRuntimeCache([String basePath = '']) {
  native_demos.clearNativeDemoLoadCache();
  native_widgets.clearNativeWidgetLoadCache();
}

String _errorMessage(Object error) {
  if (error is String) return error;
  if (error is StateError) return error.message;
  final text = error.toString();
  if (text.startsWith('Exception: ')) return text.substring('Exception: '.length);
  return text;
}

class _WarmHandle implements LiveDemoWarmHandle {
  _WarmHandle(this._cleanup);
  final void Function() _cleanup;
  @override
  void dispose() => _cleanup();
}

LiveDemoWarmHandle watchLiveDemoWarmth(String figureId, void Function() onWarm, {void Function()? onCold}) {
  final figure = web.document.getElementById(figureId);
  if (figure == null) return _WarmHandle(() {});
  var warmed = false;
  void warm() {
    if (warmed) return;
    warmed = true;
    onWarm();
  }

  final onEnter = ((web.Event _) => warm()).toJS;
  final onFocus = ((web.Event _) => warm()).toJS;
  figure.addEventListener('mouseenter', onEnter);
  figure.addEventListener('focusin', onFocus);

  web.IntersectionObserver? observer;
  if (globalContext.has('IntersectionObserver')) {
    final callback = ((JSArray<web.IntersectionObserverEntry> entries, web.IntersectionObserver obs) {
      final intersecting = entries.toDart.any((entry) => entry.isIntersecting);
      if (intersecting) {
        if (onCold == null) obs.disconnect();
        warm();
      } else if (onCold != null && warmed) {
        warmed = false;
        onCold();
      }
    }).toJS;
    observer = web.IntersectionObserver(
      callback,
      web.IntersectionObserverInit(rootMargin: '120px 0px', threshold: 0.01.toJS),
    );
    observer.observe(figure);
  } else {
    warm();
  }

  return _WarmHandle(() {
    figure.removeEventListener('mouseenter', onEnter);
    figure.removeEventListener('focusin', onFocus);
    observer?.disconnect();
  });
}

class _LiveDemoSession implements LiveDemoSessionHandle {
  _LiveDemoSession({
    required this.demoId,
    required this.containerId,
    required this.figureId,
    required this.hooks,
  }) {
    _figure = web.document.getElementById(figureId);
    _host = web.document.getElementById(containerId);
    if (_host != null) {
      _onFocusIn = ((web.Event _) {
        if (!_disposed) hooks.onFocusChange(true);
      }).toJS;
      _onFocusOut = ((web.Event _) {
        if (!_disposed) hooks.onFocusChange(false);
      }).toJS;
      _onClick = ((web.Event _) {
        focus();
      }).toJS;
      _onKeyDown = ((web.Event event) {
        final keyEvent = event as web.KeyboardEvent;
        if (keyEvent.key == 'Escape') {
          blur();
        }
      }).toJS;
      _host!.addEventListener('focusin', _onFocusIn);
      _host!.addEventListener('focusout', _onFocusOut);
      _host!.addEventListener('click', _onClick);
      _host!.addEventListener('keydown', _onKeyDown);
    }
    _onFullscreen = ((web.Event _) {
      if (!_disposed) {
        hooks.onFullscreenChange(
          _figure != null && web.document.fullscreenElement == _figure,
        );
      }
    }).toJS;
    web.document.addEventListener('fullscreenchange', _onFullscreen);
    unawaited(_run());
  }

  final String demoId;
  final String containerId;
  final String figureId;
  final LiveDemoHooks hooks;

  web.Element? _figure;
  web.Element? _host;
  JSFunction? _onFocusIn;
  JSFunction? _onFocusOut;
  JSFunction? _onClick;
  JSFunction? _onKeyDown;
  late final JSFunction _onFullscreen;
  BrowserProgramHandle? _handle;
  bool _disposed = false;

  Future<void> _run() async {
    try {
      // Native TEA and widgets demos run in-process through
      // `startBrowserProgram` and load their deferred JS parts.
      if (native_demos.nativeDemoFlags.containsKey(demoId)) {
        await _runNative();
      } else if (native_widgets.nativeWidgetFlags.containsKey(demoId)) {
        await _runNativeWidgets();
      } else {
        throw StateError('Unknown live demo: $demoId');
      }
    } catch (error) {
      if (!_disposed) hooks.onError(_errorMessage(error));
    }
  }

  Future<void> _runNative() async {
    final model = await native_demos.createNativeDemoModel(demoId);
    if (_disposed) return;
    if (model == null) {
      throw Exception('Unknown native live demo: $demoId');
    }
    final host = _host;
    if (host == null) {
      throw Exception('Missing live demo host element #$containerId.');
    }
    final flags = native_demos.nativeDemoFlags[demoId];
    final handle = startBrowserProgram(
      model,
      browserOptions: BrowserRunOptions(
        container: host,
        fontSize: 14,
        fontFamily: 'monospace',
        autofocus: false,
        mouse: true,
        fps: 60,
        bracketedPaste: true,
        frameTick: flags?.frameTick ?? false,
      ),
    );
    await _attachHandle(handle);
    if (model is SnippetHost) model.attach(handle.canvas);
  }

  Future<void> _runNativeWidgets() async {
    final app = await native_widgets.createNativeWidgetApp(demoId);
    if (_disposed) {
      app?.dispose();
      return;
    }
    if (app == null) {
      throw Exception('Unknown native widgets live demo: $demoId');
    }
    final host = _host;
    if (host == null) {
      app.dispose();
      throw Exception('Missing live demo host element #$containerId.');
    }
    final flags = native_widgets.nativeWidgetFlags[demoId];
    final BrowserProgramHandle handle;
    try {
      handle = startBrowserProgram(
        app,
        browserOptions: BrowserRunOptions(
          container: host,
          fontSize: 14,
          fontFamily: 'monospace',
          autofocus: false,
          mouse: true,
          fps: 60,
          bracketedPaste: true,
          frameTick: flags?.frameTick ?? false,
        ),
      );
    } catch (_) {
      app.dispose();
      rethrow;
    }
    // A WidgetApp owns its element tree, which the program runtime does not
    // tear down on exit.
    unawaited(
      handle.exited.then<void>(
        (_) => app.dispose(),
        onError: (Object _) => app.dispose(),
      ),
    );
    await _attachHandle(handle);
  }

  Future<void> _attachHandle(BrowserProgramHandle handle) async {
    if (_disposed) {
      handle.stop();
      return;
    }
    _handle = handle;
    if (handle.isReady) {
      hooks.onReady();
      return;
    }
    try {
      await handle.ready;
      if (!_disposed) hooks.onReady();
    } catch (error) {
      if (!_disposed) hooks.onError(_errorMessage(error));
    }
  }

  @override
  void focus() {
    _handle?.focus();
  }

  @override
  void blur() {
    _handle?.blur();
  }

  @override
  void toggleFullscreen() {
    if (_disposed) return;
    if (web.document.fullscreenElement != null) {
      web.document.exitFullscreen().toDart.then((_) {}, onError: (_) {});
    } else {
      _figure?.requestFullscreen().toDart.then((_) {}, onError: (_) {});
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    final host = _host;
    if (host != null) {
      if (_onFocusIn != null) host.removeEventListener('focusin', _onFocusIn);
      if (_onFocusOut != null) host.removeEventListener('focusout', _onFocusOut);
      if (_onClick != null) host.removeEventListener('click', _onClick);
      if (_onKeyDown != null) host.removeEventListener('keydown', _onKeyDown);
    }
    web.document.removeEventListener('fullscreenchange', _onFullscreen);
    final handle = _handle;
    _handle = null;
    handle?.stop();
  }
}

LiveDemoSessionHandle? startLiveDemoSession({
  required String demoId,
  String basePath = '',
  required String containerId,
  required String figureId,
  required LiveDemoHooks hooks,
}) {
  return _LiveDemoSession(
    demoId: demoId,
    containerId: containerId,
    figureId: figureId,
    hooks: hooks,
  );
}
