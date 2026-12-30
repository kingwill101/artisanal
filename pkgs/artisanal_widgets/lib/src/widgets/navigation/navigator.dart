/// Navigator widget for managing a stack of routes.
///
/// Provides a Flutter-like navigation system adapted for the TEA
/// (The Elm Architecture) message-passing model used by artisanal_widgets.
library;

import 'dart:async' show Completer;

import 'package:artisanal/runtime.dart' show Cmd, Msg, KeyMsg;
import 'package:artisanal/style.dart' hide Padding, Align;

import '../components/overlay.dart';
import '../core/framework.dart' show BuildContext, State, StatefulWidget;
import '../core/key.dart' show Key, UniqueKey;
import '../core/widget.dart';
import '../focus/focus.dart' show FocusScope;
import '../layout/_layout_core.dart';
import '../theme/theme_scope.dart' show ThemeScope;
import 'navigator_observer.dart';
import 'page.dart' show Page, TerminalPage;
import 'pop_behavior.dart';
import 'route.dart';
import 'restoration.dart' show RestorationBucketScope;
import 'route_settings.dart';
import 'dialog_route.dart' show DialogRoute;
import 'animation_style.dart' show AnimationStyle;

/// A widget that manages a stack of [Route] objects.
///
/// The navigator maintains a route stack and provides methods to push
/// and pop routes, similar to Flutter's [Navigator]. Each route produces
/// overlay entries that are rendered in a layered [Overlay].
///
/// ## Basic usage
///
/// ```dart
/// Navigator(
///   home: HomeScreen(),
/// )
/// ```
///
/// ## Named routing
///
/// ```dart
/// Navigator(
///   initialRoute: '/',
///   routes: {
///     '/': (context) => HomeScreen(),
///     '/settings': (context) => SettingsScreen(),
///     '/profile': (context) => ProfileScreen(),
///   },
/// )
/// ```
///
/// ## Accessing the navigator
///
/// ```dart
/// Navigator.of(context).push(PageRoute(
///   builder: (context) => DetailScreen(),
/// ));
/// ```
/// Called when a page is removed from a declarative [Navigator]
/// (its route leaves the stack without `pop()` being the driver,
/// e.g. the page list shrank on rebuild, or its route was popped /
/// replaced / removed imperatively). Mirrors Flutter's
/// `DidRemovePageCallback`.
typedef DidRemovePageCallback = void Function(Page<dynamic> page);

class Navigator extends StatefulWidget {
  /// Creates a navigator.
  ///
  /// At least one of [home], [routes], or [onGenerateRoute] must be provided
  /// so the navigator can create an initial route.
  Navigator({
    this.home,
    this.routes,
    this.initialRoute,
    this.onGenerateRoute,
    this.onUnknownRoute,
    this.onGenerateInitialRoutes,
    this.pages,
    this.onPopPage,
    this.onDidRemovePage,
    this.popBehavior = const PopBehavior(),
    this.observers = const [],
    super.key,
  }) : assert(
         pages == null ||
             (home == null &&
                 routes == null &&
                 onGenerateRoute == null &&
                 onUnknownRoute == null &&
                 onGenerateInitialRoutes == null),
         'Navigator.pages cannot be combined with home, routes, '
         'onGenerateRoute, onUnknownRoute, or onGenerateInitialRoutes.',
       );

  /// The widget for the default route of the navigator.
  ///
  /// If provided, this is wrapped in a [PageRoute] with name `'/'`.
  final Widget? home;

  /// A map of named routes.
  ///
  /// Each key is a route name (e.g., `'/settings'`) and each value
  /// is a builder function that creates the route's widget.
  final Map<String, Widget Function(BuildContext)>? routes;

  /// The name of the first route to display.
  ///
  /// Defaults to `'/'`. If [routes] or [onGenerateRoute] can handle
  /// this route, it will be pushed on initialization.
  final String? initialRoute;

  /// Called to generate a route for a given [RouteSettings].
  ///
  /// Used when the named route is not found in [routes].
  final RouteFactory? onGenerateRoute;

  /// Called when [onGenerateRoute] fails to generate a route.
  ///
  /// Typically used to show a "404" or "not found" screen.
  final RouteFactory? onUnknownRoute;

