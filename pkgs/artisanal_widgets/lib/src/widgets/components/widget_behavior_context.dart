import 'package:artisanal/runtime.dart'
    show
        BehaviorContext,
        BehaviorEffect,
        BehaviorLayout,
        Cmd,
        Emit,
        LayerHost,
        Msg,
        Run;

/// Shared minimal [BehaviorContext] for component widgets hosting behaviors.
///
/// Hosts gate focus themselves before dispatch; [isFocused] is passed
/// explicitly by the host. Effects accumulate in [effects] for the host to
/// apply after dispatch. Pointer capture and behavior layers are dark on
/// these leaf widgets and throw explicitly.
class WidgetBehaviorContext implements BehaviorContext {
  WidgetBehaviorContext({
    required this.ownerId,
    required this.isFocused,
    required this.onRebuild,
    required this.onRepaint,
    this.layout,
  });

  @override
  final String ownerId;

  @override
  final bool isFocused;

  @override
  final BehaviorLayout? layout;

  final void Function() onRebuild;
  final void Function() onRepaint;
  final List<BehaviorEffect> effects = <BehaviorEffect>[];

  @override
  void requestRebuild() => onRebuild();

  @override
  void requestRepaint() => onRepaint();

  @override
  void capturePointer() {
    throw UnsupportedError('$ownerId does not provide pointer capture');
  }

  @override
  void releasePointer() {
    throw UnsupportedError('$ownerId does not provide pointer capture');
  }

  @override
  LayerHost? get layerHost => null;

  @override
  void pushLayer(Object layer) {
    throw UnsupportedError('$ownerId does not provide behavior layers');
  }

  @override
  void popLayer(Object layer) {
    throw UnsupportedError('$ownerId does not provide behavior layers');
  }

  @override
  String? get currentFocus =>
      throw UnsupportedError('$ownerId does not provide a focus registry');

  @override
  bool requestFocus(String focusId) =>
      throw UnsupportedError('$ownerId does not provide a focus registry');

  @override
  bool restoreFocus(String? focusId) =>
      throw UnsupportedError('$ownerId does not provide a focus registry');

  @override
  void emit(Msg message) {
    effects.add(Emit(message));
  }

  @override
  void run(Cmd command) {
    effects.add(Run(command));
  }
}
