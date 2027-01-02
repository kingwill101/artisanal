/// Base classes for implicitly animated widgets.
///
/// Provides [ImplicitlyAnimatedWidget] and [AnimatedWidgetBaseState] that
/// automatically animate property changes using tweens and animation
/// controllers. Subclasses override [forEachTween] to declare which
/// properties should be animated.
///
/// This follows the Flutter pattern where property changes trigger
/// animations automatically, without requiring manual controller management.
library;

import 'package:artisanal/runtime.dart' show Cmd, Motion;

import '../core/framework.dart' show BuildContext, StatefulWidget, State;
import '../core/widget.dart' show Widget;
import '../layout/opacity.dart' show Opacity;
import 'animation_controller.dart';
import 'animation_mixin.dart';
import 'curves.dart';
import 'tween.dart';

/// Abstract base class for widgets that implicitly animate when their
/// properties change.
///
/// Subclasses should override [State.build] and read animated values
/// from tweens set up in [AnimatedWidgetBaseState.forEachTween].
///
/// By default, property changes restart the tween over [duration] using
/// [curve]. Pass [motion] to drive the change with a core [Motion] simulation
/// (for example a `SpringMotion`) instead; see [motion] for details.
///
/// ```dart
/// class AnimatedOpacity extends ImplicitlyAnimatedWidget {
///   AnimatedOpacity({
///     required this.opacity,
///     required super.duration,
///     super.curve,
///   });
///   final double opacity;
///
///   @override
///   AnimatedWidgetBaseState<AnimatedOpacity> createState() =>
///       _AnimatedOpacityState();
/// }
/// ```
abstract class ImplicitlyAnimatedWidget extends StatefulWidget {
  ImplicitlyAnimatedWidget({
    required this.duration,
    this.curve,
    this.motion,
    super.key,
  });

  /// The duration over which to animate changes.
  ///
  /// Ignored when [motion] is provided.
  final Duration duration;

  /// The curve to apply to the animation. Null uses linear.
  ///
  /// Ignored when [motion] is provided.
  final Curve? curve;

  /// Optional factory for a core [Motion] that replaces duration timing.
  ///
  /// This adapter is deliberately opt-in so the existing duration/curve
  /// contract stays unchanged. When null, a property change restarts the
  /// tween over [duration] with [curve]. When provided, each property change
  /// calls the factory for a fresh simulation, resets it to 0, retargets it
  /// to 1, and lets [AnimationController.animateWith] advance it. The tweens
  /// still hold the property-space endpoints while the motion drives the
  /// normalized 0→1 interpolation parameter, so spring overshoot flows
  /// through `Tween.lerp` and [duration]/[curve] no longer apply.
  ///
  /// A factory (rather than a shared instance) keeps consecutive transitions
  /// independent and avoids mutating a caller-owned simulation. Reduced
  /// motion still completes the change at its target immediately.
  ///
  /// ```dart
  /// motion: () => SpringMotion(stiffness: 170, damping: 22),
  /// ```
  final Motion Function()? motion;
}

