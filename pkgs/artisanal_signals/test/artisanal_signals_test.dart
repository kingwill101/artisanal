import 'dart:async';

import 'package:artisanal_widgets/editors.dart' show TextArea;
import 'package:artisanal_widgets/testing.dart';
import 'package:artisanal_widgets/widgets.dart' as w;
import 'package:artisanal_signals/artisanal_signals.dart';
import 'package:listen/listen.dart' show ValueNotifier;
import 'package:test/test.dart';

Future<void> _flush() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}

void main() {
  group('SignalWidget hooks', () {
    test('useSignal rebuilds when the signal changes', () async {
      Signal<int>? captured;
      final widget = SignalBuilder(
        builder: (context) {
          final count = useSignal(0);
          captured = count;
          return w.Text('count=${count.value}');
        },
      );
      final tester = WidgetTester(screenWidth: 40, screenHeight: 10);
      addTearDown(tester.dispose);
      await tester.pumpWidget(widget);
      expect(tester.view, contains('count=0'));

      captured!.value = 41;
      await _flush();
      tester.pump();
      expect(tester.view, contains('count=41'));
    });

    test('useComputed derives and updates', () async {
      Signal<int>? source;
      final widget = SignalBuilder(
        builder: (context) {
          final base = useSignal(2);
          source = base;
          final doubled = useComputed(() => base.value * 2);
          return w.Text('doubled=${doubled.value}');
        },
      );
      final tester = WidgetTester(screenWidth: 40, screenHeight: 10);
      addTearDown(tester.dispose);
      await tester.pumpWidget(widget);
      expect(tester.view, contains('doubled=4'));

      source!.value = 21;
      await _flush();
      tester.pump();
      expect(tester.view, contains('doubled=42'));
    });

    test('useEffect runs after build and cleans up on unmount', () async {
      final log = <String>[];
      Signal<int>? tick;
      final widget = SignalBuilder(
        builder: (context) {
          final t = useSignal(0);
          tick = t;
          useEffect(() {
            log.add('run');
            return () => log.add('cleanup');
          }, const ['key']);
          return w.Text('t=${t.value}');
        },
      );
      final tester = WidgetTester(screenWidth: 40, screenHeight: 10);
      addTearDown(tester.dispose);
      await tester.pumpWidget(widget);
      expect(log, ['run']);

      // Rebuild with same keys: no re-run.
      tick!.value = 1;
      await _flush();
      tester.pump();
      expect(tester.view, contains('t=1'));
      expect(log, ['run']);

      await tester.pumpWidget(w.Text('gone'));
      expect(log, ['run', 'cleanup']);
    });

    test('useMemoized caches until keys change', () async {
      var builds = 0;
      ValueNotifier<int>? tick;
      final widget = SignalBuilder(
        builder: (context) {
          tick ??= ValueNotifier<int>(0);
          useValueListenable(tick!);
          final value = useMemoized(() => ++builds, [tick!.value >= 0]);
          return w.Text('v=$value');
        },
      );
      final tester = WidgetTester(screenWidth: 40, screenHeight: 10);
      addTearDown(tester.dispose);
      await tester.pumpWidget(widget);
      expect(tester.view, contains('v=1'));

      tick!.value = 1; // key [true] unchanged
      await _flush();
      tester.pump();
      expect(tester.view, contains('v=1'));
      expect(builds, 1);
    });

    test('useState notifier rebuilds on change', () async {
      ValueNotifier<int>? captured;
      final widget = SignalBuilder(
        builder: (context) {
          final state = useState(10);
          captured = state;
          return w.Text('s=${state.value}');
        },
      );
      final tester = WidgetTester(screenWidth: 40, screenHeight: 10);
      addTearDown(tester.dispose);
      await tester.pumpWidget(widget);
      expect(tester.view, contains('s=10'));

      captured!.value = 11;
      await _flush();
      tester.pump();
      expect(tester.view, contains('s=11'));
    });

    test('useSignalValue observes a borrowed signal', () async {
      final borrowed = signal(5);
      final widget = SignalBuilder(
        builder: (context) => w.Text('b=${useSignalValue(borrowed)}'),
      );
      final tester = WidgetTester(screenWidth: 40, screenHeight: 10);
      addTearDown(tester.dispose);
      await tester.pumpWidget(widget);
      expect(tester.view, contains('b=5'));

      borrowed.value = 6;
      await _flush();
      tester.pump();
      expect(tester.view, contains('b=6'));
    });

    test('useSignalEffect tracks and cleans up', () async {
      final source = signal(0);
      final seen = <int>[];
      var cleanups = 0;
      final widget = SignalBuilder(
        builder: (context) {
          useSignalEffect(() {
            seen.add(source.value);
            return () => cleanups++;
          });
          return w.Text('x');
        },
      );
      final tester = WidgetTester(screenWidth: 40, screenHeight: 10);
      addTearDown(tester.dispose);
      await tester.pumpWidget(widget);
      expect(seen, [0]);

      source.value = 1;
      await _flush();
      expect(seen, [0, 1]);
      expect(cleanups, 1);

      await tester.pumpWidget(w.Text('gone'));
      expect(cleanups, 2);
    });

    test('scheduling a rebuild from an effect throws', () async {
      final widget = SignalBuilder(
        builder: (context) {
          final count = useSignal(0);
          useEffect(() {
            count.value++;
            return null;
          });
          return w.Text('${count.value}');
        },
      );
      final tester = WidgetTester(screenWidth: 40, screenHeight: 10);
      addTearDown(tester.dispose);
      Object? error;
      try {
        await tester.pumpWidget(widget);
        tester.pump();
      } catch (e) {
        error = e;
      }
      // Either the guard throws synchronously, or the framework's
      // error boundary surfaces it (signals_core itself rejects
      // writes during effect evaluation); the build must not loop.
      expect(
        error?.toString() ?? tester.view,
        anyOf(contains('effect'), contains('SignalEffectException')),
      );
    });

    test('useFuture resolves into the snapshot', () async {
      final future = Future<int>.value(42);
      final widget = SignalBuilder(
        builder: (context) {
          final snap = useFuture<int>(future);
          return w.Text('state=${snap.connectionState.name} data=${snap.data}');
        },
      );
      final tester = WidgetTester(screenWidth: 60, screenHeight: 10);
      addTearDown(tester.dispose);
      await tester.pumpWidget(widget);
      await _flush();
      tester.pump();
      expect(tester.view, contains('data=42'));
      expect(tester.view, contains('done'));
    });

    test('useTextAreaController is stable and live', () async {
      w.TextAreaController? captured;
      final widget = SignalBuilder(
        builder: (context) {
          final controller = useTextAreaController(initialText: 'hello');
          captured = controller;
          return TextArea(controller: controller, width: 30, height: 3);
        },
      );
      final tester = WidgetTester(screenWidth: 60, screenHeight: 12);
      addTearDown(tester.dispose);
      await tester.pumpWidget(widget);
      expect(tester.view, contains('hello'));
      final first = captured;

      captured!.text = 'world';
      await _flush();
      tester.pump();
      expect(tester.view, contains('world'));
      expect(identical(captured, first), isTrue);
    });

    test('SignalValueBuilder tracks a signal', () async {
      final source = signal('a');
      final tester = WidgetTester(screenWidth: 40, screenHeight: 10);
      addTearDown(tester.dispose);
      await tester.pumpWidget(
        SignalValueBuilder<String>(
          signal: source,
          builder: (context, value) => w.Text('v=$value'),
        ),
      );
      expect(tester.view, contains('v=a'));

      source.value = 'b';
      await _flush();
      tester.pump();
      expect(tester.view, contains('v=b'));
    });

    test('hooks outside build throw', () async {
      expect(() => useSignal(0), throwsStateError);
      expect(() => useState(0), throwsStateError);
    });
  });
}
