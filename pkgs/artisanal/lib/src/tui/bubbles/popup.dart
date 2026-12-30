/// Minimal popup bubble hosted by the E1 behavior layer.
///
/// This is the smallest Bubbles proof for the popup behavior cluster: a
/// [ViewComponent] model that owns a [LayerHost] and drives a [PopupBehavior]
/// for placement, layer registration, dismissal, and focus containment. The
/// existing [renderModal] helper and widget `DialogRoute` migration remain
/// follow-ups so their public surfaces stay unchanged.
///
/// {@category TUI}
/// {@category Components}
library;

import 'dart:math' as math;

import '../../style/style.dart' show Style;

import 'package:ultraviolet/rendering.dart'
    show cutAnsiByCells, truncateLeftAnsiByCells;

import '../behaviors/behaviors.dart';
import '../cmd.dart';
import '../component.dart';
import '../msg.dart';

/// Requests that a [PopupModel] open. The model must be non-disposed.
final class PopupOpenMsg extends Msg {
  const PopupOpenMsg();
}

/// Requests that a [PopupModel] close with [reason].
final class PopupCloseMsg extends Msg {
  const PopupCloseMsg({this.reason = DismissReason.programmatic});

  /// Close reason forwarded to the dismissal callback.
  final DismissReason reason;
}

/// Requests that a [PopupModel] toggle open state.
final class PopupToggleMsg extends Msg {
  const PopupToggleMsg();
}

/// Minimal TEA bubble hosting a [PopupBehavior].
///
/// The model owns a [LayerHost] exposed as [layerHost] and delegates its
/// per-dispatch context `pushLayer`/`popLayer` calls to it. Its focus service
/// is a small local registry (`focusedId`) so the proof stays headless and
/// does not depend on any widget focus system; real hosts can substitute their
/// own focus registry in their context implementation.
///
/// Placement is computed from [anchor], the content size, and the current
/// screen bounds whenever the popup opens or the screen resizes. `Escape` and
/// outside pointer presses dismiss through the behavior when the popup is
/// open; `onRefuse`/`onDismiss` forward verbatim.
///
/// {@category TUI}
/// {@category Components}
class PopupModel extends ViewComponent {
  /// Creates a popup model with [content] anchored at [anchor].
  PopupModel({
    required List<String> content,
    required this.anchor,
    required int screenWidth,
    required int screenHeight,
    Object? id,
    String? scope,
    String? focusOwner,
    PositionBehavior? position,
    List<String> focusOrder = const <String>[],
    String? initialFocus,
    bool restoreFocusOnClose = true,
    String? focusOnClose,
    bool wrapFocus = true,
    bool dismissible = true,
    bool keysFirst = true,
    bool dismissOnEscape = true,
    bool dismissOnOutsidePress = true,
    DismissRefuseCallback? onRefuse,
    DismissCallback? onDismiss,
    void Function(bool open)? onOpenChanged,
    String? currentFocusId,
    bool initiallyOpen = false,
  }) : assert(screenWidth >= 0),
       assert(screenHeight >= 0),
       content = List<String>.unmodifiable(content),
       _screenWidth = screenWidth,
       _screenHeight = screenHeight,
       _focusedId = currentFocusId {
    behavior = PopupBehavior(
      id: id ?? Object(),
      scope: scope,
      focusOwner: focusOwner,
      position: position,
      focusOrder: focusOrder,
      initialFocus: initialFocus,
      restoreFocusOnClose: restoreFocusOnClose,
      focusOnClose: focusOnClose,
      wrapFocus: wrapFocus,
      dismissible: dismissible,
      keysFirst: keysFirst,
      dismissOnEscape: dismissOnEscape,
      dismissOnOutsidePress: dismissOnOutsidePress,
      onRefuse: onRefuse,
      onDismiss: onDismiss,
      onOpenChanged: onOpenChanged,
    );
    if (initiallyOpen) open();
  }

  /// Popup content lines, one line per row.
  final List<String> content;

  /// Anchor rectangle the popup is placed beside.
  final PopupRect anchor;

  /// Host-owned layer stack for this popup.
  final LayerHost layerHost = LayerHost();

