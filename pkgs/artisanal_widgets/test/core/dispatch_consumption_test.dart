/// Dispatch consumption contract tests.
///
/// The contract: the first non-null `Cmd?` produced while a message
/// travels the tree wins and stops traversal; `null` means unhandled
/// (bubble); `Cmd.none()` means handled with no effect. These tests pin
/// that contract for nested navigators, nested scroll views, gesture
/// detectors, focus id changes, and the router back-button re-offer.
library;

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
    tester.sendMsg(const tui.KeyMsg(tui.Key(KeyType.escape)));

// ---------------------------------------------------------------------------
// Nested navigators
// ---------------------------------------------------------------------------

Future<({w.NavigatorState outer, w.NavigatorState inner})> _pumpNestedNavs(
  WidgetTester tester, {
  w.PopBehavior? innerPopBehavior,
}) async {
  w.NavigatorState? outerNav;
  w.NavigatorState? innerNav;

  await _pumpSmallRoot(
    tester,
    w.Navigator(
      routes: {
        '/': (ctx) {
          outerNav = w.Navigator.of(ctx);
          return w.Text('OuterHome');
        },
      },
    ),
  );

  outerNav!.pushWidget(
    w.Navigator(
      popBehavior: innerPopBehavior ?? const w.PopBehavior(),
      routes: {
        '/': (ctx) {
          innerNav = w.Navigator.of(ctx);
          return w.Text('InnerHome');
        },
      },
    ),
    name: '/inner-host',
  );
  tester.pump();

  innerNav!.pushWidget(w.Text('InnerPushed'), name: '/inner-pushed');
  tester.pump();

  return (outer: outerNav!, inner: innerNav!);
}

