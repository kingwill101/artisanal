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
}
