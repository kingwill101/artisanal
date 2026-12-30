/// Route classes for the navigation system.
///
/// Provides the route hierarchy: [Route] (abstract base), [PageRoute] (full-screen),
/// and [ModalRoute] (dialog/modal overlay with barrier).
library;

// ignore_for_file: prefer_initializing_formals
// Route/PageRoute constructors keep public parameter names backed
// by private fields (settings/builder refresh on page updates), so
// initializing formals would rename public API parameters.

import 'dart:async' show Completer;

import 'package:artisanal/runtime.dart' show Cmd;

import 'package:artisanal/style.dart' hide Padding, Align;

import '../animation/animation_controller.dart' show AnimationController;
import '../animation/animation_mixin.dart' show AnimationMixin;
import '../animation/animations.dart' show Animation;
import '../animation/curves.dart' show Curves;
import 'animation_style.dart' show AnimationStyle;
import '../components/component_style.dart' show CmdCallback;
import '../components/fade_modal_barrier.dart' show FadeModalBarrier;
import '../components/overlay.dart';
import '../core/framework.dart'
    show BuildContext, InheritedWidget, State, StatefulWidget;
import '../core/widget.dart';
import '../layout/_layout_core.dart';
import 'restoration.dart' show RestorationScope;
import 'route_settings.dart';

/// A builder that creates a widget for a route.
typedef RouteWidgetBuilder = Widget Function(BuildContext context);

/// A factory function that creates a route from settings.
///
/// Returns `null` if the factory cannot create a route for the given settings.
typedef RouteFactory = Route<dynamic>? Function(RouteSettings settings);

/// Generates the initial route stack for a deep-link [initialRoute]
/// (bottom-first), used instead of the default incremental segment
/// stack when provided to `Navigator.onGenerateInitialRoutes`.
typedef OnGenerateInitialRoutes = List<Route<dynamic>> Function(
  String initialRoute,
);

/// Exposes the nearest enclosing [Route] to descendants, so route
/// builders can read `Route.of(context).settings` (including
/// `pathParameters` captured by pattern routes). Installed by
/// `Navigator` around each route entry's subtree.
final class RouteScope extends InheritedWidget {
  RouteScope({required this.route, required super.child});

  final Route<dynamic> route;

  static Route<dynamic>? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<RouteScope>()?.route;

  @override
  bool updateShouldNotify(covariant RouteScope oldWidget) =>
      route != oldWidget.route;
}

/// Abstract base class for routes managed by a [Navigator].
///
/// A route represents a single screen or modal in the navigation stack.
/// Each route produces one or more [OverlayEntry] objects that are inserted
/// into the navigator's [Overlay].
///
/// Subclasses must implement [createOverlayEntries] to define what overlay
/// entries the route contributes.
abstract class Route<T> {
  /// Creates a route with the given [settings].
  Route({RouteSettings? settings})
    : _settings = settings ?? const RouteSettings();

  RouteSettings _settings;

  /// Metadata for this route (name, arguments).
  RouteSettings get settings => _settings;

  /// Replaces this route's metadata. Called by the navigator when
  /// a declarative page is retained with a new [Page] instance
  /// (same key), so `settings` reflects the latest page instead of
  /// the instance that created the route.
  void updateSettings(RouteSettings newSettings) => _settings = newSettings;

  /// The nearest enclosing route for [context], or null outside a
  /// navigator route subtree. Use `.settings.pathParameters` to read
  /// parameters captured by pattern routes (e.g. `/pulls/:number`).
  static Route<dynamic>? of(BuildContext context) => RouteScope.of(context);

  /// The overlay entries this route contributes to the navigator's overlay.
  final List<OverlayEntry> _overlayEntries = [];

  /// The overlay entries this route has created.
  List<OverlayEntry> get overlayEntries => List.unmodifiable(_overlayEntries);

  /// Back-reference to the [NavigatorState] managing this route.
  ///
  /// Set by the navigator when the route is installed.
  dynamic navigator;

  /// The [Completer] that completes when this route is popped.
  ///
  /// Set by the navigator during route push.
  Completer<T?>? completer;

  /// Creates a correctly-typed completer for this route's [T].
  ///
  /// The navigator erases routes to `Route<dynamic>` when installing
  /// declarative pages, where `Completer<dynamic>()` is not
  /// assignable to `Completer<T?>` for concrete `T` — virtual
  /// dispatch here yields the right type.
  Completer<T?> createCompleter() => Completer<T?>();

  /// Installs this route, creating its overlay entries.
  ///
  /// Called by the navigator when the route is pushed.
  void install() {
    _overlayEntries.addAll(createOverlayEntries());
  }

  /// Creates the overlay entries for this route.
  ///
  /// Subclasses must implement this to define what layers the route
  /// contributes to the overlay stack.
  Iterable<OverlayEntry> createOverlayEntries();

