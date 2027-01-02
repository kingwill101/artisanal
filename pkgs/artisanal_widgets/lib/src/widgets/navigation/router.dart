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
///   [BackButtonDispatcher] is provided) Escape is offered through
///   the back-button priority stack to `delegate.popRoute()` first;
///   only when no callback handles it does Escape fall through to
///   the routed subtree (e.g. the Navigator's own pop behavior).
library;

import 'dart:async' show Future, FutureOr, scheduleMicrotask;

import 'package:artisanal/runtime.dart' show Cmd, KeyMsg, Msg;
import 'package:artisanal/terminal.dart' show KeyType;

import 'package:listen/listen.dart' show Listenable;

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
  /// priority stack (ending at `routerDelegate.popRoute()`) before
  /// the inner navigator's pop behavior; if no callback handles
  /// it, Escape falls through to the routed subtree.
  final BackButtonDispatcher? backButtonDispatcher;

  @override
  State<Router<T>> createState() => _RouterState<T>();
}

final class _RouterState<T> extends State<Router<T>> {
  RouteInformationProvider? _provider;
  ChildBackButtonDispatcher? _childBackButtonDispatcher;
  bool _hasConfiguration = false;
  int _applySerial = 0;
  bool _building = false;
  bool _rebuildScheduled = false;
  RouteInformation? _lastReportedInformation;
  int _keyDispatchSerial = 0;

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
      _childBackButtonDispatcher?.removeFromParent();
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
    _childBackButtonDispatcher?.removeFromParent();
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
    if (!mounted) return;
    if (_building) {
      // The delegate notified synchronously during build (e.g.
      // from delegate.build): setState now would mark this element
      // dirty mid-build. Defer to a microtask, coalescing repeats;
      // the in-progress build already reflects the new config.
      if (!_rebuildScheduled) {
        _rebuildScheduled = true;
        scheduleMicrotask(() {
          _rebuildScheduled = false;
          if (mounted) setState(() {});
        });
      }
    } else {
      setState(() {});
    }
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
    if (msg is KeyMsg) {
      // Any newer key stales a pending Escape re-offer below.
      _keyDispatchSerial++;
    }
    final dispatcher = _childBackButtonDispatcher;
    if (dispatcher != null && msg is KeyMsg && msg.key.type == KeyType.escape) {
      // Offer Escape to the dispatcher stack first. Dispatch is
      // asynchronous, so consume the key now; if every callback
      // declines, re-offer it to the routed subtree below. A newer
      // key dispatched in the meantime drops the stale re-offer.
      final serial = _keyDispatchSerial;
      dispatcher.invokeCallback().then((handled) {
        if (!handled && mounted && serial == _keyDispatchSerial) {
          _dispatchToSubtree(msg);
        }
      });
      return Cmd.none();
    }
    return null;
  }

  /// Re-offers a declined [msg] to Router's children, bypassing
  /// this state's intercept, and schedules any Cmd the subtree
  /// produced: this runs at future completion, outside the Program
  /// update cycle that owns Cmd execution, so the command is
  /// enqueued through [State.schedule] instead of being dropped.
  void _dispatchToSubtree(Msg msg) {
    final cmd = context.dispatchToSubtree(msg);
    if (cmd != null) schedule(cmd);
  }

  @override
  Widget build(BuildContext context) {
    assert(
      _provider != null || _hasConfiguration,
      'Router needs a RouteInformationProvider ancestor (e.g. '
      'MemoryRouteInformationProvider) or a pre-configured delegate.',
    );
    if (!_hasConfiguration) return SizedBox.shrink();
    _building = true;
    try {
      return _delegate.build(context);
    } finally {
      _building = false;
    }
  }
}
