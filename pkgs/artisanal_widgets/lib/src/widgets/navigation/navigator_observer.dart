/// Observer pattern for navigation events.
///
/// Provides an abstract [NavigatorObserver] that can be subclassed to
/// listen for route push, pop, remove, and replace events.
library;

import 'route.dart';

/// An interface for observing the behavior of a [Navigator].
///
/// Subclass this and pass instances to [Navigator.observers] to receive
/// callbacks when routes are pushed, popped, removed, or replaced.
///
/// ```dart
/// class MyObserver extends NavigatorObserver {
///   @override
///   void didPush(Route route, Route? previousRoute) {
///     print('Pushed: ${route.settings.name}');
///   }
/// }
/// ```
abstract class NavigatorObserver {
  /// The navigator this observer is attached to.
  dynamic navigator;

  /// Called when a route is pushed onto the navigator.
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {}

  /// Called when a route is popped from the navigator.
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {}

  /// Called when a route is removed from the navigator.
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {}

  /// Called when a route is replaced in the navigator.
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {}
}

/// A [NavigatorObserver] that logs navigation events to the console.
///
/// Useful for debugging route transitions during development.
///
/// ```dart
/// Navigator(
///   observers: [LoggingNavigatorObserver()],
///   home: HomeScreen(),
/// )
/// ```
class LoggingNavigatorObserver extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    // ignore: avoid_print
    print(
      'Navigator push: ${route.settings.name ?? route.runtimeType} '
      '(previous: ${previousRoute?.settings.name ?? previousRoute?.runtimeType})',
    );
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    // ignore: avoid_print
    print(
      'Navigator pop: ${route.settings.name ?? route.runtimeType} '
      '(previous: ${previousRoute?.settings.name ?? previousRoute?.runtimeType})',
    );
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    // ignore: avoid_print
    print(
      'Navigator remove: ${route.settings.name ?? route.runtimeType} '
      '(previous: ${previousRoute?.settings.name ?? previousRoute?.runtimeType})',
    );
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    // ignore: avoid_print
    print(
      'Navigator replace: ${oldRoute?.settings.name ?? oldRoute?.runtimeType} '
      '-> ${newRoute?.settings.name ?? newRoute?.runtimeType}',
    );
  }
}

/// Lifecycle callbacks for a single route, delivered by [RouteObserver]
/// (mirrors Flutter's `RouteAware`).
abstract class RouteAware {
  /// Called when the route is pushed (immediately on subscribe, and
  /// when the route first enters the stack via the observer).
  void didPush() {}

  /// Called when a new route is pushed on top of this route.
  void didPushNext() {}

  /// Called when the route above this one is popped/removed,
  /// revealing this route again.
  void didPopNext() {}

  /// Called when this route is popped or removed.
  void didPop() {}
}

/// A [NavigatorObserver] that forwards lifecycle events to subscribed
/// [RouteAware]s (mirrors Flutter's `RouteObserver`).
class RouteObserver extends NavigatorObserver {
  final Map<Route<dynamic>, RouteAware> _listeners =
      <Route<dynamic>, RouteAware>{};

  /// Subscribes [routeAware] to lifecycle events for [route].
  /// [RouteAware.didPush] is invoked immediately.
  void subscribe(RouteAware routeAware, Route<dynamic> route) {
    _listeners[route] = routeAware;
    routeAware.didPush();
  }

  /// Removes [routeAware]'s subscription, if any.
  void unsubscribe(RouteAware routeAware) {
    _listeners.removeWhere((_, aware) => identical(aware, routeAware));
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute != null) {
      _listeners[previousRoute]?.didPushNext();
    }
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _listeners[route]?.didPop();
    _listeners.remove(route);
    if (previousRoute != null) {
      _listeners[previousRoute]?.didPopNext();
    }
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _listeners[route]?.didPop();
    _listeners.remove(route);
    if (previousRoute != null) {
      _listeners[previousRoute]?.didPopNext();
    }
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (oldRoute != null) {
      _listeners[oldRoute]?.didPop();
      _listeners.remove(oldRoute);
    }
    if (newRoute != null) {
      _listeners[newRoute]?.didPush();
    }
  }
}