  /// Called to generate the initial route stack for [initialRoute]
  /// (e.g. a deep link), returning the routes to install bottom-first
  /// (so Back from a deep-linked detail lands on its parent list).
  /// When provided, it takes precedence over the default incremental
  /// segment stack built from [initialRoute].
  final OnGenerateInitialRoutes? onGenerateInitialRoutes;

  /// The declarative page stack (Navigator 2.0 style), bottom-first.
  ///
  /// When provided, the route stack is derived from this list: each
  /// [Page] gets a route via `Page.createRoute` (cached by page key),
  /// and rebuilds reconcile the stack — new pages are pushed,
  /// vanished pages removed (with [onDidRemovePage] notified), and
  /// retained pages keep their routes and State. Cannot be combined
  /// with [home]/[routes]/[onGenerateRoute]/[onUnknownRoute]/
  /// [onGenerateInitialRoutes].
  final List<Page<dynamic>>? pages;

  /// Consulted before a declarative page's route is popped by
  /// [NavigatorState.pop] (including Escape via pop behavior).
  ///
  /// Return `true` to allow the pop (the delegate is expected to
  /// drop the page from [pages] on the next rebuild), `false` to
  /// veto it (the route stays). When null, pops are allowed.
  /// Mirrors Flutter's `onPopPage`.
  final bool Function(Route<dynamic> route, dynamic result)? onPopPage;

  /// Called when a declarative page leaves the stack (see
  /// [DidRemovePageCallback]). Mirrors Flutter's `onDidRemovePage`.
  final DidRemovePageCallback? onDidRemovePage;

  /// Configuration for keyboard-triggered pop behavior.
  final PopBehavior popBehavior;

  /// Observers that receive notifications of route changes.
  final List<NavigatorObserver> observers;

  /// Returns the [NavigatorState] from the closest [Navigator]
  /// ancestor, or the root navigator when [rootNavigator] is true.
  ///
  /// Throws a [StateError] if no [Navigator] ancestor is found.
  static NavigatorState of(BuildContext context, {bool rootNavigator = false}) {
    final state = maybeOf(context, rootNavigator: rootNavigator);
    if (state == null) {
      throw StateError(
        'Navigator.of() called with a context that does not contain '
        'a Navigator.',
      );
    }
    return state;
  }

  /// Returns the [NavigatorState] from the closest [Navigator]
  /// ancestor (or the outermost one when [rootNavigator] is true),
  /// or `null` if no [Navigator] ancestor exists.
  static NavigatorState? maybeOf(
    BuildContext context, {
    bool rootNavigator = false,
  }) {
    return rootNavigator
        ? context.findRootAncestorStateOfType<NavigatorState>()
        : context.findAncestorStateOfType<NavigatorState>();
  }

  @override
  State<Navigator> createState() => NavigatorState();
}

/// State for [Navigator], providing route stack management.
///
/// Access this via [Navigator.of(context)] to push, pop, and manage routes.
class NavigatorState extends State<Navigator> {
  final List<Route<dynamic>> _routes = [];
  final Map<Route<dynamic>, Completer<dynamic>> _routeCompleters = {};
  final Map<OverlayEntry, Key> _entryKeys = {};

  // Declarative (pages) bookkeeping: route -> current page instance,
  // effective page key -> route, and the effective keys in stack order.
  final Map<Route<dynamic>, Page<dynamic>> _routePages = {};
  final Map<Key, Route<dynamic>> _pageRoutes = {};
  final List<Key> _pageKeys = [];

  // In-memory restoration bucket for page routes when no ancestor
  // RestorationBucketScope supplies one (see restoration.dart).
  final Map<String, Object?> _restorationBucket = {};

  @override
  void initState() {
    super.initState();
    // Attach observers.
    for (final observer in widget.observers) {
      observer.navigator = this;
    }
    _initializeRoutes();
  }

  @override
  void dispose() {
    // Dispose all routes.
    for (final route in _routes.reversed.toList()) {
      route.dispose();
    }
    _routes.clear();
    _entryKeys.clear();
    _routePages.clear();
    _pageRoutes.clear();
    _pageKeys.clear();
    // Complete any pending futures with null.
    for (final completer in _routeCompleters.values) {
      if (!completer.isCompleted) {
        completer.complete(null);
      }
    }
    _routeCompleters.clear();
    // Detach observers.
    for (final observer in widget.observers) {
      observer.navigator = null;
    }
    super.dispose();
  }