  /// Popup behavior driven by [update] and the programmatic methods.
  late final PopupBehavior behavior;

  int _screenWidth;
  int _screenHeight;
  String? _focusedId;
  bool _disposed = false;
  bool _repaintRequested = false;

  /// Current screen width.
  int get screenWidth => _screenWidth;

  /// Current screen height.
  int get screenHeight => _screenHeight;

  /// Whether the popup is open.
  bool get isOpen => behavior.isOpen;

  /// Latest placement computed by [place].
  PopupPlacement? get placement => behavior.placement;

  /// Latest placed rectangle.
  PopupRect? get rect => behavior.placement?.rect;

  /// Current focus id tracked by the local focus registry.
  String? get focusedId => _focusedId;

  /// Sets the current focus id (for example the app focus before opening).
  void setFocus(String? focusId) {
    _focusedId = focusId;
  }

  /// Desired content width in cells (widest visible line).
  int get desiredWidth {
    var width = 0;
    for (final line in content) {
      final visible = Style.visibleLength(line);
      if (visible > width) width = visible;
    }
    return width;
  }

  /// Desired content height in cells (number of content lines).
  int get desiredHeight => content.length;

  /// Computes and stores placement from [anchor] and current screen bounds.
  PopupPlacement place() {
    final result = behavior.place(
      anchor: anchor,
      width: desiredWidth,
      height: desiredHeight,
      bounds: PopupRect(x: 0, y: 0, width: _screenWidth, height: _screenHeight),
    );
    if (behavior.isOpen) {
      layerHost.updateLayer(behavior.dismiss.layer);
    }
    return result;
  }

  /// Opens the popup. Returns whether it transitioned from closed to open.
  bool open() {
    if (_disposed || isOpen) return false;
    place();
    final context = _PopupModelContext(this);
    final opened = behavior.open(context);
    _applyEffects(context, null);
    return opened;
  }

  /// Closes the popup programmatically, bypassing refusal.
  bool close({DismissReason reason = DismissReason.programmatic}) {
    if (_disposed || !isOpen) return false;
    final context = _PopupModelContext(this);
    final closed = behavior.close(context, reason: reason);
    _applyEffects(context, null);
    return closed;
  }

  /// Requests dismissal honoring the behavior's refusal callback.
  bool requestDismiss(DismissReason reason) {
    if (_disposed || !isOpen) return false;
    final context = _PopupModelContext(this);
    final closed = behavior.requestDismiss(reason, context);
    _applyEffects(context, null);
    return closed;
  }

  /// Toggles open state and returns the new state.
  bool toggle() {
    if (_disposed) return false;
    if (isOpen) {
      close();
    } else {
      open();
    }
    return isOpen;
  }

