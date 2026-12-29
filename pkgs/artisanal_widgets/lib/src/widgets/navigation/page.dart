/// Declarative page objects for Navigator 2.0-style routing.
///
/// A [Page] is an immutable description of one entry in a declarative
/// page stack (see `Navigator.pages`). The navigator creates a [Route]
/// for each page (once, cached by the page's key) and keeps the route
/// stack in sync with the page list across rebuilds.
library;

import '../core/framework.dart' show BuildContext;
import '../core/key.dart' show Key;
import '../core/widget.dart' show Widget;
import 'animation_style.dart' show AnimationStyle;
import 'route.dart' show PageRoute, PageTransitionBuilder, Route;
import 'route_settings.dart' show RouteSettings;

/// An immutable description of a single page in a declarative
/// navigation stack, mirroring Flutter's `Page`.
///
/// Pages are compared across rebuilds by their [key]: when a rebuild
/// supplies a page with the same key as an existing one, its existing
/// route (and route State) is retained even if the [Page] instance is
/// new — like widget reconciliation. Pages without a key are matched
/// positionally (by type, name, and index), so keyed pages are
/// recommended whenever pages can be inserted, removed, or reordered.
///
/// Subclasses implement [createRoute] to produce the [Route] that
/// renders the page, e.g.:
///
/// ```dart
/// final class DetailsPage extends Page<void> {
///   const DetailsPage({required this.itemId})
///     : super(name: '/details', key: ValueKey('/details/$itemId'));
///
///   final int itemId;
///
///   @override
///   Route<void> createRoute(BuildContext context) => PageRoute<void>(
///     builder: (_) => DetailsScreen(itemId),
///     settings: settings,
///   );
/// }
/// ```
abstract class Page<T> {
  /// Creates a page with the given identity and metadata.
  const Page({this.key, this.name, this.arguments, this.restorationId});

  /// Identity used to match this page across rebuilds. Two pages with
  /// equal keys are the same page (same route); changing the key
  /// creates a fresh route.
  final Key? key;

  /// Route name for this page, carried into the created route's
  /// [RouteSettings.name].
  final String? name;

  /// Arbitrary arguments carried into the created route's
  /// [RouteSettings.arguments].
  final Object? arguments;

  /// Restoration identifier, reserved for parity with Flutter's
  /// `Page.restorationId`. Route restoration is not implemented, so
  /// this is currently informational only.
  final String? restorationId;

  /// Settings derived from this page's [name]/[arguments], for use by
  /// [createRoute] implementations.
  RouteSettings get settings => RouteSettings(name: name, arguments: arguments);

  /// Creates the route that renders this page.
  ///
  /// Called at most once per page key by the navigator (the result is
  /// cached and reused while the page remains in the stack).
  Route<T> createRoute(BuildContext context);
}

/// The terminal analog of Flutter's `MaterialPage`: a concrete [Page]
/// whose [createRoute] builds a plain [PageRoute] around [child].
///
/// By default the route has no entrance transition (cf. Flutter's
/// `NoTransitionPage`); pass [animationStyle] and/or
/// [transitionBuilder] for an animated entrance (cf.
/// `CustomTransitionPage`).
final class TerminalPage<T> extends Page<T> {
  /// Creates a terminal page displaying [child].
  const TerminalPage({
    required this.child,
    super.key,
    super.name,
    super.arguments,
    super.restorationId,
    this.animationStyle,
    this.transitionBuilder,
  });

  /// The widget displayed by this page.
  final Widget child;

  /// Entrance animation style for the page route, if animated.
  final AnimationStyle? animationStyle;

  /// Custom entrance transition for the page route, if animated.
  final PageTransitionBuilder? transitionBuilder;

  @override
  Route<T> createRoute(BuildContext context) {
    return PageRoute<T>(
      builder: (_) => child,
      settings: settings,
      animationStyle: animationStyle,
      transitionBuilder: transitionBuilder,
    );
  }
}