  @override
  Cmd? didUpdateWidget(Navigator oldWidget) {
    super.didUpdateWidget(oldWidget);
    assert(
      oldWidget.pages == null || widget.pages != null,
      'Navigator.pages cannot switch from non-null to null '
      '(declarative-to-imperative); keep pages non-null or rebuild '
      'the Navigator with a new key.',
    );
    if (widget.pages != null) _reconcilePages(widget.pages!);
    return null;
  }

  /// Throws a [StateError] if [keys] contains a duplicate. Unlike
  /// an assert, this also fires in release mode, where duplicate
  /// page keys would otherwise corrupt the route stack silently.
  void _checkDuplicatePageKeys(List<Key> keys) {
    final seen = <Key>{};
    for (final key in keys) {
      if (!seen.add(key)) {
        throw StateError(
          'Duplicate page key in Navigator.pages: $key. '
          'Page keys must be unique within the page list.',
        );
      }
    }
  }

  /// Effective keys for [newPages], matched against installed pages.
  ///
  /// Keyed pages match by key. Unkeyed pages claim the first
  /// still-unclaimed installed unkeyed page of the same
  /// runtimeType (subsequence matching, mirroring Flutter), so
  /// inserting or removing an unkeyed page does not reshuffle the
  /// survivors' routes. Unmatched unkeyed pages get a fresh
  /// [UniqueKey]; later rebuilds find them through the same queue.
  List<Key> _computeEffectivePageKeys(List<Page<dynamic>> newPages) {
    final unclaimedUnkeyed = <(Key, Type)>[];
    for (final key in _pageKeys) {
      final route = _pageRoutes[key];
      final installed = route == null ? null : _routePages[route];
      if (installed != null && installed.key == null) {
        unclaimedUnkeyed.add((key, installed.runtimeType));
      }
    }
    final keys = <Key>[];
    for (final page in newPages) {
      final keyed = page.key;
      if (keyed != null) {
        keys.add(keyed);
      } else {
        final index = unclaimedUnkeyed.indexWhere(
          (entry) => entry.$2 == page.runtimeType,
        );
        keys.add(
          index >= 0 ? unclaimedUnkeyed.removeAt(index).$1 : UniqueKey(),
        );
      }
    }
    _checkDuplicatePageKeys(keys);
    return keys;
  }

  void _installInitialPages() {
    final pages = widget.pages!;
    final keys = [for (final page in pages) page.key ?? UniqueKey()];
    _checkDuplicatePageKeys(keys);
    for (var i = 0; i < pages.length; i++) {
      final route = pages[i].createRoute(context);
      route.completer ??= route.createCompleter();
      _routeCompleters[route] = route.completer!;
      _installRoute(route);
      final key = keys[i];
      _pageRoutes[key] = route;
      _routePages[route] = pages[i];
      _pageKeys.add(key);
    }
  }

  /// Reconciles the route stack with a new declarative page list:
  /// creates routes for new pages, removes routes for vanished
  /// pages, and reorders retained page routes to match the list.
  /// Imperative (non-page) routes keep their slots.
  void _reconcilePages(List<Page<dynamic>> newPages) {
    final newKeys = _computeEffectivePageKeys(newPages);

    final desired = <Route<dynamic>>[];
    final added = <Route<dynamic>>[];
    for (var i = 0; i < newPages.length; i++) {
      final key = newKeys[i];
      var route = _pageRoutes[key];
      if (route == null) {
        route = newPages[i].createRoute(context);
        route.completer ??= route.createCompleter();
        _routeCompleters[route] = route.completer!;
        _installRoute(route);
        _pageRoutes[key] = route;
        added.add(route);
      }
      _routePages[route] = newPages[i];
      // Retained route: refresh its content from the updated page so
      // the route does not keep rendering the first page's child.
      final page = newPages[i];
      if (route is PageRoute && page is TerminalPage) {
        route.updateContent(
          builder: (_) => page.child,
          animationStyle: page.animationStyle,
          transitionBuilder: page.transitionBuilder,
        );
      }
      desired.add(route);
    }

    final newKeySet = newKeys.toSet();
    for (final key in _pageKeys.where((k) => !newKeySet.contains(k)).toList()) {
      final route = _pageRoutes[key];
      if (route == null) continue;
      _removeRouteObject(route, markDirty: false);
      _notifyPageRemoved(route);
    }
    _pageKeys
      ..clear()
      ..addAll(newKeys);

    _reorderDeclarativeRoutes(desired);

    for (final route in added) {
      final index = _routes.indexOf(route);
      final previousRoute = index > 0 ? _routes[index - 1] : null;
      for (final observer in widget.observers) {
        observer.didPush(route, previousRoute);
      }
    }
  }