/// Base state class for [ImplicitlyAnimatedWidget].
///
/// Subclasses must override [forEachTween] to register tweens for
/// each animatable property, and [build] to use the current tween values.
///
/// ```dart
/// class _AnimatedOpacityState
///     extends AnimatedWidgetBaseState<AnimatedOpacity> {
///   Tween<double>? _opacity;
///
///   @override
///   void forEachTween(TweenVisitor visitor) {
///     _opacity = visitor(
///       _opacity,
///       widget.opacity,
///       (value) => Tween<double>(begin: value as double, end: value),
///     ) as Tween<double>?;
///   }
///
///   @override
///   Widget build(BuildContext context) {
///     return Opacity(
///       opacity: _opacity?.evaluate(controller) ?? widget.opacity,
///       child: widget.child,
///     );
///   }
/// }
/// ```
abstract class AnimatedWidgetBaseState<T extends ImplicitlyAnimatedWidget>
    extends State<T>
    with AnimationMixin {
  late AnimationController _controller;

  /// The animation controller driving the implicit animation.
  AnimationController get controller => _controller;

  @override
  void initState() {
    super.initState();
    _controller = createAnimationController(duration: widget.duration);
    _controller.addListener(() => setState(() {}));
    _constructTweens();
  }

  @override
  Cmd? didUpdateWidget(T oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_controller.duration != widget.duration) {
      _controller.duration = widget.duration;
    }
    if (_shouldAnimate(oldWidget)) {
      _updateTweens();
      final cmd = _startAnimation();
      // Schedule the tick from the lifecycle callback so it reaches the event
      // loop after reconciliation. Returning it only from didUpdateWidget can
      // leave a single property change without a scheduled tick until another
      // message happens to reach the element.
      if (_controller.isAnimating) schedule(cmd);
    }
    return null;
  }

  Cmd _startAnimation() {
    final motionFactory = widget.motion;
    if (motionFactory == null) {
      return _controller.forward(
        from: 0.0,
        curve: widget.curve ?? Curves.linear,
      );
    }
    // Normalize the simulation to the controller's 0→1 progress domain. The
    // tweens already carry begin (current displayed value) and end (new
    // target), so retargeting a spring here retargets the property change.
    final motion = motionFactory();
    motion.set(0.0);
    motion.to(1.0);
    return _controller.animateWith(motion);
  }

  void _constructTweens() {
    forEachTween((
      Tween<dynamic>? tween,
      dynamic targetValue,
      TweenConstructor constructor,
    ) {
      if (tween == null) {
        return constructor(targetValue);
      }
      return tween;
    });
  }

  void _updateTweens() {
    forEachTween((
      Tween<dynamic>? tween,
      dynamic targetValue,
      TweenConstructor constructor,
    ) {
      if (tween == null) {
        return constructor(targetValue);
      }
      tween.begin = tween.evaluate(_controller);
      tween.end = targetValue;
      return tween;
    });
  }

  bool _shouldAnimate(T oldWidget) {
    bool changed = false;
    forEachTween((
      Tween<dynamic>? tween,
      dynamic targetValue,
      TweenConstructor constructor,
    ) {
      if (tween?.end != targetValue) {
        changed = true;
      }
      return tween;
    });
    return changed;
  }

  /// Called to register tweens for each animatable property.
  ///
  /// The [visitor] function takes:
  /// - The current tween (or null if first build)
  /// - The target value for the property
  /// - A constructor that creates a new tween for the given value
  ///
  /// The visitor returns the tween to use.
  void forEachTween(TweenVisitor visitor);
}

/// Callback type for visiting tweens in [AnimatedWidgetBaseState.forEachTween].
typedef TweenVisitor = Tween<dynamic>? Function(
  Tween<dynamic>? tween,
  dynamic targetValue,
  TweenConstructor constructor,
);

/// Callback type for constructing a new [Tween] from a target value.
typedef TweenConstructor = Tween<dynamic> Function(dynamic value);

/// An opacity that animates toward [opacity] whenever it changes.
///
/// The concrete implicit-animation widget behind most fade transitions.
/// When animations are disabled the opacity snaps to its target.
class AnimatedOpacity extends ImplicitlyAnimatedWidget {
  /// Creates an animated opacity transition toward [opacity].
  AnimatedOpacity({
    required this.opacity,
    required this.child,
    required super.duration,
    super.curve,
    super.motion,
    super.key,
  });

  /// The target opacity (clamped to `[0, 1]` when rendered).
  final double opacity;

  /// The child painted at [opacity].
  final Widget child;

  @override
  AnimatedWidgetBaseState<AnimatedOpacity> createState() =>
      _AnimatedOpacityState();
}

class _AnimatedOpacityState extends AnimatedWidgetBaseState<AnimatedOpacity> {
  Tween<double>? _opacity;

  @override
  void forEachTween(TweenVisitor visitor) {
    _opacity = visitor(
      _opacity,
      widget.opacity,
      (value) => Tween<double>(begin: value as double, end: value),
    ) as Tween<double>?;
  }

  @override
  Widget build(BuildContext context) {
    final value = (_opacity?.evaluate(controller) ?? widget.opacity).clamp(
      0.0,
      1.0,
    );
    return Opacity(opacity: value, child: widget.child);
  }
}
