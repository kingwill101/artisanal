import 'package:artisanal/behaviors.dart';
import 'package:artisanal/runtime.dart' show Cmd, Msg;

/// Shared headless [BehaviorContext] fake for popup behavior tests.
///
/// Focus services and layer services are capability-explicit: omitting
/// [layerHost] makes layer calls throw [UnsupportedError], and
/// `focusRegistry: false` makes focus calls throw [UnsupportedError].
class FakeBehaviorContext implements BehaviorContext {
  FakeBehaviorContext({
    this.ownerId = 'test-owner',
    this.isFocused = true,
    this.layout,
    this.layerHost,
    this.focusRegistry = true,
    this.initialFocus,
    this.throwOnRequestFocus = false,
    this.throwOnRestoreFocus = false,
    this.captureSupported = true,
  }) {
    focusedId = initialFocus;
  }

  @override
  final String ownerId;

  @override
  bool isFocused;

  @override
  BehaviorLayout? layout;

  @override
  final LayerHost? layerHost;

  final bool focusRegistry;
  final String? initialFocus;
  final bool captureSupported;
  bool throwOnRequestFocus;
  bool throwOnRestoreFocus;

  bool rebuildRequested = false;
  bool repaintRequested = false;
  int captureCount = 0;
  int releaseCount = 0;
  bool pointerCaptured = false;
  final List<Object> pushedLayers = <Object>[];
  final List<Object> poppedLayers = <Object>[];
  final List<BehaviorEffect> effects = <BehaviorEffect>[];
  String? focusedId;
  final List<String?> focusRequests = <String?>[];

  @override
  void requestRebuild() {
    rebuildRequested = true;
  }

  @override
  void requestRepaint() {
    repaintRequested = true;
  }

  @override
  void capturePointer() {
    if (!captureSupported) {
      throw UnsupportedError('test context does not provide pointer capture');
    }
    captureCount++;
    pointerCaptured = true;
  }

  @override
  void releasePointer() {
    if (!captureSupported) {
      throw UnsupportedError('test context does not provide pointer capture');
    }
    releaseCount++;
    pointerCaptured = false;
  }

  @override
  void pushLayer(Object layer) {
    final host = layerHost;
    if (host == null) {
      throw UnsupportedError('test context has no layer stack');
    }
    if (layer is! LayerEntry) {
      throw ArgumentError.value(layer, 'layer', 'must be a LayerEntry');
    }
    host.pushLayer(layer);
    pushedLayers.add(layer);
  }

  @override
  void popLayer(Object layer) {
    final host = layerHost;
    if (host == null) {
      throw UnsupportedError('test context has no layer stack');
    }
    final id = layer is LayerEntry ? layer.id : layer;
    host.popLayer(id);
    poppedLayers.add(layer);
  }

  @override
  String? get currentFocus {
    if (!focusRegistry) {
      throw UnsupportedError('test context has no focus registry');
    }
    return focusedId;
  }

  @override
  bool requestFocus(String focusId) {
    if (!focusRegistry) {
      throw UnsupportedError('test context has no focus registry');
    }
    if (throwOnRequestFocus) {
      throw StateError('requestFocus failed');
    }
    focusRequests.add(focusId);
    final changed = focusedId != focusId;
    focusedId = focusId;
    return changed;
  }

  @override
  bool restoreFocus(String? focusId) {
    if (!focusRegistry) {
      throw UnsupportedError('test context has no focus registry');
    }
    if (throwOnRestoreFocus) {
      throw StateError('restoreFocus failed');
    }
    focusRequests.add(focusId);
    final changed = focusedId != focusId;
    focusedId = focusId;
    return changed;
  }

  @override
  void emit(Msg message) {
    effects.add(Emit(message));
  }

  @override
  void run(Cmd command) {
    effects.add(Run(command));
  }
}