  /// Places [desired] page routes into the slots previously occupied
  /// by page routes (in order), keeping imperative routes in place;
  /// leftover desired routes (new pages beyond the old count) go on
  /// top.
  void _reorderDeclarativeRoutes(List<Route<dynamic>> desired) {
    var next = 0;
    final result = <Route<dynamic>>[];
    for (final route in _routes) {
      if (_routePages.containsKey(route)) {
        if (next < desired.length) result.add(desired[next++]);
      } else {
        result.add(route);
      }
    }
    while (next < desired.length) {
      result.add(desired[next++]);
    }
    _routes
      ..clear()
      ..addAll(result);
  }

  /// Stops tracking [route] as a page route and notifies
  /// `onDidRemovePage`. No-op for imperative routes.
  void _notifyPageRemoved(Route<dynamic> route) {
    final page = _routePages.remove(route);
    if (page == null) return;
    Key? foundKey;
    _pageRoutes.removeWhere((key, value) {
      if (identical(value, route)) {
        foundKey = key;
        return true;
      }
      return false;
    });
    if (foundKey != null) _pageKeys.remove(foundKey);
    widget.onDidRemovePage?.call(page);
  }

  void _initializeRoutes() {
    if (widget.pages != null) {
      _installInitialPages();
    } else if (widget.onGenerateInitialRoutes != null &&
        widget.initialRoute != null) {
      for (final route in widget.onGenerateInitialRoutes!(
        widget.initialRoute!,
      )) {
        route.completer ??= route.createCompleter();
        _routeCompleters[route] = route.completer!;
        _installRoute(route);
      }
    } else if (widget.home != null) {
      // Push the home widget as the initial route.
      final route = PageRoute<void>(
        builder: (_) => widget.home!,
        settings: const RouteSettings(name: '/'),
      );
      _installRoute(route);
    } else if (widget.initialRoute != null) {
      _buildInitialRouteStack(widget.initialRoute!);
    } else if (widget.routes != null && widget.routes!.containsKey('/')) {
      // Use the '/' route from the routes map.
      final route = PageRoute<void>(
        builder: widget.routes!['/']!,
        settings: const RouteSettings(name: '/'),
      );
      _installRoute(route);
    }
  }

  void _buildInitialRouteStack(String routeName) {
    // Split path segments and push routes incrementally.
    // e.g., '/a/b/c' → push '/', '/a', '/a/b', '/a/b/c'
    final segments = routeName.split('/').where((s) => s.isNotEmpty).toList();

    if (segments.isEmpty) {
      // Just push '/'
      final route = _createRoute(const RouteSettings(name: '/'));
      if (route != null) _installRoute(route);
      return;
    }

    var currentPath = '';
    for (final segment in segments) {
      currentPath = '$currentPath/$segment';
      final route = _createRoute(RouteSettings(name: currentPath));
      if (route != null) _installRoute(route);
    }

    // If no routes were pushed, try the full path as a single route.
    if (_routes.isEmpty) {
      final route = _createRoute(RouteSettings(name: routeName));
      if (route != null) _installRoute(route);
    }
  }

