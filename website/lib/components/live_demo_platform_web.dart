import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:artisanal/web.dart'
    show BrowserProgramHandle, BrowserRunOptions, BrowserTerminalBackend, startBrowserProgram;
import 'package:artisanal_widgets/app.dart' show ArtisanalApp, defaultWidgetProgramLayer;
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

  web.IntersectionObserver? observer;
  if (globalContext.has('IntersectionObserver')) {
    final callback = ((JSArray<web.IntersectionObserverEntry> entries, web.IntersectionObserver obs) {
      final intersecting = entries.toDart.any((entry) => entry.isIntersecting && entry.intersectionRatio > 0);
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
      web.IntersectionObserverInit(rootMargin: '0px', threshold: 0.01.toJS),
    );
    observer.observe(figure.querySelector('.live-demo-stage') ?? figure);
  } else {
    warm();
  }

  return _WarmHandle(() => observer?.disconnect());
}

const String _backendPreferenceKey = 'artisanal-demo-backend';

/// The persisted backend preference (canvas unless the reader chose DOM).
LiveDemoBackend readLiveDemoBackendPreference() {
  try {
    return web.window.localStorage.getItem(_backendPreferenceKey) == 'dom'
        ? LiveDemoBackend.dom
        : LiveDemoBackend.canvas;
  } catch (_) {
    return LiveDemoBackend.canvas;
  }
}

/// Persists the backend preference across demos and page loads.
void writeLiveDemoBackendPreference(LiveDemoBackend backend) {
  try {
    web.window.localStorage.setItem(_backendPreferenceKey, backend.name);
  } catch (_) {
    // Storage unavailable (private mode); the choice lasts this page load.
  }
}

BrowserTerminalBackend _toBrowserBackend(LiveDemoBackend backend) =>
    backend == LiveDemoBackend.dom ? BrowserTerminalBackend.dom : BrowserTerminalBackend.canvas;

class _LiveDemoSession implements LiveDemoSessionHandle {
  _LiveDemoSession({
    required this.demoId,
    required this.containerId,
    required this.figureId,
    required this.hooks,
    this.backend = LiveDemoBackend.canvas,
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
  final LiveDemoBackend backend;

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
      if (native_demos.nativeDemoIds.contains(demoId)) {
        await _runNative();
      } else if (native_widgets.nativeWidgetIds.contains(demoId)) {
        await _runNativeWidgets();
      } else {
        throw StateError('Unknown live demo: $demoId');
      }
    } catch (error) {
      if (!_disposed) hooks.onError(_errorMessage(error));
    }
  }

  Future<void> _runNative() async {
    final demo = await native_demos.createNativeDemoModel(demoId);
    if (_disposed) return;
    if (demo == null) {
      throw Exception('Unknown native live demo: $demoId');
    }
    final host = _host;
    if (host == null) {
      throw Exception('Missing live demo host element #$containerId.');
    }
    final model = demo.app;
    final handle = startBrowserProgram(
      model,
      options: demo.options,
      browserOptions: BrowserRunOptions(container: host, backend: _toBrowserBackend(backend)),
    );
    await _attachHandle(handle);
    if (model is SnippetHost) model.attach(handle.canvas);
  }

  Future<void> _runNativeWidgets() async {
    final demo = await native_widgets.createNativeWidgetApp(demoId);
    final app = demo?.app;
    if (_disposed) {
      app?.dispose();
      return;
    }
    if (demo == null || app == null) {
      throw Exception('Unknown native widgets live demo: $demoId');
    }
    final host = _host;
    if (host == null) {
      app.dispose();
      throw Exception('Missing live demo host element #$containerId.');
    }
    final BrowserProgramHandle handle;
    try {
      handle = startBrowserProgram(
        app,
        packageDefaults: defaultWidgetProgramLayer(title: app is ArtisanalApp ? app.title : null),
        options: demo.options,
        browserOptions: BrowserRunOptions(container: host, backend: _toBrowserBackend(backend)),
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
  LiveDemoBackend backend = LiveDemoBackend.canvas,
}) {
  return _LiveDemoSession(
    demoId: demoId,
    containerId: containerId,
    figureId: figureId,
    hooks: hooks,
    backend: backend,
  );
}