void main() {
  group('nested Navigator Escape consumption', () {
    test('Escape pops only the inner navigator', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      await _pumpNestedNavs(tester);
      expect(tester.find.text('InnerPushed'), isTrue);

      _sendEscape(tester);
      tester.pump();

      expect(tester.find.text('InnerPushed'), isFalse);
      expect(tester.find.text('InnerHome'), isTrue);
      expect(
        tester.find.text('OuterHome'),
        isFalse,
        reason: 'outer navigator must not pop on the same Escape',
      );

      // A second Escape bubbles past the single-route inner navigator
      // and pops the outer one.
      _sendEscape(tester);
      tester.pump();
      expect(tester.find.text('OuterHome'), isTrue);
    });

    test('pending onPopInvoked decline does not pop the ancestor', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      await _pumpNestedNavs(
        tester,
        innerPopBehavior: w.PopBehavior(
          onPopInvoked: (_) => Future<bool>.value(false),
        ),
      );

      _sendEscape(tester);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      tester.pump();

      expect(
        tester.find.text('InnerPushed'),
        isTrue,
        reason: 'inner pop was declined, so its route stays',
      );
      expect(
        tester.find.text('OuterHome'),
        isFalse,
        reason: 'the Escape was consumed by the inner navigator',
      );
    });
  });

  // -------------------------------------------------------------------------
  // Nested scroll views
  // -------------------------------------------------------------------------

  group('nested scroll view key consumption', () {
    test(
      'ListView: arrow scrolls inner only, bubbles at the boundary',
      () async {
        final tester = WidgetTester();
        addTearDown(() => tester.dispose());
        final outerCtrl = w.WidgetScrollController();
        final innerCtrl = w.WidgetScrollController();

        await _pumpSmallRoot(
          tester,
          w.Container(
            width: 30,
            height: 6,
            child: w.ListView(
              controller: outerCtrl,
              children: [
                w.Container(
                  height: 2,
                  child: w.ListView(
                    controller: innerCtrl,
                    children: [
                      // Focus inside the inner list: consumption is
                      // focus-gated (unfocused scroll views bubble).
                      w.Focusable(
                        focusId: 'inner-focus',
                        autofocus: true,
                        child: w.Text('In 0'),
                      ),
                      ...List.generate(9, (i) => w.Text('In ${i + 1}')),
                    ],
                  ),
                ),
                ...List.generate(10, (i) => w.Text('Out $i')),
              ],
            ),
          ),
        );

        tester.sendSpecialKey(KeyType.down);
        tester.pump();

        expect(innerCtrl.offset, equals(1), reason: 'inner scrolled');
        expect(outerCtrl.offset, equals(0), reason: 'outer must not scroll');

        // Drive the inner list to its end; the next arrow must bubble to
        // the outer list instead of being swallowed.
        for (var i = 0; i < 20 && innerCtrl.offset < innerCtrl.maxOffset; i++) {
          tester.sendSpecialKey(KeyType.down);
        }
        tester.pump();
        final atMax = innerCtrl.offset;
        expect(atMax, equals(innerCtrl.maxOffset));
        expect(outerCtrl.offset, equals(0));

        tester.sendSpecialKey(KeyType.down);
        tester.pump();
        expect(innerCtrl.offset, equals(atMax));
        expect(
          outerCtrl.offset,
          greaterThan(0),
          reason: 'boundary arrow bubbles to the outer list',
        );
      },
    );

    test('SingleChildScrollView: arrow scrolls inner only', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      final outerCtrl = w.WidgetScrollController();
      final innerCtrl = w.WidgetScrollController();

      await _pumpSmallRoot(
        tester,
        w.Container(
          width: 30,
          height: 6,
          child: w.SingleChildScrollView(
            controller: outerCtrl,
            child: w.Column(
              children: [
                w.Container(
                  height: 2,
                  child: w.SingleChildScrollView(
                    controller: innerCtrl,
                    child: w.Column(
                      children: [
                        w.Focusable(
                          focusId: 'inner-focus',
                          autofocus: true,
                          child: w.Text('In 0'),
                        ),
                        ...List.generate(9, (i) => w.Text('In ${i + 1}')),
                      ],
                    ),
                  ),
                ),
                ...List.generate(10, (i) => w.Text('Out $i')),
              ],
            ),
          ),
        ),
      );

      tester.sendSpecialKey(KeyType.down);
      tester.pump();

      expect(innerCtrl.offset, equals(1), reason: 'inner scrolled');
      expect(outerCtrl.offset, equals(0), reason: 'outer must not scroll');
    });

    test('VirtualListView: arrow scrolls inner only', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      final outerCtrl = w.WidgetScrollController();
      final innerCtrl = w.WidgetScrollController();

      await _pumpSmallRoot(
        tester,
        w.Container(
          width: 30,
          height: 6,
          child: w.SingleChildScrollView(
            controller: outerCtrl,
            child: w.Column(
              children: [
                w.VirtualListView(
                  width: 30,
                  height: 2,
                  controller: innerCtrl,
                  children: [
                    w.Focusable(
                      focusId: 'inner-focus',
                      autofocus: true,
                      child: w.Text('In 0'),
                    ),
                    ...List.generate(19, (i) => w.Text('In ${i + 1}')),
                  ],
                ),
                ...List.generate(10, (i) => w.Text('Out $i')),
              ],
            ),
          ),
        ),
      );

      tester.sendSpecialKey(KeyType.down);
      tester.pump();

      expect(innerCtrl.offset, equals(1), reason: 'inner scrolled');
      expect(outerCtrl.offset, equals(0), reason: 'outer must not scroll');
    });
  });

  // -------------------------------------------------------------------------
  // Gesture consumption
  // -------------------------------------------------------------------------

  group('gesture consumption', () {
    test('inner onTap returning null does not fire ancestor onTap', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      var innerTaps = 0;
      var outerTaps = 0;
      await _pumpSmallRoot(
        tester,
        w.GestureDetector(
          onTap: () {
            outerTaps++;
            return null;
          },
          child: w.GestureDetector(
            onTap: () {
              innerTaps++;
              return null;
            },
            child: w.Text('tap target'),
          ),
        ),
      );

      tester.tapAt(0, 0);
      expect(innerTaps, equals(1));
      expect(outerTaps, equals(0), reason: 'inner tap consumed the gesture');
    });

    test('tapping a Focusable requests focus and stays transparent to '
        'ancestor detectors', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      final controller = w.FocusController();

      var outerTaps = 0;
      await _pumpSmallRoot(
        tester,
        w.GestureDetector(
          onTap: () {
            outerTaps++;
            return null;
          },
          child: w.Focusable(
            controller: controller,
            focusId: 'focusable-1',
            child: w.Text('focus target'),
          ),
        ),
      );

      tester.tapAt(0, 0);
      expect(controller.focusedId, equals('focusable-1'));
      // Focusable's internal detector is a transparent,
      // non-capturing wrapper: it must not claim the press, or
      // ancestor detectors (including drag detectors that wrap a
      // Focusable for keyboard drag) would starve of pointer feeds.
      expect(outerTaps, equals(1));
    });
  });

  // -------------------------------------------------------------------------
  // Focus id re-registration
  // -------------------------------------------------------------------------

  group('Focusable focusId change', () {
    test('changing focusId re-registers with the controller', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      final controller = w.FocusController();

      w.Widget tree(String id) => w.FocusScope(
        controller: controller,
        child: w.Focusable(focusId: id, child: w.Text('focusable')),
      );

      await _pumpSmallRoot(tester, tree('alpha'));
      controller.next();
      expect(controller.focusedId, equals('alpha'));

      await _pumpSmallRoot(tester, tree('beta'));
      controller.clearFocus();
      controller.next();
      expect(
        controller.focusedId,
        equals('beta'),
        reason: 'old id must be unregistered and the new id registered',
      );
    });
  });

  // -------------------------------------------------------------------------
  // BackButtonDispatcher child detachment + Router Escape re-offer
  // -------------------------------------------------------------------------

  group('ChildBackButtonDispatcher.removeFromParent', () {
    test('detaches from the parent stack and clears callbacks', () async {
      final root = w.RootBackButtonDispatcher();
      final child = root.takePriority();
      child.addCallback(() => true);
      expect(child.hasPriority, isTrue);
      expect(root.hasCallbacks, isTrue);

      child.removeFromParent();

      expect(child.hasPriority, isFalse);
      expect(child.hasCallbacks, isFalse);
      expect(root.hasCallbacks, isFalse);
      expect(await root.invokeCallback(), isFalse);

      // Idempotent, and the slot can rejoin the stack afterwards.
      child.removeFromParent();
      child
        ..addCallback(() => true)
        ..takePriority();
      expect(await root.invokeCallback(), isTrue);
    });
  });

  group('Router Escape re-offer', () {
    test('subtree Cmd from a declined Escape is executed', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      final delegate = _DecliningDelegate();

      await _pumpSmallRoot(
        tester,
        w.MemoryRouteInformationProvider(
          initialRouteInformation: w.RouteInformation(uri: Uri.parse('/')),
          child: w.Router<String>(
            routerDelegate: delegate,
            routeInformationParser: _Parser(),
            backButtonDispatcher: w.RootBackButtonDispatcher(),
          ),
        ),
      );

      await _pumpUntil(tester, () => tester.view.contains('ping:0'));

      _sendEscape(tester);
      await _pumpUntil(tester, () => tester.view.contains('ping:1'));
    });
  });
}