  Route<dynamic>? _createRoute(RouteSettings settings) {
    // Try named routes map first (exact match, then pattern match).
    if (widget.routes != null && settings.name != null) {
      final builder = widget.routes![settings.name!];
      if (builder != null) {
        return PageRoute<dynamic>(builder: builder, settings: settings);
      }
      // Pattern routes: keys like '/pulls/:number/comments' capture
      // path parameters into the settings passed to the route.
      for (final entry in widget.routes!.entries) {
        final params = RouteSettings.matchPattern(entry.key, settings.name!);
        if (params != null) {
          return PageRoute<dynamic>(
            builder: entry.value,
            settings: settings.copyWith(pathParameters: params),
          );
        }
      }
    }

    // Try onGenerateRoute.
    if (widget.onGenerateRoute != null) {
      final route = widget.onGenerateRoute!(settings);
      if (route != null) return route;
    }

    // Try onUnknownRoute.
    if (widget.onUnknownRoute != null) {
      return widget.onUnknownRoute!(settings);
    }

    return null;
  }

  void _installRoute(Route<dynamic> route) {
    route.navigator = this;
    route.install();
    _routes.add(route);
    // Assign a stable key to each overlay entry so that element
    // reconciliation can match entries across position changes.
    for (final entry in route.overlayEntries) {
      _entryKeys[entry] = UniqueKey();
    }
  }

  // ---------------------------------------------------------------------------
  // Public navigation API
  // ---------------------------------------------------------------------------

  /// Pushes a [route] onto the navigation stack.
  ///
  /// Returns a [Future] that completes with the result value when the
  /// route is popped.
  Future<T?> push<T>(Route<T> route) => _push<T>(route);

  Future<T?> _push<T>(Route<T> route, {bool notifyDidPush = true}) {
    final completer = Completer<T?>();
    route.completer = completer;
    _routeCompleters[route] = completer;

    final previousRoute = _routes.isNotEmpty ? _routes.last : null;
    _installRoute(route);

    setState(() {});

    if (notifyDidPush) {
      for (final observer in widget.observers) {
        observer.didPush(route, previousRoute);
      }
    }

    return completer.future;
  }

  /// Pushes a named route onto the navigation stack.
  ///
  /// The route is created from the [Navigator.routes] map or
  /// [Navigator.onGenerateRoute] factory.
  Future<T?> pushNamed<T>(String routeName, {Object? arguments}) {
    final settings = RouteSettings(name: routeName, arguments: arguments);
    final route = _createRoute(settings);
    if (route == null && widget.onUnknownRoute != null) {
      return push<T>(widget.onUnknownRoute!(settings) as Route<T>);
    }
    if (route == null) {
      throw StateError(
        'Navigator.pushNamed called with a route name that could not be '
        'resolved: "$routeName".',
      );
    }
    return push<T>(route as Route<T>);
  }

  /// Pushes a widget directly as a [PageRoute].
  ///
  /// Convenience method that wraps [widget] in a [PageRoute].
  Future<T?> pushWidget<T>(Widget child, {String? name}) {
    return push<T>(
      PageRoute<T>(
        builder: (_) => child,
        settings: RouteSettings(name: name),
      ),
    );
  }

  /// Pushes a [route] and removes the current top route.
  ///
  /// The [result] is used to complete the previous route's future.
  Future<T?> pushReplacement<T, TO>(Route<T> route, {TO? result}) {
    // Remove the current route first (without triggering rebuild
    // yet), then install the replacement. Observers receive a
    // single didReplace for the pair — not didRemove + didPush —
    // matching the NavigatorObserver contract.
    Route<dynamic>? replaced;
    if (_routes.isNotEmpty) {
      replaced = _removeTopRoute(result: result, notify: false);
    }
    if (replaced == null) return push<T>(route);
    final future = _push<T>(route, notifyDidPush: false);
    for (final observer in widget.observers) {
      observer.didReplace(newRoute: route, oldRoute: replaced);
    }
    return future;
  }

  /// Pushes a named route and removes the current top route.
  Future<T?> pushReplacementNamed<T, TO>(
    String routeName, {
    Object? arguments,
    TO? result,
  }) {
    final settings = RouteSettings(name: routeName, arguments: arguments);
    final route = _createRoute(settings);
    if (route == null) {
      throw StateError(
        'Navigator.pushReplacementNamed called with a route name that could '
        'not be resolved: "$routeName".',
      );
    }
    return pushReplacement<T, TO>(route as Route<T>, result: result);
  }

