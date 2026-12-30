import 'package:artisanal/terminal.dart' show KeyType;
import 'package:artisanal/tui.dart' as tui;
import 'package:artisanal_widgets/testing.dart';
import 'package:artisanal_widgets/widgets.dart' as w;
import 'package:test/test.dart';

import '../testing/loose_layout_host.dart';

/// Counter whose value is registered for restoration in initState.
class _RestorableCounter extends w.StatefulWidget {
  @override
  w.State<_RestorableCounter> createState() => _RestorableCounterState();
}

class _RestorableCounterState extends w.State<_RestorableCounter>
    with w.RestorableStateMixin<_RestorableCounter> {
  static int inits = 0;

  int _count = 0;

  @override
  void initState() {
    super.initState();
    inits++;
    registerRestorable(
      'count',
      save: () => _count,
      restore: (value) => _count = (value as int?) ?? 0,
    );
  }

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
  w.Widget build(w.BuildContext context) => w.Text('count:$_count');
}

/// Host toggling between the counter page and a home page on 't'.
class _RestorationHost extends w.StatefulWidget {
  _RestorationHost({
    required this.bucket,
    this.restorationId = 'counter',
    this.wrapBucket = true,
  });

  final Map<String, Object?> bucket;
  final String? restorationId;
  final bool wrapBucket;

  @override
  w.State<_RestorationHost> createState() => _RestorationHostState();
}

class _RestorationHostState extends w.State<_RestorationHost> {
  bool _showCounter = true;

  @override
  tui.Cmd? handleIntercept(tui.Msg msg) {
    if (msg is tui.KeyMsg &&
        msg.key.type == KeyType.runes &&
        String.fromCharCodes(msg.key.runes) == 't') {
      setState(() => _showCounter = !_showCounter);
      return tui.Cmd.none();
    }
    return null;
  }

  @override
  w.Widget build(w.BuildContext context) {
    final navigator = w.Navigator(
      pages: _showCounter
          ? [
              w.TerminalPage<String>(
                key: const w.ValueKey('counter'),
                restorationId: widget.restorationId,
                child: _RestorableCounter(),
              ),
            ]
          : [
              w.TerminalPage<String>(
                key: const w.ValueKey('home'),
                child: w.Text('HomePage'),
              ),
            ],
    );
    return widget.wrapBucket
        ? w.RestorationBucketScope(bucket: widget.bucket, child: navigator)
        : navigator;
  }
}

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

void main() {
  test(
    'restores registered values after the page leaves and returns',
    () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      _RestorableCounterState.inits = 0;
      final bucket = <String, Object?>{};

      await tester.pumpWidget(
        LooseLayoutHost(child: _RestorationHost(bucket: bucket)),
      );
      await _pumpUntil(tester, () => tester.view.contains('count:0'));

      tester.sendKey('c');
      await _pumpUntil(tester, () => tester.view.contains('count:1'));

      tester.sendKey('t');
      await _pumpUntil(tester, () => tester.view.contains('HomePage'));
      expect(bucket['counter/count'], 1);

      tester.sendKey('t');
      await _pumpUntil(tester, () => tester.view.contains('count:1'));
      // Fresh State (re-init) with the restored value.
      expect(_RestorableCounterState.inits, 2);
    },
  );

  test('Navigator-owned bucket restores without an ancestor scope', () async {
    final tester = WidgetTester();
    addTearDown(() => tester.dispose());
    _RestorableCounterState.inits = 0;

    await tester.pumpWidget(
      LooseLayoutHost(
        child: _RestorationHost(bucket: const {}, wrapBucket: false),
      ),
    );
    await _pumpUntil(tester, () => tester.view.contains('count:0'));

    tester.sendKey('c');
    await _pumpUntil(tester, () => tester.view.contains('count:1'));

    tester.sendKey('t');
    await _pumpUntil(tester, () => tester.view.contains('HomePage'));

    tester.sendKey('t');
    await _pumpUntil(tester, () => tester.view.contains('count:1'));
    expect(_RestorableCounterState.inits, 2);
  });

  test('null restorationId does not restore', () async {
    final tester = WidgetTester();
    addTearDown(() => tester.dispose());
    _RestorableCounterState.inits = 0;
    final bucket = <String, Object?>{};

    await tester.pumpWidget(
      LooseLayoutHost(
        child: _RestorationHost(bucket: bucket, restorationId: null),
      ),
    );
    await _pumpUntil(tester, () => tester.view.contains('count:0'));

    tester.sendKey('c');
    await _pumpUntil(tester, () => tester.view.contains('count:1'));

    tester.sendKey('t');
    await _pumpUntil(tester, () => tester.view.contains('HomePage'));

    tester.sendKey('t');
    await _pumpUntil(tester, () => tester.view.contains('count:0'));
    expect(bucket, isEmpty);
  });
}
