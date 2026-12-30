/// Declarative routing: [Router] plus [RouterDelegate].
///
/// Mirrors Flutter's Navigator 2.0 API:
///
/// - [RouteInformationParser] converts [RouteInformation] (from a
///   [RouteInformationProvider]) to/from the app configuration type.
/// - [RouterDelegate] owns the current configuration, builds the
///   widget tree (typically a `Navigator` with declarative pages),
///   and notifies listeners when the configuration changes.
/// - [Router] wires the three together: external route changes are
///   parsed and applied via `setNewRoutePath`, delegate changes are
///   restored back to route information, and (when a
///   [BackButtonDispatcher] is provided) Escape is routed through
///   the back-button priority stack to `delegate.popRoute()`.
library;

import 'dart:async' show Future, FutureOr;

import 'package:artisanal/runtime.dart' show Cmd, KeyMsg, Msg;
import 'package:artisanal/terminal.dart' show KeyType;

import '../animation/listenable.dart' show Listenable;
import '../core/framework.dart' show BuildContext, State, StatefulWidget;
import '../core/widget.dart' show Widget;
import '../layout/_layout_core.dart' show SizedBox;
import 'back_button_dispatcher.dart'
    show BackButtonDispatcher, ChildBackButtonDispatcher;
import 'route_information.dart'
    show RouteInformation, RouteInformationParser, RouteInformationProvider;

/// Owns the current navigation configuration and builds the routed
/// widget tree, mirroring Flutter's `RouterDelegate`.
///
/// Implement with the listenable mixin, like Flutter:
///
/// ```dart
/// final class AppRouterDelegate extends RouterDelegate<AppConfig>
///     with ChangeNotifier {
///   AppConfig _config = AppConfig.home;
///
///   @override
///   AppConfig get currentConfiguration => _config;
///
///   @override
///   FutureOr<void> setNewRoutePath(AppConfig config) {
///     _config = config;
///     notifyListeners();
///   }
///
///   @override
///   Widget build(BuildContext context) => Navigator(
///     pages: _config.toPages(),
///     onPopPage: (route, result) { ... },
///   );
/// }
/// ```
abstract class RouterDelegate<T> implements Listenable {
  /// The current configuration, or null before one has been applied.
  T? get currentConfiguration;

  /// Applies a newly parsed [configuration] (from a
  /// [RouteInformationParser]). Notify listeners when the
  /// configuration changed so the router rebuilds (and reports the
  /// restored route information).
  FutureOr<void> setNewRoutePath(T configuration);

  /// Builds the widget tree for the current configuration.
  ///
  /// Typically returns a `Navigator` whose declarative `pages` are
  /// derived from [currentConfiguration].
  Widget build(BuildContext context);

  /// Offers a back action (system back / Escape via a
  /// [BackButtonDispatcher]) to this delegate. Return `true` when the
  /// action was handled (e.g. a page was popped declaratively).
  Future<bool> popRoute() => Future<bool>.value(false);

  @override
  void addListener(void Function() listener);

  @override
  void removeListener(void Function() listener);
}

/// Declarative routing widget, mirroring Flutter's `Router`.
///
/// Requires a [RouteInformationProvider] ancestor (e.g.
/// `MemoryRouteInformationProvider`) supplying the initial location.
///
/// ```dart
/// MemoryRouteInformationProvider(
///   initialRouteInformation: RouteInformation(uri: Uri.parse('/')),
///   child: Router<AppConfig>(
///     routerDelegate: delegate,
///     routeInformationParser: parser,
///     backButtonDispatcher: RootBackButtonDispatcher(),
///   ),
/// )
/// ```
final class Router<T> extends StatefulWidget {
  /// Creates a router driven by [routerDelegate] and
  /// [routeInformationParser].
  Router({
    required this.routerDelegate,
    required this.routeInformationParser,
    this.backButtonDispatcher,
    super.key,
  });

  /// The delegate owning the current configuration.
  final RouterDelegate<T> routerDelegate;

  /// Converts route information to/from configurations.
  final RouteInformationParser<T> routeInformationParser;

  /// When provided, the Escape key is offered to the back-button
  /// priority stack (ending at `routerDelegate.popRoute()`) instead
  /// of falling through to the inner navigator's pop behavior.
  final BackButtonDispatcher? backButtonDispatcher;

  @override
  State<Router<T>> createState() => _RouterState<T>();
}

final class _RouterState<T> extends State<Router<T>> {
  RouteInformationProvider? _provider;
  ChildBackButtonDispatcher? _childBackButtonDispatcher;
  bool _hasConfiguration = false;
  int _applySerial = 0;
  RouteInformation? _lastReportedInformation;

  RouterDelegate<T> get _delegate => widget.routerDelegate;

