import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:artisanal/web.dart' show BrowserProgramHandle, BrowserRunOptions, startBrowserProgram;
import 'package:web/web.dart' as web;

import 'live_demo_types.dart';
import 'native_demos.g.dart' as native_demos;
import 'native_widgets.g.dart' as native_widgets;

// The tiny bootstrap helper injected by SiteStyles into every page head:
// `globalThis.__artisanalImportLiveDemoModule = (url) => import(url);`
@JS('__artisanalImportLiveDemoModule')
external JSPromise<JSObject> _importLiveDemoModule(String url);

class _Runtime {
  _Runtime(this.api);
  final JSObject api;
}

// One base wasm instance serves every live card on the page; each card still
// owns its own container, program, and lifecycle handle. Mirrors the old
// LiveExample.tsx runtimePromises cache keyed by base path.
final Map<String, Future<_Runtime>> _runtimePromises = {};

void clearLiveDemoRuntimeCache(String basePath) {
  _runtimePromises.remove(basePath);
  native_demos.clearNativeDemoLoadCache();
  native_widgets.clearNativeWidgetLoadCache();
}

String _errorMessage(Object error) {
  if (error is String) return error;
  final text = error.toString();
  if (text.startsWith('Exception: ')) return text.substring('Exception: '.length);
  return text;
}

bool _isFunction(JSObject object, String name) {
  if (!object.has(name)) return false;
  final value = object.getProperty<JSAny?>(name.toJS);
  return value != null;
}

/// Cache-bust dispatcher assets by manifest content: after a deploy that
/// seeds new demos, a returning visitor's cached loader would otherwise run
/// the old dispatcher and fail with "Unknown live demo". The manifest is
/// fetched no-store and hashed into a `?v=` query for loader, base wasm, and
/// deferred chunks.
Future<String> _fetchAssetVersion(Uri baseUrl) async {
  try {
    final response = await web.window
        .fetch(
          baseUrl.resolve('manifest.json').toString().toJS,
          web.RequestInit(cache: 'no-store'),
        )
        .toDart;
    if (!response.ok) return '';
    final text = (await response.text().toDart).toDart;
    // djb2-style hash with the same 5381 seed as LiveExample.tsx so a given
    // manifest produces the same `?v=` cache-busting token.
    var hash = 5381;
    for (var i = 0; i < text.length; i++) {
      hash = (hash * 33 + text.codeUnitAt(i)) & 0xFFFFFFFF;
    }
    return '?v=${hash.toRadixString(36)}';
  } catch (_) {
    return '';
  }
}

Future<void> _loadDeferredModules(
  JSArray<JSString> names,
  JSFunction loadModule,
  Uri baseUrl,
  String version,
) async {
  for (final nameJs in names.toDart) {
    final name = nameJs.toDart;
    final response = await web.window.fetch((baseUrl.resolve(name).toString() + version).toJS).toDart;
    if (!response.ok) {
      throw Exception('Failed to load live demo chunk $name (${response.status})');
    }
    // Hand the loader bytes rather than a Response: the generated loader
    // calls compileStreaming for Response sources, which fails under a
    // non-wasm MIME. ArrayBuffer routes through WebAssembly.compile.
    final bytes = await response.arrayBuffer().toDart;
    final result = loadModule.callAsFunction(null, name.toJS, bytes);
    if (result != null) {
      await (result as JSPromise<JSAny?>).toDart;
    }
  }
}

Future<JSObject> _compileApplication(JSObject module, String wasmUrl) async {
  if (!globalContext.has('WebAssembly')) {
    throw Exception('This browser does not support WebAssembly.');
  }
  final wasm = globalContext['WebAssembly'] as JSObject;
  if (_isFunction(wasm, 'compileStreaming') && _isFunction(module, 'compileStreaming')) {
    try {
      final responsePromise = web.window.fetch(wasmUrl.toJS);
      return await module.callMethod<JSPromise<JSObject>>('compileStreaming'.toJS, responsePromise).toDart;
    } catch (_) {
      // Static hosts often serve .wasm as application/octet-stream (or another
      // non-wasm MIME), which makes compileStreaming reject even though the
      // bytes are valid. Fall through to compiling the fetched bytes instead.
    }
  }
  final response = await web.window.fetch(wasmUrl.toJS).toDart;
  if (!response.ok) {
    throw Exception('Failed to fetch live demo wasm (${response.status})');
  }
  final bytes = await response.arrayBuffer().toDart;
  return await module.callMethod<JSPromise<JSObject>>('compile'.toJS, bytes).toDart;
}

