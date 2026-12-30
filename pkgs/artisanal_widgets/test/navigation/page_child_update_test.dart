import 'package:artisanal/terminal.dart' show KeyType;
import 'package:artisanal/tui.dart' as tui;
import 'package:artisanal_widgets/testing.dart';
import 'package:artisanal_widgets/widgets.dart' as w;
import 'package:test/test.dart';

import '../testing/loose_layout_host.dart';

/// Host whose declarative page child depends on its own State, so
/// every rebuild produces a new [w.TerminalPage] child instance for
/// the retained route.
class _UpdatingHost extends w.StatefulWidget {
  @override
  w.State<_UpdatingHost> createState() => _UpdatingHostState();
}

class _UpdatingHostState extends w.State<_UpdatingHost> {
  int _count = 0;

  @override
  tui.Cmd? handleIntercept(tui.Msg msg) {
    if (msg is tui.KeyMsg &&
        msg.key.type == KeyType.runes &&
        String.fromCharCodes(msg.key.runes) == 'c') {
      setState(() => _count++);
      return tui.Cmd.none();
    }
    return null;
  }

  @override
  w.Widget build(w.BuildContext context) {
    return w.Navigator(
      pages: [
        w.TerminalPage<dynamic>(
          key: const w.ValueKey('home'),
          name: '/',
          child: w.Text('count:$_count'),
        ),
      ],
      onPopPage: (route, result) => false,
    );
  }
}

/// Custom page capturing [label] in its builder; refreshes the
/// retained route through the Page.updateRoute hook.
final class _RefreshingPage extends w.Page<void> {
  _RefreshingPage(this.label) : super(key: const w.ValueKey('refreshing'));

  final String label;

  @override
  w.Route<void> createRoute(w.BuildContext context) {
    return w.PageRoute<void>(builder: (_) => w.Text(label), settings: settings);
  }

  @override
  void updateRoute(w.Route<void> route) {
    if (route is w.PageRoute<void>) {
      route.updateContent(builder: (_) => w.Text(label));
    }
  }
}

class _RefreshingHost extends w.StatefulWidget {
  @override
  w.State<_RefreshingHost> createState() => _RefreshingHostState();
}

class _RefreshingHostState extends w.State<_RefreshingHost> {
  int _count = 0;

  @override
  tui.Cmd? handleIntercept(tui.Msg msg) {
    if (msg is tui.KeyMsg &&
        msg.key.type == KeyType.runes &&
        String.fromCharCodes(msg.key.runes) == 'c') {
      setState(() => _count++);
      return tui.Cmd.none();
    }
    return null;
  }

  @override
  w.Widget build(w.BuildContext context) =>
      w.Navigator(pages: [_RefreshingPage('label:$_count')]);
}

/// Host whose retained page's route name changes with its state.
class _SettingsHost extends w.StatefulWidget {
  @override
  w.State<_SettingsHost> createState() => _SettingsHostState();
}

class _SettingsHostState extends w.State<_SettingsHost> {
  int _count = 0;

  @override
  tui.Cmd? handleIntercept(tui.Msg msg) {
    if (msg is tui.KeyMsg &&
        msg.key.type == KeyType.runes &&
        String.fromCharCodes(msg.key.runes) == 'c') {
      setState(() => _count++);
      return tui.Cmd.none();
    }
    return null;
  }

  @override
  w.Widget build(w.BuildContext context) {
    return w.Navigator(
      pages: [
        w.TerminalPage<dynamic>(
          key: const w.ValueKey('settings'),
          name: '/v$_count',
          child: w.Builder(
            builder: (context) =>
                w.Text('name:${w.Route.of(context)?.settings.name}'),
          ),
        ),
      ],
    );
  }
}

/// Host toggling a transitionBuilder on its retained page via 'a'.
class _AnimToggleHost extends w.StatefulWidget {
  @override
  w.State<_AnimToggleHost> createState() => _AnimToggleHostState();
}

class _AnimToggleHostState extends w.State<_AnimToggleHost> {
  bool _animated = false;

  @override
  tui.Cmd? handleIntercept(tui.Msg msg) {
    if (msg is tui.KeyMsg &&
        msg.key.type == KeyType.runes &&
        String.fromCharCodes(msg.key.runes) == 'a') {
      setState(() => _animated = !_animated);
      return tui.Cmd.none();
    }
    return null;
  }

  @override
  w.Widget build(w.BuildContext context) {
    return w.Navigator(
      pages: [
        w.TerminalPage<dynamic>(
          key: const w.ValueKey('anim'),
          child: w.Text('Body'),
          transitionBuilder: _animated
              ? (context, animation, child) =>
                    w.Column(children: [w.Text('anim-marker'), child])
              : null,
        ),
      ],
    );
  }
}

void main() {
  test('retained declarative page repaints with updated child', () async {
    final tester = WidgetTester(screenWidth: 40, screenHeight: 10);
    addTearDown(tester.dispose);
    await tester.pumpWidget(LooseLayoutHost(child: _UpdatingHost()));

    expect(tester.view, contains('count:0'));

    tester.sendKey('c');
    tester.pump();

    // Regression: retained routes kept the builder captured at
    // creation time, so the page stayed frozen at count:0.
    expect(tester.view, contains('count:1'));
  });
  test('custom page refreshes retained route via updateRoute hook', () async {
    final tester = WidgetTester(screenWidth: 40, screenHeight: 10);
    addTearDown(tester.dispose);
    await tester.pumpWidget(LooseLayoutHost(child: _RefreshingHost()));

    expect(tester.view, contains('label:0'));

    tester.sendKey('c');
    tester.pump();

    expect(tester.view, contains('label:1'));
  });

  test('retained route settings refresh on page update', () async {
    final tester = WidgetTester(screenWidth: 40, screenHeight: 10);
    addTearDown(tester.dispose);
    await tester.pumpWidget(LooseLayoutHost(child: _SettingsHost()));

    expect(tester.view, contains('name:/v0'));

    tester.sendKey('c');
    tester.pump();

    expect(tester.view, contains('name:/v1'));
  });

  test('transitionBuilder toggle applies to a retained route', () async {
    final tester = WidgetTester(screenWidth: 40, screenHeight: 12);
    addTearDown(tester.dispose);
    await tester.pumpWidget(LooseLayoutHost(child: _AnimToggleHost()));

    expect(tester.view, contains('Body'));
    expect(tester.view, isNot(contains('anim-marker')));

    tester.sendKey('a');
    tester.pump();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    tester.pump();

    expect(tester.view, contains('anim-marker'));
    expect(tester.view, contains('Body'));
  });
}