  @override
  void initState() {
    super.initState();
    _delegate.addListener(_handleDelegateChanged);
    final dispatcher = widget.backButtonDispatcher;
    if (dispatcher != null) {
      _childBackButtonDispatcher = dispatcher.takePriority()
        ..addCallback(_handleBackButton);
    }
    // A delegate pre-configured before mount needs no provider.
    if (_delegate.currentConfiguration != null) _hasConfiguration = true;
    // Subscribe here rather than only in didChangeDependencies: this
    // framework does not call didChangeDependencies on mount (only
    // when an inherited widget notifies), which would defer the
    // initial route forever.
    _subscribeProvider(RouteInformationProvider.maybeOf(context));
  }

  void _subscribeProvider(RouteInformationProvider? provider) {
    if (identical(provider, _provider)) return;
    _provider?.valueListenable.removeListener(_handleProviderChanged);
    _provider = provider;
    if (provider != null) {
      provider.valueListenable.addListener(_handleProviderChanged);
      _applyRouteInformation(provider.value);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Handles the provider instance itself being swapped by an
    // ancestor rebuild (the initial subscription happens in
    // initState; see there).
    _subscribeProvider(RouteInformationProvider.maybeOf(context));
  }

  @override
  Cmd? didUpdateWidget(Router<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.routerDelegate != widget.routerDelegate) {
      oldWidget.routerDelegate.removeListener(_handleDelegateChanged);
      _delegate.addListener(_handleDelegateChanged);
      _hasConfiguration = false;
      final provider = _provider;
      if (provider != null) _applyRouteInformation(provider.value);
    } else if (oldWidget.routeInformationParser !=
        widget.routeInformationParser) {
      final provider = _provider;
      if (provider != null) _applyRouteInformation(provider.value);
    }
    if (oldWidget.backButtonDispatcher != widget.backButtonDispatcher) {
      _childBackButtonDispatcher?.removeCallback(_handleBackButton);
      _childBackButtonDispatcher = null;
      final dispatcher = widget.backButtonDispatcher;
      if (dispatcher != null) {
        _childBackButtonDispatcher = dispatcher.takePriority()
          ..addCallback(_handleBackButton);
      }
    }
    return null;
  }

  @override
  void dispose() {
    _delegate.removeListener(_handleDelegateChanged);
    _provider?.valueListenable.removeListener(_handleProviderChanged);
    _childBackButtonDispatcher?.removeCallback(_handleBackButton);
    super.dispose();
  }

  Future<bool> _handleBackButton() => _delegate.popRoute();

  void _handleProviderChanged() {
    final provider = _provider;
    if (provider == null) return;
    final information = provider.value;
    final last = _lastReportedInformation;
    if (last != null &&
        information.uri == last.uri &&
        identical(information.state, last.state)) {
      return;
    }
    _applyRouteInformation(information);
  }

  void _handleDelegateChanged() {
    final configuration = _delegate.currentConfiguration;
    if (configuration == null) return;
    final information = widget.routeInformationParser.restoreRouteInformation(
      configuration,
    );
    if (information != null) {
      _lastReportedInformation = information;
      _provider?.routerReportsNewRouteInformation(information);
    }
    if (mounted) setState(() {});
  }

  void _applyRouteInformation(RouteInformation information) {
    _lastReportedInformation = information;
    // Sequence token: a slow async parse must not overwrite a
    // newer location that was already applied.
    final serial = ++_applySerial;
    final FutureOr<T> parsed = widget.routeInformationParser
        .parseRouteInformation(information);
    if (parsed is Future<T>) {
      parsed.then((configuration) {
        if (mounted && serial == _applySerial) {
          _applyConfiguration(configuration);
        }
      });
    } else {
      _applyConfiguration(parsed);
    }
  }

  void _applyConfiguration(T configuration) {
    final applied = _delegate.setNewRoutePath(configuration);
    if (applied is Future<void>) {
      applied.whenComplete(() {
        if (mounted) {
          setState(() => _hasConfiguration = true);
        }
      });
    } else {
      _hasConfiguration = true;
      if (mounted) setState(() {});
    }
  }

  @override
  Cmd? handleIntercept(Msg msg) {
    final dispatcher = _childBackButtonDispatcher;
    if (dispatcher != null && msg is KeyMsg && msg.key.type == KeyType.escape) {
      dispatcher.invokeCallback();
      return Cmd.none();
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    assert(
      _provider != null || _hasConfiguration,
      'Router needs a RouteInformationProvider ancestor (e.g. '
      'MemoryRouteInformationProvider) or a pre-configured delegate.',
    );
    if (!_hasConfiguration) return SizedBox.shrink();
    return _delegate.build(context);
  }
}