  /// Pops the current route, optionally returning a [result].
  ///
  /// The result is used to complete the [Future] returned by [push].
  void pop<T>([T? result]) {
    if (_routes.isEmpty) return;

    final route = _routes.last;

    // Declarative pages: consult onPopPage before popping; a false
    // return vetoes the pop (the delegate keeps the page).
    final onPopPage = widget.onPopPage;
    if (onPopPage != null && _routePages.containsKey(route)) {
      if (!onPopPage(route, result)) return;
    }
    final previousRoute = _routes.length > 1
        ? _routes[_routes.length - 2]
        : null;

    // Clean up entry keys before disposing (dispose clears overlayEntries).
    for (final entry in route.overlayEntries) {
      _entryKeys.remove(entry);
    }

    _routes.removeLast();
    route.dispose();

    // Complete the route's future.
    final completer = _routeCompleters.remove(route);
    if (completer != null && !completer.isCompleted) {
      completer.complete(result);
    }

    setState(() {});

    for (final observer in widget.observers) {
      observer.didPop(route, previousRoute);
    }
    _notifyPageRemoved(route);
  }

  /// Whether the navigator can pop the current route.
  ///
  /// Returns `true` if there are at least two routes on the stack and
  /// the current route's [Route.canPop] returns `true`.
  bool canPop() {
    if (_routes.length <= 1) return false;
    final currentRoute = _routes.last;
    if (!currentRoute.canPop()) return false;

    // Check PopBehavior.canPop if provided.
    final popCanPop = widget.popBehavior.canPop;
    if (popCanPop != null && !popCanPop(currentRoute)) return false;

    return true;
  }

  /// Pops routes until [predicate] returns `true` for a route.
  ///
  /// The route for which [predicate] returns `true` is NOT popped.
  void popUntil(bool Function(Route<dynamic>) predicate) {
    while (_routes.isNotEmpty && !predicate(_routes.last)) {
      final lengthBefore = _routes.length;
      pop();
      // A vetoed pop (onPopPage false) must not spin forever.
      if (_routes.length == lengthBefore) break;
    }
  }

  /// If the top route can be popped (see [canPop]), pops it with
  /// [result] and returns true; otherwise returns false without
  /// changing the stack.
  bool maybePop<T>([T? result]) {
    if (!canPop()) return false;
    pop(result);
    return true;
  }

  /// Pushes [route], then removes every route below it until
  /// [predicate] returns true for the route below the new top (that
  /// route is kept). Removed routes' futures complete with null and
  /// observers receive `didRemove`.
  Future<T?> pushAndRemoveUntil<T>(
    Route<T> route,
    bool Function(Route<dynamic>) predicate,
  ) {
    final future = push<T>(route);
    _removeBelowTopUntil(predicate);
    return future;
  }

  /// Named variant of [pushAndRemoveUntil].
  Future<T?> pushNamedAndRemoveUntil<T>(
    String routeName,
    bool Function(Route<dynamic>) predicate, {
    Object? arguments,
  }) {
    final settings = RouteSettings(name: routeName, arguments: arguments);
    final route = _createRoute(settings);
    if (route == null) {
      throw StateError(
        'Navigator.pushNamedAndRemoveUntil called with a route name '
        'that could not be resolved: "$routeName".',
      );
    }
    return pushAndRemoveUntil<T>(route as Route<T>, predicate);
  }

  void _removeBelowTopUntil(bool Function(Route<dynamic>) predicate) {
    while (_routes.length > 1 && !predicate(_routes[_routes.length - 2])) {
      _removeRouteAt(_routes.length - 2);
    }
  }

  /// Removes [route] from the stack wherever it sits, completing its
  /// future with null and notifying observers (`didRemove`).
  /// No-op when [route] is not on the stack.
  void removeRoute(Route<dynamic> route) {
    final index = _routes.indexOf(route);
    if (index < 0) return;
    _removeRouteAt(index);
  }

  /// Removes the route directly below [anchor]. Throws a
  /// [StateError] when [anchor] is not on the stack.
  void removeRouteBelow(Route<dynamic> anchor) {
    final index = _routes.indexOf(anchor);
    if (index < 0) {
      throw StateError(
        'Navigator.removeRouteBelow called with a route that is not '
        'on the stack.',
      );
    }
    if (index == 0) return;
    _removeRouteAt(index - 1);
  }

  Route<dynamic>? _removeRouteAt(int index) {
    if (index < 0 || index >= _routes.length) return null;
    final route = _removeRouteObject(_routes[index]);
    if (route != null) _notifyPageRemoved(route);
    return route;
  }