// ---------------------------------------------------------------------------
// Router test helpers
// ---------------------------------------------------------------------------

class _PingMsg extends tui.Msg {
  const _PingMsg();
}

/// Child whose Escape handler returns a Cmd; the Cmd's message must be
/// delivered when the router re-offers a declined Escape to the subtree.
class _EscapeCmdChild extends w.StatefulWidget {
  @override
  w.State<_EscapeCmdChild> createState() => _EscapeCmdChildState();
}

class _EscapeCmdChildState extends w.State<_EscapeCmdChild> {
  int _pings = 0;

  @override
  tui.Cmd? handleIntercept(tui.Msg msg) {
    if (msg is tui.KeyMsg && msg.key.type == KeyType.escape) {
      return tui.Cmd.message(const _PingMsg());
    }
    return null;
  }

  @override
  tui.Cmd? handleUpdate(tui.Msg msg) {
    if (msg is _PingMsg) {
      setState(() => _pings++);
    }
    return null;
  }

  @override
  w.Widget build(w.BuildContext context) => w.Text('ping:$_pings');
}

final class _DecliningDelegate extends w.RouterDelegate<String>
    with w.ChangeNotifier {
  @override
  String get currentConfiguration => '/';

  @override
  FutureOr<void> setNewRoutePath(String configuration) {}

  @override
  w.Widget build(w.BuildContext context) {
    return w.Navigator(
      pages: [
        w.TerminalPage<String>(
          key: const w.ValueKey('home'),
          name: '/',
          child: _EscapeCmdChild(),
        ),
      ],
    );
  }

  @override
  Future<bool> popRoute() async => false;
}

final class _Parser extends w.RouteInformationParser<String> {
  @override
  FutureOr<String> parseRouteInformation(w.RouteInformation info) =>
      info.uri.path.isEmpty ? '/' : info.uri.path;

  @override
  w.RouteInformation restoreRouteInformation(String configuration) =>
      w.RouteInformation(uri: Uri.parse(configuration), state: configuration);
}
