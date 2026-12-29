/// Route information types for declarative routing (Navigator 2.0).
///
/// A [RouteInformation] describes a location (a [Uri] plus optional
/// opaque [RouteInformation.state]). A [RouteInformationParser]
/// converts it to and from the app's configuration type, and a
/// [RouteInformationProvider] supplies the current information to
/// `Router`.
library;

import 'dart:async' show FutureOr;

import '../animation/listenable.dart' show ValueListenable, ValueNotifier;
import '../core/framework.dart'
    show BuildContext, InheritedWidget, State, StatefulWidget;
import '../core/widget.dart' show Widget;

/// Immutable description of a location in the app's navigation state.
final class RouteInformation {
  /// Creates route information for [uri] with optional opaque [state]
  /// (typically the configuration the information was restored from).
  const RouteInformation({required this.uri, this.state});

  /// Creates route information from a [location] string such as
  /// `'/details?id=42'`.
  RouteInformation.fromLocation(String location, {this.state})
    : uri = Uri.parse(location);

  /// The location as a [Uri] (typically path-only, e.g. `/details/42`).
  final Uri uri;

  /// Opaque state associated with this location, carried through from
  /// `RouteInformationParser.restoreRouteInformation`.
  final Object? state;

  /// The location as a string.
  @Deprecated('Use uri instead')
  String get location => uri.toString();

  @override
  bool operator ==(Object other) =>
      other is RouteInformation && other.uri == uri && other.state == state;

  @override
  int get hashCode => Object.hash(uri, state);

  @override
  String toString() => 'RouteInformation($uri, $state)';
}

/// Converts between [RouteInformation] and the app's configuration
/// type `T`, mirroring Flutter's `RouteInformationParser`.
///
/// Subclass and pass to `Router(routeInformationParser:)`:
///
/// ```dart
/// final class AppRouteInformationParser
///     extends RouteInformationParser<AppConfiguration> {
///   @override
///   FutureOr<AppConfiguration> parseRouteInformation(info) =>
///       AppConfiguration.fromUri(info.uri);
///
///   @override
///   RouteInformation restoreRouteInformation(config) =>
///       RouteInformation(uri: config.toUri(), state: config);
/// }
/// ```
abstract class RouteInformationParser<T> {
  /// Parses [routeInformation] into a configuration.
  FutureOr<T> parseRouteInformation(RouteInformation routeInformation);

  /// Restores [RouteInformation] from [configuration], used to report
  /// the current location back to the [RouteInformationProvider] when
  /// the delegate's configuration changes. Return null to skip
  /// reporting (the location is then left as-is).
  RouteInformation? restoreRouteInformation(T configuration) => null;
}

/// Supplies the current [RouteInformation] to a `Router`, and accepts
/// updates reported by the router when the delegate's configuration
/// changes (mirrors Flutter's `RouteInformationProvider`).
///
/// Implementations are exposed to descendants via an inherited scope;
/// use [MemoryRouteInformationProvider] for a ready-made in-memory
/// provider, or implement this interface in a custom
/// [StatefulWidget] state.
abstract class RouteInformationProvider {
  /// The current route information as a listenable.
  ValueListenable<RouteInformation> get valueListenable;

  /// The current route information.
  RouteInformation get value;

  /// Called by `Router` when the delegate's configuration changed and
  /// should become the provider's current value. Implementations must
  /// not echo the update back as an external change (the router
  /// de-duplicates by uri/state).
  void routerReportsNewRouteInformation(RouteInformation routeInformation);

  /// Returns the nearest [RouteInformationProvider] ancestor.
  ///
  /// Throws a [StateError] if none is found.
  static RouteInformationProvider of(BuildContext context) {
    final provider = maybeOf(context);
    if (provider == null) {
      throw StateError(
        'RouteInformationProvider.of() called with a context that '
        'does not contain a RouteInformationProvider.',
      );
    }
    return provider;
  }

  /// Returns the nearest [RouteInformationProvider] ancestor, or null.
  static RouteInformationProvider? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<_RouteInformationScope>()
      ?.provider;
}

/// Inherited scope carrying a [RouteInformationProvider] to
/// descendants.
final class _RouteInformationScope extends InheritedWidget {
  _RouteInformationScope({required this.provider, required super.child});

  final RouteInformationProvider provider;

  @override
  bool updateShouldNotify(_RouteInformationScope oldWidget) =>
      provider != oldWidget.provider;
}

/// A [RouteInformationProvider] holding its value in memory, starting
/// from [initialRouteInformation].
///
/// This is the terminal analog of Flutter's
/// `PlatformRouteInformationProvider` (there is no OS/browser URL to
/// observe headlessly). Use
/// [MemoryRouteInformationProviderState.updateRouteInformation] to
/// simulate external deep links.
final class MemoryRouteInformationProvider extends StatefulWidget {
  /// Creates a provider starting at [initialRouteInformation].
  MemoryRouteInformationProvider({
    required this.initialRouteInformation,
    required this.child,
    super.key,
  });

  /// The route information the provider starts with.
  final RouteInformation initialRouteInformation;

  /// The subtree that can access this provider.
  final Widget child;

  /// Returns the [MemoryRouteInformationProviderState] ancestor.
  static MemoryRouteInformationProviderState of(BuildContext context) {
    final state = context
        .findAncestorStateOfType<MemoryRouteInformationProviderState>();
    if (state == null) {
      throw StateError(
        'MemoryRouteInformationProvider.of() called with a context '
        'that does not contain a MemoryRouteInformationProvider.',
      );
    }
    return state;
  }

  @override
  State<MemoryRouteInformationProvider> createState() =>
      MemoryRouteInformationProviderState();
}

/// State for [MemoryRouteInformationProvider]; also the
/// [RouteInformationProvider] implementation it exposes.
final class MemoryRouteInformationProviderState
    extends State<MemoryRouteInformationProvider>
    implements RouteInformationProvider {
  late final ValueNotifier<RouteInformation> _valueNotifier;

  @override
  void initState() {
    super.initState();
    _valueNotifier = ValueNotifier(widget.initialRouteInformation);
  }

  @override
  void dispose() {
    _valueNotifier.dispose();
    super.dispose();
  }

  @override
  ValueListenable<RouteInformation> get valueListenable => _valueNotifier;

  @override
  RouteInformation get value => _valueNotifier.value;

  @override
  void routerReportsNewRouteInformation(RouteInformation routeInformation) {
    _valueNotifier.value = routeInformation;
  }

  /// Replaces the current route information as if an external deep
  /// link arrived; listening routers re-parse it.
  void updateRouteInformation(RouteInformation routeInformation) {
    _valueNotifier.value = routeInformation;
  }

  @override
  Widget build(BuildContext context) =>
      _RouteInformationScope(provider: this, child: widget.child);
}