Future<_Runtime> _createRuntime(String basePath) async {
  final base = basePath.endsWith('/') ? basePath : '$basePath/';
  final baseUrl = Uri.parse(web.window.location.href).resolve(base);
  final version = await _fetchAssetVersion(baseUrl);
  final loaderUrl = baseUrl.resolve('live-demos.mjs').toString() + version;
  final wasmUrl = baseUrl.resolve('live-demos.wasm').toString() + version;
  final module = await _importLiveDemoModule(loaderUrl).toDart;
  final app = await _compileApplication(module, wasmUrl);
  final options = JSObject();
  options.setProperty(
    'loadDeferredModules'.toJS,
    ((JSArray<JSString> names, JSFunction loadModule) {
      return _loadDeferredModules(names, loadModule, baseUrl, version);
    }).toJS,
  );
  final imports = JSObject();
  final instance = await app.callMethod<JSPromise<JSObject>>('instantiate'.toJS, imports, options).toDart;
  instance.callMethod<JSAny?>('invokeMain'.toJS);
  final api = globalContext['artisanalLiveDemos'];
  if (api == null) {
    throw Exception('Live demo dispatcher did not expose artisanalLiveDemos.');
  }
  return _Runtime(api as JSObject);
}

Future<_Runtime> _loadRuntime(String basePath) {
  final existing = _runtimePromises[basePath];
  if (existing != null) return existing;
  final promise = _createRuntime(basePath);
  _runtimePromises[basePath] = promise;
  promise.then<void>(
    (_) {},
    onError: (Object _, StackTrace __) {
      if (identical(_runtimePromises[basePath], promise)) {
        _runtimePromises.remove(basePath);
      }
    },
  );
  return promise;
}

class _WarmHandle implements LiveDemoWarmHandle {
  _WarmHandle(this._cleanup);
  final void Function() _cleanup;
  @override
  void dispose() => _cleanup();
}

LiveDemoWarmHandle watchLiveDemoWarmth(String figureId, void Function() onWarm) {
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
        obs.disconnect();
        warm();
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
    required this.basePath,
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

  final String basePath;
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
  JSObject? _handle;
  BrowserProgramHandle? _nativeHandle;
  bool _disposed = false;

  Future<void> _run() async {
    try {
      // Native TEA and widgets demos run in-process through
      // `startBrowserProgram` and load their deferred JS parts; the wasm
      // dispatcher remains only for excluded fallbacks.
      if (native_demos.nativeDemoIds.contains(demoId)) {
        await _runNative();
      } else if (native_widgets.nativeWidgetDemoIds.contains(demoId)) {
        await _runNativeWidgets();
      } else {
        await _runHybrid();
      }
    } catch (error) {
      if (!_disposed) hooks.onError(_errorMessage(error));
    }
  }

  Future<void> _runHybrid() async {
    final runtime = await _loadRuntime(basePath);
    if (_disposed) return;
    await runtime.api.callMethod<JSPromise<JSBoolean>>('load'.toJS, demoId.toJS).toDart;
    if (_disposed) return;
    final handle = await runtime.api
        .callMethod<JSPromise<JSObject>>('start'.toJS, demoId.toJS, containerId.toJS)
        .toDart;
    if (_disposed) {
      handle.callMethod<JSAny?>('stop'.toJS);
      return;
    }
    _handle = handle;
    if (_isReady()) {
      hooks.onReady();
      return;
    }
    try {
      await handle.callMethod<JSPromise<JSAny?>>('ready'.toJS).toDart;
      if (!_disposed) hooks.onReady();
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
      options: BrowserRunOptions(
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
    if (_disposed) {
      handle.stop();
      return;
    }
    _nativeHandle = handle;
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
        options: BrowserRunOptions(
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
    // Mirrors the dispatcher's `_startWidgets`: a WidgetApp owns its element
    // tree, which the program runtime does not tear down on exit.
    unawaited(
      handle.exited.then<void>(
        (_) => app.dispose(),
        onError: (Object _) => app.dispose(),
      ),
    );
    if (_disposed) {
      handle.stop();
      return;
    }
    _nativeHandle = handle;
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

  bool _isReady() {
    final native = _nativeHandle;
    if (native != null) return native.isReady;
    final handle = _handle;
    if (handle == null) return false;
    return handle.callMethod<JSBoolean>('isReady'.toJS).toDart;
  }

  @override
  void focus() {
    final native = _nativeHandle;
    if (native != null) {
      native.focus();
      return;
    }
    _handle?.callMethod<JSAny?>('focus'.toJS);
  }

  @override
  void blur() {
    final native = _nativeHandle;
    if (native != null) {
      native.blur();
      return;
    }
    _handle?.callMethod<JSAny?>('blur'.toJS);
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
    if (handle != null) {
      handle.callMethod<JSAny?>('stop'.toJS);
    }
    final native = _nativeHandle;
    _nativeHandle = null;
    native?.stop();
  }
}

LiveDemoSessionHandle? startLiveDemoSession({
  required String basePath,
  required String demoId,
  required String containerId,
  required String figureId,
  required LiveDemoHooks hooks,
}) {
  return _LiveDemoSession(
    basePath: basePath,
    demoId: demoId,
    containerId: containerId,
    figureId: figureId,
    hooks: hooks,
  );
}