  /// Disposes this route, removing all its overlay entries.
  ///
  /// Called by the navigator when the route is removed from the stack.
  void dispose() {
    for (final entry in _overlayEntries) {
      entry.remove();
    }
    _overlayEntries.clear();
  }

  /// Whether this route can be popped.
  ///
  /// Override to prevent popping (e.g., for routes with unsaved changes).
  bool canPop() => true;

  /// Whether calling [Navigator.pop] when this route is current should do anything.
  RoutePopDisposition get popDisposition => RoutePopDisposition.pop;

  /// Whether calling [didPop] would return false.
  ///
  /// Routes that can handle pops internally (e.g., because they have their
  /// own stack of internal state) should return `true` here.
  bool get willHandlePopInternally => false;
}

/// Indicates whether the current route should be popped.
enum RoutePopDisposition {
  /// Pop the route.
  pop,

  /// Do not pop the route.
  doNotPop,

  /// Delegate this to the next level of navigation.
  bubble,
}

/// A full-screen page route.
///
/// Creates a single opaque [OverlayEntry] that renders the page content.
/// This is the standard route type for pushing a new screen.
///
/// ```dart
/// navigator.push(PageRoute(
///   builder: (context) => SettingsScreen(),
///   settings: RouteSettings(name: '/settings'),
/// ));
/// ```
/// Builds a page's [child] transformed by [animation] progress
/// (0→1 entrance). Mirrors Flutter's `transitionsBuilder` minus the
/// secondary animation.
typedef PageTransitionBuilder = Widget Function(
  BuildContext context,
  Animation<double> animation,
  Widget child,
);

class PageRoute<T> extends Route<T> {
  /// Creates a page route with the given [builder].
  ///
  /// When [animationStyle] or [transitionBuilder] is provided, the
  /// page animates in via an animation controller forwarded on
  /// install (pop is instantaneous; there is no reverse animation).
  PageRoute({
    required RouteWidgetBuilder builder,
    super.settings,
    AnimationStyle? animationStyle,
    PageTransitionBuilder? transitionBuilder,
  }) : _builder = builder,
       _animationStyle = animationStyle,
       _transitionBuilder = transitionBuilder;

  /// Builds the page content.
  ///
  RouteWidgetBuilder _builder;

  /// Builds the page content. Refreshed on declarative page updates
  /// via [updateContent]; there is no public setter.
  RouteWidgetBuilder get builder => _builder;

  AnimationStyle? _animationStyle;

  /// Entrance animation style (duration/curve); defaults apply when
  /// only [transitionBuilder] is provided.
  AnimationStyle? get animationStyle => _animationStyle;

  PageTransitionBuilder? _transitionBuilder;

  /// Customizes the entrance transition around the built page.
  PageTransitionBuilder? get transitionBuilder => _transitionBuilder;

  /// Refreshes the content of this (retained) route from an updated
  /// declarative page. Without this, the route's overlay entry keeps
  /// invoking the builder captured at creation time and the page
  /// content is frozen at its first build.
  void updateContent({
    required RouteWidgetBuilder builder,
    AnimationStyle? animationStyle,
    PageTransitionBuilder? transitionBuilder,
  }) {
    _builder = builder;
    _animationStyle = animationStyle;
    _transitionBuilder = transitionBuilder;
  }

  /// Wraps [child] in a RestorationScope when the route carries a
  /// restorationId (from Page.restorationId via settings).
  Widget _withRestorationScope(Widget child) {
    final id = settings.restorationId;
    return id == null
        ? child
        : RestorationScope(restorationId: id, child: child);
  }

  @override
  Iterable<OverlayEntry> createOverlayEntries() {
    // One entry whose builder re-reads the current animation
    // config each build, so transition changes applied via
    // updateContent take effect on retained routes instead of
    // being frozen by the branch chosen at install time.
    return [
      OverlayEntry(
        opaque: true,
        maintainState: true,
        builder: (context) => _buildContent(context),
      ),
    ];
  }

  Widget _buildContent(BuildContext context) {
    if (_animationStyle == null && _transitionBuilder == null) {
      return _withRestorationScope(_builder(context));
    }
    return _AnimatedPageFrame(
      animationStyle: _animationStyle,
      transitionBuilder: _transitionBuilder,
      builder: (c) => _withRestorationScope(_builder(c)),
    );
  }
}

/// Forward-only entrance animation frame for [PageRoute].
class _AnimatedPageFrame extends StatefulWidget {
  _AnimatedPageFrame({
    required this.builder,
    required this.animationStyle,
    required this.transitionBuilder,
  });

  final RouteWidgetBuilder builder;
  final AnimationStyle? animationStyle;
  final PageTransitionBuilder? transitionBuilder;

  @override
  State<_AnimatedPageFrame> createState() => _AnimatedPageFrameState();
}

