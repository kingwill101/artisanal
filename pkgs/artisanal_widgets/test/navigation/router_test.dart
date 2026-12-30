import 'dart:async' show FutureOr;

import 'package:artisanal/terminal.dart' show KeyType;
import 'package:artisanal/tui.dart' as tui;
import 'package:artisanal_widgets/testing.dart';
import 'package:artisanal_widgets/widgets.dart' as w;
import 'package:test/test.dart';

import '../testing/loose_layout_host.dart';

Future<void> _pumpSmallRoot(WidgetTester tester, w.Widget child) =>
    tester.pumpWidget(LooseLayoutHost(child: child));

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() predicate, {
  Duration timeout = const Duration(seconds: 2),
}) async {
  final stopwatch = Stopwatch()..start();
  while (stopwatch.elapsed < timeout) {
    tester.pump();
    if (predicate()) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  fail('Timed out waiting for predicate\n${tester.view}');
}

void _sendEscape(WidgetTester tester) =>
    tester.sendMsg(const tui.KeyMsg(tui.Key(tui.KeyType.escape)));

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

/// Stateful counter child: 'c' increments, 'd' pushes an imperative page.
class _CounterChild extends w.StatefulWidget {
  _CounterChild({super.key});

  @override
  w.State<_CounterChild> createState() => _CounterChildState();
}

class _CounterChildState extends w.State<_CounterChild> {
  int _count = 0;

  @override
  w.Widget build(w.BuildContext context) => w.Text('count:$_count');

  @override
  tui.Cmd? handleIntercept(tui.Msg msg) {
    if (msg is tui.KeyMsg && msg.key.type == KeyType.runes) {
      final char = String.fromCharCodes(msg.key.runes);
      if (char == 'c') {
        setState(() => _count++);
        return tui.Cmd.none();
      }
      if (char == 'd') {
        w.Navigator.of(context)
            .pushWidget(w.Text('ImperativePage'), name: '/imperative');
        return tui.Cmd.none();
      }
    }
    return null;
  }
}

/// Page that counts how often the navigator creates routes for it.
final class _CountingPage extends w.Page<void> {
  _CountingPage({required super.key, required super.name, required this.child});

  static int createRouteCalls = 0;

  final w.Widget child;

  @override
  w.Route<void> createRoute(w.BuildContext context) {
    createRouteCalls++;
    return w.PageRoute<void>(builder: (_) => child, settings: settings);
  }
}

/// Stateful declarative host: owns the page list like a Flutter
/// RouterDelegate would, syncing it in onDidRemovePage.
class _DeclarativeHost extends w.StatefulWidget {
  @override
  w.State<_DeclarativeHost> createState() => _DeclarativeHostState();
}

class _DeclarativeHostState extends w.State<_DeclarativeHost> {
  static _DeclarativeHostState? latest;

  late List<w.Page<dynamic>> _pages;
  final removedPages = <String?>[];
  final popRequests = <String?>[];
  bool vetoPop = false;

  @override
  void initState() {
    super.initState();
    latest = this;
    _pages = _makePages(detailsKey: 'details');
  }

  List<w.Page<dynamic>> _makePages({required String detailsKey}) => [
    _CountingPage(
      key: const w.ValueKey('home'),
      name: '/',
      child: w.Text('HomePage'),
    ),
    _CountingPage(
      key: w.ValueKey(detailsKey),
      name: '/details',
      child: _CounterChild(key: const w.ValueKey('counter')),
    ),
  ];

  @override
  tui.Cmd? handleUpdate(tui.Msg msg) {
    if (msg is tui.KeyMsg && msg.key.type == KeyType.runes) {
      final char = String.fromCharCodes(msg.key.runes);
      if (char == 'x') {
        setState(() => _pages = _pages.sublist(0, 1));
        return tui.Cmd.none();
      }
      if (char == 'b') {
        // Fresh page instances, same keys: routes must be retained.
        setState(() => _pages = _makePages(detailsKey: 'details'));
        return tui.Cmd.none();
      }
      if (char == 'n') {
        // Same name, new key: a fresh route must be created.
        setState(() => _pages = _makePages(detailsKey: 'details-2'));
        return tui.Cmd.none();
      }
    }
    return null;
  }

  @override
  w.Widget build(w.BuildContext context) {
    return w.Navigator(
      pages: _pages,
      onPopPage: (route, result) {
        popRequests.add(route.settings.name);
        return !vetoPop;
      },
      onDidRemovePage: (page) {
        removedPages.add(page.name);
        if (_pages.any((p) => identical(p, page) || p.key == page.key)) {
          setState(
            () => _pages = _pages
                .where((p) => !identical(p, page) && p.key != page.key)
                .toList(),
          );
        }
      },
    );
  }
}

/// Details child for Router tests: 'p' pops the navigator imperatively.
class _DetailsChild extends w.StatefulWidget {
  @override
  w.State<_DetailsChild> createState() => _DetailsChildState();
}

class _DetailsChildState extends w.State<_DetailsChild> {
  @override
  w.Widget build(w.BuildContext context) => w.Text('DetailsPage');

  @override
  tui.Cmd? handleIntercept(tui.Msg msg) {
    if (msg is tui.KeyMsg && msg.key.type == KeyType.runes) {
      if (String.fromCharCodes(msg.key.runes) == 'p') {
        w.Navigator.of(context).pop();
        return tui.Cmd.none();
      }
    }
    return null;
  }
}

/// Child that records how many times it was initialized, per id.
class _ReorderChild extends w.StatefulWidget {
  _ReorderChild(this.pageId);

  final String pageId;
  static final inits = <String, int>{};

  @override
  w.State<_ReorderChild> createState() => _ReorderChildState();
}

class _ReorderChildState extends w.State<_ReorderChild> {
  @override
  void initState() {
    super.initState();
    _ReorderChild.inits[widget.pageId] =
        (_ReorderChild.inits[widget.pageId] ?? 0) + 1;
  }

  @override
  w.Widget build(w.BuildContext context) => w.Text('${widget.pageId}-page');
}

/// Host whose declarative page order swaps on 's'.
class _ReorderHost extends w.StatefulWidget {
  @override
  w.State<_ReorderHost> createState() => _ReorderHostState();
}

class _ReorderHostState extends w.State<_ReorderHost> {
  bool _swapped = false;

  w.Page<String> _page(String id) =>
      w.TerminalPage<String>(key: w.ValueKey(id), child: _ReorderChild(id));

  @override
  tui.Cmd? handleIntercept(tui.Msg msg) {
    if (msg is tui.KeyMsg &&
        msg.key.type == KeyType.runes &&
        String.fromCharCodes(msg.key.runes) == 's') {
      setState(() => _swapped = !_swapped);
      return tui.Cmd.none();
    }
    return null;
  }

  @override
  w.Widget build(w.BuildContext context) => w.Navigator(
    pages: _swapped ? [_page('b'), _page('a')] : [_page('a'), _page('b')],
  );
}

/// Parser whose '/slow' location resolves asynchronously to '/'.
final class _SlowRouteInformationParser
    extends w.RouteInformationParser<String> {
  @override
  FutureOr<String> parseRouteInformation(w.RouteInformation info) {
    if (info.uri.path == '/slow') {
      return Future<String>.delayed(
        const Duration(milliseconds: 150),
        () => '/',
      );
    }
    return info.uri.path;
  }

  @override
  w.RouteInformation restoreRouteInformation(String configuration) =>
      w.RouteInformation(uri: Uri.parse(configuration), state: configuration);
}

final class _AppRouterDelegate extends w.RouterDelegate<String>
    with w.ChangeNotifier {
  _AppRouterDelegate(this._configuration);

  String _configuration;

  @override
  String get currentConfiguration => _configuration;

  @override
  FutureOr<void> setNewRoutePath(String configuration) {
    _configuration = configuration;
    notifyListeners();
  }

  @override
  w.Widget build(w.BuildContext context) {
    return w.Navigator(
      pages: [
        w.TerminalPage(
          key: const w.ValueKey('home'),
          name: '/',
          child: w.Text('HomePage'),
        ),
        if (_configuration == '/details')
          w.TerminalPage(
            key: const w.ValueKey('details'),
            name: '/details',
            child: _DetailsChild(),
          ),
      ],
      onPopPage: (route, result) {
        if (route.settings.name == '/details') {
          _configuration = '/';
          notifyListeners();
        }
        return true;
      },
    );
  }

  @override
  Future<bool> popRoute() async {
    if (_configuration == '/details') {
      _configuration = '/';
      notifyListeners();
      return true;
    }
    return false;
  }
}

final class _AppRouteInformationParser
    extends w.RouteInformationParser<String> {
  @override
  FutureOr<String> parseRouteInformation(w.RouteInformation info) =>
      info.uri.path.isEmpty ? '/' : info.uri.path;

  @override
  w.RouteInformation restoreRouteInformation(String configuration) =>
      w.RouteInformation(uri: Uri.parse(configuration), state: configuration);
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

/// Unkeyed page that counts route creation, for subsequence tests.
final class _UnkeyedCountingPage extends w.Page<void> {
  _UnkeyedCountingPage({required String name, required this.child})
    : super(name: name);

  static int createRouteCalls = 0;

  final w.Widget child;

  @override
  w.Route<void> createRoute(w.BuildContext context) {
    createRouteCalls++;
    return w.PageRoute<void>(builder: (_) => child, settings: settings);
  }
}

/// Host with two unkeyed pages; 'x' drops the first.
class _UnkeyedHost extends w.StatefulWidget {
  @override
  w.State<_UnkeyedHost> createState() => _UnkeyedHostState();
}

class _UnkeyedHostState extends w.State<_UnkeyedHost> {
  bool _droppedFirst = false;

  _UnkeyedCountingPage _page(String name, String label) =>
      _UnkeyedCountingPage(name: name, child: w.Text(label));

  @override
  tui.Cmd? handleIntercept(tui.Msg msg) {
    if (msg is tui.KeyMsg &&
        msg.key.type == KeyType.runes &&
        String.fromCharCodes(msg.key.runes) == 'x') {
      setState(() => _droppedFirst = true);
      return tui.Cmd.none();
    }
    return null;
  }

  @override
  w.Widget build(w.BuildContext context) => w.Navigator(
    pages: _droppedFirst
        ? [_page('/b', 'PageB')]
        : [_page('/a', 'PageA'), _page('/b', 'PageB')],
  );
}

/// Host that can switch to a duplicate-key page list on 'd'.
class _DupHost extends w.StatefulWidget {
  _DupHost({this.startWithDuplicates = false});

  final bool startWithDuplicates;

  @override
  w.State<_DupHost> createState() => _DupHostState();
}

class _DupHostState extends w.State<_DupHost> {
  late bool _dup = widget.startWithDuplicates;

  w.Page<String> _page(String key) =>
      w.TerminalPage<String>(key: w.ValueKey(key), child: w.Text('Page-$key'));

  @override
  tui.Cmd? handleIntercept(tui.Msg msg) {
    if (msg is tui.KeyMsg &&
        msg.key.type == KeyType.runes &&
        String.fromCharCodes(msg.key.runes) == 'd') {
      setState(() => _dup = true);
      return tui.Cmd.none();
    }
    return null;
  }

  @override
  w.Widget build(w.BuildContext context) => w.Navigator(
    pages: _dup ? [_page('a'), _page('a')] : [_page('a'), _page('b')],
  );
}

/// Delegate whose popRoute always declines, for Escape fallthrough.
final class _DecliningDelegate extends w.RouterDelegate<String>
    with w.ChangeNotifier {
  _DecliningDelegate(this._configuration);

  String _configuration;

  @override
  String get currentConfiguration => _configuration;

  @override
  FutureOr<void> setNewRoutePath(String configuration) {
    _configuration = configuration;
    notifyListeners();
  }

  @override
  w.Widget build(w.BuildContext context) {
    return w.Navigator(
      pages: [
        w.TerminalPage<String>(
          key: const w.ValueKey('home'),
          name: '/',
          child: w.Text('StubHome'),
        ),
        if (_configuration == '/details')
          w.TerminalPage<String>(
            key: const w.ValueKey('details'),
            name: '/details',
            child: w.Text('StubDetails'),
          ),
      ],
      onPopPage: (route, result) {
        if (route.settings.name == '/details') {
          _configuration = '/';
          notifyListeners();
        }
        return true;
      },
    );
  }

  @override
  Future<bool> popRoute() async => false;
}

/// Delegate that notifies listeners synchronously during build.
final class _NotifyInBuildDelegate extends w.RouterDelegate<String>
    with w.ChangeNotifier {
  _NotifyInBuildDelegate(this._configuration);

  String _configuration;
  bool _notifiedInBuild = false;
  int buildCalls = 0;

  @override
  String get currentConfiguration => _configuration;

  @override
  FutureOr<void> setNewRoutePath(String configuration) {
    _configuration = configuration;
    notifyListeners();
  }

  @override
  w.Widget build(w.BuildContext context) {
    buildCalls++;
    if (!_notifiedInBuild) {
      _notifiedInBuild = true;
      _configuration = '/details';
      notifyListeners();
    }
    return w.Navigator(
      pages: [
        w.TerminalPage<String>(
          key: w.ValueKey(_configuration),
          child: w.Text('page-$_configuration'),
        ),
      ],
    );
  }
}

void main() {
  group('Declarative Navigator.pages', () {
    test('pop consults onPopPage and syncs via onDidRemovePage', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      await _pumpSmallRoot(tester, _DeclarativeHost());
      await _pumpUntil(tester, () => tester.view.contains('count:0'));

      _sendEscape(tester);
      await _pumpUntil(tester, () => tester.view.contains('HomePage'));

      final state = _DeclarativeHostState.latest!;
      expect(state.popRequests, ['/details']);
      expect(state.removedPages, ['/details']);
      expect(tester.view, isNot(contains('count:0')));
    });

    test('onPopPage veto keeps the declarative page', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      await _pumpSmallRoot(tester, _DeclarativeHost());
      await _pumpUntil(tester, () => tester.view.contains('count:0'));

      _DeclarativeHostState.latest!.vetoPop = true;
      _sendEscape(tester);
      tester.pump();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      tester.pump();

      expect(tester.view, contains('count:0'));
      expect(_DeclarativeHostState.latest!.removedPages, isEmpty);
    });

    test('shrinking pages removes the route declaratively', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      await _pumpSmallRoot(tester, _DeclarativeHost());
      await _pumpUntil(tester, () => tester.view.contains('count:0'));

      tester.sendKey('x');
      await _pumpUntil(tester, () => tester.view.contains('HomePage'));

      expect(_DeclarativeHostState.latest!.removedPages, ['/details']);
      expect(tester.view, isNot(contains('count:0')));
    });

    test('same-key rebuild retains route and child state', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      _CountingPage.createRouteCalls = 0;

      await _pumpSmallRoot(tester, _DeclarativeHost());
      await _pumpUntil(tester, () => tester.view.contains('count:0'));
      expect(_CountingPage.createRouteCalls, 2);

      tester.sendKey('c');
      await _pumpUntil(tester, () => tester.view.contains('count:1'));

      tester.sendKey('b');
      tester.pump();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      tester.pump();

      expect(tester.view, contains('count:1'));
      expect(_CountingPage.createRouteCalls, 2);
    });

    test('new page key creates a fresh route', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      _CountingPage.createRouteCalls = 0;

      await _pumpSmallRoot(tester, _DeclarativeHost());
      await _pumpUntil(tester, () => tester.view.contains('count:0'));

      tester.sendKey('c');
      await _pumpUntil(tester, () => tester.view.contains('count:1'));

      tester.sendKey('n');
      await _pumpUntil(tester, () => tester.view.contains('count:0'));

      expect(_CountingPage.createRouteCalls, 3);
    });

    test('imperative route over pages pops independently', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      await _pumpSmallRoot(tester, _DeclarativeHost());
      await _pumpUntil(tester, () => tester.view.contains('count:0'));

      tester.sendKey('d');
      await _pumpUntil(tester, () => tester.view.contains('ImperativePage'));

      _sendEscape(tester);
      await _pumpUntil(tester, () => tester.view.contains('count:0'));

      expect(_DeclarativeHostState.latest!.removedPages, isEmpty);
      expect(_DeclarativeHostState.latest!.popRequests, isEmpty);
    });
    test('typed TerminalPage<String> installs cleanly', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      // Regression: installing a page route for a concrete T used to
      // assign Completer<dynamic> into Completer<T?>, which throws
      // at runtime for any T other than dynamic/void.
      await _pumpSmallRoot(
        tester,
        w.Navigator(
          pages: [
            w.TerminalPage<String>(
              key: const w.ValueKey('home'),
              child: w.Text('TypedHome'),
            ),
          ],
        ),
      );

      await _pumpUntil(tester, () => tester.view.contains('TypedHome'));
      expect(tester.view, isNot(contains('Build failed')));
    });

    test('reordering pages retains routes and child state', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      _ReorderChild.inits.clear();

      await _pumpSmallRoot(tester, _ReorderHost());
      await _pumpUntil(tester, () => tester.view.contains('b-page'));

      tester.sendKey('s');
      await _pumpUntil(tester, () => tester.view.contains('a-page'));

      expect(_ReorderChild.inits, {'a': 1, 'b': 1});
    });
    test('duplicate page keys throw at install', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      await _pumpSmallRoot(tester, _DupHost(startWithDuplicates: true));
      tester.pump();

      expect(tester.view, contains('Duplicate page key'));
    });

    test('duplicate page keys throw on rebuild', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      await _pumpSmallRoot(tester, _DupHost());
      await _pumpUntil(tester, () => tester.view.contains('Page-b'));

      tester.sendKey('d');
      tester.pump();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      tester.pump();

      expect(tester.view, contains('Duplicate page key'));
    });

    test('unkeyed pages match as a subsequence by type', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      _UnkeyedCountingPage.createRouteCalls = 0;

      await _pumpSmallRoot(tester, _UnkeyedHost());
      await _pumpUntil(tester, () => tester.view.contains('PageB'));
      expect(_UnkeyedCountingPage.createRouteCalls, 2);

      // Dropping '/a' must not reshuffle '/b' onto a fresh route:
      // the retained slot (same runtimeType, first unclaimed) is
      // reused, so no new route is created and the surviving
      // route keeps its captured builder content.
      tester.sendKey('x');
      tester.pump();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      tester.pump();

      expect(_UnkeyedCountingPage.createRouteCalls, 2);
      expect(tester.view, contains('PageA'));
      expect(tester.view, isNot(contains('Build failed')));
    });
  });

  group('BackButtonDispatcher', () {
    test('priority order, fallthrough, and hasPriority', () async {
      final root = w.RootBackButtonDispatcher();
      final order = <String>[];
      final child1 = root.takePriority();
      final child2 = root.takePriority();

      child1.addCallback(() {
        order.add('c1');
        return true;
      });
      child2.addCallback(() {
        order.add('c2');
        return false;
      });

      expect(child2.hasPriority, isTrue);
      expect(child1.hasPriority, isFalse);
      expect(await root.invokeCallback(), isTrue);
      expect(order, ['c2', 'c1']);

      // A non-priority child declines without running callbacks.
      order.clear();
      expect(await child1.invokeCallback(), isFalse);
      expect(order, isEmpty);

      child1.takePriority();
      expect(child1.hasPriority, isTrue);
      expect(child2.hasPriority, isFalse);
      expect(await child1.invokeCallback(), isTrue);
      expect(order, ['c1']);
    });

    test('root callbacks run after children decline', () async {
      final root = w.RootBackButtonDispatcher();
      final child = root.takePriority();
      child.addCallback(() => false);
      root.addCallback(() => true);

      expect(root.hasCallbacks, isTrue);
      expect(await root.invokeCallback(), isTrue);
    });
    test('callback claiming priority mid-dispatch terminates', () async {
      final root = w.RootBackButtonDispatcher();
      final child = root.takePriority();
      var calls = 0;
      child.addCallback(() {
        calls++;
        // Mutating the stack during dispatch must not loop: each
        // dispatcher is offered the action at most once.
        root.takePriority();
        return false;
      });

      expect(await root.invokeCallback(), isFalse);
      expect(calls, 1);
    });
  });

  group('Router', () {
    test('deep link builds the stack; Escape pops via delegate', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      w.RouteInformationProvider? provider;
      final delegate = _AppRouterDelegate('/');

      await _pumpSmallRoot(
        tester,
        w.MemoryRouteInformationProvider(
          initialRouteInformation: w.RouteInformation(
            uri: Uri.parse('/details'),
          ),
          child: w.Builder(
            builder: (context) {
              provider = w.RouteInformationProvider.of(context);
              return w.Router<String>(
                routerDelegate: delegate,
                routeInformationParser: _AppRouteInformationParser(),
                backButtonDispatcher: w.RootBackButtonDispatcher(),
              );
            },
          ),
        ),
      );

      await _pumpUntil(tester, () => tester.view.contains('DetailsPage'));

      _sendEscape(tester);
      await _pumpUntil(tester, () => tester.view.contains('HomePage'));

      expect(tester.view, isNot(contains('DetailsPage')));
      expect(delegate.currentConfiguration, '/');
      expect((provider!.value.uri.path), '/');
    });

    test('imperative pop goes through onPopPage to the delegate', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      final delegate = _AppRouterDelegate('/details');

      await _pumpSmallRoot(
        tester,
        w.MemoryRouteInformationProvider(
          initialRouteInformation: w.RouteInformation(
            uri: Uri.parse('/details'),
          ),
          child: w.Router<String>(
            routerDelegate: delegate,
            routeInformationParser: _AppRouteInformationParser(),
          ),
        ),
      );

      await _pumpUntil(tester, () => tester.view.contains('DetailsPage'));

      tester.sendKey('p');
      await _pumpUntil(tester, () => tester.view.contains('HomePage'));

      expect(delegate.currentConfiguration, '/');
    });

    test('external route information re-parses into the delegate', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      w.RouteInformationProvider? provider;
      final delegate = _AppRouterDelegate('/');

      await _pumpSmallRoot(
        tester,
        w.MemoryRouteInformationProvider(
          initialRouteInformation: w.RouteInformation(uri: Uri.parse('/')),
          child: w.Builder(
            builder: (context) {
              provider = w.RouteInformationProvider.of(context);
              return w.Router<String>(
                routerDelegate: delegate,
                routeInformationParser: _AppRouteInformationParser(),
              );
            },
          ),
        ),
      );

      await _pumpUntil(tester, () => tester.view.contains('HomePage'));

      (provider! as w.MemoryRouteInformationProviderState)
          .updateRouteInformation(
            w.RouteInformation(uri: Uri.parse('/details')),
          );
      await _pumpUntil(tester, () => tester.view.contains('DetailsPage'));

      expect(delegate.currentConfiguration, '/details');
    });

    test('slow async parse does not overwrite a newer location', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      w.RouteInformationProvider? provider;
      final delegate = _AppRouterDelegate('/');

      await _pumpSmallRoot(
        tester,
        w.MemoryRouteInformationProvider(
          initialRouteInformation: w.RouteInformation(uri: Uri.parse('/slow')),
          child: w.Builder(
            builder: (context) {
              provider = w.RouteInformationProvider.of(context);
              return w.Router<String>(
                routerDelegate: delegate,
                routeInformationParser: _SlowRouteInformationParser(),
              );
            },
          ),
        ),
      );

      // A newer, synchronously parsed location lands while the
      // '/slow' parse is still pending.
      (provider! as w.MemoryRouteInformationProviderState)
          .updateRouteInformation(
            w.RouteInformation(uri: Uri.parse('/details')),
          );
      await _pumpUntil(tester, () => tester.view.contains('DetailsPage'));

      // Let the slow parse finish; it must be dropped as stale.
      await Future<void>.delayed(const Duration(milliseconds: 250));
      tester.pump();

      expect(delegate.currentConfiguration, '/details');
      expect(tester.view, contains('DetailsPage'));
    });

    test('pre-configured delegate renders without a provider', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      final delegate = _AppRouterDelegate('/details');

      await _pumpSmallRoot(
        tester,
        w.Router<String>(
          routerDelegate: delegate,
          routeInformationParser: _AppRouteInformationParser(),
        ),
      );

      await _pumpUntil(tester, () => tester.view.contains('DetailsPage'));
    });
    test(
      'Escape falls through to the navigator when delegate declines',
      () async {
        final tester = WidgetTester();
        addTearDown(() => tester.dispose());
        final delegate = _DecliningDelegate('/details');

        await _pumpSmallRoot(
          tester,
          w.MemoryRouteInformationProvider(
            initialRouteInformation: w.RouteInformation(
              uri: Uri.parse('/details'),
            ),
            child: w.Router<String>(
              routerDelegate: delegate,
              routeInformationParser: _AppRouteInformationParser(),
              backButtonDispatcher: w.RootBackButtonDispatcher(),
            ),
          ),
        );

        await _pumpUntil(tester, () => tester.view.contains('StubDetails'));

        // popRoute() declines, so Escape must reach the inner
        // Navigator's pop behavior (which syncs via onPopPage).
        _sendEscape(tester);
        await _pumpUntil(tester, () => tester.view.contains('StubHome'));

        expect(delegate.currentConfiguration, '/');
        expect(tester.view, isNot(contains('StubDetails')));
      },
    );

    test('delegate notifying during build settles without error', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      final delegate = _NotifyInBuildDelegate('/');

      await _pumpSmallRoot(
        tester,
        w.MemoryRouteInformationProvider(
          initialRouteInformation: w.RouteInformation(uri: Uri.parse('/')),
          child: w.Router<String>(
            routerDelegate: delegate,
            routeInformationParser: _AppRouteInformationParser(),
          ),
        ),
      );

      await _pumpUntil(tester, () => tester.view.contains('page-/details'));
      expect(tester.view, isNot(contains('Build failed')));

      // The during-build notify is coalesced into one deferred
      // rebuild; further pumps must not keep rebuilding.
      await Future<void>.delayed(const Duration(milliseconds: 50));
      tester.pump();
      final settledCalls = delegate.buildCalls;
      tester.pump();
      expect(delegate.buildCalls, settledCalls);
      expect(delegate.buildCalls, inInclusiveRange(1, 2));
    });
  });
}