  /// Removes [route] from wherever it sits on the stack, completing
  /// its future with null and notifying observers (`didRemove`).
  Route<dynamic>? _removeRouteObject(
    Route<dynamic> route, {
    bool markDirty = true,
  }) {
    final index = _routes.indexOf(route);
    if (index < 0) return null;
    _routes.removeAt(index);
    final previousRoute = index > 0 ? _routes[index - 1] : null;
    for (final entry in route.overlayEntries) {
      _entryKeys.remove(entry);
    }
    route.dispose();
    final completer = _routeCompleters.remove(route);
    if (completer != null && !completer.isCompleted) {
      completer.complete(null);
    }
    if (markDirty) setState(() {});
    for (final observer in widget.observers) {
      observer.didRemove(route, previousRoute);
    }
    return route;
  }

  /// Shows a modal dialog by pushing a [DialogRoute].
  ///
  /// Returns a [Future] that completes with the dialog's result when
  /// the dialog is dismissed.
  ///
  /// ```dart
  /// final result = await Navigator.of(context).showDialog<bool>(
  ///   builder: (context) => ConfirmDialog(),
  /// );
  /// ```
  Future<T?> showDialog<T>({
    required RouteWidgetBuilder builder,
    bool barrierDismissible = true,
    Color? barrierColor,
    String? barrierLabel,
    bool useSafeArea = true,
    Alignment alignment = Alignment.center,
    num? width,
    num? height,
    RouteSettings? routeSettings,
    AnimationStyle? animationStyle,
  }) {
    final capturedTheme = ThemeScope.maybeOf(context);
    final route = DialogRoute<T>(
      builder: builder,
      barrierDismissible: barrierDismissible,
      barrierColor: barrierColor,
      barrierLabel: barrierLabel,
      useSafeArea: useSafeArea,
      alignment: alignment,
      width: width,
      height: height,
      animationStyle: animationStyle,
      capturedTheme: capturedTheme,
      settings: routeSettings ?? RouteSettings(name: DialogRoute.routeName),
    );
    return push<T>(route);
  }

  /// The current route stack (read-only).
  List<Route<dynamic>> get routes => List.unmodifiable(_routes);

  // ---------------------------------------------------------------------------
  // Internal
  // ---------------------------------------------------------------------------

  Route<dynamic>? _removeTopRoute<TO>({TO? result, bool notify = true}) {
    if (_routes.isEmpty) return null;

    final route = _routes.removeLast();
    final previousRoute = _routes.isNotEmpty ? _routes.last : null;

    // Clean up entry keys before disposing (dispose clears overlayEntries).
    for (final entry in route.overlayEntries) {
      _entryKeys.remove(entry);
    }

    route.dispose();

    // Complete the route's future.
    final completer = _routeCompleters.remove(route);
    if (completer != null && !completer.isCompleted) {
      completer.complete(result);
    }

    if (notify) {
      for (final observer in widget.observers) {
        observer.didRemove(route, previousRoute);
      }
    }
    _notifyPageRemoved(route);
    return route;
  }

  Cmd? _popFor(KeyMsg msg) {
    if (!canPop()) {
      return null;
    }

    if (widget.popBehavior.shouldPop(msg)) {
      final currentRoute = _routes.last;

      if (currentRoute.willHandlePopInternally) {
        return null;
      }

      final popCanPop = widget.popBehavior.canPop;
      if (popCanPop != null && !popCanPop(currentRoute)) {
        return null;
      }

      if (currentRoute.popDisposition == RoutePopDisposition.doNotPop) {
        return null;
      }

      final onPopInvoked = widget.popBehavior.onPopInvoked;
      if (onPopInvoked != null) {
        onPopInvoked(currentRoute).then((shouldPop) {
          if (shouldPop && _routes.contains(currentRoute)) {
            pop();
          }
        });
        return null;
      }

      pop();
      return null;
    }

    return null;
  }

  @override
  Cmd? handleIntercept(Msg msg) {
    return null;
  }