  /// Disposes behavior state and clears the layer stack.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    behavior.dispose();
    layerHost.clear();
  }

  @override
  (PopupModel, Cmd?) update(Msg msg) {
    if (_disposed) return (this, null);
    if (msg is PopupOpenMsg) {
      open();
      return (this, null);
    }
    if (msg is PopupCloseMsg) {
      close(reason: msg.reason);
      return (this, null);
    }
    if (msg is PopupToggleMsg) {
      toggle();
      return (this, null);
    }
    if (msg is WindowSizeMsg) {
      _screenWidth = msg.width;
      _screenHeight = msg.height;
      if (isOpen) place();
      return (this, null);
    }
    if (!isOpen) return (this, null);
    final context = _PopupModelContext(this);
    DispatchResult? result;
    if (msg is KeyMsg) {
      result = behavior.onKey(msg, context);
    } else if (msg is MouseMsg) {
      result = behavior.onPointer(msg, context);
    }
    if (result is Handled) {
      return (this, _applyEffects(context, result));
    }
    return (this, null);
  }

  @override
  String view() => isOpen ? content.join('\n') : '';

  /// Renders this popup over [baseView] at its placed rectangle.
  ///
  /// Returns [baseView] unchanged while closed. The overlay splice mirrors
  /// `renderModal`'s ANSI-aware line replacement but uses the computed
  /// placement rect instead of centering.
  String render(String baseView) {
    if (!isOpen) return baseView;
    final placed = placement ?? place();
    final rect = placed.rect;
    if (rect.width <= 0 || rect.height <= 0) return baseView;
    final baseLines = baseView.split('\n');
    while (baseLines.length < _screenHeight) {
      baseLines.add('');
    }
    final lineCount = math.min(rect.height, content.length);
    for (var i = 0; i < lineCount; i++) {
      final y = rect.y + i;
      if (y < 0 || y >= baseLines.length) continue;
      final line = _fitLine(content[i], rect.width);
      baseLines[y] = _overlayLine(baseLines[y], line, rect.x, _screenWidth);
    }
    return baseLines.join('\n');
  }

  Cmd? _applyEffects(_PopupModelContext context, Handled? result) {
    final effects = <BehaviorEffect>[...context.effects, ...?result?.effects];
    final cmds = <Cmd>[];
    for (final effect in effects) {
      switch (effect) {
        case Emit(:final message):
          cmds.add(Cmd.message(message));
        case Run(:final command):
          cmds.add(command);
      }
    }
    if (_repaintRequested) {
      _repaintRequested = false;
      cmds.add(Cmd.repaint());
    }
    if (cmds.isEmpty) return null;
    return cmds.length == 1 ? cmds.first : Cmd.batch(cmds);
  }

  bool _requestFocus(String focusId) {
    final changed = _focusedId != focusId;
    _focusedId = focusId;
    return changed;
  }

  bool _restoreFocus(String? focusId) {
    final changed = _focusedId != focusId;
    _focusedId = focusId;
    return changed;
  }

  String _fitLine(String line, int width) {
    final visible = Style.visibleLength(line);
    if (visible > width) return cutAnsiByCells(line, 0, width);
    if (visible < width) return '$line${' ' * (width - visible)}';
    return line;
  }

  String _overlayLine(String base, String overlay, int x, int screenWidth) {
    if (x >= screenWidth) return base;
    var line = overlay;
    var start = x;
    if (start < 0) {
      line = truncateLeftAnsiByCells(line, -start);
      start = 0;
    }
    final baseWidth = Style.visibleLength(base);
    final overlayWidth = Style.visibleLength(line);
    final buffer = StringBuffer();
    if (start > 0) {
      buffer.write(
        baseWidth <= start
            ? '$base${' ' * (start - baseWidth)}'
            : cutAnsiByCells(base, 0, start),
      );
    }
    buffer.write(line);
    final endX = start + overlayWidth;
    if (baseWidth > endX) buffer.write(truncateLeftAnsiByCells(base, endX));
    return buffer.toString();
  }
}

class _PopupModelContext implements BehaviorContext {
  _PopupModelContext(this._owner);

  final PopupModel _owner;
  final List<BehaviorEffect> effects = <BehaviorEffect>[];

  @override
  String get ownerId => 'PopupModel';

  @override
  bool get isFocused => true;

  @override
  BehaviorLayout? get layout =>
      BehaviorLayout(width: _owner._screenWidth, height: _owner._screenHeight);

  @override
  LayerHost? get layerHost => _owner.layerHost;

  @override
  String? get currentFocus => _owner._focusedId;

  @override
  bool requestFocus(String focusId) => _owner._requestFocus(focusId);

  @override
  bool restoreFocus(String? focusId) => _owner._restoreFocus(focusId);

  @override
  void requestRebuild() {
    // TEA models render after every update; no separate rebuild signal.
  }

  @override
  void requestRepaint() {
    _owner._repaintRequested = true;
  }

  @override
  void capturePointer() {
    throw UnsupportedError('PopupModel does not provide pointer capture');
  }

  @override
  void releasePointer() {
    throw UnsupportedError('PopupModel does not provide pointer capture');
  }

  @override
  void pushLayer(Object layer) {
    if (layer is! LayerEntry) {
      throw ArgumentError.value(layer, 'layer', 'must be a LayerEntry');
    }
    _owner.layerHost.pushLayer(layer);
  }

  @override
  void popLayer(Object layer) {
    final id = layer is LayerEntry ? layer.id : layer;
    _owner.layerHost.popLayer(id);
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