class _AnimatedPageFrameState extends State<_AnimatedPageFrame>
    with AnimationMixin {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = createAnimationController(
      duration:
          widget.animationStyle?.duration ?? const Duration(milliseconds: 150),
      reverseDuration: widget.animationStyle?.reverseDuration,
    );
    _controller.addListener(() => setState(() {}));
  }

  @override
  Cmd? didUpdateWidget(_AnimatedPageFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A retained route's animation config may have been refreshed
    // via PageRoute.updateContent: durations apply live; curve
    // only affects an in-flight forward(), so it is not swapped.
    if (widget.animationStyle?.duration != oldWidget.animationStyle?.duration) {
      _controller.duration =
          widget.animationStyle?.duration ?? const Duration(milliseconds: 150);
    }
    if (widget.animationStyle?.reverseDuration !=
        oldWidget.animationStyle?.reverseDuration) {
      _controller.reverseDuration = widget.animationStyle?.reverseDuration;
    }
    return null;
  }

  @override
  Cmd? handleInit() {
    return _controller.forward(
      curve: widget.animationStyle?.curve ?? Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    final child = Builder(builder: widget.builder);
    final transitionBuilder = widget.transitionBuilder;
    if (transitionBuilder != null) {
      return transitionBuilder(context, _controller, child);
    }
    return Opacity(opacity: _controller.value.clamp(0.0, 1.0), child: child);
  }
}

/// A modal overlay route with an optional barrier.
///
/// Creates two [OverlayEntry] objects: a barrier entry (which can be
/// dismissible and/or animated) and a content entry positioned according
/// to the specified [alignment].
///
/// ```dart
/// navigator.push(ModalRoute(
///   builder: (context) => DialogContent(),
///   barrierDismissible: true,
///   barrierColor: Color.fromHex('#000000'),
///   alignment: Alignment.center,
/// ));
/// ```
@Deprecated(
  'Use DialogRoute via Navigator.of(context).showDialog() instead. '
  'Will be removed in a future release.',
)
class ModalRoute<T> extends Route<T> {
  /// Creates a modal route with the given [builder] and barrier options.
  ModalRoute({
    required this.builder,
    this.barrierDismissible = true,
    this.barrierColor,
    this.animateBarrier = true,
    this.barrierAnimationDuration = const Duration(milliseconds: 200),
    this.alignment = Alignment.center,
    this.width,
    this.height,
    super.settings,
  });

  /// Builds the modal content.
  final RouteWidgetBuilder builder;

  /// Whether tapping the barrier dismisses the modal.
  final bool barrierDismissible;

  /// The color of the barrier behind the modal.
  ///
  /// If `null`, no visible barrier color is rendered (but the barrier
  /// still intercepts taps when [barrierDismissible] is true).
  final Color? barrierColor;

  /// Whether to animate the barrier fade-in.
  final bool animateBarrier;

  /// Duration of the barrier fade animation.
  final Duration barrierAnimationDuration;

  /// Alignment of the modal content within the overlay.
  final Alignment alignment;

  /// Optional width constraint for the modal content.
  final num? width;

  /// Optional height constraint for the modal content.
  final num? height;

  /// Pops this modal route, completing it with the given [result].
  void _pop([T? result]) {
    final nav = navigator;
    if (nav != null) {
      nav.pop(result);
    }
  }

  @override
  Iterable<OverlayEntry> createOverlayEntries() {
    return [
      // Barrier entry
      _createBarrierEntry(),
      // Content entry
      OverlayEntry(
        opaque: false,
        maintainState: true,
        builder: (context) {
          Widget content = builder(context);

          // Apply size constraints if specified.
          if (width != null || height != null) {
            content = SizedBox(width: width, height: height, child: content);
          }

          return Align(alignment: alignment, child: content);
        },
      ),
    ];
  }

  OverlayEntry _createBarrierEntry() {
    return OverlayEntry(
      opaque: false,
      maintainState: false,
      builder: (context) {
        final CmdCallback? dismissCallback = barrierDismissible
            ? () {
                _pop();
                return null;
              }
            : null;

        if (barrierColor != null && animateBarrier) {
          // Animated colored barrier.
          return FadeModalBarrier(
            visible: true,
            color: barrierColor,
            duration: barrierAnimationDuration,
            dismissible: barrierDismissible,
            onDismiss: dismissCallback,
            child: SizedBox.shrink(),
          );
        } else if (barrierColor != null) {
          // Static colored barrier.
          Widget barrier = Container(
            color: barrierColor,
            width: double.infinity,
            height: double.infinity,
          );
          if (barrierDismissible) {
            barrier = GestureDetector(
              onTap: () {
                _pop();
                return null;
              },
              child: barrier,
            );
          }
          return barrier;
        } else if (barrierDismissible) {
          // Transparent dismissible barrier.
          return GestureDetector(
            onTap: () {
              _pop();
              return null;
            },
            child: SizedBox(width: double.infinity, height: double.infinity),
          );
        } else {
          // Transparent non-dismissible barrier.
          return SizedBox(width: double.infinity, height: double.infinity);
        }
      },
    );
  }
}