  @override
  Cmd? handleUpdate(Msg msg) {
    if (msg is KeyMsg) {
      return _popFor(msg);
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    // Collect all overlay entries from all routes, keeping each
    // entry's owning route so builders can look it up via Route.of.
    final entries = <OverlayEntry>[];
    final entryRoutes = <Route<dynamic>>[];
    for (final route in _routes) {
      entries.addAll(route.overlayEntries);
      entryRoutes.addAll([for (final _ in route.overlayEntries) route]);
    }

    if (entries.isEmpty) {
      return SizedBox.shrink();
    }

    // Find the lowest opaque entry — everything from there upward is visible.
    var opaqueIndex = 0;
    for (var i = entries.length - 1; i >= 0; i--) {
      if (entries[i].opaque) {
        opaqueIndex = i;
        break;
      }
    }

    // Build children list using _RouteEntry wrappers with stable keys.
    // Offstage entries come first and active entries come last.
    // Element.dispatch walks children in reverse order for KeyMsg (one-winner
    // policy), so placing active entries last ensures they receive keyboard
    // input before offstage entries.
    // Offstage entries remain mounted but do not paint or participate in
    // pointer hit testing. A zero-size request alone cannot hide a child
    // under StackFit.expand's tight viewport constraints.
    //
    // Using a single _RouteEntry type with a stable Key for each entry
    // ensures Widget.canUpdate returns true when an entry transitions
    // between active↔offstage (same runtimeType + same Key). The
    // _RouteEntry.build() always returns the same visibility wrapper structure,
    // keeping the subtree structure identical and preserving child
    // State objects and pending Futures.
    final children = <Widget>[];

    // Offstage entries first (below opaqueIndex, maintainState only).
    for (var i = 0; i < opaqueIndex; i++) {
      if (entries[i].maintainState) {
        final key = _entryKeys[entries[i]];
        children.add(
          _RouteEntry(
            key: key,
            route: entryRoutes[i],
            offstage: true,
            child: Builder(builder: (ctx) => entries[i].builder(ctx)),
          ),
        );
      }
    }

    // Active entries last (from opaqueIndex onward).
    for (var i = opaqueIndex; i < entries.length; i++) {
      final key = _entryKeys[entries[i]];
      children.add(
        _RouteEntry(
          key: key,
          route: entryRoutes[i],
          child: Builder(builder: (ctx) => entries[i].builder(ctx)),
        ),
      );
    }

    // Always use a Stack — even for a single child — so the element tree
    // structure remains stable across push/pop cycles and State objects
    // are preserved rather than disposed and re-created.
    final result = Stack(fit: StackFit.expand, children: children);

    // Supply the in-memory restoration bucket for page routes,
    // unless an ancestor RestorationBucketScope already provides
    // one (which then survives Navigator rebuilds).
    final scoped = RestorationBucketScope.findBucket(context) != null
        ? result
        : RestorationBucketScope(bucket: _restorationBucket, child: result);

    // Wrap in FocusScope to trap focus in the navigator.
    return FocusScope(isTrapped: true, child: scoped);
  }
}

// ---------------------------------------------------------------------------
// Private helpers
// ---------------------------------------------------------------------------

/// A keyed wrapper for route overlay entries in the [Navigator] stack.
///
/// Using a single widget type for both active and offstage entries ensures
/// that [Widget.canUpdate] returns `true` when an entry transitions between
/// active and offstage states (same `runtimeType` + same [Key]). This
/// preserves the element tree (and thus [State] objects and pending Futures)
/// across push/pop operations.
///
/// When [offstage] is `true`:
/// - Painting and pointer hit testing are disabled.
/// - The child remains mounted with the same wrapper structure.
class _RouteEntry extends StatefulWidget {
  _RouteEntry({
    required this.child,
    required this.route,
    this.offstage = false,
    super.key,
  });

  final Widget child;
  final Route<dynamic> route;
  final bool offstage;

  @override
  State<_RouteEntry> createState() => _RouteEntryState();
}

class _RouteEntryState extends State<_RouteEntry> {
  @override
  Widget build(BuildContext context) {
    return RouteScope(
      route: widget.route,
      child: IgnorePointer(
        ignoring: widget.offstage,
        child: Opacity(opacity: widget.offstage ? 0 : 1, child: widget.child),
      ),
    );
  }

  @override
  Cmd? handleIntercept(Msg msg) {
    return null;
  }
}
